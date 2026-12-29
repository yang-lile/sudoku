// sudoku-server：发布数独种子，实时公布题目分布，登记解题署名。
package main

import (
	"context"
	"embed"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
)

//go:embed web
var webFS embed.FS

type Server struct {
	scan       *Scanner
	signs      *SignStore
	trustProxy bool

	readLimit *ipLimiter // 查询题目：会触发出题计算
	signLimit *ipLimiter // 提交署名（含失败的尝试）
	signRate  *bucket    // 全站署名写入速度上限
	compute   chan struct{}

	mu        sync.Mutex
	summary   []byte
	summaryAt time.Time
	dailyDate string
	daily     []DailySeed
	rate      float64
	rateAt    time.Time
	rateN     uint64
}

type DailySeed struct {
	Serial string `json:"serial"`
	Family int    `json:"family"`
	Level  int    `json:"level"`
}

type signView struct {
	Serial  string `json:"serial"`
	Name    string `json:"name"`
	Seconds int    `json:"seconds"`
	Hints   bool   `json:"hints"`
	Removed bool   `json:"removed,omitempty"`
	At      int64  `json:"at"`
}

func viewSign(s Sign) signView {
	return signView{encodeSerial(s.Family, s.Number), s.Name, s.Seconds, s.Hints, s.Removed, s.At}
}

var dayZone = time.FixedZone("UTC+8", 8*3600)

// extraFamilies 是除标准之外所有可玩的题族，每日轮换其中一个
func extraFamilies() []int {
	var out []int
	for f := familyClassic + 1; f < familyCount; f++ {
		if f != familyRandom {
			out = append(out, f)
		}
	}
	return out
}

// dailySeeds 由日期推出当天的种子：标准数独五个难度各一题，外加一道轮换的拓展玩法。
func dailySeeds(now time.Time) (string, []DailySeed) {
	d := now.In(dayZone)
	day := uint64(d.Year()*10000 + int(d.Month())*100 + d.Day())
	start := func(k uint64) uint64 {
		h := (day*16 + k) * 0x9E3779B97F4A7C15
		return (h ^ h>>31) & numberMask
	}
	var out []DailySeed
	add := func(family, level int, k uint64) {
		n := findNumber(family, level, start(k))
		p := makePuzzle(family, n)
		out = append(out, DailySeed{encodeSerial(family, n), family, p.grade().Level})
	}
	for lv := 1; lv <= levelMax; lv++ {
		add(familyClassic, lv, uint64(lv))
	}
	ordinal := int(d.Unix()+8*3600) / 86400
	extras := extraFamilies()
	add(extras[ordinal%len(extras)], 3, 9)
	return d.Format(time.DateOnly), out
}

// summaryJSON 每秒最多重新生成一次，访问量再大也不会增加计算。
func (s *Server) summaryJSON() []byte {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	if s.summary != nil && now.Sub(s.summaryAt) < time.Second {
		return s.summary
	}
	if today := now.In(dayZone).Format(time.DateOnly); s.dailyDate != today {
		s.dailyDate, s.daily = dailySeeds(now)
	}
	usage, recent := s.signs.Snapshot()
	views := make([]signView, len(recent))
	for i, r := range recent {
		views[i] = viewSign(r)
	}

	s.scan.mu.Lock()
	n := s.scan.stats.Scanned
	if dt := now.Sub(s.rateAt).Seconds(); dt >= 5 {
		if !s.rateAt.IsZero() {
			s.rate = float64(n-s.rateN) / dt
		}
		s.rateAt, s.rateN = now, n
	}
	b, err := json.Marshal(map[string]any{
		"time":        now.Unix(),
		"total":       numberMask + 1,
		"rate":        s.rate,
		"stats":       &s.scan.stats,
		"latest":      s.scan.latest,
		"recent":      s.scan.recent,
		"random":      s.scan.random,
		"date":        s.dailyDate,
		"daily":       s.daily,
		"signs":       views,
		"signStorage": usage,
	})
	s.scan.mu.Unlock()
	if err != nil {
		log.Printf("生成汇总失败：%v", err)
		return s.summary
	}
	s.summary, s.summaryAt = b, now
	return b
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(v)
}

func fail(w http.ResponseWriter, code int, msg string) {
	writeJSON(w, code, map[string]string{"error": msg})
}

// clientIP 返回限流用的来源标识。IPv6 按 /64 归并，否则一台机器就能换出无数地址。
func (s *Server) clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	if s.trustProxy {
		// 只信最靠近自己的那一层代理写入的最后一项
		if xs := r.Header.Values("X-Forwarded-For"); len(xs) > 0 {
			parts := strings.Split(xs[len(xs)-1], ",")
			host = strings.TrimSpace(parts[len(parts)-1])
		}
	}
	ip := net.ParseIP(host)
	if ip == nil {
		return "unknown"
	}
	if v4 := ip.To4(); v4 != nil {
		return v4.String()
	}
	return ip.Mask(net.CIDRMask(64, 128)).String()
}

// acquire 限制同时进行的出题计算数量。
func (s *Server) acquire(r *http.Request) bool {
	select {
	case s.compute <- struct{}{}:
		return true
	case <-r.Context().Done():
	case <-time.After(2 * time.Second):
	}
	return false
}

func (s *Server) handlePuzzle(w http.ResponseWriter, r *http.Request) {
	if !s.readLimit.allow(s.clientIP(r)) {
		fail(w, http.StatusTooManyRequests, "查询太频繁，请稍后再试")
		return
	}
	family, number, err := decodeSerial(r.PathValue("serial"))
	if err != nil {
		fail(w, http.StatusBadRequest, err.Error())
		return
	}
	if !s.acquire(r) {
		fail(w, http.StatusServiceUnavailable, "服务器忙，请稍后再试")
		return
	}
	p := makePuzzle(family, number)
	g := p.grade()
	<-s.compute
	out := map[string]any{
		"serial": encodeSerial(family, number), "family": family, "number": number,
		"grid": digits(p.Grid[:]), "givens": p.givens(), "solutions": p.Solutions,
		"level": g.Level, "hardest": g.Hardest, "score": g.Score,
	}
	if family == familyKiller || family == familyKiller-1 || family > familyRandom {
		// 末尾的 0 不发：规则清单之后都是 0
		n := len(p.Layout)
		for n > 162 && p.Layout[n-1] == 0 {
			n--
		}
		layout := make([]int, n)
		for i, v := range p.Layout[:n] {
			layout[i] = int(v)
		}
		out["layout"] = layout
	}
	if sg, ok, err := s.signs.Get(family, number); err == nil && ok {
		out["sign"] = viewSign(sg)
	}
	writeJSON(w, http.StatusOK, out)
}

func digits(b []byte) string {
	out := make([]byte, len(b))
	for i, d := range b {
		out[i] = '0' + d
	}
	return string(out)
}

func (s *Server) handleSign(w http.ResponseWriter, r *http.Request) {
	if !s.signLimit.allow(s.clientIP(r)) {
		fail(w, http.StatusTooManyRequests, "提交太频繁，请一小时后再试")
		return
	}
	var in struct {
		Serial   string `json:"serial"`
		Solution string `json:"solution"`
		Name     string `json:"name"`
		Seconds  int    `json:"seconds"`
		Hints    bool   `json:"hints"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&in); err != nil {
		fail(w, http.StatusBadRequest, "请求格式不正确")
		return
	}
	name, err := cleanName(in.Name)
	if err != nil {
		fail(w, http.StatusBadRequest, err.Error())
		return
	}
	family, number, err := decodeSerial(in.Serial)
	if err != nil {
		fail(w, http.StatusBadRequest, err.Error())
		return
	}
	if family == familyRandom {
		fail(w, http.StatusBadRequest, "随机盘面只用于统计，不能署名")
		return
	}
	if !s.acquire(r) {
		fail(w, http.StatusServiceUnavailable, "服务器忙，请稍后再试")
		return
	}
	p := makePuzzle(family, number)
	<-s.compute
	if in.Solution != digits(p.Solution[:]) {
		fail(w, http.StatusUnprocessableEntity, "答案不正确")
		return
	}
	// 已被署名的题目直接返回，不消耗全站额度
	if old, ok, err := s.signs.Get(family, number); err == nil && ok {
		writeJSON(w, http.StatusConflict, map[string]any{"error": errTaken.Error(), "sign": viewSign(old)})
		return
	}
	if !s.signRate.allow() {
		fail(w, http.StatusTooManyRequests, "当前署名的人太多，请稍后再试")
		return
	}
	sg, err := s.signs.Add(Sign{Family: family, Number: number, Name: name,
		Seconds: in.Seconds, Hints: in.Hints, At: time.Now().Unix()})
	switch {
	case errors.Is(err, errTaken):
		writeJSON(w, http.StatusConflict, map[string]any{"error": err.Error(), "sign": viewSign(sg)})
	case errors.Is(err, errFull):
		fail(w, http.StatusInsufficientStorage, err.Error())
	case err != nil:
		log.Printf("写入署名失败：%v", err)
		fail(w, http.StatusInternalServerError, "保存失败，请稍后再试")
	default:
		writeJSON(w, http.StatusCreated, map[string]any{"sign": viewSign(sg)})
	}
}

func (s *Server) handler() http.Handler {
	mux := http.NewServeMux()
	sub, _ := fs.Sub(webFS, "web")
	mux.Handle("GET /", http.FileServerFS(sub))
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { fmt.Fprintln(w, "ok") })
	mux.HandleFunc("GET /api/summary", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.Write(s.summaryJSON())
	})
	mux.HandleFunc("GET /api/puzzle/{serial}", s.handlePuzzle)
	mux.HandleFunc("POST /api/sign", s.handleSign)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("Content-Security-Policy", "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		mux.ServeHTTP(w, r)
	})
}

func newServer(scan *Scanner, signs *SignStore) *Server {
	return &Server{
		scan: scan, signs: signs,
		readLimit: newIPLimiter(60, time.Minute),
		signLimit: newIPLimiter(30, time.Hour),
		signRate:  newBucket(2, 20),
		compute:   make(chan struct{}, 4),
	}
}

func main() {
	addr := flag.String("addr", ":8787", "监听地址")
	dir := flag.String("data", "data", "数据目录")
	rate := flag.Int("scan-rate", 50, "每秒扫描的编号数，0 为全速")
	log2 := flag.Uint("sign-slots-log2", 24, "署名库槽数（2 的幂，只在首次创建时生效）；24 对应 671 MB、1258 万条")
	trust := flag.Bool("trust-proxy", false, "部署在反向代理后面时打开，从 X-Forwarded-For 取来源地址")
	remove := flag.String("remove", "", "抹掉某个序列号的署名后退出（请先停止服务）")
	flag.Parse()

	if *log2 < 4 || *log2 > 32 {
		log.Fatal("-sign-slots-log2 应在 4 到 32 之间")
	}
	if err := os.MkdirAll(*dir, 0o700); err != nil {
		log.Fatal(err)
	}
	signs, err := openSigns(filepath.Join(*dir, "signs.db"), *log2)
	if err != nil {
		log.Fatalf("打开署名库失败：%v", err)
	}
	if *remove != "" {
		family, number, err := decodeSerial(*remove)
		if err == nil {
			err = signs.Remove(family, number)
		}
		if err != nil {
			log.Fatal(err)
		}
		log.Printf("已抹掉 %s 的署名", *remove)
		return
	}
	scan, err := openScanner(filepath.Join(*dir, "stats.json"))
	if err != nil {
		log.Fatalf("读取统计失败：%v", err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	done := make(chan struct{})
	go func() { scan.run(ctx, *rate); close(done) }()

	s := newServer(scan, signs)
	s.trustProxy = *trust
	srv := &http.Server{
		Addr: *addr, Handler: s.handler(),
		ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second,
		WriteTimeout: 20 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 << 10,
	}
	go func() {
		<-ctx.Done()
		c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		srv.Shutdown(c)
	}()
	usage, _ := signs.Snapshot()
	log.Printf("监听 %s；署名库 %d MB，已用 %d / %d", *addr, usage.Bytes/1e6, usage.Used, usage.Capacity)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
	<-done
}

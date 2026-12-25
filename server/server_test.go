package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func testServer(t *testing.T, log2 uint) *Server {
	t.Helper()
	dir := t.TempDir()
	signs, err := openSigns(filepath.Join(dir, "signs.db"), log2)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { signs.f.Close() })
	scan, err := openScanner(filepath.Join(dir, "stats.json"))
	if err != nil {
		t.Fatal(err)
	}
	return newServer(scan, signs)
}

func call(s *Server, method, path, ip string, body any) (int, map[string]any) {
	var b strings.Builder
	if str, ok := body.(string); ok {
		b.WriteString(str)
	} else if body != nil {
		json.NewEncoder(&b).Encode(body)
	}
	r := httptest.NewRequest(method, path, strings.NewReader(b.String()))
	r.RemoteAddr = ip + ":1234"
	w := httptest.NewRecorder()
	s.handler().ServeHTTP(w, r)
	out := map[string]any{}
	json.Unmarshal(w.Body.Bytes(), &out)
	return w.Code, out
}

func signBody(family int, number uint64, name string) map[string]any {
	p := makePuzzle(family, number)
	return map[string]any{"serial": encodeSerial(family, number), "solution": digits(p.Solution[:]), "name": name, "seconds": 90, "hints": false}
}

// 与 App 共用同一份样本：序列号对应的题目永远不能变。
func TestGolden(t *testing.T) {
	f, err := os.Open("../test/data/golden.txt")
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	n := 0
	for sc := bufio.NewScanner(f); sc.Scan(); n++ {
		c := strings.Fields(sc.Text())
		family, number, err := decodeSerial(c[0])
		if err != nil {
			t.Fatal(c[0], err)
		}
		p := makePuzzle(family, number)
		if digits(p.Grid[:]) != c[1] || digits(p.Solution[:]) != c[2] {
			t.Errorf("%s 对应的题目变了", c[0])
		}
	}
	if n < 20 {
		t.Fatalf("样本太少：%d", n)
	}
}

func TestSignFlow(t *testing.T) {
	s := testServer(t, 8)
	size := func() int64 { st, _ := s.signs.f.Stat(); return st.Size() }
	before := size()
	if code, out := call(s, "POST", "/api/sign", "1.1.1.1", signBody(0, 7, "  小  明 ")); code != 201 || out["sign"].(map[string]any)["name"] != "小 明" {
		t.Fatal(code, out)
	}
	if code, out := call(s, "POST", "/api/sign", "1.1.1.2", signBody(0, 7, "后来者")); code != 409 || out["sign"].(map[string]any)["name"] != "小 明" {
		t.Fatal(code, out)
	}
	wrong := signBody(0, 8, "甲")
	wrong["solution"] = strings.Repeat("1", 81)
	if code, _ := call(s, "POST", "/api/sign", "1.1.1.3", wrong); code != 422 {
		t.Fatal("错误答案应被拒绝", code)
	}
	if code, _ := call(s, "POST", "/api/sign", "1.1.1.3", signBody(familyRandom, 8, "甲")); code != 400 {
		t.Fatal("随机盘面不能署名", code)
	}
	if code, _ := call(s, "POST", "/api/sign", "1.1.1.3", strings.Repeat("x", 1<<20)); code != 400 {
		t.Fatal("超大请求应被拒绝", code)
	}
	if _, out := call(s, "GET", "/api/puzzle/"+encodeSerial(0, 7), "1.1.1.4", nil); out["sign"] == nil {
		t.Fatal("查询应带出署名")
	}
	if size() != before || before != signFileSize(8) {
		t.Fatal("署名库文件大小变了")
	}

	// 重新打开后数据仍在
	again, err := openSigns(s.signs.f.Name(), 20)
	if err != nil {
		t.Fatal(err)
	}
	defer again.f.Close()
	sg, ok, _ := again.Get(0, 7)
	if !ok || sg.Name != "小 明" || sg.Seconds != 90 || again.used != 1 || len(again.recent) != 1 {
		t.Fatal(sg, ok, again.used)
	}
	if err := again.Remove(0, 7); err != nil {
		t.Fatal(err)
	}
	if sg, _, _ := again.Get(0, 7); !sg.Removed || sg.Name != "" {
		t.Fatal(sg)
	}
	if _, err := again.Add(Sign{Family: 0, Number: 7, Name: "乙"}); !errors.Is(err, errTaken) {
		t.Fatal(err)
	}
}

func TestNames(t *testing.T) {
	for _, ok := range []string{"一二三四五六七八", "Alice_01", "a·b", strings.Repeat("a", 24)} {
		if _, err := cleanName(ok); err != nil {
			t.Error(ok, err)
		}
	}
	for _, bad := range []string{"", "   ", "一二三四五六七八九", strings.Repeat("a", 25), "<script>", "a\u202eb", "a\x00b", "'; DROP", "\xff\xfe", "a\u200bb"} {
		if n, err := cleanName(bad); err == nil {
			t.Errorf("%q 应被拒绝，得到 %q", bad, n)
		}
	}
}

// 装满后只拒绝新署名，文件不增长，旧数据仍可读。
func TestFull(t *testing.T) {
	s := testServer(t, 6)
	st := s.signs
	for i := uint64(0); i < st.capacity(); i++ {
		if _, err := st.Add(Sign{Number: i, Name: "n", At: int64(i)}); err != nil {
			t.Fatal(i, err)
		}
	}
	if _, err := st.Add(Sign{Number: 9999, Name: "n"}); !errors.Is(err, errFull) {
		t.Fatal(err)
	}
	for i := uint64(0); i < st.capacity(); i++ {
		if sg, ok, _ := st.Get(0, i); !ok || sg.Number != i {
			t.Fatal(i)
		}
	}
	if code, _ := call(s, "POST", "/api/sign", "1.1.1.1", signBody(0, 9999, "甲")); code != http.StatusInsufficientStorage {
		t.Fatal(code)
	}
}

// 写到一半断电的记录不会被读出来，也不影响其他记录。
func TestCorruptRecord(t *testing.T) {
	st := testServer(t, 4).signs
	st.Add(Sign{Number: 1, Name: "a"})
	slot, _, _, _ := st.find(1)
	st.f.WriteAt([]byte{0xAA}, headerSize+int64(slot)*recSize+20)
	if _, ok, _ := st.Get(0, 1); ok {
		t.Fatal("损坏的记录不应返回")
	}
	if _, err := st.Add(Sign{Number: 1, Name: "b"}); err != nil {
		t.Fatal(err)
	}
	if sg, ok, _ := st.Get(0, 1); !ok || sg.Name != "b" {
		t.Fatal(sg)
	}
}

func TestLimits(t *testing.T) {
	s := testServer(t, 8)
	for i := 0; i < 30; i++ {
		call(s, "POST", "/api/sign", "2.2.2.2", "{}")
	}
	if code, _ := call(s, "POST", "/api/sign", "2.2.2.2", signBody(0, 1, "甲")); code != 429 {
		t.Fatal("单个来源应被限流", code)
	}
	// 换着地址刷，也受全站速度限制
	ok := 0
	for i := 0; i < 60; i++ {
		ip := "3.3." + string(rune('0'+i/10)) + "." + string(rune('0'+i%10))
		if code, _ := call(s, "POST", "/api/sign", ip, signBody(0, uint64(100+i), "甲")); code == 201 {
			ok++
		}
	}
	if ok < 20 || ok > 30 {
		t.Fatalf("全站限速不符合预期：通过 %d", ok)
	}
	// 伪造的 X-Forwarded-For 默认不采信
	r := httptest.NewRequest("GET", "/", nil)
	r.RemoteAddr = "[2001:db8::1]:1"
	r.Header.Set("X-Forwarded-For", "9.9.9.9")
	if ip := s.clientIP(r); ip != "2001:db8::" {
		t.Fatal(ip)
	}
}

// 扫描可复现：分批大小不影响结果，中断后能接着扫。
func TestScan(t *testing.T) {
	a, b := testServer(t, 4).scan, testServer(t, 4).scan
	a.scanBatch(60)
	b.scanBatch(25)
	if err := b.save(); err != nil {
		t.Fatal(err)
	}
	b, err := openScanner(b.path)
	if err != nil {
		t.Fatal(err)
	}
	b.scanBatch(35)
	if a.stats != b.stats || a.stats.Scanned != 60 {
		t.Fatal("统计不一致")
	}
	var levels, kinds uint64
	for _, v := range a.stats.Levels {
		levels += v
	}
	for _, v := range a.stats.Kinds {
		kinds += v
	}
	if levels != 60 || kinds != 60 {
		t.Fatal(levels, kinds)
	}
}

package main

import (
	"bytes"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"hash/crc32"
	"hash/maphash"
	"io"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"
)

// 署名库：一个大小固定的开放寻址哈希文件。
//
// 每道题只保留第一位解出者的署名，每条记录恰好 40 字节：
//
//	[0:5]   题族(4 位) | 编号(35 位)
//	[5]     标志：recUsed / recHints / recRemoved
//	[6:10]  提交时间（Unix 秒）
//	[10:12] 用时（秒，封顶 65535）
//	[12:36] 署名（UTF-8，不足补 0）
//	[36:40] 前 36 字节的 CRC32
//
// 文件大小在创建时就定死，不会随数据增长；装到 3/4 后拒绝新署名。
const (
	recSize    = 40
	nameSize   = 24
	headerSize = 64
	signMagic  = "SDKSIGN1"

	recUsed    = 0x80
	recHints   = 0x01
	recRemoved = 0x02

	recentCap = 30
)

var (
	errTaken = errors.New("这道题已经有人署名了")
	errFull  = errors.New("署名库已满，暂时不能再署名")
	errName  = errors.New("署名只能用文字、数字、空格和 _ - . ·，最长 24 字节（约 8 个汉字）")
)

type Sign struct {
	Family  int
	Number  uint64
	Name    string
	Seconds int
	Hints   bool
	Removed bool
	At      int64
}

func (s Sign) key() uint64 { return uint64(s.Family)<<numberBits | s.Number }

type SignStore struct {
	mu     sync.Mutex
	f      *os.File
	slots  uint64 // 2 的幂
	salt   [16]byte
	used   uint64
	recent []Sign // 新的在前
}

// cleanName 规范化署名并检查字符与长度。
func cleanName(s string) (string, error) {
	if len(s) > 200 || !utf8.ValidString(s) {
		return "", errName
	}
	s = strings.Join(strings.Fields(s), " ")
	if s == "" || len(s) > nameSize {
		return "", errName
	}
	for _, r := range s {
		ok := r == ' ' || r == '_' || r == '-' || r == '.' || r == '·' || (r >= '0' && r <= '9') ||
			unicode.In(r, unicode.Han, unicode.Latin, unicode.Hiragana, unicode.Katakana, unicode.Hangul)
		if !ok {
			return "", errName
		}
	}
	return s, nil
}

func signFileSize(log2 uint) int64 { return headerSize + int64(recSize)<<log2 }

// openSigns 打开署名库；不存在时按 2^log2 个槽创建。已有文件沿用创建时的大小。
func openSigns(path string, log2 uint) (*SignStore, error) {
	f, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0o600)
	if err != nil {
		return nil, err
	}
	s := &SignStore{f: f}
	if err := s.load(log2); err != nil {
		f.Close()
		return nil, err
	}
	return s, nil
}

func (s *SignStore) load(log2 uint) error {
	st, err := s.f.Stat()
	if err != nil {
		return err
	}
	var h [headerSize]byte
	if st.Size() == 0 {
		copy(h[:], signMagic)
		h[8] = byte(log2)
		rand.Read(h[16:32])
		// 先定大小再写文件头：中途失败时文件头为空，下次会报错而不是误读
		if err := s.f.Truncate(signFileSize(log2)); err != nil {
			return err
		}
		if _, err := s.f.WriteAt(h[:], 0); err != nil {
			return err
		}
		if err := s.f.Sync(); err != nil {
			return err
		}
	} else if _, err := s.f.ReadAt(h[:], 0); err != nil {
		return err
	}
	if string(h[:8]) != signMagic || h[8] < 4 || h[8] > 32 {
		return errors.New("署名库文件头不正确")
	}
	if st.Size() != 0 && st.Size() != signFileSize(uint(h[8])) {
		return errors.New("署名库文件大小不正确")
	}
	s.slots = 1 << h[8]
	copy(s.salt[:], h[16:32])

	// 启动时顺序扫描一遍，得到已用数量和最近的署名
	r := io.NewSectionReader(s.f, headerSize, int64(s.slots)*recSize)
	buf := make([]byte, recSize*25600)
	for {
		n, err := io.ReadFull(r, buf)
		for i := 0; i+recSize <= n; i += recSize {
			rec := buf[i : i+recSize]
			if rec[5]&recUsed == 0 {
				continue
			}
			s.used++
			if sg, ok := decodeRec(rec); ok && !sg.Removed {
				if len(s.recent) == recentCap && sg.At <= s.recent[recentCap-1].At {
					continue
				}
				s.recent = append(s.recent, sg)
				sort.SliceStable(s.recent, func(a, b int) bool { return s.recent[a].At > s.recent[b].At })
				s.recent = s.recent[:min(len(s.recent), recentCap)]
			}
		}
		if err == io.EOF || err == io.ErrUnexpectedEOF {
			return nil
		}
		if err != nil {
			return err
		}
	}
}

func encodeRec(sg Sign) [recSize]byte {
	var rec [recSize]byte
	k := sg.key()
	rec[0] = byte(k >> 32)
	binary.BigEndian.PutUint32(rec[1:], uint32(k))
	rec[5] = recUsed
	if sg.Hints {
		rec[5] |= recHints
	}
	if sg.Removed {
		rec[5] |= recRemoved
	}
	binary.BigEndian.PutUint32(rec[6:], uint32(sg.At))
	binary.BigEndian.PutUint16(rec[10:], uint16(min(max(sg.Seconds, 0), 65535)))
	copy(rec[12:36], sg.Name)
	binary.BigEndian.PutUint32(rec[36:], crc32.ChecksumIEEE(rec[:36]))
	return rec
}

func decodeRec(rec []byte) (Sign, bool) {
	if crc32.ChecksumIEEE(rec[:36]) != binary.BigEndian.Uint32(rec[36:]) {
		return Sign{}, false
	}
	k := uint64(rec[0])<<32 | uint64(binary.BigEndian.Uint32(rec[1:]))
	return Sign{
		Family:  int(k >> numberBits),
		Number:  k & numberMask,
		Name:    string(bytes.TrimRight(rec[12:36], "\x00")),
		Seconds: int(binary.BigEndian.Uint16(rec[10:])),
		Hints:   rec[5]&recHints != 0,
		Removed: rec[5]&recRemoved != 0,
		At:      int64(binary.BigEndian.Uint32(rec[6:])),
	}, true
}

// slotOf 用文件内的随机盐打散键，避免有人挑选编号制造哈希冲突。
func (s *SignStore) slotOf(key uint64) uint64 {
	h := binary.LittleEndian.Uint64(s.salt[:]) ^ key
	for i := 0; i < 3; i++ {
		h ^= h >> 32
		h *= 0x9E3779B97F4A7C15
		h ^= binary.LittleEndian.Uint64(s.salt[8:])
	}
	return (h ^ h>>29) & (s.slots - 1)
}

// find 返回键所在的槽；不存在时返回可写入的空槽。损坏的记录视为占用并跳过。
func (s *SignStore) find(key uint64) (slot uint64, sg Sign, found bool, err error) {
	var rec [recSize]byte
	slot = s.slotOf(key)
	for i := uint64(0); i < s.slots; i++ {
		if _, err = s.f.ReadAt(rec[:], headerSize+int64(slot)*recSize); err != nil {
			return
		}
		if rec[5]&recUsed == 0 {
			return
		}
		if got, ok := decodeRec(rec[:]); ok && got.key() == key {
			return slot, got, true, nil
		}
		slot = (slot + 1) & (s.slots - 1)
	}
	return 0, sg, false, errFull
}

func (s *SignStore) write(slot uint64, sg Sign) error {
	rec := encodeRec(sg)
	if _, err := s.f.WriteAt(rec[:], headerSize+int64(slot)*recSize); err != nil {
		return err
	}
	return s.f.Sync()
}

func (s *SignStore) Get(family int, number uint64) (Sign, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, sg, ok, err := s.find(Sign{Family: family, Number: number}.key())
	return sg, ok, err
}

// Add 写入署名；已有人署名时返回对方的记录和 errTaken。
func (s *SignStore) Add(sg Sign) (Sign, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	slot, old, found, err := s.find(sg.key())
	if err != nil {
		return Sign{}, err
	}
	if found {
		return old, errTaken
	}
	if s.used >= s.capacity() {
		return Sign{}, errFull
	}
	if err := s.write(slot, sg); err != nil {
		return Sign{}, err
	}
	s.used++
	s.recent = append([]Sign{sg}, s.recent[:min(len(s.recent), recentCap-1)]...)
	return sg, nil
}

// Remove 抹掉不当署名：保留占位，题目不能再次署名。
func (s *SignStore) Remove(family int, number uint64) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	slot, sg, found, err := s.find(Sign{Family: family, Number: number}.key())
	if err != nil {
		return err
	}
	if !found {
		return errors.New("这道题还没有署名")
	}
	sg.Name, sg.Removed = "", true
	return s.write(slot, sg)
}

func (s *SignStore) capacity() uint64 { return s.slots / 4 * 3 }

type signUsage struct {
	Used     uint64 `json:"used"`
	Capacity uint64 `json:"capacity"`
	Bytes    int64  `json:"bytes"`
}

func (s *SignStore) Snapshot() (signUsage, []Sign) {
	s.mu.Lock()
	defer s.mu.Unlock()
	return signUsage{s.used, s.capacity(), headerSize + int64(s.slots)*recSize}, append([]Sign(nil), s.recent...)
}

// ipLimiter 按来源地址限流。计数器数组大小固定，来源再多也不会占更多内存；
// 不同地址偶尔撞到同一格时会共用额度。
type ipLimiter struct {
	mu     sync.Mutex
	seed   maphash.Seed
	window time.Duration
	limit  uint16
	since  time.Time
	hits   [1 << 16]uint16
}

func newIPLimiter(limit uint16, window time.Duration) *ipLimiter {
	return &ipLimiter{seed: maphash.MakeSeed(), limit: limit, window: window, since: time.Now()}
}

func (l *ipLimiter) allow(ip string) bool {
	i := maphash.String(l.seed, ip) & 0xFFFF
	l.mu.Lock()
	defer l.mu.Unlock()
	if now := time.Now(); now.Sub(l.since) >= l.window {
		clear(l.hits[:])
		l.since = now
	}
	if l.hits[i] >= l.limit {
		return false
	}
	l.hits[i]++
	return true
}

// bucket 是全局令牌桶，给整个署名库的写入速度封顶。
type bucket struct {
	mu          sync.Mutex
	rate, burst float64
	tokens      float64
	last        time.Time
}

func newBucket(rate, burst float64) *bucket {
	return &bucket{rate: rate, burst: burst, tokens: burst, last: time.Now()}
}

func (b *bucket) allow() bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	now := time.Now()
	b.tokens = min(b.burst, b.tokens+now.Sub(b.last).Seconds()*b.rate)
	b.last = now
	if b.tokens < 1 {
		return false
	}
	b.tokens--
	return true
}

package main

import (
	"context"
	"encoding/json"
	"errors"
	"io/fs"
	"log"
	"os"
	"runtime"
	"sync"
	"time"
)

// Stats 是扫描得到的分布。大小固定，不随扫描数量增长；
// 任何人都可以从编号 0 扫到 Scanned 复现出同样的数字。
type Stats struct {
	GenVersion   int `json:"genVersion"`
	GradeVersion int `json:"gradeVersion"`
	// 标准数独：已扫描的编号为 [0, Scanned)。Levels 下标 0 是"超纲"，1..6 为入门到大师
	Scanned  uint64            `json:"scanned"`
	Levels   [7]uint64         `json:"levels"`
	ByGivens [82][7]uint64     `json:"byGivens"`
	Hardest  [techCount]uint64 `json:"hardest"`
	Used     [techCount]uint64 `json:"used"`
	// 随机摆放，与标准数独同步推进。下标依次为 无解、唯一解、2..100 个解、更多
	Kinds   [4]uint64     `json:"kinds"`
	ByClues [82][4]uint64 `json:"byClues"`
}

type Scanned struct {
	Serial  string `json:"serial"`
	Level   int    `json:"level"`
	Givens  int    `json:"givens"`
	Hardest int    `json:"hardest"`
	Score   int    `json:"score"`
}

type RandomScanned struct {
	Serial    string `json:"serial"`
	Clues     int    `json:"clues"`
	Solutions int    `json:"solutions"`
}

const feedCap = 12

type Scanner struct {
	mu      sync.Mutex
	path    string
	stats   Stats
	latest  [7][]Scanned // 每个等级最近发布的种子
	recent  []Scanned
	random  []RandomScanned
	workers int
}

func openScanner(path string) (*Scanner, error) {
	s := &Scanner{path: path, workers: max(1, runtime.NumCPU()/2)}
	b, err := os.ReadFile(path)
	if err == nil {
		err = json.Unmarshal(b, &s.stats)
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return nil, err
	}
	if s.stats.GenVersion != genVersion || s.stats.GradeVersion != gradeVersion {
		if s.stats.Scanned > 0 {
			log.Printf("算法版本变化，统计从头开始（原有 %d 条）", s.stats.Scanned)
		}
		s.stats = Stats{GenVersion: genVersion, GradeVersion: gradeVersion}
	}
	return s, nil
}

func (s *Scanner) save() error {
	s.mu.Lock()
	b, err := json.Marshal(&s.stats)
	s.mu.Unlock()
	if err != nil {
		return err
	}
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, s.path)
}

func kindOf(solutions int) int {
	switch {
	case solutions < 2:
		return solutions
	case solutions < solutionCap:
		return 2
	}
	return 3
}

func push[T any](list []T, v T) []T {
	return append([]T{v}, list[:min(len(list), feedCap-1)]...)
}

// scanBatch 扫描接下来的 n 个编号，全部算完后按顺序一次并入，保证 Scanned 始终连续。
func (s *Scanner) scanBatch(n int) {
	type result struct {
		p, r Puzzle
		g    Grade
	}
	start := s.stats.Scanned // 只有扫描协程会写
	n = int(min(uint64(n), numberMask+1-start))
	out := make([]result, n)
	var wg sync.WaitGroup
	for w := 0; w < s.workers; w++ {
		wg.Go(func() {
			for i := w; i < n; i += s.workers {
				r := &out[i]
				r.p = makePuzzle(familyClassic, start+uint64(i))
				r.g = r.p.grade()
				r.r = makePuzzle(familyRandom, start+uint64(i))
			}
		})
	}
	wg.Wait()

	s.mu.Lock()
	defer s.mu.Unlock()
	st := &s.stats
	for i := range out {
		r := &out[i]
		lv, giv := max(r.g.Level, 0), r.p.givens()
		st.Scanned++
		st.Levels[lv]++
		st.ByGivens[giv][lv]++
		if lv > 0 {
			st.Hardest[r.g.Hardest]++
			for t, u := range r.g.Used {
				if u {
					st.Used[t]++
				}
			}
		}
		item := Scanned{encodeSerial(familyClassic, r.p.Number), lv, giv, r.g.Hardest, r.g.Score}
		s.latest[lv] = push(s.latest[lv], item)
		s.recent = push(s.recent, item)

		clues, k := r.r.givens(), kindOf(r.r.Solutions)
		st.Kinds[k]++
		st.ByClues[clues][k]++
		s.random = push(s.random, RandomScanned{encodeSerial(familyRandom, r.r.Number), clues, r.r.Solutions})
	}
}

// run 按每秒 rate 个编号持续扫描；rate <= 0 表示全速。
func (s *Scanner) run(ctx context.Context, rate int) {
	const tick = 200 * time.Millisecond
	batch := 256
	if rate > 0 {
		batch = max(1, rate/5)
	}
	t := time.NewTicker(tick)
	defer t.Stop()
	lastSave := time.Now()
	for ctx.Err() == nil {
		if rate > 0 {
			select {
			case <-ctx.Done():
			case <-t.C:
			}
		}
		if s.stats.Scanned <= numberMask {
			s.scanBatch(batch)
		} else {
			time.Sleep(time.Second)
		}
		if time.Since(lastSave) > 10*time.Second {
			lastSave = time.Now()
			if err := s.save(); err != nil {
				log.Printf("保存统计失败：%v", err)
			}
		}
	}
	if err := s.save(); err != nil {
		log.Printf("保存统计失败：%v", err)
	}
}

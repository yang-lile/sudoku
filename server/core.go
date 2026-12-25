package main

/*
#cgo CFLAGS: -std=c99 -O2 -I${SRCDIR}/../src
#include <stdlib.h>
#include "sudoku_core.h"
*/
import "C"

import (
	"errors"
	"unsafe"
)

const (
	familyClassic = C.SDK_CLASSIC
	familyKiller  = C.SDK_KILLER
	familyRandom  = C.SDK_FAMILY_RANDOM
	familyCount   = C.SDK_FAMILY_COUNT
	techCount     = C.SDK_T_COUNT
	genVersion    = C.SDK_GEN_VERSION
	gradeVersion  = C.SDK_GRADE_VERSION
	levelMax      = int(C.SDK_LEVEL_MAX)
	numberBits    = C.SDK_NUMBER_BITS
	numberMask    = uint64(1)<<numberBits - 1
	solutionCap   = C.SDK_SOLUTION_CAP
)

// Puzzle 是由序列号推出的题目。服务端从不存储题目本身。
type Puzzle struct {
	Family    int
	Number    uint64
	Grid      [81]byte
	Solution  [81]byte
	Layout    [C.SDK_LAYOUT_SIZE]byte
	Solutions int // 解的个数，随机盘面最多数到 solutionCap
}

func u8(b []byte) *C.uint8_t { return (*C.uint8_t)(unsafe.Pointer(&b[0])) }

func makePuzzle(family int, number uint64) Puzzle {
	p := Puzzle{Family: family, Number: number}
	p.Solutions = int(C.sdk_make(C.int32_t(family), C.uint64_t(number), u8(p.Grid[:]), u8(p.Solution[:]), u8(p.Layout[:])))
	return p
}

func (p *Puzzle) variant() int {
	if p.Family == familyRandom {
		return familyClassic
	}
	return p.Family
}

func (p *Puzzle) givens() int {
	n := 0
	for _, d := range p.Grid {
		if d != 0 {
			n++
		}
	}
	return n
}

// Grade 是解题引擎的评估结果。Level：1..6，0 表示连网推理也解不完，-1 表示不是唯一解。
type Grade struct {
	Level, Score, Hardest int
	Used                  [techCount]bool
}

func (p *Puzzle) grade() Grade {
	var info [3 + techCount]C.int32_t
	g := Grade{Level: int(C.sdk_grade(C.int32_t(p.variant()), u8(p.Layout[:]), u8(p.Grid[:]), &info[0]))}
	g.Score, g.Hardest = int(info[0]), int(info[1])
	for i := range g.Used {
		g.Used[i] = info[3+i] > 0
	}
	return g
}

// findNumber 从 start 起找一道指定难度的题。
func findNumber(family, level int, start uint64) uint64 {
	var n C.uint64_t
	var p Puzzle
	C.sdk_find(C.int32_t(family), C.int32_t(level), C.uint64_t(start&numberMask), 2000, &n,
		u8(p.Grid[:]), u8(p.Solution[:]), u8(p.Layout[:]), nil)
	return uint64(n)
}

func encodeSerial(family int, number uint64) string {
	var buf [C.SDK_SERIAL_CAP]C.char
	C.sdk_serial_encode(C.int32_t(family), C.uint64_t(number), &buf[0])
	return C.GoString(&buf[0])
}

var (
	errSerial  = errors.New("序列号格式不对，请检查是否输错")
	errVersion = errors.New("这个序列号来自其他版本的出题算法")
)

func decodeSerial(s string) (family int, number uint64, err error) {
	if len(s) > 40 {
		return 0, 0, errSerial
	}
	cs := C.CString(s)
	defer C.free(unsafe.Pointer(cs))
	var f C.int32_t
	var n C.uint64_t
	switch C.sdk_serial_decode(cs, &f, &n) {
	case 1:
		return int(f), uint64(n), nil
	case -1:
		return 0, 0, errVersion
	}
	return 0, 0, errSerial
}

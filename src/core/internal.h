/*
 * sudoku_core 的内部头文件：各模块共用的类型、常量和函数。对外接口见 ../sudoku_core.h。
 *
 * 模块（每个 .c 是一个独立的编译单元）：
 *   topo.c        拓扑：区域、同区格、杀手笼子；调用 rules.c 解析规则清单
 *   rules.c       规则变体：规则种类表、二元关系、多格约束、规则排除技巧、出题时长出规则
 *   solver.c      回溯求解：数解、随机终盘
 *   techniques.c  人工技巧（唯一数到笼子）、技巧顺序、定级
 *   chains.c      链、强制链、网推理
 *   generate.c    出题：题族 + 编号 → 题目
 *   serial.c      序列号编解码
 *   api.c         对外接口
 *
 * 约定：盘面 81 字节行优先，0 为空格；候选数位图 bit d 表示数字 d（ALL = 1..9）。
 * 结构体里的短名沿用整个项目的习惯：t 拓扑、b 回溯状态、s 解题状态、h 一步提示。
 */
#ifndef SUDOKU_CORE_INTERNAL_H_
#define SUDOKU_CORE_INTERNAL_H_

#include "../sudoku_core.h"

#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/* 内部函数不导出：动态库只暴露 sudoku_core.h 里标了 SDK_API 的接口 */
#if defined(__GNUC__) || defined(__clang__)
#pragma GCC visibility push(hidden)
#endif

#define ALL 0x3FEu
#define BIT(d) (1u << (d))
#define ODD_DIGITS 0x2AAu  /* 1 3 5 7 9 */
#define EVEN_DIGITS 0x154u /* 2 4 6 8 */

/* ───────── 小工具 ───────── */

static inline int pop16(unsigned v) {
  int n = 0;
  while (v) {
    v &= v - 1;
    n++;
  }
  return n;
}

/* 最低位的数字（v 非 0） */
static inline int low_digit(unsigned v) {
  int d = 0;
  while (!(v & 1u)) {
    v >>= 1;
    d++;
  }
  return d;
}

typedef struct {
  uint64_t w[2];
} Bits; /* 81 位的格集合 */

static inline void bits_set(Bits *b, int i) { b->w[i >> 6] |= (uint64_t)1 << (i & 63); }
static inline int bits_get(const Bits *b, int i) {
  return (int)((b->w[i >> 6] >> (i & 63)) & 1u);
}

/* 出题用的随机数：xorshift64*。序列一旦确定就不能改，否则同一编号会出不同的题 */
typedef struct {
  uint64_t s;
} Rng;

static inline void rng_seed(Rng *r, uint64_t seed) {
  uint64_t z = seed + 0x9E3779B97F4A7C15ULL;
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
  z ^= z >> 31;
  r->s = z ? z : 0x2545F4914F6CDD1DULL;
}

static inline uint64_t rng_next(Rng *r) {
  uint64_t x = r->s;
  x ^= x >> 12;
  x ^= x << 25;
  x ^= x >> 27;
  r->s = x;
  return x * 0x2545F4914F6CDD1DULL;
}

static inline int rng_int(Rng *r, int n) { return (int)((rng_next(r) >> 33) % (uint64_t)n); }

/* ───────── 规则变体（rules.c） ───────── */

#define RULE_MAX_ITEMS 160  /* 规则清单条目 */
#define RULE_MAX_CELLS 9    /* 一条规则最多的格数 */
#define RULE_MAX_PAIRS 480  /* 二元关系 */
#define RULE_MAX_RELS 16    /* 不同的关系种类（差 1、和为 10、至少大 k……） */
#define RULE_CELL_PAIRS 28  /* 每格参与的二元关系 */
#define RULE_CELL_MULTI 6   /* 每格参与的多格约束 */
#define RULE_CELL_XPEERS 8  /* 每格在区域之外的同区格（无马最多 8 个） */

/* 规则清单里的一条（一条线、一个点或一个盘外提示），格子按清单顺序 */
typedef struct {
  uint8_t kind, n, a, b;
  uint8_t cells[RULE_MAX_CELLS];
  uint16_t pair0, pair1; /* 这条规则拆出的二元关系 [pair0, pair1) */
  uint8_t multi;         /* 1：还要做多格可行性检查（箭头、连号、三明治、小杀手） */
} RuleItem;

/* 二元关系：两格的数字必须满足关系表 rel 中的一种 */
typedef struct {
  uint8_t cell[2];
  uint8_t rel;   /* RuleSet.rel 的下标 */
  int16_t item;  /* 来自规则清单的哪一条 */
} RulePair;

typedef struct {
  int invalid; /* 规则清单格式错误或超出容量：部分规则没有生效 */
  int nitem;
  RuleItem item[RULE_MAX_ITEMS];
  int npair;
  RulePair pair[RULE_MAX_PAIRS];
  /* 关系表：allow[r][s][d] 为第 s 端填 d 时另一端可填的数字；can[r][s] 为第 s 端可能填的数字 */
  int nrel;
  uint16_t rel_key[RULE_MAX_RELS];
  uint16_t allow[RULE_MAX_RELS][2][10];
  uint16_t can[RULE_MAX_RELS][2];
  uint16_t cell_mask[81]; /* 单格限制（奇偶），无限制为 ALL */
  uint8_t cell_npairs[81];
  uint16_t cell_pairs[81][RULE_CELL_PAIRS]; /* 关系编号 * 2 + 本格是第几端 */
  uint8_t cell_nmulti[81];
  uint8_t cell_multi[81][RULE_CELL_MULTI]; /* 多格约束的条目编号 */
  uint8_t cell_nxpeers[81];
  uint8_t cell_xpeers[81][RULE_CELL_XPEERS]; /* 区域之外的同区格（无马、无王） */
} RuleSet;

/* ───────── 拓扑（topo.c） ───────── */

typedef struct {
  int variant, nh;
  uint8_t hc[SDK_MAX_HOUSES][9];            /* 每个区域的 9 个格 */
  uint8_t nch[81], ch[81][5];               /* 每个格所属的区域 */
  uint8_t np[81], peer[81][SDK_MAX_PEERS];  /* 每个格的同区格（数字必须不同） */
  Bits pb[81];
  /* 杀手：笼子 */
  int ncage;
  uint8_t cage[81], csz[81], csum[81], ccell[81][9];
  uint16_t cmb[512], cmb_at[10][47]; /* 按（个数, 和）归类的数字组合 */
  RuleSet rules;                     /* 规则变体 */
} Topo;

void topo_build(Topo *t, int variant, const uint8_t *layout);
/* 把 b 加为 a 的同区格（无马、无王用）；已是同区格则忽略 */
void topo_add_peer(Topo *t, int a, int b);
int in_house(const Topo *t, int cell, int h);
/* 大小为 k、和为 s、且不含 used 中数字的所有组合的并集 */
unsigned combo_union(const Topo *t, int k, int s, unsigned used);

/* ───────── 回溯求解（solver.c） ───────── */

typedef struct {
  const Topo *t;
  uint8_t g[81];
  uint16_t used[SDK_MAX_HOUSES];
  uint16_t cused[81]; /* 杀手：笼内已用数字、剩余和、剩余格数 */
  int8_t csum[81], cleft[81];
  int count, limit;
  int prune;             /* 计数时额外用排除法剪枝；出题时必须关闭，否则会改变题目 */
  long nodes, max_nodes; /* max_nodes 为 0 表示不限 */
  uint8_t *sol;          /* 第一个解 */
  uint8_t *last;         /* 最后找到的解（可为空） */
  Rng *rng;
} BT;

unsigned bt_cand(const BT *b, int c);
void bt_put(BT *b, int c, int d);
int bt_init(BT *b, const Topo *t, const uint8_t *grid);
void bt_rec(BT *b);
/* max_nodes 非 0 且搜索超限时返回 -1 */
int solve_limited(const Topo *t, const uint8_t *grid, int limit, uint8_t *solution, Rng *rng,
                  long max_nodes);
int count_solutions(const Topo *t, const uint8_t *grid, int limit, uint8_t *solution);

/* ───────── 人工技巧（techniques.c、chains.c） ───────── */

#define MAXK 96 /* 链的节点上限 */

typedef struct {
  const Topo *t;
  uint8_t g[81];
  uint16_t c[81];
} St;

typedef struct {
  int tech, cell, digit;
  int ne;
  uint8_t ec[81];
  uint16_t em[81];
  int nc;
  uint8_t cc[81];
  uint16_t cm[81];
  int nh;
  uint8_t hs[8];
  int nk;
  int16_t kc[MAXK];
  uint8_t kd[MAXK], ko[MAXK];
  /* 网：每个分支的假设、是否矛盾，以及推出结论所必需的事件 */
  int nb;
  uint8_t bc[9], bd[9], bdead[9], bn[9];
  int8_t ec_[9][MAXK], ed_[9][MAXK], ek_[9][MAXK], er_[9][MAXK];
} Hint;

void h_reset(Hint *h, int tech);
void h_elim(Hint *h, int cell, unsigned mask);
void h_cause(Hint *h, int cell, unsigned mask);
void h_house(Hint *h, int hs);
void h_chain(Hint *h, int cell, int d, int on);
void st_auto(St *s);
/* 区域遍历顺序：先宫，再行、列，最后额外区域 */
int house_order(int i);

enum { CH_X = 0, CH_XY = 1, CH_ALL = 2 };
int t_chain(const St *s, Hint *h, int mode);
int t_forcing(const St *s, Hint *h);
int t_net(const St *s, Hint *h, int depth);
/* 规则排除（rules.c） */
int t_rule(const St *s, Hint *h);

/* 按由易到难的固定顺序找第一个命中的技巧；只尝试层级 ≤ max_tier 的 */
int find_hint(const St *s, Hint *h, int max_tier);
/* 用技巧引擎把题解完。返回用到的最高层级；解不完返回 0 */
int grade_grid(const Topo *t, const uint8_t *grid, int max_tier, int32_t *info);

/* ───────── 规则变体的其余入口（rules.c） ───────── */

/* 解析 layout 里的规则清单，写入 t->rules（topo_build 调用） */
void rules_parse(Topo *t, const uint8_t *layout);
/* 多格约束在给定各格可填数字时是否还有解 */
int rules_item_feasible(const RuleItem *it, const uint16_t *dom);
/* 标出违反规则的格（多格约束只在填满时检查） */
void rules_conflicts(const Topo *t, const uint8_t *grid, uint8_t *hit);
/* 规则变体出题：生成终盘 sol，并把从终盘长出的规则写进 layout */
void rules_make(int variant, Rng *rng, Topo *t, uint8_t *sol, uint8_t *layout);

/* ───────── 出题（generate.c）与序列号（serial.c） ───────── */

void shuffled_cells(Rng *rng, int *order);
/* 挖空后保留的提示数范围上限（入门、初级找题时用来要求题面松一些） */
int floor_high(int variant);
int make_puzzle(int family, uint64_t number, Topo *t, uint8_t *puz, uint8_t *sol, uint8_t *layout);
int valid_serial(int32_t family, uint64_t number);

#if defined(__GNUC__) || defined(__clang__)
#pragma GCC visibility pop
#endif

#endif /* SUDOKU_CORE_INTERNAL_H_ */

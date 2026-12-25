/* 实验：在现有引擎卡住后，用"假设 + 单元传播"把链组合成网，看能解开多少超纲题。
 *   cc -O2 -std=c99 -Isrc src/sudoku_core.c tool/nets.c -o build/nets
 *   build/nets <起始编号> <个数>      扫描标准数独，只统计超纲题
 *
 * 规则（每一条都只是把已知结论组合起来，结论均可回溯成链）：
 *   传播   假设某候选为真后，反复应用"格内只剩一个候选""区域内只剩一个位置"，
 *          直到不动或出现矛盾（某格无候选 / 某数字在区域内无位置）。
 *          与静态的强弱链不同，传播会动态用上三选一以上的约束。
 *   矛盾   假设 a 为真推出矛盾 ⇒ a 为假。
 *   格网   一格的每个候选分别假设为真，各分支都推出的结论必然成立。
 *   区域网 某数字在区域内的每个位置分别假设，同上。
 * 深度 k：分支内部的传播还可以再做深度 k-1 的矛盾检验。 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "sudoku_core.h"

#define ALL 0x3FEu
typedef struct {
  uint8_t g[81];
  uint16_t c[81];
} S;

static int nh;
static uint8_t H[SDK_MAX_HOUSES][9];
static uint8_t peers[81][20];

static int pop(unsigned v) {
  int n = 0;
  for (; v; v &= v - 1) n++;
  return n;
}
static int low(unsigned v) {
  int d = 0;
  while (!(v >> d & 1)) d++;
  return d;
}

static void place(S *s, int cell, int d) {
  int k;
  s->g[cell] = (uint8_t)d;
  s->c[cell] = 0;
  for (k = 0; k < 20; k++) s->c[peers[cell][k]] &= (uint16_t)~(1u << d);
}

/* 单元传播。返回 0 表示出现矛盾 */
static int propagate(S *s) {
  int moved = 1, i, h, d, k;
  while (moved) {
    moved = 0;
    for (i = 0; i < 81; i++) {
      if (s->g[i]) continue;
      if (!s->c[i]) return 0;
      if (pop(s->c[i]) == 1) {
        place(s, i, low(s->c[i]));
        moved = 1;
      }
    }
    for (h = 0; h < nh; h++)
      for (d = 1; d <= 9; d++) {
        int n = 0, at = -1, done = 0;
        for (k = 0; k < 9; k++) {
          int c = H[h][k];
          if (s->g[c] == d) done = 1;
          else if (!s->g[c] && (s->c[c] >> d & 1)) n++, at = c;
        }
        if (done) continue;
        if (n == 0) return 0;
        if (n == 1) {
          place(s, at, d);
          moved = 1;
        }
      }
  }
  return 1;
}

/* 假设 cell=d 后传播；depth>0 时在分支内继续做矛盾检验直到不动 */
static int branch(const S *in, int cell, int d, int depth, S *out);

/* 对每个候选做矛盾检验，删掉推出矛盾的。返回 -1 矛盾、0 不变、1 有删除 */
static int contradictions(S *s, int depth) {
  int i, d, any = 0;
  S tmp;
  for (i = 0; i < 81; i++)
    for (d = 1; d <= 9; d++) {
      if (s->g[i] || !(s->c[i] >> d & 1)) continue;
      if (!branch(s, i, d, depth, &tmp)) {
        s->c[i] &= (uint16_t)~(1u << d);
        any = 1;
        if (!propagate(s)) return -1;
      }
    }
  return any;
}

static int branch(const S *in, int cell, int d, int depth, S *out) {
  *out = *in;
  place(out, cell, d);
  if (!propagate(out)) return 0;
  while (depth > 0) {
    int r = contradictions(out, depth - 1);
    if (r < 0) return 0;
    if (r == 0) break;
  }
  return 1;
}

/* 把多个分支的共同结论并入 s。返回是否有新结论 */
static int merge(S *s, const S *b, int n) {
  int i, d, k, got = 0;
  for (i = 0; i < 81; i++) {
    unsigned keep = 0;
    if (s->g[i]) continue;
    for (k = 0; k < n; k++) keep |= b[k].g[i] ? 1u << b[k].g[i] : b[k].c[i];
    for (d = 1; d <= 9; d++)
      if ((s->c[i] >> d & 1) && !(keep >> d & 1)) s->c[i] &= (uint16_t)~(1u << d), got = 1;
  }
  return got;
}

/* 一轮网推理：矛盾、格网、区域网。返回是否有进展 */
static int nets(S *s, int depth) {
  S b[9];
  int i, d, h, k, n, r = contradictions(s, depth);
  if (r) return 1;
  for (i = 0; i < 81; i++) {
    if (s->g[i]) continue;
    for (n = 0, d = 1; d <= 9; d++)
      if (s->c[i] >> d & 1) n += branch(s, i, d, depth, &b[n]);
    if (merge(s, b, n)) return 1;
  }
  for (h = 0; h < nh; h++)
    for (d = 1; d <= 9; d++) {
      for (n = 0, k = 0; k < 9; k++) {
        int c = H[h][k];
        if (s->g[c] == d) break;
        if (!s->g[c] && (s->c[c] >> d & 1)) n += branch(s, c, d, depth, &b[n]);
      }
      if (k == 9 && merge(s, b, n)) return 1;
    }
  return 0;
}

/* 先用现有引擎推，卡住再上网；返回 1 解完 */
static int solve(S *s, int depth, int *net_steps) {
  int32_t out[SDK_HINT_CAP];
  uint16_t a[81];
  int i, k;
  for (;;) {
    int left = 0;
    for (i = 0; i < 81; i++) left += !s->g[i];
    if (!left) return 1;
    if (sdk_hint(0, 0, s->g, s->c, out, SDK_HINT_CAP) && out[0] < SDK_T_NET_CONTRA) {
      for (k = 0; k < out[3]; k++) s->c[out[8 + 2 * k]] &= (uint16_t)~out[9 + 2 * k];
      if (out[1] >= 0) {
        s->g[out[1]] = (uint8_t)out[2];
        sdk_auto_candidates(0, 0, s->g, a);
        for (i = 0; i < 81; i++) s->c[i] &= a[i];
      }
      continue;
    }
    if (!nets(s, depth)) return 0;
    ++*net_steps;
  }
}

int main(int argc, char **argv) {
  uint64_t start, n, i;
  int h, k, j, found = 0, solved[3] = {0}, wrong = 0, steps[3] = {0};
  double cost[3] = {0};
  uint8_t p[81], sol[81], lay[SDK_LAYOUT_SIZE];
  nh = sdk_topology(0, 0, &H[0][0]);
  for (i = 0; i < 81; i++) {
    int m = 0;
    for (h = 0; h < nh; h++)
      for (k = 0; k < 9; k++)
        if (H[h][k] == i)
          for (j = 0; j < 9; j++) {
            int q = H[h][j], dup = 0, t;
            for (t = 0; t < m; t++) dup |= peers[i][t] == q;
            if (q != (int)i && !dup) peers[i][m++] = (uint8_t)q;
          }
  }
  if (argc == 2 && strlen(argv[1]) == 81) { /* 单题：打印每个深度的结果 */
    S s;
    int d, net = 0;
    for (i = 0; i < 81; i++) p[i] = (uint8_t)(argv[1][i] >= '1' && argv[1][i] <= '9' ? argv[1][i] - '0' : 0);
    printf("唯一解：%s，引擎定级：%d\n", sdk_count_solutions(0, 0, p, 2, sol) == 1 ? "是" : "否", sdk_grade(0, 0, p, 0));
    for (d = 0; d < 3; d++) {
      clock_t t = clock();
      memcpy(s.g, p, 81);
      sdk_auto_candidates(0, 0, s.g, s.c);
      net = 0;
      k = solve(&s, d, &net);
      printf("深度 %d：%s，用了 %d 轮网，%.2f 秒%s\n", d, k ? "解完" : "卡住", net,
             (double)(clock() - t) / CLOCKS_PER_SEC, k && memcmp(s.g, sol, 81) ? "（答案错误！）" : "");
      if (k) break;
    }
    return 0;
  }
  if (argc != 3) return 1;
  start = strtoull(argv[1], 0, 10);
  n = strtoull(argv[2], 0, 10);
  for (i = start; i < start + n; i++) {
    sdk_make(0, i, p, sol, lay);
    if (sdk_grade(0, 0, p, 0) != 0) continue;
    found++;
    for (k = 0; k < 3; k++) {
      S s;
      clock_t t = clock();
      memcpy(s.g, p, 81);
      sdk_auto_candidates(0, 0, s.g, s.c);
      if (solve(&s, k, &steps[k])) {
        solved[k]++;
        if (memcmp(s.g, sol, 81)) wrong++;
        cost[k] += (double)(clock() - t) / CLOCKS_PER_SEC;
        break; /* 低深度能解的不再试更高深度 */
      }
      cost[k] += (double)(clock() - t) / CLOCKS_PER_SEC;
    }
  }
  printf("%d %d %d %d %d %d %d %d %.2f %.2f %.2f\n", found, solved[0], solved[1], solved[2], wrong,
         steps[0], steps[1], steps[2], cost[0], cost[1], cost[2]);
  return 0;
}

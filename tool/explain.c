/* 打印一道题的完整推导过程，链用"⇒"逐步写出。
 *   cc -O2 -std=c99 -Isrc src/sudoku_core.c tool/explain.c -o build/explain
 *   build/explain C1-TX3P-ARBM          按序列号
 *   build/explain 0 <81 位数字>          按玩法编号和题面（0 为空格） */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "sudoku_core.h"

static const char *kNames[SDK_T_COUNT] = {
    "", "多余候选数", "排除法", "唯一余数", "区块排除", "显性数对", "隐性数对", "显性三数组",
    "隐性三数组", "显性四数组", "隐性四数组", "X-Wing", "剑鱼", "水母", "XY-Wing", "XYZ-Wing",
    "唯一矩形", "全双值格", "单数链", "XY 链", "交替推理链", "强制链", "笼子组合", "45 法则",
    "笼子排列", "虚拟笼子", "矛盾网", "格网", "区域网", "嵌套网"};

static void lit(int cell, int d, int on) {
  printf("r%dc%d%s%d", cell / 9 + 1, cell % 9 + 1, on ? "=" : "≠", d);
}

int main(int argc, char **argv) {
  uint8_t g[81], sol[81], lay[SDK_LAYOUT_SIZE] = {0};
  uint16_t c[81], a[81];
  int32_t out[SDK_HINT_CAP], fam = 0, nb, step = 0, i, k, left = 0, used[SDK_T_COUNT] = {0};
  uint64_t num;
  if (argc == 2 && sdk_serial_decode(argv[1], &fam, &num) == 1 && fam < SDK_VARIANT_COUNT) {
    sdk_make(fam, num, g, sol, lay);
  } else if (argc == 3 && strlen(argv[2]) == 81) {
    fam = atoi(argv[1]);
    for (i = 0; i < 81; i++) g[i] = (uint8_t)(argv[2][i] >= '1' && argv[2][i] <= '9' ? argv[2][i] - '0' : 0);
    if (fam >= SDK_JIGSAW || sdk_count_solutions(fam, 0, g, 2, sol) != 1) {
      fputs("题目不是唯一解，或该玩法需要序列号\n", stderr);
      return 1;
    }
  } else {
    fputs("用法：explain <序列号> | explain <玩法> <81 位数字>\n", stderr);
    return 1;
  }
  sdk_auto_candidates(fam, lay, g, c);
  for (i = 0; i < 81; i++) left += !g[i];
  while (left) {
    int n = sdk_hint(fam, lay, g, c, out, SDK_HINT_CAP), ne, nc, nh, nk, p;
    if (!n) {
      printf("第 %d 步：现有规则推不下去了（还剩 %d 格），需要试探\n", step + 1, left);
      return 2;
    }
    step++;
    used[out[0]]++;
    ne = out[3], nc = out[4], nh = out[5], nk = out[6], nb = out[7];
    printf("%3d. %-10s ", step, kNames[out[0]]);
    if (out[1] >= 0) lit(out[1], out[2], 1);
    for (k = 0; k < ne; k++)
      for (i = 1; i <= 9; i++)
        if (out[8 + 2 * k + 1] & (1 << i)) {
          printf(" ");
          lit(out[8 + 2 * k], i, 0);
        }
    puts("");
    p = 8 + 2 * ne + 2 * nc + nh;
    if (nk) {
      printf("       ");
      for (k = 0; k < nk; k++, p += 3) {
        if (out[p] < 0) {
          printf("\n       ");
          continue;
        }
        if (k && out[p - 3] >= 0) printf(" ⇒ ");
        lit(out[p], out[p + 1], out[p + 2]);
      }
      puts("");
    }
    /* 网：逐个分支列出必需的推理 */
    for (k = 0; k < nb; k++) {
      int j, n = out[p + 3];
      printf("       分支 %d：假设 ", k + 1);
      lit(out[p], out[p + 1], 1);
      printf(out[p + 2] ? "，推出矛盾\n" : "\n");
      for (j = 0, p += 4; j < n; j++, p += 4) {
        static const char *kKind[] = {"假设", "唯一余数", "排除法", "再假设会矛盾", "矛盾：没有候选数", "矛盾：没有位置"};
        if (out[p + 2] == SDK_EV_ASSUME) continue;
        printf("         %-8s ", kKind[out[p + 2]]);
        if (out[p + 2] == SDK_EV_EMPTY) printf("r%dc%d 的候选全被删光", out[p] / 9 + 1, out[p] % 9 + 1);
        else if (out[p] >= 0) lit(out[p], out[p + 1], out[p + 2] != SDK_EV_SUB);
        if (out[p + 2] == SDK_EV_NOPLACE) printf("数字 %d 在区域 %d", out[p + 1], out[p + 3]);
        puts("");
      }
    }
    for (k = 0; k < ne; k++) c[out[8 + 2 * k]] &= (uint16_t)~out[8 + 2 * k + 1];
    if (out[1] >= 0) {
      g[out[1]] = (uint8_t)out[2];
      sdk_auto_candidates(fam, lay, g, a);
      for (i = 0; i < 81; i++) c[i] &= a[i];
      left--;
    }
  }
  printf("解完，共 %d 步。用到：", step);
  for (i = 1; i < SDK_T_COUNT; i++)
    if (used[i]) printf(" %s×%d", kNames[i], used[i]);
  puts("");
  return memcmp(g, sol, 81) != 0;
}

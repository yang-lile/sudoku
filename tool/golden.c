/* 生成 test/data/golden.txt：锁定"序列号 → 题目"。只在提升 SDK_GEN_VERSION 或新增题族时重新生成
 * （新增题族时旧的行必须一字不差）。
 *   cc -O2 -std=c99 -Isrc src/sudoku_core.c tool/golden.c -o build/golden && build/golden > test/data/golden.txt */
#include <stdio.h>
#include "sudoku_core.h"

int main(void) {
  static const uint64_t numbers[] = {0, 1, 123456789, 34359738367ULL};
  uint8_t p[81], s[81], lay[SDK_LAYOUT_SIZE];
  char text[SDK_SERIAL_CAP];
  int f, i, k;
  for (f = 0; f < SDK_FAMILY_COUNT; f++)
    for (i = 0; i < 4; i++) {
      unsigned h = 2166136261u;
      sdk_make(f, numbers[i], p, s, lay);
      sdk_serial_encode(f, numbers[i], text);
      printf("%s ", text);
      for (k = 0; k < 81; k++) putchar('0' + p[k]);
      putchar(' ');
      for (k = 0; k < 81; k++) putchar('0' + s[k]);
      /* 规则变体之前的题族只有 162 字节的 layout，保持旧的哈希口径 */
      for (k = 0; k < (f < SDK_ANTIKNIGHT ? SDK_ITEMS_AT : SDK_LAYOUT_SIZE); k++)
        h = (h ^ lay[k]) * 16777619u;
      printf(" %08x\n", h);
    }
  return 0;
}

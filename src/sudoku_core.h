/*
 * sudoku_core — 数独核心算法（C99，无第三方依赖）
 *
 * 功能：唯一解判定、随机出题、按人工技巧评估难度、给出下一步提示。
 * 所有接口都是无状态的纯函数，可在任意线程 / isolate 并发调用。
 *
 * 约定：
 *   - 盘面 grid：81 字节，行优先，0 表示空格，1..9 表示数字。
 *   - 候选数 cand：81 个 uint16，bit d (1<<d, d=1..9) 表示候选数 d。
 */
#ifndef SUDOKU_CORE_H_
#define SUDOKU_CORE_H_

#include <stdint.h>

#if defined(_WIN32)
#define SDK_API __declspec(dllexport)
#else
#define SDK_API __attribute__((visibility("default"))) __attribute__((used))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* 变体 */
enum {
  SDK_CLASSIC = 0,   /* 标准 */
  SDK_DIAGONAL = 1,  /* 对角线 */
  SDK_WINDOKU = 2,   /* 窗口 */
  SDK_CENTERDOT = 3, /* 中心点 */
  SDK_ASTERISK = 4,  /* 星型 */
  SDK_PERCENT = 5,   /* 百分号 */
  SDK_VARIANT_COUNT = 6
};

/* 技巧编号（sdk_hint / sdk_grade 返回） */
enum {
  SDK_T_NONE = 0,
  SDK_T_EXTRA_CANDIDATE = 1, /* 多余候选数 */
  SDK_T_HIDDEN_SINGLE = 2,   /* 隐式唯一数 */
  SDK_T_NAKED_SINGLE = 3,    /* 显式唯一数 */
  SDK_T_LOCKED = 4,          /* 区块摒除 */
  SDK_T_NAKED_PAIR = 5,
  SDK_T_HIDDEN_PAIR = 6,
  SDK_T_NAKED_TRIPLE = 7,
  SDK_T_HIDDEN_TRIPLE = 8,
  SDK_T_NAKED_QUAD = 9,
  SDK_T_HIDDEN_QUAD = 10,
  SDK_T_XWING = 11,
  SDK_T_SWORDFISH = 12,
  SDK_T_JELLYFISH = 13,
  SDK_T_XYWING = 14,
  SDK_T_XYZWING = 15,
  SDK_T_UNIQUE_RECT = 16, /* 唯一矩形（仅标准数独） */
  SDK_T_BUG = 17,         /* 全双值坟墓 +1（仅标准数独） */
  SDK_T_XCHAIN = 18,      /* 单数链 */
  SDK_T_XYCHAIN = 19,     /* 双值格链 */
  SDK_T_AIC = 20,         /* 交替推理链 */
  SDK_T_FORCING = 21,     /* 强制链（矛盾） */
  SDK_T_COUNT = 22
};

#define SDK_MAX_HOUSES 32
#define SDK_HINT_CAP 1024 /* sdk_hint 输出缓冲区建议容量（int32 个数） */

/* 返回该变体的区域数；houses 输出 n*9 个格号（前 27 个依次是 9 行、9 列、9 宫，
 * 之后是额外区域）。houses 需至少 SDK_MAX_HOUSES*9 字节。 */
SDK_API int32_t sdk_topology(int32_t variant, uint8_t *houses);

/* 数解的个数，最多数到 limit。solution 非空时写入找到的第一个解。 */
SDK_API int32_t sdk_count_solutions(int32_t variant, const uint8_t *grid,
                                    int32_t limit, uint8_t *solution);

/* 标出冲突格（同一区域内重复的数字）。返回冲突格数量。 */
SDK_API int32_t sdk_conflicts(int32_t variant, const uint8_t *grid,
                              uint8_t *bad);

/* 自动候选数：空格 = 1..9 去掉同区域已出现的数字；已填格为 0。 */
SDK_API void sdk_auto_candidates(int32_t variant, const uint8_t *grid,
                                 uint16_t *cand);

/* 评估难度。返回 1..5（入门..专家）；0 = 现有技巧解不完；-1 = 无解或多解。
 * info 非空时写入：[0] 难度分 [1] 用到的最难技巧 [2] 步数
 * [3..3+SDK_T_COUNT) 各技巧使用次数。info 至少 3+SDK_T_COUNT 个 int32。 */
SDK_API int32_t sdk_grade(int32_t variant, const uint8_t *grid, int32_t *info);

/* 生成一道指定难度（1..5）的唯一解题目。返回实际难度（极少数情况下与目标
 * 不同，此时返回最接近的）。info 同 sdk_grade，另外 info[3+SDK_T_COUNT] 为
 * 尝试次数，故 info 至少 4+SDK_T_COUNT 个 int32。 */
SDK_API int32_t sdk_generate(int32_t variant, int32_t level, uint64_t seed,
                             uint8_t *puzzle, uint8_t *solution, int32_t *info);

/* 找下一步提示（按由易到难的固定顺序，返回第一个命中的技巧）。
 * 返回写入 out 的 int32 个数，0 表示没有找到。布局：
 *   [0] 技巧编号  [1] 填数格(-1 表示无)  [2] 填入的数字
 *   [3] ne 删减条数  [4] nc 依据格条数  [5] nh 相关区域数  [6] nk 链节点数
 *   之后依次：ne×(格号, 要删的候选位图)、nc×(格号, 相关候选位图)、
 *   nh×区域号、nk×(格号, 数字, 真1/假0)；链中 (-1,0,0) 为两段的分隔。 */
SDK_API int32_t sdk_hint(int32_t variant, const uint8_t *grid,
                         const uint16_t *cand, int32_t *out, int32_t cap);

#ifdef __cplusplus
}
#endif

#endif /* SUDOKU_CORE_H_ */

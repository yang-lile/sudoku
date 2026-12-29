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
  SDK_JIGSAW = 6,    /* 锯齿：宫的形状由 layout 给出 */
  SDK_KILLER = 7,    /* 杀手：笼子及其和由 layout 给出 */
  /* 8 留给题族 SDK_FAMILY_RANDOM。以下是"规则变体"：标准规则之上再加一条规则，
   * 规则的具体位置（线、点、外提示）写在 layout 的规则清单里，见 SDK_ITEMS_AT。 */
  SDK_ANTIKNIGHT = 9,    /* 无马：象棋马步相隔的两格数字不同 */
  SDK_ANTIKING = 10,     /* 无王：斜向相邻的两格数字不同 */
  SDK_NONCONSEC = 11,    /* 非连续：上下左右相邻的两格不是连续数 */
  SDK_ODDEVEN = 12,      /* 奇偶：圆圈格为奇数，方块格为偶数 */
  SDK_KROPKI = 13,       /* 黑白点：白点两格差 1，黑点两格一个是另一个的 2 倍 */
  SDK_XV = 14,           /* XV：X 两格和为 10，V 两格和为 5 */
  SDK_INEQUALITY = 15,   /* 不等号：相邻两格的大小关系 */
  SDK_THERMO = 16,       /* 温度计：从球端起严格递增 */
  SDK_ARROW = 17,        /* 箭头：圆圈里的数等于箭身各格之和 */
  SDK_WHISPER = 18,      /* 耳语线：线上相邻两格相差至少 5 */
  SDK_RENBAN = 19,       /* 连号线：线上的数字是一组连续数，顺序任意 */
  SDK_SANDWICH = 20,     /* 三明治：行列外的数是该行列 1 和 9 之间各数之和 */
  SDK_LITTLEKILLER = 21, /* 小杀手：盘外箭头所指斜线上各数之和，可以重复 */
  SDK_VARIANT_COUNT = 22,
  SDK_CLASSIC_VARIANTS = 8 /* 0..7 是区域类变体 */
};

/* 题族：序列号的第一部分，与变体编号相同，题目保证唯一解；
 * SDK_FAMILY_RANDOM 是标准规则下随机摆放提示数的盘面，不保证有解，只用于统计。 */
enum { SDK_FAMILY_RANDOM = 8, SDK_FAMILY_COUNT = 22 };

/* 生成算法版本。同一版本内"题族 + 编号 → 题目"永远不变；改动任何会影响出题
 * 结果的代码（随机数、回溯顺序、挖空规则）都必须加 1。 */
#define SDK_GEN_VERSION 1
/* 定级引擎版本。改动技巧、层级或顺序会让统计口径变化，需要加 1。 */
#define SDK_GRADE_VERSION 2
#define SDK_LEVEL_MAX 6 /* 难度 1..6：入门、初级、中级、高级、专家、大师（需要网推理）；0 为超纲 */

#define SDK_NUMBER_BITS 35 /* 编号范围 0 .. 2^35-1（约 343 亿） */
#define SDK_SERIAL_CAP 16  /* 序列号字符串缓冲区，形如 C1-0000-03V7 */
#define SDK_SOLUTION_CAP 101 /* 随机盘面最多数到这么多个解 */

/* layout：锯齿、杀手和规则变体需要的附加数据，SDK_LAYOUT_SIZE 字节；其他变体可传 NULL。
 *   [0..80]    每格所属的宫（锯齿，0..8）或笼子（杀手，0..80）编号
 *   [81..161]  杀手：各笼子的和；锯齿：未使用，填 0
 *   [162..]    规则清单（规则变体）：一条接一条，每条为
 *              种类 SDK_R_*, 格数 n, 值 a, 值 b, n 个格号；种类为 0 表示结束。
 * 早期版本的 layout 只有 162 字节，读入时在后面补 0 即可。 */
#define SDK_LAYOUT_SIZE 1024
#define SDK_ITEMS_AT 162

/* 规则清单里的种类 */
enum {
  SDK_R_END = 0,
  SDK_R_ANTIKNIGHT = 1, /* 全盘，n = 0 */
  SDK_R_ANTIKING = 2,   /* 全盘，n = 0 */
  SDK_R_NONCONSEC = 3,  /* 全盘，n = 0 */
  SDK_R_ODD = 4,        /* 1 格 */
  SDK_R_EVEN = 5,       /* 1 格 */
  SDK_R_WHITE = 6,      /* 2 格，差为 1 */
  SDK_R_BLACK = 7,      /* 2 格，一个是另一个的 2 倍 */
  SDK_R_X = 8,          /* 2 格，和为 10 */
  SDK_R_V = 9,          /* 2 格，和为 5 */
  SDK_R_LESS = 10,      /* 2 格，第一格 < 第二格 */
  SDK_R_THERMO = 11,    /* 线，第一格是球端，严格递增 */
  SDK_R_ARROW = 12,     /* 第一格是圆圈，其余是箭身（按顺序），圆圈 = 箭身之和 */
  SDK_R_WHISPER = 13,   /* 线，相邻两格差 ≥ 5 */
  SDK_R_RENBAN = 14,    /* 线，数字是一组连续数 */
  SDK_R_SANDWICH = 15,  /* 9 格（一整行从左到右，或一整列从上到下），a = 1 与 9 之间的和 */
  SDK_R_LITTLEKILLER = 16, /* 斜线，第一格紧挨盘外的箭头，a = 各格之和 */
  SDK_R_KIND_COUNT = 17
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
  SDK_T_CAGE = 22,        /* 笼子组合（以下仅杀手） */
  SDK_T_RULE45 = 23,      /* 45 法则：只剩一格 */
  SDK_T_CAGE_PERM = 24,   /* 笼子排列：逐个排列验证 */
  SDK_T_VIRTUAL_CAGE = 25, /* 虚拟笼子：45 法则剩下多格 */
  SDK_T_NET_CONTRA = 26,  /* 矛盾网：假设为真推出矛盾 */
  SDK_T_CELL_NET = 27,    /* 格网：一格的每个候选数分别假设，取共同结论 */
  SDK_T_UNIT_NET = 28,    /* 区域网：一个数字在区域内的每个位置分别假设 */
  SDK_T_DEEP_NET = 29,    /* 嵌套网：分支内部还要再做一层矛盾检验 */
  SDK_T_RULE = 30,        /* 规则排除：变体规则（线、点、外提示）容不下的候选数 */
  SDK_T_COUNT = 31
};

#define SDK_MAX_HOUSES 32
#define SDK_HINT_CAP 4096 /* sdk_hint 输出缓冲区建议容量（int32 个数） */

/* 网推理分支里的事件类型（sdk_hint 输出） */
enum {
  SDK_EV_ASSUME = 0,   /* 假设 格=数字 */
  SDK_EV_NAKED = 1,    /* 格里只剩这个候选数 */
  SDK_EV_HIDDEN = 2,   /* 数字在区域 ref 里只剩这个位置 */
  SDK_EV_SUB = 3,      /* 再假设 格=数字 会推出矛盾，所以 格≠数字 */
  SDK_EV_EMPTY = 4,    /* 矛盾：格没有候选数 */
  SDK_EV_NOPLACE = 5   /* 矛盾：数字在区域 ref 里没有位置（格为 -1） */
};

/* 返回该变体的区域数；houses 输出 n*9 个格号（前 27 个依次是 9 行、9 列、9 宫，
 * 之后是额外区域）。houses 需至少 SDK_MAX_HOUSES*9 字节。 */
SDK_API int32_t sdk_topology(int32_t variant, const uint8_t *layout,
                             uint8_t *houses);

/* 每格的"同区格"（数字必须不同的格，含杀手笼子、无马、无王）。
 * out 至少 81*SDK_MAX_PEERS 字节，n 写入每格的个数。 */
#define SDK_MAX_PEERS 40
SDK_API void sdk_peers(int32_t variant, const uint8_t *layout, uint8_t *out, uint8_t *n);

/* layout 的规则清单能否完整生效：格式错误、格数不符或超出内部容量时返回 0
 * （此时其余接口会忽略出错的部分，题目可能不再唯一）。无规则的 layout 返回 1。 */
SDK_API int32_t sdk_layout_ok(int32_t variant, const uint8_t *layout);

/* 数解的个数，最多数到 limit。solution 非空时写入找到的第一个解。 */
SDK_API int32_t sdk_count_solutions(int32_t variant, const uint8_t *layout,
                                    const uint8_t *grid,
                                    int32_t limit, uint8_t *solution);

/* 标出冲突格（同一区域内重复的数字，或违反变体规则）。返回冲突格数量。 */
SDK_API int32_t sdk_conflicts(int32_t variant, const uint8_t *layout,
                              const uint8_t *grid, uint8_t *bad);

/* 自动候选数：空格 = 1..9 去掉同区域已出现的数字；已填格为 0。 */
SDK_API void sdk_auto_candidates(int32_t variant, const uint8_t *layout,
                                 const uint8_t *grid, uint16_t *cand);

/* 评估难度。返回 1..6（入门..大师）；0 = 连网推理也解不完；-1 = 无解或多解。
 * info 非空时写入：[0] 难度分 [1] 用到的最难技巧 [2] 步数
 * [3..3+SDK_T_COUNT) 各技巧使用次数。info 至少 3+SDK_T_COUNT 个 int32。 */
SDK_API int32_t sdk_grade(int32_t variant, const uint8_t *layout,
                          const uint8_t *grid, int32_t *info);

/* 由题族和编号得到题目，结果在所有平台上完全一致。
 * 返回解的个数：唯一解题族恒为 1；随机盘面为 0..SDK_SOLUTION_CAP（到上限即止）。
 * 参数非法返回 -1。solution 写入一个解（无解则全 0）；layout 至少 SDK_LAYOUT_SIZE 字节。 */
SDK_API int32_t sdk_make(int32_t family, uint64_t number, uint8_t *puzzle,
                         uint8_t *solution, uint8_t *layout);

/* 从编号 start 开始逐个查找难度为 level（1..SDK_LEVEL_MAX）的题，最多试 max_tries 个。
 * 入门、初级还会要求提示数不要太少。返回实际难度；没找到时返回试过的题里
 * 难度最接近的。*number 写入编号，info 同 sdk_grade（允许为空）。 */
SDK_API int32_t sdk_find(int32_t family, int32_t level, uint64_t start,
                         int32_t max_tries, uint64_t *number, uint8_t *puzzle,
                         uint8_t *solution, uint8_t *layout, int32_t *info);

/* 序列号编码（out 至少 SDK_SERIAL_CAP 字节，以 0 结尾）。成功返回 1。 */
SDK_API int32_t sdk_serial_encode(int32_t family, uint64_t number, char *out);

/* 序列号解码，忽略大小写、空格和连字符。返回 1 成功；0 格式错误或校验位不符；
 * -1 格式正确但版本不是 SDK_GEN_VERSION。 */
SDK_API int32_t sdk_serial_decode(const char *text, int32_t *family, uint64_t *number);

/* 找下一步提示（按由易到难的固定顺序，返回第一个命中的技巧）。
 * 返回写入 out 的 int32 个数，0 表示没有找到。布局：
 *   [0] 技巧编号  [1] 填数格(-1 表示无)  [2] 填入的数字
 *   [3] ne 删减条数  [4] nc 依据格条数  [5] nh 相关区域数  [6] nk 链节点数
 *   [7] nb 网的分支数
 *   之后依次：ne×(格号, 要删的候选位图)、nc×(格号, 相关候选位图)、
 *   nh×区域号、nk×(格号, 数字, 真1/假0)；链中 (-1,0,0) 为两段的分隔；
 *   nb×分支：(假设格, 假设数字, 是否矛盾, 事件数 n) + n×(格, 数字, SDK_EV_*, 区域)。
 *   分支只列出推出结论所必需的事件，按发生顺序排列，最后一个就是结论或矛盾。 */
SDK_API int32_t sdk_hint(int32_t variant, const uint8_t *layout,
                         const uint8_t *grid, const uint16_t *cand, int32_t *out, int32_t cap);

#ifdef __cplusplus
}
#endif

#endif /* SUDOKU_CORE_H_ */

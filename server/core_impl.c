/* 直接编译 App 使用的同一份 C 核心，保证同一个序列号在两边得到同一道题。
 * 注意：go 的构建缓存不跟踪包目录以外的文件，改过 ../src 后要用 go build -a。 */
#include "../src/sudoku_core.c"

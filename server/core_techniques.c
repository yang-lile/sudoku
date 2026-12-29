/* 编译 App 使用的同一份 C 核心（每个模块一个文件，各自是独立的编译单元），保证同一个序列号在两边得到同一道题。
 * 注意：go 的构建缓存不跟踪包目录以外的文件，改过 ../src 后要用 go build -a。 */
#include "../src/core/techniques.c"

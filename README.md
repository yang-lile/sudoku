# 数独

C 语言算法核心 + Flutter（Material Design 3）界面，支持 Android、iOS、macOS、Windows、Linux。

- 题目全部现场生成，保证唯一解，没有内置题库。
- 难度由解题引擎评估：解完整道题必须用到的最难技巧决定等级。
- 提示引擎有 21 种技巧，包含 X-Chain、XY 链、AIC、强制链，链会画在盘面上。
- 6 种玩法：标准、对角线、窗口、中心点、星形、百分号。

## 结构

| 路径 | 内容 |
| --- | --- |
| `src/sudoku_core.{h,c}` | 算法核心，纯 C99，无全局状态 |
| `hook/build.dart` | 构建钩子，自动为各平台编译 C 代码并打包 |
| `lib/src/core/` | FFI 绑定与 Dart 封装 |
| `lib/src/game/` | 对局状态与交互逻辑 |
| `lib/src/data/` | 设置、存档、成绩、文案 |
| `lib/src/ui/` | 页面与棋盘绘制 |
| `tool/core_test.c` | C 核心的批量自测（命中率、耗时、正确性） |

## 运行

```bash
fvm flutter run -d macos          # 或其他设备
fvm flutter test                  # 单元与界面测试
fvm flutter test integration_test -d <设备 id>

# C 核心自测，参数为每个玩法每个难度的题数
cc -O2 -std=c99 -Isrc src/sudoku_core.c tool/core_test.c -o build/core_test && build/core_test 100
```

各平台需要本机的 C 编译器：macOS/iOS 用 Xcode，Android 用 NDK，Windows 用 Visual Studio 的
"使用 C++ 的桌面开发"，Linux 用 clang 或 gcc。

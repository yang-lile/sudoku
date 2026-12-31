# 数独

C 语言算法核心 + Flutter（Material Design 3）界面，支持 Android、iOS、macOS、Windows、Linux。
安装包在 [Releases](https://github.com/yang-lile/sudoku/releases)（iOS 需自行编译）。

<p>
  <img src="promo/images/home.webp" width="24%" alt="首页">
  <img src="promo/images/chain.webp" width="24%" alt="链的分步讲解">
  <img src="promo/images/killer.webp" width="24%" alt="杀手数独">
  <img src="promo/images/thermo.webp" width="24%" alt="温度计">
</p>

- **序列号**：形如 `C1-0000-03V7`，一个序列号固定对应一道题，在任何设备上结果相同。没有内置题库。
- **难度**由解题引擎评估：解完整道题必须用到的最难技巧决定等级。共 6 级：入门、初级、中级、高级、专家、大师（需要网推理）；连网推理也推不完的记为“超纲”。
- **提示**有 29 种技巧，包含 X-Chain、XY 链、AIC、强制链和四种网推理（矛盾网、格网、区域网、嵌套网）。每次提示都按“条件 → 结论”分步讲解，盘面上逐步画出用到的区域、候选数、链和网的每个分支。
- **技巧示例**：帮助页里每种技巧都能“看例子”，回放到一道真题里用得上它的那一步再逐步讲解。示例由 `tool/examples.c` 生成，改了出题或技巧引擎后要重新生成（测试会提示）。
- **玩法**：共 21 种，标准之外有 7 种区域拓展和 13 种规则变体，见下表。
- **种子站**（`server/`）：扫描编号空间，用网页和 App 实时公布分布，并登记解题署名。

## 序列号

`玩法字母 + 算法版本 - 8 位编码`，编码含 35 位编号（约 343 亿个）和 5 位校验。

| 类别 | 玩法（括号里是序列号字母） |
| --- | --- |
| 标准 | 标准（C） |
| 区域拓展 | 对角线（D）、窗口（W）、中心点（M）、星形（A）、百分号（P）、锯齿（J）、杀手（K） |
| 规则变体 | 无马（N）、无王（G）、非连续（F）、奇偶（E）、黑白点（B）、XV（X）、不等号（Q）、温度计（T）、箭头（V）、耳语线（H）、连号线（Z）、三明治（S）、小杀手（Y） |
| 仅统计用 | 随机摆放（R），不保证有解 |

`test/data/golden.txt` 锁定了"序列号 → 题目"。改动出题代码后如果这个测试失败，必须提升
`SDK_GEN_VERSION`，否则已经发布的序列号会指向别的题。

## 结构

| 路径 | 内容 |
| --- | --- |
| `src/sudoku_core.h` | 算法核心的对外接口，纯 C99，无全局状态 |
| `src/core/` | 核心实现，按模块分文件，模块说明见 `internal.h` 开头 |
| `hook/build.dart` | 构建钩子，自动为各平台编译 C 代码并打包 |
| `lib/src/core/` | FFI 绑定与 Dart 封装 |
| `lib/src/game/` | 对局状态与交互逻辑 |
| `lib/src/data/` | 设置、存档、成绩、文案 |
| `lib/src/ui/` | 页面与棋盘绘制 |
| `server/` | 种子站（Go），见 [server/README.md](server/README.md) |
| `tool/explain.c` | 打印一道题的完整推导过程（含每条链） |
| `tool/nets.c` | 实验：把链组合成网（假设 + 传播），统计能解开多少超纲题 |
| `tool/examples.c` | 为每种技巧找示例局面，生成 `lib/src/data/examples.dart` |
| `tool/core_test.c` | C 核心的批量自测（命中率、耗时、正确性） |

## 运行

```bash
fvm flutter run -d macos          # 或其他设备
fvm flutter test                  # 单元与界面测试
fvm flutter test integration_test -d <设备 id>

# C 核心自测，参数为每个玩法每个难度的题数
cc -O2 -std=c99 -Isrc src/core/*.c tool/core_test.c -o build/core_test && build/core_test 100        # 加第二个参数（如 quick）跳过较慢的按难度查找

# 重新生成技巧示例（约 1 分钟）
cc -O2 -std=c99 -Isrc src/core/*.c tool/examples.c -o build/examples && build/examples > lib/src/data/examples.dart

# 正式打包时指定种子站地址（调试版默认连 http://localhost:8787，也可在设置里改）
fvm flutter build apk --dart-define=SUDOKU_SERVER=https://你的域名
```

各平台需要本机的 C 编译器：macOS/iOS 用 Xcode，Android 用 NDK，Windows 用 Visual Studio 的
"使用 C++ 的桌面开发"，Linux 用 clang 或 gcc。

## 发版

推送 `v*` 标签即自动发版（`.github/workflows/release.yml`）：先跑分析、测试、种子站测试和 C 核心的 ASan/UBSan 自测（约 40 分钟），
再并行构建 Android（通用 APK 与 arm64 APK）、Windows、macOS、Linux 和种子站服务端（Linux x64），
全部成功后创建 GitHub Release，附上产物和 `SHA256SUMS.txt`。

```bash
# 改 pubspec.yaml 的 version 后
git tag v1.0.1 && git push origin v1.0.1
```

- 版本号取自标签，构建号取自 Actions 运行序号。
- 种子站地址取自仓库变量 `SUDOKU_SERVER`，不设时正式版需要在设置里手动填写。
- 安卓发版签名：本地读 `android/key.properties`（不进仓库），CI 读仓库 Secrets
  `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。
  两处都没有时退回调试密钥。密钥一旦丢失，已安装的用户无法覆盖升级。
- macOS 包没有签名和公证，首次打开需要右键 → 打开；iOS 需要开发者证书，没有放进流程。

提交 PR 时会自动跑同一套测试（`.github/workflows/test.yml`），其中内存检查的题数较少，约 10 分钟。

## 许可证

[MIT](LICENSE)

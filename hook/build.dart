// 构建钩子：把 src/sudoku_core.c 编译成各平台的动态库并随应用打包。
// Android / iOS / macOS / Windows / Linux 都走这一份配置。
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final builder = CBuilder.library(
      name: 'sudoku_core',
      // 与 lib/src/core/bindings.dart 中 @Native 的默认资源 id 对应
      assetName: 'src/core/bindings.dart',
      sources: ['src/sudoku_core.c'],
      includes: ['src'],
      flags: [
        // 源码是 UTF-8（含中文注释），MSVC 在中文系统上默认按 GBK 解析
        if (input.config.code.targetOS == OS.windows) '/utf-8',
      ],
    );
    await builder.run(input: input, output: output);
  });
}

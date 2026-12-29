// 构建钩子：把 src/core/ 下的 C 核心编译成各平台的动态库并随应用打包。
// Android / iOS / macOS / Windows / Linux 都走这一份配置。
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    // src/core/ 下每个 .c 是一个模块；新增模块无需改这里
    final core = Directory.fromUri(input.packageRoot.resolve('src/core/'));
    final sources = [
      for (final f in core.listSync())
        if (f is File && f.path.endsWith('.c'))
          'src/core/${f.uri.pathSegments.last}',
    ]..sort();
    // 目录本身（增删模块时重跑）和头文件也算依赖；.c 文件由 CBuilder 登记
    output.dependencies.addAll([
      core.uri,
      input.packageRoot.resolve('src/core/internal.h'),
      input.packageRoot.resolve('src/sudoku_core.h'),
    ]);
    final builder = CBuilder.library(
      name: 'sudoku_core',
      // 与 lib/src/core/bindings.dart 中 @Native 的默认资源 id 对应
      assetName: 'src/core/bindings.dart',
      sources: sources,
      includes: ['src'],
      flags: [
        // 源码是 UTF-8（含中文注释），MSVC 在中文系统上默认按 GBK 解析
        if (input.config.code.targetOS == OS.windows) '/utf-8',
      ],
    );
    await builder.run(input: input, output: output);
  });
}

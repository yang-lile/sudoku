// 读取系统主题色：安卓 12+ 用壁纸色板的主色，macOS / Windows / Linux 用系统强调色。
// iOS 不提供，返回 null。
import 'dart:ui';

import 'package:dynamic_color/dynamic_color.dart';

Future<Color?> readSystemSeed() async {
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette != null) return Color(palette.primary.get(40));
  } catch (_) {}
  try {
    return await DynamicColorPlugin.getAccentColor();
  } catch (_) {
    return null;
  }
}

// 盘面的语义色。与主题色无关：主题色只管界面外框。
//
// 盘面上的几类标记会同时出现，必须两两分得开（包括色弱）。按色板校验，
// 同时出现又两两可分的色相最多三种，所以只用三种色相，其余靠形状区分：
//   蓝   你填的数字、同数字高亮、你画的草稿链
//   琥珀 提示的依据与链
//   红   要删去的候选数、填错与冲突
// 假设推出的数不占色相：用中性色加空心描边。
// 校验结果（色差为 OKLab ×100，所有两两组合）：
//   浅色 #257de0 / #c98a00 / #dc3c3d：色弱最差 8.8，正常色觉最差 17.6
//   深色 #519ced / #f2a600 / #eb6263：色弱最差 13.8，正常色觉最差 18.7
import 'package:material_ui/material_ui.dart';

class BoardColors {
  const BoardColors._({
    required this.user,
    required this.onUser,
    required this.clue,
    required this.clueFill,
    required this.onClue,
    required this.bad,
    required this.onBad,
    required this.ink,
    required this.muted,
    required this.surface,
  });

  /// 你填的数字、同数字高亮、草稿
  final Color user, onUser;

  /// 提示依据与链：线条与文字用 clue，圆底用 clueFill
  final Color clue, clueFill, onClue;

  /// 删去、出错
  final Color bad, onBad;

  /// 题面数字、假设推出的数
  final Color ink;

  /// 候选数
  final Color muted;
  final Color surface;

  static BoardColors of(ColorScheme s) => s.brightness == Brightness.light
      ? BoardColors._(
          user: const Color(0xFF257DE0),
          onUser: Colors.white,
          clue: const Color(0xFFC98A00),
          clueFill: const Color(0xFFF2A600),
          onClue: const Color(0xFF1F1A10),
          bad: const Color(0xFFDC3C3D),
          onBad: Colors.white,
          ink: s.onSurface,
          muted: s.onSurfaceVariant,
          surface: s.surfaceContainerLowest,
        )
      : BoardColors._(
          user: const Color(0xFF519CED),
          onUser: const Color(0xFF0B1A2E),
          clue: const Color(0xFFF2A600),
          clueFill: const Color(0xFFF2A600),
          onClue: const Color(0xFF1F1A10),
          bad: const Color(0xFFEB6263),
          onBad: const Color(0xFF2A0A0A),
          ink: s.onSurface,
          muted: s.onSurfaceVariant,
          surface: s.surfaceContainerLowest,
        );

  /// 在盘面底色上叠一层淡色
  Color tint(Color c, double a) =>
      Color.alphaBlend(c.withValues(alpha: a), surface);
}

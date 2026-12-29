// 规则变体的盘面元素：线、点、奇偶形状、盘外提示。
//
// 配色沿用 board_colors.dart 的约定：盘面上同时出现的标记最多用三种色相
// （蓝、琥珀、红），所以规则元素一律用中性灰，靠形状区分：
//   温度计   粗灰带 + 球端圆
//   连号线   更宽、更淡的灰带
//   耳语线   细灰线
//   箭头     空心圆 + 细线 + 箭头
//   奇 / 偶  灰圆 / 灰方块垫在格底
//   黑白点   边中点的实心 / 空心小圆；XV 与不等号同在边中点
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import 'board_colors.dart';

Offset _center(int c, double cs) =>
    Offset((c % 9 + 0.5) * cs, (c ~/ 9 + 0.5) * cs);

/// 线、奇偶底纹、箭头：画在格子底色之上、数字之下
void paintRuleUnder(
  Canvas canvas,
  Rules rules,
  BoardColors k,
  double cs, {
  bool mini = false,
}) {
  Color shade(double a) => k.tint(k.ink, a);
  for (final it in rules.items) {
    final pts = [for (final c in it.cells) _center(c, cs)];
    switch (it.kind) {
      case RuleKind.odd:
        canvas.drawCircle(pts[0], cs * 0.40, Paint()..color = shade(0.10));
      case RuleKind.even:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: pts[0],
              width: cs * 0.80,
              height: cs * 0.80,
            ),
            Radius.circular(cs * 0.08),
          ),
          Paint()..color = shade(0.10),
        );
      case RuleKind.thermo:
        _band(canvas, pts, cs * 0.28, shade(0.16));
        canvas.drawCircle(pts[0], cs * 0.36, Paint()..color = shade(0.16));
      case RuleKind.renban:
        _band(canvas, pts, cs * 0.40, shade(0.11));
      case RuleKind.whisper:
        _band(canvas, pts, cs * (mini ? 0.16 : 0.13), shade(0.42));
      case RuleKind.arrow:
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..color = shade(0.50)
          ..strokeWidth = math.max(cs * 0.04, 0.8)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final r = cs * 0.40;
        canvas.drawCircle(pts[0], r, pen);
        if (pts.length < 2) break;
        final first = pts[1] - pts[0];
        final path = Path()
          ..moveTo(
            pts[0].dx + first.dx / first.distance * r,
            pts[0].dy + first.dy / first.distance * r,
          );
        for (final p in pts.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, pen);
        final a = pts[pts.length - 2], b = pts.last;
        final u = (b - a) / (b - a).distance, n = Offset(-u.dy, u.dx);
        final head = cs * 0.16;
        canvas.drawLine(b, b - u * head + n * head * 0.8, pen);
        canvas.drawLine(b, b - u * head - n * head * 0.8, pen);
      case RuleKind.sandwich || RuleKind.littleKiller:
        // 缩略图放不下盘外的数，用一条淡线示意被提示的行 / 斜线
        if (mini) _band(canvas, pts, cs * 0.30, shade(0.14));
      default:
        break;
    }
  }
  if (mini) _miniGlobal(canvas, rules, k, cs);
}

/// 全盘规则在缩略图上的示意：中心格与它受约束的格
void _miniGlobal(Canvas canvas, Rules rules, BoardColors k, double cs) {
  final kinds = rules.items.map((e) => e.kind).toSet();
  final List<(int, int)> moves;
  if (kinds.contains(RuleKind.antiKnight)) {
    moves = const [
      (1, 2),
      (2, 1),
      (-1, 2),
      (-2, 1),
      (1, -2),
      (2, -1),
      (-1, -2),
      (-2, -1),
    ];
  } else if (kinds.contains(RuleKind.antiKing)) {
    moves = const [(1, 1), (1, -1), (-1, 1), (-1, -1)];
  } else if (kinds.contains(RuleKind.nonConsecutive)) {
    moves = const [(0, 1), (1, 0), (0, -1), (-1, 0)];
  } else {
    return;
  }
  final fill = Paint();
  canvas.drawRect(
    Rect.fromLTWH(4 * cs, 4 * cs, cs, cs),
    fill..color = k.tint(k.ink, 0.45),
  );
  for (final (dr, dc) in moves) {
    canvas.drawRect(
      Rect.fromLTWH((4 + dc) * cs, (4 + dr) * cs, cs, cs),
      fill..color = k.tint(k.ink, 0.16),
    );
  }
}

void _band(Canvas canvas, List<Offset> pts, double width, Color color) {
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..color = color
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final path = Path()..moveTo(pts[0].dx, pts[0].dy);
  for (final p in pts.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(path, pen);
}

/// 边上的标记（黑白点、XV、不等号）：画在网格线之上
void paintRuleOver(
  Canvas canvas,
  Rules rules,
  BoardColors k,
  double cs,
  TextPainter Function(String text, Color color, double size) label,
) {
  for (final it in rules.items) {
    if (it.cells.length != 2) continue;
    final a = _center(it.cells[0], cs), b = _center(it.cells[1], cs);
    final m = (a + b) / 2;
    switch (it.kind) {
      case RuleKind.white || RuleKind.black:
        final r = cs * 0.11;
        canvas.drawCircle(
          m,
          r,
          Paint()..color = it.kind == RuleKind.black ? k.ink : k.surface,
        );
        canvas.drawCircle(
          m,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = k.ink
            ..strokeWidth = math.max(cs * 0.03, 0.8),
        );
      case RuleKind.x || RuleKind.v:
        final tp = label(it.kind == RuleKind.x ? 'X' : 'V', k.ink, cs * 0.46);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: m,
              width: tp.width + cs * 0.08,
              height: tp.height + cs * 0.02,
            ),
            Radius.circular(cs * 0.05),
          ),
          Paint()..color = k.surface,
        );
        tp.paint(canvas, m - Offset(tp.width / 2, tp.height / 2));
      case RuleKind.less:
        // 尖口指向较小的数（第一格）
        final u = (b - a) / (b - a).distance, n = Offset(-u.dy, u.dx);
        final w = cs * 0.09, h = cs * 0.13;
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..color = k.ink
          ..strokeWidth = math.max(cs * 0.045, 1)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final tip = m - u * w;
        canvas.drawPath(
          Path()
            ..moveTo((m + u * w + n * h).dx, (m + u * w + n * h).dy)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo((m + u * w - n * h).dx, (m + u * w - n * h).dy),
          pen,
        );
      default:
        break;
    }
  }
}

/// 盘外提示所需的留白（以格宽计）
const double kOutsideMargin = 0.8;

/// 带盘外提示的棋盘：四周留白画三明治 / 小杀手的数，child 是正方形的棋盘本身。
/// 没有盘外提示时原样返回 child，盘面几何不变。
class RuleFrame extends StatelessWidget {
  const RuleFrame({
    super.key,
    required this.rules,
    required this.child,
    this.focus = const {},
  });

  final Rules rules;
  final Widget child;

  /// 讲解中正在说明的格：对应的盘外提示加亮
  final Set<int> focus;

  @override
  Widget build(BuildContext context) {
    if (!rules.hasOutside) return child;
    return LayoutBuilder(
      builder: (context, box) {
        final side = box.biggest.shortestSide;
        final cs = side / (9 + 2 * kOutsideMargin);
        return CustomPaint(
          painter: _OutsidePainter(
            rules,
            Theme.of(context).colorScheme,
            Theme.of(context).textTheme.bodyMedium?.fontFamily,
            focus,
          ),
          child: Padding(
            padding: EdgeInsets.all(cs * kOutsideMargin),
            child: child,
          ),
        );
      },
    );
  }
}

class _OutsidePainter extends CustomPainter {
  _OutsidePainter(this.rules, this.scheme, this.fontFamily, this.focus);
  final Rules rules;
  final ColorScheme scheme;
  final String? fontFamily;
  final Set<int> focus;

  @override
  void paint(Canvas canvas, Size size) {
    final k = BoardColors.of(scheme);
    final cs = size.shortestSide / (9 + 2 * kOutsideMargin);
    final o = cs * kOutsideMargin;
    Offset at(double r, double c) =>
        Offset(o + (c + 0.5) * cs, o + (r + 0.5) * cs);
    void text(String s, Offset p, bool hot) {
      final tp = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: hot ? k.clue : k.ink,
            fontFamily: fontFamily,
            fontSize: cs * 0.42,
            height: 1,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }

    for (final it in rules.items) {
      final hot = it.cells.isNotEmpty && focus.containsAll(it.cells);
      if (it.kind == RuleKind.sandwich && it.cells.length == 9) {
        final row = it.cells[0] ~/ 9 == it.cells[1] ~/ 9;
        final p = row
            ? at((it.cells[0] ~/ 9).toDouble(), -0.5 - kOutsideMargin / 2)
            : at(-0.5 - kOutsideMargin / 2, (it.cells[0] % 9).toDouble());
        text('${it.a}', p, hot);
      } else if (it.kind == RuleKind.littleKiller && it.cells.length >= 2) {
        final r0 = it.cells[0] ~/ 9, c0 = it.cells[0] % 9;
        final dr = it.cells[1] ~/ 9 - r0, dc = it.cells[1] % 9 - c0;
        // 盘外那一格的中心，再往外收一点，留出箭头
        final p = at(r0 - dr * 0.95, c0 - dc * 0.95);
        final u = Offset(dc.toDouble(), dr.toDouble()) / math.sqrt2;
        text('${it.a}', p - u * cs * 0.12, hot);
        final pen = Paint()
          ..color = hot ? k.clue : k.ink.withValues(alpha: 0.7)
          ..strokeWidth = math.max(cs * 0.035, 1)
          ..strokeCap = StrokeCap.round;
        final s = p + u * cs * 0.28, e = p + u * cs * 0.50;
        final n = Offset(-u.dy, u.dx) * cs * 0.07;
        canvas.drawLine(s, e, pen);
        canvas.drawLine(e, e - u * cs * 0.1 + n, pen);
        canvas.drawLine(e, e - u * cs * 0.1 - n, pen);
      }
    }
  }

  @override
  bool shouldRepaint(_OutsidePainter old) =>
      old.rules != rules || old.scheme != scheme || old.focus != focus;
}

/// 首页缩略图用的示意规则（不是真实题目）
Rules sampleRules(int variant) {
  final l = Uint8List(kLayoutSize);
  var at = kItemsAt;
  void put(RuleKind kind, List<int> cells, [int a = 0]) {
    l[at++] = kind.index;
    l[at++] = cells.length;
    l[at++] = a;
    l[at++] = 0;
    for (final c in cells) {
      l[at++] = c;
    }
  }

  switch (variant) {
    case kAntiKnight:
      put(RuleKind.antiKnight, []);
    case kAntiKing:
      put(RuleKind.antiKing, []);
    case kNonConsecutive:
      put(RuleKind.nonConsecutive, []);
    case kOddEven:
      for (final c in [10, 24, 40, 56, 70]) {
        put(RuleKind.odd, [c]);
      }
      for (final c in [16, 30, 50, 64]) {
        put(RuleKind.even, [c]);
      }
    case kKropki:
      put(RuleKind.white, [20, 21]);
      put(RuleKind.black, [30, 39]);
      put(RuleKind.white, [50, 51]);
      put(RuleKind.black, [58, 67]);
      put(RuleKind.white, [14, 23]);
    case kXV:
      put(RuleKind.x, [20, 21]);
      put(RuleKind.v, [39, 48]);
      put(RuleKind.x, [51, 52]);
      put(RuleKind.v, [59, 60]);
    case kInequality:
      put(RuleKind.less, [20, 21]);
      put(RuleKind.less, [39, 30]);
      put(RuleKind.less, [52, 51]);
      put(RuleKind.less, [59, 68]);
      put(RuleKind.less, [15, 24]);
    case kThermo:
      put(RuleKind.thermo, [10, 19, 28, 29, 30]);
      put(RuleKind.thermo, [70, 60, 51, 42]);
    case kArrow:
      put(RuleKind.arrow, [20, 30, 40, 50]);
      put(RuleKind.arrow, [64, 65, 66]);
    case kWhisper:
      put(RuleKind.whisper, [9, 19, 29, 39, 49, 59, 69]);
      put(RuleKind.whisper, [16, 25, 34]);
    case kRenban:
      put(RuleKind.renban, [11, 12, 13, 14]);
      put(RuleKind.renban, [47, 56, 65]);
    case kSandwich:
      put(RuleKind.sandwich, [for (var i = 0; i < 9; i++) 36 + i], 15);
      put(RuleKind.sandwich, [for (var i = 0; i < 9; i++) i * 9 + 6], 8);
    case kLittleKiller:
      put(RuleKind.littleKiller, [for (var i = 0; i < 7; i++) i * 10 + 2], 30);
      put(RuleKind.littleKiller, [for (var i = 0; i < 6; i++) 75 - i * 8], 20);
  }
  return Rules(variant, l);
}

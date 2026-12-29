// 棋盘绘制。只负责画，不持有状态。
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../game/draft.dart';
import '../game/explain.dart';
import 'board_colors.dart';
import 'rule_paint.dart';

/// 候选数在盘面上的中心（cs 为格子边长）
Offset candCenter(Rules rules, int cell, int digit, double cs) {
  final top = rules.isKiller ? cs * 0.23 : 0.0,
      side = rules.isKiller ? cs * 0.06 : 0.0;
  final x =
      cell % 9 * cs + side + ((digit - 1) % 3 + 0.5) * (cs - 2 * side) / 3;
  final y =
      cell ~/ 9 * cs + top + ((digit - 1) ~/ 3 + 0.5) * (cs - top - side) / 3;
  return Offset(x, y);
}

/// 点在哪个候选数上：返回 (格, 数字)；格内没有候选数时数字为 0。
/// 只在格内已有的候选数里选离手指最近的，小屏上也容易点中。
(int, int) candAt(Rules rules, Offset pos, double cs, Uint16List cand) {
  final col = (pos.dx / cs).floor().clamp(0, 8);
  final row = (pos.dy / cs).floor().clamp(0, 8);
  final cell = row * 9 + col;
  var best = 0, dist = double.infinity;
  for (var d = 1; d <= 9; d++) {
    if (cand[cell] & (1 << d) == 0) continue;
    final e = (candCenter(rules, cell, d, cs) - pos).distanceSquared;
    if (e < dist) {
      dist = e;
      best = d;
    }
  }
  return (cell, best);
}

class BoardPainter extends CustomPainter {
  BoardPainter({
    required this.scheme,
    required this.grid,
    required this.puzzle,
    this.cand,
    required this.rules,
    this.selected = -1,
    this.focusDigit = 0,
    this.peers,
    this.conflicts = const {},
    this.wrong = const {},
    this.step,
    this.highlightSame = true,
    this.mini = false,
    this.fontFamily,
  });

  final ColorScheme scheme;
  final Uint8List grid;
  final Uint8List puzzle;
  final Uint16List? cand;
  final Rules rules;
  final int selected;
  final int focusDigit;

  /// 选中格的同区格（为空则不高亮）
  final Set<int>? peers;
  final Set<int> conflicts;
  final Set<int> wrong;

  /// 正在讲解的一步提示
  final ExplainStep? step;
  final bool highlightSame;

  /// 缩略图模式：不画候选数，线条更细
  final bool mini;
  final String? fontFamily;

  static final Map<(int, int, int, bool, String?), TextPainter> _cache = {};

  TextPainter _text(int digit, Color color, double size, bool bold) {
    final key = (digit, color.toARGB32(), (size * 8).round(), bold, fontFamily);
    final hit = _cache[key];
    if (hit != null) return hit;
    if (_cache.length > 600) _cache.clear();
    final tp = TextPainter(
      text: TextSpan(
        text: '$digit',
        style: TextStyle(
          color: color,
          fontFamily: fontFamily,
          fontSize: size,
          height: 1,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return _cache[key] = tp;
  }

  TextPainter _label(String text, Color color, double size) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontFamily: fontFamily,
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w700,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  Offset _candCenter(int cell, int digit, double cs) =>
      candCenter(rules, cell, digit, cs);

  /// 杀手的笼子：虚线轮廓，左上角写和
  void _paintCages(Canvas canvas, double cs) {
    final pen = Paint()
      ..color = scheme.onSurfaceVariant
      ..strokeWidth = mini ? 0.5 : 1;
    final inset = cs * 0.06, dash = math.max(cs * 0.07, 1.5);
    void line(Offset a, Offset b) {
      final v = b - a, n = v.distance;
      for (var d = 0.0; d < n; d += dash * 2) {
        canvas.drawLine(
          a + v * (d / n),
          a + v * (math.min(d + dash, n) / n),
          pen,
        );
      }
    }

    final labelled = <int>{};
    for (var c = 0; c < 81; c++) {
      final id = rules.cageOf(c), x = c % 9 * cs, y = c ~/ 9 * cs;
      double edge(bool inGrid, int other) =>
          inGrid && rules.cageOf(other) == id ? 0 : inset;
      final l = edge(c % 9 > 0, c - 1), r = edge(c % 9 < 8, c + 1);
      final t = edge(c > 8, c - 9), b = edge(c < 72, c + 9);
      if (l > 0) line(Offset(x + l, y + t), Offset(x + l, y + cs - b));
      if (r > 0) {
        line(Offset(x + cs - r, y + t), Offset(x + cs - r, y + cs - b));
      }
      if (t > 0) line(Offset(x + l, y + t), Offset(x + cs - r, y + t));
      if (b > 0) {
        line(Offset(x + l, y + cs - b), Offset(x + cs - r, y + cs - b));
      }
      if (labelled.add(id) && !mini) {
        final tp = _text(rules.cageSum(id), scheme.onSurface, cs * 0.2, true);
        final o = Offset(x + cs * 0.1, y + cs * 0.03);
        // 垫一块底色，盖住笼子的虚线，避免和数字重叠
        canvas.drawRect(
          o & Size(tp.width + 2, tp.height),
          Paint()..color = scheme.surfaceContainerLowest,
        );
        tp.paint(canvas, o + const Offset(1, 0));
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final cs = side / 9;
    final fill = Paint();
    Rect cellRect(int c) => Rect.fromLTWH(c % 9 * cs, c ~/ 9 * cs, cs, cs);

    final radius = Radius.circular(mini ? 4 : 12);
    final board = RRect.fromRectAndRadius(
      Offset.zero & Size(side, side),
      radius,
    );
    canvas.save();
    canvas.clipRRect(board);
    canvas.drawRect(
      board.outerRect,
      fill..color = scheme.surfaceContainerLowest,
    );

    final k = BoardColors.of(scheme), kc = k;
    final h = step;
    final hintCells = {
      for (final i in h?.houses ?? const <int>[]) ...rules.houses[i],
    };
    for (var c = 0; c < 81; c++) {
      Color? bg;
      if (rules.extraCells.contains(c)) {
        bg = k.tint(k.ink, 0.07);
      }
      if (!mini) {
        if (peers != null && peers!.contains(c)) {
          bg = Color.alphaBlend(k.ink.withValues(alpha: 0.06), bg ?? k.surface);
        }
        if (highlightSame && focusDigit != 0 && grid[c] == focusDigit) {
          bg = k.tint(k.user, 0.22);
        }
        if (hintCells.contains(c)) {
          bg = Color.alphaBlend(
            k.clueFill.withValues(alpha: 0.16),
            bg ?? k.surface,
          );
        }
        if (c == selected) bg = k.tint(k.user, 0.32);
        if (h != null && h.place == c) bg = k.tint(k.clueFill, 0.38);
        if (h != null && h.bad.contains(c)) bg = k.tint(k.bad, 0.22);
        if (conflicts.contains(c) || wrong.contains(c)) {
          bg = k.tint(k.bad, c == selected ? 0.34 : 0.2);
        }
      }
      if (bg != null) canvas.drawRect(cellRect(c), fill..color = bg);
      // 讲解里"不能填"的格画斜线
      if (h != null && h.blocked.contains(c)) {
        final r = cellRect(c).deflate(cs * 0.12);
        final pen = Paint()
          ..color = k.bad.withValues(alpha: 0.6)
          ..strokeWidth = cs * 0.04
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(r.topLeft, r.bottomRight, pen);
      }
    }

    paintRuleUnder(canvas, rules, k, cs, mini: mini);

    // 数字与候选数
    final big = cs * 0.60, small = cs * (rules.isKiller ? 0.21 : 0.25);
    final dot = cs * (rules.isKiller ? 0.115 : 0.15);
    for (var c = 0; c < 81; c++) {
      final d = grid[c];
      final center = cellRect(c).center;
      if (d != 0) {
        final given = puzzle[c] != 0;
        final bad = conflicts.contains(c) || wrong.contains(c);
        final color = bad && !given
            ? k.bad
            : given
            ? k.ink
            : k.user;
        final tp = _text(d, color, big, given);
        tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
      } else if (h != null && h.place == c) {
        final tp = _text(h.placeDigit, k.clue, big, true);
        tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
      } else if (h != null && h.placed.containsKey(c)) {
        // 分支里假想填上的数字：中性色加虚线框，不占色相
        final tp = _text(
          h.placed[c]!,
          k.ink.withValues(alpha: 0.75),
          big,
          false,
        );
        tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
        final box = cellRect(c).deflate(cs * 0.1);
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cs * 0.03
          ..color = k.ink.withValues(alpha: 0.55);
        const n = 6;
        for (final (a, b) in [
          (box.topLeft, box.topRight),
          (box.topRight, box.bottomRight),
          (box.bottomRight, box.bottomLeft),
          (box.bottomLeft, box.topLeft),
        ]) {
          for (var i = 0; i < n; i++) {
            canvas.drawLine(
              Offset.lerp(a, b, (i + 0.2) / n)!,
              Offset.lerp(a, b, (i + 0.8) / n)!,
              pen,
            );
          }
        }
      } else if (!mini && cand != null && cand![c] != 0) {
        final m = cand![c];
        final elim = h?.elims[c] ?? 0;
        final cause = h?.marks[c] ?? 0;
        final gone = h?.struck[c] ?? 0;
        for (var k = 1; k <= 9; k++) {
          if (m & (1 << k) == 0) continue;
          final o = _candCenter(c, k, cs);
          Color color = kc.muted;
          if (gone & (1 << k) != 0) {
            color = kc.muted.withValues(alpha: 0.35);
            final tp = _text(k, color, small, false);
            tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
            canvas.drawLine(
              o - Offset(dot, -dot),
              o + Offset(dot, -dot),
              Paint()
                ..color = kc.bad
                ..strokeWidth = cs * 0.035,
            );
            continue;
          }
          if (elim & (1 << k) != 0) {
            canvas.drawCircle(o, dot, fill..color = kc.bad);
            color = kc.onBad;
          } else if (cause & (1 << k) != 0) {
            canvas.drawCircle(o, dot, fill..color = kc.clueFill);
            color = kc.onClue;
          } else if (highlightSame && k == focusDigit) {
            canvas.drawCircle(o, dot, fill..color = kc.user);
            color = kc.onUser;
          }
          final tp = _text(k, color, small, false);
          tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
        }
      }
    }

    // 网格线
    final thin = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = mini ? 0.5 : 1;
    final thick = Paint()
      ..color = scheme.outline
      ..strokeWidth = mini ? 1 : 2.2;
    // 宫的边界由规则决定（锯齿的宫不是 3×3），先画细线再画粗线
    for (final pass in [thin, thick]) {
      for (var c = 0; c < 81; c++) {
        final r = cellRect(c);
        if (c % 9 < 8 &&
            (rules.boxOf[c] != rules.boxOf[c + 1]) == (pass == thick)) {
          canvas.drawLine(r.topRight, r.bottomRight, pass);
        }
        if (c < 72 &&
            (rules.boxOf[c] != rules.boxOf[c + 9]) == (pass == thick)) {
          canvas.drawLine(r.bottomLeft, r.bottomRight, pass);
        }
      }
    }
    if (rules.isKiller) _paintCages(canvas, cs);
    paintRuleOver(canvas, rules, k, cs, _label);
    canvas.restore();
    canvas.drawRRect(
      board.deflate(thick.strokeWidth / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = scheme.outline
        ..strokeWidth = thick.strokeWidth,
    );

    // 讲解里描边强调的格
    if (h != null && !mini) {
      final pen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.06
        ..color = k.clue;
      for (final c in h.focus) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            cellRect(c).deflate(cs * 0.05),
            Radius.circular(cs * 0.12),
          ),
          pen,
        );
      }
    }

    // 链：强关系（假→真）画实线，弱关系（真→假）画细线
    if (h != null && !mini) {
      for (final chain in h.paths) {
        for (var i = 0; i + 1 < chain.length; i++) {
          final a = chain[i], b = chain[i + 1];
          final strong = !a.on && b.on;
          final p = Paint()
            ..color = k.clue.withValues(alpha: strong ? 1 : 0.8)
            ..strokeWidth = strong ? cs * 0.07 : cs * 0.035
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(
            _candCenter(a.cell, a.digit, cs),
            _candCenter(b.cell, b.digit, cs),
            p,
          );
        }
        for (final n in chain) {
          final o = _candCenter(n.cell, n.digit, cs);
          final ring = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = cs * 0.03
            ..color = k.clue;
          canvas.drawCircle(o, dot, ring);
          if (n.on) {
            canvas.drawCircle(o, dot, fill..color = k.clueFill);
          }
          final tp = _text(n.digit, n.on ? k.onClue : k.clue, small, true);
          if (grid[n.cell] == 0) {
            tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant BoardPainter old) => true;
}

/// 推理草稿：玩家画的链、标记的假设、连线起点。画在盘面之上。
class DraftPainter extends CustomPainter {
  DraftPainter({
    required this.scheme,
    required this.rules,
    required this.links,
    required this.ok,
    required this.marks,
    required this.anchor,
    this.faded = false,
  });

  final ColorScheme scheme;
  final Rules rules;
  final List<DraftLink> links;

  /// 每条链是否成立（与 links 一一对应）
  final List<bool> ok;
  final Map<int, bool> marks;
  final int anchor;

  /// 查看推导结果时，草稿退到背景
  final bool faded;

  @override
  void paint(Canvas canvas, Size size) {
    final cs = size.width / 9, dot = cs * 0.15;
    final k = BoardColors.of(scheme);
    final alpha = faded ? 0.3 : 1.0;
    Offset at(int id) => candCenter(rules, candCell(id), candDigit(id), cs);

    for (var i = 0; i < links.length; i++) {
      final l = links[i];
      final color = (ok[i] ? k.user : k.bad).withValues(alpha: alpha);
      final strong = l.kind == LinkKind.strong;
      final pen = Paint()
        ..color = color
        ..strokeWidth = strong ? cs * 0.07 : cs * 0.04
        ..strokeCap = StrokeCap.round;
      var a = at(l.a), b = at(l.b);
      final v = b - a, n = v.distance;
      if (n < 1) continue;
      // 线从圆圈边上出发，不压住数字
      a += v * (dot / n);
      b -= v * (dot / n);
      final len = n - 2 * dot;
      if (strong) {
        canvas.drawLine(a, b, pen);
      } else {
        // 弱链画虚线
        final dash = cs * 0.12, u = v / n;
        for (var d = 0.0; d < len; d += dash * 1.8) {
          canvas.drawLine(a + u * d, a + u * math.min(d + dash, len), pen);
        }
      }
    }

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = cs * 0.035;
    final ends = {
      for (final l in links) ...[l.a, l.b],
    };
    for (final id in ends) {
      canvas.drawCircle(
        at(id),
        dot,
        ring..color = k.user.withValues(alpha: alpha),
      );
    }

    final fill = Paint();
    marks.forEach((id, on) {
      final o = at(id);
      if (on) {
        // 假设为真：实心
        canvas.drawCircle(
          o,
          dot * 1.1,
          fill..color = k.user.withValues(alpha: 0.85 * alpha),
        );
      } else {
        // 假设为假：红圈加斜线
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = cs * 0.04
          ..color = k.bad.withValues(alpha: alpha);
        canvas.drawCircle(o, dot * 1.1, pen);
        canvas.drawLine(
          o + Offset(-dot * 0.8, dot * 0.8),
          o + Offset(dot * 0.8, -dot * 0.8),
          pen,
        );
      }
    });

    if (anchor >= 0) {
      final o = at(anchor);
      canvas.drawCircle(
        o,
        dot * 1.6,
        fill..color = k.user.withValues(alpha: 0.25),
      );
      canvas.drawCircle(
        o,
        dot * 1.15,
        ring
          ..color = k.user
          ..strokeWidth = cs * 0.05,
      );
    }
  }

  @override
  bool shouldRepaint(covariant DraftPainter old) => true;
}

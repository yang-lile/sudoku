// 配色预览：用一道真题的局面，把盘面上用到的语义色同时画出来，并逐一标注。
import 'package:material_ui/material_ui.dart';

import '../game/explain.dart';
import 'board.dart';
import 'board_colors.dart';
import 'example_page.dart';

class ThemePreview extends StatefulWidget {
  const ThemePreview({super.key});

  @override
  State<ThemePreview> createState() => _ThemePreviewState();
}

class _ThemePreviewState extends State<ThemePreview> {
  /// 交替推理链的示例：有链、有依据、有可删去的候选数
  late final TechniqueExample? ex = TechniqueExample.load(20);

  late final ExplainStep? step = () {
    final ex = this.ex;
    if (ex == null) return null;
    final h = ex.hint;
    final used = {
      for (final c in h.chains) ...c.map((n) => n.cell),
      ...h.eliminations.keys,
    };
    // 找一个与链无关的空格，放一个"假设的数"
    var virtual = -1;
    for (var c = 80; c >= 0; c--) {
      if (ex.grid[c] == 0 && !used.contains(c)) {
        virtual = c;
        break;
      }
    }
    return ExplainStep(
      '',
      paths: h.chains,
      marks: h.causes,
      elims: h.eliminations,
      focus: {if (h.chains.isNotEmpty) h.chains.first.first.cell},
      placed: {if (virtual >= 0) virtual: ex.puzzle.solution[virtual]},
    );
  }();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ex = this.ex;
    if (ex == null) return const SizedBox.shrink();
    final k = BoardColors.of(scheme);
    Widget legend(
      Color color,
      String label, {
      bool dot = false,
      bool hollow = false,
    }) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: hollow ? null : color,
            border: hollow ? Border.all(color: color, width: 1.5) : null,
            shape: dot ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: dot ? null : BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: text.labelMedium)),
      ],
    );
    final board = AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: BoardPainter(
          scheme: scheme,
          fontFamily: text.bodyMedium?.fontFamily,
          grid: ex.grid,
          puzzle: ex.puzzle.puzzle,
          cand: ex.cand,
          rules: ex.puzzle.rules,
          step: step,
        ),
      ),
    );
    final legends = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        legend(k.ink, '题面数字'),
        legend(k.user, '你填的数字'),
        legend(k.clueFill, '提示依据与链', dot: true),
        legend(k.bad, '可删去的候选数', dot: true),
        legend(k.ink.withValues(alpha: 0.55), '假设的数', hollow: true),
      ],
    );
    return Card.outlined(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.all(12),
        // 盘面和图例并排，压低高度：选颜色时预览始终留在屏幕上
        child: LayoutBuilder(
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: (box.maxWidth - 140).clamp(150.0, 260.0),
                child: board,
              ),
              const SizedBox(width: 12),
              Expanded(child: legends),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一个主题色选项：名字 + 它生成的主色、次色、第三色色条
class SeedChoice extends StatelessWidget {
  const SeedChoice({
    super.key,
    required this.name,
    required this.preview,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String name;
  final String? subtitle;

  /// 选中这个颜色后会得到的配色；null 表示不可用
  final ColorScheme? preview;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = preview;
    return Semantics(
      button: true,
      selected: selected,
      label: '主题色 $name',
      child: Material(
        color: selected ? scheme.secondaryContainer : scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? scheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 22,
                  child: p == null
                      ? Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: scheme.outlineVariant),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Row(
                            children: [
                              for (final c in [
                                p.primary,
                                p.primaryContainer,
                                p.secondaryContainer,
                              ])
                                Expanded(
                                  child: ColoredBox(
                                    color: c,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  style: text.labelLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : null,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: text.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

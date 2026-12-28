// 技巧示例：回放一道题到用得上这个技巧的那一步，再逐步讲解。
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../data/examples.dart';
import '../data/labels.dart';
import '../game/explain.dart';
import 'board.dart';

/// 示例局面：题目、当时的盘面与候选数、这一步的提示和讲解
class TechniqueExample {
  TechniqueExample._(this.puzzle, this.grid, this.cand, this.hint, this.steps);

  final GeneratedPuzzle puzzle;
  final Uint8List grid;
  final Uint16List cand;
  final SudokuHint hint;
  final List<ExplainStep> steps;

  /// 没有示例或回放结果对不上时返回 null
  static TechniqueExample? load(int technique) {
    final e = kTechniqueExamples[technique];
    if (e == null) return null;
    final (serial, steps) = e;
    final d = SudokuCore.decodeSerial(serial);
    if (d.error != null) return null;
    final p = SudokuCore.makeSync(d.family, d.number);
    final r = SudokuCore.replay(p.rules, p.puzzle, steps);
    if (r == null) return null;
    final h = SudokuCore.hint(p.rules, r.grid, r.cand);
    if (h == null || h.technique != technique) return null;
    return TechniqueExample._(
      p,
      r.grid,
      r.cand,
      h,
      explainHint(h, p.rules, r.grid, r.cand),
    );
  }
}

class ExamplePage extends StatefulWidget {
  const ExamplePage({super.key, required this.technique});
  final int technique;

  @override
  State<ExamplePage> createState() => _ExamplePageState();
}

class _ExamplePageState extends State<ExamplePage> {
  late final TechniqueExample? ex = TechniqueExample.load(widget.technique);
  int i = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ex = this.ex;
    return Scaffold(
      appBar: AppBar(title: Text(kTechniqueNames[widget.technique])),
      body: SafeArea(
        child: ex == null
            ? const Center(child: Text('这个技巧暂时没有示例'))
            : LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth > box.maxHeight * 1.1;
                  final step = ex.steps[i];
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
                        focusDigit: 0,
                        step: step,
                      ),
                    ),
                  );
                  final panel = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${kVariantNames[ex.puzzle.rules.variant]} · ${ex.puzzle.serial}',
                        style: text.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: (i + 1) / ex.steps.length,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                step.conclusion
                                    ? '结论'
                                    : '第 ${i + 1} / ${ex.steps.length - 1} 步',
                                style: text.titleSmall?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                step.text,
                                style: text.bodyLarge?.copyWith(
                                  fontWeight: step.conclusion
                                      ? FontWeight.w600
                                      : null,
                                ),
                              ),
                              if (i == 0) ...[
                                const SizedBox(height: 8),
                                Text(
                                  kTechniqueHelp[widget.technique],
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: i > 0 ? () => setState(() => i--) : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                            label: const Text('上一步'),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: i < ex.steps.length - 1
                                ? () => setState(() => i++)
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                            label: const Text('下一步'),
                          ),
                        ],
                      ),
                    ],
                  );
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              board,
                              const SizedBox(width: 24),
                              Expanded(child: panel),
                            ],
                          )
                        : Column(
                            children: [
                              board,
                              const SizedBox(height: 16),
                              Expanded(child: panel),
                            ],
                          ),
                  );
                },
              ),
      ),
    );
  }
}

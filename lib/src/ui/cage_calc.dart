// 组合速算：几个不同的数字凑出一个和，有哪些组合。杀手数独的笼子、箭头的箭身都用得上。
import 'package:material_ui/material_ui.dart';

import '../game/cage_math.dart';

/// 打开速算面板。[cells]、[sum] 为初始的格数与和，[include] 为初始的必含数字（位图）。
/// [possible] 非空时，不在其中的组合按"盘面上已不可能"显示。
Future<void> showCageCalculator(
  BuildContext context, {
  int cells = 3,
  int? sum,
  int include = 0,
  Set<int>? possible,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => CageCalculator(
      cells: cells,
      sum: sum,
      include: include,
      possible: possible,
    ),
  );
}

class CageCalculator extends StatefulWidget {
  const CageCalculator({
    super.key,
    this.cells = 3,
    this.sum,
    this.include = 0,
    this.possible,
  });

  final int cells;
  final int? sum;
  final int include;
  final Set<int>? possible;

  @override
  State<CageCalculator> createState() => _CageCalculatorState();
}

class _CageCalculatorState extends State<CageCalculator> {
  late int _n = widget.cells.clamp(1, 9);
  late int _sum = (widget.sum ?? (minSum(_n) + maxSum(_n)) ~/ 2).clamp(
    minSum(_n),
    maxSum(_n),
  );
  late int _include = widget.include;
  int _exclude = 0;

  /// 盘面上的可能组合只对应最初的格数与和；改动后不再适用
  bool get _onBoard =>
      widget.possible != null && _n == widget.cells && _sum == widget.sum;

  void _setCount(int n) => setState(() {
    _n = n;
    _sum = _sum.clamp(minSum(n), maxSum(n));
  });

  void _setSum(int s) => setState(() => _sum = s.clamp(minSum(_n), maxSum(_n)));

  /// 数字键依次切换：不限 → 必含 → 排除 → 不限
  void _cycle(int d) => setState(() {
    final b = 1 << d;
    if (_include & b != 0) {
      _include &= ~b;
      _exclude |= b;
    } else if (_exclude & b != 0) {
      _exclude &= ~b;
    } else {
      _include |= b;
    }
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final combos = cageCombos(_n, _sum, include: _include, exclude: _exclude);
    final live = _onBoard
        ? combos.where(widget.possible!.contains).toList()
        : combos;
    final s = comboSummary(live);
    final lo = minSum(_n), hi = maxSum(_n);

    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(t, style: text.titleSmall),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('组合速算', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                '几个互不相同的数字（1–9）凑出一个和，有哪些组合',
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              label('格数'),
              Row(
                children: [
                  for (var n = 1; n <= 9; n++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: _DigitToggle(
                          digit: n,
                          state: n == _n ? 1 : 0,
                          semantics: '$n 格${n == _n ? '，已选' : ''}',
                          onTap: () => _setCount(n),
                        ),
                      ),
                    ),
                ],
              ),
              label('和（$lo–$hi）'),
              Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: '减 1',
                    onPressed: _sum > lo ? () => _setSum(_sum - 1) : null,
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  Expanded(
                    child: Slider(
                      value: _sum.toDouble(),
                      min: lo.toDouble(),
                      max: hi.toDouble(),
                      divisions: hi > lo ? hi - lo : null,
                      label: '$_sum',
                      onChanged: hi > lo ? (v) => _setSum(v.round()) : null,
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: '加 1',
                    onPressed: _sum < hi ? () => _setSum(_sum + 1) : null,
                    icon: const Icon(Icons.add_rounded),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      '$_sum',
                      textAlign: TextAlign.end,
                      style: text.headlineSmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              label('数字（点击切换：必含 / 排除）'),
              Row(
                children: [
                  for (var d = 1; d <= 9; d++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: _DigitToggle(
                          digit: d,
                          state: _include & (1 << d) != 0
                              ? 1
                              : _exclude & (1 << d) != 0
                              ? -1
                              : 0,
                          onTap: () => _cycle(d),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                live.isEmpty
                    ? '没有组合'
                    : _onBoard && live.length < combos.length
                    ? '${live.length} 种组合（另有 ${combos.length - live.length} 种与盘面矛盾）'
                    : '${live.length} 种组合',
                style: text.titleMedium,
              ),
              if (live.isNotEmpty) ...[
                const SizedBox(height: 8),
                _SummaryLine(title: '必含', mask: s.all),
                _SummaryLine(title: '可能', mask: s.any),
                _SummaryLine(title: '不会出现', mask: 0x3FE & ~s.any),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in combos)
                    _ComboChip(
                      mask: m,
                      dead: _onBoard && !widget.possible!.contains(m),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DigitToggle extends StatelessWidget {
  const _DigitToggle({
    required this.digit,
    required this.state,
    required this.onTap,
    this.semantics,
  });

  final int digit;

  /// 读屏文字；默认读作"数字 必含 / 排除 / 不限"
  final String? semantics;

  /// 1 必含，-1 排除，0 不限
  final int state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (state) {
      1 => (scheme.primary, scheme.onPrimary),
      -1 => (scheme.surfaceContainerHighest, scheme.outline),
      _ => (scheme.surfaceContainerHigh, scheme.onSurface),
    };
    return Semantics(
      button: true,
      label:
          '$digit ${state == 1
              ? '必含'
              : state == -1
              ? '排除'
              : '不限'}',
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: Text(
                '$digit',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: fg,
                  decoration: state == -1 ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.title, required this.mask});
  final String title;
  final int mask;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              title,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            mask == 0 ? '—' : comboText(mask).split('').join(' '),
            style: text.bodyLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _ComboChip extends StatelessWidget {
  const _ComboChip({required this.mask, this.dead = false});
  final int mask;
  final bool dead;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: dead ? null : scheme.secondaryContainer,
        border: dead ? Border.all(color: scheme.outlineVariant) : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        comboText(mask),
        semanticsLabel: '${comboText(mask)}${dead ? '，与盘面矛盾' : ''}',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: dead ? scheme.outline : scheme.onSecondaryContainer,
          decoration: dead ? TextDecoration.lineThrough : null,
          letterSpacing: 2,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

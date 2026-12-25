import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/labels.dart';
import '../data/station.dart';
import '../data/store.dart';
import 'new_game.dart';
import 'settings_page.dart';

/// 由易到难；超纲（0）放最后
const List<int> _levelOrder = [1, 2, 3, 4, 5, 6, 0];
const List<String> _kindNames = ['无解', '唯一解', '2–100 个解', '超过 100 个解'];

String _count(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _pct(int a, int b) {
  if (a == 0 || b == 0) return '0%';
  final p = a / b * 100;
  return p < 0.01 ? '<0.01%' : '${p.toStringAsFixed(p < 1 ? 2 : 1)}%';
}

class _Series {
  const _Series(this.label, this.color, this.value);
  final String label;
  final Color color;
  final int Function(List<int> row) value;
}

/// 种子站：今日种子、实时分布、最近署名。
class StationPage extends StatefulWidget {
  const StationPage({super.key, required this.store});

  final AppStore store;

  @override
  State<StationPage> createState() => _StationPageState();
}

class _StationPageState extends State<StationPage> {
  Station? _station;
  Timer? _timer;
  StationSummary? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  void _connect() {
    _timer?.cancel();
    _station?.close();
    final base = Station.parse(widget.store.serverUrl);
    _station = base == null ? null : Station(base);
    _data = null;
    _error = null;
    if (_station != null) _poll();
  }

  Future<void> _poll() async {
    final station = _station!;
    final state = WidgetsBinding.instance.lifecycleState;
    final visible = state == null || state == AppLifecycleState.resumed;
    if (visible && (ModalRoute.of(context)?.isCurrent ?? true) ||
        _data == null) {
      try {
        final d = await station.summary();
        if (!mounted || station != _station) return;
        setState(() {
          _data = d;
          _error = null;
        });
      } on StationException catch (e) {
        if (!mounted || station != _station) return;
        setState(() => _error = e.message);
      }
    }
    _timer = Timer(const Duration(seconds: 2), _poll);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _station?.close();
    super.dispose();
  }

  Future<void> _settings() async {
    final before = widget.store.serverUrl;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(store: widget.store),
      ),
    );
    if (mounted && widget.store.serverUrl != before) setState(_connect);
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('种子站')),
      body: SafeArea(
        child: d != null
            ? StationView(store: widget.store, data: d, error: _error)
            : Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _station != null && _error == null
                      ? const CircularProgressIndicator()
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _station == null
                                  ? '还没有设置种子站地址'
                                  : '$_error，正在自动重试',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.tonal(
                              onPressed: _settings,
                              child: const Text('设置地址'),
                            ),
                          ],
                        ),
                ),
              ),
      ),
    );
  }
}

/// 汇总数据的展示。
class StationView extends StatelessWidget {
  const StationView({
    super.key,
    required this.store,
    required this.data,
    this.error,
  });

  final AppStore store;
  final StationSummary data;

  /// 刷新失败时的说明，此时显示的是旧数据
  final String? error;

  @override
  Widget build(BuildContext context) {
    final d = data;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final muted = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    // 与网页一致：难度用同一色相由浅到深，类别用固定三色
    final ramp = dark
        ? const [
            0xFF1757AC,
            0xFF2370CD,
            0xFF338CED,
            0xFF6AABF1,
            0xFF9DC8F7,
            0xFFCCE3FD,
            0xFF8A8A8A,
          ]
        : const [
            0xFF84B9F3,
            0xFF519CED,
            0xFF257DE0,
            0xFF1B64BE,
            0xFF0F4A96,
            0xFF0B2F63,
            0xFF8A8A8A,
          ];
    Color levelColor(int l) => Color(ramp[(l + 6) % 7]);
    final cat = dark
        ? const [Color(0xFF338CED), Color(0xFFE76624), Color(0xFF00A888)]
        : const [Color(0xFF257DE0), Color(0xFFF47230), Color(0xFF00B894)];
    final kindTotal = d.kinds.fold(0, (a, b) => a + b);
    final techs = [
      for (
        var t = 0;
        t < math.min(d.hardest.length, kTechniqueNames.length);
        t++
      )
        if (d.hardest[t] > 0) t,
    ]..sort((a, b) => d.hardest[b].compareTo(d.hardest[a]));

    Widget card(String title, String? note, List<Widget> children) =>
        Card.outlined(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: text.titleMedium),
                if (note != null) Text(note, style: muted),
                const SizedBox(height: 12),
                ...children,
              ],
            ),
          ),
        );

    Widget bar(String label, int value, int max, int total, Color color) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              SizedBox(width: 104, child: Text(label, style: text.bodySmall)),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: max == 0 ? 0 : value / max,
                    child: Container(
                      height: 14,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 60,
                child: Text(
                  _pct(value, total),
                  style: muted,
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        );

    Widget seed(String serial, String label) => ActionChip(
      label: Text('$label  $serial'),
      onPressed: () => openSerial(context, store, serial),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(_count(d.scanned), style: text.displaySmall),
            Text(
              '已扫描的编号 · 每秒 ${d.rate.round()} 个 · ${_count(d.signCount)} 道题有署名',
              style: muted,
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '$error，显示的是之前的数据',
                  style: TextStyle(color: scheme.error),
                ),
              ),
            const SizedBox(height: 16),
            card('今日种子', d.date, [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in d.daily)
                    seed(
                      s.serial,
                      '${kVariantNames[s.family]} ${kLevelNames[s.level]}',
                    ),
                ],
              ),
            ]),
            card('标准数独的难度分布', '大师需要网推理；超纲指连网推理也解不完', [
              for (final l in _levelOrder)
                bar(
                  kLevelNames[l],
                  d.levels[l],
                  d.levels.reduce(math.max),
                  d.scanned,
                  levelColor(l),
                ),
            ]),
            card('提示数与难度', '点按或拖动查看每一列的数值', [
              _StackedChart(
                table: d.byGivens,
                unit: '提示数',
                series: [
                  for (final l in _levelOrder)
                    _Series(kLevelNames[l], levelColor(l), (r) => r[l]),
                ],
              ),
            ]),
            card('决定难度的技巧', null, [
              for (final t in techs)
                bar(
                  kTechniqueNames[t],
                  d.hardest[t],
                  d.hardest[techs.first],
                  d.scanned,
                  cat[0],
                ),
            ]),
            card('随机摆放有没有解', '在空盘上随机放互不冲突的数字，数字越多越容易无解', [
              for (var k = 0; k < 4; k++)
                bar(
                  _kindNames[k],
                  d.kinds[k],
                  d.kinds.reduce(math.max),
                  kindTotal,
                  cat[math.min(k, 2)],
                ),
              const SizedBox(height: 12),
              _StackedChart(
                table: d.byClues,
                unit: '数字',
                series: [
                  _Series('无解', cat[0], (r) => r[0]),
                  _Series('唯一解', cat[1], (r) => r[1]),
                  _Series('多解', cat[2], (r) => r[2] + r[3]),
                ],
              ),
            ]),
            card('刚扫描的种子', '点一个就能开始玩', [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in d.recent.take(8))
                    seed(s.serial, kLevelNames[s.level]),
                ],
              ),
            ]),
            card('最近署名', '每道题只保留第一位解出者，用时由玩家设备上报', [
              if (d.signs.isEmpty) const Text('还没有人署名'),
              for (final s in d.signs)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.name),
                  subtitle: Text(s.serial),
                  trailing: Text(
                    formatTime(s.seconds) + (s.hints ? '（用了提示）' : ''),
                  ),
                  onTap: () => openSerial(context, store, s.serial),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// 百分比堆叠柱图，点按或拖动时在图例里显示该列数值。
class _StackedChart extends StatefulWidget {
  const _StackedChart({
    required this.table,
    required this.unit,
    required this.series,
  });

  final List<List<int>> table;
  final String unit;
  final List<_Series> series;

  @override
  State<_StackedChart> createState() => _StackedChartState();
}

class _StackedChartState extends State<_StackedChart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    int total(int k) => widget.table[k].fold(0, (a, b) => a + b);
    final keys = [
      for (var k = 0; k < widget.table.length; k++)
        if (total(k) > 0) k,
    ];
    if (keys.isEmpty) return const Text('还没有数据');
    final lo = keys.first, n = keys.last - lo + 1;
    final p = _picked != null && _picked! >= lo && _picked! <= keys.last
        ? _picked
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          p == null
              ? '全部${widget.unit}'
              : '$p 个${widget.unit}，共 ${_count(total(p))}',
          style: small,
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            for (final s in widget.series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: s.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    p == null
                        ? s.label
                        : '${s.label} ${_pct(s.value(widget.table[p]), total(p))}',
                    style: small,
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            void pick(Offset o) => setState(
              () => _picked =
                  lo + (o.dx / box.maxWidth * n).floor().clamp(0, n - 1),
            );
            return MouseRegion(
              onHover: (e) => pick(e.localPosition),
              onExit: (_) => setState(() => _picked = null),
              child: GestureDetector(
                onTapDown: (e) => pick(e.localPosition),
                onHorizontalDragUpdate: (e) => pick(e.localPosition),
                child: Semantics(
                  label: '各${widget.unit}的占比图',
                  child: CustomPaint(
                    size: Size(box.maxWidth, 160),
                    painter: _StackedPainter(
                      widget.table,
                      widget.series,
                      lo,
                      n,
                      p,
                      scheme,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('$lo', style: small),
            Text('${widget.unit}个数', style: small),
            Text('${keys.last}', style: small),
          ],
        ),
      ],
    );
  }
}

class _StackedPainter extends CustomPainter {
  _StackedPainter(
    this.table,
    this.series,
    this.lo,
    this.n,
    this.picked,
    this.scheme,
  );

  final List<List<int>> table;
  final List<_Series> series;
  final int lo, n;
  final int? picked;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / n;
    final p = Paint();
    for (var i = 0; i < n; i++) {
      final row = table[lo + i];
      final total = row.fold(0, (a, b) => a + b);
      if (total == 0) continue;
      var y = size.height;
      for (final s in series) {
        final h = s.value(row) / total * size.height;
        if (h <= 0) continue;
        y -= h;
        final dim = picked != null && picked != lo + i;
        canvas.drawRect(
          Rect.fromLTWH(
            i * cw + 1,
            y,
            math.max(cw - 2, 1),
            math.max(h - (h > 3 ? 1 : 0), 0.5),
          ),
          p..color = s.color.withValues(alpha: dim ? 0.45 : 1),
        );
      }
    }
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      p
        ..color = scheme.outline
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_StackedPainter old) => true;
}

import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../data/labels.dart';
import '../data/store.dart';

class StatsPage extends StatelessWidget {
  const StatsPage({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final head = text.labelMedium?.copyWith(color: scheme.onSurfaceVariant);
    Widget row(List<Widget> cells) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(flex: 3, child: cells[0]),
          for (final c in cells.skip(1))
            Expanded(
              flex: 2,
              child: Align(alignment: Alignment.centerRight, child: c),
            ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('成绩'),
        actions: [
          IconButton(
            tooltip: '清空成绩',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('清空成绩'),
                  content: const Text('所有玩法和难度的成绩都会被删除，无法恢复。'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('清空'),
                    ),
                  ],
                ),
              );
              if (ok ?? false) store.resetStats();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  // 规则变体玩法多，只列玩过的
                  for (final v in kPlayableVariants)
                    if (v < kFamilyRandom ||
                        [
                          for (var l = 0; l <= kLevelMax; l++)
                            store.statsFor(v, l).played,
                        ].any((n) => n > 0))
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${kVariantNames[v]}数独',
                                style: text.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              row([
                                Text('难度', style: head),
                                Text('完成 / 开始', style: head),
                                Text('最快', style: head),
                                Text('平均', style: head),
                              ]),
                              const Divider(height: 1),
                              for (final l in [
                                1,
                                2,
                                3,
                                4,
                                5,
                                if (store.statsFor(v, 0).played > 0) 0,
                              ])
                                () {
                                  final s = store.statsFor(v, l);
                                  return row([
                                    Text(kLevelNames[l]),
                                    Text('${s.won} / ${s.played}'),
                                    Text(s.won == 0 ? '—' : formatTime(s.best)),
                                    Text(
                                      s.won == 0 ? '—' : formatTime(s.average),
                                    ),
                                  ]);
                                }(),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

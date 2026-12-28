// 历史记录：成就概览 + 按天分组的完成记录，可按序列号再玩一次。
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/history.dart';
import '../data/labels.dart';
import '../data/store.dart';
import 'new_game.dart';

const List<String> _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

String _dayTitle(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  final md = '${d.month} 月 ${d.day} 日 周${_weekdays[d.weekday - 1]}';
  return d.year == now.year ? md : '${d.year} 年 $md';
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// 累计用时：超过一小时写成"x 小时 y 分"
String _duration(int seconds) {
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60;
  if (h > 0) return '$h 小时 $m 分';
  if (m > 0) return '$m 分钟';
  return '$seconds 秒';
}

class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final list = store.history;
        return Scaffold(
          appBar: AppBar(
            title: const Text('历史记录'),
            actions: [
              if (list.isNotEmpty)
                IconButton(
                  tooltip: '清空历史记录',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _confirmClear(context),
                ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: list.isEmpty
                    ? const _Empty()
                    : _List(store: store, list: list),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空历史记录'),
        content: const Text('所有完成记录都会删除，成绩页的统计不受影响。此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) store.clearHistory();
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.history_rounded, size: 56, color: scheme.outline),
          const SizedBox(height: 16),
          Text('还没有完成的对局', style: text.titleMedium),
          const SizedBox(height: 8),
          Text(
            '每完成一局都会记在这里：用时、失误、有没有用提示，以后还能按序列号再玩一次。',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({required this.store, required this.list});

  final AppStore store;
  final List<HistoryEntry> list;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final a = Achievements(list, now);
    final items = <Widget>[_Summary(a: a)];
    final titles = [for (final e in list) _dayTitle(e.at, now)];
    final counts = <String, int>{};
    for (final t in titles) {
      counts[t] = (counts[t] ?? 0) + 1;
    }
    for (var i = 0; i < list.length; i++) {
      if (i == 0 || titles[i] != titles[i - 1]) {
        items.add(_DayHeader(title: titles[i], count: counts[titles[i]]!));
      }
      items.add(_Tile(store: store, e: list[i]));
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: items,
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.a});

  final Achievements a;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget tile(IconData icon, String value, String label) => Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            Icon(icon, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: text.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    label,
                    style: text.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final tiles = [
      tile(Icons.task_alt_rounded, '${a.solved} 题', '一共完成，分布在 ${a.days} 天'),
      tile(
        Icons.local_fire_department_outlined,
        '${a.streak} 天',
        '连续打卡，最长 ${a.longestStreak} 天',
      ),
      tile(Icons.timer_outlined, _duration(a.totalSeconds), '累计用时'),
      tile(
        Icons.military_tech_outlined,
        a.hardest < 0 ? '—' : kLevelNames[a.hardest],
        '解过的最难难度',
      ),
      tile(Icons.auto_awesome_outlined, '${a.perfect} 题', '零失误且没用提示'),
      tile(Icons.draw_outlined, '${a.signed} 题', '在种子站署名'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = box.maxWidth >= 520 ? 3 : 2;
          final w = (box.maxWidth - 8 * (cols - 1)) / cols;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final t in tiles) SizedBox(width: w, child: t)],
          );
        },
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Row(
        children: [
          Text(title, style: text.titleSmall?.copyWith(color: scheme.primary)),
          const Spacer(),
          Text(
            '$count 题',
            style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.store, required this.e});

  final AppStore store;
  final HistoryEntry e;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final badges = <(IconData, String)>[
      if (e.record) (Icons.bolt_rounded, '新纪录'),
      if (e.perfect)
        (Icons.auto_awesome_outlined, '完美')
      else ...[
        if (e.mistakes == 0) (Icons.check_circle_outline_rounded, '零失误'),
        if (e.hints == 0) (Icons.lightbulb_outline_rounded, '无提示'),
      ],
      if (e.signedAs.isNotEmpty) (Icons.draw_outlined, '署名 ${e.signedAs}'),
    ];
    final detail = [
      if (e.mistakes > 0) '失误 ${e.mistakes}',
      if (e.hints > 0) '提示 ${e.hints}',
    ];
    return InkWell(
      onTap: () => _actions(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                kLevelNames[e.level],
                style: text.labelLarge?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${kVariantNames[e.variant]}数独',
                          style: text.titleMedium,
                        ),
                      ),
                      Text(
                        formatTime(e.seconds),
                        style: text.titleMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Text(
                    [_clock(e.at), e.serial, ...detail].join(' · '),
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (badges.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final (icon, label) in badges)
                            _Badge(icon: icon, label: label),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _actions(BuildContext context) async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                '${kVariantNames[e.variant]} · ${kLevelNames[e.level]} · ${e.serial}',
              ),
              subtitle: Text(
                '${_dayTitle(e.at, DateTime.now())} ${_clock(e.at)} 完成，用时 ${formatTime(e.seconds)}',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.replay_rounded),
              title: const Text('再玩一次'),
              onTap: () => Navigator.of(ctx).pop(0),
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('复制序列号'),
              onTap: () => Navigator.of(ctx).pop(1),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 0) {
      await openSerial(context, store, e.serial);
    } else if (choice == 1) {
      await Clipboard.setData(ClipboardData(text: e.serial));
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已复制 ${e.serial}')));
      }
    }
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onTertiaryContainer),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: scheme.onTertiaryContainer),
          ),
        ],
      ),
    );
  }
}

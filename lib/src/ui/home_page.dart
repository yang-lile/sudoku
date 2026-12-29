import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../data/labels.dart';
import '../data/store.dart';
import 'board.dart';
import 'game_page.dart';
import 'help_page.dart';
import 'history_page.dart';
import 'new_game.dart';
import 'rule_paint.dart';
import 'settings_page.dart';
import 'station_page.dart';
import 'stats_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});

  final AppStore store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static final Uint8List _empty = Uint8List(81);

  /// 玩法缩略图；锯齿和杀手的形状每题不同，用编号 1 的题作示意；
  /// 规则变体用手画的示意
  static final Map<int, Rules> _previews = {
    for (final v in kPlayableVariants)
      v: v < kJigsaw
          ? Rules(v)
          : v <= kKiller
          ? SudokuCore.makeSync(v, 1).rules
          : sampleRules(v),
  };
  late int variant = widget.store.lastVariant;
  late int level = widget.store.lastLevel;

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('数独'),
        actions: [
          IconButton(
            tooltip: '种子站',
            icon: const Icon(Icons.public_rounded),
            onPressed: () => _open(StationPage(store: store)),
          ),
          IconButton(
            tooltip: '历史记录',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => _open(HistoryPage(store: store)),
          ),
          IconButton(
            tooltip: '成绩',
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => _open(StatsPage(store: store)),
          ),
          IconButton(
            tooltip: '玩法与技巧',
            icon: const Icon(Icons.menu_book_outlined),
            onPressed: () => _open(const HelpPage()),
          ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _open(SettingsPage(store: store)),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final saved = store.savedGame;
            final stats = store.statsFor(variant, level);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    if (saved != null) ...[
                      Card.filled(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () =>
                              _open(GamePage(store: store, game: saved)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 84,
                                  height: 84,
                                  child: CustomPaint(
                                    painter: BoardPainter(
                                      scheme: scheme,
                                      fontFamily: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.fontFamily,
                                      grid: saved.grid,
                                      puzzle: saved.puzzle,
                                      rules: saved.rules,
                                      mini: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('继续上一局', style: text.titleMedium),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${kVariantNames[saved.variant]} · ${kLevelNames[saved.level]}',
                                        style: text.bodyMedium,
                                      ),
                                      Text(
                                        '已填 ${saved.filled} / 81 · ${formatTime(saved.elapsed)}',
                                        style: text.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text('玩法', style: text.titleMedium),
                    const SizedBox(height: 8),
                    for (final (title, group) in [
                      ('区域', kClassicVariants),
                      ('规则', kRuleVariants),
                    ]) ...[
                      Text(
                        title,
                        style: text.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      LayoutBuilder(
                        builder: (context, box) {
                          final perRow = box.maxWidth >= 600 ? 8 : 4;
                          final w = (box.maxWidth - 8 * (perRow - 1)) / perRow;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final v in group)
                                SizedBox(
                                  width: w,
                                  child: _variantCard(context, v),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      kVariantRules[variant],
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('难度', style: text.titleMedium),
                    const SizedBox(height: 8),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: [
                        for (var l = 1; l <= kLevelMax; l++)
                          ButtonSegment(
                            value: l,
                            label: Text(kLevelNames[l], softWrap: false),
                          ),
                      ],
                      selected: {level},
                      onSelectionChanged: (s) =>
                          setState(() => level = s.first),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      stats.won == 0
                          ? kLevelHints[level]
                          : '${kLevelHints[level]} · 已完成 ${stats.won} 局，最快 ${formatTime(stats.best)}',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('开始新游戏'),
                      onPressed: () =>
                          startNewGame(context, store, variant, level),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.tag_rounded),
                      label: const Text('输入序列号'),
                      onPressed: () => askSerial(context, store),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _variantCard(BuildContext context, int v) {
    final scheme = Theme.of(context).colorScheme;
    final on = v == variant;
    return Semantics(
      button: true,
      selected: on,
      label: '${kVariantNames[v]}数独',
      child: Material(
        color: on ? scheme.secondaryContainer : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: on ? scheme.primary : scheme.outlineVariant,
            width: on ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => variant = v),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: ExcludeSemantics(
              child: Column(
                children: [
                  SizedBox(
                    width: 54,
                    height: 54,
                    child: CustomPaint(
                      painter: BoardPainter(
                        scheme: scheme,
                        fontFamily: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.fontFamily,
                        grid: _empty,
                        puzzle: _empty,
                        rules: _previews[v]!,
                        mini: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    kVariantNames[v],
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: on
                          ? scheme.onSecondaryContainer
                          : scheme.onSurface,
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

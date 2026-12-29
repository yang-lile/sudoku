import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/history.dart';
import '../data/labels.dart';
import '../data/store.dart';
import '../game/game_controller.dart';
import '../game/cage_math.dart';
import '../game/game_data.dart';
import '../game/draft.dart';
import 'board.dart';
import 'board_colors.dart';
import 'cage_calc.dart';
import 'draft_panel.dart';
import 'new_game.dart';
import 'rule_paint.dart';
import 'sign_panel.dart';

class GamePage extends StatefulWidget {
  const GamePage({super.key, required this.store, required this.game});

  final AppStore store;
  final GameData game;

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
  late final GameController c;
  late final AppLifecycleListener _lifecycle;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    c = GameController(widget.store, widget.game)..onFinished = _showFinished;
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) {
        if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
          c.setPaused(true);
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _focus.dispose();
    c.dispose();
    super.dispose();
  }

  // ── 键盘 ───────────────────────────────────────────────

  static final _digitKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];
  static final _numpadKeys = [
    LogicalKeyboardKey.numpad1,
    LogicalKeyboardKey.numpad2,
    LogicalKeyboardKey.numpad3,
    LogicalKeyboardKey.numpad4,
    LogicalKeyboardKey.numpad5,
    LogicalKeyboardKey.numpad6,
    LogicalKeyboardKey.numpad7,
    LogicalKeyboardKey.numpad8,
    LogicalKeyboardKey.numpad9,
  ];

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final kb = HardwareKeyboard.instance;
    final mod = kb.isControlPressed || kb.isMetaPressed;
    if (mod) {
      if (k == LogicalKeyboardKey.keyZ) {
        kb.isShiftPressed ? c.redo() : c.undo();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyY) {
        c.redo();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (c.drafting) {
      if (k == LogicalKeyboardKey.escape) {
        c.toggleDraft();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    var d = _digitKeys.indexOf(k);
    if (d < 0) d = _numpadKeys.indexOf(k);
    if (d >= 0) {
      c.enterDigit(d + 1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      c.moveSelection(-1, 0);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      c.moveSelection(1, 0);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      c.hint != null ? c.moveStep(-1) : c.moveSelection(0, -1);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      c.hint != null ? c.moveStep(1) : c.moveSelection(0, 1);
    } else if (k == LogicalKeyboardKey.backspace ||
        k == LogicalKeyboardKey.delete ||
        k == LogicalKeyboardKey.digit0 ||
        k == LogicalKeyboardKey.numpad0) {
      c.erase();
    } else if (k == LogicalKeyboardKey.keyN) {
      c.toggleNotes();
    } else if (k == LogicalKeyboardKey.keyH) {
      if (!c.locked) c.requestHint();
    } else if (k == LogicalKeyboardKey.keyP || k == LogicalKeyboardKey.space) {
      c.setPaused(!c.paused);
    } else if (k == LogicalKeyboardKey.escape) {
      c.dismissHint();
      if (c.lockedDigit != 0) c.toggleLock(c.lockedDigit);
    } else if (k == LogicalKeyboardKey.enter && c.hint != null) {
      c.applyHint();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ── 弹窗 ───────────────────────────────────────────────

  void _showFinished(LevelStats stats) {
    final g = c.game;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.emoji_events_outlined, size: 40),
        title: const Text('完成！'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${kVariantNames[g.variant]} · ${kLevelNames[g.level]}'),
            const SizedBox(height: 4),
            Builder(
              builder: (ctx) {
                final a = Achievements(widget.store.history, DateTime.now());
                return Text(
                  a.streak > 1
                      ? '这是你完成的第 ${a.solved} 道题，已连续打卡 ${a.streak} 天'
                      : '这是你完成的第 ${a.solved} 道题',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.primary),
                );
              },
            ),
            const SizedBox(height: 16),
            _statRow(ctx, '本次用时', formatTime(g.elapsed), strong: true),
            _statRow(ctx, '最快', formatTime(stats.best)),
            _statRow(ctx, '平均', formatTime(stats.average)),
            _statRow(ctx, '最慢', formatTime(stats.worst)),
            _statRow(ctx, '使用提示', '${g.hintsUsed} 次'),
            if (widget.store.serverUrl.isNotEmpty)
              SignPanel(store: widget.store, game: g),
            if (g.elapsed == stats.best && stats.won > 1)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '新的最快纪录',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.primary),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pop();
            },
            child: const Text('返回主页'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              startNewGame(
                context,
                widget.store,
                g.variant,
                g.level,
                replace: true,
              );
            },
            child: const Text('下一题'),
          ),
        ],
      ),
    );
  }

  static Widget _statRow(
    BuildContext context,
    String label,
    String value, {
    bool strong = false,
  }) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: t.bodyMedium),
          Text(value, style: strong ? t.titleLarge : t.titleMedium),
        ],
      ),
    );
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  void _showRules() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${kVariantNames[c.game.variant]}数独'),
        content: Text(kVariantRules[c.game.variant]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'fill':
        c.fillNotes();
      case 'clear':
        c.clearNotes();
      case 'restart':
        if (await _confirm('重新开始', '清空已填的数字和笔记，计时归零。')) c.restart();
      case 'new':
        if (await _confirm('换一题', '放弃当前这局，按相同玩法和难度出一道新题。') && mounted) {
          startNewGame(
            context,
            widget.store,
            c.game.variant,
            c.game.level,
            replace: true,
          );
        }
      case 'copy':
        await Clipboard.setData(ClipboardData(text: c.game.serial));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('已复制序列号 ${c.game.serial}')));
        }
      case 'rules':
        _showRules();
      case 'calc':
        _openCalculator();
    }
  }

  // ── 界面 ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) c.save();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: ListenableBuilder(
          listenable: Listenable.merge([c, widget.store]),
          builder: (context, _) {
            final g = c.game;
            return Scaffold(
              appBar: AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${kVariantNames[g.variant]} · ${kLevelNames[g.level]}',
                    ),
                    Text(
                      g.serial,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                actions: [
                  if (!g.finished)
                    IconButton(
                      tooltip: c.paused ? '继续' : '暂停',
                      icon: Icon(
                        c.paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                      ),
                      onPressed: () => c.setPaused(!c.paused),
                    ),
                  PopupMenuButton<String>(
                    onSelected: _menu,
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'fill',
                        enabled: !c.locked,
                        child: const Text('自动填充候选数'),
                      ),
                      PopupMenuItem(
                        value: 'clear',
                        enabled: !c.locked,
                        child: const Text('清空所有笔记'),
                      ),
                      const PopupMenuItem(value: 'calc', child: Text('组合速算')),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'restart',
                        enabled: !g.finished,
                        child: const Text('重新开始'),
                      ),
                      const PopupMenuItem(value: 'new', child: Text('换一题')),
                      const PopupMenuItem(value: 'copy', child: Text('复制序列号')),
                      const PopupMenuItem(value: 'rules', child: Text('规则说明')),
                    ],
                  ),
                ],
              ),
              body: SafeArea(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide =
                        box.maxWidth >= 720 &&
                        box.maxWidth > box.maxHeight * 1.15;
                    return wide ? _wide(context) : _narrow(context);
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// 正在按住的格（-1 为没有按住）
  int _pressed = -1;

  static int _cellAt(Offset p, double side) {
    final col = (p.dx / side * 9).floor().clamp(0, 8);
    final row = (p.dy / side * 9).floor().clamp(0, 8);
    return row * 9 + col;
  }

  /// 打开组合速算；选中了杀手笼子时预填这个笼子
  void _openCalculator() {
    final cage = c.selectedCage;
    showCageCalculator(
      context,
      cells: cage?.cells.length ?? 3,
      sum: cage?.sum,
      include: cage?.placed ?? 0,
      possible: cage?.possible,
    );
  }

  /// 杀手数独：选中格所在笼子的组合，划掉的是与已填数字或笔记矛盾的
  Widget _cageBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final cage = c.locked ? null : c.selectedCage;
    final muted = text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return SizedBox(
      height: 36,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: c.locked ? null : _openCalculator,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Icon(
                  Icons.calculate_outlined,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                if (cage == null)
                  Expanded(child: Text('选中一格，查看所在笼子的组合', style: muted))
                else ...[
                  Text(
                    '${cage.cells.length} 格 = ${cage.sum}',
                    style: text.labelLarge,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (cage.possible.isEmpty)
                            Text(
                              '没有可行的组合',
                              style: muted?.copyWith(color: scheme.error),
                            ),
                          for (final m in cage.combos)
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: Text(
                                comboText(m),
                                style: cage.possible.contains(m)
                                    ? text.titleSmall?.copyWith(
                                        letterSpacing: 1,
                                      )
                                    : text.titleSmall?.copyWith(
                                        letterSpacing: 1,
                                        color: scheme.outline,
                                        decoration: TextDecoration.lineThrough,
                                      ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _narrow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        children: [
          _status(context),
          const SizedBox(height: 8),
          if (c.game.rules.isKiller && !c.drafting) ...[
            _cageBar(context),
            const SizedBox(height: 8),
          ],
          Expanded(child: Center(child: _board(context))),
          const SizedBox(height: 12),
          if (c.drafting)
            DraftPanel(c: c)
          else if (c.hint != null || c.flagged.isNotEmpty)
            _hintCard(context)
          else ...[
            _tools(context),
            const SizedBox(height: 8),
            SizedBox(height: 68, child: _pad(context, columns: 9)),
          ],
        ],
      ),
    );
  }

  Widget _wide(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Center(child: _board(context))),
          const SizedBox(width: 24),
          SizedBox(
            width: 340,
            child: c.drafting
                ? Column(
                    children: [
                      _status(context),
                      const SizedBox(height: 16),
                      DraftPanel(c: c),
                    ],
                  )
                : Column(
                    children: [
                      _status(context),
                      const SizedBox(height: 16),
                      if (c.game.rules.isKiller) ...[
                        _cageBar(context),
                        const SizedBox(height: 16),
                      ],
                      _tools(context),
                      const SizedBox(height: 16),
                      AspectRatio(
                        aspectRatio: 1.15,
                        child: _pad(context, columns: 3),
                      ),
                      const SizedBox(height: 16),
                      if (c.hint != null || c.flagged.isNotEmpty)
                        Flexible(child: _hintCard(context)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _status(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: scheme.onSurfaceVariant);
    final g = c.game;
    Widget item(IconData icon, Widget child) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: scheme.onSurfaceVariant),
        const SizedBox(width: 4),
        child,
      ],
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (widget.store.showTimer)
          item(
            Icons.timer_outlined,
            ValueListenableBuilder<int>(
              valueListenable: c.elapsed,
              builder: (_, v, _) => Text(
                formatTime(v),
                style: style?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        item(Icons.grid_on_rounded, Text('${g.filled} / 81', style: style)),
        if (widget.store.checkMistakes)
          item(Icons.close_rounded, Text('错误 ${g.mistakes}', style: style)),
        item(
          Icons.lightbulb_outline_rounded,
          Text('提示 ${g.hintsUsed}', style: style),
        ),
      ],
    );
  }

  Widget _board(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final g = c.game;
    final store = widget.store;
    final wrong = <int>{
      ...c.flagged,
      if (store.checkMistakes)
        for (var i = 0; i < 81; i++)
          if (c.isWrong(i)) i,
    };
    final shown = c.drafting ? c.draft!.step : c.step;
    return AspectRatio(
      aspectRatio: 1,
      child: RuleFrame(
        rules: g.rules,
        focus: shown?.focus ?? const {},
        child: LayoutBuilder(
          builder: (context, box) {
            final side = box.biggest.shortestSide;
            return Stack(
              fit: StackFit.expand,
              children: [
                // 按下、拖动只移动选中格，抬手时才填数：手指偏了可以滑回去再松开
                Listener(
                  key: const ValueKey('board'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    _focus.requestFocus();
                    final draft = c.draft;
                    if (c.drafting && draft != null) {
                      final (cell, digit) = candAt(
                        g.rules,
                        e.localPosition,
                        side / 9,
                        draft.board.cand,
                      );
                      draft.tap(digit == 0 ? -1 : candId(cell, digit));
                      _pressed = -1;
                      return;
                    }
                    _pressed = _cellAt(e.localPosition, side);
                    c.pressCell(_pressed);
                  },
                  onPointerMove: (e) {
                    if (_pressed < 0) return;
                    _pressed = _cellAt(e.localPosition, side);
                    c.pressCell(_pressed);
                  },
                  onPointerUp: (_) {
                    if (_pressed >= 0) c.tapCell(_pressed);
                    _pressed = -1;
                  },
                  onPointerCancel: (_) => _pressed = -1,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      foregroundPainter: c.drafting
                          ? DraftPainter(
                              scheme: scheme,
                              rules: g.rules,
                              links: c.draft!.links,
                              ok: [
                                for (final l in c.draft!.links)
                                  c.draft!.checkOf(l).ok,
                              ],
                              marks: c.draft!.marks,
                              anchor: c.draft!.anchor,
                              faded: c.draft!.result != null,
                            )
                          : null,
                      painter: BoardPainter(
                        scheme: scheme,
                        fontFamily: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.fontFamily,
                        grid: g.grid,
                        puzzle: g.puzzle,
                        cand: c.drafting ? c.draft!.board.cand : g.cand,
                        rules: g.rules,
                        selected: c.drafting ? -1 : c.selected,
                        focusDigit: c.hint != null || c.drafting
                            ? 0
                            : c.focusDigit,
                        peers:
                            !c.drafting &&
                                store.highlightPeers &&
                                c.selected >= 0
                            ? c.peers[c.selected]
                            : null,
                        conflicts: c.conflicts,
                        wrong: wrong,
                        step: c.drafting ? c.draft!.step : c.step,
                        highlightSame: store.highlightSame,
                      ),
                    ),
                  ),
                ),
                if (c.paused)
                  Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => c.setPaused(false),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.play_circle_outline_rounded,
                            size: 64,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '已暂停，点击继续',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tools(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget tool(
      IconData icon,
      String label,
      VoidCallback? onTap, {
      bool selected = false,
      bool busy = false,
    }) {
      final enabled = onTap != null;
      final fg = !enabled
          ? scheme.onSurface.withValues(alpha: 0.38)
          : selected
          ? scheme.onSecondaryContainer
          : scheme.onSurfaceVariant;
      return Expanded(
        child: Semantics(
          button: true,
          label: label,
          selected: selected,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? scheme.secondaryContainer : null,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: busy
                        ? SizedBox.square(
                            dimension: 24,
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: scheme.primary,
                              ),
                            ),
                          )
                        : Icon(icon, color: fg),
                  ),
                  const SizedBox(height: 2),
                  ExcludeSemantics(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final off = c.locked;
    return Row(
      children: [
        tool(Icons.undo_rounded, '撤销', c.canUndo && !off ? c.undo : null),
        tool(Icons.redo_rounded, '重做', c.canRedo && !off ? c.redo : null),
        tool(Icons.backspace_outlined, '擦除', off ? null : c.erase),
        tool(
          c.notesMode ? Icons.edit_rounded : Icons.edit_outlined,
          c.notesMode ? '笔记 开' : '笔记',
          off ? null : c.toggleNotes,
          selected: c.notesMode,
        ),
        tool(Icons.gesture_rounded, '草稿', off ? null : c.toggleDraft),
        tool(
          Icons.lightbulb_outline_rounded,
          c.thinking ? '思考中' : '提示',
          off || c.thinking ? null : c.requestHint,
          busy: c.thinking,
        ),
      ],
    );
  }

  Widget _pad(BuildContext context, {required int columns}) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final focused = c.hint != null || !widget.store.highlightSame
        ? 0
        : c.focusDigit;
    Widget key(int d) {
      final left = c.remaining[d];
      final active = c.lockedDigit == d;
      final done = left <= 0;
      final bg = active
          ? scheme.primary
          : done
          ? scheme.surfaceContainer
          : scheme.secondaryContainer;
      final fg = active
          ? scheme.onPrimary
          : done
          ? scheme.onSurface.withValues(alpha: 0.38)
          : scheme.onSecondaryContainer;
      return Expanded(
        child: Padding(
          padding: EdgeInsets.all(columns == 9 ? 2 : 4),
          child: Semantics(
            button: true,
            label: '数字 $d，还剩 $left 个',
            child: Material(
              color: bg,
              // 盘面正在高亮的数字（未锁定时）加一圈描边
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: !active && focused == d
                    ? BorderSide(color: scheme.primary, width: 2)
                    : BorderSide.none,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: c.locked ? null : () => c.tapDigit(d),
                onLongPress: c.locked ? null : () => c.toggleLock(d),
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$d',
                        style: text.headlineSmall?.copyWith(
                          color: fg,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        done ? '✓' : '$left',
                        style: text.labelSmall?.copyWith(
                          color: fg.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (columns == 9) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var d = 1; d <= 9; d++) key(d)],
      );
    }
    return Column(
      children: [
        for (var r = 0; r < 3; r++)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var k = 1; k <= 3; k++) key(r * 3 + k)],
            ),
          ),
      ],
    );
  }

  Widget _hintCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final h = c.hint;
    final List<Widget> body;
    final List<Widget> actions;
    if (h == null) {
      body = [
        Text('有 ${c.flagged.length} 个数字填错了', style: text.titleMedium),
        const SizedBox(height: 4),
        Text('已在盘面上标红。先改正它们，再继续找下一步。', style: text.bodyMedium),
      ];
      actions = [
        FilledButton.tonal(onPressed: c.dismissHint, child: const Text('知道了')),
      ];
    } else {
      final step = c.step!;
      final n = c.steps.length, i = c.stepIndex;
      body = [
        Row(
          children: [
            Icon(
              Icons.lightbulb_rounded,
              color: BoardColors.of(scheme).clueFill,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                kTechniqueNames[h.technique],
                style: text.titleMedium,
              ),
            ),
            Text(
              step.conclusion ? '结论' : '第 ${i + 1} / ${n - 1} 步',
              style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (n > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(
              value: (i + 1) / n,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        Text(
          step.text,
          style: text.bodyLarge?.copyWith(
            fontWeight: step.conclusion ? FontWeight.w600 : null,
          ),
        ),
        if (i == 0) ...[
          const SizedBox(height: 6),
          Text(
            kTechniqueHelp[h.technique],
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (c.hintFilledNotes)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '提示基于候选数推理，已先补全缺失的笔记。',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ];
      final atEnd = c.stepIndex == c.steps.length - 1;
      actions = [
        IconButton(
          tooltip: '上一步',
          visualDensity: VisualDensity.compact,
          onPressed: c.stepIndex > 0 ? () => c.moveStep(-1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        IconButton(
          tooltip: '下一步',
          visualDensity: VisualDensity.compact,
          onPressed: atEnd ? null : () => c.moveStep(1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
        IconButton(
          tooltip: '看结论',
          visualDensity: VisualDensity.compact,
          onPressed: atEnd ? null : c.jumpToConclusion,
          icon: const Icon(Icons.last_page_rounded),
        ),
        const Spacer(),
        TextButton(onPressed: c.dismissHint, child: const Text('忽略')),
        FilledButton(onPressed: c.applyHint, child: const Text('应用')),
      ];
    }
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: body,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
          ],
        ),
      ),
    );
  }
}

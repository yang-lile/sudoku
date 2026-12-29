// 一局游戏的交互逻辑。界面只调用这里的方法并监听变化。
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../core/sudoku_core.dart';
import '../data/store.dart';
import 'cage_math.dart';
import 'draft.dart';
import 'explain.dart';
import 'game_data.dart';

class _Snapshot {
  _Snapshot(GameData g)
    : grid = Uint8List.fromList(g.grid),
      cand = Uint16List.fromList(g.cand);
  final Uint8List grid;
  final Uint16List cand;
}

/// 请求提示的结果
enum HintOutcome {
  /// 找到了一步，已显示在盘面上
  found,

  /// 盘面上有填错的数字（已标出），先改正
  wrongDigits,

  /// 所有技巧都无法推进，改为直接揭示一格
  revealed,

  /// 正在找上一个提示，这次请求被忽略
  busy,

  /// 找的过程中盘面变了，结果作废
  stale,
}

class GameController extends ChangeNotifier {
  GameController(this.store, this.game) {
    final houses = game.rules.houses;
    peers = game.rules.peers;
    this.houses = houses;
    _refresh();
    elapsed = ValueNotifier(game.elapsed);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!paused && !game.finished) {
        game.elapsed++;
        elapsed.value = game.elapsed;
        if (game.elapsed % 10 == 0) store.saveGame(game);
      }
    });
  }

  final AppStore store;
  final GameData game;

  late final List<List<int>> houses;
  late final List<Set<int>> peers;
  late final ValueNotifier<int> elapsed;
  late final Timer _timer;

  int selected = -1;
  bool notesMode = false;

  /// 锁定的数字：非 0 时点击格子直接填入（先选数、再点格）
  int lockedDigit = 0;
  bool paused = false;
  SudokuHint? hint;

  /// 自动补全过候选数（用于提示时给出说明）
  bool hintFilledNotes = false;

  Set<int> conflicts = {};

  /// 提示检查时发现的错误数字
  Set<int> flagged = {};
  final List<int> remaining = List.filled(10, 9);

  final List<_Snapshot> _undo = [];
  final List<_Snapshot> _redo = [];

  /// 完成时回调（成绩已记录）
  void Function(LevelStats stats)? onFinished;

  bool get canUndo => _undo.isNotEmpty && !game.finished;
  bool get canRedo => _redo.isNotEmpty && !game.finished;
  bool get locked => paused || game.finished;

  /// 最近一次用到或看过的数字：点数字键、填数、点有数的格都会更新它。
  /// 选中空格时继续高亮它，免得高亮随选中忽有忽无。
  int _lastDigit = 0;

  /// 需要在盘面上高亮的数字：锁定的数字 > 选中格里的数字 > 最近用到的数字
  int get focusDigit {
    if (lockedDigit != 0) return lockedDigit;
    if (selected >= 0 && game.grid[selected] != 0) return game.grid[selected];
    return _lastDigit;
  }

  /// 选中格所在的杀手笼子（不是杀手或没选格时为 null）
  CageState? get selectedCage {
    final r = game.rules;
    if (!r.isKiller || selected < 0) return null;
    final id = r.cageOf(selected);
    return CageState(
      cells: [
        for (var i = 0; i < 81; i++)
          if (r.cageOf(i) == id) i,
      ],
      sum: r.cageSum(id),
      grid: game.grid,
      cand: game.cand,
    );
  }

  bool isWrong(int cell) =>
      !game.isGiven(cell) &&
      game.grid[cell] != 0 &&
      game.grid[cell] != game.solution[cell];

  void _refresh() {
    conflicts = SudokuCore.conflicts(game.rules, game.grid);
    remaining.fillRange(0, 10, 9);
    for (final d in game.grid) {
      if (d != 0) remaining[d]--;
    }
  }

  void _push() {
    _undo.add(_Snapshot(game));
    if (_undo.length > 500) _undo.removeAt(0);
    _redo.clear();
  }

  void _changed({bool save = true}) {
    _version++;
    _refresh();
    if (save && !game.finished) store.saveGame(game);
    notifyListeners();
  }

  void _clearTransient() {
    hint = null;
    steps = const [];
    stepIndex = 0;
    flagged = {};
  }

  /// 当前提示的讲解步骤（最后一步是结论）
  List<ExplainStep> steps = const [];
  int stepIndex = 0;
  ExplainStep? get step => steps.isEmpty ? null : steps[stepIndex];

  void _setHint(SudokuHint h) {
    hint = h;
    steps = explainHint(h, game.rules, game.grid, game.cand);
    stepIndex = 0;
  }

  /// 在讲解里前进 / 后退；越界时停在两端
  void moveStep(int delta) {
    if (steps.isEmpty) return;
    final i = (stepIndex + delta).clamp(0, steps.length - 1);
    if (i == stepIndex) return;
    stepIndex = i;
    notifyListeners();
  }

  void jumpToConclusion() => moveStep(steps.length);

  // ── 选择与输入 ──────────────────────────────────────────

  /// 手指按下或拖动经过一个格：只移动选中，不填数（抬手时才由 [tapCell] 生效）
  void pressCell(int cell) {
    if (locked || cell == selected) return;
    selected = cell;
    notifyListeners();
  }

  /// 点击（抬手）落在一个格上。锁定了数字时：点给定格改为锁定它的数字，
  /// 点其他格填入锁定的数字（同数字再点一次即擦除）。
  void tapCell(int cell) {
    if (locked) return;
    selected = cell;
    final d = game.grid[cell];
    if (d != 0) _lastDigit = d;
    if (lockedDigit != 0 && game.isGiven(cell)) {
      lockedDigit = d;
      notifyListeners();
    } else if (lockedDigit != 0) {
      _enter(cell, lockedDigit);
    } else {
      notifyListeners();
    }
  }

  void moveSelection(int dr, int dc) {
    if (locked) return;
    if (selected < 0) {
      selected = 40;
    } else {
      final r = (selected ~/ 9 + dr + 9) % 9, c = (selected % 9 + dc + 9) % 9;
      selected = r * 9 + c;
    }
    notifyListeners();
  }

  /// 数字键：有锁定数字时切换锁定，否则填入选中的格
  void tapDigit(int digit) {
    if (locked) return;
    _lastDigit = digit;
    if (lockedDigit != 0) {
      lockedDigit = lockedDigit == digit ? 0 : digit;
      notifyListeners();
    } else if (selected >= 0) {
      _enter(selected, digit);
    } else {
      // 没选格子时点数字：进入"先选数"模式
      lockedDigit = digit;
      notifyListeners();
    }
  }

  /// 键盘输入：始终填入选中的格
  void enterDigit(int digit) {
    if (locked || selected < 0) return;
    _lastDigit = digit;
    _enter(selected, digit);
  }

  void toggleLock(int digit) {
    if (locked) return;
    _lastDigit = digit;
    lockedDigit = lockedDigit == digit ? 0 : digit;
    notifyListeners();
  }

  void _enter(int cell, int digit) {
    if (game.isGiven(cell)) {
      notifyListeners();
      return;
    }
    _clearTransient();
    if (notesMode) {
      if (game.grid[cell] != 0) {
        notifyListeners();
        return;
      }
      _push();
      game.cand[cell] ^= 1 << digit;
      _changed();
      return;
    }
    _push();
    if (game.grid[cell] == digit) {
      game.grid[cell] = 0;
    } else {
      _place(cell, digit);
      if (digit != game.solution[cell]) game.mistakes++;
    }
    _changed();
    _checkFinished();
  }

  void _place(int cell, int digit) {
    game.grid[cell] = digit;
    game.cand[cell] = 0;
    if (store.autoRemoveNotes) {
      for (final p in peers[cell]) {
        game.cand[p] &= ~(1 << digit);
      }
    }
  }

  void erase() {
    if (locked || selected < 0 || game.isGiven(selected)) return;
    if (game.grid[selected] == 0 && game.cand[selected] == 0) return;
    _clearTransient();
    _push();
    game.grid[selected] = 0;
    game.cand[selected] = 0;
    _changed();
  }

  void toggleNotes() {
    if (locked) return;
    notesMode = !notesMode;
    notifyListeners();
  }

  // ── 撤销 / 重做 ────────────────────────────────────────

  /// 恢复快照，并把选中移到数字有变化的格（没有则移到笔记有变化的格），让人看到撤销了什么
  void _restore(_Snapshot s) {
    var moved = -1;
    for (var i = 0; i < 81 && moved < 0; i++) {
      if (game.grid[i] != s.grid[i]) moved = i;
    }
    for (var i = 0; i < 81 && moved < 0; i++) {
      if (game.cand[i] != s.cand[i]) moved = i;
    }
    game.grid = Uint8List.fromList(s.grid);
    game.cand = Uint16List.fromList(s.cand);
    if (moved >= 0) selected = moved;
  }

  void undo() {
    if (locked || _undo.isEmpty) return;
    _clearTransient();
    _redo.add(_Snapshot(game));
    _restore(_undo.removeLast());
    _changed();
  }

  void redo() {
    if (locked || _redo.isEmpty) return;
    _clearTransient();
    _undo.add(_Snapshot(game));
    _restore(_redo.removeLast());
    _changed();
  }

  // ── 笔记 ───────────────────────────────────────────────

  /// 为所有空格填上候选数（按当前盘面排除）
  void fillNotes() {
    if (locked) return;
    _clearTransient();
    _push();
    game.cand = SudokuCore.autoCandidates(game.rules, game.grid);
    _changed();
  }

  void clearNotes() {
    if (locked) return;
    _clearTransient();
    _push();
    game.cand = Uint16List(81);
    _changed();
  }

  // ── 提示 ───────────────────────────────────────────────

  /// 盘面每变一次加 1，用来判断后台算出的提示是否已经过时
  int _version = 0;
  bool _disposed = false;

  /// 正在后台找提示
  bool thinking = false;

  /// 找下一步。技巧引擎基于笔记工作，所以缺失或记错的笔记会先补全。
  /// 搜索在后台 isolate 里进行，期间界面照常响应；盘面若被改动，结果作废。
  Future<HintOutcome> requestHint() async {
    if (thinking) return HintOutcome.busy;
    _clearTransient();
    final wrong = {
      for (var i = 0; i < 81; i++)
        if (isWrong(i)) i,
    };
    if (wrong.isNotEmpty) {
      flagged = wrong;
      notifyListeners();
      return HintOutcome.wrongDigits;
    }
    // 先把缺失或记错的笔记补全
    final auto = SudokuCore.autoCandidates(game.rules, game.grid);
    hintFilledNotes = false;
    Uint16List? fixed;
    for (var i = 0; i < 81; i++) {
      if (game.grid[i] != 0) continue;
      if (game.cand[i] & (1 << game.solution[i]) == 0) {
        fixed ??= Uint16List.fromList(game.cand);
        fixed[i] = auto[i];
      }
    }
    if (fixed != null) {
      _push();
      game.cand = fixed;
      hintFilledNotes = true;
    }
    final version = _version;
    thinking = true;
    notifyListeners();
    SudokuHint? h;
    try {
      h = await SudokuCore.hintAsync(game.rules, game.grid, game.cand);
      if (!_disposed && version == _version && h != null && !_sound(h)) {
        // 保险：结论与答案矛盾时，改用重新计算的候选数再找一次
        if (fixed == null) _push();
        game.cand = auto;
        hintFilledNotes = true;
        h = await SudokuCore.hintAsync(game.rules, game.grid, game.cand);
        if (h != null && !_sound(h)) h = null;
      }
    } finally {
      thinking = false;
    }
    if (_disposed) return HintOutcome.stale;
    if (version != _version || locked) {
      notifyListeners();
      return HintOutcome.stale;
    }
    if (h != null) {
      _setHint(h);
      if (h.isPlacement) selected = h.cell;
      _changed();
      return HintOutcome.found;
    }
    // 兜底：揭示一格（优先当前选中的空格）
    var cell = selected >= 0 && game.grid[selected] == 0
        ? selected
        : game.grid.indexOf(0);
    if (cell < 0) cell = 0;
    _setHint(
      SudokuHint(
        technique: 0,
        cell: cell,
        digit: game.solution[cell],
        eliminations: const {},
        causes: const {},
        houses: const [],
        chains: const [],
      ),
    );
    selected = cell;
    _changed();
    return HintOutcome.revealed;
  }

  /// 提示的结论是否与答案一致
  bool _sound(SudokuHint h) {
    if (h.isPlacement && game.solution[h.cell] != h.digit) return false;
    for (final e in h.eliminations.entries) {
      if (e.value & (1 << game.solution[e.key]) != 0) return false;
    }
    return true;
  }

  void applyHint() {
    final h = hint;
    if (h == null || locked) return;
    _push();
    h.eliminations.forEach((cell, mask) => game.cand[cell] &= ~mask);
    if (h.isPlacement) _place(h.cell, h.digit);
    game.hintsUsed++;
    _clearTransient();
    _changed();
    _checkFinished();
  }

  void dismissHint() {
    if (hint == null && flagged.isEmpty) return;
    _clearTransient();
    notifyListeners();
  }

  // ── 对局生命周期 ────────────────────────────────────────

  void setPaused(bool value) {
    if (game.finished || paused == value) return;
    paused = value;
    if (value) store.saveGame(game);
    notifyListeners();
  }

  /// 离开对局页面前调用
  void save() {
    if (!game.finished) store.saveGame(game);
  }

  // ── 推理草稿 ────────────────────────────────────────────

  DraftController? _draft;

  /// 草稿（进过一次草稿模式后就保留，直到换题或重来）
  DraftController? get draft => _draft;
  bool drafting = false;

  /// 草稿用的局面：格里有笔记用笔记，没有就用自动候选数
  DraftBoard _draftBoard() {
    final auto = SudokuCore.autoCandidates(game.rules, game.grid);
    final cand = Uint16List(81);
    for (var i = 0; i < 81; i++) {
      if (game.grid[i] == 0) {
        cand[i] = game.cand[i] != 0 ? game.cand[i] : auto[i];
      }
    }
    return DraftBoard(game.rules, Uint8List.fromList(game.grid), cand);
  }

  void toggleDraft() {
    if (drafting) {
      drafting = false;
      _draft?.anchor = -1;
      notifyListeners();
      return;
    }
    if (locked) return;
    _clearTransient();
    lockedDigit = 0;
    final d = _draft;
    if (d == null) {
      _draft = DraftController(_draftBoard())..addListener(notifyListeners);
    } else {
      d.rebase(_draftBoard());
    }
    drafting = true;
    notifyListeners();
  }

  /// 把草稿推出的结论用到盘面上。结论与答案冲突时（说明笔记里删错了候选数）返回 false。
  bool applyDerivation(Derivation d) {
    final draft = _draft;
    if (locked || draft == null) return false;
    if ((game.solution[d.cell] == d.digit) != d.place) return false;
    _push();
    if (d.place) {
      _place(d.cell, d.digit);
    } else {
      if (game.cand[d.cell] == 0) game.cand[d.cell] = draft.board.cand[d.cell];
      game.cand[d.cell] &= ~(1 << d.digit);
    }
    _changed();
    _checkFinished();
    if (game.finished) {
      drafting = false;
    } else {
      draft.rebase(_draftBoard());
    }
    return true;
  }

  void _dropDraft() {
    _draft?.dispose();
    _draft = null;
    drafting = false;
  }

  void restart() {
    _dropDraft();
    _clearTransient();
    _undo.clear();
    _redo.clear();
    game.grid = Uint8List.fromList(game.puzzle);
    game.cand = Uint16List(81);
    game.elapsed = 0;
    game.hintsUsed = 0;
    game.mistakes = 0;
    elapsed.value = 0;
    selected = -1;
    lockedDigit = 0;
    _lastDigit = 0;
    paused = false;
    _changed();
  }

  void _checkFinished() {
    if (game.finished) return;
    for (var i = 0; i < 81; i++) {
      if (game.grid[i] != game.solution[i]) return;
    }
    game.finished = true;
    lockedDigit = 0;
    _lastDigit = 0;
    selected = -1;
    store.saveGame(null);
    final stats = store.recordWin(game);
    notifyListeners();
    onFinished?.call(stats);
  }

  @override
  void dispose() {
    _dropDraft();
    _disposed = true;
    _timer.cancel();
    elapsed.dispose();
    super.dispose();
  }
}

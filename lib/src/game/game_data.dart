import 'dart:typed_data';

import '../core/sudoku_core.dart';

/// 一局游戏的全部可存档状态
class GameData {
  GameData({
    required this.serial,
    required this.rules,
    required this.level,
    required this.puzzle,
    required this.solution,
    Uint8List? grid,
    Uint16List? cand,
    this.elapsed = 0,
    this.hintsUsed = 0,
    this.mistakes = 0,
    this.finished = false,
  }) : grid = grid ?? Uint8List.fromList(puzzle),
       cand = cand ?? Uint16List(81);

  factory GameData.fromPuzzle(GeneratedPuzzle p) => GameData(
    serial: p.serial,
    rules: p.rules,
    level: p.level,
    puzzle: p.puzzle,
    solution: p.solution,
  );

  final String serial;
  final Rules rules;
  int get variant => rules.variant;

  /// 1..6；0 表示超纲（连网推理也解不完）
  final int level;

  /// 题面（0 为空）
  final Uint8List puzzle;
  final Uint8List solution;

  /// 当前盘面
  Uint8List grid;

  /// 笔记：每格一个位图，第 d 位表示候选数 d
  Uint16List cand;
  int elapsed;
  int hintsUsed;
  int mistakes;
  bool finished;

  bool isGiven(int cell) => puzzle[cell] != 0;

  int get filled => grid.where((d) => d != 0).length;

  Map<String, dynamic> toJson() => {
    'serial': serial,
    'variant': variant,
    if (rules.layout != null) 'layout': trimLayout(rules.layout!),
    'level': level,
    'puzzle': puzzle.join(),
    'solution': solution.join(),
    'grid': grid.join(),
    'cand': cand.toList(),
    'elapsed': elapsed,
    'hints': hintsUsed,
    'mistakes': mistakes,
  };

  static GameData? fromJson(Map<String, dynamic> j) {
    Uint8List? digits(Object? s) {
      if (s is! String || s.length != 81) return null;
      final out = Uint8List(81);
      for (var i = 0; i < 81; i++) {
        final d = s.codeUnitAt(i) - 0x30;
        if (d < 0 || d > 9) return null;
        out[i] = d;
      }
      return out;
    }

    final puzzle = digits(j['puzzle']);
    final solution = digits(j['solution']);
    final grid = digits(j['grid']);
    final cand = j['cand'];
    final variant = j['variant'], level = j['level'];
    final serial = j['serial'], layout = j['layout'];
    if (puzzle == null || solution == null || grid == null) return null;
    if (cand is! List || cand.length != 81) return null;
    if (variant is! int || !isPlayable(variant)) {
      return null;
    }
    // 旧版本的存档没有序列号，无法继续
    if (serial is! String) return null;
    if (variant >= kJigsaw &&
        (layout is! List ||
            layout.length < kLegacyLayoutSize ||
            layout.length > kLayoutSize)) {
      return null;
    }
    if (level is! int || level < 0 || level > kLevelMax) return null;
    final rules = Rules(
      variant,
      layout is List ? Uint8List.fromList(layout.cast<int>()) : null,
    );
    if (!rules.layoutOk) return null;
    return GameData(
      serial: serial,
      rules: rules,
      level: level,
      puzzle: puzzle,
      solution: solution,
      grid: grid,
      cand: Uint16List.fromList([for (final c in cand) (c as int) & 0x3FE]),
      elapsed: (j['elapsed'] as int?) ?? 0,
      hintsUsed: (j['hints'] as int?) ?? 0,
      mistakes: (j['mistakes'] as int?) ?? 0,
    );
  }
}

/// 存档时去掉 layout 末尾的 0（规则清单之后全是 0），读入时 [Rules] 会补回
List<int> trimLayout(Uint8List l) {
  var n = l.length;
  while (n > kLegacyLayoutSize && l[n - 1] == 0) {
    n--;
  }
  return l.sublist(0, n).toList();
}

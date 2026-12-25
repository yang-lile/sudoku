import 'dart:typed_data';

import '../core/sudoku_core.dart';

/// 一局游戏的全部可存档状态
class GameData {
  GameData({
    required this.variant,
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
    variant: p.variant,
    level: p.level,
    puzzle: p.puzzle,
    solution: p.solution,
  );

  final int variant;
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
    'variant': variant,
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
    if (puzzle == null || solution == null || grid == null) return null;
    if (cand is! List || cand.length != 81) return null;
    if (variant is! int || variant < 0 || variant > 5) return null;
    if (level is! int || level < 1 || level > 5) return null;
    return GameData(
      variant: variant,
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

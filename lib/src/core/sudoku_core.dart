// 对 C 核心的 Dart 封装：负责内存分配与结果解码，上层不接触指针。
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'bindings.dart';

/// 与 sudoku_core.h 保持一致
const int kTechniqueCount = 22;
const int kMaxHouses = 32;
const int kHintCap = 1024;

/// 一道生成好的题目
class GeneratedPuzzle {
  const GeneratedPuzzle({
    required this.variant,
    required this.level,
    required this.puzzle,
    required this.solution,
    required this.score,
    required this.hardestTechnique,
    required this.techniqueCounts,
    required this.attempts,
  });

  final int variant;

  /// 算法评估出的实际难度 1..5
  final int level;
  final Uint8List puzzle;
  final Uint8List solution;
  final int score;
  final int hardestTechnique;
  final List<int> techniqueCounts;
  final int attempts;
}

/// 链上的一个节点：某格的某候选数为真 / 为假
class ChainNode {
  const ChainNode(this.cell, this.digit, this.on);
  final int cell;
  final int digit;
  final bool on;
}

/// 一步提示
class SudokuHint {
  const SudokuHint({
    required this.technique,
    required this.cell,
    required this.digit,
    required this.eliminations,
    required this.causes,
    required this.houses,
    required this.chains,
  });

  final int technique;

  /// 要填数的格，-1 表示这一步只删候选数
  final int cell;
  final int digit;

  /// 格号 → 要删掉的候选数位图
  final Map<int, int> eliminations;

  /// 格号 → 作为依据的候选数位图
  final Map<int, int> causes;
  final List<int> houses;

  /// 链（强制链有两段）
  final List<List<ChainNode>> chains;

  bool get isPlacement => cell >= 0;
}

class SudokuCore {
  SudokuCore._();

  static final Map<int, List<List<int>>> _houses = {};

  /// 该变体的所有区域：前 27 个是 9 行、9 列、9 宫，之后是额外区域
  static List<List<int>> houses(int variant) =>
      _houses.putIfAbsent(variant, () {
        return using((arena) {
          final buf = arena<Uint8>(kMaxHouses * 9);
          final n = sdkTopology(variant, buf);
          return [
            for (var h = 0; h < n; h++)
              [for (var k = 0; k < 9; k++) buf[h * 9 + k]],
          ];
        });
      });

  /// 额外区域（对角线、窗口等），用于棋盘着色
  static List<List<int>> extraHouses(int variant) =>
      houses(variant).sublist(27);

  static GeneratedPuzzle generateSync(int variant, int level, int seed) {
    return using((arena) {
      final puzzle = arena<Uint8>(81);
      final solution = arena<Uint8>(81);
      final info = arena<Int32>(4 + kTechniqueCount);
      final got = sdkGenerate(variant, level, seed, puzzle, solution, info);
      return GeneratedPuzzle(
        variant: variant,
        level: got,
        puzzle: Uint8List.fromList(puzzle.asTypedList(81)),
        solution: Uint8List.fromList(solution.asTypedList(81)),
        score: info[0],
        hardestTechnique: info[1],
        techniqueCounts: [
          for (var i = 0; i < kTechniqueCount; i++) info[3 + i],
        ],
        attempts: info[3 + kTechniqueCount],
      );
    });
  }

  /// 在后台 isolate 中出题，不阻塞界面
  static Future<GeneratedPuzzle> generate(int variant, int level, int seed) =>
      Isolate.run(() => generateSync(variant, level, seed));

  static int countSolutions(int variant, Uint8List grid, {int limit = 2}) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      return sdkCountSolutions(variant, g, limit, nullptr);
    });
  }

  /// 评估难度：1..5；0 = 现有技巧解不完；-1 = 无解或多解
  static int grade(int variant, Uint8List grid) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      return sdkGrade(variant, g, nullptr);
    });
  }

  /// 与同区域其他格数字重复的格
  static Set<int> conflicts(int variant, Uint8List grid) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      final bad = arena<Uint8>(81);
      if (sdkConflicts(variant, g, bad) == 0) return <int>{};
      return {
        for (var i = 0; i < 81; i++)
          if (bad[i] != 0) i,
      };
    });
  }

  static Uint16List autoCandidates(int variant, Uint8List grid) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      final c = arena<Uint16>(81);
      sdkAutoCandidates(variant, g, c);
      return Uint16List.fromList(c.asTypedList(81));
    });
  }

  static SudokuHint? hint(int variant, Uint8List grid, Uint16List cand) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      final c = arena<Uint16>(81)..asTypedList(81).setAll(0, cand);
      final out = arena<Int32>(kHintCap);
      final n = sdkHint(variant, g, c, out, kHintCap);
      if (n == 0) return null;
      final ne = out[3], nc = out[4], nh = out[5], nk = out[6];
      var p = 7;
      final elim = <int, int>{};
      for (var i = 0; i < ne; i++, p += 2) {
        elim[out[p]] = out[p + 1];
      }
      final causes = <int, int>{};
      for (var i = 0; i < nc; i++, p += 2) {
        causes[out[p]] = out[p + 1];
      }
      final hs = [for (var i = 0; i < nh; i++) out[p + i]];
      p += nh;
      final chains = <List<ChainNode>>[];
      var cur = <ChainNode>[];
      for (var i = 0; i < nk; i++, p += 3) {
        if (out[p] < 0) {
          chains.add(cur);
          cur = <ChainNode>[];
        } else {
          cur.add(ChainNode(out[p], out[p + 1], out[p + 2] != 0));
        }
      }
      if (cur.isNotEmpty) chains.add(cur);
      return SudokuHint(
        technique: out[0],
        cell: out[1],
        digit: out[2],
        eliminations: elim,
        causes: causes,
        houses: hs,
        chains: chains,
      );
    });
  }
}

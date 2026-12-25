// 对 C 核心的 Dart 封装：负责内存分配与结果解码，上层不接触指针。
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'bindings.dart';

/// 与 sudoku_core.h 保持一致
const int kTechniqueCount = 26;
const int kMaxHouses = 32;
const int kHintCap = 1024;
const int kLayoutSize = 162;
const int kNumberBits = 35;
const int kSerialCap = 16;
const int kJigsaw = 6;
const int kKiller = 7;

/// 可以玩的题族数量（与玩法编号相同）；之后的"随机摆放"只用于统计
const int kPlayableFamilies = 8;

/// 一套规则：玩法编号，以及锯齿 / 杀手需要的附加布局
class Rules {
  Rules(this.variant, [Uint8List? layout])
    : layout = layout != null && (variant == kJigsaw || variant == kKiller)
          ? layout
          : null,
      assert(layout == null || layout.length == kLayoutSize);

  final int variant;

  /// 前 81 个是每格所属的宫（锯齿）或笼子（杀手），之后是各笼子的和
  final Uint8List? layout;

  bool get isKiller => variant == kKiller && layout != null;

  /// 所有区域：前 27 个是 9 行、9 列、9 宫，之后是额外区域
  late final List<List<int>> houses = using((arena) {
    final buf = arena<Uint8>(kMaxHouses * 9);
    final n = sdkTopology(variant, _layout(arena), buf);
    return [
      for (var h = 0; h < n; h++) [for (var k = 0; k < 9; k++) buf[h * 9 + k]],
    ];
  });

  /// 额外区域（对角线、窗口等）包含的格，用于棋盘着色
  late final Set<int> extraCells = {for (final h in houses.skip(27)) ...h};

  /// 每格所属的宫
  late final List<int> boxOf = () {
    final out = List.filled(81, 0);
    for (var b = 0; b < 9; b++) {
      for (final c in houses[18 + b]) {
        out[c] = b;
      }
    }
    return out;
  }();

  int cageOf(int cell) => layout![cell];
  int cageSum(int cage) => layout![81 + cage];

  Pointer<Uint8> _layout(Arena arena) {
    final l = layout;
    if (l == null) return nullptr;
    return arena<Uint8>(kLayoutSize)..asTypedList(kLayoutSize).setAll(0, l);
  }
}

/// 一道由序列号确定的题目
class GeneratedPuzzle {
  const GeneratedPuzzle({
    required this.serial,
    required this.rules,
    required this.level,
    required this.puzzle,
    required this.solution,
  });

  final String serial;
  final Rules rules;

  /// 算法评估出的难度 1..5；0 表示现有技巧解不完
  final int level;
  final Uint8List puzzle;
  final Uint8List solution;
}

enum SerialError { malformed, otherVersion, notPlayable }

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

  static String encodeSerial(int family, int number) => using((arena) {
    final out = arena<Uint8>(kSerialCap).cast<Utf8>();
    if (sdkSerialEncode(family, number, out) != 1) {
      throw ArgumentError('序列号参数超出范围：$family, $number');
    }
    return out.toDartString();
  });

  /// 解析序列号。成功时 error 为空。
  static ({int family, int number, SerialError? error}) decodeSerial(
    String text,
  ) => using((arena) {
    // 内嵌的 0 字符会截断 C 字符串，直接视为格式错误
    if (text.length > 40 || text.contains('\x00')) {
      return (family: 0, number: 0, error: SerialError.malformed);
    }
    final family = arena<Int32>();
    final number = arena<Uint64>();
    final ok = sdkSerialDecode(
      text.toNativeUtf8(allocator: arena),
      family,
      number,
    );
    if (ok != 1) {
      return (
        family: 0,
        number: 0,
        error: ok < 0 ? SerialError.otherVersion : SerialError.malformed,
      );
    }
    return (
      family: family.value,
      number: number.value,
      error: family.value < kPlayableFamilies ? null : SerialError.notPlayable,
    );
  });

  /// 由玩法和编号得到题目，任何设备上结果都相同
  static GeneratedPuzzle makeSync(int variant, int number) => using((arena) {
    final puzzle = arena<Uint8>(81);
    final solution = arena<Uint8>(81);
    final layout = arena<Uint8>(kLayoutSize);
    sdkMake(variant, number, puzzle, solution, layout);
    final level = sdkGrade(variant, layout, puzzle, nullptr);
    return _result(variant, number, level, puzzle, solution, layout);
  });

  /// 从编号 [start] 起找一道指定难度的题；找不到时返回最接近的
  static GeneratedPuzzle findSync(int variant, int level, int start) =>
      using((arena) {
        final puzzle = arena<Uint8>(81);
        final solution = arena<Uint8>(81);
        final layout = arena<Uint8>(kLayoutSize);
        final number = arena<Uint64>();
        final got = sdkFind(
          variant,
          level,
          start,
          400,
          number,
          puzzle,
          solution,
          layout,
          nullptr,
        );
        return _result(variant, number.value, got, puzzle, solution, layout);
      });

  static GeneratedPuzzle _result(
    int variant,
    int number,
    int level,
    Pointer<Uint8> puzzle,
    Pointer<Uint8> solution,
    Pointer<Uint8> layout,
  ) => GeneratedPuzzle(
    serial: encodeSerial(variant, number),
    rules: Rules(variant, Uint8List.fromList(layout.asTypedList(kLayoutSize))),
    level: level,
    puzzle: Uint8List.fromList(puzzle.asTypedList(81)),
    solution: Uint8List.fromList(solution.asTypedList(81)),
  );

  /// 在后台 isolate 中按难度找题，不阻塞界面
  static Future<GeneratedPuzzle> find(int variant, int level) {
    final r = Random.secure();
    final start = (r.nextInt(1 << 17) << 18) | r.nextInt(1 << 18);
    return Isolate.run(() => findSync(variant, level, start));
  }

  static Future<GeneratedPuzzle> make(int variant, int number) =>
      Isolate.run(() => makeSync(variant, number));

  static int countSolutions(Rules rules, Uint8List grid, {int limit = 2}) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      return sdkCountSolutions(
        rules.variant,
        rules._layout(arena),
        g,
        limit,
        nullptr,
      );
    });
  }

  /// 评估难度：1..5；0 = 现有技巧解不完；-1 = 无解或多解
  static int grade(Rules rules, Uint8List grid) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      return sdkGrade(rules.variant, rules._layout(arena), g, nullptr);
    });
  }

  /// 与同区域其他格数字重复的格
  static Set<int> conflicts(Rules rules, Uint8List grid) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      final bad = arena<Uint8>(81);
      if (sdkConflicts(rules.variant, rules._layout(arena), g, bad) == 0) {
        return <int>{};
      }
      return {
        for (var i = 0; i < 81; i++)
          if (bad[i] != 0) i,
      };
    });
  }

  static Uint16List autoCandidates(Rules rules, Uint8List grid) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      final c = arena<Uint16>(81);
      sdkAutoCandidates(rules.variant, rules._layout(arena), g, c);
      return Uint16List.fromList(c.asTypedList(81));
    });
  }

  static SudokuHint? hint(Rules rules, Uint8List grid, Uint16List cand) {
    return using((arena) {
      final g = arena<Uint8>(81)..asTypedList(81).setAll(0, grid);
      final c = arena<Uint16>(81)..asTypedList(81).setAll(0, cand);
      final out = arena<Int32>(kHintCap);
      final n = sdkHint(
        rules.variant,
        rules._layout(arena),
        g,
        c,
        out,
        kHintCap,
      );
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

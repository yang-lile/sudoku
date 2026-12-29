// 对 C 核心的 Dart 封装：负责内存分配与结果解码，上层不接触指针。
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'bindings.dart';

/// 与 sudoku_core.h 保持一致
const int kTechniqueCount = 31;
const int kMaxHouses = 32;
const int kMaxPeers = 40;
const int kHintCap = 4096;

/// 最高难度（大师：需要网推理）；0 为超纲
const int kLevelMax = 6;

/// 网推理技巧的编号范围
const int kNetContradiction = 26;
const int kCellNet = 27;
const int kUnitNet = 28;
const int kDeepNet = 29;

/// 规则排除：变体规则容不下的候选数。提示的 digit 是规则清单里的条目序号
const int kRuleTechnique = 30;

/// layout 的字节数；早期存档只有 162 字节（之后补 0）
const int kLayoutSize = 1024;
const int kLegacyLayoutSize = 162;
const int kItemsAt = 162;
const int kNumberBits = 35;
const int kSerialCap = 16;
const int kJigsaw = 6;
const int kKiller = 7;

/// 题族 8 是"随机摆放"，只用于统计
const int kFamilyRandom = 8;
const int kFamilyCount = 22;

/// 规则变体：标准规则之上再加一条规则（线、点、外提示）
const int kAntiKnight = 9;
const int kAntiKing = 10;
const int kNonConsecutive = 11;
const int kOddEven = 12;
const int kKropki = 13;
const int kXV = 14;
const int kInequality = 15;
const int kThermo = 16;
const int kArrow = 17;
const int kWhisper = 18;
const int kRenban = 19;
const int kSandwich = 20;
const int kLittleKiller = 21;

bool isPlayable(int family) =>
    family >= 0 && family < kFamilyCount && family != kFamilyRandom;

/// 区域类玩法（0..7）
const List<int> kClassicVariants = [0, 1, 2, 3, 4, 5, 6, 7];

/// 规则类玩法
const List<int> kRuleVariants = [
  kAntiKnight,
  kAntiKing,
  kNonConsecutive,
  kOddEven,
  kKropki,
  kXV,
  kInequality,
  kThermo,
  kArrow,
  kWhisper,
  kRenban,
  kSandwich,
  kLittleKiller,
];

const List<int> kPlayableVariants = [...kClassicVariants, ...kRuleVariants];

/// 规则清单里的种类（与 SDK_R_* 相同）
enum RuleKind {
  end,
  antiKnight,
  antiKing,
  nonConsecutive,
  odd,
  even,
  white,
  black,
  x,
  v,
  less,
  thermo,
  arrow,
  whisper,
  renban,
  sandwich,
  littleKiller,
}

/// 规则清单里的一条：一条线、一个点或一个盘外提示
class RuleItem {
  const RuleItem(this.kind, this.cells, this.a, this.b);
  final RuleKind kind;

  /// 线按顺序排列（温度计从球端起，箭头第一格是圆圈，小杀手第一格挨着箭头）
  final List<int> cells;
  final int a;
  final int b;

  bool get outside =>
      kind == RuleKind.sandwich || kind == RuleKind.littleKiller;
}

/// 一套规则：玩法编号，以及锯齿 / 杀手 / 规则变体需要的附加布局
class Rules {
  Rules(this.variant, [Uint8List? layout])
    : layout =
          layout != null &&
              (variant == kJigsaw ||
                  variant == kKiller ||
                  variant > kFamilyRandom)
          ? _pad(layout)
          : null;

  static Uint8List _pad(Uint8List l) {
    if (l.length == kLayoutSize) return l;
    final out = Uint8List(kLayoutSize);
    out.setRange(0, min(l.length, kLayoutSize), l);
    return out;
  }

  final int variant;

  /// 前 81 个是每格所属的宫（锯齿）或笼子（杀手），之后是各笼子的和，
  /// 从 [kItemsAt] 起是规则清单
  final Uint8List? layout;

  bool get isKiller => variant == kKiller && layout != null;

  /// 规则清单
  late final List<RuleItem> items = () {
    final l = layout;
    if (l == null || variant <= kFamilyRandom) return const <RuleItem>[];
    final out = <RuleItem>[];
    var at = kItemsAt;
    while (at + 4 <= l.length && l[at] != 0 && l[at] < RuleKind.values.length) {
      final n = l[at + 1];
      if (at + 4 + n > l.length) break;
      out.add(
        RuleItem(
          RuleKind.values[l[at]],
          List.unmodifiable(l.sublist(at + 4, at + 4 + n)),
          l[at + 2],
          l[at + 3],
        ),
      );
      at += 4 + n;
    }
    return out;
  }();

  /// 有盘外提示（三明治、小杀手）时，棋盘四周要留白
  late final bool hasOutside = items.any((e) => e.outside);

  /// 规则清单能否完整生效（C 核心解析时没有格式错误、也没有超出容量）。
  /// 为 false 时部分规则会被忽略，题目可能不再唯一，存档应当丢弃。
  late final bool layoutOk = using(
    (arena) => sdkLayoutOk(variant, _layout(arena)) != 0,
  );

  /// 每格的同区格：数字必须不同的格（区域、杀手笼子、无马、无王）
  late final List<Set<int>> peers = using((arena) {
    final buf = arena<Uint8>(81 * kMaxPeers);
    final n = arena<Uint8>(81);
    sdkPeers(variant, _layout(arena), buf, n);
    return [
      for (var c = 0; c < 81; c++)
        {for (var k = 0; k < n[c]; k++) buf[c * kMaxPeers + k]},
    ];
  });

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

  /// 算法评估出的难度 1..6；0 表示连网推理也解不完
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

/// 网推理分支里的一步
enum NetEventKind {
  /// 假设格 = 数字
  assume,

  /// 格里只剩这个候选数
  naked,

  /// 数字在区域里只剩这个位置
  hidden,

  /// 再假设格 = 数字会推出矛盾，所以格 ≠ 数字（嵌套网）
  sub,

  /// 矛盾：格没有候选数
  empty,

  /// 矛盾：数字在区域里没有位置
  noPlace,
}

class NetEvent {
  const NetEvent(this.kind, this.cell, this.digit, this.house);
  final NetEventKind kind;

  /// noPlace 时为 -1
  final int cell;
  final int digit;

  /// hidden / noPlace 涉及的区域，否则为 -1
  final int house;
}

/// 网的一个分支：从一个假设出发，只列出推出结论所必需的推理
class NetBranch {
  const NetBranch(this.cell, this.digit, this.dead, this.events);
  final int cell;
  final int digit;

  /// 这个分支推出了矛盾
  final bool dead;
  final List<NetEvent> events;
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
    this.branches = const [],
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

  /// 网推理的各个分支
  final List<NetBranch> branches;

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
      error: isPlayable(family.value) ? null : SerialError.notPlayable,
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

  /// 从编号 [start] 起找一道指定难度的题；找不到时返回最接近的。
  /// 分批查找：最多试 400 个编号，超过 [budget] 就停下（规则变体出题较慢）。
  static GeneratedPuzzle findSync(
    int variant,
    int level,
    int start, {
    Duration budget = const Duration(seconds: 4),
  }) => using((arena) {
    final puzzle = arena<Uint8>(81);
    final solution = arena<Uint8>(81);
    final layout = arena<Uint8>(kLayoutSize);
    final number = arena<Uint64>();
    const batch = 25, total = 400;
    final clock = Stopwatch()..start();
    final mask = (1 << kNumberBits) - 1;
    var best = start & mask, bestDiff = 1 << 30;
    for (var tried = 0; tried < total; tried += batch) {
      final got = sdkFind(
        variant,
        level,
        (start + tried) & mask,
        batch,
        number,
        puzzle,
        solution,
        layout,
        nullptr,
      );
      final diff = got == level ? 0 : (got <= 0 ? 99 : (level - got).abs());
      if (diff < bestDiff) {
        bestDiff = diff;
        best = number.value;
      }
      if (diff == 0 || clock.elapsed > budget) break;
    }
    return makeSync(variant, best);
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
      final ne = out[3], nc = out[4], nh = out[5], nk = out[6], nb = out[7];
      var p = 8;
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
      final branches = <NetBranch>[];
      for (var b = 0; b < nb; b++) {
        final cell = out[p], digit = out[p + 1], dead = out[p + 2] != 0;
        final n = out[p + 3];
        p += 4;
        final events = <NetEvent>[];
        for (var i = 0; i < n; i++, p += 4) {
          events.add(
            NetEvent(
              NetEventKind.values[out[p + 2]],
              out[p],
              out[p + 1],
              out[p + 3],
            ),
          );
        }
        branches.add(NetBranch(cell, digit, dead, events));
      }
      return SudokuHint(
        technique: out[0],
        cell: out[1],
        digit: out[2],
        eliminations: elim,
        causes: causes,
        houses: hs,
        chains: chains,
        branches: branches,
      );
    });
  }

  /// 在后台 isolate 里找提示。最难的题（嵌套网）可能要几百毫秒，不能占用界面线程。
  static Future<SudokuHint?> hintAsync(
    Rules rules,
    Uint8List grid,
    Uint16List cand,
  ) {
    final variant = rules.variant, layout = rules.layout;
    final g = Uint8List.fromList(grid), c = Uint16List.fromList(cand);
    return Isolate.run(() => hint(Rules(variant, layout), g, c));
  }

  /// 从题面开始连续应用 steps 步提示，返回此时的盘面和候选数。
  /// 用于技巧示例：引擎是确定的，同一道题每次都会走到同一个局面。
  static ({Uint8List grid, Uint16List cand})? replay(
    Rules rules,
    Uint8List puzzle,
    int steps,
  ) {
    final grid = Uint8List.fromList(puzzle);
    var cand = autoCandidates(rules, grid);
    for (var i = 0; i < steps; i++) {
      final h = hint(rules, grid, cand);
      if (h == null) return null;
      h.eliminations.forEach((c, m) => cand[c] &= ~m);
      if (h.isPlacement) {
        grid[h.cell] = h.digit;
        final auto = autoCandidates(rules, grid);
        for (var c = 0; c < 81; c++) {
          cand[c] &= auto[c];
        }
      }
    }
    return (grid: grid, cand: cand);
  }
}

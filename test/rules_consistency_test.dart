// 规则清单的格式在三处实现：C 核心（src/core/rules.c）、App（lib/src/core/sudoku_core.dart）
// 和种子站网页（server/web/app.js）。这里检查三者对编号与含义的理解一致。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku/src/core/sudoku_core.dart';

/// 头文件里 `NAME = 值` 形式的枚举常量
Map<String, int> _headerEnums() {
  final h = File('src/sudoku_core.h').readAsStringSync();
  return {
    for (final m in RegExp(r'\b(SDK_\w+)\s*=\s*(\d+)').allMatches(h))
      m[1]!: int.parse(m[2]!),
  };
}

int _headerDefine(String name) {
  final h = File('src/sudoku_core.h').readAsStringSync();
  final m = RegExp('#define $name\\s+(\\d+)').firstMatch(h);
  expect(m, isNotNull, reason: name);
  return int.parse(m![1]!);
}

/// 两格是否八邻相接（线上相邻的两格）
bool _touch(int a, int b) =>
    a != b && (a ~/ 9 - b ~/ 9).abs() <= 1 && (a % 9 - b % 9).abs() <= 1;

/// 两格是否上下左右相邻（点、XV、不等号）
bool _orth(int a, int b) =>
    (a ~/ 9 == b ~/ 9 && (a - b).abs() == 1) ||
    (a % 9 == b % 9 && (a - b).abs() == 9);

/// 按 Dart 端对规则的理解，检查一条规则在终盘 s 上成立；不成立时返回原因
String? _violation(RuleItem it, List<int> s) {
  final c = it.cells;
  final v = [for (final x in c) s[x]];
  bool line() =>
      [for (var i = 0; i + 1 < c.length; i++) _touch(c[i], c[i + 1])]
          .every((e) => e);
  switch (it.kind) {
    case RuleKind.odd:
      return c.length == 1 && v[0].isOdd ? null : '奇数格';
    case RuleKind.even:
      return c.length == 1 && v[0].isEven ? null : '偶数格';
    case RuleKind.white:
      return c.length == 2 && _orth(c[0], c[1]) && (v[0] - v[1]).abs() == 1
          ? null
          : '白点';
    case RuleKind.black:
      return c.length == 2 &&
              _orth(c[0], c[1]) &&
              (v[0] == 2 * v[1] || v[1] == 2 * v[0])
          ? null
          : '黑点';
    case RuleKind.x:
      return c.length == 2 && _orth(c[0], c[1]) && v[0] + v[1] == 10
          ? null
          : 'X';
    case RuleKind.v:
      return c.length == 2 && _orth(c[0], c[1]) && v[0] + v[1] == 5
          ? null
          : 'V';
    case RuleKind.less:
      return c.length == 2 && _orth(c[0], c[1]) && v[0] < v[1]
          ? null
          : '不等号：第一格较小';
    case RuleKind.thermo:
      for (var i = 0; i + 1 < v.length; i++) {
        if (v[i] >= v[i + 1]) return '温度计：从球端起严格递增';
      }
      return line() ? null : '温度计不连贯';
    case RuleKind.arrow:
      final body = v.skip(1).fold(0, (a, b) => a + b);
      return line() && v[0] == body ? null : '箭头：圆圈 = 箭身之和';
    case RuleKind.whisper:
      for (var i = 0; i + 1 < v.length; i++) {
        if ((v[i] - v[i + 1]).abs() < 5) return '耳语线：相邻两格差至少 5';
      }
      return line() ? null : '耳语线不连贯';
    case RuleKind.renban:
      final sorted = [...v]..sort();
      for (var i = 0; i + 1 < sorted.length; i++) {
        if (sorted[i + 1] != sorted[i] + 1) return '连号线：一组连续数';
      }
      return line() ? null : '连号线不连贯';
    case RuleKind.sandwich:
      if (c.length != 9) return '三明治：整行或整列';
      final row =
          c.every((x) => x ~/ 9 == c[0] ~/ 9) &&
          [for (var i = 0; i < 9; i++) c[i] == c[0] + i].every((e) => e);
      final col = [for (var i = 0; i < 9; i++) c[i] == c[0] + 9 * i]
          .every((e) => e);
      if (!row && !col) return '三明治：从左到右或从上到下';
      final p1 = v.indexOf(1), p9 = v.indexOf(9);
      final lo = p1 < p9 ? p1 : p9, hi = p1 < p9 ? p9 : p1;
      final sum = v.sublist(lo + 1, hi).fold(0, (a, b) => a + b);
      return sum == it.a ? null : '三明治：1 与 9 之间的和';
    case RuleKind.littleKiller:
      if (c.length < 3) return '小杀手：至少 3 格';
      final dr = c[1] ~/ 9 - c[0] ~/ 9, dc = c[1] % 9 - c[0] % 9;
      if (dr.abs() != 1 || dc.abs() != 1) return '小杀手：沿斜线';
      for (var i = 1; i < c.length; i++) {
        if (c[i] != c[0] + i * (dr * 9 + dc)) return '小杀手：沿斜线';
      }
      // 箭头在第一格之外：退一步就出盘；最后一格再走一步也出盘（贯穿整条斜线）
      bool outside(int r, int col) => r < 0 || r > 8 || col < 0 || col > 8;
      final r0 = c[0] ~/ 9 - dr, c0 = c[0] % 9 - dc;
      final r1 = c.last ~/ 9 + dr, c1 = c.last % 9 + dc;
      if (!outside(r0, c0) || !outside(r1, c1)) return '小杀手：贯穿整条斜线';
      return v.fold(0, (a, b) => a + b) == it.a ? null : '小杀手：斜线之和';
    case RuleKind.antiKnight:
    case RuleKind.antiKing:
    case RuleKind.nonConsecutive:
      if (c.isNotEmpty) return '全盘规则不带格子';
      for (var a = 0; a < 81; a++) {
        for (var b = a + 1; b < 81; b++) {
          final dr = (a ~/ 9 - b ~/ 9).abs(), dc = (a % 9 - b % 9).abs();
          final hit = switch (it.kind) {
            RuleKind.antiKnight => dr * dr + dc * dc == 5 && s[a] == s[b],
            RuleKind.antiKing => dr == 1 && dc == 1 && s[a] == s[b],
            _ => dr + dc == 1 && (s[a] - s[b]).abs() == 1,
          };
          if (hit) return '${it.kind.name}：$a 与 $b';
        }
      }
      return null;
    case RuleKind.end:
      return '清单里不应出现结束标记';
  }
}

/// 每个规则玩法应当只出现的规则种类
const _kindsOf = {
  kAntiKnight: {RuleKind.antiKnight},
  kAntiKing: {RuleKind.antiKing},
  kNonConsecutive: {RuleKind.nonConsecutive},
  kOddEven: {RuleKind.odd, RuleKind.even},
  kKropki: {RuleKind.white, RuleKind.black},
  kXV: {RuleKind.x, RuleKind.v},
  kInequality: {RuleKind.less},
  kThermo: {RuleKind.thermo},
  kArrow: {RuleKind.arrow},
  kWhisper: {RuleKind.whisper},
  kRenban: {RuleKind.renban},
  kSandwich: {RuleKind.sandwich},
  kLittleKiller: {RuleKind.littleKiller},
};

void main() {
  test('Dart 常量与 C 头文件一致', () {
    final e = _headerEnums();
    final names = {
      RuleKind.antiKnight: 'SDK_R_ANTIKNIGHT',
      RuleKind.antiKing: 'SDK_R_ANTIKING',
      RuleKind.nonConsecutive: 'SDK_R_NONCONSEC',
      RuleKind.odd: 'SDK_R_ODD',
      RuleKind.even: 'SDK_R_EVEN',
      RuleKind.white: 'SDK_R_WHITE',
      RuleKind.black: 'SDK_R_BLACK',
      RuleKind.x: 'SDK_R_X',
      RuleKind.v: 'SDK_R_V',
      RuleKind.less: 'SDK_R_LESS',
      RuleKind.thermo: 'SDK_R_THERMO',
      RuleKind.arrow: 'SDK_R_ARROW',
      RuleKind.whisper: 'SDK_R_WHISPER',
      RuleKind.renban: 'SDK_R_RENBAN',
      RuleKind.sandwich: 'SDK_R_SANDWICH',
      RuleKind.littleKiller: 'SDK_R_LITTLEKILLER',
    };
    for (final MapEntry(:key, :value) in names.entries) {
      expect(e[value], key.index, reason: value);
    }
    expect(e['SDK_R_KIND_COUNT'], RuleKind.values.length);
    expect(e['SDK_T_COUNT'], kTechniqueCount);
    expect(e['SDK_T_RULE'], kRuleTechnique);
    expect(e['SDK_FAMILY_COUNT'], kFamilyCount);
    expect(e['SDK_FAMILY_RANDOM'], kFamilyRandom);
    final families = {
      'SDK_JIGSAW': kJigsaw,
      'SDK_KILLER': kKiller,
      'SDK_ANTIKNIGHT': kAntiKnight,
      'SDK_ANTIKING': kAntiKing,
      'SDK_NONCONSEC': kNonConsecutive,
      'SDK_ODDEVEN': kOddEven,
      'SDK_KROPKI': kKropki,
      'SDK_XV': kXV,
      'SDK_INEQUALITY': kInequality,
      'SDK_THERMO': kThermo,
      'SDK_ARROW': kArrow,
      'SDK_WHISPER': kWhisper,
      'SDK_RENBAN': kRenban,
      'SDK_SANDWICH': kSandwich,
      'SDK_LITTLEKILLER': kLittleKiller,
    };
    for (final MapEntry(:key, :value) in families.entries) {
      expect(e[key], value, reason: key);
    }
    expect(_headerDefine('SDK_LAYOUT_SIZE'), kLayoutSize);
    expect(_headerDefine('SDK_ITEMS_AT'), kItemsAt);
    expect(_headerDefine('SDK_MAX_PEERS'), kMaxPeers);
  });

  test('网页端常量与 Dart 一致', () {
    final js = File('server/web/app.js').readAsStringSync();
    List<String> list(String name) {
      final m = RegExp('const $name = \\[([^\\]]*)\\]').firstMatch(js)!;
      return RegExp(r"'([^']*)'").allMatches(m[1]!).map((m) => m[1]!).toList();
    }

    expect(list('FAMILIES').length, kFamilyCount);
    expect(list('TECHS').length, kTechniqueCount);
    expect(
      RegExp(r'const RANDOM = (\d+)').firstMatch(js)![1],
      '$kFamilyRandom',
    );
    final r = RegExp(r'const R = \{([^}]*)\}').firstMatch(js)![1]!;
    final jsKinds = {
      for (final m in RegExp(r'(\w+): (\d+)').allMatches(r))
        m[1]!: int.parse(m[2]!),
    };
    final want = {
      'ODD': RuleKind.odd,
      'EVEN': RuleKind.even,
      'WHITE': RuleKind.white,
      'BLACK': RuleKind.black,
      'X': RuleKind.x,
      'V': RuleKind.v,
      'LESS': RuleKind.less,
      'THERMO': RuleKind.thermo,
      'ARROW': RuleKind.arrow,
      'WHISPER': RuleKind.whisper,
      'RENBAN': RuleKind.renban,
      'SANDWICH': RuleKind.sandwich,
      'LITTLE': RuleKind.littleKiller,
    };
    expect(jsKinds.keys.toSet(), want.keys.toSet());
    for (final MapEntry(:key, :value) in want.entries) {
      expect(jsKinds[key], value.index, reason: key);
    }
    // 网页端解析清单的起点与种类上限
    expect(js, contains('for (let at = $kItemsAt; '));
    expect(js, contains('l[at] < ${RuleKind.values.length};'));
  });

  test('规则清单的含义：C 出的每条规则，按 Dart 的理解在终盘上都成立', () {
    for (final variant in kRuleVariants) {
      for (var number = 0; number < 6; number++) {
        final p = SudokuCore.makeSync(variant, number);
        final tag = '$variant#$number';
        expect(p.rules.layoutOk, isTrue, reason: tag);
        expect(p.rules.items, isNotEmpty, reason: tag);
        final s = p.solution.toList();
        for (final (i, it) in p.rules.items.indexed) {
          expect(_kindsOf[variant], contains(it.kind), reason: '$tag 第 $i 条');
          expect(
            _violation(it, s),
            isNull,
            reason: '$tag 第 $i 条 ${it.kind.name} ${it.cells}',
          );
        }
        // 线之间不共用格子；盘外提示一处一个
        if ({kThermo, kArrow, kWhisper, kRenban}.contains(variant)) {
          final used = <int>{};
          for (final it in p.rules.items) {
            for (final c in it.cells) {
              expect(used.add(c), isTrue, reason: '$tag 格 $c 在两条线上');
            }
          }
        }
        if (variant == kLittleKiller) {
          final spots = <(int, int)>{};
          for (final it in p.rules.items) {
            final c = it.cells;
            final dr = c[1] ~/ 9 - c[0] ~/ 9, dc = c[1] % 9 - c[0] % 9;
            expect(
              spots.add((c[0] ~/ 9 - dr, c[0] % 9 - dc)),
              isTrue,
              reason: '$tag 盘外位置重复',
            );
          }
        }
      }
    }
  });

  test('损坏的规则清单会被识别', () {
    final p = SudokuCore.makeSync(kThermo, 0);
    expect(p.rules.layoutOk, isTrue);
    final l = Uint8List.fromList(p.rules.layout!);
    l[kItemsAt + 1] = 1; // 第一条温度计只剩一格
    expect(Rules(kThermo, l).layoutOk, isFalse);
    final bad = Uint8List.fromList(p.rules.layout!);
    bad[kItemsAt + 4] = 81; // 格号越界
    expect(Rules(kThermo, bad).layoutOk, isFalse);
    expect(Rules(0).layoutOk, isTrue);
  });
}

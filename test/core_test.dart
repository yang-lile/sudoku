// 经由 FFI 调用 C 核心的集成测试（flutter test 会通过 build hook 编译动态库）。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/examples.dart';
import 'package:sudoku/src/data/labels.dart';
import 'package:sudoku/src/game/explain.dart';
import 'package:sudoku/src/ui/example_page.dart';

void main() {
  test('序列号对应的题目永远不变（与服务端共用样本）', () {
    final lines = File('test/data/golden.txt').readAsLinesSync();
    expect(lines.length, greaterThan(20));
    for (final line in lines) {
      final f = line.split(' ');
      final s = SudokuCore.decodeSerial(f[0]);
      expect(
        s.error,
        s.family == 8 ? SerialError.notPlayable : isNull,
        reason: f[0],
      );
      expect(SudokuCore.encodeSerial(s.family, s.number), f[0]);
      if (s.error != null) continue;
      final p = SudokuCore.makeSync(s.family, s.number);
      expect(p.puzzle.join(), f[1], reason: f[0]);
      expect(p.solution.join(), f[2], reason: f[0]);
    }
  });

  test('序列号：宽松输入与错误识别', () {
    final text = SudokuCore.encodeSerial(0, 123456789);
    final s = SudokuCore.decodeSerial(
      ' ${text.toLowerCase().replaceAll('-', ' ')} ',
    );
    expect((s.family, s.number, s.error), (0, 123456789, null));
    expect(
      SudokuCore.decodeSerial(text.replaceFirst('C1', 'C2')).error,
      SerialError.otherVersion,
    );
    for (final bad in [
      '',
      'C1',
      'U1${text.substring(2)}',
      '${text}0',
      'C1-UUUU-UUUU',
      '数独',
      'a\x00b',
    ]) {
      expect(
        SudokuCore.decodeSerial(bad).error,
        SerialError.malformed,
        reason: bad,
      );
    }
    // 任意改动一个字符都应被校验位发现（5 位校验，允许极少数漏网）
    var missed = 0, total = 0;
    for (var i = 3; i < text.length; i++) {
      if (text[i] == '-') continue;
      for (final ch in '0123456789ABCDEFGHJKMNPQRSTVWXYZ'.split('')) {
        if (ch == text[i]) continue;
        total++;
        final t = text.replaceRange(i, i + 1, ch);
        if (SudokuCore.decodeSerial(t).error == null) missed++;
      }
    }
    expect(missed / total, lessThan(0.08));
  });

  test('文案与 C 核心的编号数量一致', () {
    expect(kTechniqueNames.length, kTechniqueCount);
    expect(kTechniqueHelp.length, kTechniqueCount);
    expect(kVariantNames.length, kFamilyCount);
    expect(kVariantRules.length, kFamilyCount);
    expect(kPlayableVariants.length, kFamilyCount - 1);
    expect(kPlayableVariants.where(isPlayable).length, kFamilyCount - 1);
    expect(kLevelNames.length, kLevelMax + 1);
    expect(kLevelHints.length, kLevelMax + 1);
  });

  test('拓扑：标准 27 个区域，变体带额外区域', () {
    expect(Rules(0).houses.length, 27);
    expect(Rules(1).houses.length, 29);
    expect(Rules(2).houses.length, 31);
    expect(Rules(5).houses.length, 30);
  });

  /// 按提示一步步解到底：不删正确答案、填的数都对、讲解结构完整
  void walk(GeneratedPuzzle p, String tag) {
    final rules = p.rules;
    expect(SudokuCore.countSolutions(rules, p.puzzle), 1, reason: tag);
    expect(SudokuCore.grade(rules, p.puzzle), p.level, reason: tag);
    final grid = Uint8List.fromList(p.puzzle);
    final cand = SudokuCore.autoCandidates(rules, grid);
    var guard = 0;
    while (grid.contains(0)) {
      final h = SudokuCore.hint(rules, grid, cand);
      if (h == null && p.level == 0) break; // 超纲：连网推理也推不完
      expect(h, isNotNull, reason: '$tag 提示中断');
      final steps = explainHint(h!, rules, grid, cand);
      expect(steps.last.conclusion, isTrue);
      expect(steps.where((s) => s.conclusion).length, 1);
      if (h.technique == kRuleTechnique) {
        expect(h.digit, inInclusiveRange(0, rules.items.length - 1));
        expect(steps.first.text, contains('看这条规则'), reason: tag);
      }
      h.eliminations.forEach((cell, mask) {
        expect(mask & (1 << p.solution[cell]), 0, reason: '$tag 删掉了正确答案');
        cand[cell] &= ~mask;
      });
      if (h.isPlacement) {
        expect(h.digit, p.solution[h.cell], reason: tag);
        grid[h.cell] = h.digit;
        final auto = SudokuCore.autoCandidates(rules, grid);
        for (var i = 0; i < 81; i++) {
          cand[i] &= auto[i];
        }
      }
      expect(++guard, lessThan(4000));
    }
    if (p.level == 0) return;
    expect(grid, p.solution, reason: tag);
    expect(SudokuCore.conflicts(rules, grid), isEmpty, reason: tag);
  }

  test('各玩法各等级：唯一解、定级一致、提示能解到底', () {
    for (final variant in kClassicVariants) {
      for (var level = 1; level <= kLevelMax; level++) {
        final p = SudokuCore.findSync(variant, level, variant * 100 + level);
        expect(p.level, inInclusiveRange(0, kLevelMax));
        // 杀手几乎没有高级以上的题，返回最接近的即可
        if (variant != kKiller) expect(p.level, level, reason: 'v=$variant');
        walk(p, 'v=$variant l=$level');
      }
    }
  });

  test('规则变体：出题、规则清单、提示能解到底', () {
    for (final variant in kRuleVariants) {
      for (final number in [0, 1, 2]) {
        final p = SudokuCore.makeSync(variant, number);
        final tag = '${kVariantNames[variant]} #$number';
        expect(p.rules.items, isNotEmpty, reason: tag);
        expect(SudokuCore.conflicts(p.rules, p.solution), isEmpty, reason: tag);
        walk(p, tag);
      }
      // 规则本身会被检查：只填一条规则的格，把其中一格改成不与同区格重复、
      // 却让这条规则不成立的数，应当报冲突
      final p = SudokuCore.makeSync(variant, 0);
      final items = p.rules.items.where((e) => e.cells.isNotEmpty);
      var caught = items.isEmpty; // 全盘规则（无马等）由同区格检查
      for (final item in items) {
        for (final c in item.cells) {
          for (var d = 1; d <= 9 && !caught; d++) {
            final g = Uint8List(81);
            for (final x in item.cells) {
              g[x] = p.solution[x];
            }
            if (d == g[c] || p.rules.peers[c].any((x) => g[x] == d)) continue;
            g[c] = d;
            caught = SudokuCore.conflicts(p.rules, g).isNotEmpty;
          }
        }
        // 整行都在规则里（三明治）时换不出新数字：改为互换其中两格
        for (final a in item.cells) {
          for (final b in item.cells) {
            if (caught || a >= b) continue;
            final g = Uint8List(81);
            for (final x in item.cells) {
              g[x] = p.solution[x];
            }
            final t = g[a];
            g[a] = g[b];
            g[b] = t;
            final dup = [
              a,
              b,
            ].any((c) => p.rules.peers[c].any((x) => g[x] == g[c]));
            if (!dup) caught = SudokuCore.conflicts(p.rules, g).isNotEmpty;
          }
        }
        if (caught) break;
      }
      expect(caught, isTrue, reason: kVariantNames[variant]);
    }
  });

  test('规则变体：旧的 162 字节 layout 与裁短存档可以读回', () {
    final p = SudokuCore.makeSync(kThermo, 7);
    final l = p.rules.layout!;
    var n = l.length;
    while (n > kLegacyLayoutSize && l[n - 1] == 0) {
      n--;
    }
    final back = Rules(kThermo, Uint8List.fromList(l.sublist(0, n)));
    expect(back.items.length, p.rules.items.length);
    expect(back.layout, l);
    final killer = SudokuCore.makeSync(kKiller, 3);
    final old = Rules(
      kKiller,
      Uint8List.fromList(killer.rules.layout!.sublist(0, kLegacyLayoutSize)),
    );
    expect(SudokuCore.countSolutions(old, killer.puzzle), 1);
  });

  test('网推理：公认的极难题定级为大师，分支逐条可回放', () {
    // Easter Monster
    const text =
        '100000002090400050006000700050903000000070000000850040700000600030009080002000001';
    final rules = Rules(0);
    final grid = Uint8List.fromList([
      for (final c in text.split('')) int.parse(c),
    ]);
    expect(SudokuCore.countSolutions(rules, grid), 1);
    expect(SudokuCore.grade(rules, grid), kLevelMax);
    final cand = SudokuCore.autoCandidates(rules, grid);
    final h = SudokuCore.hint(rules, grid, cand)!;
    expect(h.technique, inInclusiveRange(kNetContradiction, kDeepNet));
    expect(h.branches, isNotEmpty);
    for (final b in h.branches) {
      expect(cand[b.cell] & (1 << b.digit), isNot(0));
      expect(b.events, isNotEmpty);
      if (b.dead) {
        expect(
          b.events.last.kind,
          anyOf(NetEventKind.empty, NetEventKind.noPlace),
        );
      }
    }
    final steps = explainHint(h, rules, grid, cand);
    expect(steps.length, greaterThan(2));
    expect(steps.any((s) => s.placed.isNotEmpty), isTrue);
  });

  test('技巧示例：回放后下一步正好用到该技巧，讲解以结论收尾', () {
    expect(kTechniqueExamples.length, greaterThanOrEqualTo(25));
    for (final t in kTechniqueExamples.keys) {
      final ex = TechniqueExample.load(t);
      expect(ex, isNotNull, reason: '技巧 $t 的示例失效，请重新运行 tool/examples.c');
      expect(ex!.steps.length, greaterThanOrEqualTo(2), reason: '技巧 $t');
      expect(ex.steps.last.conclusion, isTrue);
      for (final s in ex.steps) {
        expect(s.text, isNotEmpty);
        for (final c in [...s.focus, ...s.marks.keys, ...s.placed.keys]) {
          expect(c, inInclusiveRange(0, 80));
        }
        for (final hs in s.houses) {
          expect(hs, lessThan(ex.puzzle.rules.houses.length));
        }
      }
    }
  });

  test('后台 isolate 找题', () async {
    final p = await SudokuCore.find(0, 3);
    expect(p.level, 3);
    expect(
      SudokuCore.makeSync(0, SudokuCore.decodeSerial(p.serial).number).puzzle,
      p.puzzle,
    );
  });

  test('冲突检测：重复数字与笼子的和', () {
    final g = Uint8List(81);
    g[0] = 5;
    g[8] = 5;
    expect(SudokuCore.conflicts(Rules(0), g), {0, 8});

    final k = SudokuCore.makeSync(kKiller, 1);
    final cells = [
      for (var c = 0; c < 81; c++)
        if (k.rules.cageOf(c) == k.rules.cageOf(0)) c,
    ];
    final bad = Uint8List(81);
    for (final c in cells) {
      bad[c] = k.solution[c];
    }
    expect(SudokuCore.conflicts(k.rules, bad), isEmpty);
    bad[cells[0]] = [
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      9,
    ].firstWhere((d) => !cells.map((c) => bad[c]).contains(d));
    expect(SudokuCore.conflicts(k.rules, bad), containsAll(cells));
  });
}

// 经由 FFI 调用 C 核心的集成测试（flutter test 会通过 build hook 编译动态库）。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/labels.dart';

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
      'X1${text.substring(2)}',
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
    expect(kVariantNames.length, kPlayableFamilies);
    expect(kVariantRules.length, kPlayableFamilies);
  });

  test('拓扑：标准 27 个区域，变体带额外区域', () {
    expect(Rules(0).houses.length, 27);
    expect(Rules(1).houses.length, 29);
    expect(Rules(2).houses.length, 31);
    expect(Rules(5).houses.length, 30);
  });

  test('各玩法各等级：唯一解、定级一致、提示能解到底', () {
    for (var variant = 0; variant < kPlayableFamilies; variant++) {
      for (var level = 1; level <= 5; level++) {
        final p = SudokuCore.findSync(variant, level, variant * 100 + level);
        final rules = p.rules;
        expect(p.level, inInclusiveRange(1, 5));
        // 杀手几乎没有高级以上的题，返回最接近的即可
        if (variant != kKiller) expect(p.level, level, reason: 'v=$variant');
        expect(SudokuCore.countSolutions(rules, p.puzzle), 1);
        expect(SudokuCore.grade(rules, p.puzzle), p.level);

        final grid = Uint8List.fromList(p.puzzle);
        final cand = SudokuCore.autoCandidates(rules, grid);
        var guard = 0;
        while (grid.contains(0)) {
          final h = SudokuCore.hint(rules, grid, cand);
          expect(h, isNotNull, reason: 'v=$variant l=$level 提示中断');
          h!.eliminations.forEach((cell, mask) {
            expect(mask & (1 << p.solution[cell]), 0, reason: '删掉了正确答案');
            cand[cell] &= ~mask;
          });
          if (h.isPlacement) {
            expect(h.digit, p.solution[h.cell]);
            grid[h.cell] = h.digit;
            final auto = SudokuCore.autoCandidates(rules, grid);
            for (var i = 0; i < 81; i++) {
              cand[i] &= auto[i];
            }
          }
          expect(++guard, lessThan(4000));
        }
        expect(grid, p.solution);
        expect(SudokuCore.conflicts(rules, grid), isEmpty);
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

// 经由 FFI 调用 C 核心的集成测试（flutter test 会通过 build hook 编译动态库）。
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku/src/core/sudoku_core.dart';

void main() {
  test('拓扑：标准 27 个区域，变体带额外区域', () {
    expect(SudokuCore.houses(0).length, 27);
    expect(SudokuCore.extraHouses(1).length, 2);
    expect(SudokuCore.extraHouses(2).length, 4);
    expect(SudokuCore.extraHouses(5).length, 3);
  });

  test('各变体各等级：出题唯一解、定级一致、提示能解到底', () {
    for (var variant = 0; variant < 6; variant++) {
      for (var level = 1; level <= 5; level++) {
        final p = SudokuCore.generateSync(
          variant,
          level,
          variant * 100 + level,
        );
        expect(p.level, inInclusiveRange(1, 5));
        expect(SudokuCore.countSolutions(variant, p.puzzle), 1);
        expect(SudokuCore.grade(variant, p.puzzle), p.level);

        final grid = Uint8List.fromList(p.puzzle);
        var cand = SudokuCore.autoCandidates(variant, grid);
        var guard = 0;
        while (grid.contains(0)) {
          final h = SudokuCore.hint(variant, grid, cand);
          expect(h, isNotNull, reason: 'v=$variant l=$level 提示中断');
          h!.eliminations.forEach((cell, mask) {
            expect(mask & (1 << p.solution[cell]), 0, reason: '删掉了正确答案');
            cand[cell] &= ~mask;
          });
          if (h.isPlacement) {
            expect(h.digit, p.solution[h.cell]);
            grid[h.cell] = h.digit;
            final auto = SudokuCore.autoCandidates(variant, grid);
            for (var i = 0; i < 81; i++) {
              cand[i] &= auto[i];
            }
          }
          expect(++guard, lessThan(4000));
        }
        expect(grid, p.solution);
        expect(SudokuCore.conflicts(variant, grid), isEmpty);
      }
    }
  });

  test('后台 isolate 出题', () async {
    final p = await SudokuCore.generate(0, 3, 42);
    expect(p.level, 3);
    expect(p.puzzle.where((d) => d != 0).length, greaterThan(16));
  });

  test('冲突检测', () {
    final g = Uint8List(81);
    g[0] = 5;
    g[8] = 5;
    expect(SudokuCore.conflicts(0, g), {0, 8});
  });
}

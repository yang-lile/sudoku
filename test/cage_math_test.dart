import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/game/cage_math.dart';

List<String> texts(List<int> m) => m.map(comboText).toList();

int mask(String digits) =>
    digits.split('').fold(0, (m, d) => m | (1 << int.parse(d)));

void main() {
  test('组合：常用口诀', () {
    expect(texts(cageCombos(2, 3)), ['12']);
    expect(texts(cageCombos(2, 17)), ['89']);
    expect(texts(cageCombos(2, 10)), ['19', '28', '37', '46']);
    expect(texts(cageCombos(3, 6)), ['123']);
    expect(texts(cageCombos(3, 24)), ['789']);
    expect(texts(cageCombos(4, 10)), ['1234']);
    expect(texts(cageCombos(9, 45)), ['123456789']);
    expect(cageCombos(2, 2), isEmpty);
    expect(cageCombos(0, 0), isEmpty);
  });

  test('组合：每种格数的组合总数是 C(9, n)，和的范围正确', () {
    const binom = [1, 9, 36, 84, 126, 126, 84, 36, 9, 1];
    for (var n = 1; n <= 9; n++) {
      var total = 0;
      for (var s = 0; s <= 45; s++) {
        final c = cageCombos(n, s);
        total += c.length;
        if (c.isNotEmpty) {
          expect(s, inInclusiveRange(minSum(n), maxSum(n)));
        }
        for (final m in c) {
          expect(digitCount(m), n);
        }
      }
      expect(total, binom[n], reason: '$n 格');
    }
  });

  test('组合：必含与排除', () {
    expect(texts(cageCombos(2, 10, include: mask('4'))), ['46']);
    expect(texts(cageCombos(2, 10, exclude: mask('19'))), ['28', '37', '46']);
    expect(texts(cageCombos(3, 15, include: mask('5'), exclude: mask('1'))), [
      '258',
      '357',
      '456',
    ]);
    final s = comboSummary(cageCombos(3, 22));
    expect(comboText(s.all), '9');
    expect(comboText(s.any), '56789');
  });

  test('对局中的笼子：已填数字与笔记排除组合', () {
    final grid = List.filled(81, 0), cand = List.filled(81, 0);
    // 三格笼子和为 15，第一格已填 2
    grid[0] = 2;
    var s = CageState(cells: [0, 1, 2], sum: 15, grid: grid, cand: cand);
    expect(texts(s.combos), [
      '159',
      '168',
      '249',
      '258',
      '267',
      '348',
      '357',
      '456',
    ]);
    expect(texts(s.possible.toList())..sort(), ['249', '258', '267']);
    // 笔记：一格只能是 4 或 9，另一格只能是 9 → 只剩 249
    cand[1] = mask('49');
    cand[2] = mask('9');
    s = CageState(cells: [0, 1, 2], sum: 15, grid: grid, cand: cand);
    expect(texts(s.possible.toList()), ['249']);
    // 笔记里两格都只能是 9：分不开，没有组合
    cand[1] = mask('9');
    s = CageState(cells: [0, 1, 2], sum: 15, grid: grid, cand: cand);
    expect(s.possible, isEmpty);
    // 笼内重复填数：没有组合
    grid[1] = 2;
    s = CageState(cells: [0, 1, 2], sum: 15, grid: grid, cand: cand);
    expect(s.possible, isEmpty);
  });

  test('真实杀手题：答案所用的组合总在"可能"之中', () {
    for (final n in [0, 1, 2, 3]) {
      final p = SudokuCore.makeSync(kKiller, n);
      final r = p.rules;
      final ids = {for (var i = 0; i < 81; i++) r.cageOf(i)};
      final cand = SudokuCore.autoCandidates(r, p.puzzle);
      for (final id in ids) {
        final cells = [
          for (var i = 0; i < 81; i++)
            if (r.cageOf(i) == id) i,
        ];
        final s = CageState(
          cells: cells,
          sum: r.cageSum(id),
          grid: p.puzzle,
          cand: cand,
        );
        final answer = cells.fold(0, (m, c) => m | (1 << p.solution[c]));
        expect(s.possible, contains(answer), reason: '#$n 笼 $id');
      }
    }
  });
}

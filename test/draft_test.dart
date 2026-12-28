import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/game/draft.dart';

/// 盘面上所有成立的强链
List<DraftLink> allStrong(DraftBoard b) {
  final out = <DraftLink>[];
  for (var x = 0; x < 729; x++) {
    if (!b.has(x)) continue;
    for (var y = x + 1; y < 729; y++) {
      if (!b.has(y)) continue;
      final l = DraftLink(x, y, LinkKind.strong);
      if (b.check(l).ok) out.add(l);
    }
  }
  return out;
}

DraftBoard boardOf(GeneratedPuzzle p) {
  final grid = Uint8List.fromList(p.puzzle);
  return DraftBoard(p.rules, grid, SudokuCore.autoCandidates(p.rules, grid));
}

void main() {
  test('推出的每条结论都与答案一致（多种玩法、多道题）', () {
    var total = 0;
    for (final variant in [0, 1, 6, 7]) {
      for (var n = 1; n <= 6; n++) {
        final p = SudokuCore.makeSync(variant, n * 7919);
        final b = boardOf(p);
        final links = allStrong(b);
        final r = deriveDraft(b, links, const {}, limit: 729);
        expect(r.invalid, isEmpty);
        for (final d in r.conclusions) {
          final truth = p.solution[d.cell] == d.digit;
          expect(truth, d.place, reason: '${p.serial} ${d.title}\n${d.text}');
          expect(d.paths, isNotEmpty);
          expect(d.text, contains('矛盾'));
        }
        total += r.conclusions.length;
      }
    }
    expect(total, greaterThan(20), reason: '应当能推出不少结论');
  });

  test('链的校验：强链要求只剩两处，弱链要求互相看得见', () {
    final p = SudokuCore.makeSync(0, 12345);
    final b = boardOf(p);
    // 找一个三候选数的格：其中两个数之间的强链不成立，弱链成立
    final cell = List.generate(
      81,
      (i) => i,
    ).firstWhere((c) => b.grid[c] == 0 && _bits(b.cand[c]) == 3);
    final ds = [
      for (var d = 1; d <= 9; d++)
        if (b.cand[cell] & (1 << d) != 0) d,
    ];
    final x = candId(cell, ds[0]), y = candId(cell, ds[1]);
    expect(b.check(DraftLink(x, y, LinkKind.strong)).ok, isFalse);
    expect(
      b.check(DraftLink(x, y, LinkKind.strong)).reason,
      contains('3 个候选数'),
    );
    expect(b.check(DraftLink(x, y, LinkKind.weak)).ok, isTrue);
    // 不同格不同数：两种都不成立
    final other = List.generate(81, (i) => i).firstWhere(
      (c) =>
          b.grid[c] == 0 &&
          !b.peers[cell].contains(c) &&
          c != cell &&
          b.cand[c] & ~(1 << ds[0]) != 0,
    );
    final od = [
      for (var d = 1; d <= 9; d++)
        if (d != ds[0] && b.cand[other] & (1 << d) != 0) d,
    ].first;
    expect(b.check(DraftLink(x, candId(other, od), LinkKind.weak)).ok, isFalse);
    expect(
      b.check(DraftLink(x, candId(other, od), LinkKind.strong)).ok,
      isFalse,
    );
    // 已经填了数的格
    final given = List.generate(81, (i) => i).firstWhere((c) => b.grid[c] != 0);
    expect(
      b.check(DraftLink(candId(given, 1), x, LinkKind.weak)).reason,
      contains('已经没有候选数'),
    );
  });

  test('点选：强弱自动交替，重复连同一对会删掉，撤销能还原', () {
    final p = SudokuCore.makeSync(0, 2024);
    final c = DraftController(boardOf(p));
    final ids = [
      for (var id = 0; id < 729; id++)
        if (c.board.has(id)) id,
    ];
    c.tap(ids[0]);
    expect(c.anchor, ids[0]);
    c.tap(ids[1]);
    expect(c.links.single.kind, LinkKind.strong);
    expect(c.tool, DraftTool.weak);
    c.tap(ids[2]);
    expect(c.links.last.kind, LinkKind.weak);
    expect(c.links.length, 2);
    c.tap(ids[1]); // 再连 ids[2]-ids[1]：删掉那条弱链
    expect(c.links.length, 1);
    c.undo();
    expect(c.links.length, 2);
    c.setTool(DraftTool.mark);
    c.tap(ids[5]);
    expect(c.marks[ids[5]], isTrue);
    c.tap(ids[5]);
    expect(c.marks[ids[5]], isFalse);
    c.tap(ids[5]);
    expect(c.marks.containsKey(ids[5]), isFalse);
    c.tap(-1);
    c.clear();
    expect(c.isEmpty, isTrue);
    c.undo();
    expect(c.links.length, 2);
  });

  test('假设展开：推出的真假与答案一致；错误的假设会推出矛盾', () {
    for (var n = 1; n <= 8; n++) {
      final p = SudokuCore.makeSync(0, n * 104729);
      final b = boardOf(p);
      final links = allStrong(b);
      // 真的假设：展开的结果都对，不会矛盾
      final good = List.generate(
        81,
        (i) => i,
      ).firstWhere((c) => b.grid[c] == 0);
      final right = deriveDraft(b, links, {
        candId(good, p.solution[good]): true,
      });
      final cons = right.consequences!;
      expect(cons.contradiction, isNull);
      for (final id in cons.on) {
        expect(p.solution[candCell(id)], candDigit(id));
      }
      for (final id in cons.off) {
        expect(p.solution[candCell(id)], isNot(candDigit(id)));
      }
      expect(cons.off, isNotEmpty);
      expect(cons.step(const {}).struck, isNotEmpty);
    }
  });

  test('一个错误假设推出矛盾时，给出反面的结论', () {
    var found = false;
    for (var n = 1; n <= 30 && !found; n++) {
      final p = SudokuCore.makeSync(0, n * 31337);
      final b = boardOf(p);
      final links = allStrong(b);
      for (var id = 0; id < 729 && !found; id++) {
        if (!b.has(id) || p.solution[candCell(id)] == candDigit(id)) continue;
        final r = deriveDraft(b, links, {id: true});
        if (r.consequences!.contradiction == null) continue;
        found = true;
        expect(r.consequences!.text, contains('假设不成立'));
        final d = r.conclusions.firstWhere((d) => d.cand == id);
        expect(d.place, isFalse);
        expect(d.step.elims[candCell(id)], 1 << candDigit(id));
      }
    }
    expect(found, isTrue);
  });

  test('推导足够快', () {
    final p = SudokuCore.makeSync(0, 99991);
    final b = boardOf(p);
    final links = allStrong(b);
    final sw = Stopwatch()..start();
    deriveDraft(b, links, const {}, limit: 729);
    // ignore: avoid_print
    print('${links.length} 条强链，推导 ${sw.elapsedMilliseconds} ms');
    expect(links.length, greaterThan(20));
    expect(sw.elapsedMilliseconds, lessThan(1500));
  });
}

int _bits(int m) {
  var n = 0;
  for (var d = 1; d <= 9; d++) {
    if (m & (1 << d) != 0) n++;
  }
  return n;
}

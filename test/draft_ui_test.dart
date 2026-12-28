// 草稿面板：在盘面上点候选数连成强链、推导、应用结论。
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/store.dart';
import 'package:sudoku/src/game/draft.dart';
import 'package:sudoku/src/game/game_data.dart';
import 'package:sudoku/src/ui/board.dart';
import 'package:sudoku/src/ui/game_page.dart';

/// 找一条单独就能推出结论的强链
(DraftLink, Derivation) pickLink(GameData g) {
  final grid = Uint8List.fromList(g.grid);
  final b = DraftBoard(g.rules, grid, SudokuCore.autoCandidates(g.rules, grid));
  for (var x = 0; x < 729; x++) {
    if (!b.has(x)) continue;
    for (var y = x + 1; y < 729; y++) {
      if (!b.has(y)) continue;
      final l = DraftLink(x, y, LinkKind.strong);
      if (!b.check(l).ok) continue;
      final r = deriveDraft(b, [l], const {});
      if (r.conclusions.isNotEmpty) return (l, r.conclusions.first);
    }
  }
  throw StateError('没有合适的强链');
}

void main() {
  for (final size in const [Size(320, 640), Size(390, 844), Size(1280, 800)]) {
    testWidgets('草稿：连线、推导、应用（$size）', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.open();
      final game = GameData.fromPuzzle(SudokuCore.makeSync(0, 4242));
      final (link, expected) = pickLink(game);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: GamePage(store: store, game: game),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('草稿'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('推导'), findsOneWidget);
      expect(find.textContaining('点一个候选数作为起点'), findsOneWidget);

      Offset at(int id) {
        final board = tester.getRect(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is BoardPainter,
          ),
        );
        return board.topLeft +
            candCenter(
              game.rules,
              candCell(id),
              candDigit(id),
              board.width / 9,
            );
      }

      Rect boardRect() => tester.getRect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is BoardPainter,
        ),
      );
      final r0 = boardRect();
      await tester.tapAt(at(link.a));
      await tester.pump();
      expect(find.textContaining('起点 ${candTag(link.a)}'), findsOneWidget);
      expect(boardRect(), r0, reason: '点选后盘面大小不变');
      await tester.tapAt(at(link.b));
      await tester.pump();
      expect(boardRect(), r0);
      // 连完一条强链，工具自动换成弱链
      expect(find.textContaining('连成弱链'), findsOneWidget);

      await tester.tap(find.text('推导'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(expected.title), findsWidgets);
      expect(find.textContaining('你画的强链'), findsOneWidget);

      final before = (game.grid[expected.cell], game.cand[expected.cell]);
      await tester.tap(find.text('应用 ${expected.title}'));
      await tester.pumpAndSettle();
      if (expected.place) {
        expect(game.grid[expected.cell], expected.digit);
      } else {
        expect(game.cand[expected.cell] & (1 << expected.digit), 0);
        expect(game.cand[expected.cell], isNot(before.$2));
      }
      expect(game.hintsUsed, 0, reason: '自己推出的结论不算用提示');
      expect(tester.takeException(), isNull);

      // 收起后回到数字键盘
      await tester.tap(find.text('收起'));
      await tester.pumpAndSettle();
      expect(find.text('推导'), findsNothing);
      expect(find.text('草稿'), findsOneWidget);
    });
  }
}

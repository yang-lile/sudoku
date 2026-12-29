// 对局逻辑与界面冒烟测试。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/main.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/store.dart';
import 'package:sudoku/src/game/game_controller.dart';
import 'package:sudoku/src/game/game_data.dart';
import 'package:sudoku/src/ui/game_page.dart';

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  return AppStore.open();
}

void main() {
  test('填数、笔记、撤销重做、存档往返', () async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(0, 2, 7));
    final c = GameController(store, game);
    final cell = game.grid.indexOf(0);
    final right = game.solution[cell];
    final wrong = right % 9 + 1;

    c.tapCell(cell);
    c.toggleNotes();
    c.tapDigit(3);
    expect(game.cand[cell], 1 << 3);
    c.toggleNotes();
    c.tapDigit(wrong);
    expect(game.grid[cell], wrong);
    expect(game.cand[cell], 0);
    expect(game.mistakes, 1);
    expect(c.isWrong(cell), isTrue);
    c.undo();
    expect(game.grid[cell], 0);
    expect(game.cand[cell], 1 << 3);
    c.redo();
    expect(game.grid[cell], wrong);

    // 有错时提示应先指出错误
    expect(await c.requestHint(), HintOutcome.wrongDigits);
    expect(c.flagged, {cell});
    c.erase();

    final back = GameData.fromJson(store.savedGame!.toJson())!;
    expect(back.grid, game.grid);
    expect(back.puzzle, game.puzzle);
    c.dispose();
  });

  test('后台找提示期间盘面被改动，结果作废；重复请求被忽略', () async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(0, 3, 7));
    final c = GameController(store, game);
    final cell = game.grid.indexOf(0);
    final pending = c.requestHint();
    expect(c.thinking, isTrue);
    expect(await c.requestHint(), HintOutcome.busy);
    c.tapCell(cell);
    c.enterDigit(game.solution[cell]);
    expect(await pending, HintOutcome.stale);
    expect(c.hint, isNull);
    expect(c.thinking, isFalse);
    expect(await c.requestHint(), HintOutcome.found);
    expect(c.hint, isNotNull);
    c.dispose();
  });

  test('只靠提示能把各难度的题解完并记录成绩', () async {
    final store = await _store();
    for (var level = 1; level <= 5; level++) {
      final game = GameData.fromPuzzle(
        SudokuCore.findSync(0, level, 100 + level),
      );
      final c = GameController(store, game);
      LevelStats? result;
      c.onFinished = (s) => result = s;
      var guard = 0;
      while (!game.finished) {
        expect(
          await c.requestHint(),
          HintOutcome.found,
          reason: 'level $level',
        );
        c.applyHint();
        expect(++guard, lessThan(4000));
      }
      expect(game.grid, game.solution);
      expect(result!.won, 1);
      expect(store.savedGame, isNull);
      c.dispose();
    }
  });

  test('锁定数字后点格直接填入，填数会清理同区域笔记', () async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(1, 1, 3));
    final c = GameController(store, game);
    c.fillNotes();
    final cell = game.grid.indexOf(0);
    final d = game.solution[cell];
    c.toggleLock(d);
    c.tapCell(cell);
    expect(game.grid[cell], d);
    for (final p in c.peers[cell]) {
      expect(game.cand[p] & (1 << d), 0);
    }
    expect(c.remaining[d], 9 - game.grid.where((x) => x == d).length);
    c.dispose();
  });

  test('杀手与锯齿存档往返，旧存档被忽略', () async {
    for (final v in [kJigsaw, kKiller, kArrow, kSandwich]) {
      final game = GameData.fromPuzzle(SudokuCore.makeSync(v, 5));
      final back = GameData.fromJson(game.toJson())!;
      expect(back.serial, game.serial);
      expect(back.rules.layout, game.rules.layout);
      expect(GameData.fromJson(game.toJson()..remove('layout')), isNull);
      expect(GameData.fromJson(game.toJson()..remove('serial')), isNull);
    }
  });

  testWidgets('主页与对局页能渲染（窄屏与宽屏）', (tester) async {
    final store = await _store();
    await tester.pumpWidget(SudokuApp(store: store));
    expect(find.text('对角线'), findsOneWidget);
    expect(find.text('杀手'), findsOneWidget);
    expect(find.text('温度计'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('开始新游戏'), 200);
    expect(find.text('开始新游戏'), findsOneWidget);

    for (final variant in [
      2,
      kJigsaw,
      kKiller,
      kThermo,
      kSandwich,
      kLittleKiller,
    ]) {
      final game = GameData.fromPuzzle(SudokuCore.findSync(variant, 3, 5));
      for (final size in const [
        Size(390, 844),
        Size(1280, 800),
        Size(320, 568),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: GamePage(store: store, game: game),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size');
        expect(find.text('提示'), findsWidgets);
        await tester.tap(find.text('提示').first);
        await tester.pump();
        // 提示在后台 isolate 里算，界面先显示"思考中"
        expect(find.text('思考中'), findsOneWidget);
        for (var i = 0; i < 200 && find.text('应用').evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.text('应用'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size 提示卡');
        await tester.tap(find.text('忽略'));
        await tester.pump();
        await tester.pumpWidget(const SizedBox());
      }
    }
    addTearDown(tester.view.reset);
  });
}

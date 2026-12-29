// 对局逻辑与界面冒烟测试。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/main.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/store.dart';
import 'package:sudoku/src/game/game_controller.dart';
import 'package:sudoku/src/game/game_data.dart';
import 'package:sudoku/src/ui/cage_calc.dart';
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

  test('高亮：选中空格时保留最近的数字，锁定时点给定格切换数字', () async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(0, 2, 7));
    final c = GameController(store, game);
    final given = game.grid.indexWhere((d) => d != 0);
    final empty = game.grid.indexOf(0);
    final d = game.grid[given];

    expect(c.focusDigit, 0);
    c.tapCell(given);
    expect(c.focusDigit, d, reason: '点有数的格高亮该数字');
    c.tapCell(empty);
    expect(c.focusDigit, d, reason: '再点空格，高亮不消失');

    final right = game.solution[empty];
    c.tapDigit(right);
    expect(c.focusDigit, right);
    c.tapDigit(right); // 同数字再填一次：擦除
    expect(game.grid[empty], 0);
    expect(c.focusDigit, right, reason: '擦除后仍高亮刚才的数字');

    // 锁定数字：点给定格改为锁定它的数字，不改盘面
    c.selected = -1;
    c.toggleLock(right == 1 ? 2 : 1);
    final before = List.of(game.grid);
    c.tapCell(given);
    expect(c.lockedDigit, d);
    expect(c.focusDigit, d);
    expect(game.grid, before);
    // 再点空格：填入锁定的数字
    c.tapCell(empty);
    expect(game.grid[empty], d);
  });

  test('按下与拖动只移动选中，抬手才填数；撤销会选中被改的格', () async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(0, 2, 7));
    final c = GameController(store, game);
    final empties = [
      for (var i = 0; i < 81; i++)
        if (game.grid[i] == 0) i,
    ];
    final a = empties[0], b = empties[1];
    c.toggleLock(game.solution[b]);
    c.pressCell(a);
    expect(c.selected, a);
    expect(game.grid[a], 0, reason: '按下不填数');
    c.pressCell(b);
    c.tapCell(b);
    expect(game.grid[a], 0);
    expect(game.grid[b], game.solution[b]);

    c.toggleLock(c.lockedDigit); // 解除锁定
    c.tapCell(a);
    expect(c.selected, a);
    c.undo();
    expect(game.grid[b], 0);
    expect(c.selected, b, reason: '撤销后选中被撤销的格');
    c.tapCell(a);
    c.redo();
    expect(c.selected, b);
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

  testWidgets('棋盘：拖动到另一格再松手，只填松手的格', (tester) async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(0, 2, 7));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: GamePage(store: store, game: game),
      ),
    );
    await tester.pump();
    final empties = [
      for (var i = 0; i < 81; i++)
        if (game.grid[i] == 0) i,
    ];
    final a = empties.first;
    final b = empties.firstWhere((x) => x ~/ 9 != a ~/ 9 || (x - a).abs() > 1);
    // 先锁定 b 的答案（长按数字键）
    await tester.longPress(find.text('${game.solution[b]}').last);
    await tester.pump();
    final board = tester.getRect(find.byKey(const ValueKey('board')));
    Offset at(int cell) {
      final cs = board.shortestSide / 9;
      return board.topLeft +
          Offset((cell % 9 + 0.5) * cs, (cell ~/ 9 + 0.5) * cs);
    }

    final g = await tester.startGesture(at(a));
    await tester.pump();
    expect(game.grid[a], 0);
    await g.moveTo(at(b));
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(game.grid[a], 0);
    expect(game.grid[b], game.solution[b]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('杀手：选中格显示所在笼子的组合，点开速算', (tester) async {
    final store = await _store();
    final game = GameData.fromPuzzle(SudokuCore.findSync(kKiller, 2, 7));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: GamePage(store: store, game: game),
      ),
    );
    await tester.pump();
    expect(find.text('选中一格，查看所在笼子的组合'), findsOneWidget);
    final board = tester.getRect(find.byKey(const ValueKey('board')));
    await tester.tapAt(
      board.topLeft + Offset(board.width / 18, board.width / 18),
    );
    await tester.pump();
    final r = game.rules, id = r.cageOf(0);
    final n = [
      for (var i = 0; i < 81; i++)
        if (r.cageOf(i) == id) i,
    ].length;
    expect(find.text('$n 格 = ${r.cageSum(id)}'), findsOneWidget);
    await tester.tap(find.text('$n 格 = ${r.cageSum(id)}'));
    await tester.pumpAndSettle();
    expect(find.byType(CageCalculator), findsOneWidget);
    expect(find.text('组合速算'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

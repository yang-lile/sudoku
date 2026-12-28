// 历史记录：存取、成就计算、页面渲染。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/main.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/history.dart';
import 'package:sudoku/src/data/store.dart';
import 'package:sudoku/src/game/game_data.dart';
import 'package:sudoku/src/ui/history_page.dart';

HistoryEntry _e(
  DateTime at, {
  int level = 3,
  int mistakes = 0,
  int hints = 0,
}) => HistoryEntry(
  serial: 'C1-0000-000N',
  variant: 0,
  level: level,
  seconds: 300,
  mistakes: mistakes,
  hints: hints,
  at: at,
);

GameData _finished(int number, {int mistakes = 0, int hints = 0}) {
  final g = GameData.fromPuzzle(SudokuCore.makeSync(0, number));
  g.elapsed = 100 + number;
  g.mistakes = mistakes;
  g.hintsUsed = hints;
  return g;
}

void main() {
  test('记录的 JSON 往返，坏数据被跳过', () {
    final e = _e(
      DateTime(2026, 12, 28, 9, 30),
      mistakes: 1,
    ).copyWith(signedAs: '测试员');
    final back = HistoryEntry.fromJson(e.toJson())!;
    expect(back.toJson(), e.toJson());
    expect(back.at, e.at);
    expect(HistoryEntry.fromJson({'s': 'x'}), isNull);
    expect(HistoryEntry.fromJson('oops'), isNull);
  });

  test('成就：连续打卡、最长连续、最难难度、完美通关', () {
    final now = DateTime(2026, 12, 28, 20);
    final list = [
      _e(DateTime(2026, 12, 27, 10), level: 2),
      _e(DateTime(2026, 12, 26, 10), level: 6, hints: 1),
      _e(DateTime(2026, 12, 26, 9), level: 1, mistakes: 2),
      _e(DateTime(2026, 12, 25, 10)),
      _e(DateTime(2026, 12, 20, 10)),
      _e(DateTime(2026, 12, 19, 10)),
    ];
    final a = Achievements(list, now);
    expect(a.solved, 6);
    expect(a.days, 5);
    // 今天还没玩：从昨天往前数 27、26、25
    expect(a.streak, 3);
    expect(a.longestStreak, 3);
    expect(a.hardest, 6);
    expect(a.perfect, 4);
    expect(a.noHints, 5);
    expect(a.totalSeconds, 1800);
    // 隔了一天就断
    expect(Achievements(list, DateTime(2026, 12, 30)).streak, 0);
    // 超纲比大师还难
    expect(Achievements([...list, _e(now, level: 0)], now).hardest, 0);
    expect(Achievements(const [], now).hardest, -1);
  });

  test('完成对局写入历史，重开应用后还在；署名标在最近一条上；最多 1000 条', () async {
    SharedPreferences.setMockInitialValues({});
    var store = await AppStore.open();
    store.recordWin(_finished(1, mistakes: 1));
    store.recordWin(_finished(2, hints: 2));
    expect(store.history.length, 2);
    expect(store.history.first.serial, SudokuCore.encodeSerial(0, 2));
    expect(store.history.first.hints, 2);
    expect(store.history.last.mistakes, 1);
    store.markSigned(SudokuCore.encodeSerial(0, 1), '测试员');
    expect(store.history.last.signedAs, '测试员');

    store = await AppStore.open();
    expect(store.history.length, 2);
    expect(store.history.last.signedAs, '测试员');

    for (var i = 0; i < kHistoryCap + 5; i++) {
      store.recordWin(_finished(3));
    }
    expect(store.history.length, kHistoryCap);
    store.clearHistory();
    expect((await AppStore.open()).history, isEmpty);
  });

  test('刷新最快纪录时打上标记', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.open();
    final slow = _finished(1)..elapsed = 500;
    final fast = _finished(1)..elapsed = 200;
    final slower = _finished(1)..elapsed = 900;
    store.recordWin(slow);
    store.recordWin(fast);
    store.recordWin(slower);
    expect([for (final e in store.history) e.record], [false, true, false]);
  });

  testWidgets('历史页与主页在窄屏和宽屏下不溢出', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.open();
    addTearDown(tester.view.reset);
    for (final withData in [false, true]) {
      if (withData) {
        store.recordWin(_finished(1, mistakes: 3, hints: 4));
        store.recordWin(_finished(2));
        store.markSigned(SudokuCore.encodeSerial(0, 2), '八个汉字的署名');
      }
      for (final size in const [
        Size(320, 568),
        Size(390, 844),
        Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(MaterialApp(home: HistoryPage(store: store)));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size $withData');
        expect(find.text(withData ? '今天' : '还没有完成的对局'), findsOneWidget);
        await tester.pumpWidget(SudokuApp(store: store));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '主页 $size');
        expect(find.byTooltip('历史记录'), findsOneWidget);
      }
    }
    await tester.tap(find.byTooltip('历史记录'));
    await tester.pumpAndSettle();
    expect(find.text('2 题'), findsWidgets);
    expect(find.text('署名 八个汉字的署名'), findsOneWidget);
    await tester.tap(find.text('标准数独').first);
    await tester.pumpAndSettle();
    expect(find.text('再玩一次'), findsOneWidget);
  });
}

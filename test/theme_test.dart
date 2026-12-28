import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/main.dart';
import 'package:sudoku/src/data/store.dart';
import 'package:sudoku/src/ui/board_colors.dart';
import 'package:sudoku/src/ui/settings_page.dart';

void main() {
  test('配色设置保存并读回；越界值被夹紧', () async {
    SharedPreferences.setMockInitialValues({'seed': 99, 'contrast': -3});
    var store = await AppStore.open();
    expect(store.seedIndex, kSeedColors.length - 1);
    expect(store.contrast, 0);
    store.update(() {
      store.seedIndex = 2;
      store.contrast = 2;
    });
    store = await AppStore.open();
    expect((store.seedIndex, store.contrast), (2, 2));
  });

  test('跟随系统：没有系统色时退回第一个颜色', () async {
    SharedPreferences.setMockInitialValues({'seed': kSeedSystem});
    final store = await AppStore.open();
    expect(store.seedColor, kSeedColors.first);
    store.setSystemSeed(const Color(0xFF00AA55));
    expect(store.seedColor, const Color(0xFF00AA55));
  });

  test('对比度确实改变配色；盘面配色与主题色无关', () {
    ColorScheme s(int seed, int contrast) =>
        AppStore.schemeFor(kSeedColors[seed], Brightness.light, contrast);
    expect(s(0, 0).primary, isNot(s(0, 2).primary));
    expect(BoardColors.of(s(0, 0)).user, BoardColors.of(s(4, 0)).user);
    expect(BoardColors.of(s(0, 0)).clue, BoardColors.of(s(3, 2)).clue);
  });

  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('设置页实时预览（宽 $width）', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.open();
      tester.view.physicalSize = Size(width, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SudokuApp(store: store));
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .push(MaterialPageRoute(builder: (_) => SettingsPage(store: store)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('跟随系统'), findsWidgets);
      expect(find.text('此系统不支持'), findsOneWidget);
      expect(find.text('可删去的候选数'), findsOneWidget);

      Color primary() =>
          Theme.of(tester.element(find.text('可删去的候选数'))).colorScheme.primary;
      final before = primary();
      await tester.tap(find.text('琥珀'));
      await tester.pumpAndSettle();
      expect(store.seedIndex, 3);
      expect(primary(), isNot(before), reason: '选中后页面立即换色');

      await tester.ensureVisible(find.text('最高'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('最高'));
      await tester.pumpAndSettle();
      expect(store.contrast, 2);
      expect(tester.takeException(), isNull);

      final shot = Platform.environment['THEME_SHOT'];
      if (shot != null && width == 390) {
        await tester.runAsync(() async {
          final ro = tester.renderObject<RenderRepaintBoundary>(
            find.byType(RepaintBoundary).first,
          );
          final img = await ro.toImage();
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          File(shot).writeAsBytesSync(data!.buffer.asUint8List());
        });
      }
    });
  }
}

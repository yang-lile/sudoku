// 连接真实种子站的端到端测试：按序列号开题 → 解完 → 署名 → 在种子站看到自己。
// 先启动 server，再运行：
//   fvm flutter test integration_test/station_test.dart -d macos --dart-define=SUDOKU_SERVER=http://127.0.0.1:8787
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/main.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('按序列号开题、解完、署名、公布', (tester) async {
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 150 && f.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(f, findsWidgets);
    }

    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.open();
    await tester.pumpWidget(SudokuApp(store: store));
    // 每次用不同的题，避免和上次运行的署名冲突
    final serial = SudokuCore.encodeSerial(
      0,
      DateTime.now().millisecondsSinceEpoch % (1 << 35),
    );
    await tester.ensureVisible(find.text('输入序列号'));
    await tester.tap(find.text('输入序列号'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), serial.toLowerCase());
    await tester.tap(find.text('确定'));
    await waitFor(find.text('笔记'));
    await tester.pumpAndSettle();
    expect(find.text(serial), findsOneWidget);

    for (var i = 0; i < 1000 && find.text('完成！').evaluate().isEmpty; i++) {
      await tester.tap(find.text('提示').first);
      for (var k = 0; k < 100 && find.text('应用').evaluate().isEmpty; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('应用'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '测试员');
    await tester.ensureVisible(find.text('提交'));
    await tester.tap(find.text('提交'));
    await waitFor(find.text('已署名：测试员'));

    await tester.tap(find.text('返回主页'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('种子站'));
    await waitFor(find.text('今日种子'));
    await tester.scrollUntilVisible(
      find.text(serial),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('测试员'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

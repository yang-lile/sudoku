// 设备上的端到端测试：确认动态库能加载，并走通 出题 → 提示 → 应用。
// 运行：fvm flutter test integration_test -d <设备 id>
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/main.dart';
import 'package:sudoku/src/data/store.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('出题、提示、应用', (tester) async {
    // 用内存存储，避免覆盖设备上已有的存档和成绩
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.open();
    await tester.pumpWidget(SudokuApp(store: store));
    await tester.tap(find.text('专家'));
    await tester.pump();
    await tester.ensureVisible(find.text('开始新游戏'));
    await tester.tap(find.text('开始新游戏'));
    for (var i = 0; i < 100 && find.text('笔记').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    final before = store.savedGame!.filled;
    for (var i = 0; i < 200 && store.savedGame!.filled == before; i++) {
      await tester.tap(find.text('提示').first);
      for (var k = 0; k < 100 && find.text('应用').evaluate().isEmpty; k++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
    }
    expect(store.savedGame!.filled, before + 1);
    expect(tester.takeException(), isNull);
  });
}

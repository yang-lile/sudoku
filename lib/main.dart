import 'package:material_ui/material_ui.dart';

import 'src/data/store.dart';
import 'src/data/system_color.dart';
import 'src/ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.open();
  store.setSystemSeed(await readSystemSeed());
  runApp(SudokuApp(store: store));
}

class SudokuApp extends StatefulWidget {
  const SudokuApp({super.key, required this.store});

  final AppStore store;

  @override
  State<SudokuApp> createState() => _SudokuAppState();
}

class _SudokuAppState extends State<SudokuApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 回到前台时重新读取系统主题色（用户可能换了壁纸或强调色）
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      readSystemSeed().then(widget.store.setSystemSeed);
    }
  }

  ThemeData _theme(Brightness brightness) => ThemeData(
    useMaterial3: true,
    colorScheme: widget.store.scheme(brightness),
  );

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: '数独',
        debugShowCheckedModeBanner: false,
        themeMode: store.themeMode,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        // 切换配色时平滑过渡，便于对比前后效果
        themeAnimationDuration: const Duration(milliseconds: 250),
        home: HomePage(store: store),
      ),
    );
  }
}

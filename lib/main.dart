import 'package:material_ui/material_ui.dart';

import 'src/data/store.dart';
import 'src/ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(SudokuApp(store: await AppStore.open()));
}

class SudokuApp extends StatelessWidget {
  const SudokuApp({super.key, required this.store});

  final AppStore store;

  ThemeData _theme(Brightness brightness) => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: store.seedColor,
      brightness: brightness,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: '数独',
        debugShowCheckedModeBanner: false,
        themeMode: store.themeMode,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: HomePage(store: store),
      ),
    );
  }
}

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../data/labels.dart';
import '../data/store.dart';
import '../game/game_data.dart';
import 'game_page.dart';

/// 出一道新题并进入对局页。出题在后台 isolate 中进行。
Future<void> startNewGame(
  BuildContext context,
  AppStore store,
  int variant,
  int level, {
  bool replace = false,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Dialog(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 24),
              Text('正在出题并评估难度…'),
            ],
          ),
        ),
      ),
    ),
  );
  GeneratedPuzzle puzzle;
  try {
    final seed =
        DateTime.now().microsecondsSinceEpoch ^
        (Random().nextInt(1 << 32) << 20);
    puzzle = await SudokuCore.generate(variant, level, seed);
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text('出题失败：$e')));
    return;
  }
  navigator.pop();
  final game = GameData.fromPuzzle(puzzle);
  store.update(() {
    store.lastVariant = variant;
    store.lastLevel = level;
  });
  store.recordStart(variant, game.level);
  store.saveGame(game);
  if (game.level != level) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '这次没出到${kLevelNames[level]}题，实际难度为${kLevelNames[game.level]}',
        ),
      ),
    );
  }
  final route = MaterialPageRoute<void>(
    builder: (_) => GamePage(store: store, game: game),
  );
  if (replace) {
    navigator.pushReplacement(route);
  } else {
    navigator.push(route);
  }
}

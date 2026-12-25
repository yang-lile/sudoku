import 'package:material_ui/material_ui.dart';

import '../core/sudoku_core.dart';
import '../data/labels.dart';
import '../data/store.dart';
import '../game/game_data.dart';
import 'ask_text.dart';
import 'game_page.dart';

/// 按玩法和难度找一道新题并进入对局页。计算在后台 isolate 中进行。
Future<void> startNewGame(
  BuildContext context,
  AppStore store,
  int variant,
  int level, {
  bool replace = false,
}) => _start(
  context,
  store,
  // 超纲题只能通过序列号进入，"换一题"时改出大师题
  () => SudokuCore.find(variant, level == 0 ? kLevelMax : level),
  wantLevel: level,
  replace: replace,
  onReady: () {
    store.lastVariant = variant;
    if (level > 0) store.lastLevel = level;
  },
);

/// 打开序列号对应的题目。有进行中的对局时先确认。
Future<void> openSerial(
  BuildContext context,
  AppStore store,
  String text,
) async {
  final s = SudokuCore.decodeSerial(text);
  if (s.error != null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(serialErrorText(s.error!))));
    return;
  }
  final serial = SudokuCore.encodeSerial(s.family, s.number);
  final saved = store.savedGame;
  if (saved != null && saved.serial == serial) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GamePage(store: store, game: saved),
      ),
    );
    return;
  }
  if (saved != null) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开始这道题？'),
        content: const Text('还有一局没有下完，开始新题会放弃它。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('开始'),
          ),
        ],
      ),
    );
    if (!(ok ?? false) || !context.mounted) return;
  }
  await _start(context, store, () => SudokuCore.make(s.family, s.number));
}

String serialErrorText(SerialError e) => switch (e) {
  SerialError.malformed => '序列号不正确，请检查是否输错',
  SerialError.otherVersion => '这个序列号来自其他版本的出题算法',
  SerialError.notPlayable => '随机盘面只用于统计，不能玩',
};

Future<void> askSerial(BuildContext context, AppStore store) async {
  final text = await askText(
    context,
    title: '输入序列号',
    hint: 'C1-0000-0000',
    capitalize: true,
    validate: (s) {
      final e = SudokuCore.decodeSerial(s).error;
      return e == null ? null : serialErrorText(e);
    },
  );
  if (text != null && context.mounted) await openSerial(context, store, text);
}

Future<void> _start(
  BuildContext context,
  AppStore store,
  Future<GeneratedPuzzle> Function() make, {
  int? wantLevel,
  bool replace = false,
  VoidCallback? onReady,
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
    puzzle = await make();
  } catch (e) {
    navigator.pop();
    messenger.showSnackBar(SnackBar(content: Text('出题失败：$e')));
    return;
  }
  navigator.pop();
  final game = GameData.fromPuzzle(puzzle);
  if (onReady != null) store.update(onReady);
  store.recordStart(game.variant, game.level);
  store.saveGame(game);
  if (wantLevel != null && wantLevel > 0 && game.level != wantLevel) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '这次没出到${kLevelNames[wantLevel]}题，实际难度为${kLevelNames[game.level]}',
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

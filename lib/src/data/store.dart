// 本地持久化：设置、进行中的对局、各玩法各难度的成绩。
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/game_data.dart';
import 'station.dart';

const List<Color> kSeedColors = [
  Color(0xFF4F6BED),
  Color(0xFF00897B),
  Color(0xFF558B2F),
  Color(0xFFEF6C00),
  Color(0xFFC2185B),
  Color(0xFF7B4FD6),
];

/// 某玩法某难度的成绩
class LevelStats {
  LevelStats({
    this.played = 0,
    this.won = 0,
    this.best = 0,
    this.total = 0,
    this.worst = 0,
  });

  factory LevelStats.fromJson(Map<String, dynamic> j) => LevelStats(
    played: (j['p'] as int?) ?? 0,
    won: (j['w'] as int?) ?? 0,
    best: (j['b'] as int?) ?? 0,
    total: (j['t'] as int?) ?? 0,
    worst: (j['x'] as int?) ?? 0,
  );

  int played, won, best, total, worst;

  int get average => won == 0 ? 0 : total ~/ won;

  Map<String, dynamic> toJson() => {
    'p': played,
    'w': won,
    'b': best,
    't': total,
    'x': worst,
  };
}

class AppStore extends ChangeNotifier {
  AppStore(this._prefs) {
    _load();
  }

  static Future<AppStore> open() async =>
      AppStore(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  ThemeMode themeMode = ThemeMode.system;
  int seedIndex = 0;
  bool highlightSame = true;
  bool highlightPeers = true;
  bool showTimer = true;
  bool autoRemoveNotes = true;
  bool checkMistakes = false;
  int lastVariant = 0;
  int lastLevel = 1;

  /// 种子站地址与上次使用的署名
  String serverUrl = kDefaultServer;
  String signature = '';

  final Map<String, LevelStats> _stats = {};
  GameData? savedGame;

  Color get seedColor => kSeedColors[seedIndex % kSeedColors.length];

  void _load() {
    themeMode = ThemeMode.values[(_prefs.getInt('themeMode') ?? 0).clamp(0, 2)];
    seedIndex = _prefs.getInt('seed') ?? 0;
    highlightSame = _prefs.getBool('hlSame') ?? true;
    highlightPeers = _prefs.getBool('hlPeers') ?? true;
    showTimer = _prefs.getBool('timer') ?? true;
    autoRemoveNotes = _prefs.getBool('autoRemove') ?? true;
    checkMistakes = _prefs.getBool('check') ?? false;
    lastVariant = (_prefs.getInt('variant') ?? 0).clamp(0, 7);
    serverUrl = _prefs.getString('server') ?? kDefaultServer;
    signature = _prefs.getString('signature') ?? '';
    lastLevel = (_prefs.getInt('level') ?? 1).clamp(1, 5);
    try {
      final s = _prefs.getString('stats');
      if (s != null) {
        (jsonDecode(s) as Map<String, dynamic>).forEach((k, v) {
          _stats[k] = LevelStats.fromJson(v as Map<String, dynamic>);
        });
      }
      final g = _prefs.getString('game');
      if (g != null) {
        savedGame = GameData.fromJson(jsonDecode(g) as Map<String, dynamic>);
      }
    } catch (_) {
      // 存档损坏时当作没有存档
      savedGame = null;
    }
  }

  void update(VoidCallback change) {
    change();
    _prefs.setInt('themeMode', themeMode.index);
    _prefs.setInt('seed', seedIndex);
    _prefs.setBool('hlSame', highlightSame);
    _prefs.setBool('hlPeers', highlightPeers);
    _prefs.setBool('timer', showTimer);
    _prefs.setBool('autoRemove', autoRemoveNotes);
    _prefs.setBool('check', checkMistakes);
    _prefs.setInt('variant', lastVariant);
    _prefs.setInt('level', lastLevel);
    _prefs.setString('server', serverUrl);
    _prefs.setString('signature', signature);
    notifyListeners();
  }

  LevelStats statsFor(int variant, int level) =>
      _stats['$variant-$level'] ?? LevelStats();

  void _saveStats() => _prefs.setString(
    'stats',
    jsonEncode({for (final e in _stats.entries) e.key: e.value.toJson()}),
  );

  void recordStart(int variant, int level) {
    _stats.putIfAbsent('$variant-$level', LevelStats.new).played++;
    _saveStats();
  }

  /// 记录一次完成并返回更新后的成绩
  LevelStats recordWin(int variant, int level, int seconds) {
    final s = _stats.putIfAbsent('$variant-$level', LevelStats.new);
    if (s.played == 0) s.played = 1;
    s.won++;
    s.total += seconds;
    if (s.best == 0 || seconds < s.best) s.best = seconds;
    if (seconds > s.worst) s.worst = seconds;
    _saveStats();
    notifyListeners();
    return s;
  }

  void resetStats() {
    _stats.clear();
    _saveStats();
    notifyListeners();
  }

  void saveGame(GameData? game) {
    savedGame = game;
    if (game == null) {
      _prefs.remove('game');
    } else {
      _prefs.setString('game', jsonEncode(game.toJson()));
    }
    notifyListeners();
  }
}

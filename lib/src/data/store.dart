// 本地持久化：设置、进行中的对局、各玩法各难度的成绩、历史记录。
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/sudoku_core.dart';
import '../game/game_data.dart';
import 'history.dart';
import 'station.dart';

const List<Color> kSeedColors = [
  Color(0xFF4F6BED),
  Color(0xFF00897B),
  Color(0xFF558B2F),
  Color(0xFFEF6C00),
  Color(0xFFC2185B),
  Color(0xFF7B4FD6),
];

const List<String> kSeedNames = ['靛蓝', '青绿', '橄榄', '琥珀', '玫红', '紫罗兰'];

/// 主题色"跟随系统"（安卓 12+ 取壁纸色，桌面系统取强调色）
const int kSeedSystem = -1;

/// 色彩风格：柔和、鲜明、多彩
const List<(String, DynamicSchemeVariant)> kSchemeStyles = [
  ('柔和', DynamicSchemeVariant.tonalSpot),
  ('鲜明', DynamicSchemeVariant.vibrant),
  ('多彩', DynamicSchemeVariant.expressive),
];

/// 对比度
const List<(String, double)> kContrastLevels = [
  ('标准', 0.0),
  ('较高', 0.5),
  ('最高', 1.0),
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
  int schemeStyle = 0;
  int contrast = 0;

  /// 系统提供的主题色；不支持时为 null（运行时取得，不保存）
  Color? systemSeed;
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

  Color get seedColor => seedIndex == kSeedSystem
      ? systemSeed ?? kSeedColors.first
      : kSeedColors[seedIndex.clamp(0, kSeedColors.length - 1)];

  /// 由当前设置生成的配色方案
  ColorScheme scheme(Brightness brightness) =>
      schemeFor(seedColor, brightness, schemeStyle, contrast);

  static ColorScheme schemeFor(
    Color seed,
    Brightness brightness,
    int style,
    int contrast,
  ) => ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: kSchemeStyles[style.clamp(0, 2)].$2,
    contrastLevel: kContrastLevels[contrast.clamp(0, 2)].$2,
  );

  void setSystemSeed(Color? c) {
    if (c == systemSeed) return;
    systemSeed = c;
    notifyListeners();
  }

  void _load() {
    themeMode = ThemeMode.values[(_prefs.getInt('themeMode') ?? 0).clamp(0, 2)];
    seedIndex = (_prefs.getInt('seed') ?? 0).clamp(
      kSeedSystem,
      kSeedColors.length - 1,
    );
    schemeStyle = (_prefs.getInt('schemeStyle') ?? 0).clamp(0, 2);
    contrast = (_prefs.getInt('contrast') ?? 0).clamp(0, 2);
    highlightSame = _prefs.getBool('hlSame') ?? true;
    highlightPeers = _prefs.getBool('hlPeers') ?? true;
    showTimer = _prefs.getBool('timer') ?? true;
    autoRemoveNotes = _prefs.getBool('autoRemove') ?? true;
    checkMistakes = _prefs.getBool('check') ?? false;
    lastVariant = (_prefs.getInt('variant') ?? 0).clamp(0, 7);
    serverUrl = _prefs.getString('server') ?? kDefaultServer;
    signature = _prefs.getString('signature') ?? '';
    lastLevel = (_prefs.getInt('level') ?? 1).clamp(1, kLevelMax);
    try {
      final h = _prefs.getString('history');
      if (h != null) {
        history = [
          for (final e in jsonDecode(h) as List) ?HistoryEntry.fromJson(e),
        ];
      }
    } catch (_) {
      history = [];
    }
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
    _prefs.setInt('schemeStyle', schemeStyle);
    _prefs.setInt('contrast', contrast);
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

  /// 记录一次完成：更新成绩，并在历史记录里加一条。返回更新后的成绩。
  LevelStats recordWin(GameData g) {
    final seconds = g.elapsed;
    final s = _stats.putIfAbsent('${g.variant}-${g.level}', LevelStats.new);
    if (s.played == 0) s.played = 1;
    final record = s.won > 0 && seconds < s.best;
    s.won++;
    s.total += seconds;
    if (s.best == 0 || seconds < s.best) s.best = seconds;
    if (seconds > s.worst) s.worst = seconds;
    _saveStats();
    history.insert(
      0,
      HistoryEntry(
        serial: g.serial,
        variant: g.variant,
        level: g.level,
        seconds: seconds,
        mistakes: g.mistakes,
        hints: g.hintsUsed,
        at: DateTime.now(),
        record: record,
      ),
    );
    if (history.length > kHistoryCap) {
      history.removeRange(kHistoryCap, history.length);
    }
    _saveHistory();
    notifyListeners();
    return s;
  }

  /// 完成过的对局，最新的在前
  List<HistoryEntry> history = [];

  void _saveHistory() => _prefs.setString(
    'history',
    jsonEncode([for (final e in history) e.toJson()]),
  );

  /// 在种子站署名成功后，记到最近一次完成这道题的记录上
  void markSigned(String serial, String name) {
    final i = history.indexWhere((e) => e.serial == serial);
    if (i < 0) return;
    history[i] = history[i].copyWith(signedAs: name);
    _saveHistory();
    notifyListeners();
  }

  void clearHistory() {
    history = [];
    _saveHistory();
    notifyListeners();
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

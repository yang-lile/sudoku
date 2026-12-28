// 历史记录：每完成一局记一条，并由此算出成就概览。
import 'package:flutter/foundation.dart';

/// 最多保留的记录条数
const int kHistoryCap = 1000;

/// 完成的一局
@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.serial,
    required this.variant,
    required this.level,
    required this.seconds,
    required this.mistakes,
    required this.hints,
    required this.at,
    this.record = false,
    this.signedAs = '',
  });

  final String serial;
  final int variant;
  final int level;
  final int seconds;
  final int mistakes;
  final int hints;

  /// 完成时间
  final DateTime at;

  /// 完成时刷新了该玩法该难度的最快纪录
  final bool record;

  /// 在种子站上的署名；没有署名为空
  final String signedAs;

  bool get perfect => mistakes == 0 && hints == 0;

  HistoryEntry copyWith({String? signedAs}) => HistoryEntry(
    serial: serial,
    variant: variant,
    level: level,
    seconds: seconds,
    mistakes: mistakes,
    hints: hints,
    at: at,
    record: record,
    signedAs: signedAs ?? this.signedAs,
  );

  Map<String, dynamic> toJson() => {
    's': serial,
    'v': variant,
    'l': level,
    't': seconds,
    'm': mistakes,
    'h': hints,
    'at': at.millisecondsSinceEpoch,
    if (record) 'r': true,
    if (signedAs.isNotEmpty) 'n': signedAs,
  };

  /// 数据不完整时返回 null
  static HistoryEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final s = j['s'], v = j['v'], l = j['l'], t = j['t'], at = j['at'];
    if (s is! String || v is! int || l is! int || t is! int || at is! int) {
      return null;
    }
    return HistoryEntry(
      serial: s,
      variant: v,
      level: l,
      seconds: t,
      mistakes: j['m'] is int ? j['m'] as int : 0,
      hints: j['h'] is int ? j['h'] as int : 0,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      record: j['r'] == true,
      signedAs: j['n'] is String ? j['n'] as String : '',
    );
  }
}

/// 由历史记录算出的成就概览
class Achievements {
  Achievements(List<HistoryEntry> list, DateTime now)
    : solved = list.length,
      totalSeconds = list.fold(0, (a, e) => a + e.seconds),
      perfect = list.where((e) => e.perfect).length,
      noHints = list.where((e) => e.hints == 0).length,
      signed = list.where((e) => e.signedAs.isNotEmpty).length,
      hardest = list.fold(-1, (a, e) => _harder(a, e.level)),
      days = {for (final e in list) _day(e.at)}.length,
      streak = _streak(list, now),
      longestStreak = _longest(list);

  final int solved;
  final int totalSeconds;

  /// 零失误且没用提示
  final int perfect;
  final int noHints;
  final int signed;

  /// 解过的最难难度；超纲（0）最难；没有记录为 -1
  final int hardest;

  /// 有完成记录的天数
  final int days;

  /// 截至今天（或昨天）连续有完成记录的天数
  final int streak;
  final int longestStreak;

  static int _harder(int a, int b) {
    int rank(int l) => l == 0 ? 99 : l;
    if (a < 0) return b;
    return rank(b) > rank(a) ? b : a;
  }

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  static int _streak(List<HistoryEntry> list, DateTime now) {
    final days = {for (final e in list) _day(e.at)};
    var d = _day(now);
    // 今天还没玩不算断，从昨天往前数
    if (!days.contains(d)) d = DateTime(d.year, d.month, d.day - 1);
    var n = 0;
    while (days.contains(d)) {
      n++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return n;
  }

  static int _longest(List<HistoryEntry> list) {
    final days = {for (final e in list) _day(e.at)}.toList()..sort();
    var best = 0, run = 0;
    DateTime? prev;
    for (final d in days) {
      run = prev != null && DateTime(prev.year, prev.month, prev.day + 1) == d
          ? run + 1
          : 1;
      if (run > best) best = run;
      prev = d;
    }
    return best;
  }
}

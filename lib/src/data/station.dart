// 种子站客户端：读取分布汇总、提交署名。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;

import '../core/sudoku_core.dart';

/// 构建时用 --dart-define=SUDOKU_SERVER=https://... 指定；调试版默认连本机
const String kDefaultServer = String.fromEnvironment(
  'SUDOKU_SERVER',
  defaultValue: kDebugMode ? 'http://localhost:8787' : '',
);

/// 署名最长字节数，与服务端 signs.go 的 nameSize 一致
const int kSignatureBytes = 24;

class StationException implements Exception {
  const StationException(this.message);
  final String message;
  @override
  String toString() => message;
}

class StationSeed {
  const StationSeed(this.serial, this.family, this.level);
  final String serial;
  final int family;
  final int level;
}

class StationSign {
  const StationSign(this.serial, this.name, this.seconds, this.hints);

  factory StationSign.fromJson(Map<String, dynamic> j) => StationSign(
    j['serial'] as String,
    (j['removed'] as bool? ?? false) ? '（已移除）' : j['name'] as String,
    j['seconds'] as int,
    j['hints'] as bool,
  );

  final String serial;
  final String name;
  final int seconds;
  final bool hints;
}

class StationSummary {
  StationSummary.fromJson(Map<String, dynamic> j)
    : scanned = _stats(j)['scanned'] as int,
      total = j['total'] as int,
      rate = (j['rate'] as num).toDouble(),
      date = j['date'] as String,
      levels = _pad(_ints(_stats(j)['levels'])),
      byGivens = [for (final r in _table(_stats(j)['byGivens'])) _pad(r)],
      hardest = _ints(_stats(j)['hardest']),
      kinds = _ints(_stats(j)['kinds']),
      byClues = _table(_stats(j)['byClues']),
      daily = [
        for (final s in j['daily'] as List) _seed(s as Map<String, dynamic>),
      ],
      recent = [
        for (final s in (j['recent'] as List?) ?? const [])
          _seed(s as Map<String, dynamic>),
      ],
      signs = [
        for (final s in j['signs'] as List)
          StationSign.fromJson(s as Map<String, dynamic>),
      ],
      signCount = (j['signStorage'] as Map)['used'] as int;

  final int scanned, total, signCount;
  final double rate;
  final String date;

  /// 下标 0 为超纲，1..6 为入门到大师
  final List<int> levels;
  final List<List<int>> byGivens;
  final List<int> hardest;

  /// 无解、唯一解、2..100 个解、更多
  final List<int> kinds;
  final List<List<int>> byClues;
  final List<StationSeed> daily;
  final List<StationSeed> recent;
  final List<StationSign> signs;

  static Map<String, dynamic> _stats(Map<String, dynamic> j) =>
      j['stats'] as Map<String, dynamic>;
  static List<int> _ints(Object? v) => (v! as List).cast<int>();

  /// 补齐到 kLevelMax + 1 个等级（旧版服务端只有 6 个）
  static List<int> _pad(List<int> v) => [
    for (var i = 0; i <= kLevelMax; i++) i < v.length ? v[i] : 0,
  ];
  static List<List<int>> _table(Object? v) => [
    for (final r in v! as List) _ints(r),
  ];
  static StationSeed _seed(Map<String, dynamic> j) => StationSeed(
    j['serial'] as String,
    j['family'] as int? ?? 0,
    j['level'] as int,
  );
}

class Station {
  Station(this.base);

  /// 解析地址，不合法时返回 null
  static Uri? parse(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null ||
        !(u.isScheme('http') || u.isScheme('https')) ||
        u.host.isEmpty) {
      return null;
    }
    return u.replace(path: u.path.endsWith('/') ? u.path : '${u.path}/');
  }

  final Uri base;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);

  void close() => _http.close(force: true);

  Future<(int, Map<String, dynamic>)> _call(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    try {
      return await () async {
        final url = base.resolve(path);
        final req = body == null
            ? await _http.getUrl(url)
            : await _http.postUrl(url);
        if (body != null) {
          req.headers.contentType = ContentType.json;
          final bytes = utf8.encode(jsonEncode(body));
          req.contentLength = bytes.length;
          req.add(bytes);
        }
        final res = await req.close();
        // 汇总约 10 KB，给响应设上限，避免地址填错时读入超大内容
        final data = BytesBuilder(copy: false);
        await for (final chunk in res) {
          data.add(chunk);
          if (data.length > 1 << 20) throw const FormatException('响应过大');
        }
        final json = jsonDecode(utf8.decode(data.takeBytes()));
        return (res.statusCode, json as Map<String, dynamic>);
      }().timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const StationException('连接超时');
    } on IOException {
      throw const StationException('连不上种子站');
    } on FormatException {
      throw const StationException('服务器返回的内容无法识别');
    } on TypeError {
      throw const StationException('服务器返回的内容无法识别');
    }
  }

  static String _error(int code, Map<String, dynamic> j) =>
      j['error'] is String ? j['error'] as String : '服务器返回错误 $code';

  Future<StationSummary> summary() async {
    final (code, j) = await _call('api/summary');
    if (code != 200) throw StationException(_error(code, j));
    try {
      return StationSummary.fromJson(j);
    } on TypeError {
      throw const StationException('服务器返回的内容无法识别');
    }
  }

  /// 提交署名。mine 为 false 表示别人已经先署名，sign 是对方的记录。
  Future<({bool mine, StationSign sign})> sign({
    required String serial,
    required Uint8List solution,
    required String name,
    required int seconds,
    required bool hints,
  }) async {
    final (code, j) = await _call('api/sign', {
      'serial': serial,
      'solution': solution.join(),
      'name': name,
      'seconds': seconds,
      'hints': hints,
    });
    final s = j['sign'];
    if ((code == 201 || code == 409) && s is Map<String, dynamic>) {
      return (mine: code == 201, sign: StationSign.fromJson(s));
    }
    throw StationException(_error(code, j));
  }
}

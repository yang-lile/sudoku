// 种子站客户端与页面测试，用本地假服务器。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sudoku/src/core/sudoku_core.dart';
import 'package:sudoku/src/data/station.dart';
import 'package:sudoku/src/data/store.dart';
import 'package:sudoku/src/ui/station_page.dart';

Map<String, dynamic> _summary() {
  final levels = List.generate(
    82,
    (k) => k == 30 ? [0, 5, 2, 1, 1, 1] : List.filled(6, 0),
  );
  final clues = List.generate(
    82,
    (k) => k == 22 ? [4, 1, 3, 2] : List.filled(4, 0),
  );
  return {
    'total': 1 << 35,
    'rate': 50.0,
    'date': '2026-12-25',
    'stats': {
      'scanned': 1234567,
      'levels': [0, 5, 2, 1, 1, 1],
      'byGivens': levels,
      'hardest': List.generate(kTechniqueCount, (i) => i == 3 ? 5 : 0),
      'kinds': [4, 1, 3, 2],
      'byClues': clues,
    },
    'daily': [
      {'serial': SudokuCore.encodeSerial(0, 1), 'family': 0, 'level': 1},
    ],
    'recent': null,
    'signs': [
      {
        'serial': SudokuCore.encodeSerial(0, 2),
        'name': '小明',
        'seconds': 65,
        'hints': true,
      },
    ],
    'signStorage': {'used': 1, 'capacity': 100, 'bytes': 4000},
  };
}

void main() {
  test('地址解析', () {
    expect(Station.parse('ftp://a'), isNull);
    expect(Station.parse('example.com'), isNull);
    expect(Station.parse('https://a.com/x').toString(), 'https://a.com/x/');
  });

  test('汇总、署名成功、被抢先、出错、内容不可识别', () async {
    HttpOverrides.global = null; // 测试框架默认拦截真实请求
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var reply = (201, <String, dynamic>{});
    Map<String, dynamic>? got;
    server.listen((r) async {
      if (r.uri.path.endsWith('/summary')) {
        r.response.write(jsonEncode(_summary()));
      } else if (reply.$1 == 0) {
        r.response.write('<html>');
      } else {
        got = jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
        r.response.statusCode = reply.$1;
        r.response.headers.contentType = ContentType.json;
        r.response.write(jsonEncode(reply.$2));
      }
      await r.response.close();
    });
    final s = Station(Station.parse('http://127.0.0.1:${server.port}')!);
    addTearDown(s.close);
    final d = await s.summary();
    expect(d.scanned, 1234567);
    expect(d.signs.single.name, '小明');

    final p = SudokuCore.makeSync(0, 2);
    Future<({bool mine, StationSign sign})> sign() => s.sign(
      serial: p.serial,
      solution: p.solution,
      name: '小红',
      seconds: 9,
      hints: false,
    );
    final rec = {
      'serial': p.serial,
      'name': '小红',
      'seconds': 9,
      'hints': false,
    };
    reply = (201, {'sign': rec});
    expect((await sign()).mine, isTrue);
    expect(got!['solution'], p.solution.join());
    reply = (
      409,
      {
        'error': 'x',
        'sign': {...rec, 'name': '小明'},
      },
    );
    final taken = await sign();
    expect((taken.mine, taken.sign.name), (false, '小明'));
    reply = (429, {'error': '太频繁'});
    await expectLater(
      sign(),
      throwsA(isA<StationException>().having((e) => e.message, 'm', '太频繁')),
    );
    reply = (0, {});
    await expectLater(sign(), throwsA(isA<StationException>()));
  });

  testWidgets('页面：未设置地址时给出入口；窄屏显示分布不溢出', (tester) async {
    SharedPreferences.setMockInitialValues({'server': ''});
    final store = await AppStore.open();
    await tester.pumpWidget(MaterialApp(home: StationPage(store: store)));
    expect(find.text('还没有设置种子站地址'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    tester.view.physicalSize = const Size(320, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StationView(
            store: store,
            data: StationSummary.fromJson(_summary()),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('1,234,567'), findsOneWidget);
    expect(find.text('小明'), findsOneWidget);
  });
}

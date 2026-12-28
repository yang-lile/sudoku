// 生成各平台的应用图标。图形只在这里定义一次：
//   3×3 的宫，一条推理链从左上格斜穿到右下格；起点空心（假设不成立），
//   终点实心（推出成立），中间格是强调色（得出结论）。
// 运行（会覆盖各平台的图标文件）：
//   fvm flutter test tool/icon/icon_test.dart
// Windows 的 .ico 由生成的 PNG 合成，见文件末尾的说明。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

// ── 图形（自适应图标的 108 单位画布，安全区是中间直径 66 的圆）──

// 九宫格边长 46.6，四角离中心 33，正好落在安全区的圆内（圆形遮罩不会切到）
const double _cell = 13.4, _gap = 3.2, _origin = 30.7, _radius = 3.8;

Rect _cellRect(int r, int c) => Rect.fromLTWH(
  _origin + c * (_cell + _gap),
  _origin + r * (_cell + _gap),
  _cell,
  _cell,
);

final Offset _start = _cellRect(0, 0).center, _end = _cellRect(2, 2).center;
const double _link = 3.6, _ringR = 3.9, _ringW = 2.0, _dotR = 4.6;

/// 一套配色。faint 是普通格的颜色（含透明度）。
class _Palette {
  const _Palette({
    required this.bgTop,
    required this.bgBottom,
    required this.faint,
    required this.ink,
    required this.accent,
  });
  final Color bgTop, bgBottom, faint, ink, accent;
}

const _light = _Palette(
  bgTop: Color(0xFF5E7BF2),
  bgBottom: Color(0xFF3549C4),
  faint: Color(0x33FFFFFF),
  ink: Color(0xFFFFFFFF),
  accent: Color(0xFFFFC45E),
);

const _dark = _Palette(
  bgTop: Color(0xFF1E2333),
  bgBottom: Color(0xFF11131B),
  faint: Color(0x338FA2FF),
  ink: Color(0xFFB9C5FF),
  accent: Color(0xFFFFC45E),
);

/// iOS"着色"外观：灰度，由系统统一上色
const _tinted = _Palette(
  bgTop: Color(0xFF000000),
  bgBottom: Color(0xFF000000),
  faint: Color(0x40FFFFFF),
  ink: Color(0xFFE6E6E6),
  accent: Color(0xFFFFFFFF),
);

/// 在 108 单位的坐标系里画前景
void _foreground(Canvas c, _Palette p) {
  final fill = Paint()..isAntiAlias = true;
  for (var r = 0; r < 3; r++) {
    for (var k = 0; k < 3; k++) {
      if (r == 1 && k == 1) continue;
      c.drawRRect(
        RRect.fromRectAndRadius(_cellRect(r, k), const Radius.circular(_radius)),
        fill..color = p.faint,
      );
    }
  }
  c.drawLine(
    _start,
    _end,
    Paint()
      ..isAntiAlias = true
      ..color = p.ink
      ..strokeWidth = _link
      ..strokeCap = StrokeCap.round,
  );
  c.drawRRect(
    RRect.fromRectAndRadius(_cellRect(1, 1), const Radius.circular(_radius)),
    fill..color = p.accent,
  );
  c.drawCircle(
    _start,
    _ringR,
    Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = _ringW
      ..color = p.ink,
  );
  c.drawCircle(_end, _dotR, fill..color = p.ink);
}

void _background(Canvas c, Rect r, _Palette p) {
  c.drawRect(
    r,
    Paint()
      ..shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [
        p.bgTop,
        p.bgBottom,
      ]),
  );
}

/// 方形图标的取景：九宫格四周各留 8.5
const double _viewMin = 22.2, _viewSize = 63.6;

/// Android 圆形遮罩下实际可见的区域：中间 72
const double _adaptiveMin = 18, _adaptiveSize = 72;

enum _Shape { square, rounded, circle, mac }

Future<List<int>> _render(int size, _Palette p, _Shape shape) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final full = Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble());
  var body = full;
  if (shape == _Shape.mac) {
    // macOS：图标主体 824/1024，留出阴影
    final m = size * 100 / 1024;
    body = Rect.fromLTWH(m, m, size - 2 * m, size - 2 * m);
  }
  final clip = switch (shape) {
    _Shape.square => Path()..addRect(body),
    _Shape.circle => Path()..addOval(body),
    _Shape.rounded => Path()
      ..addRRect(
        RRect.fromRectAndRadius(body, Radius.circular(body.width * 0.22)),
      ),
    _Shape.mac => Path()
      ..addRRect(
        RRect.fromRectAndRadius(body, Radius.circular(body.width * 0.225)),
      ),
  };
  if (shape == _Shape.mac) {
    c.drawPath(
      clip.shift(Offset(0, size * 0.01)),
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * 0.012),
    );
  }
  c.save();
  c.clipPath(clip);
  _background(c, body, p);
  c.translate(body.left, body.top);
  final (vMin, vSize) = shape == _Shape.circle
      ? (_adaptiveMin, _adaptiveSize)
      : (_viewMin, _viewSize);
  c.scale(body.width / vSize);
  c.translate(-vMin, -vMin);
  _foreground(c, p);
  c.restore();
  final img = await rec.endRecording().toImage(size, size);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

// ── Android 矢量（与上面的图形同源）──

String _f(double v) => v.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');

String _rrect(Rect r, double rad) =>
    'M${_f(r.left + rad)},${_f(r.top)} H${_f(r.right - rad)} '
    'A${_f(rad)},${_f(rad)} 0 0 1 ${_f(r.right)},${_f(r.top + rad)} '
    'V${_f(r.bottom - rad)} '
    'A${_f(rad)},${_f(rad)} 0 0 1 ${_f(r.right - rad)},${_f(r.bottom)} '
    'H${_f(r.left + rad)} '
    'A${_f(rad)},${_f(rad)} 0 0 1 ${_f(r.left)},${_f(r.bottom - rad)} '
    'V${_f(r.top + rad)} '
    'A${_f(rad)},${_f(rad)} 0 0 1 ${_f(r.left + rad)},${_f(r.top)} Z';

String _circle(Offset o, double r) =>
    'M${_f(o.dx - r)},${_f(o.dy)} A${_f(r)},${_f(r)} 0 1 0 ${_f(o.dx + r)},${_f(o.dy)} '
    'A${_f(r)},${_f(r)} 0 1 0 ${_f(o.dx - r)},${_f(o.dy)} Z';

String _hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

const _vectorHead =
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<!-- 由 tool/icon/icon_test.dart 生成，不要手改 -->\n'
    '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
    '    xmlns:aapt="http://schemas.android.com/aapt"\n'
    '    android:width="108dp" android:height="108dp"\n'
    '    android:viewportWidth="108" android:viewportHeight="108">\n';

/// 前景或单色层。单色层只看透明度，系统会按壁纸取色上色。
String _vectorForeground(_Palette p) {
  final b = StringBuffer(_vectorHead);
  for (var r = 0; r < 3; r++) {
    for (var k = 0; k < 3; k++) {
      if (r == 1 && k == 1) continue;
      b.writeln(
        '  <path android:fillColor="${_hex(p.faint)}" '
        'android:pathData="${_rrect(_cellRect(r, k), _radius)}"/>',
      );
    }
  }
  b.writeln(
    '  <path android:strokeColor="${_hex(p.ink)}" android:strokeWidth="${_f(_link)}" '
    'android:strokeLineCap="round" '
    'android:pathData="M${_f(_start.dx)},${_f(_start.dy)} L${_f(_end.dx)},${_f(_end.dy)}"/>',
  );
  b.writeln(
    '  <path android:fillColor="${_hex(p.accent)}" '
    'android:pathData="${_rrect(_cellRect(1, 1), _radius)}"/>',
  );
  b.writeln(
    '  <path android:strokeColor="${_hex(p.ink)}" android:strokeWidth="${_f(_ringW)}" '
    'android:pathData="${_circle(_start, _ringR)}"/>',
  );
  b.writeln(
    '  <path android:fillColor="${_hex(p.ink)}" '
    'android:pathData="${_circle(_end, _dotR)}"/>',
  );
  b.writeln('</vector>');
  return b.toString();
}

String _vectorBackground(_Palette p) =>
    '$_vectorHead'
    '  <path android:pathData="M0,0 H108 V108 H0 Z">\n'
    '    <aapt:attr name="android:fillColor">\n'
    '      <gradient android:type="linear" android:startX="0" android:startY="0"\n'
    '          android:endX="108" android:endY="108"\n'
    '          android:startColor="${_hex(p.bgTop)}" android:endColor="${_hex(p.bgBottom)}"/>\n'
    '    </aapt:attr>\n'
    '  </path>\n'
    '</vector>\n';

/// 单色层：格子半透明，链、结论格和端点不透明
const _mono = _Palette(
  bgTop: Color(0x00000000),
  bgBottom: Color(0x00000000),
  faint: Color(0x66000000),
  ink: Color(0xFF000000),
  accent: Color(0xFF000000),
);

void main() {
  testWidgets('生成应用图标', (tester) async {
    await tester.runAsync(() async {
      Future<void> png(String path, int size, _Palette p, _Shape s) async {
        final f = File(path)..createSync(recursive: true);
        f.writeAsBytesSync(await _render(size, p, s));
      }

      // Android：自适应图标（8.0+），含单色层（13+ 的主题图标）
      const res = 'android/app/src/main/res';
      File('$res/drawable/ic_launcher_background.xml')
        ..createSync(recursive: true)
        ..writeAsStringSync(_vectorBackground(_light));
      File('$res/drawable/ic_launcher_foreground.xml')
          .writeAsStringSync(_vectorForeground(_light));
      File('$res/drawable/ic_launcher_monochrome.xml')
          .writeAsStringSync(_vectorForeground(_mono));
      File('$res/mipmap-anydpi-v26/ic_launcher.xml')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '<?xml version="1.0" encoding="utf-8"?>\n'
          '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
          '    <background android:drawable="@drawable/ic_launcher_background"/>\n'
          '    <foreground android:drawable="@drawable/ic_launcher_foreground"/>\n'
          '    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>\n'
          '</adaptive-icon>\n',
        );
      // 旧系统用的位图
      for (final (dir, size) in const [
        ('mdpi', 48),
        ('hdpi', 72),
        ('xhdpi', 96),
        ('xxhdpi', 144),
        ('xxxhdpi', 192),
      ]) {
        await png('$res/mipmap-$dir/ic_launcher.png', size, _light, _Shape.rounded);
      }

      // iOS：单一 1024 尺寸，含深色与着色外观（iOS 18+）
      const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
      for (final f in Directory(ios).listSync()) {
        if (f.path.endsWith('.png')) f.deleteSync();
      }
      await png('$ios/AppIcon.png', 1024, _light, _Shape.square);
      await png('$ios/AppIcon-Dark.png', 1024, _dark, _Shape.square);
      await png('$ios/AppIcon-Tinted.png', 1024, _tinted, _Shape.square);
      File('$ios/Contents.json').writeAsStringSync('''
{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ],
      "filename" : "AppIcon-Dark.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    },
    {
      "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ],
      "filename" : "AppIcon-Tinted.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
''');

      // macOS：沿用模板的文件名
      const mac = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
      for (final s in const [16, 32, 64, 128, 256, 512, 1024]) {
        await png('$mac/app_icon_$s.png', s, _light, _Shape.mac);
      }

      // Windows：先出 PNG，再合成 .ico：
      //   magick build/icon/win_*.png windows/runner/resources/app_icon.ico
      for (final s in const [16, 24, 32, 48, 64, 256]) {
        await png('build/icon/win_${s.toString().padLeft(3, '0')}.png', s, _light, _Shape.rounded);
      }

      // 预览：浅色 / 深色 / 着色 / Android 圆形 / 单色层
      await png('build/icon/preview_light.png', 512, _light, _Shape.rounded);
      await png('build/icon/preview_dark.png', 512, _dark, _Shape.rounded);
      await png('build/icon/preview_tinted.png', 512, _tinted, _Shape.rounded);
      await png('build/icon/preview_circle.png', 512, _light, _Shape.circle);
    });
  });
}

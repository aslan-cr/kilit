// Tablet döndürme: dikey → (geçişte bir an 0×0) → yatay → dikey. Ekran boş kalmamalı, maskot konumu bozulmamalı.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/store.dart';
import 'package:skynav/services/weather_repository.dart';
import 'package:skynav/ui/app_shell.dart';
import 'package:skynav/ui/theme.dart';
import 'shots/shots_test.dart' show fake;

void main() {
  testWidgets('döndürünce ekran boş kalmaz', (t) async {
    final errors = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString().split('\n').first);
    final tmp = Directory.systemTemp.createTempSync('hive');
    await t.runAsync(() async { await Store.init(testPath: tmp.path); await Store.put('onboarding_done', true); await Store.put('mascot_name', 'RSA'); });
    final s = fake();
    WeatherController.I.debugSet(s, WeatherEngine.analyze(s));
    t.view.devicePixelRatio = 1.5;
    Future<void> size(Size sz, int frames) async { await t.binding.setSurfaceSize(sz); for (var i = 0; i < frames; i++) { await t.pump(const Duration(milliseconds: 16)); } }
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(theme: buildTheme(), home: const AppShell())));
    // --dart-define=SNAP=true: dikey/yatay görüntüleri /tmp/rot altına kaydeder
    Future<void> snap(String name) async {
      if (!const bool.fromEnvironment('SNAP')) return;
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1);
        final b = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('/tmp/rot').createSync(recursive: true);
        File('/tmp/rot/$name.png').writeAsBytesSync(b!.buffer.asUint8List());
      });
    }
    await size(const Size(800, 1280), 30);
    // Döndürme anı: pencere bir kare 0×0, aynı karede iki tik
    await t.binding.setSurfaceSize(Size.zero);
    await t.pump(Duration.zero);
    await t.pump(Duration.zero);
    await t.pump(const Duration(milliseconds: 16));
    await size(const Size(1280, 800), 60);
    await snap('yatay');
    await size(const Size(800, 1280), 60);
    await snap('dikey');
    FlutterError.onError = old;
    // Maskot ekranda ve konumu sonlu mu?
    final pos = t.renderObjectList<RenderBox>(find.byType(CustomPaint)).where((r) => r.hasSize).map((r) => r.localToGlobal(Offset.zero));
    expect(pos.every((o) => o.dx.isFinite && o.dy.isFinite), isTrue, reason: 'NaN konum');
    expect(errors, isEmpty);
    expect(find.text('SkyNav'), findsWidgets);
  });
}

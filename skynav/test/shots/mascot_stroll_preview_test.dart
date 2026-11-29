// Maskotun ana ekranda dolaşma önizlemesi (kare kare): flutter test test/shots/mascot_stroll_preview_test.dart
// → /tmp/mascot/stroll/*.png  (--dart-define=TEMP=6 gibi sıcaklık; --dart-define=SECS=12)
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart' show PrecipKind;
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/store.dart';
import 'package:skynav/services/weather_repository.dart';
import 'package:skynav/ui/app_shell.dart';
import 'package:skynav/ui/clouds.dart';
import 'package:skynav/ui/scene_shaders.dart';
import 'package:skynav/ui/sky_bodies.dart';
import 'package:skynav/ui/theme.dart';
import 'shots_test.dart' show fake;

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

void main() {
  testWidgets('maskot dolaşma önizlemesi', (t) async {
    const d = '/usr/share/fonts/opentype/inter';
    await _font('Inter', ['$d/Inter-Regular.otf', '$d/Inter-Medium.otf', '$d/Inter-SemiBold.otf', '$d/Inter-Bold.otf', '$d/Inter-ExtraBold.otf']);
    await _font('MaterialIcons', ['/tmp/fl/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    await _font('InterDisplay', ['$d/InterDisplay-Light.otf', '$d/InterDisplay-Medium.otf']);
    await t.runAsync(() => Future.wait([CloudShader.load(), MountainShader.load(), MoonRenderer.load()]));
    final tmp = Directory.systemTemp.createTempSync('hive');
    await t.runAsync(() async { await Store.init(testPath: tmp.path); await Store.put('onboarding_done', true); await Store.put('mascot_name', 'RSA'); });
    final temp = double.parse(const String.fromEnvironment('TEMP', defaultValue: '-2'));
    final s = fake(t: temp, k: temp >= 3 ? PrecipKind.none : PrecipKind.snow);
    WeatherController.I.debugSet(s, WeatherEngine.analyze(s));
    await t.binding.setSurfaceSize(const Size(412, 560));
    t.view.devicePixelRatio = 2;
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: const AppShell())));
    final out = Directory('/tmp/mascot/stroll_${temp.round()}')..createSync(recursive: true);
    const secs = int.fromEnvironment('SECS', defaultValue: 12);
    for (var f = 0; f < secs * 20; f++) {
      await t.pump(const Duration(milliseconds: 50));
      await t.runAsync(() async {
        final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: 1.5);
        final b = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/${f.toString().padLeft(4, '0')}.png').writeAsBytesSync(b!.buffer.asUint8List());
      });
    }
  });
}

// Hareketli widget önizlemesi: flutter test test/shots/widget_art_preview_test.dart → /tmp/widget_art/*.png
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/ui/clouds.dart';
import 'package:skynav/ui/scene_shaders.dart';
import 'package:skynav/ui/sky_bodies.dart';
import 'package:skynav/widgets/widget_art.dart';
import 'shots_test.dart' show fake;

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

void main() {
  testWidgets('widget kareleri', (t) async {
    const d = '/usr/share/fonts/opentype/inter';
    await _font('Inter', ['$d/Inter-Regular.otf', '$d/Inter-Medium.otf', '$d/Inter-SemiBold.otf', '$d/Inter-Bold.otf', '$d/Inter-ExtraBold.otf']);
    await _font('InterDisplay', ['$d/InterDisplay-Light.otf']);
    await _font('MaterialIcons', ['/tmp/fl/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    if (!const bool.fromEnvironment('NOGPU')) await t.runAsync(() => Future.wait([CloudShader.load(), MountainShader.load(), MoonRenderer.load()]));
    final out = Directory('/tmp/widget_art')..createSync(recursive: true);
    for (final (name, s) in [('kar', fake()), ('yagmur', fake(k: PrecipKind.rain, t: 7)), ('gece', fake(k: PrecipKind.none, day: false, t: 3))]) {
      final a = WeatherEngine.analyze(s);
      await t.runAsync(() async {
        for (var i = 0; i < WidgetArt.frames; i++) {
          final tt = 12 + i * WidgetArt.frameStep;
          File('${out.path}/${name}_hava_$i.png').writeAsBytesSync(await WidgetArt.weather(s, a, t: tt));
          File('${out.path}/${name}_mini_$i.png').writeAsBytesSync(await WidgetArt.mini(s, a, t: tt));
        }
      });
    }
  });
}

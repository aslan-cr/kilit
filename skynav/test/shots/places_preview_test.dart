// Yer rehberi ekran önizlemesi (gerçek veriyle). Yalnız SHOTS_DIR verilince çalışır:
//   SHOTS_DIR=/tmp/shots flutter test test/shots/places_preview_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/data/place_catalog.dart';
import 'package:skynav/data/ski_resorts.dart';
import 'package:skynav/services/store.dart';
import 'package:skynav/ui/place_guide.dart';
import 'package:skynav/ui/theme.dart';
import 'package:skynav/ui/weather_screen.dart';

final _dir = Platform.environment['SHOTS_DIR'];

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    final b = File(f).readAsBytesSync();
    l.addFont(Future.value(ByteData.view(b.buffer)));
  }
  await l.load();
}

Future<void> _save(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 2);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  const maras = GeoPoint2(37.585, 36.937, elevation: 568, name: 'Kahramanmaraş');
  late List<CatalogPlace> all;

  setUpAll(() async {
    final dir = _dir;
    if (dir == null) return;
    Directory(dir).createSync(recursive: true);
    const d = '/usr/share/fonts/opentype/inter';
    await _font('Inter', ['$d/Inter-Regular.otf', '$d/Inter-Medium.otf', '$d/Inter-SemiBold.otf', '$d/Inter-Bold.otf', '$d/Inter-ExtraBold.otf']);
    await _font('Roboto', ['$d/Inter-Regular.otf', '$d/Inter-Bold.otf']);
    await _font('MaterialIcons', ['/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    await Store.init(testPath: Directory.systemTemp.createTempSync('hive').path);
    all = [...PlaceCatalog.parse(File('assets/places/kahramanmaras.json').readAsStringSync()),
      for (final r in skiResorts) CatalogPlace.resort(r)];
    PlaceCatalog.setForTest(all);
  });

  Future<GlobalKey> pump(WidgetTester t, Widget home) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    t.view.devicePixelRatio = 2;
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home)));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    return key;
  }

  testWidgets('rehber ekranları', (t) async {
    var k = await pump(t, PlaceGuideScreen(here: maras, places: all));
    await _save(t, k, 'p1_rehber');
    k = await pump(t, PlaceGuideScreen(here: maras, places: all, initial: GuideCat.settlements));
    await _save(t, k, 'p2_mahalleler');
    k = await pump(t, PlaceGuideScreen(here: maras, places: all, initial: GuideCat.peaks));
    await _save(t, k, 'p3_daglar');
    k = await pump(t, PlaceGuideScreen(here: maras, places: all, initial: GuideCat.yaylas));
    await _save(t, k, 'p4_yaylalar');
    k = await pump(t, PlaceGuideScreen(ski: true, here: maras, places: all));
    await _save(t, k, 'p5_kayak');
  }, skip: _dir == null);

  testWidgets('yer arama penceresi', (t) async {
    final k = await pump(t, Builder(builder: (c) => Scaffold(
        body: Center(child: TextButton(onPressed: () => WeatherScreen.pickPlace(c), child: const Text('aç'))))));
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
    await _save(t, k, 'p6_arama_bos');
    await t.enterText(find.byType(TextField), 'göksun');
    await t.pump(const Duration(milliseconds: 100));
    await _save(t, k, 'p7_arama_goksun');
    await t.enterText(find.byType(TextField), 'kayak');
    await t.pump(const Duration(milliseconds: 100));
    await _save(t, k, 'p8_arama_kayak');
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
  }, skip: _dir == null);
}

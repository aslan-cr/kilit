import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/data/place_catalog.dart';
import 'package:skynav/services/location_service.dart';
import 'package:skynav/services/store.dart';
import 'package:skynav/ui/place_guide.dart';
import 'package:skynav/ui/theme.dart';
import 'package:skynav/ui/weather_screen.dart';

void main() {
  final places = [
    CatalogPlace(name: 'Göksun', area: 'Göksun', kind: PlaceKind.district, lat: 38.021, lon: 36.497, ele: 1344, km: true),
    CatalogPlace(name: 'Bertiz', area: 'Onikişubat', kind: PlaceKind.village, lat: 37.75, lon: 36.83, ele: 1050, km: true),
    CatalogPlace(name: 'Berit Dağı', area: 'Göksun', kind: PlaceKind.peak, lat: 38.1, lon: 37.0, ele: 3027, km: true),
    CatalogPlace(name: 'Yedikuyular Kayak Merkezi', area: 'Kahramanmaraş', kind: PlaceKind.ski, lat: 37.68, lon: 36.92, ele: 1980, top: 2300, km: true),
    CatalogPlace(name: 'Erciyes Kayak Merkezi', area: 'Kayseri', kind: PlaceKind.ski, lat: 38.53, lon: 35.49, ele: 2200, top: 3400),
  ];

  setUpAll(() async {
    await Store.init(testPath: Directory.systemTemp.createTempSync('hive').path);
    PlaceCatalog.setForTest(places);
  });
  tearDownAll(() => PlaceCatalog.setForTest(null));

  Future<void> openSheet(WidgetTester t, {bool add = false}) async {
    await t.binding.setSurfaceSize(const Size(412, 900));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Builder(builder: (c) => Scaffold(
        body: Center(child: TextButton(onPressed: () => WeatherScreen.pickPlace(c, add: add), child: const Text('aç')))))));
    await t.tap(find.text('aç'));
    await t.pumpAndSettle();
  }

  testWidgets('yazınca rehberdeki yer hemen çıkar (internet beklemeden)', (t) async {
    await openSheet(t);
    expect(find.text('Kahramanmaraş rehberi'), findsOneWidget);
    expect(find.text('Kayak merkezleri'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'yedik');
    await t.pump(); // 450 ms beklemeden
    expect(find.text('Yedikuyular Kayak Merkezi'), findsOneWidget);
    expect(find.text('Kahramanmaraş · 1.980–2.300 m'), findsOneWidget);
    expect(find.text('Kahramanmaraş rehberi'), findsNothing); // yazarken kısayollar gizli
    await t.enterText(find.byType(TextField), 'berit');
    await t.pump();
    expect(find.text('Berit Dağı'), findsOneWidget);
    await t.pump(const Duration(seconds: 2)); // internet araması (testte ağ yok)
    await t.pumpAndSettle();
  });

  testWidgets('yer eklerken rehberden seçilen yer Yerlerim\'e kaydedilir', (t) async {
    await openSheet(t, add: true);
    await t.tap(find.text('Kahramanmaraş rehberi'));
    await t.pumpAndSettle();
    expect(find.byType(PlaceGuideScreen), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(ChoiceChip, 'Dağlar'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'Dağlar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Berit Dağı'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200))); // Hive diske yazsın (gerçek G/Ç)
    await t.pumpAndSettle();
    expect(LocationService.places().map((p) => p.name), contains('Berit Dağı, Göksun'));
    expect(LocationService.places().firstWhere((p) => p.name == 'Berit Dağı, Göksun').elevation, 3027);
    expect(find.byType(PlaceGuideScreen), findsNothing);
    expect(find.text('Yer ekle'), findsNothing); // pencere de kapandı
  });

  testWidgets('kayak rehberi: illere göre, en yakını üstte', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 900));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: PlaceGuideScreen(ski: true, here: const GeoPoint2(37.58, 36.93), places: places)));
    await t.pumpAndSettle();
    expect(find.text('SANA EN YAKIN'), findsNothing); // 3'ten az merkez varsa ayrı bölüm yok
    expect(find.text('KAHRAMANMARAŞ'), findsOneWidget);
    expect(find.text('KAYSERİ'), findsOneWidget);
    expect(find.text('Berit Dağı'), findsNothing);
  });
}

// Yer değiştirince ana ekran yeni yere geçmeli (kullanıcı: "Yerler arasında geçiş yapmıyor").
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/validator.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/store.dart';
import 'package:skynav/services/weather_repository.dart';
import 'package:skynav/ui/app_shell.dart';
import 'package:skynav/ui/theme.dart';
import 'shots/shots_test.dart' show fake;

const _maras = GeoPoint2(37.585, 36.937, elevation: 568, name: 'Kahramanmaraş');
const _goksun = GeoPoint2(38.021, 36.497, elevation: 1344, name: 'Göksun, Kahramanmaraş');
const _nurhak = GeoPoint2(38.0, 37.43, elevation: 3071, name: 'Nurhak Dağı, Nurhak');
const _berit = GeoPoint2(38.1, 37.0, elevation: 2970, name: 'Berit Dağı, Göksun');

WeatherSnapshot _at(GeoPoint2 p, {double t = -2}) => fake(t: t).copyWith(place: p, fetchedAt: DateTime.now());

void main() {
  final w = WeatherController.I;

  setUpAll(() async {
    final tmp = Directory.systemTemp.createTempSync('hive');
    await Store.init(testPath: tmp.path);
    await Store.put('onboarding_done', true);
  });
  tearDown(() => WeatherController.debugFetch = null);

  testWidgets('veri değişince ana ekran yeni yeri gösterir', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    final a = _at(_maras);
    w.debugSet(a, WeatherEngine.analyze(a));
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const AppShell()));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Kahramanmaraş'), findsWidgets);
    final b = _at(_goksun, t: -9);
    w.debugSet(b, WeatherEngine.analyze(b));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Göksun, Kahramanmaraş'), findsOneWidget);
  });

  testWidgets('yer seçince: önce "yükleniyor", veri gelince yeni yer', (t) async {
    await t.binding.setSurfaceSize(const Size(412, 915));
    final a = _at(_maras);
    w.debugSet(a, WeatherEngine.analyze(a));
    final gate = Completer<void>();
    WeatherController.debugFetch = (p) async { await gate.future; return _at(p, t: -9); };
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const AppShell()));
    await t.pump(const Duration(milliseconds: 300));
    unawaited(w.setPlace(_goksun));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Göksun, Kahramanmaraş yükleniyor…'), findsOneWidget);
    gate.complete();
    await t.pump(); await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Göksun, Kahramanmaraş'), findsOneWidget);
    expect(find.textContaining('yükleniyor'), findsNothing);
    expect(w.switching, isNull);
  });

  test('art arda seçim: eski yerin geç gelen verisi atılır, son seçilen yer görünür', () async {
    final a = _at(_maras);
    w.debugSet(a, WeatherEngine.analyze(a));
    final gates = <String, Completer<void>>{};
    WeatherController.debugFetch = (p) async { await (gates[p.name] = Completer<void>()).future; return _at(p, t: -9); };
    unawaited(w.setPlace(_goksun)); // Göksun isteği sürerken…
    await pumpEventQueue();
    unawaited(w.setPlace(_berit)); // …Berit Dağı seçildi
    await pumpEventQueue();
    gates['Göksun, Kahramanmaraş']!.complete(); // Göksun'un verisi geç geldi
    await pumpEventQueue();
    expect(w.confirmed!.place.name, 'Kahramanmaraş', reason: 'eski istek sonucu gösterilmemeli');
    gates['Berit Dağı, Göksun']!.complete();
    await pumpEventQueue();
    expect(w.confirmed!.place.name, 'Berit Dağı, Göksun');
    expect(w.place?.name, 'Berit Dağı, Göksun');
    expect(w.switching, isNull);
  });

  test('internet yoksa ekrandaki yerde kalınır ve neden söylenir', () async {
    final a = _at(_maras);
    w.debugSet(a, WeatherEngine.analyze(a));
    WeatherController.debugFetch = (p) async => _at(p);
    await w.setPlace(_maras);
    WeatherController.debugFetch = (p) async => throw const SocketException('yok');
    await w.setPlace(_goksun);
    await pumpEventQueue();
    expect(w.confirmed!.place.name, 'Kahramanmaraş');
    expect(w.place?.name, 'Kahramanmaraş', reason: 'sonradan kendiliğinden Göksun\'a atlamasın');
    expect(w.switchNote, contains('Göksun'));
    expect(w.switching, isNull);
    WeatherController.debugFetch = (p) async => _at(p, t: -9);
    await w.setPlace(_goksun); // tekrar denenince geçer
    await pumpEventQueue();
    expect(w.confirmed!.place.name, 'Göksun, Kahramanmaraş');
    expect(w.switchNote, isNull);
  });

  test('dağdaki yer: ovadaki havalimanıyla doğal sıcaklık farkı veriyi reddettirmez', () {
    // Nurhak Dağı 3.071 m −12 °C; Kahramanmaraş havalimanı 525 m +6 °C (fark 18 °C, yükseklikten ~16,5 °C)
    final s = _at(_nurhak, t: -12).copyWith(metar: MetarObs(icao: 'LTCN', raw: '', distanceKm: 45, tempC: 6, elevationM: 525, obsTime: DateTime.now()));
    expect(Validator.verify(s, WeatherEngine.analyze(s)), isTrue);
    // aynı yükseklikte 18 °C fark ise gerçekten şüpheli
    final bad = _at(_maras, t: -12).copyWith(metar: MetarObs(icao: 'LTCN', raw: '', distanceKm: 5, tempC: 6, elevationM: 525, obsTime: DateTime.now()));
    expect(Validator.verify(bad, WeatherEngine.analyze(bad)), isFalse);
  });

  test('ovada soğuk hava birikmesi (dağ ovadan 9 °C ılık) gerçek sayılır', () {
    final s = _at(_goksun, t: -18).copyWith(mountains: const [Mountain(lat: 38.1, lon: 37.0, elevation: 2970, distanceKm: 40, bearingDeg: 80, tempC: -9)]);
    expect(Validator.verify(s, WeatherEngine.analyze(s)), isTrue);
  });
}

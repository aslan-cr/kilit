// Kar tahmini: gerçek Open-Meteo yanıtlarıyla (Deneme deposundaki skynav_snow/ham/*.json.gz) çevrimdışı deneme ve
// ekran önizlemesi. Yalnız SNOW_RAW_DIR verilince çalışır:
//   SNOW_RAW_DIR=.../skynav_snow/ham SHOTS_DIR=/tmp/shots flutter test test/shots/snow_preview_test.dart
// ENS_MODELS (virgüllü): ensemble yanıtından yalnız bu modellerin üyeleri kullanılır (uygulamanın isteğiyle aynı).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/open_meteo_service.dart';
import 'package:skynav/ui/bento.dart';
import 'package:skynav/ui/detail_screens.dart';
import 'package:skynav/ui/theme.dart';
import 'package:skynav/ui/wx_glyph.dart';

final _raw = Platform.environment['SNOW_RAW_DIR'];
final _shots = Platform.environment['SHOTS_DIR'];
final _ens = Platform.environment['ENS_MODELS'];

const points = {
  'kahramanmaras': GeoPoint2(37.5753, 36.9228, name: 'Kahramanmaraş'),
  'havaalani': GeoPoint2(37.53812, 36.95547, name: 'Havaalanı'),
  'turkoglu': GeoPoint2(37.38648, 36.84742, name: 'Türkoğlu'),
  'pazarcik': GeoPoint2(37.48949, 37.29352, name: 'Pazarcık'),
  'andirin': GeoPoint2(37.57502, 36.35525, name: 'Andırın'),
  'caglayancerit': GeoPoint2(37.74997, 37.29278, name: 'Çağlayancerit'),
  'elbistan': GeoPoint2(38.20223, 37.1903, name: 'Elbistan'),
  'afsin': GeoPoint2(38.24385, 36.91529, name: 'Afşin'),
  'ekinozu': GeoPoint2(38.06067, 37.18941, name: 'Ekinözü'),
  'goksun': GeoPoint2(38.02131, 36.49456, name: 'Göksun'),
  'nurhak': GeoPoint2(37.96615, 37.44219, name: 'Nurhak'),
  'yedikuyular': GeoPoint2(37.64449, 37.04049, name: 'Yedikuyular'),
};

String? _read(String name) {
  final f = File('$_raw/$name.json.gz');
  return f.existsSync() ? utf8.decode(gzip.decode(f.readAsBytesSync())) : null;
}

/// Ensemble yanıtından yalnız [models] üyeleri (anahtar sonu model adı içerir).
String _filterEns(String body, List<String> models) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final h = (j['hourly'] as Map).cast<String, dynamic>();
  bool keep(String k) => k == 'time' || models.any((m) => k.contains(m));
  j['hourly'] = {for (final e in h.entries) if (keep(e.key)) e.key: e.value};
  return jsonEncode(j);
}

Future<WeatherSnapshot?> load(String slug, GeoPoint2 p) async {
  final f = _read('${slug}_f'), mm = _read('${slug}_mm');
  var ens = _read('${slug}_ens');
  if (f == null) return null;
  final em = _ens;
  if (ens != null && em != null) ens = _filterEns(ens, em.split(','));
  http.Response ok(String b) => http.Response.bytes(utf8.encode(b), 200);
  final c = MockClient((r) async {
    if (r.url.host == 'api.open-meteo.com' && r.url.queryParameters.containsKey('models')) return mm == null ? http.Response('yok', 500) : ok(mm);
    if (r.url.host == 'api.open-meteo.com') return ok(f);
    if (r.url.host == 'ensemble-api.open-meteo.com' && ens != null) return ok(ens);
    return http.Response('yok', 404);
  });
  return OpenMeteoService(client: c).fetch(p);
}

String f1(double v) => v.isFinite ? v.toStringAsFixed(1) : '-';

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
    File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  test('gerçek yanıtlarla Kahramanmaraş kar özeti', () async {
    final out = StringBuffer();
    for (final e in points.entries) {
      final s = await load(e.key, e.value);
      if (s == null) continue;
      out.writeln('== ${e.value.name} (${f1(s.gridElevation ?? double.nan)} m) modeller ${s.blendModels} ensemble ${s.ensembleMembers} '
          '24s kar %${f1(s.ensembleSnowProb)} | şimdi ${f1(s.temp)}° tür ${WeatherEngine.analyze(s).kind.name}');
      for (final d in s.daily.where((d) => d.date.isAfter(DateTime(2026, 12, 9)) && d.date.isBefore(DateTime(2026, 12, 14)))) {
        out.writeln('  ${d.date.day} Ara: yağış ${f1(d.precipSum)} mm, kar ${f1(d.snowSum)} cm, ihtimal %${f1(d.snowProb)}, aralık ${f1(d.snowLo)}–${f1(d.snowHi)} cm, '
            'kar çizgisi ${f1(d.snowLevel)} m, ikon ${wxFromCode(d.weatherCode).name}, ${f1(d.tMin)}/${f1(d.tMax)}° | kart: "${DailyBlock.snowDay(d) ? DailyBlock.snowRange(d) : '-'}"');
        final hs = s.hourly.where((h) => h.time.day == d.date.day && h.time.month == 12 && h.precip >= .1).toList();
        if (hs.isNotEmpty) {
          out.writeln('    ${[for (final h in hs) '${h.time.hour}h ${f1(h.temp)}° ${f1(h.precip)}mm${h.snowfall > 0 ? ' ${f1(h.snowfall)}cm' : ''} '
              'k%${(h.snowFrac * 100).round()} ${wxFromCode(h.weatherCode).name}'].join(' | ')}');
        }
      }
    }
    // ignore: avoid_print
    print(out);
    final o = Platform.environment['SNOW_OUT'];
    if (o != null) File(o).writeAsStringSync(out.toString());
  }, skip: _raw == null, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('kar ekranları (gerçek Cuma verisi)', (t) async {
    final shots = _shots;
    if (shots == null) return;
    Directory(shots).createSync(recursive: true);
    const d = '/usr/share/fonts/opentype/inter';
    await t.runAsync(() async {
      await _font('Inter', ['$d/Inter-Regular.otf', '$d/Inter-Medium.otf', '$d/Inter-SemiBold.otf', '$d/Inter-Bold.otf', '$d/Inter-ExtraBold.otf', '$d/Inter-Black.otf']);
      await _font('InterDisplay', ['$d/InterDisplay-Light.otf', '$d/InterDisplay-Medium.otf']);
      await _font('Roboto', ['$d/Inter-Regular.otf', '$d/Inter-Bold.otf']);
      await _font('MaterialIcons', ['/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    });
    for (final slug in (Platform.environment['SHOT_POINTS'] ?? 'kahramanmaras').split(',')) {
      final s = (await t.runAsync(() => load(slug, points[slug]!)))!;
      final n = DateTime.now();
      final days = s.daily.where((x) => !x.date.isBefore(DateTime(n.year, n.month, n.day))).take(7).toList();
      await t.binding.setSurfaceSize(const Size(412, 915));
      final key = GlobalKey();
      await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(),
          home: Scaffold(backgroundColor: kIce, body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [DailyBlock(days: days, onDay: (_) {})]))))));
      await t.pump(const Duration(milliseconds: 300));
      await _save(t, key, '${slug}_7gun');
      final fi = s.daily.indexWhere((x) => x.date == DateTime(2026, 12, 11));
      if (fi >= 0) {
        final k2 = GlobalKey();
        await t.pumpWidget(RepaintBoundary(key: k2, child: MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(),
            home: DayDetailScreen(s: s, day: s.daily[fi], index: days.indexWhere((x) => x.date == DateTime(2026, 12, 11))))));
        await t.pump(const Duration(milliseconds: 300));
        await _save(t, k2, '${slug}_cuma');
      }
    }
  }, skip: _raw == null);
}

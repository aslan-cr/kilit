// Canlı veri kontrolü: gerçek Open-Meteo / METAR / MET Norway sunucularıyla, uygulamanın kendi koduyla.
// Normal test turunda ATLANIR; yalnızca CI'da: flutter test test/live/live_api_test.dart --dart-define=LIVE=true
// Sonuçlar LIVE_OUT ortam değişkenindeki dosyaya yazılır.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_map/flutter_map.dart' show TileCoordinates, WMSTileLayerOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/google_blend.dart';
import 'package:skynav/engine/nowcast.dart';
import 'package:skynav/engine/obs_correction.dart';
import 'package:skynav/engine/obs_weather.dart';
import 'package:skynav/engine/validator.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/google_weather.dart';
import 'package:skynav/services/metar_service.dart';
import 'package:skynav/services/open_meteo_service.dart';
import 'package:skynav/ui/sat_layers.dart';
import 'package:skynav/ui/wx_glyph.dart';

const live = bool.fromEnvironment('LIVE');

const cities = [
  GeoPoint2(37.5753, 36.9228, name: 'Kahramanmaraş'),
  GeoPoint2(41.0082, 28.9784, name: 'İstanbul'),
  GeoPoint2(39.9334, 32.8597, name: 'Ankara'),
  GeoPoint2(38.4237, 27.1428, name: 'İzmir'),
  GeoPoint2(39.9043, 41.2679, name: 'Erzurum'),
];

final _out = StringBuffer();

// Uygulamadaki gibi tek istemci/servis: bağlantılar yeniden kullanılır. (GitHub koşucusunda her istek için yeni
// istemci açılınca ~6 sn'de 30–40 yeni bağlantıdan sonra TÜM sunuculara istekler takılıyor — Open-Meteo'nun üç ayrı
// sunucusu aynı anda; curl'de yok. Ölçüm: Deneme deposu skynav_om_diag/dart.txt. Uygulama tek istemci kullanır.)
final _http = http.Client();
final _om = OpenMeteoService(client: _http);
void log(String s) {
  _out.writeln(s);
  // ignore: avoid_print
  print(s);
}

String f1(double? v) => v == null || !v.isFinite ? '-' : v.toStringAsFixed(1);

/// Bağımsız karşılaştırma: MET Norway (Yr uygulamasının kaynağı) şimdiki sıcaklık ve YARININ en yüksek/en düşüğü.
Future<(double?, double?, double?)> metno(GeoPoint2 p) async {
  try {
    final r = await _http.get(Uri.https('api.met.no', '/weatherapi/locationforecast/2.0/compact', {'lat': p.lat.toStringAsFixed(4), 'lon': p.lon.toStringAsFixed(4)}),
        headers: {'User-Agent': 'skynav-ci-check/1.0'}).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return (null, null, null);
    final ts = ((jsonDecode(r.body) as Map)['properties'] as Map)['timeseries'] as List;
    final now = DateTime.now().toUtc();
    double? cur;
    final today = <double>[];
    for (final e in ts) {
      final t = DateTime.parse(e['time'] as String);
      final v = (((e['data'] as Map)['instant'] as Map)['details'] as Map)['air_temperature'] as num?;
      if (v == null) continue;
      if (cur == null && !t.isBefore(now.subtract(const Duration(minutes: 30)))) cur = v.toDouble();
      final l = t.add(const Duration(hours: 3)), n = now.add(const Duration(hours: 27)); // Türkiye UTC+3, yarın
      if (l.year == n.year && l.month == n.month && l.day == n.day) today.add(v.toDouble());
    }
    return (cur, today.isEmpty ? null : today.reduce((a, b) => a > b ? a : b), today.isEmpty ? null : today.reduce((a, b) => a < b ? a : b));
  } catch (_) {
    return (null, null, null);
  }
}

void main() {
  tearDownAll(() {
    _http.close();
    final path = Platform.environment['LIVE_OUT'];
    if (path != null) File(path)..createSync(recursive: true)..writeAsStringSync(_out.toString());
  });

  for (final p in cities) {
    test('canlı: ${p.name}', () async {
      final now = DateTime.now();
      var s = await _om.fetch(p);
      final m = await MetarService().nearest(p).catchError((_) => null);
      final before = s.temp;
      final modelKind = WeatherEngine.analyze(s).kind;
      s = ObsWeather.apply(ObsCorrection.apply(s.copyWith(metar: m), now), now);
      final a = WeatherEngine.analyze(s);
      final n = now.toLocal();
      final today = s.daily.where((d) => d.date.year == n.year && d.date.month == n.month && d.date.day == n.day).toList();
      final next = s.hourly.where((h) => !h.time.isBefore(now.subtract(const Duration(minutes: 59)))).take(12).toList();
      final (yr, yrMax, yrMin) = await metno(p);
      log('== ${p.name} ==');
      log('modeller: ${s.blendModels} | model-sicaklik(24s ort): ${s.modelTemp24h.map((k, v) => MapEntry(k, f1(v)))}');
      log('simdi: ${f1(s.temp)} (modeller ${f1(before)}) | hissedilen ${f1(s.feelsLike)} | kod ${s.weatherCode} | gunduz ${s.isDay} | tur ${a.kind.name}');
      log('METAR: ${m == null ? 'yok' : '${m.icao} ${f1(m.tempC)}° ${f1(m.distanceKm)} km, yukseklik ${f1(m.elevationM)} m, zaman ${m.obsTime}'} | izgara ${f1(s.gridElevation)} m | duzeltme ${f1(s.obsCorrection)}');
      if (m != null) {
        final o = ObsWeather.parse(m.raw);
        log('  ham: ${m.raw}');
        log('  gozlem: ${o?.summary ?? 'okunamadi'} | uygulandi ${s.obsWx != null} | model turu ${modelKind.name} -> ${a.kind.name} | ikon ${wxFromNow(s, a).name} | bulut ${f1(s.cloudCover)} | gorus ${f1(s.visibilityM)}');
        expect(o, isNotNull, reason: 'METAR ayrıştırılabilmeli');
      }
      log('nowcast: ${s.nowcast.isEmpty ? '-' : (s.nowcast.first.coarse ? 'saatlikten (kaba)' : 'gercek 15 dk')} | ${Nowcast.of(s.nowcast, now).headline}');
      log('bugun: ${today.isEmpty ? '-' : '${f1(today.first.tMax)} / ${f1(today.first.tMin)} · yagis ihtimali %${f1(today.first.precipProb)}'}');
      final tm = s.daily.where((d) => d.date.isAfter(DateTime(n.year, n.month, n.day))).toList();
      log('Yr (MET Norway): simdi ${f1(yr)} | yarin ${f1(yrMax)} / ${f1(yrMin)}  <->  SkyNav yarin ${tm.isEmpty ? '-' : '${f1(tm.first.tMax)} / ${f1(tm.first.tMin)}'}');
      log('sonraki saatler: ${[for (final h in next) '${h.time.hour.toString().padLeft(2, '0')}h ${f1(h.temp)}° %${f1(h.precipProb)}'].join(' | ')}');
      log('7 gun: ${[for (final d in s.daily.where((d) => !d.date.isBefore(DateTime(n.year, n.month, n.day))).take(7)) '${d.date.day}: ${f1(d.tMax)}/${f1(d.tMin)} %${f1(d.precipProb)}'].join(' | ')}');
      // günün genel ikonu ↔ Open-Meteo'nun ham günlük kodu (günün en kötü saati)
      final raw = await _http.get(Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': p.lat.toStringAsFixed(4), 'longitude': p.lon.toStringAsFixed(4), 'daily': 'weather_code', 'timezone': 'auto', 'forecast_days': '7'}));
      final rawCodes = (((jsonDecode(raw.body) as Map)['daily'] as Map)['weather_code'] as List).map((e) => (e as num).toInt()).toList();
      final mine = [for (final d in s.daily.where((d) => !d.date.isBefore(DateTime(n.year, n.month, n.day))).take(7)) d.weatherCode];
      log('gun ikonu (ham -> genel): ${[for (var i = 0; i < mine.length && i < rawCodes.length; i++) '${rawCodes[i]}->${mine[i]} ${wxFromCode(mine[i]).name}'].join(' | ')}');
      // Google Weather (anahtar CI gizli değişkeninden; yoksa atlanır)
      final gw = GoogleWeather.I;
      if (gw.available) {
        final g = await gw.fetch(p);
        if (g == null || g.isEmpty) {
          log('Google: YANIT YOK (anahtar/kota/yetki?)');
        } else {
          final key = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
          final gd = g.days[key];
          final u = now.toUtc();
          final gh = g.hours[DateTime.utc(u.year, u.month, u.day, u.hour)];
          log('Google: ${g.hours.length} saat, ${g.days.length} gun | bu saat ${f1(gh?.temp)}° %${f1(gh?.pp)} | bugun ${f1(gd?.max)} / ${f1(gd?.min)} %${f1(gd?.pp)}');
          final b = GoogleBlend.apply(s, g, now);
          final bt = b.daily.where((d) => d.date.year == n.year && d.date.month == n.month && d.date.day == n.day).toList();
          log('Google ile harman: bugun ${bt.isEmpty ? '-' : '${f1(bt.first.tMax)} / ${f1(bt.first.tMin)} %${f1(bt.first.precipProb)}'} | googleUsed ${b.googleUsed}');
          expect(b.googleUsed, isTrue);
        }
      } else {
        log('Google: anahtar tanimli degil (atlandi)');
      }
      final ok = Validator.verify(s, a);
      log('dogrulama: ${ok ? 'GECTI' : 'KALDI'}');
      log('');
      expect(s.blendModels, greaterThanOrEqualTo(5), reason: 'model isteği çalışmalı');
      expect(s.ensembleMembers, greaterThan(20), reason: 'ensemble isteği çalışmalı');
      expect(next.any((h) => h.precipProb.isFinite), isTrue, reason: 'saatlik yağış ihtimali gelmeli');
      expect(today, isNotEmpty);
      expect(today.first.precipProb.isFinite, isTrue, reason: 'günlük yağış ihtimali gelmeli');
      expect(next.first.time.difference(now).inMinutes.abs(), lessThan(61), reason: 'ilk saat şimdiye denk gelmeli');
      expect(ok, isTrue);
    }, skip: !live, timeout: const Timeout(Duration(seconds: 90)));
  }

  // Kahramanmaraş kar: yeni yöntem (yerin yüksekliğinde kar/yağmur, çok modelli miktar, ensemble ihtimali)
  // ile Open-Meteo'nun ham tek model değeri yan yana.
  const maras = [
    GeoPoint2(37.5753, 36.9228, name: 'Kahramanmaraş merkez'),
    GeoPoint2(37.53812, 36.95547, name: 'Havaalanı'),
    GeoPoint2(37.38648, 36.84742, name: 'Türkoğlu'),
    GeoPoint2(37.57502, 36.35525, name: 'Andırın'),
    GeoPoint2(38.20223, 37.1903, name: 'Elbistan'),
    GeoPoint2(38.24385, 36.91529, name: 'Afşin'),
    GeoPoint2(38.02131, 36.49456, name: 'Göksun'),
    GeoPoint2(37.64449, 37.04049, name: 'Yedikuyular'),
  ];
  test('canlı: Kahramanmaraş kar (yeni yöntem ↔ ham Open-Meteo)', () async {
    log('== KAHRAMANMARAS KAR ==');
    for (final p in maras) {
      final s = await _om.fetch(p);
      final raw = await _http.get(Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': p.lat.toStringAsFixed(4), 'longitude': p.lon.toStringAsFixed(4), 'daily': 'snowfall_sum,precipitation_sum,weather_code',
        'timezone': 'auto', 'forecast_days': '7'}));
      final rd = (jsonDecode(raw.body) as Map)['daily'] as Map;
      final rt = (rd['time'] as List).cast<String>();
      log('-- ${p.name} (${f1(s.gridElevation)} m) modeller ${s.blendModels}, ensemble uye ${s.ensembleMembers}, 24s kar uye %${f1(s.ensembleSnowProb)}');
      final n = DateTime.now();
      for (final d in s.daily.where((d) => !d.date.isBefore(DateTime(n.year, n.month, n.day))).take(5)) {
        final key = '${d.date.year}-${d.date.month.toString().padLeft(2, '0')}-${d.date.day.toString().padLeft(2, '0')}';
        final k = rt.indexOf(key);
        final omS = k < 0 ? null : ((rd['snowfall_sum'] as List)[k] as num?)?.toDouble();
        final omP = k < 0 ? null : ((rd['precipitation_sum'] as List)[k] as num?)?.toDouble();
        log('  $key: yagis ${f1(d.precipSum)} mm (OM ${f1(omP)}) | kar ${f1(d.snowSum)} cm (OM ${f1(omS)}) | kar ihtimali %${f1(d.snowProb)} '
            'aralik ${f1(d.snowLo)}-${f1(d.snowHi)} cm | kar cizgisi ${f1(d.snowLevel)} m | ikon ${wxFromCode(d.weatherCode).name} | ${f1(d.tMin)}/${f1(d.tMax)}');
        final hs = s.hourly.where((h) => h.time.year == d.date.year && h.time.month == d.date.month && h.time.day == d.date.day && h.precip >= .1).toList();
        if (hs.isNotEmpty) {
          log('    saatler: ${[for (final h in hs) '${h.time.hour}h ${f1(h.temp)}° ${f1(h.precip)}mm ${h.snowfall > 0 ? '${f1(h.snowfall)}cm ' : ''}'
              'k%${(h.snowFrac * 100).round()} m%${h.snowRatio.isFinite ? (h.snowRatio * 100).round() : '-'} ${wxFromCode(h.weatherCode).name}'].join(' | ')}');
        }
      }
      expect(s.daily, isNotEmpty);
      expect(s.hourly.where((h) => h.snowFrac.isFinite), isNotEmpty);
    }
    log('');
  }, skip: !live, timeout: const Timeout(Duration(minutes: 5)));

  test('canlı: uydu katmanları (EUMETSAT canlı + NASA yedeği) siyah değil', () async {
    final wms = WMSTileLayerOptions(baseUrl: SatLayers.eumBase, layers: const [SatLayers.eumLayer], version: '1.3.0', otherParameters: {'tb': SatLayers.bucket(DateTime.now())});
    final u = wms.getUrl(const TileCoordinates(77, 49, 7), 256, false);
    final r = await http.get(Uri.parse(u), headers: {'User-Agent': 'skynav-ci-check/1.0'}).timeout(const Duration(seconds: 40));
    log('EUMETSAT karo: ${r.statusCode} ${r.headers['content-type']} ${r.bodyBytes.length} bayt');
    // siyah (veri yok) JPEG karosu ~1,7 KB; dolu karo 10 KB+
    final day = await SatLayers.gibsDay(37.5753, 36.9228, dark: (b) async => b.length < 3000 ? 1.0 : 0.0);
    log('NASA yedek gunu: ${SatLayers.ymd(day)} (bugun UTC ${SatLayers.ymd(DateTime.now().toUtc())})');
    final g = await http.get(Uri.parse(SatLayers.gibsUrl(day).replaceFirst('{z}/{y}/{x}', '7/49/77')));
    log('NASA karo: ${g.statusCode} ${g.bodyBytes.length} bayt');
    expect(r.statusCode, 200);
    expect(r.headers['content-type'], contains('image/png'));
    expect(r.bodyBytes.length, greaterThan(10000));
    expect(g.statusCode, 200);
    expect(g.bodyBytes.length, greaterThan(3000));
  }, skip: !live, timeout: const Timeout(Duration(seconds: 90)));

  test('canlı: kayıtlı veri şimdiye taşınır', () async {
    // gerçek yanıt, 2 saat önce kaydedilmiş gibi: rollForward şimdinin saatine taşımalı
    final r = await _http.get(Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '37.5753', 'longitude': '36.9228', 'current': 'temperature_2m,apparent_temperature,is_day,weather_code',
      'hourly': 'temperature_2m,weather_code', 'daily': 'sunrise,sunset', 'timezone': 'auto',
    }));
    final f = (jsonDecode(r.body) as Map).cast<String, dynamic>();
    final rolled = OpenMeteoService.rollForward(f, DateTime.now().add(const Duration(hours: 2)));
    log('rollForward: ${(f['current'] as Map)['time']} -> ${(rolled['current'] as Map)['time']} · ${(f['current'] as Map)['temperature_2m']} -> ${f1(((rolled['current'] as Map)['temperature_2m'] as num).toDouble())}');
    expect((rolled['current'] as Map)['time'], isNot((f['current'] as Map)['time']));
  }, skip: !live);
}

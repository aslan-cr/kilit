// Canlı veri kontrolü: gerçek Open-Meteo / METAR / MET Norway sunucularıyla, uygulamanın kendi koduyla.
// Normal test turunda ATLANIR; yalnızca CI'da: flutter test test/live/live_api_test.dart --dart-define=LIVE=true
// Sonuçlar LIVE_OUT ortam değişkenindeki dosyaya yazılır.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/google_blend.dart';
import 'package:skynav/engine/obs_correction.dart';
import 'package:skynav/engine/validator.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/google_weather.dart';
import 'package:skynav/services/metar_service.dart';
import 'package:skynav/services/open_meteo_service.dart';

const live = bool.fromEnvironment('LIVE');

const cities = [
  GeoPoint2(37.5753, 36.9228, name: 'Kahramanmaraş'),
  GeoPoint2(41.0082, 28.9784, name: 'İstanbul'),
  GeoPoint2(39.9334, 32.8597, name: 'Ankara'),
  GeoPoint2(38.4237, 27.1428, name: 'İzmir'),
  GeoPoint2(39.9043, 41.2679, name: 'Erzurum'),
];

final _out = StringBuffer();
void log(String s) {
  _out.writeln(s);
  // ignore: avoid_print
  print(s);
}

String f1(double? v) => v == null || !v.isFinite ? '-' : v.toStringAsFixed(1);

/// Bağımsız karşılaştırma: MET Norway (Yr uygulamasının kaynağı) şimdiki sıcaklık ve YARININ en yüksek/en düşüğü.
Future<(double?, double?, double?)> metno(GeoPoint2 p) async {
  try {
    final r = await http.get(Uri.https('api.met.no', '/weatherapi/locationforecast/2.0/compact', {'lat': p.lat.toStringAsFixed(4), 'lon': p.lon.toStringAsFixed(4)}),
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
    final path = Platform.environment['LIVE_OUT'];
    if (path != null) File(path)..createSync(recursive: true)..writeAsStringSync(_out.toString());
  });

  for (final p in cities) {
    test('canlı: ${p.name}', () async {
      final now = DateTime.now();
      var s = await OpenMeteoService().fetch(p);
      final m = await MetarService().nearest(p).catchError((_) => null);
      final before = s.temp;
      s = ObsCorrection.apply(s.copyWith(metar: m), now);
      final a = WeatherEngine.analyze(s);
      final n = now.toLocal();
      final today = s.daily.where((d) => d.date.year == n.year && d.date.month == n.month && d.date.day == n.day).toList();
      final next = s.hourly.where((h) => !h.time.isBefore(now.subtract(const Duration(minutes: 59)))).take(12).toList();
      final (yr, yrMax, yrMin) = await metno(p);
      log('== ${p.name} ==');
      log('modeller: ${s.blendModels} | model-sicaklik(24s ort): ${s.modelTemp24h.map((k, v) => MapEntry(k, f1(v)))}');
      log('simdi: ${f1(s.temp)} (modeller ${f1(before)}) | hissedilen ${f1(s.feelsLike)} | kod ${s.weatherCode} | gunduz ${s.isDay} | tur ${a.kind.name}');
      log('METAR: ${m == null ? 'yok' : '${m.icao} ${f1(m.tempC)}° ${f1(m.distanceKm)} km, yukseklik ${f1(m.elevationM)} m, zaman ${m.obsTime}'} | izgara ${f1(s.gridElevation)} m | duzeltme ${f1(s.obsCorrection)}');
      log('bugun: ${today.isEmpty ? '-' : '${f1(today.first.tMax)} / ${f1(today.first.tMin)} · yagis ihtimali %${f1(today.first.precipProb)}'}');
      final tm = s.daily.where((d) => d.date.isAfter(DateTime(n.year, n.month, n.day))).toList();
      log('Yr (MET Norway): simdi ${f1(yr)} | yarin ${f1(yrMax)} / ${f1(yrMin)}  <->  SkyNav yarin ${tm.isEmpty ? '-' : '${f1(tm.first.tMax)} / ${f1(tm.first.tMin)}'}');
      log('sonraki saatler: ${[for (final h in next) '${h.time.hour.toString().padLeft(2, '0')}h ${f1(h.temp)}° %${f1(h.precipProb)}'].join(' | ')}');
      log('7 gun: ${[for (final d in s.daily.where((d) => !d.date.isBefore(DateTime(n.year, n.month, n.day))).take(7)) '${d.date.day}: ${f1(d.tMax)}/${f1(d.tMin)} %${f1(d.precipProb)}'].join(' | ')}');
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
      expect(s.blendModels, 5, reason: 'model isteği çalışmalı');
      expect(next.any((h) => h.precipProb.isFinite), isTrue, reason: 'saatlik yağış ihtimali gelmeli');
      expect(today, isNotEmpty);
      expect(today.first.precipProb.isFinite, isTrue, reason: 'günlük yağış ihtimali gelmeli');
      expect(next.first.time.difference(now).inMinutes.abs(), lessThan(61), reason: 'ilk saat şimdiye denk gelmeli');
      expect(ok, isTrue);
    }, skip: !live, timeout: const Timeout(Duration(seconds: 90)));
  }

  test('canlı: kayıtlı veri şimdiye taşınır', () async {
    // gerçek yanıt, 2 saat önce kaydedilmiş gibi: rollForward şimdinin saatine taşımalı
    final r = await http.get(Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': '37.5753', 'longitude': '36.9228', 'current': 'temperature_2m,apparent_temperature,is_day,weather_code',
      'hourly': 'temperature_2m,weather_code', 'daily': 'sunrise,sunset', 'timezone': 'auto',
    }));
    final f = (jsonDecode(r.body) as Map).cast<String, dynamic>();
    final rolled = OpenMeteoService.rollForward(f, DateTime.now().add(const Duration(hours: 2)));
    log('rollForward: ${(f['current'] as Map)['time']} -> ${(rolled['current'] as Map)['time']} · ${(f['current'] as Map)['temperature_2m']} -> ${f1(((rolled['current'] as Map)['temperature_2m'] as num).toDouble())}');
    expect((rolled['current'] as Map)['time'], isNot((f['current'] as Map)['time']));
  }, skip: !live);
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/lab_calculators.dart';
import 'package:skynav/engine/obs_correction.dart';
import 'package:skynav/engine/validator.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/open_meteo_service.dart';
import 'package:skynav/services/weather_repository.dart' show nearSamePlace;

String two(int v) => v.toString().padLeft(2, '0');
String iso(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}T${two(d.hour)}:${two(d.minute)}';
String day(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// Open-Meteo biçiminde sentetik yanıt (test verisi): 3 geçmiş gün + 7 gün, saatlik.
/// Sıcaklık: best = 10 + saat/100 (her saat farklı, kontrol edilebilir).
Map<String, dynamic> forecast(DateTime now, {int offset = 0}) {
  final d0 = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 3));
  final hours = [for (var i = 0; i < 24 * 10; i++) d0.add(Duration(hours: i))];
  final mins = [for (var i = 0; i < 4 * 24 * 10; i++) d0.add(Duration(minutes: 15 * i))];
  final days = [for (var i = 0; i < 10; i++) d0.add(Duration(days: i))];
  List<double> each(double v) => [for (final _ in hours) v];
  return {
    'utc_offset_seconds': offset,
    'elevation': 550.0,
    'current': {
      'time': iso(now), 'temperature_2m': 10.0, 'relative_humidity_2m': 60.0, 'apparent_temperature': 8.0, 'is_day': 1,
      'precipitation': 0.0, 'snowfall': 0.0, 'weather_code': 2, 'cloud_cover': 40.0, 'pressure_msl': 1015.0,
      'wind_speed_10m': 3.0, 'wind_direction_10m': 200.0, 'wind_gusts_10m': 6.0,
    },
    'minutely_15': {'time': [for (final m in mins) iso(m)], 'precipitation': [for (final _ in mins) 0.0], 'snowfall': [for (final _ in mins) 0.0]},
    'hourly': {
      'time': [for (final h in hours) iso(h)],
      'temperature_2m': [for (final h in hours) 10 + h.hour / 100],
      'relative_humidity_2m': each(60), 'precipitation': each(0), 'snowfall': each(0), 'weather_code': each(2),
      'pressure_msl': each(1015), 'wind_speed_10m': each(3), 'wind_direction_10m': each(200), 'wind_gusts_10m': each(6),
      'cloud_cover': each(40), 'cloud_cover_high': each(10), 'visibility': each(20000), 'cape': each(0), 'uv_index': each(2),
      'freezing_level_height': each(2000), 'snow_depth': each(0), 'precipitation_probability': [for (final h in hours) h.hour == 18 ? 70 : 5],
      'soil_temperature_0cm': each(8), 'soil_temperature_6cm': each(8), 'soil_temperature_18cm': each(8), 'soil_temperature_54cm': each(8),
    },
    'daily': {
      'time': [for (final d in days) day(d)],
      // geçmiş günler bilerek çok farklı: "bugün" yanlışlıkla ilk günden okunursa test yakalar
      'temperature_2m_max': [for (var i = 0; i < 10; i++) i < 3 ? 30.0 : 14.0],
      'temperature_2m_min': [for (var i = 0; i < 10; i++) i < 3 ? 25.0 : 4.0],
      'precipitation_sum': [for (final _ in days) 0.0], 'snowfall_sum': [for (final _ in days) 0.0],
      'wind_speed_10m_max': [for (final _ in days) 5.0], 'weather_code': [for (final _ in days) 2],
      'sunrise': [for (final d in days) iso(d.add(const Duration(hours: 7)))], 'sunset': [for (final d in days) iso(d.add(const Duration(hours: 17)))],
      'precipitation_probability_max': [for (final _ in days) 40],
    },
  };
}

/// Diğer modeller: ECMWF 12, ICON 11, GFS 9, GEM 8 (dün + 7 gün).
Map<String, dynamic> models(DateTime now) {
  final d0 = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
  final hours = [for (var i = 0; i < 24 * 8; i++) d0.add(Duration(hours: i))];
  final days = [for (var i = 0; i < 8; i++) d0.add(Duration(days: i))];
  const v = {'ecmwf_ifs025': 12.0, 'icon_seamless': 11.0, 'gfs_seamless': 9.0, 'gem_seamless': 8.0};
  return {
    'hourly': {
      'time': [for (final h in hours) iso(h)],
      for (final e in v.entries) ...{
        'temperature_2m_${e.key}': [for (final _ in hours) e.value],
        'precipitation_${e.key}': [for (final _ in hours) 0.0],
      },
    },
    'daily': {
      'time': [for (final d in days) day(d)],
      for (final e in v.entries) ...{
        'temperature_2m_max_${e.key}': [for (final _ in days) e.value + 4],
        'temperature_2m_min_${e.key}': [for (final _ in days) e.value - 6],
      },
    },
  };
}

MockClient mock(DateTime now, {bool modelsOk = true, int offset = 0}) => MockClient((r) async {
      if (r.url.host == 'api.open-meteo.com' && r.url.queryParameters.containsKey('models')) {
        return modelsOk ? http.Response(jsonEncode(models(now)), 200) : http.Response('err', 500);
      }
      if (r.url.host == 'api.open-meteo.com') return http.Response(jsonEncode(forecast(now, offset: offset)), 200);
      return http.Response('yok', 404); // ensemble / hava kalitesi: varsayılanla devam
    });

const p = GeoPoint2(37.58, 36.93, name: 'Test');

void main() {
  final now = DateTime(2026, 12, 1, 12, 15);

  test('sıcaklık: 5 modelin ağırlıklı ortalaması (anlık, saatlik, günlük)', () async {
    final s = await OpenMeteoService(client: mock(now)).fetch(p);
    // best 10.12 (saat 12), diğerleri 12/11/9/8 → .3*10.12 + .3*12 + .15*11 + .15*9 + .1*8
    const exp12 = .3 * 10.12 + .3 * 12 + .15 * 11 + .15 * 9 + .1 * 8;
    final h12 = s.hourly.firstWhere((h) => h.time == DateTime(2026, 12, 1, 12));
    expect(h12.temp, closeTo(exp12, 1e-9));
    expect(s.blendModels, 5);
    // anlık: 10 + (ortak − best) farkı (12:15 → iki saat arası)
    expect(s.temp, closeTo(10 + (exp12 - 10.12) + ((.3 * 10.13 + 3.6 + 1.65 + 1.35 + .8 - 10.13) - (exp12 - 10.12)) * .25, 1e-9));
    expect(s.feelsLike - s.temp, closeTo(-2, 1e-9));
    // günlük: bugün best 14/4 + modeller
    final today = s.daily.firstWhere((d) => d.date == DateTime(2026, 12, 1));
    expect(today.tMax, closeTo(.3 * 14 + .3 * 16 + .15 * 15 + .15 * 13 + .1 * 12, 1e-9));
    expect(today.tMin, closeTo(.3 * 4 + .3 * 6 + .15 * 5 + .15 * 3 + .1 * 2, 1e-9));
    // geçmiş saatler (modellerde yok) tek modelden kalır
    final old = s.hourly.firstWhere((h) => h.time == DateTime(2026, 11, 28, 12));
    expect(old.temp, closeTo(10.12, 1e-9));
  });

  test('yağış ihtimali saatlik ve günlük gelir', () async {
    final s = await OpenMeteoService(client: mock(now)).fetch(p);
    expect(s.hourly.firstWhere((h) => h.time == DateTime(2026, 12, 1, 18)).precipProb, 70);
    expect(s.hourly.firstWhere((h) => h.time == DateTime(2026, 12, 1, 15)).precipProb, 5);
    expect(s.daily.firstWhere((d) => d.date == DateTime(2026, 12, 1)).precipProb, 40);
  });

  test('model isteği başarısızsa tek modelle devam eder (uygulama durmaz)', () async {
    final s = await OpenMeteoService(client: mock(now, modelsOk: false)).fetch(p);
    expect(s.temp, 10);
    expect(s.blendModels, 1);
    expect(s.daily.firstWhere((d) => d.date == DateTime(2026, 12, 1)).tMax, 14);
  });

  test('saatler gerçek ana çevrilir (yerin saat dilimi)', () async {
    final s = await OpenMeteoService(client: mock(now, offset: 3 * 3600)).fetch(p);
    final h = s.hourly.firstWhere((h) => h.temp > 0 && h.time.toUtc() == DateTime.utc(2026, 12, 1, 9));
    expect(h.time.toUtc().hour, 9); // yerel 12:00 (UTC+3) = 09:00 UTC
    expect(s.daily.firstWhere((d) => d.date == DateTime(2026, 12, 1)).sunrise!.toUtc(), DateTime.utc(2026, 12, 1, 4));
  });

  test('"bugün" geçmiş günlerden değil tarihten bulunur (yaşam laboratuvarı)', () async {
    final s = await OpenMeteoService(client: mock(now, modelsOk: false)).fetch(p);
    final a = WeatherEngine.analyze(s);
    // geçmiş günün 25° en düşüğü kullanılsaydı don/kar hesapları saçmalardı; hata vermemeli
    expect(() => computeLab(s, a, now: now), returnsNormally);
    expect(s.daily.first.tMin, 25); // liste gerçekten geçmişle başlıyor
  });

  test('kayıtlı veri şimdiye taşınır (eski anlık değer gösterilmez)', () {
    final f = forecast(now);
    final later = DateTime.utc(2026, 12, 1, 15, 40); // offset 0 → yerel 15:40, kayıt 12:15
    final r = OpenMeteoService.rollForward(f, later);
    final c = r['current'] as Map;
    expect(c['time'], '2026-12-01T15:30');
    expect(c['temperature_2m'], closeTo(10.15 + (10.16 - 10.15) * .5, 1e-9));
    expect(c['apparent_temperature'], closeTo((c['temperature_2m'] as double) - 2, 1e-9));
    expect(c['is_day'], 1);
    final night = OpenMeteoService.rollForward(f, DateTime.utc(2026, 12, 1, 19, 5))['current'] as Map;
    expect(night['is_day'], 0);
    // zaten güncel: değişmez
    expect(OpenMeteoService.rollForward(f, DateTime.utc(2026, 12, 1, 12, 20)), same(f));
  });

  group('istasyon ölçümüyle düzeltme', () {
    Future<WeatherSnapshot> base() => OpenMeteoService(client: mock(now, modelsOk: false)).fetch(p);
    MetarObs obs({double t = 13, double km = 8, int ageMin = 20, double elev = 550}) => MetarObs(
        icao: 'LTCN', raw: '', distanceKm: km, tempC: t, obsTime: now.subtract(Duration(minutes: ageMin)), elevationM: elev);

    test('yakın, taze ölçüm anlık sıcaklığı düzeltir, etkisi saatlerle azalır', () async {
      final s = ObsCorrection.apply((await base()).copyWith(metar: obs()), now);
      expect(s.temp, closeTo(13, 1e-9));
      expect(s.obsCorrection, closeTo(3, 1e-9));
      expect(s.obsStation, 'LTCN');
      final h13 = s.hourly.firstWhere((h) => h.time == DateTime(2026, 12, 1, 13)).temp - 10.13;
      final h18 = s.hourly.firstWhere((h) => h.time == DateTime(2026, 12, 1, 18)).temp - 10.18;
      final next = s.hourly.firstWhere((h) => h.time == DateTime(2026, 12, 2, 6)).temp - 10.06;
      expect(h13, greaterThan(h18));
      expect(h18, greaterThan(0));
      expect(next, closeTo(0, 1e-9));
      // bugünün en yükseği ölçülen sıcaklığı kapsar
      expect(s.daily.firstWhere((d) => d.date == DateTime(2026, 12, 1)).tMax, greaterThanOrEqualTo(13));
    });

    test('uzaklaştıkça düzeltme azalır (10 km tam, 25 km sıfır)', () async {
      final b = await base();
      expect(ObsCorrection.apply(b.copyWith(metar: obs(km: 17.5)), now).temp, closeTo(11.5, 1e-9)); // yarısı
      expect(ObsCorrection.apply(b.copyWith(metar: obs(km: 24.9)), now).temp, closeTo(10, .05));
    });

    test('yükseklik farkı hesaba katılır', () async {
      // istasyon 200 m aşağıda: 13° → burada 13 − 1,3 = 11,7°
      final s = ObsCorrection.apply((await base()).copyWith(metar: obs(elev: 350)), now);
      expect(s.temp, closeTo(11.7, 1e-9));
    });

    test('uzak, eski, yükseklik farkı büyük ya da şüpheli ölçüm kullanılmaz', () async {
      final b = await base();
      for (final m in [obs(km: 60), obs(ageMin: 150), obs(elev: 1200), obs(t: 25)]) {
        final s = ObsCorrection.apply(b.copyWith(metar: m), now);
        expect(s.temp, 10);
        expect(s.obsCorrection, isNull);
      }
    });
  });

  test('taze veri, kayıtlı açılış verisinin yerine her zaman geçebilir', () async {
    final cached = (await OpenMeteoService(client: mock(now, modelsOk: false)).fetch(p)).copyWith(fromCache: true, temp: 2);
    final fresh = await OpenMeteoService(client: mock(now, modelsOk: false)).fetch(p);
    final a = WeatherEngine.analyze(fresh);
    // eski kural: kayıtla kıyaslanınca 8° fark "ani sapma" sayılıp reddediliyordu
    expect(Validator.verify(fresh, a, prev: cached), isFalse);
    // yeni: kayıtlı veri kıyasa girmez
    expect(Validator.verify(fresh, a, prev: cached.fromCache ? null : cached), isTrue);
    expect(nearSamePlace(p, const GeoPoint2(37.62, 36.97)), isTrue);
    expect(nearSamePlace(p, const GeoPoint2(39.9, 41.27)), isFalse);
  });
}

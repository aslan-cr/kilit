import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/google_blend.dart';
import 'package:skynav/engine/obs_correction.dart';
import 'package:skynav/services/google_weather.dart';

/// Google Weather API biçiminde örnek yanıtlar (test verisi).
Map<String, dynamic> gHours(DateTime fromUtc, double temp, double pp) => {
      'forecastHours': [
        for (var i = 0; i < 24; i++)
          {
            'interval': {'startTime': fromUtc.add(Duration(hours: i)).toIso8601String(), 'endTime': fromUtc.add(Duration(hours: i + 1)).toIso8601String()},
            'temperature': {'degrees': temp, 'unit': 'CELSIUS'},
            'precipitation': {'probability': {'percent': pp, 'type': 'RAIN'}, 'qpf': {'quantity': 0, 'unit': 'MILLIMETERS'}},
            'weatherCondition': {'type': 'CLOUDY'},
          },
      ],
      'timeZone': {'id': 'Europe/Istanbul'},
    };

Map<String, dynamic> gDays(DateTime d0, double max, double min) => {
      'forecastDays': [
        for (var i = 0; i < 7; i++)
          {
            'displayDate': {'year': d0.add(Duration(days: i)).year, 'month': d0.add(Duration(days: i)).month, 'day': d0.add(Duration(days: i)).day},
            'maxTemperature': {'degrees': max, 'unit': 'CELSIUS'},
            'minTemperature': {'degrees': min, 'unit': 'CELSIUS'},
            'daytimeForecast': {'precipitation': {'probability': {'percent': 30, 'type': 'RAIN'}}},
            'nighttimeForecast': {'precipitation': {'probability': {'percent': 70, 'type': 'RAIN'}}},
          },
      ],
    };

WeatherSnapshot snap(DateTime now, {int models = 5}) => WeatherSnapshot(
      place: const GeoPoint2(37.58, 36.93), fetchedAt: now, blendModels: models,
      temp: 10, feelsLike: 9, humidity: 60, dewPoint: 3, pressure: 1015, windSpeed: 3, windDir: 200, windGust: 5,
      cloudCover: 40, cloudHigh: 10, precip: 0, snowfall: 0, visibilityM: 20000, cape: 0, uv: 1, weatherCode: 2, isDay: true,
      hourly: [
        for (var i = -5; i < 30; i++)
          HourPoint(time: DateTime(now.year, now.month, now.day, now.hour).add(Duration(hours: i)), temp: 10, precip: 0, snowfall: 0,
              windSpeed: 3, windDir: 200, cloud: 40, humidity: 60, dewPoint: 3, weatherCode: 2, precipProb: 20),
      ],
      daily: [
        for (var i = -3; i < 7; i++)
          DayPoint(date: DateTime(now.year, now.month, now.day).add(Duration(days: i)), tMax: 12, tMin: 4, precipSum: 0, snowSum: 0,
              windMax: 5, weatherCode: 2, precipProb: 10),
      ],
      modelTemp24h: const {'ecmwf_ifs025': 10},
    );

void main() {
  final now = DateTime(2026, 12, 2, 14, 20);
  final hourStartUtc = DateTime(2026, 12, 2, 14).toUtc();

  test('Google yanıtı ayrıştırılır (saatlik UTC, günlük yerel tarih, gece/gündüz ihtimalin büyüğü)', () {
    final h = GoogleForecast.parseHours(gHours(hourStartUtc, 13, 50));
    expect(h.length, 24);
    expect(h[DateTime.utc(hourStartUtc.year, hourStartUtc.month, hourStartUtc.day, hourStartUtc.hour)]!.temp, 13);
    final d = GoogleForecast.parseDays(gDays(DateTime(2026, 12, 2), 15, 6));
    expect(d['2026-12-02']!.max, 15);
    expect(d['2026-12-02']!.pp, 70);
    // bozuk/eksik alanlar atlanır, hata vermez
    expect(GoogleForecast.parseHours({'forecastHours': [{'interval': {}}, 5, null]}), isEmpty);
    expect(GoogleForecast.parseDays({'forecastDays': 'x'}), isEmpty);
    final g = GoogleForecast(hours: h, days: d);
    final back = GoogleForecast.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>);
    expect(back.hours.length, 24);
    expect(back.days['2026-12-02']!.min, 6);
  });

  test('6. kaynak olarak harmanlanır: saatlik, günlük, yağış ihtimali; anlık sıcaklık değişmez', () {
    final g = GoogleForecast(hours: GoogleForecast.parseHours(gHours(hourStartUtc, 13, 50)), days: GoogleForecast.parseDays(gDays(DateTime(2026, 12, 2), 15, 6)));
    final s = GoogleBlend.apply(snap(now), g, now);
    expect(s.googleUsed, isTrue);
    expect(s.temp, 10);
    final h = s.hourly.firstWhere((x) => x.time == DateTime(2026, 12, 2, 15));
    expect(h.temp, closeTo((1.0 * 10 + .3 * 13) / 1.3, 1e-9));
    expect(h.precipProb, 35); // (20 + 50) / 2
    // geçmiş saatlere dokunulmaz
    expect(s.hourly.firstWhere((x) => x.time == DateTime(2026, 12, 2, 10)).temp, 10);
    final today = s.daily.firstWhere((d) => d.date == DateTime(2026, 12, 2));
    expect(today.tMax, closeTo((12 + .3 * 15) / 1.3, 1e-9));
    expect(today.tMin, closeTo((4 + .3 * 6) / 1.3, 1e-9));
    expect(today.precipProb, 40); // (10 + 70) / 2
    expect(s.daily.firstWhere((d) => d.date == DateTime(2026, 11, 30)).tMax, 12); // geçmiş gün
    expect(s.modelTemp24h['google'], 13);
  });

  test('istasyon düzeltmesi Google harmanından sonra da çalışır, widget tabanı Google içermez', () {
    final g = GoogleForecast(hours: GoogleForecast.parseHours(gHours(hourStartUtc, 13, 50)), days: const {});
    final pre = snap(now).copyWith(metar: MetarObs(icao: 'LTCN', raw: '', distanceKm: 5, tempC: 12, obsTime: now.subtract(const Duration(minutes: 20)), elevationM: 500));
    final base = ObsCorrection.apply(pre.copyWith(), now);
    final full = ObsCorrection.apply(GoogleBlend.apply(pre, g, now), now).copyWith(widgetBase: base);
    expect(full.temp, base.temp); // anlık sıcaklık ikisinde aynı (ölçüm)
    expect(full.googleUsed, isTrue);
    expect(full.widgetBase!.googleUsed, isFalse);
    expect(full.widgetBase!.hourly.firstWhere((x) => x.time == DateTime(2026, 12, 2, 18)).temp,
        isNot(full.hourly.firstWhere((x) => x.time == DateTime(2026, 12, 2, 18)).temp));
  });

  test('anahtar yoksa kapalı: istek atılmaz', () async {
    var calls = 0;
    final gw = GoogleWeather(client: MockClient((_) async { calls++; return http.Response('{}', 200); }), key: '');
    expect(gw.available, isFalse);
    expect(await gw.forecast(const GeoPoint2(37.58, 36.93)), isNull);
    expect(calls, 0);
  });

  test('anahtar varsa 2 çağrı; koordinat ~1 km yuvarlanır; hata/kota aşımında sessizce boş', () async {
    final urls = <Uri>[];
    final gw = GoogleWeather(key: 'TEST', client: MockClient((r) async {
      urls.add(r.url);
      if (r.url.path.endsWith('hours:lookup')) return http.Response(jsonEncode(gHours(hourStartUtc, 13, 50)), 200);
      return http.Response(jsonEncode(gDays(DateTime(2026, 12, 2), 15, 6)), 200);
    }));
    final g = await gw.fetch(const GeoPoint2(37.58312, 36.93789));
    expect(urls.length, 2);
    expect(urls.every((u) => u.host == 'weather.googleapis.com' && u.queryParameters['location.latitude'] == '37.58' && u.queryParameters['location.longitude'] == '36.94'), isTrue);
    expect(g!.hours.length, 24);
    expect(g.days.length, 7);
    final busy = GoogleWeather(key: 'TEST', client: MockClient((_) async => http.Response('{"error":{"code":429}}', 429)));
    expect((await busy.fetch(const GeoPoint2(37.58, 36.93)))!.isEmpty, isTrue);
  });
}

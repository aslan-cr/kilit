import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/mascot_talk.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/ui/mascot.dart';
import 'package:skynav/ui/mascot_stroll.dart';

WeatherSnapshot snap(double t, {bool day = true, double gust = 3, List<NowPoint> nowcast = const [], double cloud = 50}) {
  final now = DateTime(2026, 11, 29, 14);
  return WeatherSnapshot(
    place: const GeoPoint2(37.585, 36.937, elevation: 568, name: 'Kahramanmaraş'), fetchedAt: now,
    temp: t, feelsLike: t - 2, humidity: 60, dewPoint: t - 6, pressure: 1015, windSpeed: 2, windDir: 0, windGust: gust,
    cloudCover: cloud, cloudHigh: 0, precip: 0, snowfall: 0, visibilityM: 20000, cape: 0, uv: 2, weatherCode: 2, isDay: day, nowcast: nowcast,
    hourly: [for (var i = -12; i < 48; i++) HourPoint(time: now.add(Duration(hours: i)), temp: t, precip: 0, snowfall: 0, windSpeed: 2, windDir: 0, cloud: cloud, humidity: 60, dewPoint: t - 6, weatherCode: 2)],
    daily: [for (var d = 0; d < 3; d++) DayPoint(date: DateTime(2026, 11, 29 + d), tMax: t + 3, tMin: t - 4, precipSum: d == 1 ? 4 : 0, snowSum: 0, windMax: 3, weatherCode: 2)],
  );
}

void main() {
  test('maskot hâli sıcaklığa göre', () {
    expect(mascotFor(-2), MascotKind.snow);
    expect(mascotFor(2.9), MascotKind.snow);
    expect(mascotFor(3), MascotKind.melting);
    expect(mascotFor(9.9), MascotKind.melting);
    expect(mascotFor(10), MascotKind.mud);
    expect(mascotFor(19.9), MascotKind.mud);
    expect(mascotFor(20), MascotKind.sun);
  });

  test('maskot adınla konuşur; ad yoksa hitapsız ve düzgün başlar', () {
    final now = DateTime(2026, 11, 29, 14);
    final s = snap(6);
    final a = WeatherEngine.analyze(s);
    final named = mascotLines(s, a, 'Ahmet', now, kind: 'melting');
    expect(named.any((l) => l.contains('Eriyorum Ahmet!')), isTrue);
    expect(named.any((l) => l.startsWith('Ahmet, yarın en yüksek 9°, en düşük 2°, yağış var')), isTrue);
    final plain = mascotLines(s, a, '', now, kind: 'melting');
    expect(plain.any((l) => l.contains('{n}')), isFalse);
    expect(plain.any((l) => l.startsWith('Yarın en yüksek')), isTrue);
    expect(plain.every((l) => !l.contains(' ,') && !l.contains('  ')), isTrue);
  });

  test('önce önemli olan: yağış geliyor, rüzgâr, gece gezegen', () {
    final now = DateTime(2026, 11, 29, 14);
    final rain = snap(12, nowcast: [for (var i = 0; i < 12; i++) NowPoint(now.add(Duration(minutes: 15 * i)), i >= 2 ? 1.2 : 0, 0)]);
    final l = mascotLines(rain, WeatherEngine.analyze(rain), 'Ahmet', now, kind: 'mud');
    expect(l.first, contains('yağmur başlıyor'));
    final windy = snap(15, gust: 16);
    expect(mascotLines(windy, WeatherEngine.analyze(windy), 'Ahmet', now, kind: 'mud').any((x) => x.contains('km hızla esiyor')), isTrue);
    final cold = snap(-9);
    expect(mascotLines(cold, WeatherEngine.analyze(cold), 'Ahmet', now, kind: 'snow').any((x) => x.contains('Sıkı giyin')), isTrue);
  });

  test('ön dağ sırtı: kart içinde ve yumuşak', () {
    for (var x = 0.0; x <= 400; x += 5) {
      final y = nearRidgeY(x, 400, 380);
      expect(y, inInclusiveRange(380 * .96 - 70 - .1, 380 * .96 + .1));
      expect((nearRidgeY(x + 1, 400, 380) - y).abs(), lessThan(3)); // 1 px'te 3 px'ten fazla sıçrama yok
    }
  });
}

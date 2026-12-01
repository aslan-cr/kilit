import 'dart:math' as math;
import '../data/models.dart';
import 'formulas.dart';

/// Yakın istasyon ölçümüyle (METAR) anlık sıcaklık düzeltmesi.
///
/// Modeller "şimdi"yi de tahmin eder; yakındaki gerçek ölçüm daha güvenilirdir. Ölçüm, istasyonla tahmin
/// noktası arasındaki yükseklik farkı için standart düşüş oranıyla (6,5 °C/km) taşınır; aradaki fark
/// anlık sıcaklığa uygulanır ve sonraki saatlere giderek azalarak (yarı ömür ~3 sa, 12 saatte biter) yayılır.
/// İstasyon 10 km içindeyse tam, 10–25 km arasında uzaklıkla azalarak uygulanır (uzak istasyonun
/// yerel koşulları farklı olabilir). Koşullar sağlanmazsa (uzak, eski, yükseklik farkı büyük, şüpheli sapma)
/// veri olduğu gibi bırakılır.
class ObsCorrection {
  static const fullKm = 10.0, maxKm = 25.0, maxAge = Duration(minutes: 90), maxElevDiff = 300.0, maxDelta = 7.0;

  static WeatherSnapshot apply(WeatherSnapshot s, DateTime now) {
    final m = s.metar;
    if (m == null || m.tempC == null || s.fromCache) return s;
    if (m.distanceKm > maxKm) return s;
    if (m.obsTime == null || now.difference(m.obsTime!) > maxAge || m.obsTime!.isAfter(now.add(const Duration(minutes: 10)))) return s;
    final here = s.gridElevation ?? s.place.elevation;
    if (here == null || m.elevationM == null || (m.elevationM! - here).abs() > maxElevDiff) return s;
    final obsHere = m.tempC! + (m.elevationM! - here) * .0065;
    final raw = obsHere - s.temp;
    if (!raw.isFinite || raw.abs() > maxDelta) return s;
    final d = raw * ((maxKm - m.distanceKm) / (maxKm - fullKm)).clamp(0.0, 1.0);
    // fark küçük: "uyumlu" yalnızca ölçüm gerçekten yakın değerdeyse söylenir (uzak istasyonda iddia yok)
    if (d.abs() < .3) return raw.abs() < .5 ? s.copyWith(obsCorrection: 0, obsStation: m.icao) : s;
    // ölçüm anından ileriye doğru azalan düzeltme
    double w(DateTime t) {
      final hrs = t.difference(m.obsTime!).inMinutes / 60;
      if (hrs < -1 || hrs > 12) return 0;
      return math.pow(.5, math.max(0, hrs) / 3).toDouble() * (1 - math.max(0, hrs) / 12);
    }
    final hourly = [
      for (final h in s.hourly)
        if (w(h.time) > 0 && !h.time.isBefore(now.subtract(const Duration(minutes: 59))))
          h.withTemp(h.temp + d * w(h.time), dew: math.min(h.dewPoint, h.temp + d * w(h.time)))
        else
          h,
    ];
    final t = s.temp + d;
    // bugünün en yüksek/en düşüğü ölçülen sıcaklığı kapsamalı
    final daily = [
      for (final x in s.daily)
        x.date.year == now.year && x.date.month == now.month && x.date.day == now.day ? x.withTemps(math.max(x.tMax, t), math.min(x.tMin, t)) : x,
    ];
    return s.copyWith(daily: daily,
      temp: t, feelsLike: s.feelsLike + d,
      dewPoint: math.min(s.dewPoint, t), wetBulb: wetBulbC(t, s.humidity),
      hourly: hourly, obsCorrection: d, obsStation: m.icao,
    );
  }
}

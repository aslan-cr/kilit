import 'dart:math' as math;
import '../data/models.dart';
import '../services/google_weather.dart';

/// Google Weather tahminini SkyNav'ın 5 modelli ortalamasına 6. kaynak olarak katar.
///
/// * Saatlik sıcaklık (şimdiden itibaren, Google'ın verdiği saatler) ve günlük en yüksek/en düşük:
///   ağırlıklı ortalama; Google'ın payı [weight] (5 modelin toplam ağırlığı 1 iken ≈ %23).
/// * Yağış ihtimali: iki kaynağın ortalaması (biri yoksa diğeri).
/// * Anlık sıcaklık değişmez (modeller + yakın istasyon ölçümü); bugünün aralığı onu kapsamaya devam eder.
class GoogleBlend {
  static const weight = .30;

  static WeatherSnapshot apply(WeatherSnapshot s, GoogleForecast g, DateTime now) {
    if (g.isEmpty) return s;
    final base = s.blendModels >= 2 ? 1.0 : .30;
    double mix(double a, double b) => (base * a + weight * b) / (base + weight);
    double pp(double a, double? b) => b == null ? a : a.isFinite ? (a + b) / 2 : b;
    var used = 0;
    final from = now.subtract(const Duration(minutes: 59));
    final g24 = <double>[];
    final hourly = <HourPoint>[];
    for (final h in s.hourly) {
      final u = h.time.toUtc();
      final gh = h.time.isBefore(from) ? null : g.hours[DateTime.utc(u.year, u.month, u.day, u.hour)];
      if (gh == null) { hourly.add(h); continue; }
      used++;
      g24.add(gh.temp);
      final t = mix(h.temp, gh.temp);
      hourly.add(h.withTemp(t, dew: math.min(h.dewPoint, t), prob: pp(h.precipProb, gh.pp)));
    }
    String two(int v) => v.toString().padLeft(2, '0');
    final today = DateTime(now.year, now.month, now.day);
    final daily = <DayPoint>[];
    for (final d in s.daily) {
      final gd = DateTime(d.date.year, d.date.month, d.date.day).isBefore(today) ? null : g.days['${d.date.year}-${two(d.date.month)}-${two(d.date.day)}'];
      if (gd == null) { daily.add(d); continue; }
      used++;
      var mx = mix(d.tMax, gd.max), mn = mix(d.tMin, gd.min);
      final isToday = d.date.year == now.year && d.date.month == now.month && d.date.day == now.day;
      if (isToday) { mx = math.max(mx, s.temp); mn = math.min(mn, s.temp); }
      daily.add(d.withTemps(math.max(mx, mn), math.min(mx, mn), prob: pp(d.precipProb, gd.pp)));
    }
    if (used == 0) return s;
    return s.copyWith(
      hourly: hourly, daily: daily, googleUsed: true,
      modelTemp24h: {...s.modelTemp24h, if (g24.isNotEmpty) 'google': g24.reduce((a, b) => a + b) / g24.length},
    );
  }
}

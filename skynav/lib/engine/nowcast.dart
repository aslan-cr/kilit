import '../data/models.dart';

/// Önümüzdeki ~2 saatin yağış özeti (15 dakikalık tahminden).
///
/// Gerçek 15 dakikalık tahmin yalnızca Orta Avrupa ve Kuzey Amerika'da var; başka yerlerde (Türkiye dahil)
/// Open-Meteo saatlik tahmini dörde böler. O zaman "~25 dk sonra" gibi dakika iddiası yanlış hassasiyet olur:
/// [coarse] ise başlıklar "1 saat içinde" / "1–2 saat içinde" der.
class Nowcast {
  final bool wetNow, any, snow, coarse;
  final int? startsIn, endsIn; // dakika (5'e yuvarlı)
  final String headline;
  const Nowcast({required this.wetNow, required this.any, required this.snow, this.coarse = false, this.startsIn, this.endsIn, required this.headline});

  /// 15 dakikada ≥ 0,05 mm (≈ 0,2 mm/saat) yağış sayılır.
  static const wet = .05;

  /// Saatlik yoğunluk (mm/sa) → gündelik sözcük.
  static String intensity(double mmPer15) {
    final r = mmPer15 * 4;
    return r < 2.5 ? 'hafif' : r < 7.6 ? 'orta' : 'kuvvetli';
  }

  static int _round5(int m) => ((m + 2) ~/ 5) * 5;

  /// Başlama/dinme zamanı için gündelik ifade: "birazdan", "25 dakika sonra", "1 saat içinde", "1–2 saat içinde".
  static String when(int m, {required bool coarse}) {
    if (coarse) return m <= 60 ? '1 saat içinde' : '1–2 saat içinde';
    return m <= 5 ? 'birazdan' : '$m dakika sonra';
  }

  /// Bu noktada gerçek (modelin kendi) 15 dakikalık tahmini var mı: ICON-D2 (Orta Avrupa) ve HRRR (ABD) alanları.
  static bool native15(double lat, double lon) =>
      (lat >= 44 && lat <= 56 && lon >= -2 && lon <= 18) || (lat >= 24 && lat <= 50 && lon >= -125 && lon <= -67);

  /// Seride saat içi değişim var mı (saatlik tahmin dörde bölündüyse her saatin dilimleri eşittir).
  /// [starts]: dilim başlangıçları, [mm]: o dilimin yağışı.
  static bool subHourly(List<DateTime> starts, List<double> mm) {
    final groups = <DateTime, (double, double)>{};
    for (var i = 0; i < starts.length && i < mm.length; i++) {
      final t = starts[i];
      final k = DateTime(t.year, t.month, t.day, t.hour);
      final g = groups[k];
      groups[k] = g == null ? (mm[i], mm[i]) : (mm[i] < g.$1 ? mm[i] : g.$1, mm[i] > g.$2 ? mm[i] : g.$2);
    }
    return groups.values.any((g) => g.$2 - g.$1 > .011);
  }

  static Nowcast of(List<NowPoint> pts, DateTime now, {Duration window = const Duration(hours: 2)}) {
    final w = pts.where((p) => p.time.add(const Duration(minutes: 15)).isAfter(now) && p.time.isBefore(now.add(window))).toList();
    if (w.isEmpty) return const Nowcast(wetNow: false, any: false, snow: false, headline: 'Kısa vadeli yağış verisi yok');
    final coarse = w.any((p) => p.coarse);
    final wetNow = w.first.precip >= wet;
    final any = w.any((p) => p.precip >= wet);
    final snow = w.where((p) => p.precip >= wet).any((p) => p.snowfall > 0);
    final noun = snow ? 'Kar' : 'Yağmur';
    int mins(DateTime t) => _round5(t.difference(now).inMinutes.clamp(0, 600));
    if (!any) return Nowcast(wetNow: false, any: false, snow: false, coarse: coarse, headline: 'Önümüzdeki 2 saatte yağış yok');
    if (wetNow) {
      final dry = w.skip(1).where((p) => p.precip < wet);
      if (dry.isEmpty) {
        final peak = w.map((p) => p.precip).reduce((a, b) => a > b ? a : b);
        return Nowcast(wetNow: true, any: true, snow: snow, coarse: coarse, headline: '$noun 2 saat boyunca sürüyor (${intensity(peak)})');
      }
      final m = mins(dry.first.time);
      return Nowcast(wetNow: true, any: true, snow: snow, coarse: coarse, endsIn: m,
          headline: coarse ? '$noun ${when(m, coarse: true)} dinebilir' : m <= 5 ? '$noun birazdan diniyor' : '$noun ~$m dk sonra diniyor');
    }
    final first = w.firstWhere((p) => p.precip >= wet);
    final m = mins(first.time);
    return Nowcast(wetNow: false, any: true, snow: snow, coarse: coarse, startsIn: m,
        headline: coarse
            ? '$noun ${when(m, coarse: true)} başlayabilir (${intensity(first.precip)})'
            : m <= 5 ? '$noun birazdan başlıyor' : '$noun ~$m dk sonra başlıyor (${intensity(first.precip)})');
  }
}

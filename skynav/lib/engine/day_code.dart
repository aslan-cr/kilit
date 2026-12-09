// Günün "genel" hava kodu: 7 günlük listedeki ikon. Saf Dart.
//
// Open-Meteo'nun günlük weather_code değeri günün EN KÖTÜ saatidir: gece tek saatlik çisenti ya da
// modelin bir saatlik gök gürültüsü işareti bütün günü "yağmurlu/fırtınalı" gösterir. Diğer hava
// uygulamaları günün baskın durumunu gösterir; burada da saatlik veriden aynısı yapılır.

/// Bir saatin özeti (yerel saat, WMO kodu, yağış mm, kar cm, bulut %, yağış ihtimali %; yoksa NaN).
typedef HourWx = ({int hour, int code, double precip, double snow, double cloud, double prob});

/// Yağışın "anlamlı" sayıldığı günlük toplamlar.
const dayWetMm = 1.0, dayWetSnowCm = .5, dayLightMm = .3;

/// Saatlik listeden günün genel WMO kodu. Veri yetersizse (< 12 saat) [fallback].
///
///  * Anlamlı yağış (≥ 1 mm, ≥ 0,5 cm kar ya da ≥ 0,3 mm ve ihtimal ≥ %60) ve ihtimal ≥ %35 →
///    baskın yağış türü (yağış miktarıyla ağırlıklı). Gök gürültüsü en az 2 saat ya da tek saatte günün
///    yağışının ≥ %30'u (≥ 1 mm) ise gök gürültülü; donan yağmur payı ≥ %25 ise donan yağmur; kar payı ≥ %35 ise kar;
///    kar + karla karışık payı ≥ %35 ise karla karışık (68/69).
///  * Değilse gündüz (07–19) en az 4 saat sis → sis.
///  * Değilse gündüz ortalama bulutluluk → açık (0) / az bulutlu (1) / parçalı (2) / kapalı (3).
int representativeDayCode(List<HourWx> hs, int fallback) {
  if (hs.length < 12) return fallback;
  var totalP = 0.0, totalS = 0.0, probMax = double.nan;
  for (final h in hs) {
    if (h.precip.isFinite && h.precip > 0) totalP += h.precip;
    if (h.snow.isFinite && h.snow > 0) totalS += h.snow;
    if (h.prob.isFinite && !(probMax >= h.prob)) probMax = h.prob;
  }
  final probOk = !probMax.isFinite || probMax >= 35;
  final wet = probOk && (totalP >= dayWetMm || totalS >= dayWetSnowCm || (totalP >= dayLightMm && probMax.isFinite && probMax >= 60));

  if (wet) {
    final weight = <_Fam, double>{};
    final codeW = <int, double>{};
    var thunderHours = 0;
    for (final h in hs) {
      final f = _family(h.code);
      if (f == null) continue;
      // yalnızca kodu olan ama yağışı ölçülmeyen saatler de az da olsa sayılır
      final w = (h.precip.isFinite && h.precip > 0 ? h.precip : 0) + .05;
      weight[f] = (weight[f] ?? 0) + w;
      codeW[h.code] = (codeW[h.code] ?? 0) + w;
      if (f == _Fam.thunder) thunderHours++;
    }
    final total = weight.values.fold<double>(0, (a, b) => a + b);
    if (total > 0) {
      double share(Set<_Fam> fs) => fs.fold<double>(0, (a, f) => a + (weight[f] ?? 0)) / total;
      final _Fam pick;
      // gök gürültüsü: en az 2 saat ya da tek saat ama günün yağışının ≥ %30'u ve ≥ 1 mm (modelin tek saatlik işareti yetmez)
      final tsMm = (weight[_Fam.thunder] ?? 0) - .05 * thunderHours;
      if (thunderHours >= 2 || (tsMm >= 1.0 && tsMm >= .3 * totalP)) {
        pick = _Fam.thunder;
      } else if (share({_Fam.freezing}) >= .25) {
        pick = _Fam.freezing;
      } else if (share({_Fam.snow}) >= .35) {
        pick = _Fam.snow;
      } else if (share({_Fam.snow, _Fam.mixed}) >= .35) {
        pick = _Fam.mixed;
      } else {
        pick = (weight.entries.where((e) => e.key != _Fam.thunder).toList()..sort((a, b) => b.value.compareTo(a.value)))
                .firstOrNull?.key ??
            _Fam.thunder;
      }
      // seçilen türün içinde en ağırlıklı kod (şiddet bilgisi korunur)
      final inFam = codeW.entries.where((e) => _family(e.key) == pick).toList()..sort((a, b) => b.value.compareTo(a.value));
      if (inFam.isNotEmpty) return inFam.first.key;
    }
    // kod yok ama yağış var: miktardan
    if (totalS >= dayWetSnowCm) return totalS >= 7 ? 75 : totalS >= 2 ? 73 : 71;
    return totalP >= 10 ? 65 : totalP >= 3 ? 63 : 61;
  }

  final day = hs.where((h) => h.hour >= 7 && h.hour <= 19).toList();
  final part = day.length >= 6 ? day : hs;
  final fog = part.where((h) => h.code == 45 || h.code == 48).toList();
  if (fog.length >= 4) return fog.where((h) => h.code == 48).length * 2 > fog.length ? 48 : 45;

  final clouds = [for (final h in part) if (h.cloud.isFinite) h.cloud];
  if (clouds.isEmpty) {
    // bulut verisi yoksa kodlardan (yağış kodları zaten elendi)
    final c = [for (final h in part) h.code.clamp(0, 3)];
    final m = c.fold<int>(0, (a, b) => a + b) / c.length;
    return m < .5 ? 0 : m < 1.5 ? 1 : m < 2.5 ? 2 : 3;
  }
  final mean = clouds.reduce((a, b) => a + b) / clouds.length;
  return mean < 20 ? 0 : mean < 45 ? 1 : mean < 75 ? 2 : 3;
}

/// Yerel saat dizisinden ("2026-12-04T13:00") güne göre gruplanmış saatler.
Map<String, List<HourWx>> hoursByDay(List<String> times,
    {required List<double?> code, required List<double?> precip, List<double?> snow = const [], List<double?> cloud = const [], List<double> prob = const []}) {
  double v(List<num?> l, int i) => i < l.length && l[i] != null ? l[i]!.toDouble() : double.nan;
  final out = <String, List<HourWx>>{};
  for (var i = 0; i < times.length; i++) {
    final t = times[i];
    final c = v(code, i);
    if (t.length < 13 || !c.isFinite) continue;
    (out[t.substring(0, 10)] ??= []).add((
      hour: int.tryParse(t.substring(11, 13)) ?? 12,
      code: c.round(),
      precip: v(precip, i),
      snow: v(snow, i),
      cloud: v(cloud, i),
      prob: v(prob, i),
    ));
  }
  return out;
}

enum _Fam { drizzle, rain, freezing, mixed, snow, thunder }

_Fam? _family(int c) {
  if (c >= 51 && c <= 55) return _Fam.drizzle;
  if (c == 56 || c == 57 || c == 66 || c == 67) return _Fam.freezing;
  if (c == 68 || c == 69) return _Fam.mixed;
  if ((c >= 61 && c <= 65) || (c >= 80 && c <= 82)) return _Fam.rain;
  if ((c >= 71 && c <= 77) || c == 85 || c == 86) return _Fam.snow;
  if (c >= 95 && c <= 99) return _Fam.thunder;
  return null;
}

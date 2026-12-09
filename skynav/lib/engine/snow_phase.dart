// Kar mı yağmur mu, ne kadar? Yerin GERÇEK yüksekliğinde, saat saat. Saf Dart.
//
// Neden gerekli: Open-Meteo'da her modelin karı kendi ızgara karesinin (10–25 km) ortalama yüksekliğinde hesaplanır
// ve sabit 0,7 cm/mm ile santime çevrilir. Kahramanmaraş gibi dağ eteğindeki yerlerde kare şehirden yüzlerce metre
// yüksek ya da alçak olabilir: dağda kar yağarken şehirde de kar (ya da tersi) gösterilir. Sıcaklık ise yerin gerçek
// yüksekliğine indirgenmiş gelir. Burada:
//  * kar payı: bu indirgenmiş ortak sıcaklık ve nem (Jennings vd. 2018, Nature Communications 9:1148; Kuzey
//    Yarımküre'de 17,8 milyon yağış gözlemi) ile modellerin kendi kar/yağmur ayrımının birleşimi. Birleşimin
//    katsayıları Türkiye havalimanlarının geçmiş kışlardaki METAR gözlemleriyle uyduruldu ve denetlendi
//    (bkz. docs/SKYNAV_DEVAM.md, 3.10.0);
//  * kar/su oranı sıcaklığa bağlı: ıslak kar ~7:1 (Open-Meteo'nun sabit değeri), soğuk kuru kar ~15:1.
import 'dart:math' as math;

class SnowPhase {
  SnowPhase._();

  /// Open-Meteo'nun kar (cm) / yağış (mm) sabiti: modellerin kendi kar payını geri hesaplamak için.
  static const omCmPerMm = .7;

  /// Kar payı modeli: p = 1 / (1 + e^-(b0 + bT·T + bRH·RH + bR·logit(r))), r = modellerin kar payı.
  static const _withModel = [7.06, -1.04, -.071, .42];

  /// Modellerin kar payı yoksa yalnızca sıcaklık ve nem (Jennings 2018 katsayıları).
  static const _surface = [10.04, -1.41, -.09];

  /// "Kar" ve "yağmur" sayılan kar payı sınırları; arası karla karışık.
  static const snowFrom = .65, rainBelow = .30;

  static double _sig(double z) => 1 / (1 + math.exp(-z.clamp(-40.0, 40.0)));
  static double _logit(double p) {
    final q = p.clamp(.02, .98);
    return math.log(q / (1 - q));
  }

  /// Jennings vd. 2018: yalnızca sıcaklık (°C) ve bağıl nemle (%) kar olasılığı (0–1).
  static double jennings(double t, double rh) => _sig(_surface[0] + _surface[1] * t + _surface[2] * rh.clamp(0, 100));

  /// Bir saatin kar payı (0–1): [t] ve [rh] yerin yüksekliğinde (ortak tahmin), [modelRatio] modellerin
  /// (ağırlıklı) kar suyu / toplam yağış oranı; modellerde yağış yoksa null.
  static double fraction(double t, double rh, {double? modelRatio}) {
    if (!t.isFinite) return modelRatio ?? 0;
    final h = rh.isFinite ? rh.clamp(0.0, 100.0) : 90.0;
    if (modelRatio == null || !modelRatio.isFinite) return jennings(t, h);
    final b = _withModel;
    return _sig(b[0] + b[1] * t + b[2] * h + b[3] * _logit(modelRatio));
  }

  /// 1 mm suyun kaç cm kar ettiği (sıcaklığa bağlı; ıslak kar az, kuru kar çok kabarır).
  static double cmPerMm(double t) {
    if (!t.isFinite) return omCmPerMm;
    const pts = [(1.0, .7), (0.0, .85), (-2.0, 1.0), (-5.0, 1.2), (-10.0, 1.5)];
    if (t >= pts.first.$1) return pts.first.$2;
    for (var i = 1; i < pts.length; i++) {
      final (t1, v1) = pts[i];
      if (t >= t1) {
        final (t0, v0) = pts[i - 1];
        return v1 + (v0 - v1) * (t - t1) / (t0 - t1);
      }
    }
    return pts.last.$2;
  }

  /// Yağışın kar olarak düşen kısmı (cm). Kar payı "yağmur" sınırının altındaysa 0: ikon yağmur derken saatte
  /// "0,1 cm kar" yazmasın (karışık ya da kar saatlerinde kar suyu × sıcaklığa bağlı oran).
  static double snowCm(double precip, double frac, double t) =>
      precip > 0 && frac > rainBelow ? precip * frac * cmPerMm(t) : 0;

  /// Kar çizgisi (m): yağışın yarısının kar düştüğü yükseklik, yerin [t]/[rh] değerinden standart sıcaklık
  /// azalmasıyla (6,5 °C/km). [elev] yerin yüksekliği.
  static double snowLevel(double t, double rh, double elev) {
    final s = _surface;
    final t50 = -(s[0] + s[2] * rh.clamp(0, 100)) / s[1];
    return elev + (t - t50) / .0065;
  }

  /// Saatin WMO kodu: [base] modelin kodu (gök gürültüsü, sağanak, donan yağmur bilgisi için), [precip] mm,
  /// [snow] cm, [frac] kar payı, [cloud] %.
  static int hourCode({required int base, required double precip, required double snow, required double frac, required double cloud}) {
    final wetCode = (base >= 51 && base <= 69) || (base >= 71 && base <= 86) || base >= 95;
    if (!(precip >= .1)) {
      if (!wetCode) return base;
      // modelin yağış kodu var ama ortak tahminde yağış yok denecek kadar az: bulut kodu
      return !cloud.isFinite ? 3 : cloud < 20 ? 0 : cloud < 45 ? 1 : cloud < 75 ? 2 : 3;
    }
    if (base >= 95) return base;
    final freezing = base == 56 || base == 57 || base == 66 || base == 67;
    if (freezing && frac < .5) return base;
    final shower = base >= 80 && base <= 86;
    if (frac >= snowFrom) {
      if (shower) return snow >= 1.5 ? 86 : 85;
      return snow < 1 ? 71 : snow < 2.5 ? 73 : 75;
    }
    if (frac > rainBelow) return precip < 2 ? 68 : 69;
    if ((base >= 51 && base <= 55) || (base >= 61 && base <= 65) || (base >= 80 && base <= 82)) return base;
    if (shower) return precip < 2.5 ? 80 : precip < 7.6 ? 81 : 82;
    return precip < 2.5 ? 61 : precip < 7.6 ? 63 : 65;
  }
}

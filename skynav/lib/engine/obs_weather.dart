// Yakın istasyonun (METAR) "şu an" hava gözlemi: ham rapordan yağış türü/şiddeti, gök gürültüsü, sis,
// bulut ve görüş okunur; modelin "şu an"ına uygulanır. Saf Dart.
//
// Modeller şu anki bulutu ve yağışı da tahmin eder; havalimanı gözlemcisi/sensörü ise o an gerçekte
// ne olduğunu raporlar. Gözlem yakın (≤ 15 km) ve tazeyse (≤ 75 dk) şimdiki duruma o yazılır:
//  * yağış varsa şimdiki yağış en az gözlenen şiddet kadar olur; yağış türü (kar/yağmur/karla karışık/
//    mercimek karı) ve sis yalnızca istasyonla yükseklik farkı ≤ 150 m ise gözlemden alınır,
//  * istasyon çok yakın (≤ 10 km), gözlem çok taze (≤ 40 dk) ve yağış YOKSA modelin hafif "şu an yağıyor"u silinir,
//  * bulut %70'e kadar gözlemle harmanlanır, görüş gözlemle değiştirilir.
// Sonraki saatlere dokunulmaz (onlar tahmin).
import 'dart:math' as math;

import '../data/models.dart';

class ObsWeather {
  static const fullKm = 10.0, maxKm = 15.0, maxAge = Duration(minutes: 75), kindElevDiff = 150.0;

  static final _wxRe = RegExp(r'^(-|\+|VC)?(MI|PR|BC|DR|BL|SH|TS|FZ)?((?:DZ|RA|SN|SG|IC|PL|GR|GS|UP|BR|FG|FU|VA|DU|SA|HZ|PY|PO|SQ|FC|SS|DS)*)$');
  static final _cloudRe = RegExp(r'^(FEW|SCT|BKN|OVC)(\d{3}|///)(CB|TCU|///)?$');
  static final _vvRe = RegExp(r'^VV(\d{3}|///)$');
  static final _visRe = RegExp(r'^(\d{4})(NDV|N|NE|E|SE|S|SW|W|NW)?$');
  static final _smRe = RegExp(r'^([MP])?(?:(\d{1,2})|(\d)/(\d{1,2}))SM$');
  static final _timeRe = RegExp(r'^\d{6}Z$');
  static final _fmRe = RegExp(r'^FM\d{4,6}$');
  static const _stop = {'RMK', 'TEMPO', 'BECMG', 'NOSIG', 'INTER', 'PROB30', 'PROB40'};
  static const _precipCodes = {'DZ', 'RA', 'SN', 'SG', 'IC', 'PL', 'GR', 'GS', 'UP'};
  static const _mileM = 1609.34;

  /// Ham METAR metninden gözlem; okunamazsa null.
  static ObsWx? parse(String raw) {
    final toks = raw.trim().replaceAll('=', ' ').split(RegExp(r'\s+'));
    final ti = toks.indexWhere(_timeRe.hasMatch);
    if (ti < 0) return null;
    var precip = false, showers = false, freezing = false, thunder = false, thunderNear = false, showersNear = false;
    var fog = false, fogPatches = false, mist = false, blowing = false, wxMissing = false;
    var hasRa = false, hasDz = false, hasSn = false, hasPl = false, hasGs = false;
    var inten = -2, cavok = false, clearLow = false, skyClear = false, convective = false;
    double? cloud, vis;
    String? prev;
    for (final t in toks.skip(ti + 1)) {
      if (_stop.contains(t) || _fmRe.hasMatch(t)) break;
      final last = prev;
      prev = t;
      if (t.length > 2 && t.startsWith('RE') && _wxRe.hasMatch(t.substring(2))) continue; // yakın geçmiş, şu an değil
      if (t == '//') {
        wxMissing = true;
      } else if (t == 'CAVOK') {
        cavok = true;
        clearLow = true;
        vis ??= 10000;
      } else if (t == 'SKC') {
        skyClear = true;
        clearLow = true;
      } else if (t == 'NSC' || t == 'NCD' || t == 'CLR') {
        clearLow = true;
      } else if (_cloudRe.firstMatch(t) case final m?) {
        final pct = switch (m.group(1)) { 'FEW' => 19.0, 'SCT' => 44.0, 'BKN' => 75.0, _ => 100.0 };
        cloud = math.max(cloud ?? 0, pct);
        if (m.group(3) == 'CB' || m.group(3) == 'TCU') convective = true;
      } else if (_vvRe.hasMatch(t)) {
        cloud = 100; // gök görünmüyor (sis ya da yoğun kar içinde)
      } else if (_visRe.firstMatch(t) case final m? when vis == null) {
        final v = double.parse(m.group(1)!);
        vis = v >= 9999 ? 10000 : v;
      } else if (_smRe.firstMatch(t) case final m? when vis == null) {
        var mi = m.group(2) != null ? double.parse(m.group(2)!) : double.parse(m.group(3)!) / double.parse(m.group(4)!);
        if (m.group(2) == null && last != null && RegExp(r'^\d$').hasMatch(last)) mi += double.parse(last); // "1 1/2SM"
        vis = m.group(1) == 'P' ? math.max(mi * _mileM, 10000) : mi * _mileM;
      } else if (_wxRe.firstMatch(t) case final m?) {
        final i = m.group(1), d = m.group(2), ph = m.group(3) ?? '';
        if (ph.isEmpty && d != 'TS' && !(i == 'VC' && d != null)) continue;
        final codes = [for (var k = 0; k + 2 <= ph.length; k += 2) ph.substring(k, k + 2)];
        if (i == 'VC') {
          if (d == 'SH') showersNear = true;
          if (d == 'TS') thunderNear = true;
          continue;
        }
        if (d == 'TS') thunder = true;
        if (d == 'BL' || d == 'DR') {
          if (d == 'BL' && codes.contains('SN')) blowing = true; // savrulan kar yağış değildir
          continue;
        }
        if (codes.contains('FG')) {
          if (d == 'MI' || d == 'BC' || d == 'PR') {
            fogPatches = true;
          } else {
            fog = true;
          }
        }
        if (codes.contains('BR')) mist = true;
        if (codes.any(_precipCodes.contains)) {
          precip = true;
          // buz kristali / kar taneleri işaretsiz de olsa hafiftir
          final tiny = codes.where(_precipCodes.contains).every((c) => c == 'IC' || c == 'SG');
          inten = math.max(inten, i == '-' || (i == null && tiny) ? -1 : i == '+' ? 1 : 0);
          if (d == 'SH') showers = true;
          if (d == 'FZ') freezing = true;
          if (codes.contains('RA') || codes.contains('GR')) hasRa = true;
          if (codes.contains('DZ')) hasDz = true;
          if (codes.contains('SN') || codes.contains('SG') || codes.contains('IC')) hasSn = true;
          if (codes.contains('PL')) hasPl = true;
          if (codes.contains('GS')) hasGs = true;
        }
      }
    }
    if (skyClear) cloud = 0;

    PrecipKind? kind;
    if (precip) {
      if (freezing || hasPl || (hasSn && (hasRa || hasDz))) {
        kind = PrecipKind.sleet;
      } else if (hasGs && !hasRa) {
        kind = PrecipKind.lentilSnow;
      } else if (hasSn) {
        kind = PrecipKind.snow;
      } else if (hasRa || hasDz) {
        kind = PrecipKind.rain;
      } // yalnızca UP: türü bilinmiyor (null)
    }
    final drizzle = precip && hasDz && !hasRa && !hasSn;

    // Türkçe kısa özet
    final parts = <String>[];
    if (precip) {
      final adj = inten < 0 ? 'hafif ' : inten > 0 ? 'kuvvetli ' : '';
      final noun = switch (kind) {
        PrecipKind.snow => showers ? 'kar sağanağı' : 'kar',
        PrecipKind.sleet => freezing ? (drizzle ? 'donan çisenti' : 'donan yağmur') : 'karla karışık yağmur',
        PrecipKind.lentilSnow => 'mercimek karı',
        PrecipKind.rain => drizzle ? 'çisenti' : showers ? 'sağanak yağmur' : 'yağmur',
        _ => 'yağış',
      };
      parts.add(thunder ? 'gök gürültülü $adj$noun' : '$adj$noun');
    } else if (thunder) {
      parts.add('gök gürültüsü');
    }
    if (fog) {
      parts.add('sis');
    } else if (fogPatches) {
      parts.add('yer yer sis');
    } else if (mist) {
      parts.add('pus');
    }
    if (blowing) parts.add('savrulan kar');
    if (!precip && !thunder && thunderNear) parts.add('çevrede gök gürültüsü');
    if (!precip && showersNear) parts.add('çevrede sağanak');
    if (!precip && !fog) {
      final c = cloud;
      if (c != null) {
        parts.add(c <= 0 ? 'açık' : c < 30 ? 'az bulutlu' : c < 60 ? 'parçalı bulutlu' : c < 90 ? 'çok bulutlu' : 'kapalı');
      } else if (cavok) {
        parts.add('açık, görüş 10 km+');
      } else if (clearLow) {
        parts.add('alçak bulut yok');
      }
    }
    return ObsWx(
      precip: precip, kind: kind, intensity: precip ? inten.clamp(-1, 1) : 0, drizzle: drizzle, showers: showers, freezing: freezing,
      thunder: thunder, thunderNear: thunderNear, showersNear: showersNear, fog: fog, fogPatches: fogPatches, blowingSnow: blowing,
      wxMissing: wxMissing, cloudPct: cloud, clearLow: clearLow, convective: convective, visibilityM: vis, summary: parts.join(', '),
    );
  }

  /// Gözlenen yağışın saatlik karşılığı (mm/sa): hafif/orta/kuvvetli, çisenti daha az.
  static double rateMmH(ObsWx o) {
    final r = o.intensity < 0 ? .6 : o.intensity > 0 ? 6.0 : 2.0;
    return o.drizzle ? r * .4 : r;
  }

  /// Gözlemi snapshot'ın "şu an"ına uygular (koşullar sağlanmazsa değiştirmeden döner).
  static WeatherSnapshot apply(WeatherSnapshot s, DateTime now) {
    final m = s.metar;
    if (m == null || m.raw.isEmpty || s.fromCache) return s;
    if (!(m.distanceKm <= maxKm)) return s;
    final t = m.obsTime;
    if (t == null || now.difference(t) > maxAge || t.isAfter(now.add(const Duration(minutes: 10)))) return s;
    final o0 = parse(m.raw);
    if (o0 == null) return s;
    final ageMin = now.difference(t).inMinutes;
    final here = s.gridElevation ?? s.place.elevation;
    final sameLevel = here != null && m.elevationM != null && (here - m.elevationM!).abs() <= kindElevDiff;
    // farklı yükseklikte yağış türü ve sis değişebilir (aşağıda yağmur, yukarıda kar): o bilgiler kullanılmaz
    var o = sameLevel ? o0 : o0.atOtherLevel();
    // ölçülen sıcaklıkla çelişen tür (ör. +8 °C'de kar: yanlış eşleşmiş istasyon) kullanılmaz
    if (((o.kind == PrecipKind.snow || o.kind == PrecipKind.lentilSnow) && s.temp > 5) || (o.kind == PrecipKind.rain && s.temp < -3)) {
      o = o.atOtherLevel();
    }
    final trust = ((maxKm - m.distanceKm) / (maxKm - fullKm)).clamp(0.0, 1.0) * (ageMin <= 60 ? 1.0 : .6);

    var precip = s.precip, snowfall = s.snowfall, code = s.weatherCode;
    var nowcast = s.nowcast;
    // sağanak çok yereldir: yalnızca yakın istasyonda (≤ 10 km)
    final precipApplies = o.precip && (!o.showers || m.distanceKm <= fullKm);
    if (precipApplies) {
      final q = rateMmH(o) / 4; // 15 dakikalık
      precip = math.max(precip, q);
      if (o.kind == PrecipKind.snow || o.kind == PrecipKind.lentilSnow) snowfall = math.max(snowfall, q * .7);
      if (o.kind == PrecipKind.rain) snowfall = 0;
      nowcast = _setNow(nowcast, now, precip, snowfall);
      if (o.kind != null) code = obsCode(o) ?? code;
    } else if (!o.precip && !o.wxMissing && !o.showersNear && !o.thunderNear && !o.thunder &&
        m.distanceKm <= fullKm && ageMin <= 40 && precip < .25) {
      // istasyonda yağış yok: modelin hafif "şu an yağıyor"u yanlış
      precip = 0;
      snowfall = 0;
      nowcast = _setNow(nowcast, now, 0, 0);
      if (_isPrecipCode(code)) code = _cloudCode(s.cloudCover);
    }

    // Bulut: gözlem (alçak-orta katmanlar) + modelin yüksek bulutu, en fazla %70 gözlem ağırlığı
    var cloud = s.cloudCover;
    if (o.cloudPct != null || o.clearLow) {
      final target = o.cloudPct == 0
          ? 0.0
          : o.cloudPct != null
              ? math.max(o.cloudPct!, s.cloudHigh)
              : math.min(s.cloudCover, s.cloudHigh); // CAVOK/NSC: 1500 m altında bulut yok; yükseği model bilir
      final w = .7 * trust;
      cloud = (s.cloudCover * (1 - w) + target * w).clamp(0.0, 100.0);
      if (!_isPrecipCode(code) && code <= 3) code = _cloudCode(cloud);
    }
    // Görüş: istasyon ölçümü (9999 = 10 km ve üstü; model daha uzak diyorsa o kalır)
    var vis = s.visibilityM;
    final ov = o.visibilityM ?? m.visibilityM;
    if (ov != null && ov.isFinite && trust > 0) vis = ov >= 9999 ? math.max(vis.isFinite ? vis : 10000, 10000) : ov;
    if (o.fog && !precipApplies) code = 45;
    if (o.thunder && precipApplies && code < 95) code = 95;

    return s.copyWith(precip: precip, snowfall: snowfall, cloudCover: cloud, visibilityM: vis, nowcast: nowcast, weatherCode: code, obsWx: o);
  }

  /// Gözlenen havanın WMO kodu (yağış yoksa ya da türü bilinmiyorsa null).
  static int? obsCode(ObsWx o) {
    if (!o.precip) return null;
    final h = o.intensity;
    int byI(int a, int b, int c) => h < 0 ? a : h > 0 ? c : b;
    if (o.thunder) return 95;
    return switch (o.kind) {
      PrecipKind.snow => o.showers ? (h > 0 ? 86 : 85) : byI(71, 73, 75),
      PrecipKind.lentilSnow => 77,
      PrecipKind.blizzard => 75,
      PrecipKind.sleet => o.freezing ? (o.drizzle ? (h > 0 ? 57 : 56) : (h > 0 ? 67 : 66)) : byI(66, 67, 67),
      PrecipKind.rain => o.drizzle ? byI(51, 53, 55) : o.showers ? byI(80, 81, 82) : byI(61, 63, 65),
      _ => null,
    };
  }

  static bool _isPrecipCode(int c) => (c >= 51 && c <= 67) || (c >= 71 && c <= 77) || (c >= 80 && c <= 86) || c >= 95;
  static int _cloudCode(double c) => c < 20 ? 0 : c < 45 ? 1 : c < 75 ? 2 : 3;

  /// Şu anı içeren 15 dakikalık dilimi gözlemle günceller.
  static List<NowPoint> _setNow(List<NowPoint> pts, DateTime now, double precip, double snow) => [
        for (final p in pts)
          !p.time.isAfter(now) && p.time.add(const Duration(minutes: 15)).isAfter(now) ? NowPoint(p.time, precip, snow, coarse: p.coarse) : p,
      ];
}

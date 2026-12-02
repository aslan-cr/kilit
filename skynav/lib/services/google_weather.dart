// Google Weather API (Google Maps Platform) — resmi Google hava tahmini. Saf Dart (Hive yalnızca uygulamada).
//
// Anahtar derlemede verilir: --dart-define=GOOGLE_WEATHER_KEY=... (GitHub Secrets; depoya YAZILMAZ).
// Anahtar yoksa servis kapalıdır, uygulama 5 modelle çalışır. Ücretsiz kotayı korumak için:
//  * aynı yer için en fazla saatte bir istek (sonuç 60 dk bellekte/önbellekte),
//  * cihaz başına günde en fazla [dailyFetchCap] istek,
//  * her istek 2 çağrı (24 saatlik + 7 günlük), koordinat ~1 km'ye yuvarlanır.
// Hata, kota aşımı (429) ya da zaman aşımında sessizce null döner.
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/models.dart';
import 'store.dart';

/// Google tahmininin SkyNav'da kullanılan kısmı.
class GoogleForecast {
  /// Saat başı (UTC) → sıcaklık °C ve yağış ihtimali (0-100, yoksa null).
  final Map<DateTime, ({double temp, double? pp})> hours;
  /// Yerel tarih (yyyy-MM-dd) → en yüksek/en düşük °C ve günün en yüksek yağış ihtimali.
  final Map<String, ({double max, double min, double? pp})> days;
  const GoogleForecast({required this.hours, required this.days});

  bool get isEmpty => hours.isEmpty && days.isEmpty;

  Map<String, dynamic> toJson() => {
        'h': [for (final e in hours.entries) [e.key.millisecondsSinceEpoch, e.value.temp, e.value.pp]],
        'd': [for (final e in days.entries) [e.key, e.value.max, e.value.min, e.value.pp]],
      };
  static GoogleForecast fromJson(Map<String, dynamic> j) => GoogleForecast(
        hours: {
          for (final r in (j['h'] as List).cast<List>())
            DateTime.fromMillisecondsSinceEpoch((r[0] as num).toInt(), isUtc: true): (temp: (r[1] as num).toDouble(), pp: (r[2] as num?)?.toDouble()),
        },
        days: {
          for (final r in (j['d'] as List).cast<List>())
            r[0] as String: (max: (r[1] as num).toDouble(), min: (r[2] as num).toDouble(), pp: (r[3] as num?)?.toDouble()),
        },
      );

  /// forecast/hours:lookup yanıtı. Alanlar: forecastHours[].interval.startTime (UTC),
  /// temperature.degrees, precipitation.probability.percent. Beklenmeyen biçim sessizce atlanır.
  static Map<DateTime, ({double temp, double? pp})> parseHours(Map j) {
    final out = <DateTime, ({double temp, double? pp})>{};
    final list = j['forecastHours'];
    for (final h in list is List ? list : const []) {
      final st = DateTime.tryParse(_at(h, ['interval', 'startTime'])?.toString() ?? '');
      final t = _at(h, ['temperature', 'degrees']);
      if (st == null || t is! num || !t.isFinite) continue;
      final pp = _at(h, ['precipitation', 'probability', 'percent']);
      final u = st.toUtc();
      out[DateTime.utc(u.year, u.month, u.day, u.hour)] = (temp: t.toDouble(), pp: pp is num ? pp.toDouble() : null);
    }
    return out;
  }

  /// forecast/days:lookup yanıtı. Alanlar: forecastDays[].displayDate {year,month,day} (yerel),
  /// maxTemperature.degrees, minTemperature.degrees, daytimeForecast/nighttimeForecast.precipitation.probability.percent.
  static Map<String, ({double max, double min, double? pp})> parseDays(Map j) {
    final out = <String, ({double max, double min, double? pp})>{};
    String two(int v) => v.toString().padLeft(2, '0');
    final list = j['forecastDays'];
    for (final d in list is List ? list : const []) {
      final mx = _at(d, ['maxTemperature', 'degrees']), mn = _at(d, ['minTemperature', 'degrees']);
      final y = _at(d, ['displayDate', 'year']), m = _at(d, ['displayDate', 'month']), dy = _at(d, ['displayDate', 'day']);
      if (mx is! num || mn is! num || y is! num || m is! num || dy is! num) continue;
      final a = _at(d, ['daytimeForecast', 'precipitation', 'probability', 'percent']);
      final b = _at(d, ['nighttimeForecast', 'precipitation', 'probability', 'percent']);
      final pa = a is num ? a.toDouble() : null, pb = b is num ? b.toDouble() : null;
      out['${y.toInt()}-${two(m.toInt())}-${two(dy.toInt())}'] =
          (max: mx.toDouble(), min: mn.toDouble(), pp: pa == null ? pb : pb == null ? pa : (pa > pb ? pa : pb));
    }
    return out;
  }

  /// İç içe haritada güvenli yol izleme (tip uymazsa null).
  static Object? _at(Object? v, List<String> path) {
    var cur = v;
    for (final k in path) {
      if (cur is! Map) return null;
      cur = cur[k];
    }
    return cur;
  }
}

class GoogleWeather {
  GoogleWeather({http.Client? client, String? key}) : _c = client ?? http.Client(), _key = key ?? _envKey;
  static final I = GoogleWeather();

  static const _envKey = String.fromEnvironment('GOOGLE_WEATHER_KEY');
  static const dailyFetchCap = 12;
  static const maxAge = Duration(minutes: 60);

  final http.Client _c;
  final String _key;

  /// Derlemede anahtar verilmiş mi.
  bool get available => _key.isNotEmpty;
  /// Kullanıcı ayarı (Ayarlar > Veri kaynakları); varsayılan açık.
  static bool get userOn { try { return Store.prefs.get('google_wx_off') != true; } catch (_) { return true; } }
  static Future<void> setUserOn(bool v) => Store.put('google_wx_off', !v);
  bool get enabled => available && userOn;

  static String _cacheKey(GeoPoint2 p) => 'gwx_${p.lat.toStringAsFixed(2)}_${p.lon.toStringAsFixed(2)}';

  /// Önbellek (≤ 60 dk) ya da yeni istek; kullanılamıyorsa null.
  Future<GoogleForecast?> forecast(GeoPoint2 p) async {
    if (!enabled) return null;
    final ck = _cacheKey(p);
    try {
      final c = Store.cacheGet(ck);
      if (c != null && DateTime.now().difference(c.t) < maxAge) return GoogleForecast.fromJson(c.v);
    } catch (_) {}
    if (!_underDailyCap()) return null;
    try {
      final g = await fetch(p);
      if (g == null || g.isEmpty) return null;
      try { Store.cachePut(ck, g.toJson()); } catch (_) {}
      return g;
    } catch (_) {
      return null;
    }
  }

  bool _underDailyCap() {
    try {
      final now = DateTime.now();
      final day = '${now.year}-${now.month}-${now.day}';
      final k = 'gwx_count_$day';
      final n = (Store.prefs.get(k) as int?) ?? 0;
      if (n >= dailyFetchCap) return false;
      Store.put(k, n + 1);
      return true;
    } catch (_) {
      return true; // depo yoksa (test) sınır uygulanmaz
    }
  }

  Uri _uri(String path, GeoPoint2 p, Map<String, String> q) => Uri.https('weather.googleapis.com', path, {
        'key': _key,
        // ~1 km'ye yuvarlanır (hava tahmini için yeterli, konum gizliliği için daha iyi)
        'location.latitude': p.lat.toStringAsFixed(2),
        'location.longitude': p.lon.toStringAsFixed(2),
        'unitsSystem': 'METRIC',
        'languageCode': 'tr',
        ...q,
      });

  /// Ham istek (önbellek ve günlük sınır olmadan). 2 çağrı: 24 saat + 7 gün.
  Future<GoogleForecast?> fetch(GeoPoint2 p) async {
    if (!available) return null;
    final res = await Future.wait([
      _get(_uri('/v1/forecast/hours:lookup', p, {'hours': '24', 'pageSize': '24'})),
      _get(_uri('/v1/forecast/days:lookup', p, {'days': '7', 'pageSize': '7'})),
    ]);
    final h = res[0] == null ? <DateTime, ({double temp, double? pp})>{} : GoogleForecast.parseHours(res[0]!);
    final d = res[1] == null ? <String, ({double max, double min, double? pp})>{} : GoogleForecast.parseDays(res[1]!);
    return GoogleForecast(hours: h, days: d);
  }

  Future<Map?> _get(Uri u) async {
    try {
      final r = await _c.get(u, headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null; // 429 (kota), 403 (anahtar) vb.: sessizce yok say
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? j : null;
    } catch (_) {
      return null;
    }
  }
}

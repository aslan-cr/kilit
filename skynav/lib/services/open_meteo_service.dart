// Open-Meteo tabanlı anlık görüntü (WeatherSnapshot) servisi. Saf Dart.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

import '../data/models.dart';
import '../engine/day_code.dart';
import '../engine/nowcast.dart';
import 'package:path_provider/path_provider.dart';
import 'api_client.dart';

/// Forecast ve model kıyaslaması zorunludur (hata -> exception).
/// Ensemble ve hava kalitesi başarısızsa varsayılan 0 değerlerle devam edilir.
///
/// Birimler: wind_speed m/s; snowfall cm (Open-Meteo varsayılanı); precipitation mm.
class OpenMeteoService {
  OpenMeteoService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _pressureLevels = [1000, 925, 850, 700, 500, 300];
  static const _compareModels = ['ecmwf_ifs025', 'gfs_seamless', 'icon_seamless', 'gem_seamless'];
  static const _ensembleModels = 'gfs_seamless,icon_seamless,ecmwf_ifs025';

  static const _currentVars = [
    'temperature_2m', 'relative_humidity_2m', 'apparent_temperature', 'is_day',
    'precipitation', 'snowfall', 'weather_code', 'cloud_cover', 'pressure_msl',
    'wind_speed_10m', 'wind_direction_10m', 'wind_gusts_10m',
  ];
  static const _minutelyVars = ['precipitation', 'snowfall'];
  static final List<String> _hourlyVars = [
    'temperature_2m', 'relative_humidity_2m', 'precipitation', 'snowfall', 'weather_code', 'pressure_msl',
    'wind_speed_10m', 'wind_direction_10m', 'wind_gusts_10m', 'cloud_cover', 'cloud_cover_high',
    'visibility', 'cape', 'uv_index', 'freezing_level_height', 'snow_depth', 'precipitation_probability',
    'soil_temperature_0cm', 'soil_temperature_6cm', 'soil_temperature_18cm', 'soil_temperature_54cm',
    for (final lv in _pressureLevels) ...[
      'temperature_${lv}hPa', 'relative_humidity_${lv}hPa',
      'wind_speed_${lv}hPa', 'geopotential_height_${lv}hPa',
    ],
  ];
  static const _dailyVars = [
    'weather_code', 'temperature_2m_max', 'temperature_2m_min', 'precipitation_sum',
    'snowfall_sum', 'wind_speed_10m_max', 'sunrise', 'sunset', 'precipitation_probability_max',
  ];

  /// Sıcaklık ortak tahmininde modellerin ağırlığı ('best' = Open-Meteo'nun bölgeye en uygun yüksek
  /// çözünürlüklü seçimi). Çok modelli ortalama, tek modelden istatistiksel olarak daha isabetlidir.
  static const blendWeights = {'best': .30, 'ecmwf_ifs025': .30, 'icon_seamless': .15, 'gfs_seamless': .15, 'gem_seamless': .10};

  /// [save]: yanıt "son veri" dosyasına yazılsın mı (yalnızca ana ekran ve arka plan görevi; başka şehir sorguları yazmaz).
  Future<WeatherSnapshot> fetch(GeoPoint2 p, {bool save = false}) async {
    final res = await Future.wait<Object?>([
      getJson(_client, _forecastUri(p)),
      _modelsSafe(p),
      _ensembleSafe(p),
      _airSafe(p),
    ]);
    final snap = _build(p, asMap(res[0]), asMap(res[1]), res[2] as _Ensemble, res[3] as _Air);
    // Son ham yanıt dosyaya: uygulama açılışta beklemeden gösterir (arka plan görevi de yazar; Hive değil)
    if (save) await _saveLast(p, res);
    return snap;
  }

  // ── Son veri önbelleği (dosya) ──────────────────────────────────────────
  static Future<File> _lastFile() async => File('${(await getApplicationSupportDirectory()).path}/wx_last.json');

  static Future<void> _saveLast(GeoPoint2 p, List<Object?> res) async {
    try {
      final e = res[2] as _Ensemble, a = res[3] as _Air;
      final body = jsonEncode({
        'v': 1, 't': DateTime.now().millisecondsSinceEpoch, 'p': p.toJson(), 'f': res[0], 'mm': res[1],
        'ens': [e.members, e.snowProb, e.rainProb], 'air': [a.pm10, a.pm25, a.dust],
      });
      final f = await _lastFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(body, flush: true);
      await tmp.rename(f.path); // yarım yazılmış dosya okunmasın
    } catch (_) {}
  }

  /// En son indirilen hava verisi (en fazla [maxAge] eski); yoksa null. Açılışta anında göstermek için.
  /// Veri şimdiki zamana taşınır (bkz. [rollForward]); zaman damgası gerçek indirme zamanıdır.
  static Future<WeatherSnapshot?> loadLast({Duration maxAge = const Duration(hours: 3)}) async {
    try {
      final f = await _lastFile();
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final t = DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt());
      final age = DateTime.now().difference(t);
      if (age.isNegative || age > maxAge) return null;
      final e = j['ens'] as List, a = j['air'] as List;
      final snap = OpenMeteoService()._build(
        GeoPoint2.fromJson((j['p'] as Map).cast<String, dynamic>()), rollForward(asMap(j['f']), DateTime.now()), asMap(j['mm']),
        _Ensemble(members: (e[0] as num).toInt(), snowProb: (e[1] as num).toDouble(), rainProb: (e[2] as num).toDouble()),
        _Air(pm10: (a[0] as num).toDouble(), pm25: (a[1] as num).toDouble(), dust: (a[2] as num).toDouble()),
        fetchedAt: t,
      );
      return snap.copyWith(fromCache: true);
    } catch (_) {
      return null;
    }
  }

  /// Kayıtlı forecast yanıtını şimdiye taşır: "current" bloğu, saatlik seriden (iki saat arası doğrusal)
  /// şimdiki zaman için yeniden kurulur. Böylece saatler önceki anlık değer "şimdi" diye gösterilmez.
  /// Hissedilen sıcaklık, eski hissedilen–gerçek farkı korunarak taşınır; gündüz/gece günlük doğuş-batıştan.
  @visibleForTesting
  static Map<String, dynamic> rollForward(Map<String, dynamic> f, DateTime now) {
    final off = toD(f['utc_offset_seconds']);
    final cur = asMap(f['current']);
    final hourly = asMap(f['hourly']);
    final times = strList(hourly['time']);
    if (off == null || times.isEmpty || cur.isEmpty) return f;
    final l = now.toUtc().add(Duration(seconds: off.round()));
    String two(int v) => v.toString().padLeft(2, '0');
    final q = l.minute - l.minute % 15;
    final nowIso = '${l.year.toString().padLeft(4, '0')}-${two(l.month)}-${two(l.day)}T${two(l.hour)}:${two(q)}';
    if (nowIso.compareTo(strOf(cur['time'])) <= 0) return f; // zaten güncel
    if (nowIso.compareTo(times.last) > 0) return f; // seri bitmiş (çok eski)
    final i = idxAtOrBefore(times, nowIso);
    final fr = q / 60.0;
    final near = fr < .5 ? i : i + 1;
    double? lerp(String k) {
      final v = numList(hourly[k]);
      final a = opt(v, i), b = opt(v, i + 1);
      if (a == null) return null;
      return b == null ? a : a + (b - a) * fr;
    }
    double? nearest(String k) { final v = numList(hourly[k]); return opt(v, near) ?? opt(v, i); }
    final temp = lerp('temperature_2m');
    if (temp == null) return f;
    final oldT = toD(cur['temperature_2m']), oldA = toD(cur['apparent_temperature']);
    // gündüz/gece: bugünün doğuş–batışı (yerel saat metni)
    double? isDay;
    final daily = asMap(f['daily']);
    final dt = strList(daily['time']), rise = strList(daily['sunrise']), set = strList(daily['sunset']);
    final di = dt.indexOf(nowIso.substring(0, 10));
    if (di >= 0 && di < rise.length && di < set.length) {
      isDay = nowIso.compareTo(rise[di].length >= 16 ? rise[di].substring(0, 16) : rise[di]) >= 0 &&
              nowIso.compareTo(set[di].length >= 16 ? set[di].substring(0, 16) : set[di]) < 0 ? 1 : 0;
    }
    final c = Map<String, dynamic>.of(cur)
      ..['time'] = nowIso
      ..['temperature_2m'] = temp
      ..['apparent_temperature'] = oldT != null && oldA != null ? temp + (oldA - oldT) : null;
    void put(String k, double? v) { if (v != null) c[k] = v; }
    put('relative_humidity_2m', lerp('relative_humidity_2m'));
    put('pressure_msl', lerp('pressure_msl'));
    put('wind_speed_10m', lerp('wind_speed_10m'));
    put('wind_gusts_10m', lerp('wind_gusts_10m'));
    put('cloud_cover', lerp('cloud_cover'));
    put('wind_direction_10m', nearest('wind_direction_10m'));
    put('weather_code', nearest('weather_code'));
    put('precipitation', nearest('precipitation'));
    put('snowfall', nearest('snowfall'));
    put('is_day', isDay);
    return {...f, 'current': c};
  }

  /// Hafif istek: yalnızca anlık durum ve bugünün en yüksek/en düşüğü (Yerlerim kartları).
  Future<PlaceNow> fetchLite(GeoPoint2 p) async {
    final j = asMap(await getJson(_client, Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': coord(p.lat),
      'longitude': coord(p.lon),
      'current': 'temperature_2m,weather_code,is_day,wind_speed_10m,precipitation,cloud_cover',
      'daily': 'temperature_2m_max,temperature_2m_min,weather_code,precipitation_sum,snowfall_sum,wind_speed_10m_max',
      // günün genel ikonu için (günlük kod günün en kötü saatidir)
      'hourly': 'weather_code,precipitation,snowfall,cloud_cover,precipitation_probability',
      'forecast_days': '7',
      'wind_speed_unit': 'ms',
      'timezone': 'auto',
    })));
    final cur = asMap(j['current']);
    final d = asMap(j['daily']);
    final hj = asMap(j['hourly']);
    final byDay = hoursByDay(strList(hj['time']), code: numList(hj['weather_code']), precip: numList(hj['precipitation']),
        snow: numList(hj['snowfall']), cloud: numList(hj['cloud_cover']),
        prob: [for (final v in numList(hj['precipitation_probability'])) v ?? double.nan]);
    final temp = toD(cur['temperature_2m']) ?? (throw const FormatException('Open-Meteo: current.temperature_2m yok'));
    return PlaceNow(
      place: p, temp: temp,
      tMax: opt(numList(d['temperature_2m_max']), 0) ?? temp,
      tMin: opt(numList(d['temperature_2m_min']), 0) ?? temp,
      wind: toD(cur['wind_speed_10m']) ?? 0, precip: toD(cur['precipitation']) ?? 0, cloud: toD(cur['cloud_cover']) ?? 0,
      code: toD(cur['weather_code'])?.round() ?? 0, isDay: (toD(cur['is_day']) ?? 1) >= 1,
      days: [
        for (final (i, t) in strList(d['time']).indexed)
          DayPoint(date: DateTime.parse(t), tMax: at(numList(d['temperature_2m_max']), i), tMin: at(numList(d['temperature_2m_min']), i),
              precipSum: at(numList(d['precipitation_sum']), i), snowSum: at(numList(d['snowfall_sum']), i),
              windMax: at(numList(d['wind_speed_10m_max']), i),
              weatherCode: representativeDayCode(byDay[t] ?? const [], at(numList(d['weather_code']), i).round())),
      ],
    );
  }

  // ---------------------------------------------------------------- URI'ler

  Uri _forecastUri(GeoPoint2 p) => Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': coord(p.lat),
        'longitude': coord(p.lon),
        'current': _currentVars.join(','),
        'minutely_15': _minutelyVars.join(','),
        'hourly': _hourlyVars.join(','),
        'daily': _dailyVars.join(','),
        'past_days': '3',
        'wind_speed_unit': 'ms',
        'timezone': 'auto',
      });

  Uri _modelsUri(GeoPoint2 p) => Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': coord(p.lat),
        'longitude': coord(p.lon),
        'models': _compareModels.join(','),
        'hourly': 'temperature_2m,precipitation',
        'daily': 'temperature_2m_max,temperature_2m_min',
        'past_days': '1',
        'timezone': 'auto',
      });

  // Ensemble zamanları GMT; "şimdi" de UTC olarak alınır (forecast'a bağımlı değil).
  Uri _ensembleUri(GeoPoint2 p) => Uri.https('ensemble-api.open-meteo.com', '/v1/ensemble', {
        'latitude': coord(p.lat),
        'longitude': coord(p.lon),
        'models': _ensembleModels,
        'hourly': 'snowfall,rain',
        'timezone': 'GMT',
      });

  Uri _airUri(GeoPoint2 p) => Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
        'latitude': coord(p.lat),
        'longitude': coord(p.lon),
        'current': 'pm10,pm2_5,dust',
      });

  // ---------------------------------------------------------- yardımcı çağrılar

  Future<_Ensemble> _ensembleSafe(GeoPoint2 p) async {
    try {
      final hourly = asMap(asMap(await getJson(_client, _ensembleUri(p)))['hourly']);
      final i = idxAtOrBefore(strList(hourly['time']), utcHourIso());
      final snow = _memberSeries(hourly, 'snowfall');
      final rain = _memberSeries(hourly, 'rain');
      final n = snow.length;
      return _Ensemble(
        members: n,
        snowProb: _pct(_hits(snow, i), n),
        rainProb: _pct(_hits(rain, i), rain.length),
      );
    } catch (_) {
      return const _Ensemble(members: 0, snowProb: 0, rainProb: 0);
    }
  }

  /// Model kıyas/ortak tahmin verisi; alınamazsa boş (tek modelle devam edilir, uygulama durmaz).
  Future<Map<String, dynamic>> _modelsSafe(GeoPoint2 p) async {
    try { return asMap(await getJson(_client, _modelsUri(p))); } catch (_) { return const <String, dynamic>{}; }
  }

  Future<_Air> _airSafe(GeoPoint2 p) async {
    try {
      final c = asMap(asMap(await getJson(_client, _airUri(p)))['current']);
      return _Air(
        pm10: toD(c['pm10']) ?? 0,
        pm25: toD(c['pm2_5']) ?? 0,
        dust: toD(c['dust']) ?? 0,
      );
    } catch (_) {
      return const _Air(pm10: 0, pm25: 0, dust: 0);
    }
  }

  /// "snowfall_member01" gibi üye serileri (kontrol üyesi dahil değil).
  Map<String, List<double?>> _memberSeries(Map<String, dynamic> hourly, String prefix) => {
        for (final e in hourly.entries)
          if (e.key.startsWith(prefix) && e.key.contains('member')) e.key: numList(e.value),
      };

  /// Sonraki 24 saatte toplam > 0 olan üye sayısı.
  int _hits(Map<String, List<double?>> members, int i) {
    var n = 0;
    for (final s in members.values) {
      if (sumOf(window(s, i, 24)) > 0) n++;
    }
    return n;
  }

  double _pct(int hits, int total) => total == 0 ? 0.0 : hits * 100.0 / total;

  // ------------------------------------------------------------- snapshot

  WeatherSnapshot _build(GeoPoint2 p, Map<String, dynamic> f, Map<String, dynamic> mm,
      _Ensemble ens, _Air air, {DateTime? fetchedAt}) {
    final cur = asMap(f['current']);
    final nowIso = strOf(cur['time']);
    final temp = toD(cur['temperature_2m']) ??
        (throw const FormatException('Open-Meteo: current.temperature_2m yok'));
    final rh = toD(cur['relative_humidity_2m']) ?? 0.0;

    final hourly = asMap(f['hourly']);
    final times = strList(hourly['time']);
    final hi = idxAtOrBefore(times, nowIso);
    List<double?> h(String k) => numList(hourly[k]);
    // Saatler yerin yerel saatiyle gelir; gerçek ana (cihaz saatine) çevrilir (başka saat dilimindeki yerler için).
    final lt = localTimeParser(toD(f['utc_offset_seconds']));

    final tAll = h('temperature_2m');
    final rhAll = h('relative_humidity_2m');
    final prAll = h('precipitation');
    final snAll = h('snowfall');
    final wcAll = h('weather_code');
    final pmAll = h('pressure_msl');
    final wsAll = h('wind_speed_10m');
    final wdAll = h('wind_direction_10m');
    final wgAll = h('wind_gusts_10m');
    final ccAll = h('cloud_cover');
    final chAll = h('cloud_cover_high');
    final visAll = h('visibility');
    final capeAll = h('cape');
    final uvAll = h('uv_index');
    final frzAll = h('freezing_level_height');
    final snowDAll = h('snow_depth');
    final soil0All = h('soil_temperature_0cm');
    final soil6All = h('soil_temperature_6cm');
    final soil18All = h('soil_temperature_18cm');
    final soil54All = h('soil_temperature_54cm');

    // Şu an yağış/kar: 15 dakikalık seri (en yakın dilim), yoksa current.
    final minutely = asMap(f['minutely_15']);
    final mi = idxAtOrBefore(strList(minutely['time']), nowIso);
    final mTimes = strList(minutely['time']);
    final mPrAll = numList(minutely['precipitation']);
    final mSnAll = numList(minutely['snowfall']);
    final minPr = opt(mPrAll, mi);
    final minSn = opt(mSnAll, mi);
    // minutely_15 değeri o zamandan ÖNCEKİ 15 dakikanın toplamıdır: dilimin başlangıcıyla sakla.
    // Şu anı içeren dilimden başlayarak ~3 saat.
    final ncIdx = [for (var i = mi + 1; i < math.min(mTimes.length, mi + 13); i++) i];
    final ncStart = [for (final i in ncIdx) lt(mTimes[i]).subtract(const Duration(minutes: 15))];
    // Gerçek 15 dakikalık veri yoksa (Türkiye dahil çoğu yer) saatlik tahmin dörde bölünmüştür: dakika iddiası yok.
    final coarse = !Nowcast.native15(p.lat, p.lon) || !Nowcast.subHourly(ncStart, [for (final i in ncIdx) opt(mPrAll, i) ?? 0]);
    final nowcast = <NowPoint>[
      for (var k = 0; k < ncIdx.length; k++)
        NowPoint(ncStart[k], opt(mPrAll, ncIdx[k]) ?? 0, opt(mSnAll, ncIdx[k]) ?? 0, coarse: coarse),
    ];

    final pressureLevels = <int, Map<String, double>>{
      for (final lv in _pressureLevels)
        lv: {
          'temp': at(h('temperature_${lv}hPa'), hi),
          'rh': at(h('relative_humidity_${lv}hPa'), hi),
          'windSpeed': at(h('wind_speed_${lv}hPa'), hi),
          'geopotential': at(h('geopotential_height_${lv}hPa'), hi),
        },
    };

    // ── Çok modelli ortak tahmin (sıcaklık) ve yağış ihtimali ──
    final ppAll = h('precipitation_probability');
    final mHourly = asMap(mm['hourly']);
    final mTimes2 = strList(mHourly['time']);
    final mIdx = {for (var k = 0; k < mTimes2.length; k++) mTimes2[k]: k};
    final mT = {for (final m in _compareModels) m: numList(mHourly['temperature_2m_$m'])};
    final mP = {for (final m in _compareModels) m: numList(mHourly['precipitation_$m'])};
    final blendT = <double?>[], probs = <double>[];
    var blendN = 0;
    for (var i = 0; i < times.length; i++) {
      final k = mIdx[times[i]];
      final base = opt(tAll, i);
      final vals = <String, double>{if (base != null) 'best': base};
      final wet = <String, double>{if (opt(prAll, i) != null) 'best': opt(prAll, i)!};
      if (k != null) {
        for (final m in _compareModels) {
          final v = opt(mT[m]!, k);
          if (v != null) vals[m] = v;
          final pr = opt(mP[m]!, k);
          if (pr != null) wet[m] = pr;
        }
      }
      blendT.add(vals.length >= 2 ? weightedMean(vals) : base);
      if (i == hi) blendN = vals.length;
      final pp = opt(ppAll, i);
      probs.add(pp ?? (wet.length >= 3 ? 100 * weightedMean({for (final e in wet.entries) e.key: e.value >= .1 ? 1.0 : 0.0}) : double.nan));
    }

    final hours = <HourPoint>[
      for (var i = 0; i < times.length; i++)
        HourPoint(
          time: lt(times[i]),
          temp: blendT[i] ?? at(tAll, i),
          precip: at(prAll, i),
          snowfall: at(snAll, i),
          windSpeed: at(wsAll, i),
          windDir: at(wdAll, i),
          cloud: at(ccAll, i),
          humidity: at(rhAll, i),
          dewPoint: _dewPoint(blendT[i] ?? at(tAll, i), at(rhAll, i)),
          weatherCode: at(wcAll, i).round(),
          precipProb: probs[i],
          pressure: opt(pmAll, i) ?? double.nan,
          uv: opt(uvAll, i) ?? double.nan,
          gust: opt(wgAll, i) ?? double.nan,
          surface: opt(soil0All, i) ?? double.nan,
          soil6: opt(soil6All, i) ?? double.nan,
        ),
    ];

    final daily = asMap(f['daily']);
    final dTimes = strList(daily['time']);
    final dMax = numList(daily['temperature_2m_max']);
    final dMin = numList(daily['temperature_2m_min']);
    final dPr = numList(daily['precipitation_sum']);
    final dSn = numList(daily['snowfall_sum']);
    final dWm = numList(daily['wind_speed_10m_max']);
    final dWc = numList(daily['weather_code']);
    final dRise = strList(daily['sunrise']);
    final dSet = strList(daily['sunset']);
    final dPp = numList(daily['precipitation_probability_max']);
    // Günün genel ikonu: saatlik veriden baskın durum (Open-Meteo'nun günlük kodu günün en kötü saatidir)
    final byDay = hoursByDay(times, code: wcAll, precip: prAll, snow: snAll, cloud: ccAll, prob: probs);
    final mDaily = asMap(mm['daily']);
    final mdIdx = {for (final (k, t) in strList(mDaily['time']).indexed) t: k};
    (double, double) dayBlend(int i) {
      final k = mdIdx[i < dTimes.length ? dTimes[i] : ''];
      final mx = <String, double>{if (opt(dMax, i) != null) 'best': opt(dMax, i)!};
      final mn = <String, double>{if (opt(dMin, i) != null) 'best': opt(dMin, i)!};
      if (k != null) {
        for (final m in _compareModels) {
          final a = opt(numList(mDaily['temperature_2m_max_$m']), k), b = opt(numList(mDaily['temperature_2m_min_$m']), k);
          if (a != null) mx[m] = a;
          if (b != null) mn[m] = b;
        }
      }
      final hiT = mx.length >= 2 ? weightedMean(mx) : at(dMax, i), loT = mn.length >= 2 ? weightedMean(mn) : at(dMin, i);
      return (math.max(hiT, loT), math.min(hiT, loT));
    }
    final days = <DayPoint>[
      for (var i = 0; i < dTimes.length; i++)
        DayPoint(
          date: DateTime.parse(dTimes[i]),
          tMax: dayBlend(i).$1,
          tMin: dayBlend(i).$2,
          precipSum: at(dPr, i),
          snowSum: at(dSn, i),
          windMax: at(dWm, i),
          weatherCode: representativeDayCode(byDay[dTimes[i]] ?? const [], at(dWc, i).round()),
          sunrise: i < dRise.length && DateTime.tryParse(dRise[i]) != null ? lt(dRise[i]) : null,
          sunset: i < dSet.length && DateTime.tryParse(dSet[i]) != null ? lt(dSet[i]) : null,
          precipProb: opt(dPp, i) ?? double.nan,
        ),
    ];

    // Zemin hafızası: şimdiden önceki 72 saatin 0 cm toprak ortalaması.
    final pastStart = math.max(0, hi - 72);
    final soil0Past = meanOf(window(soil0All, pastStart, hi - pastStart));

    // Model kıyaslaması: sonraki 24 saat (sıcaklık ortalaması, yağış toplamı).
    final mi2 = idxAtOrBefore(mTimes2, nowIso);
    final temp24 = <String, double>{};
    final prec24 = <String, double>{};
    for (final m in _compareModels) {
      final t = meanOf(window(numList(mHourly['temperature_2m_$m']), mi2, 24));
      if (t != null) temp24[m] = t;
      final pr = window(numList(mHourly['precipitation_$m']), mi2, 24);
      if (pr.isNotEmpty) prec24[m] = sumOf(pr);
    }

    // Anlık sıcaklık: modelin şimdiki (15 dk) değeri + ortak tahminin bu saatteki farkı (iki saat arası doğrusal)
    double dAt(int i) {
      final b = opt(tAll, i), m = i >= 0 && i < blendT.length ? blendT[i] : null;
      return b == null || m == null ? 0 : m - b;
    }
    final frac = nowIso.length >= 16 ? (int.tryParse(nowIso.substring(14, 16)) ?? 0) / 60 : 0.0;
    final dNow = hi + 1 < times.length ? dAt(hi) + (dAt(hi + 1) - dAt(hi)) * frac : dAt(hi);
    final tNow = temp + dNow;
    // Bugünün en yüksek/en düşüğü şimdiki sıcaklığı kapsamalı
    if (nowIso.length >= 10) {
      final ti = dTimes.indexOf(nowIso.substring(0, 10));
      if (ti >= 0 && ti < days.length) days[ti] = days[ti].withTemps(math.max(days[ti].tMax, tNow), math.min(days[ti].tMin, tNow));
    }

    return WeatherSnapshot(
      place: p,
      fetchedAt: fetchedAt ?? DateTime.now(),
      gridElevation: toD(f['elevation']),
      blendModels: blendN,
      temp: tNow,
      feelsLike: (toD(cur['apparent_temperature']) ?? temp) + dNow,
      humidity: rh,
      dewPoint: _dewPoint(tNow, rh),
      pressure: toD(cur['pressure_msl']) ?? 0.0,
      windSpeed: toD(cur['wind_speed_10m']) ?? 0.0,
      windDir: toD(cur['wind_direction_10m']) ?? 0.0,
      windGust: toD(cur['wind_gusts_10m']) ?? 0.0,
      cloudCover: toD(cur['cloud_cover']) ?? 0.0,
      cloudHigh: opt(chAll, hi) ?? 0.0,
      precip: minPr ?? toD(cur['precipitation']) ?? 0.0,
      snowfall: minSn ?? toD(cur['snowfall']) ?? 0.0,
      visibilityM: at(visAll, hi),
      cape: at(capeAll, hi),
      uv: at(uvAll, hi),
      freezingLevelM: opt(frzAll, hi),
      snowDepthM: opt(snowDAll, hi),
      wetBulb: _wetBulb(tNow, rh),
      weatherCode: toD(cur['weather_code'])?.round() ?? 0,
      isDay: (toD(cur['is_day']) ?? 1.0) >= 1,
      soil0: opt(soil0All, hi),
      soil6: opt(soil6All, hi),
      soil18: opt(soil18All, hi),
      soil54: opt(soil54All, hi),
      soil0Past3dAvg: soil0Past,
      pressureLevels: pressureLevels,
      hourly: hours,
      daily: days,
      nowcast: nowcast,
      ensembleMembers: ens.members,
      ensembleSnowProb: ens.snowProb,
      ensembleRainProb: ens.rainProb,
      modelTemp24h: temp24,
      modelPrecip24h: prec24,
      aqPm10: air.pm10,
      aqPm25: air.pm25,
      aqDust: air.dust,
    );
  }
}

/// Stull (2011) ıslak termometre formülü. T °C, RH %.
double _wetBulb(double t, double rh) {
  final r = math.min(math.max(rh, 1.0), 100.0);
  return t * math.atan(0.151977 * math.sqrt(r + 8.313659)) +
      math.atan(t + r) -
      math.atan(r - 1.676331) +
      0.00391838 * math.pow(r, 1.5).toDouble() * math.atan(0.023101 * r) -
      4.686035;
}

/// Magnus formülü (a=17.625, b=243.04). T °C, RH %.
double _dewPoint(double t, double rh) {
  const a = 17.625;
  const b = 243.04;
  final r = math.max(rh, 0.1);
  final g = math.log(r / 100) + a * t / (b + t);
  return b * g / (a - g);
}

class _Ensemble {
  const _Ensemble({required this.members, required this.snowProb, required this.rainProb});
  final int members;
  final double snowProb, rainProb;
}

class _Air {
  const _Air({required this.pm10, required this.pm25, required this.dust});
  final double pm10, pm25, dust;
}

/// Ağırlıklı ortalama ([OpenMeteoService.blendWeights]; bilinmeyen anahtar .1 sayılır).
double weightedMean(Map<String, double> v) {
  var sw = 0.0, sv = 0.0;
  for (final e in v.entries) {
    final w = OpenMeteoService.blendWeights[e.key] ?? .1;
    sw += w;
    sv += w * e.value;
  }
  return sw == 0 ? double.nan : sv / sw;
}

/// Open-Meteo'nun yerel saat metnini ("2026-12-01T14:00") gerçek ana çevirir (cihaz saatiyle DateTime).
/// [offsetSec] yoksa metin olduğu gibi okunur.
DateTime Function(String) localTimeParser(double? offsetSec) => (iso) {
      final d = DateTime.parse(iso);
      if (offsetSec == null || d.isUtc) return d;
      return DateTime.utc(d.year, d.month, d.day, d.hour, d.minute).subtract(Duration(seconds: offsetSec.round())).toLocal();
    };

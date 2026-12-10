// Open-Meteo tabanlı anlık görüntü (WeatherSnapshot) servisi. Saf Dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

import '../data/models.dart';
import '../engine/day_code.dart';
import '../engine/nowcast.dart';
import '../engine/snow_phase.dart';
import 'package:path_provider/path_provider.dart';
import 'api_client.dart';

/// Forecast ve model kıyaslaması zorunludur (hata -> exception).
/// Ensemble ve hava kalitesi başarısızsa varsayılan 0 değerlerle devam edilir.
///
/// Birimler: wind_speed m/s; snowfall cm (Open-Meteo varsayılanı); precipitation mm.
class OpenMeteoService {
  OpenMeteoService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  // Ensemble ve model kıyası pahalı ve seyrek değişir. Open-Meteo bir isteği değişken × üye sayısına göre sayar
  // (ölçülen, X-RateLimit-Cost: ensemble 48,8, ana tahmin 6,8, model kıyası 3,6); ücretsiz sınır IP başına dakikada 600,
  // saatte 5.000, günde 10.000. Yeni model koşuları 1–6 saatte bir gelir; bu yüzden aynı yer için ensemble en çok
  // [ensEvery], model kıyası [modelsEvery] aralıkla indirilir, arada son sağlam veri kullanılır (turbo modda dakikada bir
  // yenilemede bile günlük sınır dolmasın). İstek anlık düşerse de en fazla [_reuseFor] eski veri kullanılır ki kar
  // ihtimali bir yenilemeden diğerine zıplamasın (ör. %38 -> %64). Önbellek bu nesne yaşadıkça tutulur (ana ekran tek
  // nesne kullanır); arka plan görevi her çalışmada son veri dosyasından başlatır (bkz. [_seed]).
  @visibleForTesting
  static Duration ensEvery = const Duration(minutes: 60), modelsEvery = const Duration(minutes: 20);
  ({GeoPoint2 p, DateTime t, Map<String, dynamic> j})? _lastModels;
  ({GeoPoint2 p, DateTime t, EnsembleSummary e})? _lastEns;
  static const _reuseFor = Duration(hours: 3);
  static bool _samePlace(GeoPoint2 a, GeoPoint2 b) => (a.lat - b.lat).abs() < .01 && (a.lon - b.lon).abs() < .01;
  static bool _youngerThan(GeoPoint2 cached, DateTime t, GeoPoint2 p, Duration max) {
    final age = DateTime.now().difference(t);
    return _samePlace(cached, p) && !age.isNegative && age < max;
  }

  /// GET + JSON; zaman aşımı, bağlantı kopması ya da sunucu hatasında (5xx) kısa bir aradan sonra bir kez daha dener.
  /// (Open-Meteo bazen tek bir isteği anlık bekletiyor; ikinci deneme genelde hemen döner.)
  Future<dynamic> _get(Uri uri) async {
    try {
      return await getJson(_client, uri);
    } catch (e) {
      final transient = e is TimeoutException || e is http.ClientException || e is SocketException || '$e'.startsWith('Exception: HTTP 5');
      if (!transient) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      return getJson(_client, uri);
    }
  }

  static const _pressureLevels = [1000, 925, 850, 700, 500, 300];
  static const _compareModels = ['ecmwf_ifs025', 'gfs_seamless', 'icon_seamless', 'gem_seamless', 'ukmo_seamless', 'meteofrance_seamless'];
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
  static const blendWeights = {
    'best': .30, 'ecmwf_ifs025': .30, 'icon_seamless': .15, 'gfs_seamless': .15, 'gem_seamless': .10,
    'ukmo_seamless': .15, 'meteofrance_seamless': .10,
  };

  /// [save]: yanıt "son veri" dosyasına yazılsın mı (yalnızca ana ekran ve arka plan görevi; başka şehir sorguları yazmaz).
  Future<WeatherSnapshot> fetch(GeoPoint2 p, {bool save = false}) async {
    if (save) await _seed(p);
    final res = await Future.wait<Object?>([
      _get(_forecastUri(p)),
      _modelsSafe(p),
      _ensembleSafe(p),
      _airSafe(p),
    ]);
    final snap = _build(p, asMap(res[0]), asMap(res[1]), res[2] as EnsembleSummary, res[3] as _Air);
    // Son ham yanıt dosyaya: uygulama açılışta beklemeden gösterir (arka plan görevi de yazar; Hive değil)
    if (save) await _saveLast(p, res);
    return snap;
  }

  // ── Son veri önbelleği (dosya) ──────────────────────────────────────────
  static Future<File> _lastFile() async => File('${(await getApplicationSupportDirectory()).path}/wx_last.json');

  Future<void> _saveLast(GeoPoint2 p, List<Object?> res) async {
    try {
      final e = res[2] as EnsembleSummary, a = res[3] as _Air;
      final le = _lastEns, lm = _lastModels;
      final body = jsonEncode({
        'v': 1, 't': DateTime.now().millisecondsSinceEpoch, 'p': p.toJson(), 'f': res[0], 'mm': res[1],
        'ens': [e.members, e.snowProb, e.rainProb], 'ensd': {for (final d in e.days.entries) d.key: [d.value.prob, d.value.lo, d.value.hi, d.value.mid]},
        'air': [a.pm10, a.pm25, a.dust],
        // ensemble ve model kıyasının GERÇEK indirme zamanı (önbellekten geldiyse eski zamanı): [_seed] için
        if (le != null && identical(le.e, e)) 'ens_t': le.t.millisecondsSinceEpoch,
        if (lm != null && identical(lm.j, res[1])) 'mm_t': lm.t.millisecondsSinceEpoch,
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
      final a = j['air'] as List;
      final snap = OpenMeteoService()._build(
        GeoPoint2.fromJson((j['p'] as Map).cast<String, dynamic>()), rollForward(asMap(j['f']), DateTime.now()), asMap(j['mm']),
        _ensFromJson(j),
        _Air(pm10: (a[0] as num).toDouble(), pm25: (a[1] as num).toDouble(), dust: (a[2] as num).toDouble()),
        fetchedAt: t,
      );
      return snap.copyWith(fromCache: true);
    } catch (_) {
      return null;
    }
  }

  static EnsembleSummary _ensFromJson(Map<String, dynamic> j) {
    final e = j['ens'] as List;
    final ed = asMap(j['ensd']);
    return EnsembleSummary(members: (e[0] as num).toInt(), snowProb: (e[1] as num).toDouble(), rainProb: (e[2] as num).toDouble(), days: {
      for (final d in ed.entries)
        if (d.value is List && (d.value as List).length >= 4)
          d.key: EnsDay(prob: toD((d.value as List)[0]) ?? 0, lo: toD((d.value as List)[1]) ?? 0, hi: toD((d.value as List)[2]) ?? 0,
              mid: toD((d.value as List)[3]) ?? 0),
    });
  }

  /// Arka plan görevi (ve uygulama açılışı) yeni nesneyle başlar: son veri dosyasındaki ensemble ve model kıyası
  /// (aynı yer, kendi indirme zamanlarıyla) önbelleğe alınır ki pahalı istekler her 15 dakikada tekrarlanmasın.
  Future<void> _seed(GeoPoint2 p) async {
    if (_lastEns != null || _lastModels != null) return;
    try {
      final f = await _lastFile();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final fp = GeoPoint2.fromJson((j['p'] as Map).cast<String, dynamic>());
      if (!_samePlace(fp, p)) return;
      final et = toD(j['ens_t']), mt = toD(j['mm_t']);
      final e = _ensFromJson(j);
      if (et != null && e.members > 0) _lastEns = (p: fp, t: DateTime.fromMillisecondsSinceEpoch(et.toInt()), e: e);
      final mm = asMap(j['mm']);
      if (mt != null && asMap(mm['hourly']).isNotEmpty) _lastModels = (p: fp, t: DateTime.fromMillisecondsSinceEpoch(mt.toInt()), j: mm);
    } catch (_) {}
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
  /// Kar/yağmur ayrımı ana ekranla aynı yöntemle (yerin yüksekliğinde; burada tek model, modelin kendi kar payıyla).
  Future<PlaceNow> fetchLite(GeoPoint2 p) async {
    final j = asMap(await getJson(_client, Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': coord(p.lat),
      'longitude': coord(p.lon),
      'current': 'temperature_2m,weather_code,is_day,wind_speed_10m,precipitation,cloud_cover',
      'daily': 'temperature_2m_max,temperature_2m_min,weather_code,precipitation_sum,snowfall_sum,wind_speed_10m_max',
      // günün genel ikonu için (günlük kod günün en kötü saatidir) ve yerin yüksekliğinde kar/yağmur için
      'hourly': 'weather_code,precipitation,snowfall,cloud_cover,precipitation_probability,temperature_2m,relative_humidity_2m,freezing_level_height',
      'forecast_days': '7',
      'wind_speed_unit': 'ms',
      'timezone': 'auto',
    })));
    final cur = asMap(j['current']);
    final d = asMap(j['daily']);
    final hj = asMap(j['hourly']);
    final times = strList(hj['time']);
    final hPr = numList(hj['precipitation']), hSn = numList(hj['snowfall']), hWc = numList(hj['weather_code']);
    final hCc = numList(hj['cloud_cover']), hT = numList(hj['temperature_2m']), hRh = numList(hj['relative_humidity_2m']);
    final hFl = numList(hj['freezing_level_height']), elev = toD(j['elevation']);
    final snow = <double?>[], codes = <double?>[];
    final daySnow = <String, double>{}, dayN = <String, int>{};
    for (var i = 0; i < times.length; i++) {
      final t = opt(hT, i), pr = opt(hPr, i) ?? 0;
      if (t == null) {
        snow.add(opt(hSn, i));
        codes.add(opt(hWc, i));
        continue;
      }
      final fl = opt(hFl, i);
      final f = SnowPhase.fraction(t, opt(hRh, i) ?? 90, modelRatio: _ratio3(hPr, hSn, i),
          freezeAbove: fl == null || elev == null ? null : fl - elev);
      final cm = SnowPhase.snowCm(pr, f, t);
      snow.add(cm);
      codes.add(SnowPhase.hourCode(base: (opt(hWc, i) ?? 0).round(), precip: pr, snow: cm, frac: f, cloud: opt(hCc, i) ?? double.nan).toDouble());
      if (times[i].length >= 10) {
        final k = times[i].substring(0, 10);
        daySnow[k] = (daySnow[k] ?? 0) + cm;
        dayN[k] = (dayN[k] ?? 0) + 1;
      }
    }
    final byDay = hoursByDay(times, code: codes, precip: hPr, snow: snow, cloud: hCc,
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
              precipSum: at(numList(d['precipitation_sum']), i),
              snowSum: (dayN[t] ?? 0) >= 12 ? daySnow[t]! : at(numList(d['snowfall_sum']), i),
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
        'hourly': 'temperature_2m,relative_humidity_2m,precipitation,snowfall',
        'daily': 'temperature_2m_max,temperature_2m_min',
        'past_days': '1',
        'timezone': 'auto',
      });

  // Ensemble saatleri yerin yerel saatiyle (günlük kar ihtimali yerel güne göre).
  Uri _ensembleUri(GeoPoint2 p) => Uri.https('ensemble-api.open-meteo.com', '/v1/ensemble', {
        'latitude': coord(p.lat),
        'longitude': coord(p.lon),
        'models': _ensembleModels,
        'hourly': 'temperature_2m,relative_humidity_2m,precipitation,snowfall',
        'timezone': 'auto',
      });

  Uri _airUri(GeoPoint2 p) => Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
        'latitude': coord(p.lat),
        'longitude': coord(p.lon),
        'current': 'pm10,pm2_5,dust',
      });

  // ---------------------------------------------------------- yardımcı çağrılar

  Future<EnsembleSummary> _ensembleSafe(GeoPoint2 p) async {
    final c = _lastEns;
    if (c != null && _youngerThan(c.p, c.t, p, ensEvery)) return c.e; // yeni ensemble koşusu henüz yok sayılır: istek yok
    try {
      final e = summarizeEnsemble(asMap(await _get(_ensembleUri(p))), DateTime.now());
      if (e.members > 0) {
        _lastEns = (p: p, t: DateTime.now(), e: e);
        return e;
      }
    } catch (_) {}
    return c != null && _youngerThan(c.p, c.t, p, _reuseFor) ? c.e : const EnsembleSummary(members: 0, snowProb: 0, rainProb: 0);
  }

  /// Ensemble üyelerinden (≈120 olası hava gidişatı) kar: her üyenin her saatine yerin yüksekliğinde kar payı ve
  /// sıcaklığa bağlı kar oranı uygulanır (ana tahminle aynı yöntem). Sonraki 24 saatte kar/yağmur gören üye yüzdesi
  /// ve gün gün: en az 1 cm kar ihtimali ile kar miktarının %10 / %50 / %90 değerleri.
  @visibleForTesting
  static EnsembleSummary summarizeEnsemble(Map<String, dynamic> j, DateTime now) {
    final hourly = asMap(j['hourly']);
    final times = strList(hourly['time']);
    if (times.isEmpty) return const EnsembleSummary(members: 0, snowProb: 0, rainProb: 0);
    final off = toD(j['utc_offset_seconds']) ?? 0;
    final l = now.toUtc().add(Duration(seconds: off.round()));
    String two(int v) => v.toString().padLeft(2, '0');
    final i0 = idxAtOrBefore(times, '${l.year.toString().padLeft(4, '0')}-${two(l.month)}-${two(l.day)}T${two(l.hour)}:00');
    final dayOf = [for (final t in times) t.length >= 10 ? t.substring(0, 10) : ''];
    final perDay = <String, List<double>>{};
    var members = 0, snowHits = 0, rainHits = 0;
    for (final e in hourly.entries) {
      // "precipitation", "precipitation_member01", "precipitation_member01_ncep_gefs025" …: her biri bir üye
      if (!e.key.startsWith('precipitation')) continue;
      final sfx = e.key.substring('precipitation'.length);
      final pr = numList(e.value);
      final t = numList(hourly['temperature_2m$sfx']);
      if (!pr.any((v) => v != null) || !t.any((v) => v != null)) continue;
      final rh = numList(hourly['relative_humidity_2m$sfx']), sn = numList(hourly['snowfall$sfx']);
      members++;
      final day = <String, double>{}, hours = <String, int>{};
      var snow24 = 0.0, rain24 = 0.0;
      for (var i = 0; i < times.length; i++) {
        final pi = opt(pr, i), ti = opt(t, i);
        if (pi == null || ti == null) continue;
        hours[dayOf[i]] = (hours[dayOf[i]] ?? 0) + 1;
        if (pi <= 0) continue;
        final f = SnowPhase.fraction(ti, opt(rh, i) ?? 90, modelRatio: _ratio3(pr, sn, i));
        final cm = SnowPhase.snowCm(pi, f, ti);
        day[dayOf[i]] = (day[dayOf[i]] ?? 0) + cm;
        if (i >= i0 && i < i0 + 24) {
          snow24 += cm;
          rain24 += pi * (1 - f);
        }
      }
      if (snow24 >= .1) snowHits++;
      if (rain24 >= .1) rainHits++;
      for (final h in hours.entries) {
        if (h.value >= 20) (perDay[h.key] ??= []).add(day[h.key] ?? 0);
      }
    }
    if (members == 0) return const EnsembleSummary(members: 0, snowProb: 0, rainProb: 0);
    double q(List<double> a, double x) => a[math.min(a.length - 1, (x * (a.length - 1)).round())];
    return EnsembleSummary(
      members: members,
      snowProb: snowHits * 100.0 / members,
      rainProb: rainHits * 100.0 / members,
      days: {
        for (final d in perDay.entries)
          if (d.value.length >= 5)
            d.key: (() {
              final a = d.value..sort();
              return EnsDay(prob: a.where((v) => v >= 1).length * 100.0 / a.length, lo: q(a, .1), mid: q(a, .5), hi: q(a, .9));
            })(),
      },
    );
  }

  /// Modelin kendi kar payı (kar suyu / yağış), 3 saatlik pencerede; yağış yoksa null.
  static double? _ratio3(List<double?> pr, List<double?> sn, int i) {
    var p3 = 0.0, s3 = 0.0;
    var any = false;
    for (var k = i - 1; k <= i + 1; k++) {
      final p = opt(pr, k), sv = opt(sn, k);
      if (p == null || sv == null) continue;
      p3 += p;
      s3 += sv;
      any = true;
    }
    return any && p3 >= .1 ? math.min(1.0, s3 / SnowPhase.omCmPerMm / p3) : null;
  }

  /// Model kıyas/ortak tahmin verisi; alınamazsa aynı yerin son sağlam yanıtı (≤ [_reuseFor]), o da yoksa boş
  /// (tek modelle devam edilir, uygulama durmaz). Eski yanıt saat saat zamana göre hizalanır.
  Future<Map<String, dynamic>> _modelsSafe(GeoPoint2 p) async {
    final c = _lastModels;
    if (c != null && _youngerThan(c.p, c.t, p, modelsEvery)) return c.j;
    try {
      final j = asMap(await _get(_modelsUri(p)));
      if (asMap(j['hourly']).isNotEmpty) {
        _lastModels = (p: p, t: DateTime.now(), j: j);
        return j;
      }
    } catch (_) {}
    return c != null && _youngerThan(c.p, c.t, p, _reuseFor) ? c.j : const <String, dynamic>{};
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

  // ------------------------------------------------------------- snapshot

  WeatherSnapshot _build(GeoPoint2 p, Map<String, dynamic> f, Map<String, dynamic> mm,
      EnsembleSummary ens, _Air air, {DateTime? fetchedAt}) {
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
    final minPr = opt(mPrAll, mi);
    // minutely_15 değeri o zamandan ÖNCEKİ 15 dakikanın toplamıdır: dilimin başlangıcıyla sakla.
    // Şu anı içeren dilimden başlayarak ~3 saat.
    final ncIdx = [for (var i = mi + 1; i < math.min(mTimes.length, mi + 13); i++) i];
    final ncStart = [for (final i in ncIdx) lt(mTimes[i]).subtract(const Duration(minutes: 15))];
    // Gerçek 15 dakikalık veri yoksa (Türkiye dahil çoğu yer) saatlik tahmin dörde bölünmüştür: dakika iddiası yok.
    final coarse = !Nowcast.native15(p.lat, p.lon) || !Nowcast.subHourly(ncStart, [for (final i in ncIdx) opt(mPrAll, i) ?? 0]);

    final pressureLevels = <int, Map<String, double>>{
      for (final lv in _pressureLevels)
        lv: {
          'temp': at(h('temperature_${lv}hPa'), hi),
          'rh': at(h('relative_humidity_${lv}hPa'), hi),
          'windSpeed': at(h('wind_speed_${lv}hPa'), hi),
          'geopotential': at(h('geopotential_height_${lv}hPa'), hi),
        },
    };

    // ── Çok modelli ortak tahmin: sıcaklık, nem, yağış; kar payı yerin GERÇEK yüksekliğinde ──
    // Her saat: 'best' (Open-Meteo'nun bölgeye en uygun seçimi) + kıyas modelleri ağırlıklı ortalanır. Kar payı,
    // yerin yüksekliğine indirgenmiş ortak sıcaklık/nem ve modellerin kendi kar/yağmur ayrımından (SnowPhase);
    // santim, sıcaklığa bağlı kar oranıyla. Saat kodu (kar / karla karışık / yağmur) da buna göre yeniden kurulur.
    final ppAll = h('precipitation_probability');
    final mHourly = asMap(mm['hourly']);
    final mTimes2 = strList(mHourly['time']);
    final mIdx = {for (var k = 0; k < mTimes2.length; k++) mTimes2[k]: k};
    List<double?> aligned(String v, String m) {
      final src = numList(mHourly['${v}_$m']);
      return [for (final t in times) mIdx[t] == null ? null : opt(src, mIdx[t]!)];
    }
    final srcT = {'best': tAll, for (final m in _compareModels) m: aligned('temperature_2m', m)};
    final srcRh = {'best': rhAll, for (final m in _compareModels) m: aligned('relative_humidity_2m', m)};
    final srcP = {'best': prAll, for (final m in _compareModels) m: aligned('precipitation', m)};
    final srcS = {'best': snAll, for (final m in _compareModels) m: aligned('snowfall', m)};
    final elevDem = toD(f['elevation']) ?? p.elevation;
    final n = times.length;
    final dayOf = [for (final t in times) t.length >= 10 ? t.substring(0, 10) : ''];
    final blendT = List<double?>.filled(n, null), blendRh = List<double>.filled(n, double.nan);
    final hP = List<double>.filled(n, 0), hS = List<double>.filled(n, 0);
    final hF = List<double>.filled(n, double.nan), hR = List<double>.filled(n, double.nan);
    final hCode = List<int>.filled(n, 0), probs = <double>[];
    // kaynak başına günlük kar (cm) ve veri saati: modellerin kendi arasındaki uyum (kar ihtimaline katılır)
    final srcDaySnow = <String, Map<String, double>>{}, srcDayHours = <String, Map<String, int>>{};
    var blendN = 0;
    // Donma seviyesinin yerden yüksekliği (m): kar payı modelinin dördüncü girdisi (ana tahminin modelinden).
    double? freezeAbove(int i) {
      final fl = opt(frzAll, i);
      return fl == null || elevDem == null ? null : fl - elevDem;
    }
    for (var i = 0; i < n; i++) {
      final fa = freezeAbove(i);
      final tv = <String, double>{}, rv = <String, double>{}, pv = <String, double>{}, ratio = <String, double>{};
      for (final src in srcT.keys) {
        final t = opt(srcT[src]!, i), r = opt(srcRh[src]!, i), pr = opt(srcP[src]!, i);
        final q = _ratio3(srcP[src]!, srcS[src]!, i);
        if (t != null) tv[src] = t;
        if (r != null) rv[src] = r;
        if (pr != null) pv[src] = pr;
        if (q != null) ratio[src] = q;
        if (t != null && pr != null) {
          final hrs = srcDayHours[src] ??= {};
          hrs[dayOf[i]] = (hrs[dayOf[i]] ?? 0) + 1;
          final cm = SnowPhase.snowCm(pr, SnowPhase.fraction(t, r ?? 90, modelRatio: q, freezeAbove: fa), t);
          if (cm > 0) (srcDaySnow[src] ??= {}).update(dayOf[i], (v) => v + cm, ifAbsent: () => cm);
        }
      }
      final base = opt(tAll, i);
      final t = tv.length >= 2 ? weightedMean(tv) : base;
      blendT[i] = t;
      if (i == hi) blendN = tv.length;
      final rh = rv.length >= 2 ? weightedMean(rv) : (opt(rhAll, i) ?? double.nan);
      blendRh[i] = rh;
      final pr = pv.length >= 2 ? weightedMean(pv) : (opt(prAll, i) ?? 0.0);
      hP[i] = pr;
      final r = ratio.isEmpty ? null : weightedMean(ratio);
      hR[i] = r ?? double.nan;
      final tt = t ?? double.nan;
      final fr = SnowPhase.fraction(tt, rh, modelRatio: r, freezeAbove: fa);
      hF[i] = fr;
      hS[i] = SnowPhase.snowCm(pr, fr, tt);
      // yağış ikonu için çoğunluk: kaynakların (ağırlıkça) ≥ %40'ı yağış görmeli ya da ortalama ≥ 0,3 mm;
      // tek modelin ıslak saati ortalamada "0,1 mm" yapıp her saate yağmur ikonu koymasın (miktar yine toplamlara girer)
      final share = pv.length >= 2 ? weightedMean({for (final e in pv.entries) e.key: e.value >= .1 ? 1.0 : 0.0}) : (pr >= .1 ? 1.0 : 0.0);
      final wetHour = pr >= .1 && (share >= .4 || pr >= .3);
      hCode[i] = SnowPhase.hourCode(base: at(wcAll, i).round(), precip: wetHour ? pr : 0, snow: hS[i], frac: fr, cloud: opt(ccAll, i) ?? double.nan);
      final pp = opt(ppAll, i);
      probs.add(pp ?? (pv.length >= 3 ? 100 * share : double.nan));
    }
    double hum(int i) => blendRh[i].isFinite ? blendRh[i] : at(rhAll, i);

    // 15 dakikalık yağış: miktar modelin, kar/yağmur ayrımı o saatin ortak kar payıyla (saatlik listeyle tutarlı)
    final nowcast = <NowPoint>[
      for (var k = 0; k < ncIdx.length; k++)
        (() {
          final pr = opt(mPrAll, ncIdx[k]) ?? 0;
          final j = idxAtOrBefore(times, mTimes[ncIdx[k]]);
          return NowPoint(ncStart[k], pr, j < n ? SnowPhase.snowCm(pr, hF[j], blendT[j] ?? double.nan) : 0, coarse: coarse);
        })(),
    ];

    final hours = <HourPoint>[
      for (var i = 0; i < n; i++)
        HourPoint(
          time: lt(times[i]),
          temp: blendT[i] ?? at(tAll, i),
          precip: hP[i],
          snowfall: hS[i],
          windSpeed: at(wsAll, i),
          windDir: at(wdAll, i),
          cloud: at(ccAll, i),
          humidity: hum(i),
          dewPoint: _dewPoint(blendT[i] ?? at(tAll, i), hum(i)),
          weatherCode: hCode[i],
          precipProb: probs[i],
          pressure: opt(pmAll, i) ?? double.nan,
          uv: opt(uvAll, i) ?? double.nan,
          gust: opt(wgAll, i) ?? double.nan,
          surface: opt(soil0All, i) ?? double.nan,
          soil6: opt(soil6All, i) ?? double.nan,
          snowFrac: hF[i],
          snowRatio: hR[i],
          freezeAbove: freezeAbove(i) ?? double.nan,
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
    final byDay = hoursByDay(times, code: [for (final c in hCode) c.toDouble()], precip: hP, snow: hS, cloud: ccAll, prob: probs);
    // Günlük toplamlar saatlik ortak tahminden; kar çizgisi yağışla ağırlıklı
    final dayP = <String, double>{}, dayS = <String, double>{}, dayN = <String, int>{};
    final lvlW = <String, double>{}, lvlS = <String, double>{};
    for (var i = 0; i < n; i++) {
      final d = dayOf[i];
      dayN[d] = (dayN[d] ?? 0) + 1;
      dayP[d] = (dayP[d] ?? 0) + hP[i];
      dayS[d] = (dayS[d] ?? 0) + hS[i];
      final t = blendT[i];
      if (hP[i] >= .1 && t != null && blendRh[i].isFinite && elevDem != null) {
        lvlW[d] = (lvlW[d] ?? 0) + hP[i];
        lvlS[d] = (lvlS[d] ?? 0) + hP[i] * SnowPhase.snowLevel(t, blendRh[i], elevDem);
      }
    }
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
    DayPoint mkDay(int i) {
      final d = dTimes[i];
      final (tHi, tLo) = dayBlend(i);
      final full = (dayN[d] ?? 0) >= 12;
      final sSum = full ? dayS[d]! : at(dSn, i);
      // En az 1 cm kar ihtimali: ensemble üyeleri (%70) + modellerin kendi aralarındaki uyum (%30).
      // Aralık: ensemble %10–%90 (yoksa modellerin en azı–en çoğu); ortak tahmin her zaman aralığın içinde.
      final det = <String, double>{};
      final detV = <double>[];
      for (final src in srcT.keys) {
        if ((srcDayHours[src]?[d] ?? 0) < 20) continue;
        final v = srcDaySnow[src]?[d] ?? 0;
        det[src] = v >= 1 ? 1.0 : 0.0;
        detV.add(v);
      }
      final e = ens.days[d];
      final detProb = det.length >= 2 ? 100 * weightedMean(det) : double.nan;
      final prob = e == null ? detProb : detProb.isFinite ? .7 * e.prob + .3 * detProb : e.prob;
      var lo = e?.lo ?? (detV.length >= 2 ? detV.reduce(math.min) : double.nan);
      var up = e?.hi ?? (detV.length >= 2 ? detV.reduce(math.max) : double.nan);
      if (lo.isFinite) lo = math.min(lo, sSum);
      if (up.isFinite) up = math.max(up, sSum);
      final lw = lvlW[d] ?? 0;
      return DayPoint(
        date: DateTime.parse(d),
        tMax: tHi,
        tMin: tLo,
        precipSum: full ? dayP[d]! : at(dPr, i),
        snowSum: sSum,
        windMax: at(dWm, i),
        weatherCode: representativeDayCode(byDay[d] ?? const [], at(dWc, i).round()),
        sunrise: i < dRise.length && DateTime.tryParse(dRise[i]) != null ? lt(dRise[i]) : null,
        sunset: i < dSet.length && DateTime.tryParse(dSet[i]) != null ? lt(dSet[i]) : null,
        precipProb: opt(dPp, i) ?? double.nan,
        snowProb: prob,
        snowLo: lo,
        snowHi: up,
        snowLevel: lw >= .5 ? lvlS[d]! / lw : double.nan,
      );
    }
    final days = <DayPoint>[for (var i = 0; i < dTimes.length; i++) mkDay(i)];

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
    final precipNow = minPr ?? toD(cur['precipitation']) ?? 0.0;
    final fNow = SnowPhase.fraction(tNow, rh, modelRatio: hi < n && hR[hi].isFinite ? hR[hi] : null, freezeAbove: hi < n ? freezeAbove(hi) : null);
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
      precip: precipNow,
      snowfall: SnowPhase.snowCm(precipNow, fNow, tNow),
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

/// Ensemble özeti: üye sayısı, sonraki 24 saatte kar / yağmur gören üye yüzdesi ve gün gün kar dağılımı.
class EnsembleSummary {
  const EnsembleSummary({required this.members, required this.snowProb, required this.rainProb, this.days = const {}});
  final int members;
  final double snowProb, rainProb;
  /// Yerel gün ("2026-12-11") → kar dağılımı.
  final Map<String, EnsDay> days;
}

/// Bir günün ensemble kar dağılımı: en az 1 cm kar ihtimali (%) ve kar miktarının %10 / %50 / %90 değerleri (cm).
class EnsDay {
  const EnsDay({required this.prob, required this.lo, required this.mid, required this.hi});
  final double prob, lo, mid, hi;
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

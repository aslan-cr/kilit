// Kar doğruluğu (3.10.0): yerin yüksekliğinde kar/yağmur ayrımı, çok modelli miktar, sıcaklığa bağlı kar oranı,
// ensemble'dan günlük kar ihtimali ve aralığı.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/day_code.dart';
import 'package:skynav/engine/snow_phase.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/services/open_meteo_service.dart';
import 'package:skynav/ui/wx_glyph.dart';

import 'accuracy_test.dart' as acc;

final now = DateTime(2026, 12, 9, 12, 15);
final fri = DateTime(2026, 12, 11);
bool inEvent(DateTime h) => !h.isBefore(fri.add(const Duration(hours: 3))) && !h.isAfter(fri.add(const Duration(hours: 11)));

/// Cuma 03–11 arası yağış: best 2 mm/sa; Open-Meteo hepsini kar sayıyor (1,4 cm/sa = 0,7 cm/mm).
Map<String, dynamic> forecastEvent(double t) {
  final f = acc.forecast(now);
  final h = f['hourly'] as Map<String, dynamic>;
  final times = [for (final s in h['time'] as List) DateTime.parse(s as String)];
  List<num> set(String k, num v) => [for (var i = 0; i < times.length; i++) inEvent(times[i]) ? v : (h[k] as List)[i] as num];
  h['temperature_2m'] = set('temperature_2m', t);
  h['relative_humidity_2m'] = set('relative_humidity_2m', 95);
  h['precipitation'] = set('precipitation', 2.0);
  h['snowfall'] = set('snowfall', 1.4);
  h['weather_code'] = set('weather_code', 73);
  h['freezing_level_height'] = set('freezing_level_height', math.max(0, 550 + t / .0065)); // sıcaklıkla tutarlı
  return f;
}

/// Modeller: ECMWF 1, ICON 3, GFS 0, GEM 2 mm/sa; yağanların hepsi modele göre kar.
Map<String, dynamic> modelsEvent(double t) {
  final m = acc.models(now);
  final h = m['hourly'] as Map<String, dynamic>;
  final times = [for (final s in h['time'] as List) DateTime.parse(s as String)];
  const pr = {'ecmwf_ifs025': 1.0, 'icon_seamless': 3.0, 'gfs_seamless': 0.0, 'gem_seamless': 2.0};
  for (final e in pr.entries) {
    h['temperature_2m_${e.key}'] = [for (final x in times) inEvent(x) ? t : 10.0];
    h['relative_humidity_2m_${e.key}'] = [for (final x in times) inEvent(x) ? 95.0 : 60.0];
    h['precipitation_${e.key}'] = [for (final x in times) inEvent(x) ? e.value : 0.0];
    h['snowfall_${e.key}'] = [for (final x in times) inEvent(x) ? e.value * .7 : 0.0];
  }
  return m;
}

/// Ensemble: 10 üye; Cuma 03–11 arası 2 mm/sa. İlk 6 üye −3 °C (kar), son 4 üye +4 °C (yağmur).
Map<String, dynamic> ensembleEvent() {
  final d0 = DateTime(now.year, now.month, now.day);
  final hours = [for (var i = 0; i < 24 * 7; i++) d0.add(Duration(hours: i))];
  final hourly = <String, dynamic>{'time': [for (final h in hours) acc.iso(h)]};
  for (var m = 1; m <= 10; m++) {
    final sfx = '_member${m.toString().padLeft(2, '0')}';
    final t = m <= 6 ? -3.0 : 4.0;
    hourly['temperature_2m$sfx'] = [for (final h in hours) inEvent(h) ? t : 8.0];
    hourly['relative_humidity_2m$sfx'] = [for (final h in hours) inEvent(h) ? 95.0 : 60.0];
    hourly['precipitation$sfx'] = [for (final h in hours) inEvent(h) ? 2.0 : 0.0];
    hourly['snowfall$sfx'] = [for (final h in hours) inEvent(h) ? (m <= 6 ? 1.4 : 0.0) : 0.0];
  }
  return {'utc_offset_seconds': 0, 'hourly': hourly};
}

MockClient mock(double t, {bool ensemble = false}) => MockClient((r) async {
      if (r.url.host == 'api.open-meteo.com' && r.url.queryParameters.containsKey('models')) {
        return http.Response(jsonEncode(modelsEvent(t)), 200);
      }
      if (r.url.host == 'api.open-meteo.com') return http.Response(jsonEncode(forecastEvent(t)), 200);
      if (r.url.host == 'ensemble-api.open-meteo.com' && ensemble) return http.Response(jsonEncode(ensembleEvent()), 200);
      return http.Response('yok', 404);
    });

void main() {
  group('SnowPhase', () {
    test('Jennings 2018: kuru havada +3 °C\'de bile kar olabilir, nemlide olmaz', () {
      expect(SnowPhase.jennings(0, 100), closeTo(.739, .001));
      expect(SnowPhase.jennings(3, 60), greaterThan(.5)); // kuru hava: buharlaşma soğutur
      expect(SnowPhase.jennings(3, 95), lessThan(.15));
      expect(SnowPhase.jennings(-2, 90), greaterThan(.95));
      expect(SnowPhase.jennings(6, 90), lessThan(.01));
    });

    test('kar payı (Türkiye METAR kalibrasyonu): ılıkta yağmur, soğukta kar, sınırda karışık', () {
      // +4,5 °C, modeller yağmur, donma seviyesi ~800 m yukarıda: yağmur (gözlemlerde bu saatlerin %5'i kar)
      expect(SnowPhase.fraction(4.5, 86, modelRatio: 0, freezeAbove: 780), lessThan(SnowPhase.rainBelow));
      expect(SnowPhase.fraction(-3, 95, modelRatio: 1, freezeAbove: -300), greaterThan(.95));
      // +1..2 °C: modeller "yağmur" dese de gözlemlerde saatlerin ~%44'ü kar → karla karışık
      final mid = SnowPhase.fraction(1.5, 90, modelRatio: .03, freezeAbove: 480);
      expect(mid, inInclusiveRange(SnowPhase.rainBelow, SnowPhase.snowFrom));
      // modelin ayrımı ve donma seviyesi kararı yönlendirir
      expect(SnowPhase.fraction(1, 95, modelRatio: 1), greaterThan(SnowPhase.fraction(1, 95, modelRatio: 0)));
      expect(SnowPhase.fraction(1, 95, modelRatio: .5, freezeAbove: 100), greaterThan(SnowPhase.fraction(1, 95, modelRatio: .5, freezeAbove: 900)));
      // modelde yağış yoksa yalnızca sıcaklık/nem (aynı veriyle uydurulmuş)
      expect(SnowPhase.fraction(0, 100), closeTo(1 / (1 + math.exp(-(11.42767 - .0947 * 100))), 1e-9));
    });

    test('kar oranı sıcaklığa bağlı: ıslak kar 7:1, soğuk kar 15:1', () {
      expect(SnowPhase.cmPerMm(2), .7);
      expect(SnowPhase.cmPerMm(0), .85);
      expect(SnowPhase.cmPerMm(-3), closeTo(1.0667, 1e-4));
      expect(SnowPhase.cmPerMm(-20), 1.5);
      // yağmur sayılan saatte kar yazılmaz
      expect(SnowPhase.snowCm(5, .2, 1), 0);
      expect(SnowPhase.snowCm(2, 1, -3), closeTo(2.1333, 1e-4));
    });

    test('saat kodu: kar / karla karışık (68-69) / yağmur; gök gürültüsü ve donan yağmur korunur', () {
      int code(int base, double p, double f, {double cloud = 90}) =>
          SnowPhase.hourCode(base: base, precip: p, snow: SnowPhase.snowCm(p, f, -1), frac: f, cloud: cloud);
      expect(code(61, 1.5, .9), 73);
      expect(code(61, .4, .9), 71);
      expect(code(80, 2, .9), 86);
      expect(code(80, 1, .9), 85);
      expect(code(73, 1.5, .5), 68);
      expect(code(73, 3, .5), 69);
      expect(code(73, 1.5, .1), 61);
      expect(code(85, 3, .1), 81);
      expect(code(95, 3, .9), 95);
      expect(code(66, 1, .2), 66);
      expect(code(73, .05, .9, cloud: 60), 2); // ortak tahminde yağış yok
      expect(wxFromCode(68), Wx.sleet);
    });

    test('kar çizgisi: +3,5 °C\'de şehrin ~300 m üstü; −3 °C\'de şehrin altı', () {
      expect(SnowPhase.snowLevel(3.5, 95, 556), closeTo(556 + (3.5 - (11.42767 - .0947 * 95) / 1.47554) / .0065, 1e-6));
      expect(SnowPhase.snowLevel(-3, 95, 1362), lessThan(1362));
    });
  });

  group('servis: Cuma kar olayı', () {
    test('Open-Meteo "13 cm kar" der ama şehir +4,5 °C: yağmur, kar 0', () async {
      final s = await OpenMeteoService(client: mock(4.5)).fetch(acc.p);
      final h = s.hourly.firstWhere((h) => h.time == fri.add(const Duration(hours: 6)));
      expect(h.precip, closeTo(.3 * 2 + .3 * 1 + .15 * 3 + .15 * 0 + .1 * 2, 1e-9)); // 5 kaynağın ortalaması
      expect(h.snowfall, 0);
      expect(h.snowFrac, lessThan(SnowPhase.rainBelow));
      expect(wxFromCode(h.weatherCode), Wx.rain);
      final d = s.daily.firstWhere((d) => d.date == fri);
      expect(d.snowSum, 0);
      expect(d.precipSum, closeTo(9 * 1.55, 1e-9));
      expect(wxFromCode(d.weatherCode), Wx.rain);
      expect(d.snowProb, 0);
      // kar çizgisi şehrin (550 m) üstünde
      expect(d.snowLevel, greaterThan(800));
    });

    test('−3 °C: kar; miktar 5 modelin ortalaması ve soğuk kar oranıyla', () async {
      final s = await OpenMeteoService(client: mock(-3)).fetch(acc.p);
      final f = SnowPhase.fraction(-3, 95, modelRatio: 1, freezeAbove: -3 / .0065);
      final h = s.hourly.firstWhere((h) => h.time == fri.add(const Duration(hours: 6)));
      expect(h.snowfall, closeTo(1.55 * f * SnowPhase.cmPerMm(-3), 1e-9));
      expect(wxFromCode(h.weatherCode), Wx.snow);
      final d = s.daily.firstWhere((d) => d.date == fri);
      expect(d.snowSum, closeTo(9 * 1.55 * f * SnowPhase.cmPerMm(-3), 1e-6));
      expect(wxFromCode(d.weatherCode), Wx.snow);
      // modellerin kendi uyumu: GFS kuru, diğerleri kar → %85; aralık GFS'nin 0'ından ICON'un ~29 cm'ine
      expect(d.snowProb, closeTo(85, 1e-9));
      expect(d.snowLo, 0);
      expect(d.snowHi, closeTo(27 * f * SnowPhase.cmPerMm(-3), 1e-6));
      expect(d.snowLevel, lessThan(550));
    });

    test('ensemble: 10 üyeden 6\'sı kar → %60; günlük kar ihtimali ensemble %70 + modeller %30', () async {
      final e = OpenMeteoService.summarizeEnsemble(ensembleEvent(), now);
      expect(e.members, 10);
      final ed = e.days['2026-12-11']!;
      expect(ed.prob, 60);
      expect(ed.lo, 0);
      final cold = 18 * SnowPhase.fraction(-3, 95, modelRatio: 1) * SnowPhase.cmPerMm(-3);
      expect(ed.hi, closeTo(cold, 1e-6));
      expect(e.snowProb, 0); // sonraki 24 saatte kar yok (olay Cuma)
      final s = await OpenMeteoService(client: mock(-3, ensemble: true)).fetch(acc.p);
      final d = s.daily.firstWhere((d) => d.date == fri);
      expect(d.snowProb, closeTo(.7 * 60 + .3 * 85, 1e-9));
      expect(d.snowLo, 0);
      expect(d.snowHi, greaterThanOrEqualTo(d.snowSum));
      expect(s.ensembleMembers, 10);
    });
  });

  group('servis: anlık ağ/sunucu hatası (3.10.1)', () {
    test('modeller ve ensemble anlık düşerse aynı yer için son sağlam veri kullanılır; kar ihtimali zıplamaz', () async {
      // her yenilemede yeniden indirilsin (aralık beklenmesin): yalnız hata davranışı sınanıyor
      final (ens0, mod0) = (OpenMeteoService.ensEvery, OpenMeteoService.modelsEvery);
      OpenMeteoService.ensEvery = Duration.zero;
      OpenMeteoService.modelsEvery = Duration.zero;
      addTearDown(() {
        OpenMeteoService.ensEvery = ens0;
        OpenMeteoService.modelsEvery = mod0;
      });
      var ok = true;
      final calls = <String, int>{};
      final client = MockClient((r) async {
        final kind = r.url.host == 'ensemble-api.open-meteo.com'
            ? 'ens'
            : r.url.queryParameters.containsKey('models') ? 'mod' : r.url.host == 'api.open-meteo.com' ? 'ana' : 'diger';
        calls[kind] = (calls[kind] ?? 0) + 1;
        if (kind == 'ana') return http.Response(jsonEncode(forecastEvent(-3)), 200);
        if (kind == 'mod') return ok ? http.Response(jsonEncode(modelsEvent(-3)), 200) : http.Response('bakim', 503);
        if (kind == 'ens') {
          if (ok) return http.Response(jsonEncode(ensembleEvent()), 200);
          throw http.ClientException('bağlantı koptu');
        }
        return http.Response('yok', 404);
      });
      final svc = OpenMeteoService(client: client);
      final a = await svc.fetch(acc.p);
      final da = a.daily.firstWhere((d) => d.date == fri);
      expect(a.ensembleMembers, 10);
      ok = false;
      calls.clear();
      final b = await svc.fetch(acc.p);
      final db = b.daily.firstWhere((d) => d.date == fri);
      expect(calls['mod'], 2, reason: 'sunucu hatasında bir kez daha denenir');
      expect(calls['ens'], 2, reason: 'bağlantı kopmasında bir kez daha denenir');
      expect(b.ensembleMembers, a.ensembleMembers);
      expect(b.blendModels, a.blendModels);
      expect(db.snowProb, da.snowProb);
      expect(db.snowSum, closeTo(da.snowSum, 1e-9));
      expect(db.snowHi, closeTo(da.snowHi, 1e-9));
      // başka yer: eski veri kullanılmaz (tek modelle devam)
      final far = await svc.fetch(GeoPoint2(acc.p.lat + .5, acc.p.lon, name: 'Uzak'));
      expect(far.ensembleMembers, 0);
      expect(far.blendModels, lessThan(a.blendModels));
      // yeni nesne (ör. arka plan görevi): önbellek yok
      final fresh = await OpenMeteoService(client: client).fetch(acc.p);
      expect(fresh.ensembleMembers, 0);
    });

    test('pahalı istekler (ensemble 48,8, model kıyası 3,6 çağrı) aynı yer için aralıkla iner; ana tahmin her yenilemede', () async {
      expect(OpenMeteoService.ensEvery, const Duration(minutes: 60));
      expect(OpenMeteoService.modelsEvery, const Duration(minutes: 20));
      final calls = <String, int>{};
      final client = MockClient((r) async {
        final kind = r.url.host == 'ensemble-api.open-meteo.com'
            ? 'ens'
            : r.url.queryParameters.containsKey('models') ? 'mod' : r.url.host == 'api.open-meteo.com' ? 'ana' : 'diger';
        calls[kind] = (calls[kind] ?? 0) + 1;
        if (kind == 'ana') return http.Response(jsonEncode(forecastEvent(-3)), 200);
        if (kind == 'mod') return http.Response(jsonEncode(modelsEvent(-3)), 200);
        if (kind == 'ens') return http.Response(jsonEncode(ensembleEvent()), 200);
        return http.Response('yok', 404);
      });
      final svc = OpenMeteoService(client: client);
      final a = await svc.fetch(acc.p);
      final b = await svc.fetch(acc.p); // ör. turbo: 1 dk sonra
      expect(calls['ana'], 2);
      expect(calls['mod'], 1);
      expect(calls['ens'], 1);
      expect(b.ensembleMembers, a.ensembleMembers);
      expect(b.blendModels, a.blendModels);
      final da = a.daily.firstWhere((d) => d.date == fri), db = b.daily.firstWhere((d) => d.date == fri);
      expect(db.snowProb, da.snowProb);
      expect(db.snowSum, closeTo(da.snowSum, 1e-9));
      // başka yer: hemen indirilir
      await svc.fetch(GeoPoint2(acc.p.lat + .5, acc.p.lon, name: 'Uzak'));
      expect(calls['ens'], 2);
      expect(calls['mod'], 2);
    });

    test('ana tahmin isteği anlık düşerse bir kez daha denenir; kalıcı hata (404) tekrar denenmez', () async {
      var n = 0;
      final flaky = MockClient((r) async {
        if (r.url.host == 'api.open-meteo.com' && !r.url.queryParameters.containsKey('models')) {
          n++;
          return n == 1 ? http.Response('gecici', 502) : http.Response(jsonEncode(forecastEvent(-3)), 200);
        }
        return http.Response('yok', 404);
      });
      final s = await OpenMeteoService(client: flaky).fetch(acc.p);
      expect(n, 2);
      expect(s.hourly, isNotEmpty);
      var m = 0;
      final gone = MockClient((r) async {
        if (r.url.host == 'api.open-meteo.com' && !r.url.queryParameters.containsKey('models')) m++;
        return http.Response('yok', 404);
      });
      await expectLater(OpenMeteoService(client: gone).fetch(acc.p), throwsException);
      expect(m, 1);
    });
  });

  test('ölçüm düzeltmesi sıcaklığı değiştirince saatin kar/yağmur kararı da yenilenir', () {
    final f = SnowPhase.fraction(-1, 95, modelRatio: 1);
    final h = HourPoint(time: now, temp: -1, precip: 2, snowfall: SnowPhase.snowCm(2, f, -1), windSpeed: 2, windDir: 0, cloud: 100,
        humidity: 95, dewPoint: -1.5, weatherCode: 73, snowFrac: f, snowRatio: 1);
    final warm = h.withTemp(6);
    expect(warm.snowfall, 0);
    expect(wxFromCode(warm.weatherCode), Wx.rain);
    // kar payı hesaplanmamış eski veri olduğu gibi kalır
    final old = HourPoint(time: now, temp: -1, precip: 2, snowfall: 1.4, windSpeed: 2, windDir: 0, cloud: 100, humidity: 95, dewPoint: -1.5, weatherCode: 73);
    expect(old.withTemp(4).snowfall, 1.4);
  });

  test('ana ekran ile saatlik liste aynı kararı verir (+4,5 °C yağmur, −3 °C kar)', () async {
    for (final (t, kind) in [(4.5, PrecipKind.rain), (-3.0, PrecipKind.snow)]) {
      final s0 = await OpenMeteoService(client: mock(t)).fetch(acc.p);
      final h = s0.hourly.firstWhere((h) => h.time == fri.add(const Duration(hours: 6)));
      final s = s0.copyWith(fetchedAt: h.time, temp: t, humidity: 95, precip: .5, snowfall: h.snowfall > 0 ? .5 : 0);
      expect(WeatherEngine.analyze(s).kind, kind, reason: '$t °C');
    }
  });

  test('günün ikonu: kar + karla karışık payı ≥ %35 → karla karışık', () {
    HourWx hw(int hour, int code, double p) => (hour: hour, code: code, precip: p, snow: 0.0, cloud: 90.0, prob: 80.0);
    final hs = [for (var i = 0; i < 24; i++) i < 8 ? hw(i, 68, 1) : i < 12 ? hw(i, 61, 1) : hw(i, 3, 0)];
    expect(representativeDayCode(hs, 3), 68);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/engine/day_code.dart';
import 'package:skynav/engine/nowcast.dart';
import 'package:skynav/engine/obs_weather.dart';
import 'package:skynav/engine/validator.dart';
import 'package:skynav/engine/weather_engine.dart';
import 'package:skynav/ui/wx_glyph.dart';
import 'package:skynav/widgets/widget_faces.dart' show MiniWidgetFace;

final now = DateTime(2026, 12, 4, 14, 10);

WeatherSnapshot snap({double temp = 2.5, double precip = 0, double snowfall = 0, double cloud = 20, double cape = 0, int code = 1,
        MetarObs? metar, double elev = 560, double fl = 900, List<NowPoint>? nowcast}) =>
    WeatherSnapshot(
      place: const GeoPoint2(37.58, 36.93, name: 'Kahramanmaraş'), fetchedAt: now, gridElevation: elev,
      temp: temp, feelsLike: temp - 2, humidity: 80, dewPoint: temp - 2, pressure: 1015, windSpeed: 3, windDir: 200, windGust: 5,
      cloudCover: cloud, cloudHigh: 10, precip: precip, snowfall: snowfall, visibilityM: 20000, cape: cape, uv: 1, weatherCode: code, isDay: true,
      freezingLevelM: fl,
      nowcast: nowcast ?? [for (var i = 0; i < 12; i++) NowPoint(DateTime(2026, 12, 4, 14).add(Duration(minutes: 15 * i)), precip, snowfall, coarse: true)],
      metar: metar,
    );

MetarObs metar(String raw, {double km = 5, int ageMin = 20, double elev = 525}) =>
    MetarObs(icao: 'LTCN', raw: raw, distanceKm: km, tempC: 2, obsTime: now.subtract(Duration(minutes: ageMin)), elevationM: elev);

void main() {
  group('METAR şu anki hava ayrıştırma', () {
    test('hafif kar, kapalı', () {
      final o = ObsWeather.parse('LTCN 041150Z 24008KT 9999 -SN BKN025 OVC080 M01/M03 Q1018 NOSIG')!;
      expect(o.precip, isTrue);
      expect(o.kind, PrecipKind.snow);
      expect(o.intensity, -1);
      expect(o.cloudPct, 100);
      expect(o.visibilityM, 10000);
      expect(o.summary, 'hafif kar');
    });
    test('sağanak + CB; TEMPO kısmı şu an sayılmaz', () {
      final o = ObsWeather.parse('LTAC 041150Z 27012KT 6000 -SHRA SCT020CB BKN040 08/05 Q1012 TEMPO 3000 +SHRA')!;
      expect(o.kind, PrecipKind.rain);
      expect(o.showers, isTrue);
      expect(o.intensity, -1);
      expect(o.convective, isTrue);
      expect(o.cloudPct, 75);
      expect(o.visibilityM, 6000);
      expect(o.summary, 'hafif sağanak yağmur');
    });
    test('sis, dikey görüş; donan sis', () {
      final o = ObsWeather.parse('LTBJ 040550Z 00000KT 0300 FG VV001 06/06 Q1021 NOSIG')!;
      expect(o.fog, isTrue);
      expect(o.precip, isFalse);
      expect(o.cloudPct, 100);
      expect(o.visibilityM, 300);
      expect(o.summary, 'sis');
      expect(ObsWeather.parse('LTCE 040550Z 00000KT 0150 FZFG VV001 M05/M05 Q1030')!.fog, isTrue);
      final p = ObsWeather.parse('LTCE 040550Z 00000KT 2000 BCFG BR NSC M02/M03 Q1030')!;
      expect(p.fog, isFalse);
      expect(p.fogPatches, isTrue);
    });
    test('CAVOK; çevrede sağanak; yakın geçmiş (RE) şu an değil', () {
      final c = ObsWeather.parse('LTFM 041150Z 03010KT CAVOK 12/04 Q1020 NOSIG')!;
      expect(c.clearLow, isTrue);
      expect(c.visibilityM, 10000);
      expect(c.precip, isFalse);
      expect(c.summary, 'açık, görüş 10 km+');
      final v = ObsWeather.parse('LTCE 041150Z 25005KT 9999 VCSH FEW030 SCT100 05/M02 Q1015 RERA NOSIG')!;
      expect(v.precip, isFalse);
      expect(v.showersNear, isTrue);
      expect(v.cloudPct, 44);
      expect(v.summary, 'çevrede sağanak, parçalı bulutlu');
    });
    test('savrulan kar yağış değildir; mercimek karı; gök gürültülü kuvvetli sağanak', () {
      final b = ObsWeather.parse('LTCE 041150Z 27015G25KT 2000 BLSN BKN010 M08/M10 Q1009')!;
      expect(b.blowingSnow, isTrue);
      expect(b.precip, isFalse);
      final g = ObsWeather.parse('LTCN 041150Z 24010KT 4000 SHGS SCT020CB 03/01 Q1010')!;
      expect(g.kind, PrecipKind.lentilSnow);
      expect(g.summary, 'mercimek karı');
      final t = ObsWeather.parse('LTAI 041150Z 18015KT 3000 +TSRA BKN015CB 18/16 Q1005')!;
      expect(t.thunder, isTrue);
      expect(t.kind, PrecipKind.rain);
      expect(t.intensity, 1);
      expect(ObsWeather.obsCode(t), 95);
      expect(t.summary, 'gök gürültülü kuvvetli yağmur');
    });
    test('karla karışık, donan yağmur, çisenti; ABD mil görüşü; otomatik istasyon eksik hava', () {
      final m = ObsWeather.parse('LTAC 041150Z 36005KT 4000 -RASN BR OVC008 01/00 Q1015')!;
      expect(m.kind, PrecipKind.sleet);
      expect(m.summary, 'hafif karla karışık yağmur, pus');
      final fz = ObsWeather.parse('LTCE 040550Z 00000KT 3000 -FZRA OVC010 M01/M02 Q1012')!;
      expect(fz.kind, PrecipKind.sleet);
      expect(fz.freezing, isTrue);
      expect(ObsWeather.obsCode(fz), 66);
      final dz = ObsWeather.parse('LTFM 041150Z 18005KT 5000 DZ OVC006 09/08 Q1011')!;
      expect(dz.drizzle, isTrue);
      expect(ObsWeather.obsCode(dz), 53);
      final us = ObsWeather.parse('KDEN 041153Z 36010KT 1 1/2SM -SN BR OVC008 M02/M04 A3002 RMK AO2 SLP210')!;
      expect(us.visibilityM, closeTo(1.5 * 1609.34, 1));
      expect(us.kind, PrecipKind.snow);
      final auto = ObsWeather.parse('LTXX 041150Z AUTO 24008KT 9999 // OVC030/// 05/02 Q1015')!;
      expect(auto.wxMissing, isTrue);
      expect(ObsWeather.parse(''), isNull);
      expect(ObsWeather.parse('bozuk metin'), isNull);
    });
  });

  group('gözlemin "şu an"a uygulanması', () {
    test('istasyonda kar: model kuru/ılık dese de şu an kar', () {
      final s = ObsWeather.apply(snap(metar: metar('LTCN 041150Z 24008KT 9999 -SN OVC015 M01/M03 Q1018')), now);
      expect(s.precip, greaterThanOrEqualTo(.15));
      expect(s.snowfall, greaterThan(0));
      expect(s.weatherCode, 71);
      expect(s.cloudCover, closeTo(20 * .3 + 100 * .7, 1e-9));
      expect(s.obsWx!.kind, PrecipKind.snow);
      final a = WeatherEngine.analyze(s);
      expect(a.kind, PrecipKind.snow);
      expect(a.snowProb, greaterThanOrEqualTo(90));
      expect(wxFromNow(s, a), Wx.snow);
      expect(Nowcast.of(s.nowcast, now).wetNow, isTrue);
    });
    test('istasyonda yağış yok: modelin hafif "yağıyor"u silinir', () {
      final s0 = snap(temp: 8, precip: .1, cloud: 60, code: 61);
      expect(WeatherEngine.analyze(s0).kind, PrecipKind.rain);
      final s = ObsWeather.apply(s0.copyWith(metar: metar('LTCN 041150Z 24008KT 9999 BKN030 08/03 Q1018 NOSIG')), now);
      expect(s.precip, 0);
      expect(s.weatherCode, 2);
      expect(WeatherEngine.analyze(s).kind, PrecipKind.none);
      expect(Nowcast.of(s.nowcast, now).wetNow, isFalse);
      // gözlem eski (50 dk) ya da istasyon 12 km: kuru gözlem modeli silmez
      expect(ObsWeather.apply(s0.copyWith(metar: metar('LTCN 041120Z 24008KT 9999 BKN030 08/03 Q1018', ageMin: 50)), now).precip, .1);
      expect(ObsWeather.apply(s0.copyWith(metar: metar('LTCN 041150Z 24008KT 9999 BKN030 08/03 Q1018', km: 12)), now).precip, .1);
    });
    test('uzak ya da eski gözlem uygulanmaz', () {
      final far = ObsWeather.apply(snap(metar: metar('LTCN 041150Z 24008KT 9999 -SN OVC015 M01/M03 Q1018', km: 22)), now);
      expect(far.obsWx, isNull);
      expect(far.precip, 0);
      final old = ObsWeather.apply(snap(metar: metar('LTCN 041150Z 24008KT 9999 -SN OVC015 M01/M03 Q1018', ageMin: 120)), now);
      expect(old.obsWx, isNull);
    });
    test('istasyon 400 m aşağıda: yağış var ama türü bizim yüksekliğe göre motor seçer', () {
      final s = ObsWeather.apply(snap(temp: 5, fl: 700, metar: metar('LTCN 041150Z 24008KT 9999 -RA OVC015 09/07 Q1018', elev: 160)), now);
      expect(s.precip, greaterThan(.05));
      expect(s.obsWx!.kind, isNull);
      // GPS yüksekliği yok: motor tahmin noktasının yüksekliğini (560 m) kullanır → donma seviyesi 700 m'de kar
      expect(WeatherEngine.analyze(s.copyWith(temp: -1, wetBulb: -1.5)).kind, PrecipKind.snow);
    });
    test('sağanak 12 km ötede: şu an bize yazılmaz', () {
      final s = ObsWeather.apply(snap(metar: metar('LTCN 041150Z 24008KT 9999 -SHRA SCT025CB 09/03 Q1018', km: 12)), now);
      expect(s.precip, 0);
      expect(s.obsWx!.precip, isTrue);
    });
    test('sis ve gök gürültüsü gözlemi; gözlem varken CAPE tek başına şimşek çizdirmez', () {
      final f = ObsWeather.apply(snap(temp: 4, metar: metar('LTCN 041150Z 00000KT 0400 FG VV002 04/04 Q1022')), now);
      final af = WeatherEngine.analyze(f);
      expect(af.fogProb, greaterThanOrEqualTo(85));
      expect(wxFromNow(f, af), Wx.fog);
      expect(f.weatherCode, 45);
      final t = ObsWeather.apply(snap(temp: 14, metar: metar('LTCN 041150Z 24008KT 6000 TSRA BKN020CB 14/12 Q1008', elev: 540)), now);
      expect(wxFromNow(t, WeatherEngine.analyze(t)), Wx.thunder);
      final r = ObsWeather.apply(snap(temp: 14, cape: 1200, metar: metar('LTCN 041150Z 24008KT 6000 RA BKN020 14/12 Q1008')), now);
      expect(wxFromNow(r, WeatherEngine.analyze(r)), Wx.rain);
      final r2 = snap(temp: 14, cape: 1200, precip: .5, code: 63);
      expect(wxFromNow(r2, WeatherEngine.analyze(r2)), Wx.thunder); // gözlem yoksa eski davranış
    });
    test('doğrulama: gözlenen sis kabul edilir; sıcaklıkla çelişen tür kullanılmaz', () {
      // model nemi düşük (%60) ama istasyonda sis var: veri reddedilmemeli
      final f = ObsWeather.apply(snap(temp: 4, metar: metar('LTCN 041150Z 00000KT 0400 FG VV002 04/04 Q1022')), now)
          .copyWith(dewPoint: -2);
      final s = WeatherSnapshot(place: f.place, fetchedAt: f.fetchedAt, temp: 4, feelsLike: 2, humidity: 60, dewPoint: -2, pressure: 1015,
          windSpeed: 1, windDir: 0, windGust: 2, cloudCover: f.cloudCover, cloudHigh: 10, precip: 0, snowfall: 0, visibilityM: 400, cape: 0, uv: 0,
          weatherCode: 45, isDay: true, metar: f.metar, obsWx: f.obsWx);
      final a = WeatherEngine.analyze(s);
      expect(a.fogProb, greaterThanOrEqualTo(85));
      expect(Validator.verify(s, a), isTrue);
      // 8 °C'de "kar" gözlemi (yanlış istasyon): tür kullanılmaz, motor yağmur der ve veri geçerli kalır
      final w = ObsWeather.apply(snap(temp: 8, metar: metar('LTCN 041150Z 24008KT 9999 -SN OVC015 M01/M03 Q1018')), now);
      final aw = WeatherEngine.analyze(w);
      expect(aw.kind, PrecipKind.rain);
      expect(w.obsWx!.kind, isNull);
      expect(w.weatherCode, isNot(71));
      expect(Validator.verify(w, aw), isTrue);
    });
    test('CAVOK: alçak bulut yok, bulut modelin yüksek bulutuna iner', () {
      final s = ObsWeather.apply(snap(cloud: 80, code: 3, metar: metar('LTCN 041150Z 03010KT CAVOK 12/04 Q1020')), now);
      expect(s.cloudCover, closeTo(80 * .3 + 10 * .7, 1e-9));
      expect(s.weatherCode, 1);
      expect(s.visibilityM, 20000);
    });
  });

  group('günün genel ikonu', () {
    List<HourWx> day({double Function(int h)? p, int Function(int h)? c, double cloud = 30, double prob = 20, double Function(int h)? snow}) => [
          for (var h = 0; h < 24; h++)
            (hour: h, code: c?.call(h) ?? 1, precip: p?.call(h) ?? 0, snow: snow?.call(h) ?? 0, cloud: cloud, prob: prob),
        ];
    test('gece tek saatlik çisenti günü yağmurlu yapmaz', () {
      final hs = day(p: (h) => h == 3 ? .2 : 0, c: (h) => h == 3 ? 51 : 1, cloud: 30);
      expect(representativeDayCode(hs, 51), 1);
    });
    test('gün boyu yağmur → yağmur; az ihtimalli yağış → bulut', () {
      final rain = day(p: (h) => h >= 12 && h < 18 ? 1.0 : 0, c: (h) => h >= 12 && h < 18 ? 61 : 3, prob: 80, cloud: 90);
      expect(representativeDayCode(rain, 65), 61);
      final unlikely = day(p: (h) => h >= 12 && h < 15 ? .5 : 0, c: (h) => h >= 12 && h < 15 ? 61 : 3, prob: 20, cloud: 90);
      expect(representativeDayCode(unlikely, 61), 3);
    });
    test('gök gürültüsü 2 saat → fırtına; kar payı büyükse kar; sisli gün', () {
      final ts = day(p: (h) => h >= 13 && h < 17 ? 1.0 : 0, c: (h) => h == 14 || h == 15 ? 95 : h >= 13 && h < 17 ? 80 : 2, prob: 70);
      expect(representativeDayCode(ts, 95), 95);
      final one = day(p: (h) => h >= 13 && h < 17 ? 1.0 : 0, c: (h) => h == 14 ? 95 : h >= 13 && h < 17 ? 80 : 2, prob: 70);
      expect(representativeDayCode(one, 95), isNot(95)); // tek saatlik işaret (az yağışlı) günü fırtınalı yapmaz
      final snow = day(p: (h) => h < 10 ? .5 : h < 14 ? .4 : 0, c: (h) => h < 10 ? 73 : h < 14 ? 61 : 3, snow: (h) => h < 10 ? .35 : 0, prob: 90);
      expect(representativeDayCode(snow, 75), 73);
      final fog = day(c: (h) => h >= 6 && h <= 12 ? 45 : 2, cloud: 50);
      expect(representativeDayCode(fog, 45), 45);
      expect(representativeDayCode(day().sublist(0, 8), 63), 63); // veri yetersiz: Open-Meteo kodu
    });
    test('saatler yerel tarihe göre gruplanır', () {
      final g = hoursByDay(['2026-12-04T22:00', '2026-12-04T23:00', '2026-12-05T00:00'], code: [3, 61, 1], precip: [0, .4, 0]);
      expect(g.keys, ['2026-12-04', '2026-12-05']);
      expect(g['2026-12-04']![1].code, 61);
      expect(g['2026-12-05']!.first.hour, 0);
    });
  });

  group('15 dakikalık veri olmayan bölgede dakika iddiası yok', () {
    test('bölge ve veri denetimi', () {
      expect(Nowcast.native15(37.58, 36.93), isFalse); // Kahramanmaraş
      expect(Nowcast.native15(48.14, 11.58), isTrue); // Münih
      expect(Nowcast.native15(40.71, -74.0), isTrue); // New York
      final t0 = DateTime(2026, 12, 4, 14);
      final starts = [for (var i = 0; i < 8; i++) t0.add(Duration(minutes: 15 * i))];
      expect(Nowcast.subHourly(starts, [.1, .1, .1, .1, .3, .3, .3, .3]), isFalse);
      expect(Nowcast.subHourly(starts, [0, 0, .2, .4, .3, .1, 0, 0]), isTrue);
    });
    test('başlıklar "1 saat içinde" der', () {
      final t0 = DateTime(2026, 12, 4, 18);
      final n0 = DateTime(2026, 12, 4, 18, 7);
      List<NowPoint> pts(List<double> pr) => [for (var i = 0; i < pr.length; i++) NowPoint(t0.add(Duration(minutes: 15 * i)), pr[i], 0, coarse: true)];
      final a = Nowcast.of(pts([0, 0, 0, .4, .4, .4, .4, 0, 0]), n0);
      expect(a.coarse, isTrue);
      expect(a.startsIn, 40);
      expect(a.headline, 'Yağmur 1 saat içinde başlayabilir (hafif)');
      expect(MiniWidgetFace.short(a), 'Yağmur 1 saat içinde');
      final b = Nowcast.of(pts([0, 0, 0, 0, 0, 0, .3, .3, .3]), n0);
      expect(b.headline, 'Yağmur 1–2 saat içinde başlayabilir (hafif)');
      final c = Nowcast.of(pts([.3, .3, .3, .3, 0, 0, 0, 0, 0]), n0);
      expect(c.headline, 'Yağmur 1 saat içinde dinebilir');
      expect(MiniWidgetFace.short(c), 'Yağmur 1 saatte diner');
    });
  });
}

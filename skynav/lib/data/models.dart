// Ortak veri modelleri. Saf Dart (Flutter bağımlılığı yok).
import '../engine/snow_phase.dart';

class GeoPoint2 {
  final double lat, lon;
  final double? elevation; // metre
  final String name;
  const GeoPoint2(this.lat, this.lon, {this.elevation, this.name = ''});
  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon, 'ele': elevation, 'name': name};
  factory GeoPoint2.fromJson(Map<String, dynamic> j) => GeoPoint2(
      (j['lat'] as num).toDouble(), (j['lon'] as num).toDouble(),
      elevation: (j['ele'] as num?)?.toDouble(), name: (j['name'] ?? '') as String);
}

/// Çevre dağlar radarındaki tek bir tepe noktası.
class Mountain {
  final double lat, lon, elevation, distanceKm, bearingDeg;
  final double? snowDepthM, tempC;
  const Mountain({required this.lat, required this.lon, required this.elevation,
      required this.distanceKm, required this.bearingDeg, this.snowDepthM, this.tempC});
}

class HourPoint {
  final DateTime time;
  /// [precip]: toplam yağış (mm su, çok modelli ortak tahmin); [snowfall]: bunun kar olarak düşen kısmı (cm).
  final double temp, precip, snowfall, windSpeed, windDir, cloud, humidity, dewPoint;
  /// Deniz seviyesi basıncı (hPa); veri yoksa NaN.
  final double pressure;
  /// UV indeksi ve rüzgâr hamlesi (m/s); veri yoksa NaN.
  final double uv, gust;
  /// Toprak sıcaklığı: yüzey (0 cm) ve 6 cm; veri yoksa NaN.
  final double surface, soil6;
  final int weatherCode;
  /// Yağış ihtimali (0-100); veri yoksa NaN.
  final double precipProb;
  /// Yağışın kar payı (0-1, yerin yüksekliğinde), modellerin kendi kar payı ve donma seviyesinin yerden yüksekliği (m);
  /// hesaplanmadıysa NaN.
  final double snowFrac, snowRatio, freezeAbove;
  const HourPoint({required this.time, required this.temp, required this.precip,
      required this.snowfall, required this.windSpeed, required this.windDir,
      required this.cloud, required this.humidity, required this.dewPoint, required this.weatherCode,
      this.pressure = double.nan, this.uv = double.nan, this.gust = double.nan, this.surface = double.nan, this.soil6 = double.nan,
      this.precipProb = double.nan, this.snowFrac = double.nan, this.snowRatio = double.nan,
      this.freezeAbove = double.nan});

  /// Sıcaklığı değişmiş saat (ölçüm düzeltmesi, Google harmanı). Kar payı hesaplanmışsa yeni sıcaklıkla yeniden
  /// hesaplanır: istasyon 2 °C daha sıcak ölçtüyse yakın saatlerdeki "kar" yağmura dönebilir.
  HourPoint withTemp(double t, {double? dew, double? prob}) {
    var f = snowFrac, sn = snowfall, code = weatherCode;
    if (snowFrac.isFinite && precip > 0 && t.isFinite && (t - temp).abs() > .05) {
      f = SnowPhase.fraction(t, humidity, modelRatio: snowRatio.isFinite ? snowRatio : null,
          freezeAbove: freezeAbove.isFinite ? freezeAbove : null);
      sn = SnowPhase.snowCm(precip, f, t);
      code = SnowPhase.hourCode(base: weatherCode, precip: precip, snow: sn, frac: f, cloud: cloud);
    }
    return HourPoint(time: time, temp: t, precip: precip, snowfall: sn, windSpeed: windSpeed,
        windDir: windDir, cloud: cloud, humidity: humidity, dewPoint: dew ?? dewPoint, weatherCode: code, pressure: pressure, uv: uv,
        gust: gust, surface: surface, soil6: soil6, precipProb: prob ?? precipProb, snowFrac: f, snowRatio: snowRatio,
        freezeAbove: freezeAbove);
  }
}

class DayPoint {
  final DateTime date;
  final double tMax, tMin, precipSum, snowSum, windMax;
  final int weatherCode;
  final DateTime? sunrise, sunset;
  /// Günün en yüksek yağış ihtimali (0-100); veri yoksa NaN.
  final double precipProb;
  /// En az 1 cm kar yağma ihtimali (%), olası kar aralığı (cm, en az–en çok) ve kar çizgisi (m, yağış saatlerinde
  /// yağışın yarısının kar düştüğü yükseklik); veri yoksa NaN.
  final double snowProb, snowLo, snowHi, snowLevel;
  const DayPoint({required this.date, required this.tMax, required this.tMin,
      required this.precipSum, required this.snowSum, required this.windMax,
      required this.weatherCode, this.sunrise, this.sunset, this.precipProb = double.nan,
      this.snowProb = double.nan, this.snowLo = double.nan, this.snowHi = double.nan, this.snowLevel = double.nan});

  DayPoint withTemps(double max, double min, {double? prob}) => DayPoint(date: date, tMax: max, tMin: min, precipSum: precipSum, snowSum: snowSum,
      windMax: windMax, weatherCode: weatherCode, sunrise: sunrise, sunset: sunset, precipProb: prob ?? precipProb,
      snowProb: snowProb, snowLo: snowLo, snowHi: snowHi, snowLevel: snowLevel);
}

class MetarObs {
  final String icao, raw;
  final double? tempC, dewC, windKt, windDir, visibilityM, pressureHpa;
  final double distanceKm;
  /// Gözlem zamanı ve istasyon yüksekliği (m); yoksa null.
  final DateTime? obsTime;
  final double? elevationM;
  const MetarObs({required this.icao, required this.raw, required this.distanceKm,
      this.tempC, this.dewC, this.windKt, this.windDir, this.visibilityM, this.pressureHpa, this.obsTime, this.elevationM});
}

/// Bir yerin anlık özeti (Yerlerim kartları): hafif istekten.
class PlaceNow {
  final GeoPoint2 place;
  final double temp, tMax, tMin, wind, precip, cloud;
  final int code;
  final bool isDay;
  /// 7 günlük özet (karşılaştırma için); boş olabilir.
  final List<DayPoint> days;
  const PlaceNow({required this.place, required this.temp, required this.tMax, required this.tMin, required this.wind,
      required this.precip, required this.cloud, required this.code, required this.isDay, this.days = const []});
}

/// 15 dakikalık yağış tahmini: o çeyrekte düşen yağış (mm) ve kar (cm).
class NowPoint {
  final DateTime time;
  final double precip, snowfall;
  /// true: bu bölgede gerçek 15 dakikalık veri yok, saatlik tahminden bölünmüş (dakika hassasiyeti iddia edilmez).
  final bool coarse;
  const NowPoint(this.time, this.precip, this.snowfall, {this.coarse = false});
}

/// Yakın istasyonun (METAR) "şu an" gözlemi: yağış, gök gürültüsü, sis, bulut, görüş.
class ObsWx {
  /// İstasyonda şu an yağış var mı ve türü (bilinmiyorsa null).
  final bool precip;
  final PrecipKind? kind;
  /// -1 hafif, 0 orta, 1 kuvvetli.
  final int intensity;
  final bool drizzle, showers, freezing, thunder, thunderNear, showersNear, fog, fogPatches, blowingSnow;
  /// Hava grubu eksik ("//", otomatik istasyon sensörü yok): "yağış yok" denemez.
  final bool wxMissing;
  /// En kalabalık bulut katmanı (%); bulut grubu yoksa null. [clearLow]: CAVOK/NSC/SKC/CLR/NCD (alçak-orta bulut yok).
  final double? cloudPct;
  final bool clearLow, convective;
  final double? visibilityM;
  /// Türkçe kısa özet ("hafif kar, sis").
  final String summary;
  const ObsWx({this.precip = false, this.kind, this.intensity = 0, this.drizzle = false, this.showers = false, this.freezing = false,
      this.thunder = false, this.thunderNear = false, this.showersNear = false, this.fog = false, this.fogPatches = false,
      this.blowingSnow = false, this.wxMissing = false, this.cloudPct, this.clearLow = false, this.convective = false,
      this.visibilityM, this.summary = ''});

  /// İstasyon bizden çok farklı yükseklikteyse: yağış türü, sis ve savrulan kar oraya özgü olabilir.
  ObsWx atOtherLevel() => ObsWx(precip: precip, intensity: intensity, drizzle: drizzle, showers: showers, freezing: freezing,
      thunder: thunder, thunderNear: thunderNear, showersNear: showersNear, wxMissing: wxMissing, cloudPct: cloudPct,
      clearLow: clearLow, convective: convective, visibilityM: visibilityM, summary: summary);
}

/// Tüm motor ve UI'nin tükettiği tek anlık görüntü.
class WeatherSnapshot {
  final GeoPoint2 place;
  final DateTime fetchedAt;
  final bool fromCache;

  // Şu an (15 dk'lık veri)
  final double temp, feelsLike, humidity, dewPoint, pressure, windSpeed, windDir, windGust;
  final double cloudCover, cloudHigh, precip, snowfall, visibilityM, cape, uv;
  final double? freezingLevelM, snowDepthM, wetBulb;
  final int weatherCode;
  final bool isDay;

  // Toprak sıcaklıkları (0,6,18,54 cm)
  final double? soil0, soil6, soil18, soil54;
  // Geçmiş 3 gün ortalama 0 cm toprak (zemin hafızası)
  final double? soil0Past3dAvg;

  // 1000-300 hPa katmanları: basınç -> {temp, rh, windSpeed, geopotential}
  final Map<int, Map<String, double>> pressureLevels;

  final List<HourPoint> hourly;
  final List<DayPoint> daily;
  /// Şimdiden itibaren ~3 saatlik 15 dakikalık yağış tahmini.
  final List<NowPoint> nowcast;

  // Ensemble: üye sayısı ve olasılıklar (0-100)
  final int ensembleMembers;
  final double ensembleSnowProb, ensembleRainProb;
  // Model kıyaslaması: model adı -> 24 saatlik sıcaklık/yağış toplamı
  final Map<String, double> modelTemp24h;
  final Map<String, double> modelPrecip24h;

  final double aqPm10, aqPm25, aqDust;
  final MetarObs? metar;
  final List<Mountain> mountains;

  /// Tahmin noktasının (model ızgarası) yüksekliği, m (Open-Meteo "elevation").
  final double? gridElevation;
  /// Sıcaklığı ortalanan model sayısı (0: tek model).
  final int blendModels;
  /// Yakın istasyon ölçümüyle yapılan anlık sıcaklık düzeltmesi (°C) ve istasyon; yoksa null.
  final double? obsCorrection;
  final String? obsStation;
  /// Google Weather tahmini ortalamaya katıldı mı (atıf gösterilir).
  final bool googleUsed;
  /// Yakın istasyonun şu anki hava gözlemi (uygulandıysa).
  final ObsWx? obsWx;
  /// Google katılmadan önceki hâli (widget'lar bunu çizer; arka plan görevi Google'ı çağırmaz, tutarlı kalsın).
  final WeatherSnapshot? widgetBase;

  const WeatherSnapshot({
    required this.place, required this.fetchedAt, this.fromCache = false,
    required this.temp, required this.feelsLike, required this.humidity,
    required this.dewPoint, required this.pressure, required this.windSpeed,
    required this.windDir, required this.windGust, required this.cloudCover,
    required this.cloudHigh, required this.precip, required this.snowfall,
    required this.visibilityM, required this.cape, required this.uv,
    this.freezingLevelM, this.snowDepthM, this.wetBulb,
    required this.weatherCode, required this.isDay,
    this.soil0, this.soil6, this.soil18, this.soil54, this.soil0Past3dAvg,
    this.pressureLevels = const {}, this.hourly = const [], this.daily = const [], this.nowcast = const [],
    this.ensembleMembers = 0, this.ensembleSnowProb = 0, this.ensembleRainProb = 0,
    this.modelTemp24h = const {}, this.modelPrecip24h = const {},
    this.aqPm10 = 0, this.aqPm25 = 0, this.aqDust = 0,
    this.metar, this.mountains = const [],
    this.gridElevation, this.blendModels = 0, this.obsCorrection, this.obsStation,
    this.googleUsed = false, this.widgetBase, this.obsWx,
  });

  WeatherSnapshot copyWith({GeoPoint2? place, DateTime? fetchedAt, bool? fromCache, List<Mountain>? mountains, MetarObs? metar,
          double? temp, double? feelsLike, double? humidity, double? dewPoint, double? wetBulb, List<HourPoint>? hourly, List<DayPoint>? daily,
          double? obsCorrection, String? obsStation, Map<String, double>? modelTemp24h, bool? googleUsed, WeatherSnapshot? widgetBase,
          double? precip, double? snowfall, double? cloudCover, double? visibilityM, List<NowPoint>? nowcast, ObsWx? obsWx, int? weatherCode}) =>
      WeatherSnapshot(
        place: place ?? this.place, fetchedAt: fetchedAt ?? this.fetchedAt, fromCache: fromCache ?? this.fromCache,
        temp: temp ?? this.temp, feelsLike: feelsLike ?? this.feelsLike, humidity: humidity ?? this.humidity, dewPoint: dewPoint ?? this.dewPoint,
        pressure: pressure, windSpeed: windSpeed, windDir: windDir, windGust: windGust,
        cloudCover: cloudCover ?? this.cloudCover, cloudHigh: cloudHigh, precip: precip ?? this.precip, snowfall: snowfall ?? this.snowfall,
        visibilityM: visibilityM ?? this.visibilityM, cape: cape, uv: uv, freezingLevelM: freezingLevelM,
        snowDepthM: snowDepthM, wetBulb: wetBulb ?? this.wetBulb, weatherCode: weatherCode ?? this.weatherCode, isDay: isDay,
        soil0: soil0, soil6: soil6, soil18: soil18, soil54: soil54, soil0Past3dAvg: soil0Past3dAvg,
        pressureLevels: pressureLevels, hourly: hourly ?? this.hourly, daily: daily ?? this.daily, nowcast: nowcast ?? this.nowcast,
        ensembleMembers: ensembleMembers, ensembleSnowProb: ensembleSnowProb,
        ensembleRainProb: ensembleRainProb, modelTemp24h: modelTemp24h ?? this.modelTemp24h,
        modelPrecip24h: modelPrecip24h, aqPm10: aqPm10, aqPm25: aqPm25, aqDust: aqDust,
        metar: metar ?? this.metar, mountains: mountains ?? this.mountains,
        gridElevation: gridElevation, blendModels: blendModels,
        obsCorrection: obsCorrection ?? this.obsCorrection, obsStation: obsStation ?? this.obsStation,
        googleUsed: googleUsed ?? this.googleUsed, widgetBase: widgetBase ?? this.widgetBase, obsWx: obsWx ?? this.obsWx,
      );
}

enum PrecipKind { none, rain, sleet, snow, lentilSnow, blizzard }

/// Motorun ürettiği, doğrulanmış karar seti.
class Analysis {
  final PrecipKind kind;
  final double snowProb, sleetProb, lentilProb, blizzardProb; // 0-100
  final double mountainBonusPct; // "+Dağ Desteği: +%X"
  final double blizzardSeverity; // 0-100
  final double fogProb, fogDensity; // 0-100
  final double starClarity; // 0-100
  final double unevenSnowNote; // 0-100 (her yere yağmama)
  final String unevenSnowText;
  final double confidence; // 0-100 (3-7 gün model uyumu)
  final double localityNote; // yerel gerçeklik sapması (°C)
  const Analysis({required this.kind, this.snowProb = 0, this.sleetProb = 0,
      this.lentilProb = 0, this.blizzardProb = 0, this.mountainBonusPct = 0,
      this.blizzardSeverity = 0, this.fogProb = 0, this.fogDensity = 0,
      this.starClarity = 0, this.unevenSnowNote = 0, this.unevenSnowText = '',
      this.confidence = 0, this.localityNote = 0});
}

/// Yaşam laboratuvarındaki tek hesaplayıcı çıktısı.
class LabResult {
  final String id, emoji, title;
  final String valueText; // örn "%72" ya da "38 dk"
  final double? score; // 0-100, varsa
  final String kanki; // samimi tek cümle
  final String explain; // "Bu ne demek?" çekmecesi
  final bool entertainment; // bilimsel olmayan/eğlence
  const LabResult({required this.id, required this.emoji, required this.title,
      required this.valueText, this.score, required this.kanki, required this.explain,
      this.entertainment = false});
}

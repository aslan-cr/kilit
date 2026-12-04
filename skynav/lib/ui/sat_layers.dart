// Harita ekranlarının uydu katmanları (Uçak Radarı, Radar & uydu kartı).
//
// Canlı: EUMETSAT Meteosat (MTG, 0°) "GeoColour" — 10 dakikada bir yenilenir; gündüz gerçek renk, gece
// kızılötesi bulut + şehir ışıkları (hiç simsiyah olmaz). Avrupa, Afrika, Orta Doğu ve Türkiye'yi kapsar.
// EUMETSAT veri politikasına (2026) göre RGB görüntüler "Core" üründür: CC BY 4.0, her kullanım serbest;
// atıf: "EUMETSAT Meteosat product <yıl>".
//
// Altında yedek: NASA GIBS VIIRS NOAA-20 günlük gerçek renk (kapsama dışı yerler ve canlı katman yüklenirken).
// Kutup yörüngeli uydu bölgenin üstünden geçip veri işlenene kadar "bugünün" karosu SİMSİYAH gelir (eski
// simsiyah uydu görüntüsünün sebebi buydu; ayrıca eski Terra/MODIS verisi Aralık 2026'da kesildi):
// bugünün karosu dolu değilse dünün görüntüsü kullanılır.
import 'dart:io' show HttpClient;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

class SatLayers {
  static const eumBase = 'https://view.eumetsat.int/geoserver/ows?';
  static const eumLayer = 'mtg_fd:rgb_geocolour';
  static const gibsLayer = 'VIIRS_NOAA20_CorrectedReflectance_TrueColor';

  /// EUMETSAT'ın istediği atıf.
  static String attribution([DateTime? now]) => 'EUMETSAT Meteosat product ${(now ?? DateTime.now()).year}';

  /// 10 dakikalık dilim (UTC): karo adresine eklenir, yeni görüntü gelince adres değişir.
  static String bucket(DateTime now) {
    final u = now.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}${two(u.hour)}${u.minute ~/ 10}0';
  }

  static String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String gibsUrl(DateTime dayUtc) =>
      'https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/$gibsLayer/default/${ymd(dayUtc)}/GoogleMapsCompatible_Level9/{z}/{y}/{x}.jpg';

  /// Web Mercator karo numarası (x, y).
  static (int, int) tile(double lat, double lon, int z) {
    final n = 1 << z;
    final la = lat.clamp(-85.0, 85.0) * math.pi / 180;
    final x = ((lon + 180) / 360 * n).floor().clamp(0, n - 1);
    final y = ((1 - math.log(math.tan(la) + 1 / math.cos(la)) / math.pi) / 2 * n).floor().clamp(0, n - 1);
    return (x, y);
  }

  static final Map<String, DateTime> _dayMemo = {};

  /// NASA yedeği için gün (UTC): bölgenin bugünkü karosu doluysa bugün, değilse (uydu henüz geçmedi) dün.
  static Future<DateTime> gibsDay(double lat, double lon,
      {http.Client? client, DateTime? now, Future<double> Function(Uint8List bytes)? dark}) async {
    final n = (now ?? DateTime.now()).toUtc();
    final today = DateTime.utc(n.year, n.month, n.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final (x, y) = tile(lat, lon, 5);
    final key = '${ymd(today)}_${x}_$y';
    final m = _dayMemo[key];
    if (m != null) return m;
    var day = yesterday;
    final c = client ?? http.Client();
    try {
      final u = gibsUrl(today).replaceFirst('{z}/{y}/{x}', '5/$y/$x');
      final r = await c.get(Uri.parse(u)).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty && await (dark ?? darkFraction)(r.bodyBytes) < .05) day = today;
    } catch (_) {
    } finally {
      if (client == null) c.close();
    }
    // bugün henüz dolu değilse daha sonra yeniden denensin diye yalnızca "bugün" sonucu saklanır
    if (day == today) _dayMemo[key] = day;
    return day;
  }

  @visibleForTesting
  static void clearMemo() => _dayMemo.clear();

  /// Resimdeki karanlık piksel oranı (veri yok = siyah).
  static Future<double> darkFraction(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32, targetHeight: 32);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    codec.dispose();
    if (data == null) return 1;
    final n = data.lengthInBytes ~/ 4;
    var dark = 0;
    for (var i = 0; i < n; i++) {
      if (data.getUint8(i * 4) + data.getUint8(i * 4 + 1) + data.getUint8(i * 4 + 2) < 30) dark++;
    }
    return dark / n;
  }
}

/// Bir harita ekranının uydu katmanları: NASA yedeği (altta) + canlı Meteosat (üstte).
/// Sağlayıcıları ekran ömrü boyunca tutar (her çizimde yeniden kurulmaz; aynı adres yeniden yüklenmez).
class SatLayerSet {
  SatLayerSet() {
    // EUMETSAT sunucusu kullanıcı başına en fazla 8 eşzamanlı istek kabul ediyor
    _eumClient = IOClient(HttpClient()..maxConnectionsPerHost = 6);
    _eum = NetworkTileProvider(httpClient: _eumClient, cachingProvider: const DisabledMapCachingProvider());
  }

  late final http.Client _eumClient;
  late final NetworkTileProvider _eum;
  DateTime? _gibsDay;
  String? _bucket;
  WMSTileLayerOptions? _opts;

  /// NASA yedeğinin gününü seç (ekran açılınca bir kez).
  Future<void> prepare(double lat, double lon) async => _gibsDay = await SatLayers.gibsDay(lat, lon);

  DateTime get gibsDay {
    final n = DateTime.now().toUtc();
    return _gibsDay ?? DateTime.utc(n.year, n.month, n.day).subtract(const Duration(days: 1));
  }

  WMSTileLayerOptions _wms(DateTime now) {
    final b = SatLayers.bucket(now);
    if (_opts == null || _bucket != b) {
      _bucket = b;
      _opts = WMSTileLayerOptions(
        baseUrl: SatLayers.eumBase, layers: const [SatLayers.eumLayer], version: '1.3.0',
        format: 'image/png', transparent: true, otherParameters: {'tb': b},
      );
    }
    return _opts!;
  }

  List<Widget> layers({DateTime? now}) => [
        TileLayer(urlTemplate: SatLayers.gibsUrl(gibsDay), userAgentPackageName: 'com.skynav.app', maxNativeZoom: 9),
        TileLayer(wmsOptions: _wms(now ?? DateTime.now()), tileProvider: _eum, userAgentPackageName: 'com.skynav.app', maxNativeZoom: 9),
      ];

  void dispose() => _eumClient.close();
}

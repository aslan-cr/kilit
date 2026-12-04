import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skynav/ui/sat_layers.dart';

void main() {
  setUp(SatLayers.clearMemo);

  test('karo numarası, 10 dakikalık dilim, NASA adresi', () {
    expect(SatLayers.tile(37.5753, 36.9228, 5), (19, 12)); // Kahramanmaraş
    expect(SatLayers.tile(37.5753, 36.9228, 7), (77, 49));
    expect(SatLayers.bucket(DateTime.utc(2026, 12, 4, 6, 47)), '202612040640');
    expect(SatLayers.bucket(DateTime.utc(2026, 12, 4, 6, 50)), '202612040650');
    expect(SatLayers.gibsUrl(DateTime.utc(2026, 12, 3)),
        'https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/VIIRS_NOAA20_CorrectedReflectance_TrueColor/default/2026-12-03/GoogleMapsCompatible_Level9/{z}/{y}/{x}.jpg');
    expect(SatLayers.attribution(DateTime(2026, 12, 4)), 'EUMETSAT Meteosat product 2026');
  });

  test('uydu bugün henüz geçmediyse (karo siyah) dünün görüntüsü; geçtiyse bugün', () async {
    final urls = <Uri>[];
    MockClient client() => MockClient((r) async { urls.add(r.url); return http.Response.bytes(Uint8List(10), 200); });
    final morning = DateTime.utc(2026, 12, 4, 6, 47);
    final black = await SatLayers.gibsDay(37.58, 36.92, client: client(), now: morning, dark: (_) async => 1.0);
    expect(black, DateTime.utc(2026, 12, 3));
    expect(urls.single.path, contains('/2026-12-04/GoogleMapsCompatible_Level9/5/12/19.jpg'));
    final full = await SatLayers.gibsDay(37.58, 36.92, client: client(), now: DateTime.utc(2026, 12, 4, 15), dark: (_) async => .01);
    expect(full, DateTime.utc(2026, 12, 4));
    // sunucu hatası / zaman aşımı: dün (asla siyah bugün değil)
    final err = await SatLayers.gibsDay(37.58, 36.92, client: MockClient((_) async => http.Response('', 500)), now: DateTime.utc(2026, 12, 5, 15),
        dark: (_) async => 0);
    expect(err, DateTime.utc(2026, 12, 4));
  });
}

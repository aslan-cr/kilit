import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/models.dart';
import 'package:skynav/data/place_catalog.dart';
import 'package:skynav/data/ski_resorts.dart';

CatalogPlace _p(String name, PlaceKind k, String area, double lat, double lon, {double? ele, List<String> alt = const [], bool km = true}) =>
    CatalogPlace(name: name, kind: k, area: area, lat: lat, lon: lon, ele: ele, alt: alt, km: km);

void main() {
  final all = [
    _p('Kahramanmaraş', PlaceKind.city, 'Kahramanmaraş', 37.585, 36.937, ele: 568, alt: ['Maraş']),
    _p('Göksun', PlaceKind.district, 'Göksun', 38.021, 36.497, ele: 1344),
    _p('Göksun Ovası', PlaceKind.nature, 'Göksun', 38.05, 36.45),
    _p('Ahır Dağı', PlaceKind.peak, 'Onikişubat', 37.67, 36.93, ele: 2301),
    _p('Bertiz', PlaceKind.village, 'Onikişubat', 37.75, 36.83, ele: 1050),
    _p('Tekir Yaylası', PlaceKind.yayla, 'Onikişubat', 37.70, 36.85, ele: 1400),
    _p('Kuzgun Yaylası', PlaceKind.yayla, 'Göksun', 38.10, 36.60, ele: 1700),
    _p('Menzelet Baraj Gölü', PlaceKind.water, 'Dulkadiroğlu', 37.70, 36.85),
    CatalogPlace(name: 'Palandöken Kayak Merkezi', area: 'Erzurum', kind: PlaceKind.ski, lat: 39.86, lon: 41.27, ele: 2200, top: 3176),
    CatalogPlace(name: 'Konaklı Kayak Merkezi', area: 'Erzurum', kind: PlaceKind.ski, lat: 39.98, lon: 41.10, ele: 2000, top: 2900),
    CatalogPlace(name: 'Erciyes Kayak Merkezi', area: 'Kayseri', kind: PlaceKind.ski, lat: 38.53, lon: 35.49, ele: 2200, top: 3400),
  ];

  test('arama anahtarı: Türkçe harfler, büyük İ/I, noktalama', () {
    expect(PlaceCatalog.key('Ahır Dağı'), 'ahir dagi');
    expect(PlaceCatalog.key('İSTANBUL'), 'istanbul');
    expect(PlaceCatalog.key('  ÇAĞLAYANCERİT  '), 'caglayancerit');
    expect(PlaceCatalog.key("Kahramanmaraş'ın  Yedikuyular-Kayak"), 'kahramanmaras in yedikuyular kayak');
  });

  test('tam ad önce, sonra baş harfler; diğer ad (Maraş) da bulur', () {
    expect(PlaceCatalog.search('göksun', among: all).map((p) => p.name).toList(), ['Göksun', 'Göksun Ovası']);
    expect(PlaceCatalog.search('GOKSUN', among: all).first.name, 'Göksun');
    expect(PlaceCatalog.search('maraş', among: all).first.name, 'Kahramanmaraş');
    expect(PlaceCatalog.search('ahir', among: all).single.name, 'Ahır Dağı');
    expect(PlaceCatalog.search('dagi', among: all).single.name, 'Ahır Dağı'); // sözcük başı
    expect(PlaceCatalog.search('b', among: all), isEmpty); // en az 2 harf
  });

  test('birden çok sözcük: ilçe/il + tür ("göksun yayla", "erzurum kayak")', () {
    expect(PlaceCatalog.search('göksun yayla', among: all).map((p) => p.name), ['Kuzgun Yaylası']);
    expect(PlaceCatalog.search('erzurum kayak', among: all).map((p) => p.name).toSet(), {'Palandöken Kayak Merkezi', 'Konaklı Kayak Merkezi'});
    expect(PlaceCatalog.search('maraş yayla', among: all).map((p) => p.name).toSet(), {'Tekir Yaylası', 'Kuzgun Yaylası'});
  });

  test('ekli sözcükler ("mahallesi", "yaylaları") ve yakındaki köy', () {
    final m = CatalogPlace(name: 'Dedeler', area: 'Onikişubat', kind: PlaceKind.quarter, lat: 37.74, lon: 36.84, ele: 1125, km: true, near: 'Bertiz');
    expect(m.detail, 'Mahalle · Bertiz yakını · Onikişubat · 1.125 m');
    final list = [...all, m];
    expect(PlaceCatalog.search('bertiz mahallesi', among: list).map((p) => p.name).toSet(), {'Bertiz', 'Dedeler'});
    expect(PlaceCatalog.search('göksun yaylaları', among: list).map((p) => p.name), ['Kuzgun Yaylası']);
    expect(PlaceCatalog.search('ahır dağı', among: list).first.name, 'Ahır Dağı');
    expect(PlaceCatalog.search('mahmut', among: list), isEmpty); // "mah" tür sözcüğü sanılmaz
  });

  test('türün belirgin adı', () {
    String k(String n, PlaceKind kind) => _p(n, kind, 'Göksun', 38, 36.5).kindName;
    expect(k('Kuz Tepe', PlaceKind.peak), 'Tepe');
    expect(k('Nurhak Dağları', PlaceKind.peak), 'Sıradağ');
    expect(k('Acı Sırtı', PlaceKind.peak), 'Sırt');
    expect(k('Püren Geçidi', PlaceKind.peak), 'Geçit');
    expect(k('Berit Dağı', PlaceKind.peak), 'Dağ');
    expect(k('Menzelet Baraj Gölü', PlaceKind.water), 'Baraj gölü');
    expect(k('Kemalpaşa Göleti', PlaceKind.water), 'Gölet');
    expect(k('Döngel Mağarası', PlaceKind.nature), 'Mağara');
    expect(k('Geben Vadisi Milli Parkı', PlaceKind.nature), 'Koruma alanı');
    expect(k('Azgıt Kalesi', PlaceKind.history), 'Kale');
    expect(k('Til Höyük', PlaceKind.history), 'Höyük');
    expect(k('Kamereddin Hanı', PlaceKind.history), 'Han');
    expect(k('Kumyeri', PlaceKind.locality), 'Mevki');
  });

  test('eşit puanda yakın olan önde', () {
    final near = PlaceCatalog.search('kayak', among: all, near: const GeoPoint2(38.5, 35.5));
    expect(near.first.name, 'Erciyes Kayak Merkezi');
    final far = PlaceCatalog.search('kayak', among: all, near: const GeoPoint2(39.9, 41.2));
    expect(far.first.name, 'Palandöken Kayak Merkezi');
  });

  test('etiket, ayrıntı satırı, nokta', () {
    final b = all.firstWhere((p) => p.name == 'Bertiz');
    expect(b.label, 'Bertiz, Onikişubat');
    expect(b.detail, 'Köy · Onikişubat · 1.050 m');
    expect(b.point.elevation, 1050);
    expect(b.point.name, 'Bertiz, Onikişubat');
    final g = all.firstWhere((p) => p.name == 'Göksun');
    expect(g.label, 'Göksun, Kahramanmaraş');
    final pal = all.firstWhere((p) => p.name.startsWith('Palandöken'));
    expect(pal.label, 'Palandöken Kayak Merkezi');
    expect(pal.detail, 'Erzurum · 2.200–3.176 m'); // ad zaten "Kayak Merkezi" diyor
    expect(pal.kindName, 'Kayak merkezi');
    expect(all.first.detail, 'İl merkezi · 568 m');
  });

  test('Türkçe alfabe sırası ve metre biçimi', () {
    final names = ['Türkoğlu', 'Çağlayancerit', 'Onikişubat', 'Afşin', 'Ekinözü', 'Dulkadiroğlu', 'Elbistan', 'Göksun', 'Nurhak', 'Pazarcık', 'Andırın'];
    names.sort(PlaceCatalog.compareTr);
    expect(names, ['Afşin', 'Andırın', 'Çağlayancerit', 'Dulkadiroğlu', 'Ekinözü', 'Elbistan', 'Göksun', 'Nurhak', 'Onikişubat', 'Pazarcık', 'Türkoğlu']);
    expect(['Işık', 'İnce', 'Ilgaz', 'Ihlara'].toList()..sort(PlaceCatalog.compareTr), ['Ihlara', 'Ilgaz', 'Işık', 'İnce']);
    expect(PlaceCatalog.meters(2150), '2.150');
    expect(PlaceCatalog.meters(568.4), '568');
  });

  test('varlık dosyası biçimi ayrıştırılır', () {
    final j = jsonEncode({'items': [
      ['Bertiz', 'k', 'Onikişubat', 37.75, 36.83, 1050, ''],
      ['Ahır Dağı', 'd', 'Onikişubat', 37.67, 36.93, 2301, 'Ahırdağı'],
      ['Bilinmeyen', '?', 'X', 0, 0, null, ''],
      ['Dedeler', 'm', 'Onikişubat', 37.74, 36.84, 1125, '', 'Bertiz'],
    ]});
    final l = PlaceCatalog.parse(j);
    expect(l.length, 3);
    expect(l[2].near, 'Bertiz');
    expect(l[0].near, isNull);
    expect(l[1].alt, ['Ahırdağı']);
    expect(l[1].kind, PlaceKind.peak);
    expect(l.every((p) => p.km), isTrue);
  });

  test('kayak merkezleri listesi tutarlı', () {
    expect(skiResorts, isNotEmpty);
    for (final r in skiResorts) {
      expect(r.lat, inInclusiveRange(35.8, 42.2), reason: r.name);
      expect(r.lon, inInclusiveRange(25.6, 44.9), reason: r.name);
      expect(r.top, greaterThanOrEqualTo(r.base), reason: r.name);
      expect(r.base, inInclusiveRange(300, 3500), reason: r.name);
    }
    expect(skiResorts.map((r) => r.name).toSet().length, skiResorts.length, reason: 'aynı ad iki kez');
  });
}

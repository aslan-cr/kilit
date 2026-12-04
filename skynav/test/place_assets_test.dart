import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/data/place_catalog.dart';
import 'package:skynav/data/ski_resorts.dart';

/// Gerçek yer verisi (assets/places/kahramanmaras.json + lib/data/ski_resorts.dart) tutarlı mı.
void main() {
  final km = PlaceCatalog.parse(File('assets/places/kahramanmaras.json').readAsStringSync());
  final all = [...km, for (final r in skiResorts) CatalogPlace.resort(r)];
  const districts = ['Afşin', 'Andırın', 'Çağlayancerit', 'Dulkadiroğlu', 'Ekinözü', 'Elbistan', 'Göksun', 'Nurhak',
      'Onikişubat', 'Pazarcık', 'Türkoğlu'];

  int count(Set<PlaceKind> k) => km.where((p) => k.contains(p.kind)).length;

  test('Kahramanmaraş: il merkezi, 11 ilçe ve her türden yer', () {
    expect(km.where((p) => p.kind == PlaceKind.city).map((p) => p.name), ['Kahramanmaraş']);
    expect(km.where((p) => p.kind == PlaceKind.district).map((p) => p.name).toSet(), districts.toSet());
    expect(count({PlaceKind.quarter, PlaceKind.village, PlaceKind.town}), greaterThan(1000));
    expect(count({PlaceKind.peak}), greaterThan(200));
    expect(count({PlaceKind.yayla}), greaterThanOrEqualTo(15));
    expect(count({PlaceKind.water}), greaterThanOrEqualTo(20));
    expect(count({PlaceKind.nature}), greaterThanOrEqualTo(30));
    expect(count({PlaceKind.history}), greaterThanOrEqualTo(40));
    for (final d in districts) {
      expect(km.where((p) => p.area == d).length, greaterThan(25), reason: d);
    }
  });

  test('her yer il sınırları içinde, adı düzgün, yüksekliği makul', () {
    for (final p in km) {
      expect(p.lat, inInclusiveRange(37.1, 38.75), reason: p.name);
      expect(p.lon, inInclusiveRange(35.9, 37.9), reason: p.name);
      expect(p.km, isTrue);
      expect(p.name.trim(), p.name);
      expect(p.name, isNot(matches(RegExp(r'^[a-zçğıöşü]'))), reason: 'küçük harfle başlıyor: ${p.name}');
      expect(p.name.toLowerCase(), isNot(anyOf(contains('havuz'), equals('mezra'), contains('su deposu'))));
      expect(p.area == 'Kahramanmaraş' || districts.contains(p.area), isTrue, reason: '${p.name}: ${p.area}');
      if (p.ele != null) expect(p.ele, inInclusiveRange(150, 3200), reason: p.name);
    }
  });

  test('bilinen yerler doğru türde ve yerde', () {
    CatalogPlace one(String n) => km.firstWhere((p) => p.name == n);
    expect(one('Nurhak Dağı').kind, PlaceKind.peak);
    expect(one('Nurhak Dağı').ele, greaterThan(3000));
    expect(one('Nurhak Dağı').detail, 'Dağ · Nurhak · 3.071 m');
    expect(one('Nurhak Dağları').kindName, 'Sıradağ');
    expect(one('Menzelet Baraj Gölü').kindName, 'Baraj gölü');
    expect(one('Menzelet Baraj Gölü').detail, isNot(contains('Baraj gölü'))); // ad zaten söylüyor
    expect(one('Karlıdağ').detail, startsWith('Dağ · ')); // "…dağ" bitişik: tür yine yazılır
    expect(one('Başkonuş Yaylası').kind, PlaceKind.yayla);
    expect(one('Döngel Mağarası').kindName, 'Mağara');
    expect(one('Kahramanmaraş Kalesi').kindName, 'Kale');
    expect(one('Kahramanmaraş').alt, contains('Maraş'));
    expect(one('Kahramanmaraş').ele, inInclusiveRange(450, 700)); // OSM'deki 1164 değil
  });

  test('gerçek veride arama', () {
    List<String> s(String q) => [for (final p in PlaceCatalog.search(q, among: all)) p.label];
    expect(s('göksun').first, 'Göksun, Kahramanmaraş');
    expect(s('maraş').first, 'Kahramanmaraş');
    expect(s('yedikuyular').first, 'Yedikuyular Kayak Merkezi');
    expect(s('nurhak dağı').first, 'Nurhak Dağı, Nurhak');
    expect(s('başkonuş'), contains('Başkonuş Yaylası, Onikişubat'));
    expect(s('palandöken').first, 'Palandöken Kayak Merkezi');
    expect(s('erciyes kayak').first, 'Erciyes Kayak Merkezi');
    expect(s('göksun yaylası'), isNotEmpty);
    expect(PlaceCatalog.search('göksun yaylası', among: all).every((p) => p.area == 'Göksun' && p.kind == PlaceKind.yayla), isTrue);
  });

  test('kayak merkezleri: Türkiye geneli, Palandöken ilk, Yedikuyular Maraş\'ta', () {
    expect(skiResorts.length, greaterThanOrEqualTo(30));
    expect(skiResorts.first.name, 'Palandöken');
    final y = skiResorts.firstWhere((r) => r.name == 'Yedikuyular');
    expect(y.city, 'Kahramanmaraş');
    expect(PlaceCatalog.km(y.lat, y.lon, 37.648, 37.042), lessThan(3));
    expect(skiResorts.map((r) => r.city).toSet().length, greaterThanOrEqualTo(25));
  });
}

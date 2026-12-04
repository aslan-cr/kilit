// Yer rehberi: Türkiye'nin kayak merkezleri + Kahramanmaraş'ın her yeri (ilçeler, mahalleler ve köyler, mezralar,
// dağlar, yaylalar, göller ve barajlar, doğa ve tarihi yerler). İnternetsiz; yazarken anında bulunur.
// Kaynak: OpenStreetMap katkıcıları (ODbL), GeoNames (CC BY 4.0), Wikidata (CC0), Vikipedi (CC BY-SA); yükseklik OSM
// "ele" etiketinden ya da Copernicus DEM'den (Open-Meteo). Veri tools/places/build.py ile üretilir; uydurma yer ya da konum yoktur.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';
import 'ski_resorts.dart';

enum PlaceKind {
  city('İl merkezi', 'c'),
  district('İlçe merkezi', 'i'),
  town('Belde', 'b'),
  quarter('Mahalle', 'm'),
  village('Köy', 'k'),
  hamlet('Mezra', 'z'),
  peak('Dağ', 'd'),
  yayla('Yayla', 'y'),
  water('Göl ve baraj', 'g'),
  nature('Doğa', 'n'),
  history('Tarihi yer', 't'),
  locality('Mevki', 'l'),
  ski('Kayak merkezi', 'p'),
  airport('Havalimanı', 'h');

  final String label, code;
  const PlaceKind(this.label, this.code);
  static PlaceKind? of(String code) {
    for (final k in values) {
      if (k.code == code) return k;
    }
    return null;
  }

  /// Aramada tür adıyla da bulunsun ("göksun yayla", "erzurum kayak", "bertiz mahallesi").
  List<String> get words => switch (this) {
        city || district || town => const ['merkez', 'ilce', 'sehir', 'belde'],
        quarter || village => const ['mahalle', 'koy'],
        hamlet => const ['mezra', 'koy', 'oba'],
        peak => const ['dag', 'tepe', 'zirve', 'sirt', 'gecit'],
        yayla => const ['yayla'],
        water => const ['gol', 'golet', 'baraj'],
        nature => const ['doga', 'park', 'magara', 'selale', 'kanyon', 'vadi', 'pinar', 'ova'],
        history => const ['tarihi', 'kale', 'oren', 'muze', 'hoyuk', 'han'],
        locality => const ['mevki'],
        ski => const ['kayak', 'ski', 'pist'],
        airport => const ['havalimani', 'havaalani', 'ucak'],
      };

  /// Sözcük bu türün adı mı: "dag", "dagi", "mahallesi", "koyleri" (en çok 4 harflik ek).
  bool word(String t) => words.any((w) => w.startsWith(t) || (t.startsWith(w) && t.length - w.length <= 4));
}

class CatalogPlace {
  final String name;
  /// Kahramanmaraş yerlerinde ilçe, kayak merkezlerinde il.
  final String area;
  final PlaceKind kind;
  final double lat, lon;
  /// Metre. Kayak merkezinde pist altı (en alçak lift); [top] en yüksek nokta.
  final double? ele, top;
  final List<String> alt;
  final bool km;
  /// Kırsaldaki mahalle ve mezralarda en yakın köy ya da belde ("Bertiz yakını").
  final String? near;

  CatalogPlace({required this.name, required this.area, required this.kind, required this.lat, required this.lon,
      this.ele, this.top, this.alt = const [], this.km = false, this.near});

  factory CatalogPlace.resort(SkiResort r) => CatalogPlace(
      name: r.fullName, area: r.city, kind: PlaceKind.ski, lat: r.lat, lon: r.lon, ele: r.base, top: r.top,
      alt: r.alt, km: r.city == 'Kahramanmaraş');

  /// Seçilince görünen ad (Yerlerim'e de bu adla kaydedilir).
  String get label => switch (kind) {
        PlaceKind.city || PlaceKind.ski => name,
        PlaceKind.district => '$name, Kahramanmaraş',
        _ => '$name, $area',
      };

  GeoPoint2 get point => GeoPoint2(lat, lon, elevation: ele, name: label);

  /// Listede adın altındaki satır: "Köy · Onikişubat · 1.250 m", "Mahalle · Bertiz yakını · Onikişubat".
  String get detail => describe();

  /// [detail]; ad türü zaten söylüyorsa ("Yedikuyular Kayak Merkezi", "Menzelet Baraj Gölü") tür tekrar yazılmaz.
  /// İlçe ya da il başlığı altında listelenirken [withArea] false verilir.
  String describe({bool withArea = true}) {
    final h = ele == null ? null : top != null && top! > ele! + 20 ? '${PlaceCatalog.meters(ele!)}–${PlaceCatalog.meters(top!)} m' : '${PlaceCatalog.meters(ele!)} m';
    final k = kindName, kk = PlaceCatalog.key(k);
    return [
      if (_nameKey != kk && !_nameKey.endsWith(' $kk')) k,
      if (near != null) '$near yakını',
      if (withArea && kind != PlaceKind.city) area,
      ?h,
    ].join(' · ');
  }

  /// Türün adı, yerin adına göre daha belirgin: Tepe, Sırt, Geçit, Pınar, Mağara, Kale, Höyük, Baraj gölü…
  String get kindName {
    bool has(String w) => _nameWords.any((x) => x.startsWith(w));
    return switch (kind) {
      PlaceKind.peak => has('daglari') ? 'Sıradağ' : has('tepe') ? 'Tepe' : has('sirt') ? 'Sırt'
          : has('gecid') || has('beli') || has('gedig') ? 'Geçit' : kind.label,
      PlaceKind.nature => has('pinar') ? 'Pınar' : has('magara') ? 'Mağara' : has('ovasi') ? 'Ova' : has('selale') ? 'Şelale'
          : has('vadisi') && !has('parki') ? 'Vadi' : has('parki') || has('koruma') || has('sahasi') ? 'Koruma alanı'
          : has('mesire') ? 'Mesire yeri' : kind.label,
      PlaceKind.history => has('kale') || has('kalesi') ? 'Kale' : has('hoyu') || has('huyu') || _nameKey.endsWith('hoyuk') ? 'Höyük'
          : has('han') || has('hani') ? 'Han' : has('muze') ? 'Müze' : has('koprusu') ? 'Köprü' : kind.label,
      PlaceKind.water => _nameKey.contains('baraj golu') ? 'Baraj gölü' : has('baraj') ? 'Baraj' : has('golet') ? 'Gölet' : 'Göl',
      _ => kind.label,
    };
  }

  late final String _nameKey = PlaceCatalog.key(name);
  late final List<String> _nameWords = _nameKey.split(' ');
  late final List<String> _altKeys = [for (final a in alt) PlaceCatalog.key(a)];
  late final List<String> _areaWords = [...PlaceCatalog.key(area).split(' '), if (km) ...const ['kahramanmaras', 'maras']];

  /// Arama puanı (0: eşleşmedi). [q]: düzleştirilmiş sorgu, [toks]: sözcükleri.
  int score(String q, List<String> toks) {
    int s;
    if (_nameKey == q) {
      s = 100;
    } else if (_altKeys.contains(q)) {
      s = 95;
    } else if (_nameKey.startsWith(q)) {
      s = 85;
    } else if (_altKeys.any((a) => a.startsWith(q))) {
      s = 78;
    } else if (_nameWords.any((w) => w.startsWith(q))) {
      s = 70;
    } else if (toks.length > 1 && toks.every((t) => _nameWords.any((w) => w.startsWith(t)) || _areaWords.any((w) => w.startsWith(t)) ||
        (near != null && PlaceCatalog.key(near!).startsWith(t)) || kind.word(t)) && toks.any((t) => _nameWords.any((w) => w.startsWith(t)) || kind.word(t))) {
      // birden çok sözcük: ad + ilçe/il + tür ("göksun yayla", "erzurum kayak", "ahır dağı")
      s = 55;
    } else if (q.length >= 3 && (_nameKey.contains(q) || _altKeys.any((a) => a.contains(q)))) {
      s = 35;
    } else {
      return 0;
    }
    return s + _bonus + (km ? 2 : 0);
  }

  int get _bonus => switch (kind) {
        PlaceKind.city => 12,
        PlaceKind.district => 10,
        PlaceKind.ski => 8,
        PlaceKind.town => 6,
        PlaceKind.peak || PlaceKind.yayla => 4,
        PlaceKind.water || PlaceKind.airport => 3,
        PlaceKind.quarter || PlaceKind.village => 2,
        PlaceKind.nature || PlaceKind.history => 1,
        PlaceKind.hamlet || PlaceKind.locality => 0,
      };
}

class PlaceCatalog {
  static const asset = 'assets/places/kahramanmaras.json';
  static List<CatalogPlace>? _all;
  static Future<List<CatalogPlace>>? _loading;

  /// Yüklendiyse tüm yerler (yoksa null; [load] çağır).
  static List<CatalogPlace>? get loaded => _all;

  /// Kahramanmaraş yerleri (varlık dosyasından) + Türkiye kayak merkezleri (kodda). Bir kez yüklenir.
  static Future<List<CatalogPlace>> load() {
    // yüklüyse çağıranın kuşağında yeni bir Future (eski Future'a bağlanmak testlerde takılır)
    if (_all != null) return Future.value(_all!);
    return _loading ??= () async {
        List<CatalogPlace> km;
        try {
          km = await compute(parse, await rootBundle.loadString(asset));
        } catch (_) {
          km = const [];
        }
        return _all = [...km, for (final r in skiResorts) CatalogPlace.resort(r)];
      }();
  }

  @visibleForTesting
  static void setForTest(List<CatalogPlace>? all) {
    _all = all;
    _loading = null;
  }

  /// Varlık dosyası: {"items": [[ad, tür kodu, ilçe, enlem, boylam, yükseklik|null, "diğer adlar;...", yakındaki köy?], ...]}.
  static List<CatalogPlace> parse(String json) {
    final items = (jsonDecode(json) as Map)['items'] as List;
    final out = <CatalogPlace>[];
    for (final e in items) {
      final r = e as List;
      final kind = PlaceKind.of(r[1] as String);
      if (kind == null) continue;
      out.add(CatalogPlace(
        name: r[0] as String, kind: kind, area: r[2] as String, lat: (r[3] as num).toDouble(), lon: (r[4] as num).toDouble(),
        ele: (r[5] as num?)?.toDouble(), alt: r.length > 6 && (r[6] as String).isNotEmpty ? (r[6] as String).split(';') : const [], km: true,
        near: r.length > 7 ? r[7] as String? : null,
      ));
    }
    return out;
  }

  /// Yazarken arama: en iyi [limit] sonuç. Eşit puanda [near]'a yakın olan, sonra kısa ad önde.
  static List<CatalogPlace> search(String query, {GeoPoint2? near, int limit = 6, List<CatalogPlace>? among}) {
    final all = among ?? _all;
    final q = key(query);
    if (all == null || q.length < 2) return const [];
    final toks = q.split(' ');
    final hits = <(int, double, CatalogPlace)>[];
    for (final p in all) {
      final s = p.score(q, toks);
      if (s > 0) hits.add((s, near == null ? 0 : km(near.lat, near.lon, p.lat, p.lon), p));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$3.name.length - b.$3.name.length);
    return [for (final h in hits.take(limit)) h.$3];
  }

  /// Arama anahtarı: Türkçe harfler düzleştirilir, küçük harf, noktalama boşluk olur ("Ahır Dağı" → "ahir dagi").
  static String key(String s) {
    const map = {'ç': 'c', 'Ç': 'c', 'ğ': 'g', 'Ğ': 'g', 'ı': 'i', 'I': 'i', 'İ': 'i', 'ö': 'o', 'Ö': 'o', 'ş': 's', 'Ş': 's',
        'ü': 'u', 'Ü': 'u', 'â': 'a', 'Â': 'a', 'î': 'i', 'Î': 'i', 'û': 'u', 'Û': 'u'};
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final m = map[ch] ?? ch.toLowerCase();
      b.write(RegExp(r'[a-z0-9]').hasMatch(m) ? m : ' ');
    }
    return b.toString().trim().split(RegExp(r'\s+')).join(' ');
  }

  /// Türkçe alfabe sırası (ç c'den, ğ g'den, ı i'den önce, ö o'dan, ş s'den, ü u'dan sonra).
  static int compareTr(String a, String b) {
    const order = 'aâbcçdefgğhıiîjklmnoöprsştuüûvyz';
    int rank(String c) {
      final l = c == 'I' ? 'ı' : c == 'İ' ? 'i' : c.toLowerCase();
      final i = order.indexOf(l);
      return i < 0 ? 100 + l.codeUnitAt(0) : i;
    }

    final n = math.min(a.length, b.length);
    for (var i = 0; i < n; i++) {
      final d = rank(a[i]) - rank(b[i]);
      if (d != 0) return d;
    }
    return a.length - b.length;
  }

  /// 2150 → "2.150".
  static String meters(double m) {
    final s = m.round().toString();
    return s.length > 3 ? '${s.substring(0, s.length - 3)}.${s.substring(s.length - 3)}' : s;
  }

  static double km(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180, dLon = (lon2 - lon1) * math.pi / 180;
    final h = math.pow(math.sin(dLat / 2), 2) + math.cos(lat1 * math.pi / 180) * math.cos(lat2 * math.pi / 180) * math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.sqrt(h.toDouble()));
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Uçak tipi ve tescil bilgisi (ADS-B yayınında yoktur; icao24 kimliğiyle kayıt veritabanından gelir).
class AircraftInfo {
  final String? manufacturer, model, typecode, registration, operator;
  const AircraftInfo({this.manufacturer, this.model, this.typecode, this.registration, this.operator});

  bool get isEmpty => [manufacturer, model, typecode, registration].every((v) => v == null || v.isEmpty);

  /// "Boeing E-3A Sentry" (üretici adı modelde zaten varsa tekrarlanmaz).
  String? get title {
    final m = model?.trim() ?? '', mf = manufacturer?.trim() ?? '';
    if (m.isEmpty) return mf.isEmpty ? null : mf;
    if (mf.isEmpty || m.toLowerCase().startsWith(mf.toLowerCase().split(' ').first)) return m;
    return '$mf $m';
  }

  /// Bilinen tipler için kısa, gündelik açıklama (yoksa null).
  String? get note => aircraftTypeNote(typecode, model);

  Map<String, dynamic> toJson() => {'mf': manufacturer, 'm': model, 'tc': typecode, 'reg': registration, 'op': operator};
  static AircraftInfo fromJson(Map j) => AircraftInfo(manufacturer: j['mf'] as String?, model: j['m'] as String?, typecode: j['tc'] as String?,
      registration: j['reg'] as String?, operator: j['op'] as String?);
}

String? _s(Object? v) { final t = v?.toString().trim() ?? ''; return t.isEmpty ? null : t; }

/// Bilinen bazı tiplerin kısa açıklaması (ICAO tip kodu ya da model adına göre).
String? aircraftTypeNote(String? typecode, String? model) {
  final tc = (typecode ?? '').toUpperCase(), m = (model ?? '').toUpperCase();
  bool any(List<String> codes) => codes.contains(tc);
  if (any(['E3TF', 'E3CF']) || m.contains('E-3') || m.contains('SENTRY')) return 'AWACS: sırtındaki dönen radarla geniş bir bölgenin hava sahasını gözetleyen erken uyarı uçağı.';
  if (any(['E737', 'E7WW']) || m.contains('WEDGETAIL')) return 'Havadan erken uyarı ve kontrol uçağı (Boeing 737 tabanlı).';
  if (any(['K35R', 'K35E', 'KC10', 'KC46']) || m.contains('KC-') || m.contains('MRTT')) return 'Havada yakıt ikmal uçağı: diğer uçaklara uçarken yakıt verir.';
  if (any(['R135']) || m.contains('RC-135')) return 'Keşif ve elektronik dinleme uçağı.';
  if (any(['P8']) || m.contains('POSEIDON')) return 'Deniz devriye ve denizaltı arama uçağı.';
  if (any(['Q4']) || m.contains('GLOBAL HAWK')) return 'İnsansız yüksek irtifa keşif uçağı.';
  if (any(['C17'])) return 'Ağır askerî nakliye uçağı (C-17 Globemaster).';
  if (any(['A400']) || m.contains('A400M')) return 'Askerî nakliye uçağı (A400M Atlas).';
  if (any(['C130', 'C30J']) || m.contains('HERCULES')) return 'Askerî nakliye uçağı (C-130 Herkül).';
  if (any(['F16', 'F15', 'F35', 'EUFI', 'RFAL', 'F18H', 'F18S'])) return 'Savaş uçağı.';
  if (any(['A388'])) return 'Dünyanın en büyük yolcu uçağı (Airbus A380).';
  if (any(['B741', 'B742', 'B744', 'B748'])) return 'Dört motorlu dev "Jumbo Jet" (Boeing 747).';
  if (tc.startsWith('H') && tc.length <= 4 && (m.contains('HELICOPTER') || m.contains('HELİKOPTER'))) return 'Helikopter.';
  return null;
}

/// Uçak tipi sorgusu: önce OpenSky uçak veritabanı, yanıt yoksa hexdb.io. Sonuçlar bellekte tutulur
/// (aynı uçağa ikinci kez dokununca istek atılmaz). Yalnızca kullanıcı bir uçağa dokununca çağrılır.
class AircraftInfoService {
  AircraftInfoService({http.Client? client}) : _c = client ?? http.Client();
  final http.Client _c;
  static final Map<String, Future<AircraftInfo?>> _mem = {};
  static const _timeout = Duration(seconds: 8);

  Future<AircraftInfo?> lookup(String icao24) {
    final k = icao24.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{6}$').hasMatch(k)) return Future.value(null);
    return _mem[k] ??= _fetch(k).then((v) { if (v == null) _mem.remove(k); return v; });
  }

  Future<AircraftInfo?> _fetch(String k) async {
    for (final (url, parse) in [
      ('https://opensky-network.org/api/metadata/aircraft/icao/$k', parseOpenSky),
      ('https://hexdb.io/api/v1/aircraft/$k', parseHexdb),
    ]) {
      try {
        final r = await _c.get(Uri.parse(url), headers: {'Accept': 'application/json'}).timeout(_timeout);
        if (r.statusCode != 200 || r.body.isEmpty) continue;
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        if (j is! Map) continue;
        final info = parse(j);
        if (info != null && !info.isEmpty) return info;
      } catch (_) {}
    }
    return null;
  }

  /// OpenSky: {"manufacturerName","model","typecode","registration","operator","owner",...}
  static AircraftInfo? parseOpenSky(Map j) => AircraftInfo(
        manufacturer: _s(j['manufacturerName']) ?? _s(j['manufacturerIcao']),
        model: _s(j['model']),
        typecode: _s(j['typecode']),
        registration: _s(j['registration']),
        operator: _s(j['operator']) ?? _s(j['owner']),
      );

  /// hexdb.io: {"Manufacturer","Type","ICAOTypeCode","Registration","RegisteredOwners",...}
  static AircraftInfo? parseHexdb(Map j) => AircraftInfo(
        manufacturer: _s(j['Manufacturer']),
        model: _s(j['Type']),
        typecode: _s(j['ICAOTypeCode']),
        registration: _s(j['Registration']),
        operator: _s(j['RegisteredOwners']),
      );
}

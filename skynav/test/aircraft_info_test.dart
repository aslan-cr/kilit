import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skynav/astro/aircraft_info.dart';

void main() {
  test('OpenSky yanıtı: AWACS tipi, tescil, işletici ve açıklama', () async {
    final c = MockClient((r) async {
      expect(r.url.toString(), 'https://opensky-network.org/api/metadata/aircraft/icao/4d03cd');
      return http.Response(jsonEncode({'icao24': '4d03cd', 'registration': 'LX-N90455', 'manufacturerName': 'Boeing', 'model': 'E-3A Sentry',
          'typecode': 'E3TF', 'operator': '', 'owner': 'NATO'}), 200);
    });
    final i = await AircraftInfoService(client: c).lookup('4D03CD');
    expect(i!.title, 'Boeing E-3A Sentry');
    expect(i.typecode, 'E3TF');
    expect(i.registration, 'LX-N90455');
    expect(i.operator, 'NATO');
    expect(i.note, contains('AWACS'));
  });

  test("OpenSky yanıt vermezse hexdb.io'ya geçer; üretici modelde varsa tekrar etmez", () async {
    final c = MockClient((r) async {
      if (r.url.host == 'opensky-network.org') return http.Response('', 404);
      return http.Response(jsonEncode({'ModeS': '4B1814', 'Registration': 'TC-JJA', 'Manufacturer': 'Boeing', 'Type': 'Boeing 777-3F2ER',
          'ICAOTypeCode': 'B77W', 'RegisteredOwners': 'Turkish Airlines'}), 200);
    });
    final i = await AircraftInfoService(client: c).lookup('4b1814');
    expect(i!.title, 'Boeing 777-3F2ER');
    expect(i.operator, 'Turkish Airlines');
    expect(i.note, isNull);
  });

  test('ikisi de yanıt vermezse null; geçersiz kod sorgulanmaz', () async {
    var calls = 0;
    final c = MockClient((r) async { calls++; return http.Response('', 500); });
    final s = AircraftInfoService(client: c);
    expect(await s.lookup('abc123'), isNull);
    expect(calls, 2);
    expect(await s.lookup('xyz'), isNull);
    expect(calls, 2);
  });

  test('bilinen tip açıklamaları', () {
    expect(aircraftTypeNote('K35R', 'KC-135R Stratotanker'), contains('yakıt ikmal'));
    expect(aircraftTypeNote('C30J', null), contains('Herkül'));
    expect(aircraftTypeNote('A388', 'A380-861'), contains('A380'));
    expect(aircraftTypeNote('B738', '737-8F2'), isNull);
  });
}

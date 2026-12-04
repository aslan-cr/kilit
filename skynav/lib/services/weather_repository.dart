import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../data/models.dart';
import '../engine/google_blend.dart';
import '../engine/obs_correction.dart';
import '../engine/obs_weather.dart';
import '../engine/validator.dart';
import '../engine/weather_engine.dart';
import '../engine/lab_calculators.dart';
import '../pro/pro_service.dart';
import 'google_weather.dart';
import 'location_service.dart';
import 'metar_service.dart';
import 'mountain_radar.dart';
import 'open_meteo_service.dart';
import 'shared_state.dart';
import 'store.dart';

/// Onaylı hava durumu: ekranda yalnızca doğrulanmış (confirmed) veri görünür.
/// 1 sn'lik nabız adayı sessizce 10 kontrolden geçirir; geçene dek önceki onaylı veri kalır.
class WeatherController extends ChangeNotifier {
  static final WeatherController I = WeatherController._();
  WeatherController._();

  final _om = OpenMeteoService();
  final _radar = MountainRadar();
  final _metar = MetarService();

  WeatherSnapshot? confirmed;
  Analysis? analysis;
  List<LabResult> lab = const [];
  LocStatus locStatus = LocStatus.ok;
  bool offline = false;
  bool turbo = false;

  /// Yalnızca test/ekran görüntüsü için: veriyi doğrudan yerleştirir.
  @visibleForTesting
  void debugSet(WeatherSnapshot s, Analysis a) { confirmed = s; analysis = a; lab = computeLab(s, a); notifyListeners(); }

  WeatherSnapshot? _candidate;
  Analysis? _candAnalysis;
  GeoPoint2? _place;
  GeoPoint2? get place => _place;

  /// Yer değişirken geçilen yer (ekranda "X yükleniyor…"); null = geçiş yok.
  GeoPoint2? switching;
  /// Yer geçişi olmadıysa kısa açıklama (ekranda gösterilir; yeni geçişte ya da kapatınca silinir).
  String? switchNote;
  void clearSwitchNote() { switchNote = null; notifyListeners(); }
  /// Ekrandaki verinin istendiği yer (null = GPS). Geçiş olmazsa buraya dönülür.
  GeoPoint2? _shown;
  /// Her yer değişiminde artar: eski yer için başlamış isteğin sonucu atılır.
  int _gen = 0;
  /// Meşgulken istenen yenileme: eldeki iş bitince hemen yeniden.
  bool _again = false;

  /// Yalnızca test: ağ yerine bu çağrılır (yer → hazır veri).
  @visibleForTesting
  static Future<WeatherSnapshot> Function(GeoPoint2 p)? debugFetch;
  DateTime _lastFetch = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastMountain = DateTime.fromMillisecondsSinceEpoch(0);
  List<Mountain> _mountains = const [];
  bool _busy = false;

  Duration get interval => turbo && ProService.I.state.isPro ? const Duration(minutes: 1) : const Duration(minutes: 15);

  /// Her saniye çağrılır (main'deki Timer).
  void pulse() {
    // 1) Adayı sessizce doğrula; onaylanırsa tek hamlede yer değiştir.
    final c = _candidate, ca = _candAnalysis;
    if (c != null && ca != null) {
      // Kayıtlı (açılış) veri ani sapma kıyasına girmez: taze veri her zaman onun yerine geçer
      final prev = confirmed?.fromCache == true ? null : confirmed;
      final ok = Validator.verify(c, ca, prev: prev, integrityOk: _integrity());
      _candidate = null; _candAnalysis = null;
      if (ok) {
        confirmed = c; analysis = ca; lab = computeLab(c, ca);
        notifyListeners();
      }
    }
    // 2) Hız limitli yenileme (API/pil koruması)
    if (!_busy && DateTime.now().difference(_lastFetch) >= interval) refresh();
  }

  bool _integrity() {
    final d = ProService.I.discount;
    if (d.until != null && d.until!.isAfter(DateTime.now().add(const Duration(days: 7, minutes: 5)))) return false; // indirim 7 günü aşamaz
    return true;
  }

  /// Açılışta: son indirilen veri (uygulama ya da arka plan görevi kaydeder) beklemeden gösterilir;
  /// taze veri gelince her zamanki gibi doğrulanıp sessizce yerine geçer.
  Future<void> warmStart() async {
    if (confirmed != null) return;
    final snap = await OpenMeteoService.loadLast();
    if (snap == null || confirmed != null) return;
    // Yalnızca son bilinen konumun verisi (başka şehrin verisi "konumum" diye gösterilmesin)
    final here = LocationService.lastKnown;
    if (_place != null || here == null || !nearSamePlace(snap.place, here)) return;
    final bias = (Store.prefs.get('bias_c', defaultValue: 0.0) as num).toDouble();
    final a = WeatherEngine.analyze(snap, biasCorrection: bias);
    if (Validator.verify(snap, a, integrityOk: _integrity())) {
      confirmed = snap; analysis = a; lab = computeLab(snap, a);
      notifyListeners();
    }
  }

  Future<void> setPlace(GeoPoint2 p) => _switchTo(p);
  Future<void> useGps() => _switchTo(null);

  /// Yer değiştir: eski yer için süren istek beklenmez (sonucu atılır), yeni yerin verisi gelince ekran hemen geçer.
  Future<void> _switchTo(GeoPoint2? p) {
    _place = p; _gen++;
    _lastFetch = DateTime.fromMillisecondsSinceEpoch(0);
    _mountains = const []; _lastMountain = DateTime.fromMillisecondsSinceEpoch(0);
    _candidate = null; _candAnalysis = null;
    switching = p ?? const GeoPoint2(0, 0, name: 'Konumum');
    switchNote = null;
    notifyListeners();
    return refresh(force: true);
  }

  void _switchFailed(String why) {
    final n = switching?.name ?? '';
    switching = null;
    final note = switchNote = '${n.isEmpty ? 'Seçtiğin yer' : n}: $why';
    _place = _shown; // ekrandaki yerde kal (yoksa 15 dk sonra kendiliğinden atlardı)
    Timer(const Duration(seconds: 8), () { if (switchNote == note) clearSwitchNote(); });
  }

  Future<void> refresh({bool force = false}) async {
    if (_busy) { if (force) _again = true; return; }
    if (!force && DateTime.now().difference(_lastFetch) < const Duration(seconds: 45)) return; // alt limit
    _busy = true;
    final gen = _gen, want = _place;
    try {
      GeoPoint2 p;
      if (want != null) { p = want; }
      else {
        final r = await LocationService.current();
        if (gen != _gen) return; // bu arada başka yer seçildi
        locStatus = r.status; p = r.point;
      }
      final snap = await _download(p);
      // Bu arada başka yer seçildiyse bu sonuç eski yerin: atılır (finally yeni yer için hemen yeniden ister)
      if (gen != _gen) return;
      if (snap == null) {
        if (switching != null) _switchFailed(offline ? 'internete bağlanılamadı, geçilemedi' : 'hava verisi alınamadı');
        notifyListeners(); return; // önbellek göstergesi: confirmed zaten ekranda
      }
      _lastFetch = DateTime.now();
      final bias = (Store.prefs.get('bias_c', defaultValue: 0.0) as num).toDouble();
      final a = WeatherEngine.analyze(snap, biasCorrection: bias);
      if (switching != null || confirmed == null || confirmed!.fromCache) {
        // Yeni seçilen yer ya da ilk taze veri: eski yerin verisiyle kıyaslanmaz; doğrulanınca hemen gösterilir
        if (Validator.verify(snap, a, integrityOk: _integrity())) {
          confirmed = snap; analysis = a; lab = computeLab(snap, a);
          _shown = want; switching = null;
        } else if (switching != null) {
          _switchFailed('gelen hava verisi tutarsız çıktı, biraz sonra yine dene');
        }
      } else {
        _candidate = snap; _candAnalysis = a; // sonraki nabızda 10 kontrolle onaylanır
      }
      notifyListeners();
    } finally {
      _busy = false;
      // meşgulken yer değişti ya da yenileme istendi: hemen yeniden
      if (_again || gen != _gen) { _again = false; unawaited(refresh(force: true)); }
    }
  }

  /// Ağdan: tahmin + dağlar + en yakın istasyon + (anahtar varsa) Google; istasyon gözlemi uygulanmış.
  /// Bağlantı yoksa ya da tahmin alınamazsa null ([offline] işaretlenir).
  Future<WeatherSnapshot?> _download(GeoPoint2 p) async {
    final fake = debugFetch;
    if (fake != null) {
      offline = false;
      try { return await fake(p); } catch (_) { offline = true; return null; }
    }
    final conn = await Connectivity().checkConnectivity();
    offline = conn.contains(ConnectivityResult.none);
    if (offline) return null;
    final key = 'wx_${p.lat.toStringAsFixed(2)}_${p.lon.toStringAsFixed(2)}';
    WeatherSnapshot? snap;
    try {
      snap = await _om.fetch(p, save: true);
      // Dağ taraması ağır: 30 dk'da bir
      if (_mountains.isEmpty || DateTime.now().difference(_lastMountain) > const Duration(minutes: 30)) {
        try { _mountains = await _radar.scan(p); _lastMountain = DateTime.now(); } catch (_) {}
      }
      MetarObs? m;
      try { m = await _metar.nearest(p); } catch (_) {}
      final pre = snap.copyWith(mountains: _mountains, metar: m);
      // İstasyon gözlemi: ölçülen sıcaklık + şu an gerçekte yağan/görülen (yağış türü, sis, bulut, görüş)
      WeatherSnapshot observe(WeatherSnapshot x) => ObsWeather.apply(ObsCorrection.apply(x, DateTime.now()), DateTime.now());
      final base = observe(pre);
      // Google Weather (anahtar varsa): 6. kaynak. Önce harmanlanır, sonra istasyon gözlemi uygulanır.
      GoogleForecast? g;
      try { g = await GoogleWeather.I.forecast(p).timeout(const Duration(seconds: 15)); } catch (_) {}
      snap = g == null ? base : observe(GoogleBlend.apply(pre, g, DateTime.now())).copyWith(widgetBase: base);
      Store.cache.put(key, jsonEncode({'t': DateTime.now().millisecondsSinceEpoch}));
    } catch (_) { offline = true; }
    return snap;
  }

  /// Gözlem butonu: kullanıcının gerçek gözlemi ile motor kararını kıyasla, sapmayı öğren.
  Future<void> observe(PrecipKind real) async {
    final a = analysis; final s = confirmed;
    if (a == null || s == null) return;
    await Store.selfcheck.add({'t': DateTime.now().millisecondsSinceEpoch, 'pred': a.kind.name, 'real': real.name, 'temp': s.temp, 'wb': s.wetBulb});
    // Basit öğrenme: kar gerçek ama tahmin yağmursa eşiği +0.2°C ısıt; tersiyse -0.2 (sınır ±1.5)
    var bias = (Store.prefs.get('bias_c', defaultValue: 0.0) as num).toDouble();
    final snowReal = real == PrecipKind.snow || real == PrecipKind.lentilSnow || real == PrecipKind.blizzard;
    final snowPred = a.kind == PrecipKind.snow || a.kind == PrecipKind.lentilSnow || a.kind == PrecipKind.blizzard;
    if (snowReal && !snowPred) bias += .2;
    if (!snowReal && snowPred) bias -= .2;
    await Store.put('bias_c', bias.clamp(-1.5, 1.5));
    await (await SharedState.get()).setDouble('sn_bias', bias.clamp(-1.5, 1.5).toDouble());
    await refresh(force: true);
  }

  /// Doğruluk karnesi: son 30 gözlemde isabet oranı (0-100).
  double get accuracy {
    final l = Store.selfcheck.values.toList();
    if (l.isEmpty) return 0;
    final last = l.length > 30 ? l.sublist(l.length - 30) : l;
    final ok = last.where((e) => (e as Map)['pred'] == e['real']).length;
    return ok * 100 / last.length;
  }
}

/// İki nokta aynı yer sayılır mı (~10 km).
bool nearSamePlace(GeoPoint2 a, GeoPoint2 b) => (a.lat - b.lat).abs() < .1 && (a.lon - b.lon).abs() < .1;

import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../astro/tonight.dart';
import '../data/models.dart';
import '../data/place_catalog.dart';
import '../data/ski_resorts.dart';
import '../data/phrases.dart';
import '../engine/compare.dart';
import '../engine/formulas.dart';
import '../engine/garden.dart' show gardenTeaser;
import '../game/badges.dart';
import '../services/audio_service.dart';
import '../services/climate_service.dart';
import '../services/geocode_service.dart';
import '../services/location_service.dart';
import '../services/store.dart';
import '../services/voice_service.dart';
import '../services/weather_repository.dart';
import 'lab_screen.dart';
import 'radar_map.dart';
import 'bento.dart';
import 'air_screen.dart';
import 'best_time_screen.dart';
import 'garden_screen.dart';
import 'climate_screen.dart';
import 'detail_screens.dart';
import 'place_guide.dart';
import 'places_screen.dart';
import 'ski_screen.dart';
import 'plain.dart';
import 'hero_scene.dart';
import 'home_prefs.dart';
import 'theme.dart';
import 'tools_screens.dart';
import 'widgets.dart';
import 'wx_glyph.dart';

class WeatherScreen extends StatelessWidget {
  const WeatherScreen({super.key});

  static String kindName(PrecipKind k) => switch (k) {
        PrecipKind.none => 'Yağış yok', PrecipKind.rain => 'Yağmur', PrecipKind.sleet => 'Karla karışık yağmur',
        PrecipKind.snow => 'Kar', PrecipKind.lentilSnow => 'Mercimek karı', PrecipKind.blizzard => 'Tipi',
      };

  String _summary(WeatherSnapshot s, Analysis a) {
    final seed = DateTime.now().hour + s.temp.round();
    final l = switch (a.kind) {
      PrecipKind.snow => Kanki.normalKar, PrecipKind.lentilSnow => Kanki.mercimekKari, PrecipKind.blizzard => Kanki.tipi,
      PrecipKind.sleet => Kanki.karlaKarisikYagmur, PrecipKind.rain => Kanki.yagmur,
      PrecipKind.none => s.temp >= 35 ? Kanki.asiriSicak
          : s.temp >= 28 ? Kanki.yazSicak
          : s.temp <= -3 ? Kanki.donmaUyari
          : s.cloudCover > 60 ? Kanki.bulutlu
          : s.isDay ? Kanki.acikGunduz : Kanki.acikGece,
    };
    return Kanki.pick(l, seed);
  }

  // Ekran veriyi kendisi dinler: AppShell'de sabit (const) kurulduğu için üstteki yenileme buraya inmez.
  // (Önceden yeni yerin verisi gelince ekran güncellenmiyordu: "yerler arasında geçiş yapmıyor".)
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: WeatherController.I,
        builder: (context, _) {
          final w = WeatherController.I;
          final busy = w.switching != null || w.switchNote != null;
          return Stack(children: [
            Positioned.fill(child: _screen(context, w)),
            Positioned(left: 18, right: 18, top: 10, child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: busy ? _SwitchBanner(key: ValueKey('${w.switching?.name}|${w.switchNote}'), to: w.switching, note: w.switchNote, onClose: w.clearSwitchNote)
                  : const SizedBox.shrink(),
            )),
          ]);
        },
      );

  Widget _screen(BuildContext context, WeatherController w) {
    final s = w.confirmed, a = w.analysis;
    if (s == null || a == null) return _Loading(offline: w.offline, onPick: () => _pickPlace(context));

    final now = DateTime.now();
    final hours = s.hourly.where((h) => h.time.isAfter(now.subtract(const Duration(minutes: 59)))).take(24).toList();
    final today = DateTime(now.year, now.month, now.day);
    final days = s.daily.where((d) => !DateTime(d.date.year, d.date.month, d.date.day).isBefore(today)).take(7).toList();
    final todayPt = days.isNotEmpty ? days.first : null;
    final y = yesterdayLine(s, now);
    final summary = y == null ? _summary(s, a) : '${_summary(s, a)} $y';
    final nowWx = wxFromNow(s, a);

    final sunrise = todayPt?.sunrise, sunset = todayPt?.sunset;
    const gap = SizedBox(height: 14);

    return RefreshIndicator(
      onRefresh: () => w.refresh(force: true),
      child: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 120), children: _staggered([
        // ── Sahne ──
        HeroScene(s: s, a: a, wx: nowWx, today: todayPt, offline: s.fromCache || w.offline, onPlace: () => _pickPlace(context),
            onOpen: () => LiveWindow.open(context, s, a, nowWx, todayPt)),
        gap,
        SpeakerCard(text: summary, onPlay: () { Sfx.tap(); Voice.speak(summary); }),
        if (NowcastBlock.worth(s.nowcast, now)) ...[gap, NowcastBlock(pts: s.nowcast, now: now)],
        if (hours.isNotEmpty) ...[gap, HourlyBlock(hours: hours, google: s.googleUsed, onHour: (h) => showHourSheet(context, h))],
        if (days.isNotEmpty) ...[gap, DailyBlock(days: days, google: s.googleUsed, onDay: (i) => DayDetailScreen.open(context, s, days[i], i))],

        // ── Keşfet: her konu kendi sayfasında (ana ekran alt alta uzamasın) ──
        const SectionLabel('Keşfet'),
        _ExploreGrid(s: s, a: a, now: now),

        // ── Bento: sade ana ekranda günlük bilgiler önde, teknik ölçümler "Tüm ayrıntılar" altında ──
        ..._bento(context, s, a, now, sunrise, sunset),
      ])),
    );
  }

  /// Ölçüm kutuları. Sade görünümde (varsayılan) önde: rüzgâr, UV, gün ışığı, hava kalitesi, kar örtüsü;
  /// geri kalanı "Tüm ayrıntılar" düğmesinin arkasında. Ayarlar'dan kapatılınca eski tam düzen.
  List<Widget> _bento(BuildContext context, WeatherSnapshot s, Analysis a, DateTime now, DateTime? sunrise, DateTime? sunset) {
    const gap = SizedBox(height: 14), gapS = SizedBox(height: 12);
    final m = s.metar;
    final rings = PrecipRingsBlock(a: a, onTap: () => _infoSheet(context, 'Kar, karla karışık, mercimek karı, tipi', _precipHelp));
    final wind = WindBlock(s: s, onTap: () => _push(context, TrendScreen(s: s, windFirst: true)));
    final tipi = a.blizzardProb > 40 ? _Note(Icons.air, Kanki.pick(Kanki.tipiUyari, s.temp.round()), kBlizzard) : null;
    final daylight = sunrise != null && sunset != null ? DaylightBlock(sunrise: sunrise, sunset: sunset, now: now) : null;
    final humidity = HumidityBlock(s: s), uv = UvBlock(uv: s.uv);
    final pressure = PressureBlock(hpa: s.pressure, trend: PressureBlock.trendOf(s.hourly, now), onTap: () => _push(context, TrendScreen(s: s)));
    final moon = MoonBlock(now: now, south: s.place.lat < 0, lat: s.place.lat, lon: s.place.lon, onTap: () => _push(context, MoonDetailScreen(lat: s.place.lat, lon: s.place.lon)));
    final soil = SoilBlock(s: s), freeze = FreezeBlock(freezeM: s.freezingLevelM, elevation: s.place.elevation ?? s.gridElevation);
    final wetBulb = MiniBento(Plain.t('Yaş termometre', 'Kar eşiği sıcaklığı'), s.wetBulb == null ? '–' : deg1(s.wetBulb!), (s.wetBulb ?? 1) <= 0 ? 'Kar için uygun' : 'Kar için sıcak', dot: kSnow);
    final vis = MiniBento('Görüş', s.visibilityM >= 10000 ? '10+ km' : '${(s.visibilityM / 1000).toStringAsFixed(1)} km', s.visibilityM < 1000 ? 'Sis/pus var, dikkat' : 'Açık', dot: kInkSoft);
    final air = Plain.on
        ? MiniBento('Hava temizliği', Plain.dust(s.aqPm10), 'Havadaki toz ve duman', dot: kGood)
        : MiniBento('Hava kalitesi', '${s.aqPm10.round()}', 'PM10 µg/m³ · toz ${s.aqDust.round()}', dot: kGood);
    final storm = Plain.on
        ? MiniBento('Şimşek riski', Plain.stormRisk(s.cape), s.cape > 1000 ? 'Şimşek çakabilir, açıkta kalma' : 'Hava sakin', dot: kWarn)
        : MiniBento('Fırtına enerjisi', '${s.cape.round()}', s.cape > 1000 ? 'CAPE yüksek, gök gürleyebilir' : 'CAPE J/kg · sakin', dot: kWarn);
    final cloud = MiniBento('Bulut', '%${s.cloudCover.round()}', '${Plain.t('Yüksek bulut', 'İnce tül bulut')} %${s.cloudHigh.round()}', dot: kInkSoft);
    final snowCover = MiniBento('Kar örtüsü', s.snowDepthM == null ? '–' : '${(s.snowDepthM! * 100).round()} cm', (s.snowDepthM ?? 0) > .02 ? 'Yerde kar var' : 'Yerde kar yok', dot: kSnow);
    final metar = m == null ? null : Bento(padding: const EdgeInsets.all(14), child: Row(children: [
      const IconBadge(Icons.flight_land_rounded, size: 40), const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(Plain.t('Havalimanı ölçümü · ${m.icao}', 'Havalimanı termometresi'), style: T.body.copyWith(fontWeight: FontWeight.w700)),
        Text(Plain.t('${m.distanceKm.round()} km uzakta, canlı METAR doğrulaması', '${m.distanceKm.round()} km uzaktaki gerçek ölçümle karşılaştırıldı'), style: T.small.copyWith(fontSize: 12)),
      ])),
      Text(m.tempC == null ? '–' : deg(m.tempC!), style: T.num),
    ]));

    if (HomePrefs.simple) {
      return [
        gap,
        BentoRow(height: 184, left: wind, right: uv),
        if (tipi != null) ...[gapS, tipi],
        if (daylight != null) ...[gap, daylight],
        gap,
        BentoRow(height: 120, left: air, right: snowCover),
        gap,
        MoreDetails(children: [
          gap,
          BentoRow(height: 184, left: rings, right: humidity),
          gap,
          BentoRow(height: 200, left: pressure, right: moon),
          gap,
          BentoRow(height: 244, left: soil, right: freeze),
          gap,
          BentoRow(height: 120, left: wetBulb, right: vis),
          gapS,
          BentoRow(height: 120, left: storm, right: cloud),
          if (metar != null) ...[gapS, metar],
        ]),
      ];
    }
    return [
      gap,
      BentoRow(height: 184, left: rings, right: wind),
      if (tipi != null) ...[gapS, tipi],
      if (daylight != null) ...[gap, daylight],
      gap,
      BentoRow(height: 170, left: humidity, right: uv),
      gap,
      BentoRow(height: 200, left: pressure, right: moon),
      gap,
      BentoRow(height: 244, left: soil, right: freeze),
      gap,
      BentoRow(height: 120, left: wetBulb, right: vis),
      gapS,
      BentoRow(height: 120, left: air, right: storm),
      gapS,
      BentoRow(height: 120, left: cloud, right: snowCover),
      if (metar != null) ...[gapS, metar],
    ];
  }

  /// İlk ekrana sığan bloklar sırayla, yumuşakça belirir (aralıklar ve başlıklar hariç).
  static List<Widget> _staggered(List<Widget> items) {
    var k = 0;
    return [for (final w in items) (w is SizedBox || w is SectionLabel) ? w : Reveal(index: k++, child: w)];
  }

  static const _precipHelp = 'Kar: sıcaklık ve yaş termometre donma altındayken. Karla karışık: 0–2,5 °C bandı. Mercimek karı: kar tanesi yerine küçük beyaz boncuklar; kararsız, konvektif havada olur. Tipi: güçlü rüzgâr karı savurur; bulunduğun yerde yağış olmasa bile dağdaki kar savrulup gelebilir.';

  static Future<void> _infoSheet(BuildContext context, String title, String body) {
    Sfx.tap();
    return showModalBottomSheet(context: context, builder: (_) => Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 28), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: T.h2), const SizedBox(height: 10), Text(body, style: T.body), const SizedBox(height: 16),
      FilledButton.icon(onPressed: () => Voice.speak(body), icon: const Icon(Icons.volume_up_rounded), label: const Text('Sesli oku')),
    ])));
  }

  static void _push(BuildContext context, Widget page) {
    Sfx.tap();
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  static Future<void> pickPlace(BuildContext context, {bool add = false}) => _pickPlace(context, add: add);
  static Future<void> _pickPlace(BuildContext context, {bool add = false}) =>
      showModalBottomSheet(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _PlaceSheet(add: add));
}

// ── Keşfet menüsü ──────────────────────────────────────────────────────────
/// Ana ekranın menüsü: her kutu canlı bir bilgi gösterir ve kendi sayfasını açar.
class _ExploreGrid extends StatelessWidget {
  final WeatherSnapshot s; final Analysis a; final DateTime now;
  const _ExploreGrid({required this.s, required this.a, required this.now});

  @override
  Widget build(BuildContext context) {
    final w = WeatherController.I;
    final moon = moonPhase(now);
    final planets = planetsTonight(s.place.lat, s.place.lon, now);
    final trend = PressureBlock.trendOf(s.hourly, now);
    // İklim normallerini sessizce önceden indir (bir kez; sonra hep önbellekte)
    if (ClimateService.cached(s.place) == null) ClimateService.load(s.place).catchError((_) => null);
    final tiles = <(IconData, String, String, Color, Color, Widget)>[
      (Icons.nightlight_round, 'Gök & Ay', '${moon.name} · ${planets.isEmpty ? 'gezegen yok' : '${planets.length} gezegen'}', kBentoNight, const Color(0xFFF4ECCF), SkyMoonPage(s: s, a: a)),
      (Icons.bookmarks_rounded, 'Yerlerim', '${LocationService.places().length} kayıtlı yer · yan yana', const Color(0xFFE6EEFF), const Color(0xFF4F6BED),
          PlacesScreen(onAdd: () => WeatherScreen.pickPlace(context, add: true))),
      (Icons.schedule_rounded, 'En iyi zaman', bestTimeTeaser(s, now), kBentoMint, kGood, BestTimeScreen(s: s)),
      // Mevsime göre: kışın kayak, baharda ve yazın bahçe önde
      ...() {
        final garden = (Icons.local_florist_rounded, 'Bahçe & tarla', gardenTeaser(s, now), const Color(0xFFEAF5E1), const Color(0xFF5A9A2E), GardenScreen(s: s) as Widget);
        final near = skiResorts.isEmpty ? null : skiResorts.reduce((x, y) =>
            PlaceCatalog.km(s.place.lat, s.place.lon, x.lat, x.lon) <= PlaceCatalog.km(s.place.lat, s.place.lon, y.lat, y.lon) ? x : y);
        final ski = (Icons.downhill_skiing_rounded, 'Kayak merkezleri', near == null ? 'Türkiye geneli' : '${skiResorts.length} merkez · en yakını ${near.name}',
            const Color(0xFFE4EEFB), const Color(0xFF3B7DDD), SkiScreen(here: s.place) as Widget);
        return now.month >= 11 || now.month <= 3 ? [ski, garden] : [garden, ski];
      }(),
      (Icons.thermostat_auto_rounded, 'İklim', climateTeaser(s, now) ?? '30 yıllık normaller', const Color(0xFFFFF4E0), kWarn, ClimateScreen(s: s)),
      (Icons.air_rounded, 'Hava kalitesi', 'Toz-duman: ${Plain.dust(s.aqPm10).toLowerCase()} · 3 gün', const Color(0xFFE8F6EE), const Color(0xFF2E9E6A), AirScreen(s: s)),
      (Icons.show_chart_rounded, 'Grafikler', 'Basınç ${trend ?? 'sabit'} · 72 saat', kBentoBlue, kAccent, TrendScreen(s: s)),
      (Icons.landscape_rounded, 'Pro analiz', 'Dağ desteği +%${a.mountainBonusPct.round()}', const Color(0xFFEFEAFE), kPro, ProPage(s: s, a: a)),
      (Icons.radar_rounded, 'Radar & uydu', 'Canlı yağış haritası', const Color(0xFFE3F4F4), const Color(0xFF1E9C9C), const RadarPage()),
      (Icons.flash_on_rounded, 'Gözlem & şimşek', 'Karne %${w.accuracy.round()} · beni eğit', kBentoPeach, kWarn, const ObservePage()),
      (Icons.handyman_outlined, 'Araçlar', 'Lab, mikser, SOS…', kBentoSand, const Color(0xFF8D6E63), const ToolsPage()),
    ];
    Widget tile((IconData, String, String, Color, Color, Widget) t) {
      final (icon, title, sub, bg, fg, page) = t;
      final night = bg == kBentoNight;
      return Bento(
        color: bg, padding: const EdgeInsets.all(14),
        onTap: () { Sfx.tap(); _ExploreUse.used(title); Navigator.push(context, MaterialPageRoute(builder: (_) => page)); },
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 38, height: 38, decoration: BoxDecoration(color: night ? const Color(0x22FFFFFF) : Colors.white.withValues(alpha: .85), shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: fg)),
            const Spacer(),
            Icon(Icons.chevron_right_rounded, size: 20, color: night ? const Color(0xFF9DA9CF) : kInkFaint),
          ]),
          const Spacer(),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: T.body.copyWith(fontWeight: FontWeight.w800, fontSize: 15.5, color: night ? const Color(0xFFF4ECCF) : kInk)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: T.small.copyWith(fontSize: 12, color: night ? const Color(0xFF9DA9CF) : kInkSoft)),
        ]),
      );
    }
    // Sık açılan kutular öne gelir (toplam 5 açılıştan sonra; eşitlikte varsayılan sıra korunur)
    final order = [for (var i = 0; i < tiles.length; i++) i];
    final uses = [for (final t in tiles) _ExploreUse.uses(t.$2)];
    if (uses.fold<int>(0, (a, b) => a + b) >= 5) order.sort((x, y) => uses[y] != uses[x] ? uses[y].compareTo(uses[x]) : x.compareTo(y));
    return _ExplorePager(tiles: [for (final i in order) tile(tiles[i])]);
  }
}

/// Keşfet kutularının açılma sayısı (yalnızca bu cihazda, sıralama için).
class _ExploreUse {
  static int uses(String title) { try { return (Store.prefs.get('xp_$title', defaultValue: 0) as num).toInt(); } catch (_) { return 0; } }
  static void used(String title) { try { Store.put('xp_$title', uses(title) + 1); } catch (_) {} }
}

/// Keşfet: 2×2 kutuluk sayfalar yana kaydırılır (ana ekranda yalnızca iki satır yer kaplar).
class _ExplorePager extends StatefulWidget {
  final List<Widget> tiles;
  const _ExplorePager({required this.tiles});
  @override
  State<_ExplorePager> createState() => _ExplorePagerState();
}

class _ExplorePagerState extends State<_ExplorePager> {
  final _pc = PageController();
  int _page = 0;
  @override
  void dispose() { _pc.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final pages = <List<Widget>>[for (var i = 0; i < widget.tiles.length; i += 4) widget.tiles.sublist(i, min(i + 4, widget.tiles.length))];
    return LayoutBuilder(builder: (_, c) {
      const gap = 12.0;
      final tw = (c.maxWidth - gap) / 2;
      final th = max(tw / 1.42, 112 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.25));
      return Column(children: [
        SizedBox(
          height: th * 2 + gap + 14, // alt pay: kutu gölgeleri kırpılmasın
          child: PageView.builder(
            controller: _pc, itemCount: pages.length, padEnds: false,
            onPageChanged: (i) { HapticFeedback.selectionClick(); setState(() => _page = i); },
            itemBuilder: (_, p) => Padding(
              padding: EdgeInsets.only(right: p == pages.length - 1 ? 0 : 2, bottom: 14),
              child: Column(children: [
                for (var r = 0; r < 2; r++) ...[
                  if (r > 0) const SizedBox(height: gap),
                  SizedBox(height: th, child: Row(children: [
                    for (var k = 0; k < 2; k++) ...[
                      if (k > 0) const SizedBox(width: gap),
                      Expanded(child: r * 2 + k < pages[p].length ? pages[p][r * 2 + k] : const SizedBox()),
                    ],
                  ])),
                ],
              ]),
            ),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < pages.length; i++)
            GestureDetector(
              onTap: () => _pc.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic),
              child: AnimatedContainer(duration: const Duration(milliseconds: 220), margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 20 : 7, height: 7,
                  decoration: BoxDecoration(color: i == _page ? kAccent : kLine, borderRadius: BorderRadius.circular(4))),
            ),
        ]),
      ]);
    });
  }
}

Widget _page(String title, List<Widget> children) => Scaffold(
      backgroundColor: kIce,
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 40), children: children),
    );

/// Gök & Ay: bugünün Ay saatleri, bu gece görünen gezegenler, fotoğrafçı saatleri, yıldız netliği.
class SkyMoonPage extends StatelessWidget {
  final WeatherSnapshot s; final Analysis a;
  const SkyMoonPage({super.key, required this.s, required this.a});
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const gap = SizedBox(height: 14);
    return _page('Gök & Ay', [
      TonightSkyBlock(lat: s.place.lat, lon: s.place.lon, now: now, cloud: s.cloudCover),
      gap,
      Bento(color: kBentoNight, child: Row(children: [
        SizedBox(width: 64, height: 64, child: CustomPaint(painter: _RingPainter(s.cloudCover > 75 ? 0 : a.starClarity / 100, const Color(0xFFB7C2F2)),
            child: Center(child: Icon(Icons.auto_awesome, color: s.cloudCover > 75 ? const Color(0xFF6B76A0) : const Color(0xFFF4ECCF))))),
        const SizedBox(width: 16),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const BlockHead('Gece gökyüzü', dot: Color(0xFFF4ECCF), labelColor: Color(0xFF9DA9CF)),
          const SizedBox(height: 6),
          Text(s.cloudCover > 75 ? 'Yıldız görünümü %0' : 'Yıldız netliği %${a.starClarity.round()}', style: T.h2.copyWith(color: const Color(0xFFF4ECCF))),
          const SizedBox(height: 4),
          Text(s.cloudCover > 75 ? 'Gökyüzü kapalı, bugün yıldız yok kanki.' : Kanki.yildizAcik(a.starClarity), style: T.small.copyWith(color: const Color(0xFF9DA9CF))),
        ])),
      ])),
      gap,
      MoonTimesBlock(lat: s.place.lat, lon: s.place.lon, day: today),
      gap,
      SkyCalendarBlock(lat: s.place.lat, lon: s.place.lon, now: now),
      gap,
      PhotoHoursBlock(lat: s.place.lat, lon: s.place.lon, day: today),
      gap,
      Bento(onTap: () { Sfx.tap(); Navigator.push(context, MaterialPageRoute(builder: (_) => MoonDetailScreen(lat: s.place.lat, lon: s.place.lon))); },
          padding: const EdgeInsets.all(16), child: Row(children: [
            const Icon(Icons.calendar_month_rounded, color: kBlizzard), const SizedBox(width: 12),
            Expanded(child: Text('Ay evreleri ve 7 günlük Ay saatleri', style: T.body.copyWith(fontWeight: FontWeight.w700))),
            const Icon(Icons.chevron_right_rounded, color: kInkFaint),
          ])),
    ]);
  }
}

/// Pro analiz: çevre dağlar ve sis, hava modelleri, atmosfer kesiti.
class ProPage extends StatelessWidget {
  final WeatherSnapshot s; final Analysis a;
  const ProPage({super.key, required this.s, required this.a});
  @override
  Widget build(BuildContext context) => _page('Pro analiz', [
        ProGate(title: 'Çevre dağlar, sis radarı ve yerel gerçeklik', child: _ProAnalysis(s: s, a: a)),
        const SizedBox(height: 12),
        ProGate(title: Plain.t('Süper bilgisayarlar & 50+ senaryo', 'Dünyanın hava modelleri ne diyor'), child: _Models(s: s, a: a)),
        const SizedBox(height: 12),
        ProGate(title: Plain.t('Atmosfer kesiti (1000–300 hPa)', 'Gökyüzünde yukarı çıktıkça sıcaklık'), child: Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(Plain.t('Atmosfer kesiti', 'Yukarıdaki hava'), style: T.h2), const SizedBox(height: 4),
          Text(Plain.t('Yükseldikçe sıcaklık. Mavi çizgi 0 °C.', 'Yere yakından 9 km yukarıya sıcaklık. Mavi çizginin solu donuyor demek.'), style: T.small), const SizedBox(height: 12),
          SizedBox(height: 180, child: CustomPaint(painter: _ProfilePainter(s), size: Size.infinite)),
        ]))),
      ]);
}

class RadarPage extends StatelessWidget {
  const RadarPage({super.key});
  @override
  Widget build(BuildContext context) => _page('Radar & uydu', const [RadarMapCard()]);
}

/// Gözlem (tahmini eğit) ve şimşek ölçer.
class ObservePage extends StatelessWidget {
  const ObservePage({super.key});
  @override
  Widget build(BuildContext context) {
    final w = WeatherController.I;
    return _page('Gözlem & şimşek', [
      SectionLabel('Gözlem — beni eğit', trailing: Pill('Karne %${w.accuracy.round()}', color: kGood, icon: Icons.verified_outlined)),
      Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Dışarıda gerçekte ne var? Dokun, tahminlerimi düzelteyim.', style: T.small),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in const [('Mercimek karı', PrecipKind.lentilSnow, Wx.lentil), ('Kar başladı', PrecipKind.snow, Wx.snow), ('Tipi var', PrecipKind.blizzard, Wx.blizzard), ('Kar tuttu', PrecipKind.snow, Wx.snow)])
            ActionChip(avatar: WxGlyph(e.$3, size: 22), label: Text(e.$1), onPressed: () {
              Sfx.tap(); w.observe(e.$2);
              if (e.$2 == PrecipKind.lentilSnow) Badges.award('first_lentil');
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Teşekkürler kanki, tahminimi buna göre ayarladım.')));
            }),
        ]),
      ])),
      const SectionLabel('Şimşek'),
      const LightningMeter(),
    ]);
  }
}

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});
  @override
  Widget build(BuildContext context) => _page('Araçlar', [
        LayoutBuilder(builder: (context, c) {
          // Dar ekranda ve büyük yazıda kutular uzar (içerik taşmasın)
          final w = (c.maxWidth - 12) / 2;
          final h = max(w / 1.25, 114 * MediaQuery.textScalerOf(context).scale(1));
          return GridView.count(
            padding: EdgeInsets.zero, crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: w / h,
            children: [
              _ToolTile(Icons.science_outlined, 'Yaşam Laboratuvarı', '30 hesaplayıcı', kGood, const LabScreen()),
              _ToolTile(Icons.bedtime_outlined, 'Uyku Mikseri', 'Gerçek doğa sesleri', const Color(0xFF5B5BD6), const SleepMixerScreen()),
              _ToolTile(Icons.flashlight_on_outlined, 'SOS Feneri', 'Işıkla yardım çağrısı', kDanger, const SosScreen()),
              _ToolTile(Icons.inventory_2_outlined, 'Zaman Kapsülü', 'Bugünü sakla', kWarn, const TimeCapsuleScreen()),
            ],
          );
        }),
        const SizedBox(height: 12),
        SizedBox(height: 92, child: _ToolTile(Icons.videocam_outlined, 'Hava Kanalı', 'Kendi yayınını yap', kPro, const BroadcastScreen(), wide: true)),
      ]);
}

// ── Halka göstergeler ──────────────────────────────────────────────────────
class _RingPainter extends CustomPainter {
  final double v; final Color color;
  _RingPainter(this.v, this.color);
  @override
  void paint(Canvas c, Size s) {
    final r = Rect.fromLTWH(4, 4, s.width - 8, s.height - 8);
    c.drawArc(r, 0, 2 * pi, false, Paint()..color = color.withValues(alpha: .13)..style = PaintingStyle.stroke..strokeWidth = 7);
    if (v > 0) c.drawArc(r, -pi / 2, 2 * pi * v.clamp(0.0, 1.0), false, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round);
  }
  @override
  bool shouldRepaint(covariant _RingPainter o) => o.v != v || o.color != color;
}

// ── Pro bölümleri ──────────────────────────────────────────────────────────
class _ProAnalysis extends StatelessWidget {
  final WeatherSnapshot s; final Analysis a;
  const _ProAnalysis({required this.s, required this.a});
  @override
  Widget build(BuildContext context) => Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconBadge(Icons.landscape_rounded, color: kBlizzard),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('+Dağ Desteği: +%${a.mountainBonusPct.round()}', style: T.h2.copyWith(color: kBlizzard)),
            Text(Kanki.dagDestegi(a.mountainBonusPct), style: T.small),
          ])),
        ]),
        const SizedBox(height: 12),
        for (final m in s.mountains) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [
          const Icon(Icons.filter_hdr_rounded, size: 18, color: kInkSoft), const SizedBox(width: 8),
          Expanded(child: Text('${m.elevation.round()} m · ${m.distanceKm.round()} km ${windDirName(m.bearingDeg)}', style: T.body.copyWith(fontSize: 14))),
          if (m.snowDepthM != null) Pill('${(m.snowDepthM! * 100).round()} cm kar', color: kSnow),
          if (m.tempC != null) Padding(padding: const EdgeInsets.only(left: 6), child: Text('${m.tempC!.round()}°', style: T.body.copyWith(fontWeight: FontWeight.w700))),
        ])),
        const Divider(),
        Row(children: [
          Expanded(child: _MiniStat('Sis ihtimali', '%${a.fogProb.round()}')),
          Expanded(child: _MiniStat('Sis yoğunluğu', '%${a.fogDensity.round()}')),
          Expanded(child: _MiniStat(Plain.t('Yerel sapma', 'Bölgene göre düzeltme'), '${a.localityNote >= 0 ? '+' : ''}${a.localityNote.toStringAsFixed(1)}°')),
        ]),
        const SizedBox(height: 10),
        _Note(Icons.cloud_queue, Kanki.sisKademeli(a.fogDensity, s.temp.round()), kInkSoft),
        const SizedBox(height: 8),
        _Note(Icons.scatter_plot_outlined, 'Her yere yağmaz: ${a.unevenSnowText}', kSnow),
      ]));
}

class _Models extends StatelessWidget {
  final WeatherSnapshot s; final Analysis a;
  const _Models({required this.s, required this.a});
  @override
  Widget build(BuildContext context) => Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconBadge(Icons.memory_rounded, color: kPro),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Plain.t('${s.ensembleMembers} senaryo', '${s.ensembleMembers} olası gidişat'), style: T.h2),
            Text('Kar %${s.ensembleSnowProb.round()} · Yağmur %${s.ensembleRainProb.round()}', style: T.small),
          ])),
          Pill('Güven %${a.confidence.round()}', color: kGood),
        ]),
        const SizedBox(height: 10),
        if (s.blendModels >= 2) Text('Sıcaklık ${s.blendModels} hava modelinin${s.googleUsed ? ' ve Google tahmininin' : ''} ağırlıklı ortalamasıdır.', style: T.small),
        if (s.googleUsed) Text('Source: Includes weather data from Google', style: T.small),
        if (s.obsCorrection != null && s.obsStation != null)
          Text(s.obsCorrection!.abs() < .3
              ? 'Anlık sıcaklık ${s.obsStation} istasyonunun ölçümüyle uyumlu.'
              : 'Anlık sıcaklık ${s.obsStation} istasyonunun gerçek ölçümüyle düzeltildi (${s.obsCorrection! > 0 ? '+' : '−'}${s.obsCorrection!.abs().toStringAsFixed(1)}°).',
              style: T.small),
        if (s.obsWx != null && s.obsWx!.summary.isNotEmpty && s.metar != null)
          Text('${s.metar!.icao} istasyonunda şu an: ${s.obsWx!.summary}. Şimdiki durum bu gözleme göre.', style: T.small),
        const SizedBox(height: 6),
        for (final e in s.modelTemp24h.entries) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
          SizedBox(width: Plain.on ? 92 : 64, child: Text(Plain.on ? _modelHome(e.key) : _modelShort(e.key), style: T.label.copyWith(color: kInk))),
          Expanded(child: Text('${e.value.toStringAsFixed(1)}° ortalama', style: T.body.copyWith(fontSize: 14))),
          Text('${(s.modelPrecip24h[e.key] ?? 0).toStringAsFixed(1)} mm', style: T.body.copyWith(fontSize: 14, color: kSnow, fontWeight: FontWeight.w700)),
        ])),
      ]));
}

/// Hava modelinin hangi ülkenin merkezinden geldiği (anlaşılır dil).
String _modelHome(String k) => switch (_modelShort(k)) {
      'ECMWF' => 'AVRUPA', 'GFS' => 'ABD', 'ICON' => 'ALMANYA', 'GEM' => 'KANADA', 'UKMO' => 'İNGİLTERE', 'MÉTÉO-FRANCE' => 'FRANSA',
      'GOOGLE' => 'GOOGLE', final x => x,
    };

/// "ecmwf_ifs025" → "ECMWF".
String _modelShort(String k) => switch (k.split('_').first) { 'meteofrance' => 'MÉTÉO-FRANCE', final x => x.toUpperCase() };

class _MiniStat extends StatelessWidget {
  final String l, v;
  const _MiniStat(this.l, this.v);
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v, style: T.num.copyWith(fontSize: 19)), Text(l, style: T.small.copyWith(fontSize: 12)),
      ]);
}

class _Note extends StatelessWidget {
  final IconData icon; final String text; final Color color;
  const _Note(this.icon, this.text, this.color);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color), const SizedBox(width: 10),
          Expanded(child: Text(text, style: T.small.copyWith(color: kInk))),
        ]),
      );
}

class _ToolTile extends StatelessWidget {
  final IconData icon; final String title, sub; final Color color; final Widget page; final bool wide;
  const _ToolTile(this.icon, this.title, this.sub, this.color, this.page, {this.wide = false});
  @override
  Widget build(BuildContext context) => Glass(
        padding: const EdgeInsets.all(14), radius: 22,
        onTap: () { Sfx.tap(); Navigator.push(context, MaterialPageRoute(builder: (_) => page)); },
        child: wide
            ? Row(children: [
                IconBadge(icon, color: color, size: 42), const SizedBox(width: 14),
                Expanded(child: _texts()),
                const Icon(Icons.chevron_right_rounded, color: kInkFaint),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconBadge(icon, color: color, size: 42),
                _texts(),
              ]),
      );

  Widget _texts() => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(title, style: T.body.copyWith(fontWeight: FontWeight.w700, fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(sub, style: T.small.copyWith(fontSize: 12.5), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]);
}

/// Yer geçişi: "Göksun yükleniyor…"; geçilemediyse kısa açıklama (kapatılabilir).
class _SwitchBanner extends StatelessWidget {
  final GeoPoint2? to; final String? note; final VoidCallback onClose;
  const _SwitchBanner({super.key, this.to, this.note, required this.onClose});
  @override
  Widget build(BuildContext context) {
    final t = to;
    final text = t == null ? note ?? '' : t.name == 'Konumum' || t.name.isEmpty ? 'Konumuna dönülüyor…' : '${t.name} yükleniyor…';
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
          boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 18, offset: Offset(0, 6))]),
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, t == null ? 4 : 11, t == null ? 2 : 14, t == null ? 4 : 11),
        child: Row(children: [
          if (t != null)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: kAccent))
          else
            const Icon(Icons.info_outline_rounded, size: 20, color: kWarn),
          const SizedBox(width: 12),
          Expanded(child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: kInk, fontWeight: FontWeight.w600))),
          if (t == null) IconButton(icon: const Icon(Icons.close_rounded, size: 20, color: kInkSoft), tooltip: 'Kapat', onPressed: onClose),
        ]),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  final bool offline; final VoidCallback onPick;
  const _Loading({required this.offline, required this.onPick});
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const WxGlyph(Wx.partly, size: 120),
        const SizedBox(height: 16),
        Text(offline ? Kanki.offlineNotu : 'Gökyüzüne bakıyorum kanki…', textAlign: TextAlign.center, style: T.h2),
        const SizedBox(height: 8),
        const Text('Konumun alınıp hava verisi doğrulanıyor.', textAlign: TextAlign.center, style: T.small),
        const SizedBox(height: 20),
        OutlinedButton.icon(onPressed: onPick, icon: const Icon(Icons.search), label: const Text('Elle konum seç')),
      ])));
}

// ── Konum seçici ───────────────────────────────────────────────────────────
class _PlaceSheet extends StatefulWidget {
  /// true: Yerlerim'den açıldı — sonuca dokununca kaydedilir.
  final bool add;
  const _PlaceSheet({this.add = false});
  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  final _q = TextEditingController();
  List<GeoPoint2> _res = [];
  /// Yer rehberinden (internetsiz) anında bulunanlar: kayak merkezleri, Kahramanmaraş'ın her yeri.
  List<CatalogPlace> _local = [];
  bool _busy = false, _offline = false, _searched = false;
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    PlaceCatalog.load().then((_) { if (mounted && _q.text.trim().length >= 2) setState(() => _local = _findLocal(_q.text)); });
  }

  @override
  void dispose() { _debounce?.cancel(); _q.dispose(); super.dispose(); }

  List<CatalogPlace> _findLocal(String v) => PlaceCatalog.search(v, near: WeatherController.I.confirmed?.place);

  /// Yazarken arar: rehberdekiler hemen, internet sonuçları kısa beklemeyle; en son yazılanın sonucu gösterilir.
  void _onChanged(String v) {
    _debounce?.cancel();
    if (v.trim().length < 2) { setState(() { _res = []; _local = []; _searched = false; _offline = false; _busy = false; }); return; }
    setState(() => _local = _findLocal(v));
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(v));
  }

  /// Rehber ekranı (Kahramanmaraş ya da kayak merkezleri). Yer eklerken kaydedilince bu pencere de kapanır.
  Future<void> _guide({required bool ski}) async {
    Sfx.tap();
    final done = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) =>
        PlaceGuideScreen(ski: ski, add: widget.add, here: WeatherController.I.confirmed?.place)));
    if (done == true && mounted) Navigator.pop(context);
  }

  Future<void> _search(String v) async {
    final my = ++_seq;
    setState(() { _busy = true; _offline = false; });
    try {
      final r = await GeocodeService().search(v, near: WeatherController.I.confirmed?.place);
      if (my != _seq || !mounted) return;
      setState(() { _res = r; _searched = true; });
    } on GeocodeOffline {
      if (my == _seq && mounted) setState(() { _res = []; _offline = true; _searched = true; });
    } catch (_) {
      if (my == _seq && mounted) setState(() { _res = []; _offline = true; _searched = true; });
    } finally {
      if (my == _seq && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(GeoPoint2 p) async {
    await LocationService.savePlace(p);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${p.name.split(',').first} kaydedildi kanki.')));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final saved = LocationService.places();
    final mq = MediaQuery.of(context);
    final note = _busy ? null : _offline && _local.isNotEmpty ? 'İnternet yok: yalnızca rehberdeki yerler gösteriliyor.'
        : _offline ? 'İnternete bağlanılamadı. Bağlantını kontrol edip tekrar dene.'
        : _searched && _res.isEmpty && _local.isEmpty ? '"${_q.text.trim()}" bulunamadı. İl ya da ilçe adını dene.' : null;
    // internetten gelenlerden rehberdekilerle aynı yer olanlar (1,5 km içinde) gösterilmez
    final online = [for (final p in _res) if (!_local.any((l) => PlaceCatalog.km(l.lat, l.lon, p.lat, p.lon) < 1.5)) p];
    final typing = _q.text.trim().length >= 2;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, mq.viewInsets.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.add ? 'Yer ekle' : 'Konum', style: T.h1),
        if (widget.add) ...[const SizedBox(height: 4), const Text('Bul ve dokun: Yerlerim\'e eklenir.', style: T.small)],
        const SizedBox(height: 14),
        TextField(
          controller: _q, textInputAction: TextInputAction.search, autofocus: widget.add,
          decoration: InputDecoration(
            hintText: 'Şehir, mahalle, köy, dağ, kayak merkezi ara…', prefixIcon: const Icon(Icons.search),
            filled: true, fillColor: kIce, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            suffixIcon: _busy ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                : _q.text.isNotEmpty ? IconButton(icon: const Icon(Icons.close_rounded), onPressed: () { _q.clear(); _onChanged(''); }) : null,
          ),
          onChanged: _onChanged,
          onSubmitted: (v) { _debounce?.cancel(); if (v.trim().length >= 2) _search(v); },
        ),
        const SizedBox(height: 8),
        if (note != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
          Icon(_offline ? Icons.wifi_off_rounded : Icons.search_off_rounded, size: 20, color: _offline ? kWarn : kInkSoft),
          const SizedBox(width: 10),
          Expanded(child: Text(note, style: T.small)),
        ])),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: mq.size.height * .5),
          child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
            for (final c in _local) ListTile(contentPadding: EdgeInsets.zero,
                leading: () { final (ic, col) = placeIcon(c.kind); return IconBadge(ic, color: col, size: 38); }(),
                title: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(c.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(fontSize: 12)),
                trailing: widget.add ? null : IconButton(icon: const Icon(Icons.bookmark_add_outlined, color: kAccent), tooltip: 'Kaydet (Evim, Anneannem…)', onPressed: () => _save(c.point)),
                onTap: () async {
                  if (widget.add) { await _save(c.point); if (context.mounted) Navigator.pop(context); return; }
                  WeatherController.I.setPlace(c.point); Navigator.pop(context);
                }),
            if (!typing) ...[
              _GuideLink(icon: Icons.location_city_rounded, color: const Color(0xFF5A9A2E), title: 'Kahramanmaraş rehberi',
                  sub: 'Mahalle ve köyler, dağlar, yaylalar, göller', onTap: () => _guide(ski: false)),
              _GuideLink(icon: Icons.downhill_skiing_rounded, color: kSnow, title: 'Kayak merkezleri',
                  sub: 'Türkiye\'nin ${skiResorts.length} merkezi, illere göre', onTap: () => _guide(ski: true)),
            ],
            for (final p in online) ListTile(contentPadding: EdgeInsets.zero,
                leading: IconBadge(widget.add ? Icons.add_location_alt_outlined : Icons.place_outlined, color: widget.add ? kAccent : kInkSoft, size: 38),
                title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: p.elevation == null ? null : Text('${p.elevation!.round()} m', style: T.small.copyWith(fontSize: 12)),
                trailing: widget.add ? null : IconButton(icon: const Icon(Icons.bookmark_add_outlined, color: kAccent), tooltip: 'Kaydet (Evim, Anneannem…)', onPressed: () => _save(p)),
                onTap: () async {
                  if (widget.add) { await _save(p); if (context.mounted) Navigator.pop(context); return; }
                  WeatherController.I.setPlace(p); Navigator.pop(context);
                }),
            if (!widget.add) ...[
              ListTile(contentPadding: EdgeInsets.zero, leading: const IconBadge(Icons.my_location_rounded, size: 38), title: const Text('Konumumu kullan (GPS)', style: TextStyle(fontWeight: FontWeight.w600)),
                  onTap: () { WeatherController.I.useGps(); Navigator.pop(context); }),
              for (final p in saved) ListTile(contentPadding: EdgeInsets.zero, leading: const IconBadge(Icons.bookmark_rounded, color: kWarn, size: 38), title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline, color: kInkSoft), onPressed: () async { await LocationService.deletePlace(p.name); setState(() {}); }),
                  onTap: () { WeatherController.I.setPlace(p); Navigator.pop(context); }),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Konum penceresinde rehber kısayolu.
class _GuideLink extends StatelessWidget {
  final IconData icon; final Color color; final String title, sub; final VoidCallback onTap;
  const _GuideLink({required this.icon, required this.color, required this.title, required this.sub, required this.onTap});
  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero, onTap: onTap,
        leading: IconBadge(icon, color: color, size: 38),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(fontSize: 12)),
        trailing: const Icon(Icons.chevron_right_rounded, color: kInkFaint),
      );
}

// ── Çizimler ───────────────────────────────────────────────────────────────
class _ProfilePainter extends CustomPainter {
  final WeatherSnapshot s; _ProfilePainter(this.s);
  @override
  void paint(Canvas c, Size size) {
    final lv = s.pressureLevels.keys.toList()..sort((a, b) => b.compareTo(a));
    if (lv.length < 2) return;
    final temps = lv.map((l) => s.pressureLevels[l]!['temp'] ?? 0).toList();
    final tMin = temps.reduce(min) - 3, tMax = max(temps.reduce(max) + 3, 2.0);
    const left = 58.0;
    final w = size.width - left - 8;
    double x(double t) => left + w * (t - tMin) / (tMax - tMin);
    double y(int i) => size.height - 8 - (size.height - 16) * i / (lv.length - 1);
    final grid = Paint()..color = kLine..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i < lv.length; i++) {
      c.drawLine(Offset(left, y(i)), Offset(size.width - 8, y(i)), grid);
      tp.text = TextSpan(text: Plain.level(lv[i], s.pressureLevels[lv[i]]?['geopotential']), style: const TextStyle(fontFamily: 'Inter', fontSize: 10.5, color: kInkSoft, fontWeight: FontWeight.w600)); tp.layout();
      tp.paint(c, Offset(0, y(i) - tp.height / 2));
    }
    final zx = x(0);
    if (zx > left && zx < size.width) {
      c.drawLine(Offset(zx, 0), Offset(zx, size.height), Paint()..color = kSnow..strokeWidth = 1.5);
    }
    final path = Path();
    for (var i = 0; i < lv.length; i++) { i == 0 ? path.moveTo(x(temps[i]), y(i)) : path.lineTo(x(temps[i]), y(i)); }
    c.drawPath(path, Paint()..color = kHeat..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
    for (var i = 0; i < lv.length; i++) {
      final o = Offset(x(temps[i]), y(i));
      c.drawCircle(o, 4.5, Paint()..color = Colors.white); c.drawCircle(o, 4.5, Paint()..color = kHeat..style = PaintingStyle.stroke..strokeWidth = 2.5);
      tp.text = TextSpan(text: '${temps[i].round()}°', style: const TextStyle(fontFamily: 'Inter', fontSize: 11, color: kInk, fontWeight: FontWeight.w700)); tp.layout();
      tp.paint(c, o + const Offset(8, -16));
    }
  }
  @override
  bool shouldRepaint(covariant _ProfilePainter o) => o.s != s;
}

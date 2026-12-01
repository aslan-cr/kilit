import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import '../data/models.dart';
import '../engine/nowcast.dart';
import '../ui/hero_scene.dart' show paintSceneStill, deg;
import '../ui/wx_glyph.dart';
import 'widget_faces.dart' show MiniWidgetFace;

/// Hava ve Mini widget'larının görüntüsü, ekran gerektirmeden (saf tuval) çizilir: hem uygulamada hem
/// arka plan görevinde aynı sonuç. Kar/yağmur için [frames] karelik kısa döngü üretilir; Android tarafı
/// (WidgetFrames.kt) bunları sırayla gösterir. Bu dosya Hive'a DOKUNMAZ (arka plan görevi kullanır).
class WidgetArt {
  static const frames = 6;
  static const frameStep = .2; // sahne saniyesi / kare
  static const weatherCls = 'com.skynav.skynav.SkyWeatherWidget';
  static const miniCls = 'com.skynav.skynav.SkyMiniWidget';

  /// Ana hava widget'ının durum adı ve alt satırı.
  static (String, String) weatherTexts(WeatherSnapshot s, Analysis a) {
    final name = switch (a.kind) {
      PrecipKind.snow => 'Kar', PrecipKind.lentilSnow => 'Mercimek karı', PrecipKind.blizzard => 'Tipi', PrecipKind.sleet => 'Karla karışık',
      PrecipKind.rain => 'Yağmur', PrecipKind.none => s.cloudCover > 60 ? 'Bulutlu' : (s.isDay ? 'Açık' : 'Açık gece'),
    };
    final line2 = s.cloudCover > 75 && !s.isDay ? 'Yıldız görünmüyor'
        : !s.isDay ? 'Yıldız netliği %${a.starClarity.round()}'
        : 'Rüzgâr ${(s.windSpeed * 3.6).round()} km/s · nem %${s.humidity.round()}';
    return (name, line2);
  }

  static DayPoint? _today(WeatherSnapshot s, DateTime n) {
    for (final d in s.daily) { if (d.date.year == n.year && d.date.month == n.month && d.date.day == n.day) return d; }
    return null;
  }

  // ── çizim yardımcıları ─────────────────────────────────────────────────
  static void _text(Canvas c, String text, TextStyle st, Offset at, {double maxW = 1e4}) {
    final tp = TextPainter(text: TextSpan(text: text, style: st), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: maxW);
    tp.paint(c, at);
  }

  static TextStyle _w(double size, FontWeight w, {double a = 1, double h = 1.2, List<Shadow>? shadows}) =>
      TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: w, color: Colors.white.withValues(alpha: a), height: h, shadows: shadows);

  static Future<Uint8List> _png(double w, double h, double pr, void Function(Canvas) draw) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.scale(pr);
    c.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(28)));
    draw(c);
    final img = await rec.endRecording().toImage((w * pr).round(), (h * pr).round()).timeout(const Duration(seconds: 10));
    final bd = await img.toByteData(format: ui.ImageByteFormat.png).timeout(const Duration(seconds: 10));
    img.dispose();
    return bd!.buffer.asUint8List();
  }

  /// Ana hava widget'ı (320×160), WeatherWidgetFace ile aynı düzen.
  static Future<Uint8List> weather(WeatherSnapshot s, Analysis a, {double t = 12, double pr = 2, DateTime? now}) {
    final (cond, line2) = weatherTexts(s, a);
    final today = _today(s, now ?? DateTime.now());
    final place = s.place.name.isEmpty ? 'Konumum' : s.place.name;
    return _png(320, 160, pr, (c) {
      paintSceneStill(c, const Size(320, 160), s, a, t: t);
      final pin = Icons.location_on_rounded;
      _text(c, String.fromCharCode(pin.codePoint), TextStyle(fontFamily: pin.fontFamily, package: pin.fontPackage, fontSize: 13, color: Colors.white), const Offset(16, 13));
      _text(c, place, _w(13, FontWeight.w600), const Offset(32, 12), maxW: 320 - 120 - 32);
      _text(c, deg(s.temp), const TextStyle(fontFamily: 'InterDisplay', fontSize: 58, fontWeight: FontWeight.w300, height: 1, letterSpacing: -2.9, color: Colors.white,
          shadows: [Shadow(color: Color(0x330D1F38), offset: Offset(0, 3), blurRadius: 14)]), const Offset(12, 30));
      _text(c, cond, _w(16, FontWeight.w700), const Offset(16, 160 - 30 - 19.2), maxW: 288);
      _text(c, [if (today != null) '↑ ${deg(today.tMax)}  ↓ ${deg(today.tMin)}', line2].join('  ·  '), _w(11.5, FontWeight.w500, a: .88), const Offset(16, 160 - 12 - 13.8), maxW: 288);
    });
  }

  /// Mini widget (160×160), MiniWidgetFace ile aynı düzen.
  static Future<Uint8List> mini(WeatherSnapshot s, Analysis a, {double t = 12, double pr = 2, DateTime? now}) {
    final n = now ?? DateTime.now();
    final nc = Nowcast.of(s.nowcast, n);
    final today = _today(s, n);
    final note = nc.any ? MiniWidgetFace.short(nc) : (today == null ? '' : '↑ ${deg(today.tMax)}  ↓ ${deg(today.tMin)}');
    final place = s.place.name.isEmpty ? 'Konumum' : s.place.name;
    const sh = [Shadow(color: Color(0x330D1F38), blurRadius: 8)];
    return _png(160, 160, pr, (c) {
      paintSceneStill(c, const Size(160, 160), s, a, t: t);
      _text(c, place, _w(12, FontWeight.w700, h: 1.15, shadows: sh), const Offset(12, 10), maxW: 136);
      _text(c, deg(s.temp), const TextStyle(fontFamily: 'InterDisplay', fontSize: 48, fontWeight: FontWeight.w300, height: 1, letterSpacing: -2, color: Colors.white,
          shadows: [Shadow(color: Color(0x330D1F38), offset: Offset(0, 3), blurRadius: 12)]), const Offset(10, 26));
      final label = wxLabel(wxFromNow(s, a), day: s.isDay); // uygulamadaki durumla aynı karar
      if (note.isEmpty) {
        _text(c, label, _w(12.5, FontWeight.w800, h: 1.15, shadows: sh), const Offset(12, 160 - 10 - 14.4), maxW: 136);
      } else {
        _text(c, label, _w(12.5, FontWeight.w800, h: 1.15, shadows: sh), const Offset(12, 160 - 10 - 12.65 - 14.4), maxW: 136);
        _text(c, note, _w(11, FontWeight.w600, a: .9, h: 1.15, shadows: sh), const Offset(12, 160 - 10 - 12.65), maxW: 136);
      }
    });
  }

  /// Ana ekrana eklenmiş Hava/Mini widget'larını günceller (kare kare). Uygulama ve arka plan görevi çağırır.
  static Future<void> refresh(WeatherSnapshot s, Analysis a) async {
    Set<String>? placed;
    try { placed = {for (final w in await HomeWidget.getInstalledWidgets()) if (w.androidClassName != null) w.androidClassName!}; } catch (_) {}
    bool want(String cls) => placed == null || placed.any((p) => p.endsWith(cls.split('.').last));
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/widgets');
    await dir.create(recursive: true);
    final now = DateTime.now();
    Future<void> one(String cls, String key, Future<Uint8List> Function(double t) draw) async {
      if (!want(cls)) return;
      try {
        for (var i = 0; i < frames; i++) {
          final f = File('${dir.path}/${key}_f$i.png');
          await f.writeAsBytes(await draw(12 + i * frameStep), flush: true);
          await HomeWidget.saveWidgetData<String>('${key}_f$i', f.path);
          if (i == 0) await HomeWidget.saveWidgetData<String>(key, f.path);
        }
        await HomeWidget.saveWidgetData<int>('${key}_frames', frames);
        await HomeWidget.updateWidget(qualifiedAndroidName: cls);
      } catch (_) {}
    }
    await one(weatherCls, 'weather_img', (t) => weather(s, a, t: t, now: now));
    await one(miniCls, 'mini_img', (t) => mini(s, a, t: t, now: now));
  }
}

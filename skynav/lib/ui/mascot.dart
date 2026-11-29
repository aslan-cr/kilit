import 'dart:math';
import 'package:flutter/material.dart';

/// SkyNav maskotu: sıcaklığa göre dört hâl.
/// < 3 °C kardan adam · 3–10 °C eriyen (yüzü yamulmuş) kardan adam · 10–20 °C çamur adam · ≥ 20 °C güneş adam.
enum MascotKind { snow, melting, mud, sun }

MascotKind mascotFor(double tempC) => tempC < 3 ? MascotKind.snow : tempC < 10 ? MascotKind.melting : tempC < 20 ? MascotKind.mud : MascotKind.sun;

String mascotName(MascotKind k) => switch (k) {
      MascotKind.snow => 'Kardan adam',
      MascotKind.melting => 'Eriyen kardan adam',
      MascotKind.mud => 'Çamur adam',
      MascotKind.sun => 'Güneş adam',
    };

/// Canlı maskot (nefes alır, göz kırpar, kar yağar / damlalar akar / ışınlar döner).
class Mascot extends StatefulWidget {
  final double temp;
  final double size;
  /// Test ve önizleme için sabit zaman (saniye); null ise canlı oynar.
  final double? time;
  const Mascot({super.key, required this.temp, this.size = 160, this.time});
  @override
  State<Mascot> createState() => _MascotState();
}

class _MascotState extends State<Mascot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 60));
  @override
  void initState() { super.initState(); if (widget.time == null) _c.repeat(); }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Maskot: ${mascotName(mascotFor(widget.temp))}',
        child: RepaintBoundary(child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            size: Size(widget.size, widget.size * 1.3),
            painter: MascotPainter(mascotFor(widget.temp), widget.time ?? _c.value * 60),
          ),
        )),
      );
}

/// Çizim 200×260 birimlik bir kutuda yapılır ve verilen boyuta ölçeklenir. Zemin y = 246.
class MascotPainter extends CustomPainter {
  final MascotKind kind;
  final double t;
  MascotPainter(this.kind, this.t);

  static double _r(int i) { final s = sin(i * 127.1 + 311.7) * 43758.5453; return s - s.floorToDouble(); }

  @override
  void paint(Canvas c, Size size) {
    final k = min(size.width / 200, size.height / 260);
    c.save();
    c.translate((size.width - 200 * k) / 2, (size.height - 260 * k) / 2);
    c.scale(k);
    switch (kind) {
      case MascotKind.snow: _snowman(c, melt: 0);
      case MascotKind.melting: _snowman(c, melt: 1);
      case MascotKind.mud: _mudman(c);
      case MascotKind.sun: _sunman(c);
    }
    c.restore();
  }

  // ── ortak parçalar ─────────────────────────────────────────────────────
  void _groundShadow(Canvas c, double w, {double y = 246, double a = .18}) {
    c.drawOval(Rect.fromCenter(center: Offset(100, y), width: w, height: w * .16),
        Paint()..color = Colors.black.withValues(alpha: a)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
  }

  /// Hafif yumrulu daire (elle yapılmış kar/çamur topu hissi).
  Path _lump(Offset ctr, double r, {double amp = .025, int seed = 0, double sx = 1, double sy = 1}) {
    final p = Path();
    const n = 64;
    for (var i = 0; i <= n; i++) {
      final a = i / n * 2 * pi;
      final rr = r * (1 + amp * sin(a * 3 + seed) + amp * .6 * sin(a * 7 + seed * 2.3));
      final pt = ctr + Offset(cos(a) * rr * sx, sin(a) * rr * sy);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  /// Gölgeli top: sol üstten ışık, sağ altta gölge, kenarda ince soğuk yansıma.
  void _ball(Canvas c, Path path, Rect bounds, List<Color> cols, {Color? rim, double gloss = 0}) {
    c.drawPath(path, Paint()..shader = RadialGradient(center: const Alignment(-.38, -.45), radius: 1.05, colors: cols, stops: const [0, .55, 1]).createShader(bounds));
    if (rim != null) {
      c.save(); c.clipPath(path);
      c.drawCircle(bounds.center + Offset(bounds.width * .62, bounds.height * .3), bounds.width * .62,
          Paint()..color = rim.withValues(alpha: .35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
      c.restore();
    }
    if (gloss > 0) {
      c.drawOval(Rect.fromCenter(center: bounds.topLeft + Offset(bounds.width * .32, bounds.height * .26), width: bounds.width * .3, height: bounds.height * .16),
          Paint()..color = Colors.white.withValues(alpha: .55 * gloss)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    }
  }

  /// Üstteki topun alttakine düşürdüğü yumuşak temas gölgesi.
  void _contact(Canvas c, Path lower, Offset at, double w, {double a = .16}) {
    c.save(); c.clipPath(lower);
    c.drawOval(Rect.fromCenter(center: at, width: w, height: w * .32), Paint()..color = const Color(0xFF1B3A5C).withValues(alpha: a)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    c.restore();
  }

  void _coal(Canvas c, Offset p, double r) {
    c.drawCircle(p, r, Paint()..shader = RadialGradient(center: const Alignment(-.4, -.4), colors: const [Color(0xFF4A4F57), Color(0xFF15181D)]).createShader(Rect.fromCircle(center: p, radius: r)));
    c.drawCircle(p + Offset(-r * .35, -r * .35), r * .28, Paint()..color = Colors.white.withValues(alpha: .75));
  }

  void _eye(Canvas c, Offset p, double r, double blink, {double droop = 0}) {
    c.save(); c.translate(p.dx, p.dy); c.scale(1, max(.08, 1 - blink)); _coal(c, Offset.zero, r); c.restore();
    if (droop > 0) { // yorgun göz kapağı
      c.drawArc(Rect.fromCircle(center: p, radius: r + 1.2), pi * 1.05, pi * .9, false, Paint()..color = const Color(0xFF15181D)..style = PaintingStyle.stroke..strokeWidth = 1.6..strokeCap = StrokeCap.round);
    }
  }

  void _carrot(Canvas c, Offset base, double ang, double len) {
    c.save(); c.translate(base.dx, base.dy); c.rotate(ang);
    final p = Path()..moveTo(0, -4.2)..quadraticBezierTo(len * .6, -2.4, len, 0)..quadraticBezierTo(len * .6, 2.6, 0, 4.4)..close();
    c.drawPath(p, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFB347), Color(0xFFF57C00), Color(0xFFC75B00)]).createShader(Rect.fromLTWH(0, -5, len, 10)));
    final ln = Paint()..color = const Color(0xFFA34A00).withValues(alpha: .55)..strokeWidth = 1..strokeCap = StrokeCap.round;
    for (final f in [.28, .5, .7]) { c.drawLine(Offset(len * f, -3.2 * (1 - f) - .6), Offset(len * f + 1.5, -1), ln); }
    c.restore();
  }

  void _twig(Canvas c, Offset from, double ang, double len, {Color col = const Color(0xFF6D4C35)}) {
    final p = Paint()..color = col..strokeWidth = 3.4..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    final dir = Offset(cos(ang), sin(ang));
    final end = from + dir * len;
    c.drawPath(Path()..moveTo(from.dx, from.dy)..quadraticBezierTo(from.dx + dir.dx * len * .5 + dir.dy * 4, from.dy + dir.dy * len * .5 - dir.dx * 4, end.dx, end.dy), p);
    p.strokeWidth = 2.4;
    for (final (f, side) in [(.55, 1.0), (.78, -1.0)]) {
      final s = from + dir * len * f;
      final b = Offset(cos(ang + side * .7), sin(ang + side * .7));
      c.drawLine(s, s + b * len * .28, p);
    }
    // eldivensiz parmaklar
    c.drawLine(end, end + Offset(cos(ang - .5), sin(ang - .5)) * 7, p);
    c.drawLine(end, end + Offset(cos(ang + .45), sin(ang + .45)) * 6, p);
  }

  double get _blink { final ph = (t + 1.3) % 3.7; return ph < .14 ? sin(ph / .14 * pi) : 0; }

  // ── kardan adam (melt: 0 sağlam, 1 eriyen) ─────────────────────────────
  void _snowman(Canvas c, {required double melt}) {
    final m = melt;
    const snowCols = [Color(0xFFFFFFFF), Color(0xFFEFF6FD), Color(0xFFC4D8EE)];
    final wetCols = [const Color(0xFFFFFFFF), const Color(0xFFE6F0F9), const Color(0xFFADC6E2)];
    final cols = m > 0 ? wetCols : snowCols;
    final sway = sin(t * 1.6) * (m > 0 ? 1.2 : .8);

    if (m == 0) {
      // kar taneleri (arkada)
      for (var i = 0; i < 14; i++) {
        final ph = (t * (.12 + _r(i) * .1) + _r(i + 20)) % 1;
        final px = 10 + _r(i + 40) * 180 + sin(t * 1.3 + i) * 6, py = ph * 250;
        _flake(c, Offset(px, py), 2 + _r(i + 60) * 2.6, .5 + .5 * _r(i + 80));
      }
    }
    // eriyen: su birikintisi
    if (m > 0) {
      final pw = 178 + sin(t * .8) * 3;
      c.drawOval(Rect.fromCenter(center: const Offset(102, 244), width: pw, height: 26), Paint()..shader = const LinearGradient(colors: [Color(0xFF9FD3F5), Color(0xFF6FB5E8)]).createShader(Rect.fromLTWH(10, 230, 190, 30)));
      c.drawOval(Rect.fromCenter(center: const Offset(70, 241), width: 46, height: 6), Paint()..color = Colors.white.withValues(alpha: .6));
      for (var i = 0; i < 3; i++) { // halkalar
        final ph = ((t * .7) + i / 3) % 1;
        c.drawOval(Rect.fromCenter(center: Offset(150 - i * 46.0, 246), width: 8 + ph * 26, height: 2 + ph * 6), Paint()..color = Colors.white.withValues(alpha: .5 * (1 - ph))..style = PaintingStyle.stroke..strokeWidth = 1.2);
      }
    } else {
      _groundShadow(c, 150);
    }

    // gövde: alt, orta, baş
    final bottomC = Offset(100, 196 + m * 10), bottomR = 52.0;
    final bottom = _lump(bottomC, bottomR, amp: .01 + m * .015, seed: 1, sx: 1 + m * .1, sy: 1 - m * .14);
    final midC = Offset(100 + m * 5, 129 + m * 14), midR = 37.0;
    final mid = _lump(midC, midR, amp: .01 + m * .012, seed: 3, sx: 1 + m * .05, sy: 1 - m * .08);
    final headC = Offset(100 + m * 9 + sway * .6, 76 + m * 20), headR = 29.0;

    _ball(c, bottom, bottom.getBounds(), cols, rim: const Color(0xFF8FB8E0), gloss: m);
    _contact(c, bottom, midC + Offset(0, midR * .95), midR * 1.7);
    // kollar (orta topun arkasından)
    final wave = sin(t * 3.2) * .25;
    _twig(c, midC + const Offset(-30, -6), pi + .55 + (m > 0 ? .55 : wave), 52);
    _twig(c, midC + const Offset(30, -6), -.5 + (m > 0 ? .75 : 0), 50);
    _ball(c, mid, mid.getBounds(), cols, rim: const Color(0xFF8FB8E0), gloss: m);
    // düğmeler
    for (var i = 0; i < 2; i++) { _coal(c, midC + Offset(m * 2 * i, -6 + i * 18.0 + m * 3 * i), 4.2); }
    _contact(c, mid, Offset(headC.dx, headC.dy + headR), headR * 1.6);

    // atkı (boyunda)
    _scarf(c, Offset(headC.dx, headC.dy + headR - 6 + m * 2), m * .12, m * 6);

    // baş
    c.save(); c.translate(headC.dx, headC.dy); c.rotate(m * .2 + sway * .01); c.translate(-headC.dx, -headC.dy);
    final head = _lump(headC, headR, seed: 5, amp: .008 + m * .012, sx: 1 + m * .06, sy: 1 - m * .04);
    _ball(c, head, head.getBounds(), cols, rim: const Color(0xFF8FB8E0), gloss: m);
    // yüz
    final b = _blink;
    if (m == 0) {
      _eye(c, headC + const Offset(-10, -6), 3.8, b);
      _eye(c, headC + const Offset(10, -6), 3.8, b);
      _carrot(c, headC + const Offset(0, 2), .12, 26);
      for (var i = 0; i < 5; i++) { final a = pi * (.22 + i * .14); _coal(c, headC + Offset(cos(a) * 12, sin(a) * 9 + 6), 1.9); }
      // yanak
      for (final dx in [-17.0, 17.0]) { c.drawOval(Rect.fromCenter(center: headC + Offset(dx, 6), width: 9, height: 5), Paint()..color = const Color(0xFFFF8FA3).withValues(alpha: .45)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2)); }
    } else {
      // yamulmuş yüz: bir göz aşağı kaymış ve yorgun, burun sarkmış, ağız dalgalı
      _eye(c, headC + const Offset(-10, -7), 3.6, b);
      _eye(c, headC + const Offset(11, -2), 3.4, b);
      // yarı kapalı göz kapağı (kar renginde) + kapak çizgisi
      c.drawRect(Rect.fromLTWH(headC.dx + 6.5, headC.dy - 7, 9, 4.6), Paint()..color = const Color(0xFFEAF2FA));
      c.drawLine(headC + const Offset(6.5, -2.4), headC + const Offset(15.5, -1.6), Paint()..color = const Color(0xFF1C2026)..strokeWidth = 1.8..strokeCap = StrokeCap.round);
      _carrot(c, headC + const Offset(1, 3), .95 + sin(t * 1.4) * .05, 24);
      // dalgalı, aşağı kıvrık ağız (üzgün-şaşkın)
      final mouth = Path()..moveTo(headC.dx - 12, headC.dy + 15)
        ..cubicTo(headC.dx - 7, headC.dy + 9, headC.dx - 3, headC.dy + 17, headC.dx + 1, headC.dy + 13)
        ..cubicTo(headC.dx + 5, headC.dy + 9, headC.dx + 9, headC.dy + 16, headC.dx + 13, headC.dy + 18);
      c.drawPath(mouth, Paint()..color = const Color(0xFF1C2026)..style = PaintingStyle.stroke..strokeWidth = 2.4..strokeCap = StrokeCap.round);
      // ter damlası
      final ph = (t * .9) % 1;
      _drop(c, headC + Offset(-headR * .95, -10 + ph * 16), 5, 1 - ph * .6);
    }
    // bere (eriyen hâlde kaymış)
    _beanie(c, headC + Offset(m * -2, -headR + 4 + m * 4), headR, m * .32);
    c.restore();

    if (m > 0) {
      // gövdeden süzülen damlalar
      for (var i = 0; i < 4; i++) {
        final ph = (t * .55 + i * .27) % 1;
        final x0 = [62.0, 140.0, 78.0, 128.0][i], y0 = [150.0, 150.0, 200.0, 205.0][i];
        _drop(c, Offset(x0 + m * 3, y0 + ph * 34), 3.6, 1 - ph);
      }
    }
  }

  /// Maskotun imzası: SkyNav mavisi çizgili atkı.
  void _scarf(Canvas c, Offset at, double rot, double drift) {
    const blue = Color(0xFF2F80ED), dark = Color(0xFF2468C9);
    final white = Paint()..color = Colors.white.withValues(alpha: .92);
    c.save(); c.translate(at.dx, at.dy); c.rotate(rot);
    final swing = sin(t * 2.4) * 2;
    final tail = Path()..moveTo(12, 2)..lineTo(27, 2)..lineTo(31 + drift, 36 + swing)..lineTo(16 + drift, 38 + swing)..close();
    c.drawPath(tail, Paint()..color = dark);
    c.save(); c.clipPath(tail);
    for (final y in [12.0, 24.0]) { c.drawRect(Rect.fromLTWH(0, y, 60, 4), white); }
    c.restore();
    final band = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 70, height: 15), const Radius.circular(8));
    c.drawRRect(band, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A92F0), blue, dark]).createShader(band.outerRect));
    c.save(); c.clipRRect(band);
    for (final dx in [-22.0, -6.0, 10.0, 26.0]) { c.drawRect(Rect.fromLTWH(dx - 2, -8, 4, 16), white); }
    c.restore();
    c.restore();
  }

  void _beanie(Canvas c, Offset top, double hr, double tilt) {
    c.save(); c.translate(top.dx, top.dy); c.rotate(-.12 - tilt);
    const blue = Color(0xFF2F80ED);
    final dome = Path()..moveTo(-hr * .86, 6)..quadraticBezierTo(-hr * .9, -hr * .95, 0, -hr * .98)..quadraticBezierTo(hr * .9, -hr * .95, hr * .86, 6)..close();
    c.drawPath(dome, Paint()..shader = const RadialGradient(center: Alignment(-.4, -.5), colors: [Color(0xFF5A9BF2), blue, Color(0xFF1D5FBF)], stops: [0, .5, 1]).createShader(Rect.fromLTWH(-hr, -hr, hr * 2, hr + 6)));
    final rib = Paint()..color = const Color(0xFF1D5FBF).withValues(alpha: .55)..strokeWidth = 1.4;
    for (var i = -3; i <= 3; i++) { c.drawLine(Offset(i * hr * .22, 2), Offset(i * hr * .16, -hr * .72), rib); }
    // kıvrık kenar
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: const Offset(0, 6), width: hr * 1.95, height: 11), const Radius.circular(6)), Paint()..color = const Color(0xFFF4F8FD));
    final rib2 = Paint()..color = const Color(0xFFC9D8EA)..strokeWidth = 1.3;
    for (var i = -8; i <= 8; i++) { c.drawLine(Offset(i * hr * .11, 1.5), Offset(i * hr * .11, 10.5), rib2); }
    // ponpon
    final pp = Offset(0, -hr * 1.02);
    c.drawCircle(pp, 8.5, Paint()..shader = const RadialGradient(center: Alignment(-.4, -.4), colors: [Colors.white, Color(0xFFD9E6F5)]).createShader(Rect.fromCircle(center: pp, radius: 8.5)));
    c.restore();
  }

  void _drop(Canvas c, Offset p, double r, double a) {
    final path = Path()..moveTo(p.dx, p.dy - r * 1.6)..quadraticBezierTo(p.dx + r, p.dy - r * .1, p.dx, p.dy + r * .9)..quadraticBezierTo(p.dx - r, p.dy - r * .1, p.dx, p.dy - r * 1.6)..close();
    c.drawPath(path, Paint()..color = const Color(0xFF7CC4F2).withValues(alpha: .85 * a));
    c.drawCircle(p + Offset(-r * .3, -r * .1), r * .25, Paint()..color = Colors.white.withValues(alpha: .8 * a));
  }

  void _flake(Canvas c, Offset p, double r, double a) {
    final pt = Paint()..color = const Color(0xFF8DBDEB).withValues(alpha: a)..strokeWidth = 1.3..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) { final an = i * pi / 3 + t * .4; c.drawLine(p - Offset(cos(an), sin(an)) * r, p + Offset(cos(an), sin(an)) * r, pt); }
    c.drawCircle(p, r * .3, Paint()..color = const Color(0xFF8DBDEB).withValues(alpha: a));
  }

  // ── çamur adam ─────────────────────────────────────────────────────────
  void _mudman(Canvas c) {
    const mud = [Color(0xFFB0815A), Color(0xFF8A5A36), Color(0xFF5E3B22)];
    final sway = sin(t * 1.7);
    // çamur birikintisi
    c.drawOval(Rect.fromCenter(center: const Offset(100, 244), width: 170, height: 20), Paint()..color = const Color(0xFF5A3A22));
    c.drawOval(Rect.fromCenter(center: const Offset(78, 241), width: 40, height: 5), Paint()..color = const Color(0xFF8C6446).withValues(alpha: .8));
    final bottomC = const Offset(100, 196), midC = const Offset(100, 128), headC = Offset(100 + sway * .6, 76);
    final bottom = _lump(bottomC, 50, amp: .018, seed: 2, sy: .96);
    final mid = _lump(midC, 35, amp: .02, seed: 4);
    _ball(c, bottom, bottom.getBounds(), mud, rim: const Color(0xFFD9A066), gloss: .6);
    _mudBits(c, bottom, 0);
    _contact(c, bottom, midC + const Offset(0, 34), 60, a: .3);
    final wave = sin(t * 3.4) * .3;
    _twig(c, midC + const Offset(-30, -6), pi + .45 + wave, 50, col: const Color(0xFF4E3424));
    _twig(c, midC + const Offset(30, -6), -.55, 48, col: const Color(0xFF4E3424));
    _ball(c, mid, mid.getBounds(), mud, rim: const Color(0xFFD9A066), gloss: .6);
    _mudBits(c, mid, 1);
    // çakıl düğmeler
    for (var i = 0; i < 2; i++) { _pebble(c, midC + Offset(0, -6 + i * 17.0), 4.4); }
    _contact(c, mid, headC + const Offset(0, 27), 46, a: .3);
    _scarf(c, headC + const Offset(0, 21), 0, 0);
    final head = _lump(headC, 27, amp: .018, seed: 6);
    _ball(c, head, head.getBounds(), mud, rim: const Color(0xFFD9A066), gloss: .7);
    _mudBits(c, head, 2);
    // yüz: iri beyaz gözler, havuç burun, kocaman gülüş
    final b = _blink;
    for (final dx in [-10.0, 10.0]) {
      final e = headC + Offset(dx, -6);
      c.save(); c.translate(e.dx, e.dy); c.scale(1, max(.08, 1 - b));
      c.drawCircle(Offset.zero, 6.4, Paint()..color = Colors.white);
      c.drawCircle(Offset(1.2 + sin(t * .7) * .8, 1), 3.2, Paint()..color = const Color(0xFF15181D));
      c.drawCircle(const Offset(0, -.6), 1.1, Paint()..color = Colors.white);
      c.restore();
    }
    _carrot(c, headC + const Offset(0, 2), .1, 22);
    final grin = Path()..moveTo(headC.dx - 13, headC.dy + 10)..quadraticBezierTo(headC.dx, headC.dy + 24, headC.dx + 13, headC.dy + 10)..quadraticBezierTo(headC.dx, headC.dy + 16, headC.dx - 13, headC.dy + 10)..close();
    c.drawPath(grin, Paint()..color = const Color(0xFF2B1A0F));
    c.drawRect(Rect.fromLTWH(headC.dx - 4, headC.dy + 13.5, 8, 3.4), Paint()..color = Colors.white); // tek diş
    // başta filiz (bahar)
    final sp = headC + const Offset(2, -27);
    final stem = Paint()..color = const Color(0xFF3E9B3A)..strokeWidth = 2.6..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    c.drawPath(Path()..moveTo(sp.dx, sp.dy)..quadraticBezierTo(sp.dx - 2, sp.dy - 10, sp.dx + 1 + sin(t * 2) * 1.5, sp.dy - 18), stem);
    final leafTip = sp + Offset(1 + sin(t * 2) * 1.5, -18);
    for (final s in [-1.0, 1.0]) {
      final l = Path()..moveTo(leafTip.dx, leafTip.dy)..quadraticBezierTo(leafTip.dx + s * 12, leafTip.dy - 12, leafTip.dx + s * 18, leafTip.dy - 2)..quadraticBezierTo(leafTip.dx + s * 8, leafTip.dy + 2, leafTip.dx, leafTip.dy)..close();
      c.drawPath(l, Paint()..shader = const LinearGradient(colors: [Color(0xFF7ED957), Color(0xFF3E9B3A)]).createShader(l.getBounds()));
    }
    // ayak dibinde çimen tutamları
    final grass = Paint()..color = const Color(0xFF4CAF50)..strokeWidth = 2.4..strokeCap = StrokeCap.round;
    for (var i = 0; i < 7; i++) {
      final gx = 34.0 + i * 22 + _r(i + 90) * 8, h = 7 + _r(i + 95) * 7;
      for (final dx in [-3.0, 0.0, 3.0]) { c.drawLine(Offset(gx + dx, 246), Offset(gx + dx * 1.8 + sin(t * 2 + i) * 1.2, 246 - h + dx.abs()), grass); }
    }
    // damlayan çamur
    for (var i = 0; i < 3; i++) {
      final ph = (t * .45 + i * .33) % 1;
      final x0 = [64.0, 136.0, 100.0][i], y0 = [205.0, 200.0, 236.0][i];
      final r = 3.6 * (1 - ph * .5);
      c.drawCircle(Offset(x0, y0 + ph * 18), r, Paint()..color = const Color(0xFF5E3B22).withValues(alpha: 1 - ph));
    }
  }

  void _mudBits(Canvas c, Path ball, int seed) {
    c.save(); c.clipPath(ball);
    final b = ball.getBounds();
    for (var i = 0; i < 9; i++) {
      final p = Offset(b.left + _r(i + seed * 20) * b.width, b.top + _r(i + seed * 20 + 7) * b.height);
      c.drawCircle(p, 1.4 + _r(i + seed * 9) * 2.4, Paint()..color = (i.isEven ? const Color(0xFF4A2E1A) : const Color(0xFFC79A72)).withValues(alpha: .55));
    }
    // birkaç ot parçası
    final g = Paint()..color = const Color(0xFF5C8F3A)..strokeWidth = 1.6..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) { final p = Offset(b.left + _r(i + seed * 31) * b.width, b.top + _r(i + seed * 31 + 3) * b.height * .8 + b.height * .1); c.drawLine(p, p + const Offset(3, -5), g); }
    c.restore();
  }

  void _pebble(Canvas c, Offset p, double r) {
    c.drawOval(Rect.fromCenter(center: p, width: r * 2.2, height: r * 1.8), Paint()..shader = const RadialGradient(center: Alignment(-.4, -.4), colors: [Color(0xFFB8B3AA), Color(0xFF6E6A63)]).createShader(Rect.fromCircle(center: p, radius: r * 1.1)));
  }

  // ── güneş adam ─────────────────────────────────────────────────────────
  void _sunman(Canvas c) {
    const ctr = Offset(100, 118);
    const r = 56.0;
    final bob = sin(t * 2.2) * 3;
    final cc = ctr + Offset(0, bob);
    _groundShadow(c, 120, a: .14);
    // sıcak hava ışıltısı
    c.drawCircle(cc, r * 1.9, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFE08A).withValues(alpha: .55), const Color(0xFFFFE08A).withValues(alpha: 0)]).createShader(Rect.fromCircle(center: cc, radius: r * 1.9)));
    // ışınlar (yavaş döner)
    c.save(); c.translate(cc.dx, cc.dy); c.rotate(t * .25);
    for (var i = 0; i < 12; i++) {
      final long = i.isEven;
      final a = i * pi / 6, len = long ? 30.0 : 20.0, w = long ? .17 : .13;
      final p = Path()
        ..moveTo(cos(a - w) * (r + 2), sin(a - w) * (r + 2))
        ..quadraticBezierTo(cos(a) * (r + len * .6), sin(a) * (r + len * .6), cos(a) * (r + len), sin(a) * (r + len))
        ..quadraticBezierTo(cos(a) * (r + len * .6), sin(a) * (r + len * .6), cos(a + w) * (r + 2), sin(a + w) * (r + 2))
        ..close();
      c.drawPath(p, Paint()..color = long ? const Color(0xFFFFB020) : const Color(0xFFFFCA3A));
    }
    c.restore();
    // kollar: biri sallar, diğeri dondurma tutar
    final arm = Paint()..color = const Color(0xFFF59E0B)..strokeWidth = 7..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    final wave = sin(t * 3.4) * .35;
    final la = cc + const Offset(-r * .9, 10);
    final hand = la + Offset(-30 + sin(t * 3.4) * 4, -34 + wave * 18);
    c.drawPath(Path()..moveTo(la.dx, la.dy)..quadraticBezierTo(la.dx - 26, la.dy - 2, hand.dx, hand.dy), arm);
    c.drawCircle(hand, 7, Paint()..color = const Color(0xFFF59E0B));
    final ra = cc + const Offset(r * .86, 18), rEnd = ra + const Offset(24, 14);
    c.drawPath(Path()..moveTo(ra.dx, ra.dy)..quadraticBezierTo(ra.dx + 16, ra.dy + 14, rEnd.dx, rEnd.dy), arm);
    _iceCream(c, rEnd + const Offset(2, -4));
    // yüz
    c.drawCircle(cc, r, Paint()..shader = const RadialGradient(center: Alignment(-.35, -.4), radius: 1.0, colors: [Color(0xFFFFF3A6), Color(0xFFFFD43B), Color(0xFFF59F00)], stops: [0, .55, 1]).createShader(Rect.fromCircle(center: cc, radius: r)));
    c.drawCircle(cc + const Offset(-r * .38, -r * .42), r * .2, Paint()..color = Colors.white.withValues(alpha: .45)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    // güneş gözlüğü
    final gl = Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A3F4A), Color(0xFF0E1116)]).createShader(Rect.fromCenter(center: cc + const Offset(0, -8), width: 90, height: 26));
    for (final dx in [-19.0, 19.0]) {
      c.drawRRect(RRect.fromRectAndCorners(Rect.fromCenter(center: cc + Offset(dx, -8), width: 32, height: 21), topLeft: const Radius.circular(6), topRight: const Radius.circular(6), bottomLeft: const Radius.circular(13), bottomRight: const Radius.circular(13)), gl);
      c.drawLine(cc + Offset(dx - 9, -13), cc + Offset(dx - 2, -16), Paint()..color = Colors.white.withValues(alpha: .6)..strokeWidth = 2.2..strokeCap = StrokeCap.round);
    }
    c.drawLine(cc + const Offset(-4, -12), cc + const Offset(4, -12), Paint()..color = const Color(0xFF0E1116)..strokeWidth = 3);
    // gülüş + yanaklar
    final smile = Path()..moveTo(cc.dx - 20, cc.dy + 14)..quadraticBezierTo(cc.dx, cc.dy + 36, cc.dx + 20, cc.dy + 14)..quadraticBezierTo(cc.dx, cc.dy + 24, cc.dx - 20, cc.dy + 14)..close();
    c.drawPath(smile, Paint()..color = const Color(0xFF8A3B12));
    c.drawOval(Rect.fromCenter(center: cc + const Offset(0, 25), width: 14, height: 6), Paint()..color = const Color(0xFFFF7A7A));
    for (final dx in [-32.0, 32.0]) { c.drawOval(Rect.fromCenter(center: cc + Offset(dx, 12), width: 14, height: 8), Paint()..color = const Color(0xFFFF8A65).withValues(alpha: .55)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2)); }
  }

  void _iceCream(Canvas c, Offset p) {
    final cone = Path()..moveTo(p.dx - 9, p.dy - 4)..lineTo(p.dx + 9, p.dy - 4)..lineTo(p.dx, p.dy + 22)..close();
    c.drawPath(cone, Paint()..color = const Color(0xFFD99A4E));
    final grid = Paint()..color = const Color(0xFFB07434)..strokeWidth = 1;
    c.drawLine(Offset(p.dx - 6, p.dy + 2), Offset(p.dx + 4, p.dy + 12), grid);
    c.drawLine(Offset(p.dx + 6, p.dy + 2), Offset(p.dx - 4, p.dy + 12), grid);
    c.drawCircle(p + const Offset(0, -10), 10.5, Paint()..color = const Color(0xFFFFB3C7));
    c.drawCircle(p + const Offset(-3, -13), 3, Paint()..color = Colors.white.withValues(alpha: .7));
    // eriyen damla
    final ph = (t * .8) % 1;
    c.drawCircle(p + Offset(8, -4 + ph * 14), 2.4, Paint()..color = const Color(0xFFFFB3C7).withValues(alpha: 1 - ph));
  }

  @override
  bool shouldRepaint(MascotPainter o) => o.t != t || o.kind != kind;
}

import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../data/models.dart';
import '../engine/mascot_talk.dart';
import '../services/auth_service.dart';
import '../services/store.dart';
import 'mascot.dart';

/// Maskot ayarları (Ayarlar > Görünüm): açık/kapalı ve hitap adı.
class MascotPrefs {
  static bool get enabled { try { return Store.prefs.get('mascot_off') != true; } catch (_) { return true; } }
  static Future<void> setEnabled(bool v) => Store.put('mascot_off', !v);
  /// Elle girilen ad; yoksa Google hesabındaki ilk ad; o da yoksa boş (hitapsız konuşur).
  static String get name {
    try {
      final v = Store.prefs.get('mascot_name') as String?;
      if (v != null) return v.trim();
    } catch (_) {}
    final dn = AuthService.user?.displayName?.trim() ?? '';
    return dn.isEmpty ? '' : dn.split(RegExp(r'\s+')).first;
  }
  static Future<void> setName(String v) => Store.put('mascot_name', v.trim());
}

/// Ana sahnedeki ön dağların sırt yüksekliği (mountains.frag'deki "ln" katmanıyla aynı formül; ince pürüz hariç).
double nearRidgeY(double x, double w, double h) {
  final k = h / 380, u = x / w;
  final peaks = pow(1 - sin(u * 3.4 + 1.3).abs(), 1.1) * .85;
  final second = pow(1 - sin(u * 9.0 + 2.0).abs(), 2.0) * .18;
  return h * .96 - 70 * k * min(1.0, peaks + second);
}

/// Maskot dağların tepesinde zıplaya zıplaya gezer, arada büyük zıplar, göz kırpar ve havayı adınla söyler.
/// Dokununca zıplar ve sıradaki cümleyi söyler.
class MascotStroll extends StatefulWidget {
  final WeatherSnapshot s;
  final Analysis a;
  const MascotStroll({super.key, required this.s, required this.a});
  @override
  State<MascotStroll> createState() => _MascotStrollState();
}

class _MascotStrollState extends State<MascotStroll> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _rng = Random(11);
  Duration _last = Duration.zero;
  double _t = 0, _x = .7, _target = .56, _dir = -1, _pauseUntil = 1.5, _jump = -10, _nextJump = 8, _lineAt = 1.2;
  int _line = 0;
  List<String> _lines = const [];
  Object? _key;

  static const _minX = .46, _maxX = .82, _show = 6.0, _cycle = 9.5, _jumpDur = .7;

  @override
  void initState() { super.initState(); _ticker.start(); }
  @override
  void dispose() { _ticker.dispose(); super.dispose(); }

  /// Son çizimdeki genişlik (döndürme anında 0 olabilir; o zaman yürümez).
  double _w = 0;

  void _tick(Duration e) {
    var dt = (e - _last).inMicroseconds / 1e6;
    _last = e;
    // Saat geri gidebilir ya da sıçrayabilir (döndürme, arka plandan dönüş): geçersiz adımı atla
    if (!dt.isFinite || dt <= 0) { if (mounted) setState(() {}); return; }
    dt = min(dt, .1);
    _t += dt;
    if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      if (_t >= _pauseUntil && _w >= 120 && _w.isFinite) {
        final step = 30 / _w * dt;
        if ((_target - _x).abs() <= step) {
          _x = _target;
          _pauseUntil = _t + 1.6 + _rng.nextDouble() * 2.6;
          double nt;
          do { nt = _minX + _rng.nextDouble() * (_maxX - _minX); } while ((nt - _x).abs() < .1);
          _target = nt;
        } else {
          _dir = _target > _x ? 1 : -1;
          _x += _dir * step;
        }
      }
      if (_t >= _nextJump) { _jump = _t; _nextJump = _t + 10 + _rng.nextDouble() * 9; }
    }
    // Konum asla bozuk kalmasın (NaN/aralık dışı → sıfırla)
    if (!_x.isFinite) _x = .66;
    if (!_target.isFinite) _target = .56;
    _x = _x.clamp(_minX, _maxX);
    if (_t - _lineAt > _cycle) { _lineAt = _t; _line++; }
    if (mounted) setState(() {});
  }

  void _tap() {
    HapticFeedback.lightImpact();
    _jump = _t;
    _lineAt = _t;
    _line++;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final kind = mascotFor(s.temp);
    final name = MascotPrefs.name;
    final key = (s.fetchedAt, s.temp, name);
    if (key != _key) {
      _key = key;
      try { _lines = mascotLines(s, widget.a, name, DateTime.now(), kind: kind.name); } catch (_) { _lines = const []; }
    }
    return LayoutBuilder(builder: (_, box) {
      final w = box.maxWidth, h = box.maxHeight;
      _w = w.isFinite ? w : 0;
      // Döndürme anında pencere bir an 0 olabilir: o kare maskot hiç çizilmez
      if (!w.isFinite || !h.isFinite || w < 120 || h < 160) return const SizedBox.shrink();
      final mh = 90 * (h / 380).clamp(.8, 1.3), mw = mh / 1.3;
      final cx = _x * w;
      final moving = _t >= _pauseUntil && (_target - _x).abs() > .001;
      final hop = moving ? sin((_t * pi / .38) % pi).abs() * 6 : 0.0;
      final jp = ((_t - _jump) / _jumpDur);
      final big = jp >= 0 && jp <= 1 ? sin(jp * pi) * 36 : 0.0;
      // yere inişte hafif ezilme
      final squash = jp > .85 && jp < 1.15 ? 1 - .12 * sin(((jp - .85) / .3) * pi) : 1.0;
      final feet = nearRidgeY(cx, w, h) + 2;
      final top = feet - mh * (246 / 260) - hop - big;
      final ls = _t - _lineAt;
      final text = _lines.isEmpty ? null : _lines[_line % _lines.length];
      final bubbleA = text == null || ls < 0 || ls > _show ? 0.0 : min(1.0, min(ls / .25, (_show - ls) / .3));
      final bw = min(232.0, w * .62);
      final bx = _cl(cx - bw * .6, 10, w - bw - 10);
      if (![cx, top, bx, bw, mh].every((v) => v.isFinite)) return const SizedBox.shrink();
      return Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: cx - mw / 2, top: top, width: mw, height: mh,
          child: Semantics(
            button: true, label: text == null ? 'Maskot' : 'Maskot: $text',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: _tap,
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.diagonal3Values(_dir < 0 ? -1.0 : 1.0, squash, 1),
                child: CustomPaint(painter: MascotPainter(kind, _t)),
              ),
            ),
          ),
        ),
        if (bubbleA > 0)
          Positioned(
            left: bx, width: bw, bottom: h - top + 4,
            child: IgnorePointer(child: Opacity(
              opacity: bubbleA,
              child: Transform.scale(
                scale: .85 + .15 * bubbleA, alignment: Alignment.bottomCenter,
                child: _Bubble(text: text!, tailX: _cl(cx - bx, 18, bw - 18)),
              ),
            )),
          ),
      ]);
    });
  }
}

/// Ters sınırlarda (hi < lo) hata vermeyen sınırlama.
double _cl(double v, double lo, double hi) => hi < lo ? (lo + hi) / 2 : v.clamp(lo, hi);

class _Bubble extends StatelessWidget {
  final String text; final double tailX;
  const _Bubble({required this.text, required this.tailX});
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .96), borderRadius: BorderRadius.circular(16),
              boxShadow: const [BoxShadow(color: Color(0x331B3A5C), blurRadius: 14, offset: Offset(0, 5))]),
          child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F2236), height: 1.3)),
        ),
        SizedBox(height: 8, child: CustomPaint(painter: _TailPainter(tailX))),
      ]);
}

class _TailPainter extends CustomPainter {
  final double x;
  _TailPainter(this.x);
  @override
  void paint(Canvas c, Size s) {
    c.drawPath(Path()..moveTo(x - 7, 0)..lineTo(x + 1, s.height)..lineTo(x + 8, 0)..close(), Paint()..color = Colors.white.withValues(alpha: .96));
  }
  @override
  bool shouldRepaint(_TailPainter o) => o.x != x;
}

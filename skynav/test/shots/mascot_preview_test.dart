// Maskot önizlemesi: flutter test test/shots/mascot_preview_test.dart → /tmp/mascot/*.png
// (--dart-define=FRAMES=true ile kısa animasyon kareleri de çıkar)
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skynav/ui/mascot.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

Future<void> _snap(WidgetTester t, Widget w, Size size, String path, {double ratio = 2}) async {
  await t.binding.setSurfaceSize(size);
  t.view.devicePixelRatio = 1;
  final key = GlobalKey();
  await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false, home: w)));
  await t.pump();
  await t.runAsync(() async {
    final img = await (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: ratio);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(b!.buffer.asUint8List());
  });
}

const _cases = [(-2.0, 'Kardan adam', '3°\'nin altı'), (6.0, 'Eriyen kardan adam', '3–10°'), (15.0, 'Çamur adam', '10–20°'), (26.0, 'Güneş adam', '20° ve üstü')];

Widget _card(double temp, String name, String range, double time) => Container(
      width: 230, padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(28),
          boxShadow: const [BoxShadow(color: Color(0x141B3A5C), blurRadius: 24, offset: Offset(0, 10))]),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Mascot(temp: temp, size: 190, time: time),
        const SizedBox(height: 8),
        Text('${temp.round() < 0 ? '−' : ''}${temp.round().abs()}°', style: const TextStyle(fontFamily: 'Inter', fontSize: 30, fontWeight: FontWeight.w800, color: Color(0xFF0F2236))),
        Text(name, style: const TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF0F2236))),
        Text(range, style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF5B7088))),
      ]),
    );

void main() {
  testWidgets('maskot önizleme', (t) async {
    const d = '/usr/share/fonts/opentype/inter';
    await _font('Inter', ['$d/Inter-Regular.otf', '$d/Inter-SemiBold.otf', '$d/Inter-Bold.otf', '$d/Inter-ExtraBold.otf']);
    Directory('/tmp/mascot').createSync(recursive: true);
    Widget sheet(double time) => Scaffold(backgroundColor: const Color(0xFFF5F9FD), body: Center(child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (temp, name, range) in _cases) Padding(padding: const EdgeInsets.all(10), child: _card(temp, name, range, time)),
        ])));
    await _snap(t, sheet(1.0), const Size(1040, 420), '/tmp/mascot/sheet.png');
    for (final (temp, name, _) in _cases) {
      await _snap(t, Scaffold(backgroundColor: const Color(0xFFF5F9FD), body: Center(child: Mascot(temp: temp, size: 400, time: 1.0))), const Size(460, 560),
          '/tmp/mascot/${name.split(' ').first.toLowerCase()}.png', ratio: 1.5);
    }
    if (const bool.fromEnvironment('FRAMES')) {
      Directory('/tmp/mascot/frames').createSync(recursive: true);
      for (var f = 0; f < 72; f++) { await _snap(t, sheet(f / 24), const Size(1040, 420), '/tmp/mascot/frames/${f.toString().padLeft(3, '0')}.png', ratio: 1); }
    }
  });
}

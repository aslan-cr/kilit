import 'package:flutter/material.dart';
import '../services/store.dart';
import 'bento.dart';
import 'theme.dart';

/// Ana ekran görünümü (Ayarlar > Görünüm > Sade ana ekran). Varsayılan: sade.
class HomePrefs {
  static bool get simple { try { return Store.prefs.get('simple_home', defaultValue: true) == true; } catch (_) { return true; } }
  static Future<void> setSimple(bool v) => Store.put('simple_home', v);
  static bool get detailsOpen { try { return Store.prefs.get('details_open', defaultValue: false) == true; } catch (_) { return false; } }
  static Future<void> setDetailsOpen(bool v) => Store.put('details_open', v);
}

/// "Tüm ayrıntılar": teknik ölçümler tek düğmenin arkasında (açık/kapalı hâli hatırlanır).
class MoreDetails extends StatefulWidget {
  final List<Widget> children;
  const MoreDetails({super.key, required this.children});
  @override
  State<MoreDetails> createState() => _MoreDetailsState();
}

class _MoreDetailsState extends State<MoreDetails> {
  late bool _open = HomePrefs.detailsOpen;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Bento(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          onTap: () { setState(() => _open = !_open); HomePrefs.setDetailsOpen(_open); },
          child: Semantics(button: true, expanded: _open, child: Row(children: [
            Container(width: 40, height: 40, decoration: const BoxDecoration(color: kBentoBlue, shape: BoxShape.circle),
                child: const Icon(Icons.tune_rounded, color: kAccent, size: 21)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_open ? 'Ayrıntıları gizle' : 'Tüm ayrıntılar', style: T.body.copyWith(fontWeight: FontWeight.w800)),
              Text('Nem, basınç, Ay, toprak, donma seviyesi ve daha fazlası', maxLines: 2, overflow: TextOverflow.ellipsis, style: T.small.copyWith(fontSize: 12.5)),
            ])),
            AnimatedRotation(turns: _open ? .5 : 0, duration: const Duration(milliseconds: 220), child: const Icon(Icons.expand_more_rounded, color: kInkSoft, size: 28)),
          ])),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic, alignment: Alignment.topCenter,
          child: _open ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children) : const SizedBox(width: double.infinity),
        ),
      ]);
}

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/place_catalog.dart';
import '../services/audio_service.dart';
import '../services/location_service.dart';
import '../services/weather_repository.dart';
import 'theme.dart';

/// Türe göre simge ve renk.
(IconData, Color) placeIcon(PlaceKind k) => switch (k) {
      PlaceKind.city || PlaceKind.district => (Icons.location_city_rounded, kAccent),
      PlaceKind.town => (Icons.holiday_village_rounded, kAccent),
      PlaceKind.quarter => (Icons.home_work_rounded, const Color(0xFF4F6BED)),
      PlaceKind.village => (Icons.holiday_village_rounded, const Color(0xFF5A9A2E)),
      PlaceKind.hamlet => (Icons.cottage_rounded, const Color(0xFF8D6E63)),
      PlaceKind.peak => (Icons.landscape_rounded, const Color(0xFF6B5B95)),
      PlaceKind.yayla => (Icons.grass_rounded, kGood),
      PlaceKind.water => (Icons.water_rounded, const Color(0xFF1E9C9C)),
      PlaceKind.nature => (Icons.park_rounded, const Color(0xFF3F8F4F)),
      PlaceKind.history => (Icons.castle_rounded, const Color(0xFFB0773A)),
      PlaceKind.locality => (Icons.place_rounded, const Color(0xFF7D8B6A)),
      PlaceKind.ski => (Icons.downhill_skiing_rounded, kSnow),
      PlaceKind.airport => (Icons.flight_rounded, kInkSoft),
    };

/// Kahramanmaraş rehberinin bölümleri.
enum GuideCat {
  centers('İlçe ve beldeler', Icons.location_city_rounded, kAccent, {PlaceKind.city, PlaceKind.district, PlaceKind.town}),
  settlements('Mahalle ve köyler', Icons.holiday_village_rounded, Color(0xFF5A9A2E), {PlaceKind.quarter, PlaceKind.village, PlaceKind.hamlet}),
  peaks('Dağlar', Icons.landscape_rounded, Color(0xFF6B5B95), {PlaceKind.peak}),
  yaylas('Yaylalar', Icons.grass_rounded, kGood, {PlaceKind.yayla}),
  waters('Göller ve barajlar', Icons.water_rounded, Color(0xFF1E9C9C), {PlaceKind.water}),
  nature('Doğa ve gezi', Icons.park_rounded, Color(0xFF3F8F4F), {PlaceKind.nature, PlaceKind.history, PlaceKind.locality, PlaceKind.airport}),
  ski('Kayak', Icons.downhill_skiing_rounded, kSnow, {PlaceKind.ski});

  final String label; final IconData icon; final Color color; final Set<PlaceKind> kinds;
  const GuideCat(this.label, this.icon, this.color, this.kinds);
}

/// Yer rehberi: Kahramanmaraş'ın her yeri ya da ([ski]) Türkiye'nin kayak merkezleri. İnternetsiz.
/// Dokununca o yerin havası açılır; Yerlerim'den açıldıysa ([add]) yer kaydedilir ve `true` ile döner.
class PlaceGuideScreen extends StatefulWidget {
  final bool ski, add;
  final GeoPoint2? here;
  /// Test için hazır katalog.
  final List<CatalogPlace>? places;
  /// Açılışta seçili bölüm (boşsa genel bakış).
  final GuideCat? initial;
  const PlaceGuideScreen({super.key, this.ski = false, this.add = false, this.here, this.places, this.initial});
  @override
  State<PlaceGuideScreen> createState() => _PlaceGuideScreenState();
}

class _PlaceGuideScreenState extends State<PlaceGuideScreen> {
  List<CatalogPlace>? _all;
  final _q = TextEditingController();
  GuideCat? _cat;
  final Set<String> _open = {};

  @override
  void initState() {
    super.initState();
    _cat = widget.initial;
    void take(List<CatalogPlace> v) {
      _all = [for (final p in v) if (widget.ski ? p.kind == PlaceKind.ski : p.km) p];
      // Kahramanmaraş'taysan bulunduğun ilçe açık gelsin
      final h = widget.here;
      if (h != null && !widget.ski) {
        CatalogPlace? best; var bd = 25.0;
        for (final p in _all!) {
          if (p.kind != PlaceKind.quarter && p.kind != PlaceKind.village) continue;
          final d = PlaceCatalog.km(h.lat, h.lon, p.lat, p.lon);
          if (d < bd) { bd = d; best = p; }
        }
        if (best != null) _open.add(best.area);
      }
    }
    if (widget.places != null) {
      take(widget.places!);
    } else {
      PlaceCatalog.load().then((v) { if (mounted) setState(() => take(v)); });
    }
  }

  @override
  void dispose() { _q.dispose(); super.dispose(); }

  Future<void> _pick(CatalogPlace p) async {
    Sfx.tap();
    if (widget.add) {
      await LocationService.savePlace(p.point);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${p.name} kaydedildi kanki.')));
      Navigator.pop(context, true);
      return;
    }
    WeatherController.I.setPlace(p.point);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _save(CatalogPlace p) async {
    Sfx.tap();
    await LocationService.savePlace(p.point);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${p.name} Yerlerim\'e kaydedildi kanki.')));
  }

  double? _dist(CatalogPlace p) => widget.here == null ? null : PlaceCatalog.km(widget.here!.lat, widget.here!.lon, p.lat, p.lon);

  Widget _row(CatalogPlace p, {bool showKm = false, bool withArea = true}) {
    final (icon, color) = placeIcon(p.kind);
    final d = showKm ? _dist(p) : null;
    return InkWell(
      onTap: () => _pick(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(children: [
          IconBadge(icon, color: color, size: 40),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.body.copyWith(fontWeight: FontWeight.w700, height: 1.25)),
            Text([p.describe(withArea: withArea), if (d != null) '${d.round()} km'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(fontSize: 12.5)),
          ])),
          if (widget.add)
            const Icon(Icons.add_location_alt_outlined, color: kAccent)
          else
            IconButton(icon: const Icon(Icons.bookmark_add_outlined, color: kAccent), tooltip: 'Yerlerim\'e kaydet', onPressed: () => _save(p)),
        ]),
      ),
    );
  }

  Widget _groupHead(String title, int n, bool open, VoidCallback onTap) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Row(children: [
            Expanded(child: Text(title, style: T.h2.copyWith(fontSize: 16.5))),
            Text('$n', style: T.small.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 4),
            Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: kInkSoft),
          ]),
        ),
      );

  /// Görünür satırlar (başlıklar + yerler): ListView.builder ile çizilir.
  List<Widget> _rows() {
    final all = _all!;
    final q = _q.text.trim();
    if (q.length >= 2) {
      final among = _cat == null ? all : [for (final p in all) if (_cat!.kinds.contains(p.kind)) p];
      final r = PlaceCatalog.search(q, near: widget.here, limit: 80, among: among);
      if (r.isEmpty) return [Padding(padding: const EdgeInsets.all(20), child: Text('"$q" bulunamadı.', style: T.small))];
      return [for (final p in r) _row(p, showKm: widget.ski)];
    }
    if (widget.ski) return _skiRows(all);
    if (_cat == null) return [_overview(all)];
    final list = [for (final p in all) if (_cat!.kinds.contains(p.kind)) p];
    switch (_cat!) {
      case GuideCat.centers:
        list.sort((a, b) => a.kind.index != b.kind.index ? a.kind.index - b.kind.index : PlaceCatalog.compareTr(a.name, b.name));
        return [for (final p in list) _row(p)];
      case GuideCat.peaks:
        list.sort((a, b) => (b.ele ?? 0).compareTo(a.ele ?? 0));
        return [for (final p in list) _row(p)];
      default:
        if (list.length <= 40) {
          list.sort((a, b) => PlaceCatalog.compareTr(a.name, b.name));
          return [for (final p in list) _row(p)];
        }
        // ilçelere göre gruplu (dokununca açılır)
        final by = <String, List<CatalogPlace>>{};
        for (final p in list) { (by[p.area] ??= []).add(p); }
        final areas = by.keys.toList()..sort(PlaceCatalog.compareTr);
        return [
          for (final a in areas) ...[
            _groupHead(a, by[a]!.length, _open.contains(a), () => setState(() => _open.contains(a) ? _open.remove(a) : _open.add(a))),
            if (_open.contains(a)) for (final p in by[a]!..sort((x, y) => PlaceCatalog.compareTr(x.name, y.name))) _row(p, withArea: false),
          ],
        ];
    }
  }

  /// Kayak: en yakın üç merkez, sonra illere göre.
  List<Widget> _skiRows(List<CatalogPlace> all) {
    final out = <Widget>[];
    if (widget.here != null && all.length > 3) {
      final near = [...all]..sort((a, b) => _dist(a)!.compareTo(_dist(b)!));
      out.add(Padding(padding: const EdgeInsets.only(top: 6, bottom: 2), child: Text('SANA EN YAKIN', style: T.label)));
      for (final p in near.take(3)) { out.add(_row(p, showKm: true)); }
    }
    final by = <String, List<CatalogPlace>>{};
    for (final p in all) { (by[p.area] ??= []).add(p); }
    final cities = by.keys.toList()..sort(PlaceCatalog.compareTr);
    for (final c in cities) {
      out.add(Padding(padding: const EdgeInsets.only(top: 16, bottom: 2), child: Text(c.replaceAll('i', 'İ').toUpperCase(), style: T.label)));
      for (final p in by[c]!..sort((a, b) => PlaceCatalog.compareTr(a.name, b.name))) { out.add(_row(p, showKm: true, withArea: false)); }
    }
    return out;
  }

  /// Kahramanmaraş açılışı: bölümler ve sayıları.
  Widget _overview(List<CatalogPlace> all) {
    int n(GuideCat c) => all.where((p) => c.kinds.contains(p.kind)).length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 12) / 2;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final c in GuideCat.values)
            if (n(c) > 0)
              SizedBox(width: w, child: Material(
                color: c.color.withValues(alpha: .09), borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () { Sfx.tap(); setState(() => _cat = c); },
                  child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(c.icon, color: c.color, size: 28),
                    const SizedBox(height: 10),
                    Text(PlaceCatalog.meters(n(c).toDouble()), style: T.num.copyWith(color: c.color)),
                    Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body.copyWith(fontWeight: FontWeight.w700)),
                  ])),
                ),
              )),
        ]);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final title = widget.ski ? 'Kayak merkezleri' : 'Kahramanmaraş';
    final intro = widget.ski
        ? 'Türkiye\'nin ${all?.length ?? ''} kayak merkezi. Dokun: merkezin havası (pist altında).'
        : 'İlçeler, mahalle ve köyler, dağlar, yaylalar, göller… Dokun: o yerin havası.';
    final rows = all == null ? const <Widget>[] : _rows();
    return Scaffold(
      backgroundColor: kIce,
      appBar: AppBar(title: Text(widget.add ? '$title · yer ekle' : title)),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(intro, style: T.small),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _q, textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: widget.ski ? 'Merkez ya da il ara…' : 'Mahalle, köy, dağ, yayla ara…', prefixIcon: const Icon(Icons.search),
                      filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                      suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_q.clear)),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (!widget.ski) ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                      Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Text('Hepsi'), selected: _cat == null, showCheckmark: false,
                          onSelected: (_) => setState(() => _cat = null))),
                      for (final c in GuideCat.values)
                        if (all.any((p) => c.kinds.contains(p.kind)))
                          Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
                            avatar: Icon(c.icon, size: 18, color: c.color), label: Text(c.label), selected: _cat == c, showCheckmark: false,
                            onSelected: (_) => setState(() => _cat = _cat == c ? null : c))),
                    ])),
                  ],
                ]),
              ),
              Expanded(child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(18, 0, 12, 40),
                itemCount: rows.length,
                itemBuilder: (_, i) => rows[i],
              )),
            ]),
    );
  }
}

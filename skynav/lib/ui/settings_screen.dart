import 'gpu.dart';
import 'whats_new.dart';
import 'plain.dart';
import 'mascot_stroll.dart';
import 'home_prefs.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import '../data/policy_text.dart';
import '../pro/pro_service.dart';
import '../services/google_weather.dart';
import '../services/account_service.dart';
import '../services/auth_service.dart';
import '../services/cloud_backup.dart';
import '../services/store.dart';
import '../services/weather_repository.dart';
import '../widgets/widget_service.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, MethodChannel;
import '../services/icon_service.dart';
import '../services/notify_service.dart';
import '../services/shared_state.dart';
import 'badges_screen.dart';
import 'paywall.dart';
import 'theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  String _ver = '';
  int _taps = 0;
  bool _devUnlocked = Store.prefs.get('dev_unlocked', defaultValue: false) as bool;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((p) { if (mounted) setState(() => _ver = '${p.version}+${p.buildNumber}'); });
    WidgetsBinding.instance.addObserver(this);
    _readBg();
  }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }

  void _tapVersion() async {
    _taps++;
    if (_taps >= 7 && !_devUnlocked) {
      _devUnlocked = true; await Store.put('dev_unlocked', true);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geliştirici modu açıldı.')));
    }
    setState(() {});
  }

  /// Sabah özetinin geleceği saat (arka plan görevi en geç ~15 dk gecikmeyle gönderir).
  Future<void> _pickBriefHour() async {
    final cur = SharedState.cached?.getInt('sn_brief_hour') ?? 7;
    final h = await showModalBottomSheet<int>(context: context, showDragHandle: true, builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Sabah özeti saati', style: T.h2),
        const SizedBox(height: 12),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final x in const [6, 7, 8, 9]) ChoiceChip(label: Text('${x.toString().padLeft(2, '0')}:00'), selected: x == cur, onSelected: (_) => Navigator.pop(ctx, x)),
        ]),
      ]),
    ));
    if (h == null) return;
    final p = await SharedState.get();
    await p.setInt('sn_brief_hour', h);
    if (mounted) setState(() {});
  }

  Widget _tile(IconData icon, Color color, String title, {String? sub, Widget? trailing, VoidCallback? onTap}) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        leading: IconBadge(icon, color: color, size: 38),
        title: Text(title, style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15, color: kInk)),
        subtitle: sub == null ? null : Text(sub, style: T.small.copyWith(fontSize: 12.5)),
        trailing: trailing ?? (onTap != null ? const Icon(Icons.chevron_right_rounded, color: kInkFaint) : null),
        onTap: onTap,
      );

  /// Maskotun sana hitap ettiği ad (boş bırakılırsa hitapsız konuşur).
  Future<void> _editMascotName() async {
    final ctl = TextEditingController(text: MascotPrefs.name);
    final v = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: const Text('Maskot sana nasıl seslensin?'),
      content: TextField(controller: ctl, autofocus: true, maxLength: 20, textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Adın (boş bırakabilirsin)')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Vazgeç')),
        TextButton(onPressed: () => Navigator.pop(c, ctl.text), child: const Text('Kaydet')),
      ],
    ));
    if (v == null) return;
    await MascotPrefs.setName(v);
    if (mounted) setState(() {});
  }

  /// Hesap silme: açık uyarı → Google ile onay → sil → sonuç.
  Future<void> _deleteAccount() async {
    Widget line(String t) => Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 7), child: Icon(Icons.circle, size: 5, color: kInkSoft)),
          const SizedBox(width: 8),
          Expanded(child: Text(t, style: T.small.copyWith(color: kInk))),
        ]));
    final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Hesabın silinsin mi?'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Bu işlem geri alınamaz. Kalıcı olarak silinecekler:', style: T.body.copyWith(fontSize: 14.5)),
        line('Google ile açılan SkyNav hesabın'),
        line('Pro hakların, ödüllerin ve davet kredilerin'),
        line('Buluttaki yedeğin: kayıtlı yerler, rozetler, kapsüller, ayarlar'),
        const SizedBox(height: 10),
        Text('Google Play\'den Pro satın aldıysan, aynı Gmail ile yeniden girip "Satın alımları geri yükle" ile geri getirebilirsin. '
            'Bu telefondaki veriler kalır. Kötüye kullanımı önlemek için cihaz özeti ve kullanılmış davet kodları saklanır.', style: T.small.copyWith(fontSize: 12.5)),
        const SizedBox(height: 10),
        Text('Onaylamak için Google hesabını bir kez daha seçeceksin.', style: T.small.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kalıcı olarak sil', style: TextStyle(color: kDanger, fontWeight: FontWeight.w700))),
      ],
    ));
    if (yes != true || !mounted) return;
    showDialog<void>(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    final err = await AccountService.deleteAccount();
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    await ProService.I.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Hesabın ve buluttaki verilerin silindi.')));
    setState(() {});
  }

  static String _ago(DateTime? t) {
    if (t == null) return 'henüz yok';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'az önce';
    if (d.inHours < 1) return '${d.inMinutes} dk önce';
    if (d.inDays < 1) return '${d.inHours} saat önce';
    return '${d.inDays} gün önce';
  }

  /// Bulut yedeği: Gmail ile girişliyken yerler, rozetler, kapsüller ve ayarlar hesaba yedeklenir.
  Widget _backupGroup(bool signedIn) {
    if (!signedIn) {
      return _group([
        _tile(Icons.cloud_outlined, kAccent, 'Bulut yedeği',
            sub: 'Gmail ile giriş yaparsan kayıtlı yerlerin, rozetlerin, zaman kapsüllerin ve ayarların hesabına yedeklenir. Uygulamayı silip yüklesen ya da telefon değiştirsen aynı Gmail ile girince geri gelir.'),
      ]);
    }
    final on = CloudBackup.enabled;
    void say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    return _group([
      _tile(Icons.cloud_done_outlined, kAccent, 'Bulut yedeği',
          sub: on ? 'Açık · son yedek ${_ago(CloudBackup.lastBackup)}. Yerler, rozetler, kapsüller ve ayarlar; uygulamadan çıkınca kendiliğinden yedeklenir.' : 'Kapalı: veriler yalnızca bu telefonda.',
          trailing: Switch(value: on, onChanged: (v) async { await CloudBackup.setEnabled(v); if (mounted) setState(() {}); })),
      if (on) _tile(Icons.backup_outlined, kGood, 'Şimdi yedekle', onTap: () async {
        final ok = await CloudBackup.backupNow(force: true);
        if (!mounted) return;
        say(ok ? 'Yedeklendi.' : 'Yedeklenemedi; internete bağlanınca tekrar dene.');
        setState(() {});
      }),
      _tile(Icons.cloud_download_outlined, kAccent, 'Yedekten geri getir', sub: 'Buluttakini bu telefondakiyle birleştirir; hiçbir şey silinmez', onTap: () async {
        final r = await CloudBackup.restoreIfNeeded(force: true);
        if (!mounted) return;
        say(r == null ? (CloudBackup.lastOk ? 'Bulutta yedek yok; her şey bu telefonda.' : 'İnternete ulaşılamadı; sonra tekrar dene.') : r.any ? r.text : 'Her şey zaten güncel.');
        setState(() {});
      }),
      _tile(Icons.delete_outline_rounded, kDanger, 'Buluttaki yedeği sil', sub: 'Telefondaki veriler kalır; yedekleme kapanır', onTap: () async {
        final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
          title: const Text('Buluttaki yedek silinsin mi?'),
          content: const Text('Telefondaki verilerin kalır. Uygulamayı silersen bu veriler geri getirilemez.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil', style: TextStyle(color: kDanger))),
          ],
        ));
        if (yes != true) return;
        final ok = await CloudBackup.deleteCloud();
        if (!mounted) return;
        say(ok ? 'Buluttaki yedek silindi.' : 'Silinemedi; internete bağlanınca tekrar dene.');
        setState(() {});
      }),
    ]);
  }

  Widget _group(List<Widget> kids) {
    final out = <Widget>[];
    for (var i = 0; i < kids.length; i++) { if (i > 0) out.add(const Divider(height: 1, indent: 66)); out.add(kids[i]); }
    return Glass(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: out));
  }

  /// Pil optimizasyonundan muaf mı (null: bilinmiyor). Ayarlardan dönünce yeniden okunur.
  bool? _bgFree;
  Future<void> _readBg() async {
    try { final v = await const MethodChannel('skynav/native').invokeMethod<bool>('batteryUnrestricted'); if (mounted) setState(() => _bgFree = v); } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) _readBg(); }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.user;
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 28), children: [
        Glass(child: Row(children: [
          CircleAvatar(radius: 26, backgroundColor: kAccent.withValues(alpha: .12),
              child: Text((user?.email ?? '?').substring(0, 1).toUpperCase(), style: const TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w800, color: kAccent))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(user?.email ?? 'Giriş yapılmadı', style: T.body.copyWith(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Pill(ProService.I.state.label, color: ProService.I.state.isPro ? kPro : kInkSoft, icon: Icons.workspace_premium_rounded),
          ])),
          user == null
              ? FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42)), onPressed: () async {
                  final u = await AuthService.signInWithGoogle();
                  if (u != null) { await ProService.I.onSignedIn(); CloudBackup.announce(await CloudBackup.restoreIfNeeded()); }
                  if (mounted) setState(() {});
                }, child: const Text('Giriş'))
              : TextButton(onPressed: () async { await CloudBackup.backupNow(); await AuthService.signOut(); if (mounted) setState(() {}); }, child: const Text('Çıkış')),
        ])),
        const SizedBox(height: 12),
        _backupGroup(user != null),

        const SectionLabel('SkyNav Pro'),
        _group([
          _tile(Icons.workspace_premium_rounded, kPro, 'Pro & arkadaş indirimi', sub: 'Paketler, davet kodun, indirim durumu', onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Paywall()))),
          _tile(Icons.emoji_events_rounded, kWarn, 'Rozetler & kar yarışı', onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BadgesScreen()))),
        ]),

        const SectionLabel('Görünüm'),
        _group([
          _tile(Icons.record_voice_over_outlined, kGood, 'Anlaşılır dil', sub: 'Bilimsel terimler herkesin anlayacağı dile döner: hPa → hava basıncı, CAPE → gök gürültüsü riski, m/s → km/s',
              trailing: Switch(value: Plain.on, onChanged: (v) async { await Plain.set(v); setState(() {}); })),
          _tile(Icons.dashboard_customize_outlined, kAccent, 'Sade ana ekran',
              sub: 'Açıkken ana ekranda günlük bilgiler görünür; nem, basınç, toprak gibi teknik ölçümler "Tüm ayrıntılar" düğmesinin altındadır',
              trailing: Switch(value: HomePrefs.simple, onChanged: (v) async { await HomePrefs.setSimple(v); setState(() {}); })),
          _tile(Icons.ac_unit_rounded, kSnow, 'Maskot',
              sub: 'Ana ekranda dağların üstünde dolaşır, havayı ${MascotPrefs.name.isEmpty ? 'söyler' : '"${MascotPrefs.name}" diye seslenerek söyler'} · adını değiştirmek için dokun',
              onTap: _editMascotName,
              trailing: Switch(value: MascotPrefs.enabled, onChanged: (v) async { await MascotPrefs.setEnabled(v); setState(() {}); })),
        ]),

        const SectionLabel('Bildirimler'),
        _group([
          _tile(Icons.battery_charging_full_rounded, _bgFree == true ? kGood : kWarn, 'Arka planda güncelleme',
              sub: _bgFree == true
                  ? 'Açık: widget\'lar, logo ve bildirimler uygulama kapalıyken de 15 dakikada bir güncellenir'
                  : 'Telefon pil tasarrufu için SkyNav\'ı durdurabilir; widget ve logo güncellenmeyebilir. Dokun, SkyNav için "Kısıtlama yok / optimize etme" seç',
              onTap: () async {
                try { await const MethodChannel('skynav/native').invokeMethod('batterySettings'); } catch (_) {}
              }),
          _tile(Icons.notifications_active_outlined, kDanger, 'Hava uyarıları', sub: 'Fırtına, buzlanma, yoğun kar, tipi · arka planda 15 dakikada bir',
              trailing: Switch(value: SharedState.cached?.getBool('sn_alerts_off') != true, onChanged: (v) async {
                final p = await SharedState.get();
                await p.setBool('sn_alerts_off', !v);
                if (v) await Notify.requestPermission();
                setState(() {});
              })),
          _tile(Icons.umbrella_rounded, kSnow, 'Yağış geliyor bildirimi', sub: 'Yağmur ya da kar 30 dakika içinde başlayacaksa haber verir',
              trailing: Switch(value: SharedState.cached?.getBool('sn_rainsoon_off') != true, onChanged: (v) async {
                final p = await SharedState.get();
                await p.setBool('sn_rainsoon_off', !v);
                if (v) await Notify.requestPermission();
                setState(() {});
              })),
          _tile(Icons.auto_awesome, kPro, 'Gökyüzü olayları', sub: 'Meteor yağmuru tepe gecesi ve Türkiye\'den görülen tutulmalar (akşam bildirimi)',
              trailing: Switch(value: SharedState.cached?.getBool('sn_sky_off') != true, onChanged: (v) async {
                final p = await SharedState.get();
                await p.setBool('sn_sky_off', !v);
                if (v) await Notify.requestPermission();
                setState(() {});
              })),
          _tile(Icons.local_florist_rounded, kGood, 'Bahçe don uyarısı', sub: 'Ilık günlerden sonra gece don bekleniyorsa akşam haber: fidanlarını koru',
              trailing: Switch(value: SharedState.cached?.getBool('sn_frost_off') != true, onChanged: (v) async {
                final p = await SharedState.get();
                await p.setBool('sn_frost_off', !v);
                if (v) await Notify.requestPermission();
                setState(() {});
              })),
          _tile(Icons.wb_twilight_rounded, kSun, 'Sabah özeti',
              sub: 'Her sabah ${(SharedState.cached?.getInt('sn_brief_hour') ?? 7).toString().padLeft(2, '0')}:00 civarı: bugünün havası ve kısa öneri · saati değiştirmek için dokun',
              onTap: _pickBriefHour,
              trailing: Switch(value: SharedState.cached?.getBool('sn_brief_off') != true, onChanged: (v) async {
                final p = await SharedState.get();
                await p.setBool('sn_brief_off', !v);
                if (v) await Notify.requestPermission();
                setState(() {});
              })),
        ]),

        const SectionLabel('Güncelleme & widget'),
        _group([
          if (GoogleWeather.I.available)
            _tile(Icons.travel_explore_rounded, kAccent, 'Google hava verisi', sub: 'Google tahmini de ortalamaya katılır (6. kaynak)',
                trailing: Switch(value: GoogleWeather.userOn, onChanged: (v) async { await GoogleWeather.setUserOn(v); setState(() {}); WeatherController.I.refresh(force: true); })),
          _tile(Icons.bolt_rounded, kWarn, 'Turbo mod (1 dk)', sub: 'Kapalıyken pil dostu: 15 dakikada bir · Pro',
              trailing: Switch(value: WeatherController.I.turbo, onChanged: (v) { if (ProService.I.state.isPro) { setState(() => WeatherController.I.turbo = v); } else { Navigator.push(context, MaterialPageRoute(builder: (_) => const Paywall())); } })),
          _tile(Icons.auto_awesome_rounded, kAccent, 'Dinamik ikon', sub: 'Uygulama ikonu havaya göre değişir · uygulamadan çıkınca uygulanır',
              trailing: Switch(value: IconService.enabled, onChanged: (v) async { await IconService.setEnabled(v); setState(() {}); })),
          _tile(Icons.speed_rounded, kGood, 'Hız & yol widget’ı', sub: 'Görünür bildirimle canlı GPS hızı · Pro',
              trailing: Switch(value: WidgetService.speedTracking, onChanged: (v) async { if (!ProService.I.state.isPro) { Navigator.push(context, MaterialPageRoute(builder: (_) => const Paywall())); return; } if (v) { await WidgetService.startSpeedTracking(); } else { await WidgetService.stopSpeedTracking(); } setState(() {}); })),
        ]),

        const SectionLabel('Hakkında'),
        _group([
          _tile(Icons.new_releases_outlined, kAccent, 'Yenilikler', sub: 'Son sürümlerde gelenler', onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WhatsNew()))),
        ]),

        const SectionLabel('Gizlilik & izinler'),
        _group([
          _tile(Icons.privacy_tip_outlined, kInkSoft, 'Gizlilik Politikası', onTap: () => _show('Gizlilik Politikası', privacyText)),
          _tile(Icons.gavel_rounded, kInkSoft, 'Kullanım Şartları', onTap: () => _show('Kullanım Şartları', termsText)),
          _tile(Icons.shield_outlined, kInkSoft, 'Veri Kullanımı & İzinler', onTap: () => _show('Veri Kullanımı & İzinler', dataText)),
          _tile(Icons.app_settings_alt_outlined, kAccent, 'Uygulama izinlerini değiştir', onTap: openAppSettings),
          _tile(Icons.copyright_rounded, kInkSoft, 'Kaynaklar ve lisanslar', sub: 'Ay haritası, yıldızlar, doğa sesleri, yazı tipi, haritalar', onTap: () => _show('Kaynaklar ve lisanslar', creditsText)),
          if (AuthService.user != null)
            _tile(Icons.person_remove_outlined, kDanger, 'Hesabımı ve verilerimi sil', sub: 'Hesabın, Pro hakların ve buluttaki yedeğin kalıcı silinir', onTap: _deleteAccount),
        ]),

        if (_devUnlocked) ...[
          const SectionLabel('Geliştirici'),
          Glass(tint: const Color(0xFFFFF3E0), child: Row(children: [
            const IconBadge(Icons.developer_mode_rounded, color: kWarn, size: 40), const SizedBox(width: 12),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Geliştirici Modu: Tüm Pro Özellikleri Ücretsiz Kilitsiz', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, color: kInk)),
              Text('Açıkken Pro sonsuza dek açık; lansman ödül sayacından düşmez.', style: T.small),
            ])),
            Switch(value: ProService.I.devMode, onChanged: (v) async { await ProService.I.setDevMode(v); setState(() {}); }),
          ])),
        ],
        const SectionLabel('Tanılama'),
        Builder(builder: (_) {
          final p = SharedState.cached;
          final err = p?.getString('sn_last_error');
          final t = p?.getInt('sn_last_error_t');
          return Glass(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconBadge(err == null ? Icons.check_circle_outline_rounded : Icons.bug_report_outlined, color: err == null ? kGood : kWarn, size: 38),
              const SizedBox(width: 12),
              Expanded(child: Text(err == null ? 'Kayıtlı hata yok' : 'Son hata · ${DateTime.fromMillisecondsSinceEpoch(t ?? 0).toString().substring(0, 16)}', style: T.body.copyWith(fontWeight: FontWeight.w700))),
            ]),
            if (err != null) ...[
              const SizedBox(height: 10),
              Text(err.split('\n').take(4).join('\n'), style: T.small.copyWith(fontSize: 11.5), maxLines: 6, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Row(children: [
                TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: err)), icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('Kopyala')),
                TextButton(onPressed: () async { await p!.remove('sn_last_error'); setState(() {}); }, child: const Text('Temizle')),
              ]),
            ],
            const SizedBox(height: 4),
            Text('İkon: ${p?.getString('sn_icon_key') ?? 'kar (varsayılan)'} · bekleyen: ${p?.getString('sn_icon_pending') ?? '-'}', style: T.small.copyWith(fontSize: 11.5)),
            Text(Gpu.summary, style: T.small.copyWith(fontSize: 11.5)),
          ]));
        }),
        const SizedBox(height: 18),
        Center(child: GestureDetector(onTap: _tapVersion, child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const Icon(Icons.ac_unit_rounded, color: kInkFaint, size: 20),
          const SizedBox(height: 4),
          Text('SkyNav $_ver', style: T.small),
        ])))),
      ]),
    );
  }

  void _show(String t, String body) => showModalBottomSheet(context: context, isScrollControlled: true, builder: (_) => DraggableScrollableSheet(
      expand: false, initialChildSize: .8, builder: (_, c) => ListView(controller: c, padding: const EdgeInsets.fromLTRB(24, 0, 24, 32), children: [Text(t, style: T.h1), const SizedBox(height: 14), Text(body, style: T.body)])));
}

/// Üçüncü taraf içerikler ve lisansları (CC BY gibi lisanslar kaynak gösterilmesini ister).
const creditsText = '''Ay görüntüsü: Solar System Scope (solarsystemscope.com) Ay dokusu, NASA Lunar Reconnaissance Orbiter (LRO) verisine dayanır. Lisans: CC BY 4.0. Uygulamada küreye sarılıp gerçek evreye göre aydınlatılır.

Doğa sesleri: Freesound.org kullanıcıları ali-k, greysound, florianreichelt, cagancelik. Lisans: CC0 (kamu malı). Gerçek kayıtlardır, sentetik ses yoktur.

Yıldızlar: Yale Parlak Yıldız Kataloğu, 5. baskı (Hoffleit & Warren 1991, Harvard/CDS), kamu malı. Ana sahnedeki yıldızlar ve gezegenler o an gökte gerçekten bulundukları yerde ve parlaklıkta çizilir.

Yazı tipi: Inter, Rasmus Andersson. Lisans: SIL Open Font License 1.1.

Haritalar ve uydu: OpenStreetMap katkıcıları (ODbL). Canlı uydu görüntüsü: EUMETSAT Meteosat product 2026 (Meteosat MTG GeoColour, EUMETView; CC BY 4.0). Yedek uydu görüntüsü: NASA GIBS / NASA EOSDIS (VIIRS NOAA-20). Radar: RainViewer.

Hava kalitesi: Copernicus Atmosfer İzleme Servisi (CAMS) tahmini, Open-Meteo Air Quality API üzerinden; endeks: Avrupa Hava Kalitesi İndeksi (EEA), sınırlar: DSÖ 2021.

İklim normalleri ve rekorlar: Copernicus ERA5 yeniden analizi (ECMWF), Open-Meteo Historical Weather API üzerinden (CC BY 4.0), son 30 yıl. Bu kış kar: Open-Meteo Historical Forecast API.

Hava verisi: Open-Meteo (CC BY 4.0). Sıcaklık, yağış ve kar tahmini ECMWF IFS, DWD ICON, NOAA GFS, CMC GEM, UK Met Office (UKMO) ve Météo-France modelleriyle Open-Meteo'nun bölgeye en uygun model seçiminin ağırlıklı ortalamasıdır; yağış ve kar ihtimali ile olası kar aralığı Open-Meteo topluluk (ensemble) tahmininden (ECMWF, NOAA GEFS, DWD ICON). Kar mı yağmur mu: yerin gerçek yüksekliğindeki sıcaklık ve nemle (Jennings ve ark., 2018, Nature Communications 9, 1148) ve modellerin kendi kar/yağmur ayrımıyla hesaplanır; katsayılar Türkiye havalimanlarının geçmiş METAR gözlemleriyle (Iowa Environmental Mesonet arşivi) ayarlandı. Kar kalınlığı sıcaklığa bağlı kar yoğunluğuyla bulunur. Google Weather API (Google Maps Platform; anahtar tanımlıysa): Source: Includes weather data from Google. Anlık sıcaklık, yakındaki havalimanı ölçümüyle (NOAA Aviation Weather Center, METAR) yükseklik farkı hesaba katılarak düzeltilir. Havalimanı ölçümleri NOAA Aviation Weather Center, uzay havası NOAA SWPC. Uçaklar: OpenSky Network. Uydular: CelesTrak. Yol tarifi: OSRM. Yer arama: Photon (komoot), Overpass API (OpenStreetMap). Yer rehberi (Kahramanmaraş'ın yerleri ve Türkiye'nin kayak merkezleri, internetsiz): OpenStreetMap katkıcıları (ODbL), GeoNames (CC BY 4.0), Wikidata (CC0) ve Vikipedi (CC BY-SA 4.0); yükseklikler OpenStreetMap, Copernicus DEM (Open-Meteo Elevation API) ve GeoNames (SRTM).

Uçak tipi ve tescil bilgisi: OpenSky Network uçak veritabanı ve hexdb.io (dokunulan uçak için sorgulanır).
Bahçe & tarla: sulama hesabı FAO-56 Hargreaves yöntemiyle (Allen ve ark., 1998, FAO Sulama ve Drenaj Yayını 56); toprak sıcaklıkları Open-Meteo tahmininden. Çimlenme sıcaklıkları genel kabul gören yaklaşık değerlerdir.
Bulutlar, dağlar ve gökyüzü uygulamanın kendi kodu ile çizilir.''';

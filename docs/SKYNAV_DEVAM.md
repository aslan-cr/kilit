# SkyNav — devir notu (yeni oturum buradan devam etsin)

Kullanıcı (RSA): Türkçe, kısa ve samimi konuş; teknik değil, tasarıma çok önem veriyor. Uzun açıklama istemiyor ("direk yap").
Çalışma dalı: `ccr-dd18a72f-iray62` (aslan-cr/kilit). Uygulama `skynav/` (Flutter 3.35.7).
**Kullanıcı izni:** her büyük iş bitince sürümü (pubspec versionCode) artırıp main'e al ve GitHub derlemesini izle
(`curl https://api.github.com/repos/aslan-cr/kilit/actions/workflows/build.yml/runs?branch=main&per_page=1`).
**10 saatlik serbest geliştirme izni**: yalnızca AKTİF çalışma süresi sayılır (kota beklemesi sayılmaz). ~2 sa kullanıldı.

## Ortam
- Flutter: `/opt/flutter` (yoksa storage.googleapis.com'dan flutter_linux_3.35.7-stable.tar.xz). `ln -sfn /opt/flutter /tmp/fl/flutter` (shots testi MaterialIcons yolunu oradan okur).
- Doğrulama: `flutter analyze lib test`, `flutter test test/{smoke,ui_smoke,l10n,engine_rules,scene_render}_test.dart`,
  ekran görüntüleri `flutter test test/shots` → `/tmp/shots/*.png` (ödeme ekranı yüzünden test "failed" görünür, normal).
- APK yerelde derlenemez; CI derler. Derleme tuzakları: Flutter 3.35.7, Kotlin 2.2.20, AGP 8.9.1, permission_handler ^12, workmanager ^0.8, firebase sürümleri sabit.

## Bu oturumda yapılanlar (hepsi dalda, 1.5.0+9 main'e alındı)
- Figma bento ana ekranı (lib/ui/bento.dart, hero_scene.dart), Gökyüzü/3D Harita/Uçak radarı/widget'lar yeni dilde.
- GPU shader'lar: `shaders/clouds.frag` (tek parça bulut), `mountains.frag` (ışıklı dağ), `moon.frag` (NASA LRO Ay haritası, CC BY 4.0, assets/moon).
  Dart: lib/ui/clouds.dart, scene_shaders.dart (MountainLayer, SceneLook, DecorScene), sky_bodies.dart (MoonRenderer, paintSun).
- Astronomi doğrulandı (yıldız, tutulma, takımyıldız), hava motoru düzeltmeleri, APK 67→40 MB.
- Emoji yerine simgeler (lib/ui/app_icons.dart), tüm ekranlar bento.
- **Doğa sesleri (son iş, CİHAZDA DOĞRULANMADI):** lib/services/audio_service.dart baştan yazıldı
  (ses odağı yok → kanallar birbirini susturmuyor; tek oynatıcı/kanal; yumuşak geçiş; uyku zamanlayıcısı; hazır karışımlar),
  Android ön plan servisi `MixerService.kt` (mediaPlayback, "Durdur" bildirimi) + MainActivity kanalı `mixerService`/`mixerStop`,
  kayıtlar −24 LUFS'a eşitlendi, tepeler sınırlandı, döngü geçişli. **İlk iş: main derlemesinin (Kotlin servis) geçtiğini kontrol et.**

## Sıradaki işler (görev listesi)
1. Ses: döngü sınırında hâlâ küçük sıçrama var (orman/kamp ateşi son→baş); MediaPlayer döngüsü yerine iki oynatıcıyla
   çapraz geçiş ya da dosya sonuna/başına birkaç ms fade düşün. Cihazdan geri bildirim al.
2. Ana sahnede rastgele yıldızlar yerine gerçek yıldız/gezegen konumları (astro_math + star_catalog), parlaklığa göre boy.
3. Gerçekçi yağış (kar derinlik bulanıklığı, yağmur sıçraması), fırtınada şimşek çakması/yıldırım, vadide bulut shader'ıyla sis.
4. Yeni özellik fikirleri: gün detay sayfası (7 günlükte dokununca), fotoğrafçı saatleri (altın/mavi saat), Ay doğuş/batış,
   basınç/rüzgâr grafikleri, hava uyarı bildirimleri, "Canlı pencere" (tam ekran sahne + havaya uygun doğa sesi).
5. Zamanlanmış "devam" görevi (trig_01FVr2RbhKYjAbAgfNm3iwx2) eski oturuma bağlı ve devre dışı bırakıldı;
   yeni oturumda gerekirse yeniden kur (create_trigger, 2 saatte bir, bu dosyayı okumasını söyle).

## 2. oturum (2026-11-23, 1.6.0+10)
- **Cihazda bozuk GPU çizimi düzeltildi** (1.5.0'da Ay mor, ana sahnede dağlar üstte renkli diken şeridi):
  tüm shader'lar artık yalnızca vec4 uniform kullanıyor (vec3 hizası bazı GPU'larda kayıyordu), hep dönüşümsüz
  ekran dışı görüntüye çiziliyor (lib/ui/gpu.dart), açılışta `shaders/probe.frag` ile koordinat ölçülüyor ve her
  program piksel okunarak doğrulanıyor; başarısızsa o program kapanır, eski kanvas çizimi devreye girer.
  Durum Ayarlar > Tanılama'da "GPU çizimi: ..." satırında. **Kullanıcıdan bu satırı iste.**
  Yeni uniform eklerken: yalnızca vec4, Dart'ta setFloat sırası birebir.
- Ses: döngü sıçraması giderildi (tool/make_loops.py; eski alimiter başa 5 ms sessizlik ekliyordu), mikser iki
  oynatıcıyla 3 sn çapraz geçiş yapıyor (cihazda doğrulanmadı).
- Ana sahne: gerçek yıldızlar (lib/astro/bsc5.dart, Yale BSC V≤5) + gezegenler (planetMagnitude), lib/ui/sky_stars.dart.
- Yağış: kar derinlik bulanıklığı, yağmur çizgi + sıçrama, fırtınada yıldırım (Lightning sınıfı), vadi sisi (ters CloudLayer).
- Ekran görüntüsü testi: altın/mavi saat boylamı otomatik; 06h yıldızlı gece, 06i fırtına (çakış anı), 06j sis.

## 1.7.0+11 (aynı oturum)
- lib/ui/detail_screens.dart: DayDetailScreen (7 günlükte güne dokun), PhotoHoursBlock (ana ekranda da), MoonTimesBlock +
  MoonDetailScreen (Ay bloğuna dokun), TrendScreen + SeriesChart (basınç/rüzgâr bloğuna dokun; son 48 sa + 24 sa),
  LiveWindow (sahneye dokun: tam ekran + havaya uygun CC0 kayıt; çıkınca mikserin önceki karışımı geri gelir, "son karışım" ezilmez).
- lib/astro/sky_times.dart: altın/mavi saat, Ay doğuş/batış, ana evreler (PyEphem ile ±1–2 dk, evreler ±15 dk; testli).
- lib/engine/alerts.dart: fırtına (WMO 95+), tipi, buzlanma, yoğun kar, rüzgâr fırtınası, mercimek, kar, sıcak; bg_tasks
  önem sırasıyla, her uyarı 6 saatte bir, tek çalıştırmada tek bildirim. Ayarlar > "Hava uyarıları" (SharedState sn_alerts_off).
- HourPoint'e uv ve gust eklendi (Open-Meteo hourly wind_gusts_10m).
- Ekran görüntüleri: 15_day, 16_moon, 17_trend, 18_live (en sonda; ses eklentisi testte yok).
- Sıradaki fikirler: cihaz geri bildirimi (GPU tanılama satırı, sesler), canlı pencere için sahne ufak animasyonları.

## 1.8.0+12
- Ayarlar > Görünüm > "Anlaşılır dil" (lib/ui/plain.dart, Hive 'plain_lang'): Plain.t(bilimsel, gündelik), Plain.wind (km/s),
  Plain.windFrom, Plain.dust, Plain.stormRisk, Plain.level. Açılıp kapanınca tüm ekranlar yerinde yenilenir.
  Yeni teknik metin eklerken Plain.t ile gündelik karşılığını da yaz. Ekran görüntüsü: 02d_plain_full, 17b_trend_plain.

## 1.9.0+13 — kullanıcı: "3.0'a kadar devam et", "her şey alt alta olmasın, yeni menüler"
- Ana ekran: sahne, spiker, (yağış varsa) 2 saatlik şimdi-tahmini, saatlik, 7 günlük, **Keşfet menüsü** (bento kutular),
  sonra Figma ölçüm blokları. Eskiden alttaki uzun liste artık sayfalarda: SkyMoonPage (Gök & Ay: bu gece gökte,
  gece gökyüzü, Ay saatleri, fotoğrafçı saatleri), TrendScreen, ProPage, RadarPage, ObservePage, ToolsPage (weather_screen.dart).
  YENİ ÖZELLİKLERİ ANA LİSTEYE ALT ALTA EKLEME: Keşfet'e kutu + kendi sayfası.
- lib/engine/nowcast.dart + NowPoint (minutely_15; değer önceki 15 dk toplamı → dilim başlangıcıyla saklanır), NowcastBlock.
- lib/astro/tonight.dart: bu gece görünen gezegenler (PyEphem ±10 dk/1°), TonightSkyBlock.
- lib/engine/compare.dart: dünle kıyas (spiker cümlesine eklenir).
- Canlı pencere: ivmeölçerle paralaks (HeroScene.tilt).
- Yol haritası görev listesinde (#9).

## 2.0.0+14
- Keşfet > Yerlerim (lib/ui/places_screen.dart, OpenMeteoService.fetchLite, PlaceNow): kayıtlı yerlerin anlık havası kartlarda.
- Keşfet > En iyi zaman (lib/engine/best_time.dart, lib/ui/best_time_screen.dart): 6 etkinlik, kışa uygun eşikler, engel nedeni.
- Keşfet > İklim (lib/services/climate_service.dart, lib/ui/climate_screen.dart): ERA5 30 yıl (archive-api.open-meteo.com),
  konum başına (0,1°) bir kez indirilir → Store.cache 'clim_v1_*'; normalden fark, hafta bandı, takvim günü rekorları.
  Sandbox'ta archive API kapalı: canlı indirme cihazda doğrulanmadı, hesap testli.

## 2.1.0+15
- Keşfet > Hava kalitesi (lib/services/air_service.dart, lib/ui/air_screen.dart): EAQI, PM2.5/PM10/O₃/NO₂ (DSÖ 2021), 3 gün.
- Saatlik detay: HourlyBlock.onHour → showHourSheet (detail_screens.dart).
- Sabah özeti: lib/engine/brief.dart + bg_tasks (07–10, günde bir; SharedState sn_brief_off / sn_brief_day).
- Canlı pencere paylaşma (share_plus SharePlus.instance.share + path_provider temp).

## 2.2.0+16
- İklim > Bu kış kar: ClimateNormals.snowCum (sezon 1 Eyl–31 May, 273 gün), SeasonSnow (historical-forecast-api). Önbellek clim_v2.
- Büyük yazı: main.dart builder textScaler 0,9–1,25; test/shots/large_text_test.dart (gerçek fontla, 360 genişlik; SCALE/W dart-define).
- flutter analyze: 0 sorun (SharePlus.instance.share'e geçildi). Böyle kalsın.

## 2.3.0+17
- KULLANICI HATASI: "Ağrı yazıyorum çıkmıyor" → lib/services/geocode_service.dart yeniden: Open-Meteo Geocoding (tr) + Photon (lang default),
  paralel, birleştir (2 km), düz harfle yeniden dene, GeocodeOffline. _PlaceSheet: yazarken arama (450 ms), mesajlar, add modu (Yerlerim).
  Test: test/geocode_test.dart (MockClient). Sandbox'ta iki host da kapalı → canlı doğrulama cihazda.
- Keşfet: _ExplorePager (2×2 sayfalar, yana kaydırma, noktalar).

## 2.4.0+18 — kullanıcı: "birkaç tane daha ana ekran şeyi ekle" (= ana ekran widget'ı)
- Yeni widget'lar: SkyNav Saatlik (4×2), SkyNav Ay (2×2), SkyNav Mini (2×2). Kotlin: ImageWidgets.kt (open class ImageWidget(key)
  + 3 alt sınıf, SkyWeatherWidget ile aynı kalıp), res/xml/sky_{hourly,moon,mini}_widget_info.xml, widget_strings.xml, manifest receiver.
  Dart: widget_faces.dart (HourlyWidgetFace, MoonWidgetFace, MiniWidgetFace), WidgetService._renderExtras (yalnızca eklenmiş
  widget'lar; HomeWidget.getInstalledWidgets). KOTLIN CI'DA DERLENİYOR — kırılırsa ImageWidgets.kt'ye bak.
- Gökyüzü takvimi: lib/astro/sky_calendar.dart (meteor tepe gecesi koşulu: radyant yüksekliği × Ay ışığı), SkyCalendarBlock (Gök & Ay).
- Yağış geliyor bildirimi: bg_tasks (Nowcast, 30 dk içinde, 3 saatte bir; SharedState sn_rainsoon_off).

## 2.5.0+19
- Yerlerim > Karşılaştır (lib/ui/compare_screen.dart; PlaceNow.days, fetchLite forecast_days=7; Türkçe ayrılma eki ablative()).
- Keşfet > Kayak merkezleri (lib/services/ski_service.dart: 8 merkez, Open-Meteo çoklu konum + elevation; lib/ui/ski_screen.dart).
  Model tahmini olduğu ekranda yazıyor; merkez koordinat/yükseklikleri yaklaşık.

## 2.6.0+20
- Widget: SkyNav Kayak (SkySkiWidget, ski_img; en yakın merkez, SkiService) ve SkyNav Hava Kalitesi (SkyAirWidget, air_img).
- Ekran okuyucu: çizimli bloklarda Semantics(container: true, label); test large_text_test.dart içinde.

## 2.7.0+21
- Widget'a dokununca sayfa: ImageWidget(key, page) → HomeWidgetLaunchIntent skynav://{home,sky,ski,air}; main.dart _fromWidget
  (initiallyLaunchedFromHomeWidget + widgetClicked, navigatorKey). SkyWeatherWidget eskisi gibi ana ekranı açar.
- İklim > Son 30 gün takvimi (RecentDays, past_days=30). Canlı pencere ses seçici. Sabah özeti saati (SharedState sn_brief_hour).

## 2.8.0+22
- Keşfet sık kullanılanı öne alır (_ExploreUse, Hive 'xp_<başlık>', 5 açılıştan sonra).
- Gökyüzü olayı bildirimi: lib/engine/sky_notice.dart + bg_tasks (18–23, olay başına bir kez; sn_sky_off/sn_sky_last).
- Ayarlar > Bildirimler bölümü.


## 2.9.0+23
- Yenilikler sayfası: lib/ui/whats_new.dart (sürüm değişince bir kez; Hive 'whats_new_seen'; yeni kurulumda gösterilmez),
  AppShell initState'te WhatsNew.maybeShow; Ayarlar > Hakkında > Yenilikler.
- Keşfet > Bahçe & tarla: lib/engine/garden.dart (don takvimi gece gece hava + toprak yüzeyi; ekim için 6 cm toprak, 72 saat ort.;
  ilaçlama aralığı rüzgâr ≤ 4 m/s, hamle ≤ 7, 5–25 °C, nem ≥ %40, 4 saat kuru; sulama = 7 gün yağış − ET₀ Hargreaves/FAO-56),
  lib/ui/garden_screen.dart. HourPoint'e surface (soil_temperature_0cm) ve soil6 eklendi (istek değişmedi, zaten çekiliyordu).
  Test: test/garden_test.dart.
- NOT: "Yol durumu" (24 saat yol buzlanma/sis şeridi) denendi ve bırakıldı: Pro'daki Yol Güvenliği Paketi ile çakışıyor
  (lib/road/road_safety.dart). Pro/ücretsiz ayrımına dokunmamak için eklenmedi.
- Dar ekran (320 dp) + yazı ölçeği 0.9–1.25 taşmaları giderildi (gün detayı, kayak, yerler, 7 günlük, araçlar, mini kutular).
  large_text_test.dart'ı --dart-define=SCALE=.. --dart-define=W=.. ile tara.

## 3.0.0+24 — kullanıcının "3.00'a kadar devam" hedefi
- Bahçe don uyarısı bildirimi: lib/engine/garden.dart frostNotice (16–21 arası; bu gece hava ≤ 0 °C VE son 48 saatte ≥ 8 °C,
  karla örtülü değil; gece başına bir kez). bg_tasks: SharedState sn_frost_off / sn_frost_last. Ayarlar > Bildirimler'de anahtar.
  Kışın her gece don olan yerlerde bildirim gelmez (test: garden_test.dart).
- Keşfet mevsime göre: Kasım–Mart Kayak, Nisan–Ekim Bahçe & tarla önde (kullanım sıralaması yine üstte).
- Kaynaklar'a FAO-56 Hargreaves notu. Yenilikler sayfası güncel.

### 3.0 sonrası için notlar (sıradaki geliştirici)
- Cihazda doğrulanacaklar (sandbox'ta ağ kapalıydı): konum araması (Ağrı vb.), iklim/ERA5, hava kalitesi, kayak verisi,
  toprak sıcaklığı alanlarının gerçek veride dolu gelmesi (soil_temperature_0cm/6cm, hourly).
- Widget'lar 7 adet (ImageWidgets.kt + SkyWeatherWidget). Yeni widget = layout aynı, info xml + receiver + Dart yüzü.
- Pro ile çakışan ücretsiz özellik ekleme (ör. yol durumu şeridi denendi, bırakıldı).
- Taşma testi: flutter test test/shots/large_text_test.dart --dart-define=SCALE={0.9,1.0,1.25} --dart-define=W={320,360,412}.

## 3.1.0+25 — kullanıcı: "silip yükleyip aynı Gmail ile girince veriler silinmesin"
- Bulut yedeği: lib/services/cloud_backup.dart. Yer: users/{uid}/apps/skynav belgesinde 'backup' (JSON metni),
  'backupRev' (rastgele sürüm damgası), 'backupAt', 'backupV'. Mevcut firestore.rules apps/{appId} için sahibine
  okuma/yazma veriyor → KURAL DEĞİŞİKLİĞİ GEREKMEDİ. Belge ekosistem kaydıyla ortak; firstSeen/lastActive'e dokunulmaz,
  belge yoksa yazılmaz (registerThisApp oluşturur).
- Yedeklenen: kayıtlı yerler (Hive places), rozetler, zaman kapsülleri, Keşfet kullanım sayıları (xp_*), gözlem
  öğrenmesi (selfcheck, son 300) + bias_c, plain_lang/muted/mixer_last, SharedState bildirim tercihleri (sn_*_off,
  sn_brief_hour, sn_dyn_icon). Pro hakları YOK (hesaptan/Play'den gelir), önbellek yok.
- Eşitleme (sync): sunucudan oku (Source.server; çevrimdışıysa hiç yazmaz) → buluttaki damga cihazın bildiği damgadan
  ('cloud_rev' = "uid:rev") farklıysa önce BİRLEŞTİR (merge: cihazdaki kazanır, birleşim, hiçbir şey silinmez) → değiştiyse
  yeni damgayla yaz. Böylece yeni kurulumun boş verisi ya da Android otomatik yedeğinin geri yüklediği eski veri buluttakini
  ezmez. Çağrılar: açılışta + girişte (main/_boot, onboarding, Ayarlar) restoreIfNeeded; uygulama arka plana geçince backupNow.
- Ayarlar > (hesap kartının altı) Bulut yedeği: aç/kapa, Şimdi yedekle, Yedekten geri getir, Buluttaki yedeği sil.
- Gizlilik metni güncellendi (policy_text.dart). Test: test/cloud_backup_test.dart (birleştirme + sil-yükle senaryosu).
- AÇIK KONU: gizlilik metni "Ayarlar > Hesabı ve verilerimi sil" diyor ama uygulamada böyle bir seçenek yok (önceden de
  yoktu). Play hesap silme şartı için gerekli; firestore.rules users/{uid} ve grants için delete izni vermiyor → kural
  değişikliği (Firebase konsolunda yayınlama) gerektirir. Kullanıcıya soruldu.

## Mağaza sayfası ve Windows (3.1 sonrası, sürüm numarası değişmedi)
- docs/skynav_play/: Play metinleri + simge + öne çıkan görsel + 8 ekran görüntüsü (README'de nasıl üretildiği).
  shots_test.dart'a STORE modu (--dart-define=STORE=true), test/shots/feature_graphic_test.dart.
- Dar telefon düzeltmesi: "Ne yağıyor" halkası genişliğe göre küçülüyor (390 dp'de "%100" alt satıra kayıyordu).
- Windows exe: aslan-cr/Deneme-At-lyesi- deposu, .github/workflows/skynav-windows.yml (windows-2022 = VS 2022;
  windows-latest'te VS 2026 var ve Flutter 3.35.7 tanımıyor). kilit/main'i çekip `flutter create --platforms=windows`,
  dik pencere 440×920, Inno Setup ile SkyNav-Setup-<sürüm>.exe + zip → o deponun Releases'ına.
  Windows'ta telefona özel eklentiler (widget, workmanager, Google giriş, satın alma, sensörler) çalışmaz.

## 3.2.0+26 — Play politikası
- "4 uygulama = 30 gün Pro" (ekosistem) ödülü KALDIRILDI (Play: teşvikli yükleme yasağı). pro_service: checkEcosystem/myApps
  silindi; registerThisApp kalır (apps/skynav belgesi bulut yedeğini taşır). Onboarding ve Ayarlar'daki "Diğer uygulamalarım"
  kalktı. Arkadaş daveti ödülü aynen duruyor. Kurallarda 'eco' türü bırakıldı (Firebase projesi diğer uygulamalarla ortak olabilir).
- Hesap silme: lib/services/account_service.dart + AuthService.reauthenticate; Ayarlar > Gizlilik & izinler >
  "Hesabımı ve verilerimi sil" (girişliyse). Siler: users/{uid} + apps/grants/credits + Auth kullanıcısı. Saklar: devices, invites.
  firestore.rules'a users/grants/credits için sahibine delete izni eklendi → KULLANICI FIREBASE KONSOLUNDA YAYINLAMALI,
  yoksa silme "sunucu izni" hatası verir.
- Web sayfaları (Play Console'a link): docs/skynav_gizlilik.md, docs/skynav_hesap_silme.md (GitHub'da görüntülenir).
  hesap_silme.md: iletişim skynav.destek@gmail.com (kullanıcının seçtiği adres).
- Mağaza görselleri Kahramanmaraş (shots_test STORE modunda _home; donma seviyesi 250 m ki "Karlı" görünsün).

## Google Play paketi (AAB)
- aslan-cr/Deneme-At-lyesi-: .github/workflows/skynav-aab.yml. Tetik: o depoda .github/skynav-aab-trigger dosyasını
  değiştirip dala push (ccr-75415aef-qqitct). kilit/main'i çeker; build.gradle.kts'yi YALNIZCA CI'da yamalayıp release'i
  "upload" anahtarıyla imzalar (kilit'teki APK/güncelleyici debug anahtarıyla kalır). Çıktı: o deponun Releases'ında
  SkyNav-<sürüm>-<kod>.aab.
- Yükleme anahtarı: GitHub Secrets SKYNAV_UPLOAD_JKS (base64 JKS, alias "upload") ve SKYNAV_UPLOAD_PASS; kullanıcıda
  skynav-upload.jks olarak duruyor (depoda YOK). Sertifika: CN=SkyNav, O=SkyNav, C=TR,
  SHA-256 A9:68:F1:77:82:0E:2D:62:77:8A:7A:26:B6:C2:7E:B3:1C:AF:16:A5:55:F7:EC:1E:7A:B4:1A:9E:FC:44:AE:CF.
- Play'e her yeni sürümde pubspec versionCode +1 olmalı (Play aynı kodu reddeder).
- Firestore kuralları (silme izinleri) kullanıcı tarafından Firebase konsolunda yayınlandı (skynav-af288).

## 3.3.0+28 — Maskot
- lib/ui/mascot.dart: MascotPainter (200×260 birim kutu, zemin y=246), 4 hâl: <3° kardan adam, 3–10° eriyen (yüzü yamulmuş),
  10–20° çamur adam, ≥20° güneş adam. İmzası SkyNav mavisi atkı (_scarf). Önizleme: test/shots/mascot_preview_test.dart.
- lib/ui/mascot_stroll.dart: HeroScene içinde (yalnızca ana sahne, canlı pencerede yok). nearRidgeY = mountains.frag "ln"
  katmanının sırt formülü (shader değişirse bunu da güncelle!). Yürüme aralığı genişliğin %46–82'si (sol alttaki yazılara ve
  sağ alttaki büyütme düğmesine çarpmaz). Ticker ile; "hareketi azalt" açıksa yürümez.
- lib/engine/mascot_talk.dart: mascotLines (gerçek veriden; yağış geliyor, uyarılar, soğuk/sıcak, rüzgâr, UV, sis, bu gece don,
  açık gecede gezegen, maskotun kendi hâli, yarın). Ad: Ayarlar > Görünüm > Maskot (Hive 'mascot_name', 'mascot_off');
  ad yoksa Google hesabının ilk adı, o da yoksa hitapsız. Test: test/mascot_test.dart.
- Ana ekran önizleme videosu: test/shots/mascot_stroll_preview_test.dart (--dart-define=TEMP=6 --dart-define=SECS=9).

## 3.3.1+29 — Döndürünce beyaz ekran düzeltmesi
- Belirti (tablet): ekran döndürülünce tamamen beyaz; geri tuşuyla çıkıp girince de beyaz (Android 12+ geri tuşunda süreç yaşar).
- Neden: döndürme anında pencere bir kare 0×0 → MascotStroll'da clamp(10, w−bw−10) ters sınırla hata; ayrıca 30/w×dt
  (w=0, dt=0) NaN üretip maskot konumunu kalıcı bozabiliyordu (NaN konum tüm kareyi bozar).
- Düzeltme: genişlik son çizimden (_w), w<120 ya da h<160 iken maskot çizilmez/yürümez, geçersiz dt atlanır, konum her tikte
  sonlu ve aralıkta tutulur, ters sınırlı güvenli _cl(). Test: test/rotation_test.dart (dikey → 0×0 → yatay → dikey;
  --dart-define=SNAP=true ile /tmp/rot görüntüleri).

## 3.3.2+30 — Uçak radarında uçak tipi
- lib/astro/aircraft_info.dart: dokunulan uçak için icao24 ile tip sorgusu: önce OpenSky
  (opensky-network.org/api/metadata/aircraft/icao/{hex}), yoksa hexdb.io (/api/v1/aircraft/{hex}); bellekte önbellek.
  Bilinen tiplere kısa açıklama (AWACS, yakıt ikmal, nakliye, keşif, A380, 747…). Sandbox'tan iki host da kapalıydı →
  canlı yanıt cihazda doğrulanmalı (anahtar adları: OpenSky manufacturerName/model/typecode/registration/operator/owner;
  hexdb Manufacturer/Type/ICAOTypeCode/Registration/RegisteredOwners). Test: test/aircraft_info_test.dart (MockClient).
- Radar bilgi kartında: tip · tip kodu, tescil · işletici, açıklama. Kaynaklar'a ve harita künyesine eklendi.

## 3.3.3+31 — Radarda "Zoom Level Not Supported"
- RainViewer ücretsiz radar karoları artık en fazla 7. yakınlaştırmada; üstünde sunucu "Zoom Level Not Supported" yazılı
  resim döndürüyor. Uçak radarı (maxZoom 11) ve yağış radarı kartında RainViewer TileLayer'a maxNativeZoom: 7
  (flutter_map 7'deki karoyu büyütür). GIBS MODIS 9, OSM 19.

## 3.4.0+32 — Sadeleştirme (kullanıcı: "büyükler karmaşık buldu, 3B haritayı kaldır")
- 3B Harita sekmesi ve lib/ui/map3d_screen.dart kaldırıldı (Esri karoları artık kullanılmıyor; kaynaklardan çıktı).
  Alt menü: Hava, Uçaklar, Yol, Gökyüzü (app_shell _page indeksleri 0..3).
- Sade ana ekran (lib/ui/home_prefs.dart, Hive 'simple_home' varsayılan true): önde rüzgâr+UV, gün ışığı, hava kalitesi+kar
  örtüsü; "Tüm ayrıntılar" (MoreDetails, 'details_open') altında ne yağıyor+nem, basınç+Ay, toprak+donma, yaş termometre+görüş,
  şimşek riski+bulut, METAR. Ayar kapalıyken eski tam düzen (WeatherScreen._bento).
- Anlaşılır dil varsayılan açık (Plain.load defaultValue: true).
- Büyük yazı sağlamlaştırma: BentoRow yüksekliği yazı ölçeğiyle %15'e kadar artar; rüzgâr pusulası esnek; basınç değeri
  FittedBox; BlockHead sağ bilgisi Flexible + ellipsis. large_text_test 'details_open' açık çalışır.

## 3.5.0+33 — Hareketli widget, anında açılış, arka planda widget
- Anında açılış: OpenMeteoService.fetch son ham yanıtı (forecast, models, ensemble, air) getApplicationSupportDirectory/
  wx_last.json'a yazar (tmp+rename). WeatherController.warmStart (main _boot başında) en fazla 6 saatlik bu veriyi
  fromCache:true olarak hemen gösterir; taze veri her zamanki doğrulama ile yerine geçer. Arka plan görevi de aynı fetch'i
  kullandığı için dosyayı 15 dk'da bir tazeler. Önbellekli veriyle widget çizilmez (main listener).
- Widget'lar saf tuvalle: lib/widgets/widget_art.dart (WidgetArt.weather/mini → PNG; paintSceneStill hero_scene.dart'ta).
  HomeWidget.renderFlutterWidget arka planda çalışmaz (implicitView yok), bu yüzden Hava ve Mini bununla çizilir;
  bg_tasks GPU programlarını 8 sn zaman aşımıyla yüklemeyi dener (olmazsa düz çizim), sonra WidgetArt.refresh.
  Saatlik/Ay/Kayak/Hava kalitesi widget'ları hâlâ uygulama açılınca (renderFlutterWidget) yenilenir.
- Animasyon: 6 kare (t = 12 + i·0,2), anahtarlar '<key>_f0..f5'; Kotlin WidgetFrames.kt + res/layout/widget_anim.xml
  (ViewFlipper autoStart, 200 ms). Bellek sınırı aşılırsa (IllegalArgumentException) tek kareye düşer.
- Ayarlar > Bildirimler > Arka planda güncelleme: MainActivity 'batteryUnrestricted' (PowerManager) ve 'batterySettings'
  (ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS; izin gerektirmez — REQUEST_IGNORE_BATTERY_OPTIMIZATIONS KULLANILMADI, Play politikası).
- Önizleme: test/shots/widget_art_preview_test.dart → /tmp/widget_art.

## 3.6.0+34 — Doğruluk altyapısı (kullanıcı: "çok yanlış gösteriyor, 5 uygulamadan farklı")
- HATA (3.5'ten): açılış verisi saatler önceki "current" değerini şimdi diye gösteriyordu ve fetchedAt yükleme anı olduğu için
  Validator._c4 taze veriyi "ani sapma" sayıp reddedebiliyordu. Düzeltme: OpenMeteoService.rollForward kayıtlı yanıtı şimdiye
  taşır (current saatlik seriden, iki saat arası doğrusal; gündüz/gece doğuş-batıştan), fetchedAt = gerçek kayıt zamanı,
  maxAge 3 sa; fromCache veri ani sapma kıyasına girmez ve ilk taze veri hemen yerine geçer (WeatherController.refresh/pulse).
  warmStart yalnızca son GPS konumunun ~10 km yakınındaki kayıtla çalışır (nearSamePlace). fetch(save:) yalnızca ana
  ekran ve arka plan görevi için true (Kar yarışı başka şehri artık "son veri"ye yazmaz).
- HATA (eski): past_days=3 yüzünden daily.first / hourly.take() 3 gün önceyi okuyordu: lab_calculators (bugünün en düşüğü,
  gün batımı, "yağmur yakında", migren sıcaklık aralığı), climateTeaser, gökyüzü kar simülasyonu, motor güven puanı.
  Artık "bugün" tarihten, sonraki saatler şimdiden itibaren bulunur. Yeni kodda daily.first/hourly.take KULLANMA.
- Çok modelli sıcaklık: OpenMeteoService.blendWeights (best .30, ecmwf_ifs025 .30, icon .15, gfs .15, gem .10).
  Saatlik sıcaklık, günlük en yüksek/en düşük (models isteği artık daily + past_days=1) ve anlık sıcaklık (best'in 15 dk
  değeri + ortak tahminin o saatteki farkı) ortalamadan. Model isteği başarısızsa (_modelsSafe) tek modelle devam.
  Bugünün aralığı şimdiki sıcaklığı kapsar. WeatherSnapshot.blendModels.
- İstasyon düzeltmesi: lib/engine/obs_correction.dart. METAR (obsTime, elev artık ayrıştırılıyor) ≤ 90 dk, yükseklik farkı
  ≤ 300 m (6,5 °C/km ile taşınır), sapma ≤ 7 °C ise fark anlık sıcaklığa ve sonraki saatlere (yarı ömür 3 sa, 12 sa'te 0)
  uygulanır; 10 km'de tam, 25 km'de sıfır. Uygulamada ve arka plan görevinde. Ayrıntılar > model kartında not.
- Yağış ihtimali: hourly 'precipitation_probability', daily 'precipitation_probability_max' (HourPoint/DayPoint.precipProb,
  NaN = yok; saatlikte yoksa model uyuşması). Saatlik grafikte her 3 saatte %, 7 günlükte %20+ ise %, saat kartında.
- Saatler utc_offset_seconds ile gerçek ana çevrilir (localTimeParser; başka saat dilimindeki yerler).
- Widget durum yazısı/simgesi ham kod yerine wxFromNow (ana ekranla aynı karar).
- Testler: test/accuracy_test.dart (MockClient ile sentetik yanıt). Canlı kontrol: test/live/live_api_test.dart
  (--dart-define=LIVE=true; normalde atlanır). Deneme Atölyesi deposunda .github/workflows/skynav-live.yml:
  .github/skynav-live-trigger'a kilit dal adını yazıp it → sonuç skynav_live/sonuc.txt (Yr ile karşılaştırma dahil).
  1 Ara 2026 sonucu: 5 şehirde doğrulama geçti; yarının en yüksek/en düşüğü Yr'den ≤ 1 °C farklı.

## 3.7.0+35 — Google Weather API (6. kaynak; kullanıcı: "Google'ın resmi hava durumundan da yararlansın")
- lib/services/google_weather.dart: Google Maps Platform Weather API (weather.googleapis.com/v1/forecast/hours:lookup
  hours=24 + forecast/days:lookup days=7 → istek başı 2 çağrı). Anahtar YALNIZCA derlemede: --dart-define=GOOGLE_WEATHER_KEY
  (kilit build.yml SkyNav adımı ve Deneme skynav-aab.yml / skynav-live.yml, GitHub Secret GOOGLE_WEATHER_KEY). Depoya YAZMA.
  Anahtar yoksa available=false, istek atılmaz, ayar görünmez. Google arama sonucunu kazımak YASAK (ToS) — resmi API bu.
- Kota koruması: aynı yer için 60 dk önbellek (Store.cache 'gwx_lat2_lon2'), cihaz başı günde en fazla 12 istek (24 çağrı),
  koordinat 2 ondalık (~1 km). 429/403/zaman aşımında sessizce null → 5 modelle devam. Google Cloud'da günlük kota sınırı
  (ör. 300 istek/gün) ayarlanmalı ki ücretsiz kota (Essentials, ayda 10.000) aşılmasın.
- lib/engine/google_blend.dart: saatlik sıcaklık (şimdiden itibaren) ve günlük en yüksek/en düşük ağırlıklı ortalama
  (Google .30, 5 modelin toplamı 1 → ≈ %23), yağış ihtimali iki kaynağın ortalaması. Anlık sıcaklığa DOKUNMAZ.
  Sıra (WeatherController.refresh): pre → GoogleBlend → ObsCorrection; widgetBase = Google'sız hâl (widget'lar bunu çizer,
  arka plan görevi Google çağırmaz → widget tutarlı kalır).
- Atıf ZORUNLU: Google'ın metni olduğu gibi "Source: Includes weather data from Google" (bento.dart GoogleAttribution):
  saatlik ve günlük blokların altında, model kartında, Kaynaklar'da. googleUsed bayrağı.
- Ayarlar > Güncelleme & widget > "Google hava verisi" (yalnızca anahtar varsa; 'google_wx_off').
- Gizlilik metni (policy_text.dart, docs/skynav_gizlilik.md): Google Weather eklendi. Play "Veri güvenliği" formunda konum
  zaten üçüncü taraflarla (hava servisleri) paylaşılıyor olarak işaretli olmalı.
- Testler: test/google_weather_test.dart (Google biçiminde örnek yanıt; bozuk biçim, anahtar yok, 429). Canlı test anahtar
  varsa Google'ı da dener.

## 3.8.0+36 — Canlı uydu (simsiyah uydu düzeltmesi), günün genel ikonu, istasyonun şu anki havası
- SİMSİYAH UYDU (kullanıcı: "uçak ekranında uydu görüntüsü simsiyah"): eski katman NASA GIBS MODIS Terra 'default' zamanıydı.
  (1) Terra verisi 2 Ara 2026'da kesildi (GIBS zaman aralığı 2026-12-02'de bitiyor); (2) kutup yörüngeli uydunun "bugün"
  karosu uydu bölgeden geçip işlenene kadar SİYAH (Türkiye için ~UTC 13–15'e kadar); (3) GIBS önbellek başlığı yoksa
  flutter_map siyah karoyu 7 gün saklar. Deneme Atölyesi .github/workflows/skynav-sat.yml ile gerçek karolar ölçüldü.
- Yeni: lib/ui/sat_layers.dart. Canlı katman EUMETSAT View WMS 'mtg_fd:rgb_geocolour' (Meteosat MTG 0°, 10 dk'da bir;
  gündüz gerçek renk, gece kızılötesi bulut + şehir ışıkları → hiç siyah değil). Adrese 10 dk'lık 'tb' parametresi
  (yeni görüntü = yeni adres), disk önbelleği kapalı, en fazla 6 eşzamanlı bağlantı (sunucu sınırı 8, saniyede 20 istek).
  Altında yedek: NASA GIBS VIIRS NOAA-20 gerçek renk; bugünün karosu doluysa bugün, değilse dün (z5 karo karanlık ölçümü).
  RainViewer'ın uydu (kızılötesi) listesi artık BOŞ — kullanılamaz.
- Lisans: EUMETSAT Veri Politikası (Ocak 2026) Madde 4–5: Meteosat "Advanced Image Products" (RGB, WMS görselleri) "Core"
  → CC BY 4.0, her türlü kullanım serbest. Atıf (Madde 6.3): "EUMETSAT Meteosat product 2026" (harita üstünde ve
  Kaynaklar'da). Gizlilik metnine harita karoları (OSM, EUMETSAT, NASA) eklendi.
- Günün genel ikonu (lib/engine/day_code.dart): Open-Meteo günlük kodu günün EN KÖTÜ saati (gece 1 saat çisenti = yağmurlu gün).
  Saatlik veriden: anlamlı yağış (≥1 mm, ≥0,5 cm kar ya da ≥0,3 mm ve ihtimal ≥%60) ve ihtimal ≥%35 → baskın tür (gök
  gürültüsü ≥2 saat ya da tek saatte günün yağışının ≥%30'u); değilse gündüz ≥4 saat sis → sis; değilse gündüz ortalama
  bulut → 0/1/2/3. fetch ve fetchLite (Yerlerim/kıyas) ikisi de.
- İstasyonun şu anki havası (lib/engine/obs_weather.dart): METAR ham metninden yağış türü/şiddeti, sağanak, donan yağış,
  gök gürültüsü, sis/pus, savrulan kar, bulut katmanları, görüş (RE.. yakın geçmiş ve TEMPO/BECMG/RMK sonrası sayılmaz,
  '//' = otomatik istasyon hava sensörü yok). Uygulama: ≤15 km ve ≤75 dk; yağış varsa şimdiki yağış en az gözlenen şiddet
  (sağanak yalnızca ≤10 km); tür ve sis yalnızca yükseklik farkı ≤150 m ise; istasyon ≤10 km, ≤40 dk ve yağış YOKSA modelin
  hafif "yağıyor"u silinir; bulut %70'e kadar gözlemle harmanlanır; görüş gözlemden. WeatherEngine tür/sis/olasılıkları,
  wxFromNow (gözlem varken CAPE tek başına şimşek çizdirmez) gözlemi kullanır. Uygulamada ve arka plan görevinde.
- Motor: GPS yüksekliği yoksa tahmin noktasının yüksekliği (gridElevation) kullanılır (önceden 0 m sanılıyordu → yüksek
  şehirlerde donma seviyesi yüzünden kar yerine yağmur diyebiliyordu).
- Kısa vadeli yağış (nowcast): gerçek 15 dk verisi yalnızca Orta Avrupa (ICON-D2) ve ABD (HRRR); Türkiye'de Open-Meteo
  saatlik tahmini dörde böler. NowPoint.coarse; başlıklar "1 saat içinde / 1–2 saat içinde başlayabilir/dinebilir"
  (maskot, widget, bildirim de). Veriden de denetlenir (saat içi dilimler eşitse kaba).
- Testler: test/obs_weather_test.dart (gerçekçi METAR metinleri, uygulama kuralları, gün ikonu, kaba nowcast),
  test/sat_layers_test.dart. Canlı test: ham METAR + gözlem özeti, ham↔genel gün ikonu, uydu karoları.

## 3.9.0+37 — Yer rehberi (internetsiz): Kahramanmaraş'ın her yeri + Türkiye'nin kayak merkezleri
- Kullanıcı: "Türkiye'deki her şehrin kayak merkezlerinin neredeyse hepsi olsun ama en çok Maraş'taki yerler olsun…
  tüm kayak merkezleri, tüm yerler, tüm dağlar, tüm mahalleler". UYDURMA YER/YÜKSEKLİK YOK: hepsi açık veriden.
- Veri üretimi: `python3 skynav/tools/places/build.py <Deneme-At-lyesi->/skynav_places` →
  skynav/assets/places/kahramanmaras.json + skynav/lib/data/ski_resorts.dart. Ham veri Deneme Atölyesi
  .github/scripts/skynav_places.py ile GitHub Actions'ta toplanır (bu kapsayıcının vekili overpass, wikipedia, nominatim,
  open-meteo'yu engelliyor). Parçalar: ski, km, extra (GeoNames, Vikipedi, Wikidata), extra2, ski2 (küme adları + eksik
  yükseklikler: Copernicus DEM / Open-Meteo, 50 noktada 8 sn; 429'da OpenTopoData SRTM30m). Overpass aynaları sık 502/504 verir.
- Kahramanmaraş (1.817 yer): il merkezi + 11 ilçe, 14 belde, 636 mahalle, 568 köy, 125 mezra, 257 dağ/tepe, 21 yayla,
  32 göl/baraj, 46 doğa, 73 tarihi yer, 32 mevki, havalimanı. Büyükşehir: eski köyler hukuken mahalle; kırsalda resmî
  adı olan "Köy", kentteki ya da resmî olmayan "Mahalle" (kırsalsa "X yakını" = 8 km içindeki en yakın köy/belde).
  Kentsel: merkezden c 7 / ilçe 4 / belde 2 km ve merkezden en çok 220 m yüksek. Resmî adlar: Vikipedi kategorileri,
  Wikidata mahalle öğeleri, OSM admin_level=8. Tekrar ayıklama ada göre yarıçaplı (Dağları/Ovası/Gölü 25 km, Dağı 10 km…),
  "Nurhak Dağı" ≠ "Nurhak Dağları" (çoğul koruması). Yükseklik: OSM ele yalnızca DEM'den ≤300 m farklıysa; yoksa DEM.
- Biçim: {"src": "...", "items": [[ad, tür, ilçe, enlem, boylam, yükseklik|null, "diğer;adlar", yakın?]]};
  tür kodları c il merkezi, i ilçe, b belde, m mahalle, k köy, z mezra, d dağ, y yayla, g göl/baraj, n doğa, t tarihi,
  l mevki, h havalimanı.
- Kayak (33 merkez, 29 il): OSM lift/pist uçları 2,5 km tek bağlantıyla kümelenir; alt = en alçak kayak lifti alt istasyonu
  (ulaşım teleferiği sayılmaz: gondol/teleferik pist altından en çok 100 m, diğerleri 250 m aşağıda başlayabilir), yoksa
  en alçak pist ucu; üst = en yüksek lift/pist ucu. Yalnız OSM alanı olanlarda DEM (alt = üst). Palandöken listede ilk.
  EKLENMEYENLER (doğrulanamadı): Hazarbaba (OSM'de yok), adsız Karabük kümesi (41.065, 32.463), Erzincan 2. küme (39.867, 39.029).
- Uygulama: lib/data/place_catalog.dart (PlaceKind, CatalogPlace, arama: Türkçe anahtar, ekli sözcükler "mahallesi/yaylaları",
  çok sözcük "göksun yayla" / "erciyes kayak", diğer ad "Maraş", eşit puanda yakın önde; describe(): ad türü zaten söylüyorsa
  tür yazılmaz, başlık altında ilçe/il yazılmaz). lib/ui/place_guide.dart: PlaceGuideScreen (Maraş genel bakış + bölümler,
  ilçelere göre açılır gruplar, dağlar yüksekliğe göre; kayak: en yakın 3 + illere göre; Yerlerim'e kaydet).
  Konum penceresi: yazınca rehberdekiler hemen (internet beklemeden), internetten gelenlerden 1,5 km içinde aynı olanlar
  gizli; yazı yokken "Kahramanmaraş rehberi" ve "Kayak merkezleri" kısayolları. Kayak ekranı tüm merkezler (Open-Meteo
  25'lik parçalar paralel), kayak widget'ı yalnız en yakın merkezi ister (SkiService.nearest). Keşfet kartı
  "33 merkez · en yakını X". Üstteki yer hapı uzun adlara göre genişler.
- Lisans (Kaynaklar'a eklendi): OpenStreetMap katkıcıları (ODbL; kahramanmaras.json türetilmiş veritabanıdır), GeoNames
  (CC BY 4.0), Wikidata (CC0), Vikipedi (CC BY-SA 4.0); yükseklikler OSM, Copernicus DEM (Open-Meteo), GeoNames SRTM.
- Testler: test/place_catalog_test.dart, test/place_assets_test.dart (gerçek veri), test/place_sheet_test.dart,
  test/shots/places_preview_test.dart (yalnız SHOTS_DIR ile; rehber ve arama ekran görüntüleri).
  Bilinen: test/shots/shots_test.dart bu kapsayıcıda in_app_purchase kanalı olmadığı için hata verir (3.8.0'da da aynı).

## 3.9.1+38 — Yer geçişi düzeltmesi ("Yerler arasında geçiş yapmıyor")
- Asıl neden: AppShell sekmeyi `const WeatherScreen()` olarak kurar; ListenableBuilder yeniden çizse de sabit (const) alt
  widget yeniden kurulmaz. Yeni yerin verisi gelince ana ekran GÜNCELLENMİYORDU (yalnızca sekme değişince ya da klavye
  açılıp kapanınca). Şimdi WeatherScreen denetleyiciyi kendisi dinler (ListenableBuilder).
- setPlace, süren bir yenileme varken düşüyordu (_busy) ve eski istek bitince _lastFetch yenilendiği için yeni yer 15 dk
  sonra geliyordu. Şimdi her yer değişiminde _gen artar, eski yerin geç gelen sonucu atılır; meşgulken istenen yenileme
  (_again) iş bitince hemen yapılır. Ağ kısmı _download'a ayrıldı; WeatherController.debugFetch (yalnız test) ağı taklit eder.
- Doğrulayıcı yeni yerin verisini reddedebiliyordu: c9 (METAR ±14 °C) yükseklik farkını saymıyordu (dağ/kayak merkezi ↔
  ovadaki havalimanı); c8 ovadaki soğuk hava birikmesini (dağ 6 °C'den ılık) hata sayıyordu. c9 artık 6,5 °C/km ile taşır
  (1.500 m'den büyük farkta kıyas yok), c8 eşiği 12 °C. Yeni seçilen yerin ilk verisi eski yerin verisiyle ani sapma
  kıyasına girmez; doğrulanınca hemen gösterilir.
- Geçişte ekranın üstünde "X yükleniyor…"; geçilemezse (internet yok, veri tutarsız) kısa açıklama 8 sn görünür ve ekrandaki
  yerde kalınır (sonradan kendiliğinden atlamaz).
- Testler: test/place_switch_test.dart (ekranın yenilenmesi, "yükleniyor", art arda seçim, internet yokken, dağ ve ova).

## 3.10.2+41 — Open-Meteo istek sınırı: pahalı istekler aralıkla
- Ölçüm (GitHub, curl, yanıt başlıkları X-RateLimit-*): Open-Meteo her isteği değişken × üye sayısına göre sayar:
  ensemble (3 model, 122 üye × 4 değişken) 48,8; ana tahmin 6,8; model kıyası (6 model) 3,6; hava kalitesi 1. Sınır IP başına
  dakikada 600 (pencere 60 sn, sayaç API sunucusu başına ayrı), saatte 5.000, günde 10.000 (open-meteo.com/en/terms).
  Aşınca hemen HTTP 429 + Retry-After döner (takılma değil). 3.10.0'da bir yenileme ≈ 60 çağrı: turbo (1 dk) saatte ≈ 3.600
  → günlük sınır ~3 saatte dolar; arka plan (15 dk) tek başına günde ≈ 5.800.
- lib/services/open_meteo_service.dart: aynı yer için ensemble en çok `ensEvery` (60 dk), model kıyası `modelsEvery` (20 dk)
  aralıkla indirilir, arada son sağlam veri (yeni model koşuları zaten 1–6 saatte bir). Ana tahmin her yenilemede.
  Arka plan görevi her çalışmada yeni nesne: `_seed` son veri dosyasındaki ensemble/model kıyasını kendi indirme
  zamanlarıyla (`ens_t`, `mm_t`; `_saveLast` yazar) önbelleğe alır. Turbo: saatte ≈ 470, arka plan: günde ≈ 2.100.
- Test: snow_test "pahalı istekler aralıkla iner" (2 yenilemede ensemble/model kıyası 1 kez, başka yer hemen).
- Canlı kontrolün (Deneme skynav-live) 3.10.0'dan sonra zaman aşımına düşmesinin nedeni UYGULAMA DEĞİL: GitHub
  koşucusunda Dart'la her istek için yeni istemci açılınca ~6 sn'de 30–40 yeni bağlantıdan sonra Open-Meteo'nun üç ayrı
  sunucusuna (OVH/Hetzner/netcup) istekler AYNI ANDA takılıyor, ~1 dk sonra düzeliyor; curl'le aynı sıra sorunsuz
  (Deneme skynav_om_diag/dart.txt, yuk.txt; IPv6 yok, DNS yalnız IPv4). Uygulama tek istemci kullanır ve 15 dk'da bir
  4 istek atar. test/live/live_api_test.dart artık uygulama gibi tek istemci + tek servis kullanır.

## 3.10.1+40 — Anlık ağ/sunucu hatasında kararlı kar tahmini
- Canlı kontrol (GitHub, 10 Ara 15:29 ve 15:36 UTC): bazı Open-Meteo istekleri 12 sn'yi aştı (anlık; aynı dakikalarda ayrı hız
  testinde tüm istekler < 1 sn: ana 17 KB, modeller 4,5 KB, ensemble 48 KB sıkıştırılmış; paralel tam yenileme ≈ 0,85 sn).
  O anlık hatada ensemble düşen Kahramanmaraş için Cuma kar ihtimali %38 yerine %64 çıktı (yalnız 7 modelden) — zıplama.
- lib/services/open_meteo_service.dart: `_get` zaman aşımı / bağlantı kopması / 5xx'te 0,7 sn sonra bir kez daha dener
  (ana tahmin, modeller, ensemble; 4xx denenmez). `_modelsSafe` ve `_ensembleSafe` aynı yerin (±0,01°) son sağlam yanıtını
  nesne yaşadıkça tutar, istek düşerse en fazla 3 saat eskisini kullanır (ana ekran tek nesne: WeatherRepository._om;
  arka plan görevi her seferinde yeni nesne, önbelleksiz). Testler: test/snow_test.dart "anlık ağ/sunucu hatası" grubu.
- Deneme: .github/workflows/skynav-om-diag.yml (Open-Meteo hız/boyut ölçümü), skynav-live.yml sonuç gönderiminde
  pull --rebase yeniden deneme.

## 3.10.0+39 — Kar doğruluğu (kullanıcı: "Cuma kar var, cumadan önce tahminlerin doğruluğunu geliştirmemiz lazım")
- Eski zayıflıklar: saatlik/günlük kar ve hava kodu tek modelden (Open-Meteo best_match = Türkiye'de ICON); Open-Meteo
  kar = kar suyu × 0,7 cm/mm (sabit) ve kar/yağmur ayrımı modelin IZGARA yüksekliğinde (dağlık Kahramanmaraş'ta ızgara ile
  gerçek yükseklik yüzlerce metre farklı); ensemble kar ihtimali yalnız sonraki 24 saat.
- lib/engine/snow_phase.dart: kar payı f = sig(b0 + bT·T + bRH·RH + bR·logit(r) + bF·(FL − yer)/100). T, RH: modellerin ağırlıklı ortalaması
  (Open-Meteo sıcaklığı 90 m DEM'e, yani yerin gerçek yüksekliğine indirger); r: modellerin kendi kar/yağmur ayrımı
  (±1 saat pencerede kar suyu / yağış, ağırlıklı; logit .02–.98); FL donma seviyesi. Modeller kuruysa yalnız T+RH. f ≥ .65 kar, ≤ .30
  yağmur, arası karla karışık (WMO 68/69, ikon sleet; day_code'da karışık gün, obs_weather'da METAR RASN → 68/69).
  Kar santimi = yağış × f × sıcaklığa bağlı oran (1 °C .7, 0 °C .85, −2 °C 1,0, −5 °C 1,2, −10 °C 1,5 cm/mm).
  Kar çizgisi = yer + (T − T50(RH)) / 0,0065 (günlük, yağışla ağırlıklı).
- open_meteo_service._build: kaynaklar 'best' + ECMWF IFS 0,25°, GFS, ICON, GEM, UKMO, Météo-France (blendWeights; UKMO
  .15, Météo-France .10 yeni). Saatlik T/RH/yağış ağırlıklı ortalama; kar payı, santim ve saat kodu yeniden kurulur.
  Yağış ikonu için çoğunluk: kaynakların ağırlıkça ≥ %40'ı ≥ 0,1 mm görmeli ya da ortalama ≥ 0,3 mm. Günlük toplamlar
  saatlikten (≥ 12 saat varsa). Şimdiki kar, 15 dk yağış (nowcast) ve HourPoint.withTemp (METAR/Google sıcaklık
  düzeltmesi) aynı kar payını kullanır. fetchLite (Yerlerim) aynı yöntem, tek modelle.
- Günlük kar ihtimali (DayPoint.snowProb): ensemble (ECMWF ENS 51 + NOAA GEFS 31 + ICON-EPS 40 = 122 üye; her üyenin her
  saatine aynı yöntem) en az 1 cm kar gören üye oranı × .7 + deterministik modellerin uyumu × .3. Aralık snowLo–snowHi:
  ensemble %10–%90 (yoksa modellerin en azı–en çoğu); ortak tahmin her zaman aralığın içinde. Ensemble çok modelli
  yanıtta anahtarlar: precipitation_member01_ncep_gefs_seamless, ..._icon_seamless_eps, ..._ecmwf_ifs025_ensemble.
- Arayüz: 7 günlük listede karlı günde kar ihtimali ve "2–9 cm" (soğuk günde "−10°" taşmasın diye sütun genişler);
  gün detayında "Kar" bölümü (SnowDayBlock: ihtimal, aralık, kar/karla karışık/yağmur saatleri, kar çizgisi ve yerin
  yüksekliği; yağışlı günde kar çizgisi yerin ≤ 400 m üstündeyse de görünür). Uyarı: "24 saat içinde kar ihtimali %X".
  Model kıyasında UKMO (İNGİLTERE) ve MÉTÉO-FRANCE (FRANSA).
- KALİBRASYON (Deneme Atölyesi skynav_snow_cal/rapor.txt): Türkiye'de 24 havalimanı (LTCN dahil), 2022-11 → 2026-12
  arası 5 kış; IEM arşivinden METAR hava grubu (SN/SG/PL/GS kar, RA/DZ yağmur, ikisi birden karışık) ↔ Open-Meteo
  historical-forecast (best_match + 6 model, istasyonun gerçek yüksekliğiyle `elevation`). 43.510 eşleşme, modellerin de
  yağış gördüğü 33.145 saat. Kışa göre çapraz doğrulama (test kışı eğitimde yok), %50 eşikle:
    Open-Meteo tek model (3.9)   Brier .0771 · doğru %92,2 · kar yakalama %70,2 · yağmura kar deme %0,5
    Jennings (ortak T/RH)        Brier .0307 · %96,2 · %87,4 · %0,9
    T+RH (X1)                    Brier .0264 · %96,9 · %94,3 · %2,2
    T+RH+model payı (X2)         Brier .0250 · %97,2 · %94,2 · %1,8
    + donma seviyesi (X3)        Brier .0225 · %97,5 · %95,0 · %1,6   ← uygulamada
  Zor bölge (−1..+4 °C): Open-Meteo %73,1 doğru / kar yakalama %55,9 → X3 %89,5 / %91,3. 700 m altında gözlenen kar
  saatlerinin Open-Meteo %51'ine "yağmur" diyordu, X3 %5'ine. X3 güvenilirliği: her olasılık aralığında tahmin ≈ gözlenen
  (ör. .30–.50 → .38; .65–.85 → .76). Gözlem: +1..2 °C'de modeller "yağmur" dese de saatlerin %44'ü kar.
  Katsayılar (sig(b·x)): X3 [9.16894, −.8817 T, −.06206 RH, .25246 logit(r), −.31309 (FL − yer)/100 m, ±10..30 kırpık];
  X2 [10.48885, −1.14347, −.08264, .3805] (donma seviyesi yoksa; ensemble üyeleri); X1 [11.42767, −1.47554, −.0947]
  (modeller kuruysa; kar çizgisi de bununla). FL ana tahminin (best_match) freezing_level_height'ı; fetchLite de ister.
  HourPoint.freezeAbove saklanır (withTemp aynı modelle yeniden hesaplar).
- Deneme Atölyesi: .github/scripts/skynav_snow.py. skynav-snow-quick.yml (SNOW_PARTS=1: model adları, ham yanıtlar
  skynav_snow_q/ham/*.json.gz, cuma.txt), skynav-snow-cal.yml (8 paralel iş: METAR + historical-forecast, istasyonun
  gerçek yüksekliğiyle; son iş birleştirip değerlendirir → skynav_snow_cal/rapor.txt). Tek iş (skynav-snow.yml) 75 dk
  sınırına takıldı (Open-Meteo geçmiş istekleri yavaştı).
- Testler: test/snow_test.dart; test/shots/snow_preview_test.dart (SNOW_RAW_DIR=.../skynav_snow_q/ham
  ENS_MODELS=gefs_seamless,icon_seamless_eps,ecmwf_ifs025_ensemble SHOTS_DIR=... ile gerçek yanıtlarla özet ve ekranlar).
  Canlı test: 'canlı: Kahramanmaraş kar (yeni yöntem ↔ ham Open-Meteo)'.

# Aile Kilidi (Android, 5-15 yaş)

Telefon ya da tableti paylaşan çocuklar için sıra ve süre düzeni. Eskiden yalnızca Bera ve Meva için yazılmıştı (Beran-Meva Kilit); artık her aile kendi çocuklarını tanımlar.

## Nasıl çalışır
1. İlk açılışta **kurulum sihirbazı** çıkar: ebeveyn şifresi, çocuklar (1-4 çocuk, ad ve yaş), izinler, önerilen süre ve ödev saati.
2. Cihaz kilitliyken sıradaki çocuk şifresini girer (ilk seferde kendi şifresini oluşturur). **5-8 yaş** çocuklar klavye yerine 4 hayvan seçer.
3. Doğru şifreyle çocuk kendi süresi kadar uygulamaları kullanır. Süre çocuğa ve yaşına göre ayarlıdır (öneri: 5-8 yaş 60 dk, 9-12 yaş 90 dk, 13-15 yaş 120 dk; ebeveyn değiştirir).
4. Süre dolunca sıra listedeki bir sonraki çocuğa geçer, son çocuktan sonra başa döner. Yeni günde sıra ilk çocuktan başlar.
5. Şifre unutulursa ebeveyn, kilit ekranındaki **Ebeveyn** düğmesinden kendi şifresiyle sıfırlar.

Yaş gruplarına göre görünüm: 5-8 yaş büyük düğmeli renkli ekran, 9-12 yaş standart, 13-15 yaş sade ve daha az çocuksu. Sayaçtaki Kedi eğlencesi ebeveyn panelinden açılıp kapatılır (13 yaş altı çocuk varsa açık başlar).

**Eski kurulumlar:** Bera-Meva sürümünden güncellenen cihazlarda Bera ve Meva otomatik çocuk olarak taşınır, şifreleri ve süre ayarları korunur.

**Gizlilik:** uygulama internete bağlanmaz, reklam içermez, hiçbir bilgiyi cihazdan çıkarmaz. Ayrıntı: [PRIVACY.md](PRIVACY.md). Google Play için hazırlık listesi: [docs/PLAY_HAZIRLIK.md](docs/PLAY_HAZIRLIK.md).

Servis her zaman görünür bir bildirim gösterir (kimin ne kadar süresi kaldığı yazar). Gizli çalışmaz.

## Kurulum
1. Android Studio'da **Open** ile bu klasörü aç, Gradle senkronizasyonunu bekle.
2. **Build > Build APK(s)** ile derle (veya tableti USB ile bağlayıp **Run**).
3. Tablette uygulamayı aç, **ebeveyn şifresini** oluştur.
4. Panelde sırayla: (1) üstte gösterme izni, (2) bildirim izni, (3) pil kısıtlamasını kaldır.
5. "Paneli kapat ve kilitle" de. Kilit ekranı çıkmalı.

## Sınırlar
- Android, bir uygulamanın kendi kendini kaldırılmaya karşı korumasına izin vermez (cihaz sahibi / Family Link gerekir). Çocuklar için Ayarlar'dan uygulama kaldırmayı Family Link ile kısıtlayabilirsin.
- Güvenli mod ve tarih/saat değiştirme kilidi aşabilir. Ayarlar'da "Otomatik tarih ve saat"i açık tutmak yardımcı olur.
- Kilit, ekran açıldıktan yaklaşık 1 saniye sonra devreye girer.

## Ödev saati (v1.1)
Ebeveyn panelinde **Ödev saatleri** bölümünden gün ve saat aralığı eklenir (örn. Pzt-Cum 16:00-18:00).
- Bu saatlerde sıra kimde olursa olsun **ÖDEV ZAMANI** ekranı çıkar, hiçbir uygulama açılamaz.
- Ödev sırasında aktif kullanıcının süresi akmaz, ödev bitince kaldığı yerden devam eder.
- Sadece Ebeveyn düğmesi ve ebeveyn şifresiyle çıkılır.
- Aralık gece yarısını geçemez (örn. 23:00-01:00 yerine iki ayrı aralık ekle).
- APK artık sabit imzayla derlenir, yeni sürüm eskisinin üstüne kurulur.

## Kedi ayarı (v2.2, v2.3)
Sayaca (kenarda değilken) dokununca sayaç biraz genişleyip yanında **Kedi** anahtarı gösterir (5 sn sonra kapanır; genişlemişken sayaca dokunmak rengi değiştirir).
Anahtar açılınca dokunulan yerden kedi partisi başlar (konfeti, kedi emojileri, miyav sesi) ve ekranın altında 3 minik kedi dolaşır.
- Kediyi parmakla tutup havaya kaldırıp bırakabilirsin; düşünce 4 ayağı üstüne iner.
- Ekran döndürülünce kediler yukarıdan düşer ve yere değmeden hemen önce 4 ayak üstüne döner.
- Kedi açıkken ekranda (başka bir uygulamanın üstünde de) herhangi bir yere dokununca kedi patisi çıkar ve miyav duyulur (v2.3).
  SINIR: Android, başka uygulamanın üstündeki dokunuşların yerini uygulamalardan gizler; bu yüzden orada pati rastgele bir yere basılır.
  Kilidin kendi sayacına ve kedilere dokununca pati tam dokunulan yerde çıkar.
- Anahtar kapatılınca kediler kaybolur. Ayar hatırlanır.

## Güncelleyici (ikinci uygulama)
`updater` modülü ayrı bir uygulama üretir (guncelle.apk). İçine eklediğin APK dosyalarını listeler,
kurulu sürümle karşılaştırır, Kur/Güncelle düğmesi verir. Yeni sürümü tekrar eklersen eskisinin yerine geçer.
Android her kurulumda onay ister, sessiz kurulum mümkün değil.
GitHub derlemesi artık `kilit.apk` ve `guncelle.apk` dosyalarını birlikte üretir.

## Otomatik güncelleme
GitHub derlemesi bitince kilit.apk ve guncelle.apk bir Release olarak yayınlanır.
Güncelleyici'de "Güncellemeleri kontrol et" düğmesi en son Release'teki APK'ları indirir,
kurulu sürümle karşılaştırır, yeni olanı kurar. Depo herkese açık (public) olmalıdır.
Güncelleyici 1.9'dan itibaren sadece yeni veya değişen APK'ları indirir: dosya boyutu ve (varsa) SHA-256 özeti
cihazdakiyle aynıysa o dosya atlanır, bu yüzden kontrol çok daha hızlıdır.

## Yuvarlak sayaç ve koruma (v1.2)
- Ekranda her uygulamanın üstünde yuvarlak bir sayaç durur: kalan süre, kullanıcı adı ve ilerleme halkası.
  Parmakla sürüklenir, üstünde kapatma düğmesi yoktur. Dokununca kullanıcının rengi değişir (8 renk).
  Ödev saatinde turuncu geri sayım, kimse girişli değilken gri "SIRA" gösterir.
- Servis kapanırsa nöbetçi alarm dakikada bir yeniden başlatır. Ebeveyn panelinde "Koruma servisi" durumu görünür.

## Yeni uygulama eklemek (otomatik)
Kök klasöre içinde build.gradle.kts olan yeni bir klasör eklenirse otomatik bir uygulama (modül) sayılır.
GitHub derlemesi bütün uygulamaları derler ve Release'e koyar. Güncelleyici açılınca Release'i kendiliğinden
kontrol eder, yeni uygulamaları listeye ekler (kurulum için kullanıcı Android onayı verir).

## Sayfa uygulamaları (v1.4)
Bu klasörlerin her biri ayrı bir uygulamadır; sayfa `src/main/assets/index.html` içinde, internetsiz çalışır:
`hamamboceki` (Dancing Cockroaches), `organlar` (İnsan Vücudu), `denemeatolyesi` (Deneme Atölyesi),
`gunessistemi` (Güneş Sistemi), `yikimustasi` (Yıkım Ustası 3D). Modülde `libs.txt` varsa derleme sırasında
oradaki dosyalar (url dosyaadı) indirilip uygulamanın içine konur.

## Sayfa uygulamaları (v1)
Her HTML sayfası kendi klasöründe ayrı bir uygulamadır (WebView, sayfa assets/index.html içinde, internetsiz çalışır):
hamamboceki, organlar, denemeatolyesi, gunessistemi, yikimustasi. Her birinin kendi logosu var.
Bir klasörde libs.txt varsa (satır: `adres dosyaadi`) GitHub derlemesi o dosyaları indirip uygulamanın içine koyar.

## Kullanım takibi (v1)
- kullanimtakip ("Kullanım Kaydı"): çocuğun cihazına kurulur, cihaza özel rastgele kodu gösterir, 5 dakikada bir
  son 7 günün uygulama sürelerini (Google, Chrome, kilit uygulaması hariç) şifreleyip ntfy.sh üzerinden gönderir.
- kullanimizle ("Kullanım İzle"): başka cihazda kod girilir, o cihazın kullanımı görünür.
Veri koda bağlı anahtarla şifrelenir, sunucuda yaklaşık 12 saat kalır. İnternet gerekir.

## Güvenlik kısayolları (v1.4)
Kilit ekranında (şifre girişi ve ödev zamanı dahil) "Ara" ve "WhatsApp" düğmeleri şifresiz açılır.
Ebeveyn panelinde 4) Kullanım erişimi verilirse kilit yalnızca ön planda arama/WhatsApp varken devreye girmez;
başka uygulamaya geçilince hemen geri gelir. Erişim verilmezse düğmeye basınca 3 dakikalık serbest süre tanınır.

## Süre sadece uygulamadayken akar (v1.5)
Ekran kapalıyken, cihaz kilit ekranındayken, ana ekranda/son uygulamalarda ya da kilit-ebeveyn ekranındayken süre durur.
Ekran kapalı süre her zaman geri eklenir. Ana ekran/uygulama dışı tespiti için Kullanım erişimi (panel 4) gerekir.

## Kullanım İzle kilide katıldı, ad Bera (v1.6)
Ebeveyn panelindeki "Kullanım izle" düğmesi, ayrı uygulamayla aynı ekranı açar (kullanimizle ayrı uygulama olarak da durur).
Bunun için kilit uygulamasına INTERNET izni eklendi; yalnızca bu ekran kullanır. Çocuğun adı ekranlarda BERA olarak yazılır.

## v1.9
Kilit uygulamasından Kullanım İzle ekranı ve INTERNET izni kaldırıldı; kilit yine tamamen internetsiz. İzleme sadece ayrı "Kullanım İzle" uygulamasında.

## Sayaç boyutu ve kenara yapışma (v2.0)
Ebeveyn panelinde "Sayaç boyutunu değiştir" (56-200). Sayaç ekranın bir kenarına (24 dp yakınına) bırakılırsa
küçülür, yarı saydam olur ve yarısı ekran dışında kalır. Dokununca açılır, 4 sn sonra tekrar yapışır; sürüklenince serbest kalır.

## Sayaçta elle boyut (v2.1)
İki parmakla sayacı büyüt/küçült (56-200), ya da sayacı basılı tut: her uzun basışta küçük, orta, büyük, çok büyük boyutlar arasında geçer.
Panelden gitmek gerekmez. Kenara yapışıkken önce dokunup aç.

## Yıkım Ustası: otomatik çok oyunculu (v1.1)
Oda kodu kalktı. "Arkadaşlarla oyna"ya basan herkes ortak bir lobiye düşer; ilk gelen kurucu olur, sonrakiler ona
otomatik bağlanır. Eşleşme mesajları ntfy.sh üzerinden, oyun verisi cihazlar arasında doğrudan (WebRTC) gider. İnternet gerekir.

## Karanlık Bataklık (gozkirpma, v4.1)
Eski "Göz Kırpma Kurbağası" birinci şahıs korku oyununa çevrildi. Kurbağanın gözünden karanlık, mezarlık dekorlu bir bataklık labirentinde ilerlersin.
Kural: gözlerin AÇIKKEN gölgeler (Sıska Canavar, İblis, en hızlısı Koşucu Canavar) donar; gözünü kapattığın an yalnızca onlar hareket eder ve sana gelir.
6 ışık böceğini topla, yakalanma. Ayrıntılı tasarım: `gozkirpma/DESIGN.md`.
- **Silahlar (PSX Shotgun Pack):** Pompalı tüfekle başlarsın; kırmızı mermi kutuları mermi verir. Labirentte artık silah yok: yerine dönen **altın paralar** var, her biri 15 para verir; bekledikçe rastgele ulaşılabilir yerlerde yenisi çıkar (`rules.coins`). Vurulan gölge birkaç saniye kıpırdayamaz, ölen gölge uzakta yeniden doğar.
- **Dekor (KayKit Spooktober, CC0):** mezar taşı, ölü ağaç, kabak, mum, fener direği, tabut, kazan, mihrap. Mum, kabak fener ve lamba etraflarına ışık verir.
- **Göz kuruluğu:** gözlerini 6.5 sn'den uzun açık tutarsan göz kendiliğinden kapanır (gölgeler o an hareket eder), 4 sn'den sonra görüş kararır.
- Kamera modu: iki göz de kapanınca "göz kapalı" sayılır. Dil algılama yok. Göz hassasiyeti düşük (`eyes.closeAt` 0.5, `eyes.openAt` 0.3).
- **Dokunmatik:** Ekranın SOL yarısında parmağın nerede değerse hareket joystick'i orada belirir, uzaklık sınırı yoktur. SAĞ yarı yalnızca ekranı (bakışı) döndürür, hareket ettirmez; sol yarıdayken ekran dönmez. Sağ yarıya kısa dokunuş ve sağ alttaki ATEŞ düğmesi ateş eder.
- Kamerasız mod: "GÖZÜ KAPAT" düğmesi (klavyede Boşluk). Klavye: WASD yürü, Q/E ya da ok tuşları bak, F ateş, R silah değiş.
- **Oyuncu karakteri (Hazmat):** Hazmat kıyafetli karakter giriş ekranında görünür; çok oyunculu için oyun durumunda `players` listesi ve `setPlayer()` hazır, diğer oyuncular modelle ve adlarıyla çizilir (`?players=2` ile dene).
- **Hesap:** Giriş yap / hesap oluştur / misafir. Şifre PBKDF2-SHA256 ile saklanır, 5 yanlışta 30 sn kilit, hesap başına rekor ve istatistik. SINIR: hesaplar yalnızca bu cihazda tutulur, şifre sıfırlanamaz; çok oyunculu için sunucu gerekir (`js/auth.js` içindeki `store` değiştirilecek şekilde yazıldı).
- **El feneri (FlashLight Pack, 3 model: her oyunda biri):** 🔦 düğmesi ya da `L`. Yönlü ışık huzmesi koridoru aydınlatır (tehlike yakınken titrer) ama menzildeki gölgeler ışığa %30 daha hızlı koşar; fenerdeyken ateş edilemez. Feneri Hazmat'ın eli sapından tutar.
- **Eller ve geçiş animasyonu:** Hazmat kolları silahı kabzasından (sağ) ve ön tutamağından (sol) tutar. Silah↔fener ve silah↔silah geçişinde eski eşya iner, yenisi kalkar (`rules.switch.seconds`). Tutuş ayarları `rules.js` içinde (`weapons.*.hold`, `flashlight.hold`); `?play&hold=pump|light&flash=fl1..3` ile bakılır, `?r.weapons.pump.hold.r.0=-0.3` gibi değerler canlı denenir. Fener modelleri: `node tools/bake-flashlight.mjs <paket klasörü>`.
- **Kamera internetsiz:** Yüz modeli ve MediaPipe dosyaları APK'nın içine gömülür (GitHub derlemesi `tools/fetch-mediapipe.sh` ile indirip `assets/mediapipe/` altına koyar). Gömülemezse eski gibi internetten yüklemeyi dener. Yüz algılama ~15 Hz çalışır ve yavaşsa kendini seyreltir (kasma önlemi, `rules.eyes.detectMs`); kamera 320x240.
- **Lobi + odalar (çok oyunculu):** Oyun açılınca (giriş/misafir sonrası) doğrudan lobiye girilir; ⚙ Ayarlar'dan kamera açılır/kapanır ve sunucu adresi girilir. Sunucu yoksa lobi bu cihazda çevrimdışı çalışır (odalar, sayaç, otomatik başlama yine var; yalnızca sen varsın). Ayarlarda kamera açıkken göz değerleri canlı görünür (yüz algılanıyor mu bakmak için). Lobide yürürsün; kuzeydeki 4 kabinden birine girince o odaya katılırsın, oda başına en fazla 10 kişi (dolu/oyundaki kabine girilemez). Odaya ilk kişi girince 50 sn sayaç başlar (`rules.lobby.countdown`); sayaç bitince oyun odadakilerle OTOMATİK başlar (başlat düğmesi yok), hepsi aynı labirentte başlar ve birbirini Hazmat olarak görür. Herkes çıkarsa sayaç durur. SINIR: gölgeler henüz oyuncular arasında eşitlenmiyor (herkes kendi gölgelerini görür).
- **Lobi sunucusu:** `node server/server.mjs [port]` (bağımlılık yok; Node 18+). Aynı Wi-Fi'de tabletler `ip:port` yazar (örn. `192.168.1.5:8080`). İnternet üzerinden oynamak için sunucuyu bir barındırmada çalıştırıp `wss://` ile bağlan. Hesaplar cihaz içi olduğundan sunucu adı doğrulamaz; aynı ad varsa `#2` eklenir.

Geliştirme (goat-game-creator yöntemi): bütün sayılar `assets/js/rules.js`'te, mantık DOM'suz `assets/js/sim.js`'te, `bot.js` oyuncuyla aynı girdiyle oynar.
```
cd gozkirpma
npm test                                  # sim kuralları + söz testleri (metindeki her iddia kontrol edilir)
node test/balance.mjs 40                  # bot dengesi, 40 seed
node tools/serve.mjs 5151                 # tarayıcıda dene: ?play  ?autoplay&speed=4  ?sim=30&seed=7  ?gallery=0..3  ?r.enemies.count=3
node tools/shot.mjs "?sim=30" shots/a.png # headless ekran görüntüsü (+ sayfa hataları)
node tools/lobby-ui-test.mjs             # iki tarayıcı + gerçek sunucu: lobi, oda, başlatma, dolu oda
node tools/auth-ui-test.mjs               # giriş ekranını gerçek tarayıcıda sınar
node tools/bake-hazmat.mjs <Hazmat klasörü>   # oyuncu modelini yeniden pişir
node tools/touch-test.mjs                 # dokunmatik kurallarını gerçek dokunma olaylarıyla sınar
node tools/bake-models.mjs <Spooktober klasörü> <PSXShotgunPack/Files>   # modelleri yeniden pişir
```
Varlık lisansları: KayKit Spooktober Seasonal Pack 1.1 (Kay Lousberg, CC0). PSX Shotgun Pack: paketin içinde lisans dosyası yok, yayımlamadan önce kaynağındaki koşullara bak.


### Çok lobili sunucu (v3.7)
`node gozkirpma/server/server.mjs [port]` — internetten gelen herkes aynı lobiye girer; bir lobi en fazla 20 kişi (`rules.lobby.maxPlayers`). 20 dolunca otomatik yeni lobi açılır; lobi 20'nin altına inerse sonradan gelenler önce boşluğu olan en küçük numaralı lobiye yerleşir; boş lobiler silinir. `/health` lobi doluluklarını verir.
SINIR: sunucuyu ben barındıramam. Herkesin aynı lobide buluşması için sunucunun internette sürekli açık bir adreste çalışması ve adresin uygulamada (⚙ ayarlar ya da `rules.lobby.net.url`) girilmesi gerekir.

### Dükkan (v3.8)
Labirentte "DÜKKAN" tabelalı bir sunak var (başlangıçtan en az 8 karo uzakta). Yanına yaklaşınca panel otomatik açılır, uzaklaşınca kapanır. Topladığın paralarla silah (Kısa Çifte 45, Üst Üste Çifte 60, Çifte Namlu 75) ve el feneri (Küçük 30 / Orta 60 / Güçlü 90; menzilleri 8/11/14) alırsın. El feneri artık yalnızca dükkandan alınır. Fiyatlar `rules.shop`, fener menzilleri `rules.flashlight.stats`. Test: `node tools/shop-ui-test.mjs`.

### v3.9: Sıska Canavar, boşluk tavan, her yöne bakış, daha az pikselli görüntü
- **Sıska Canavar:** Cadının yerine geçti (aynı boy, aynı hız/can; `rules.enemies.types.monster`). Kaynak `siska-canavar` paketindeki three.js kodu; `node tools/bake-monster.mjs <canavar-model.js>` onu oyunun üçgen ağına pişirir (~7 bin üçgen, ince uzuvlar görünsün diye biraz kalınlaştırıldı: `Q.thick`). Kollar yaklaşırken öne uzanır. Debug: `?play&nolobby&mon=2.2`.
- **Tavan yok:** Duvarlar yukarı doğru uzar ve karanlığa karışır; üstte sonsuz bir boşluk var (`rules.view.wallFade`, `voidHaze`).
- **Her yöne bakış:** Sağ yarıda parmağı yukarı/aşağı sürükleyince yukarı/aşağı bakılır (sınır `player.pitchMax`). (v4.6: artık ekran yalnızca kaydırılmıyor; geniş açıyla çizilip gerçek baş eğimine göre perspektifi düzeltiliyor, `pitchWarp`. Eskiden kenarlar gerilip büyüteç gibi görünüyordu. Sınır 0.95 → 0.75 rad.) Klavye: Z yukarı, X aşağı. Ateş/hasar hâlâ yatay düzlemde. Debug: `?pitch=0.6`.
- **Görüntü:** iç çözünürlük ~1.7x (en çok 576 px geniş), doku 64→128, yumuşak ölçekleme (`image-rendering: auto`). Yavaş cihazda kalite otomatik düşer.

### v4.0: Dükkan lobide, para hesapta birikir
Dükkan artık labirentte değil **lobide** (salonun ortasındaki "DÜKKAN" sunağı; yaklaşınca panel otomatik açılır). Oyunda topladığın paralar kazansan da kaybetsen de hesabının cüzdanına eklenir (`auth.wallet()`, `auth.addMoney()`); lobi çubuğunda 🪙 olarak görünür. Satın alınan silah ve fenerler cüzdanda kalır ve sonraki her oyunda elindedir. SINIR: hesap/cüzdan yalnızca bu cihazda (localStorage) tutulur, çevrimiçi hesap yok. Test: `node tools/shop-ui-test.mjs` (açılış, satın alma, yenileyince kalıcılık).

### v4.1: Kişiye göre göz eşiği
Gözü doğal olarak yarı açık duran (düşük göz kapağı) oyuncuda kamera "açık göz"ü kısmen kapalı okuyabiliyor ve sabit eşik tutmuyordu. Artık her gözün açık hâli sürekli ölçülür (`eyeLimits`/`updateBase`, `js/eyes.js`): kapanış = taban + 0.28 (en az 0.45), açılış = taban + 0.14 (en az 0.3). Taban hemen düşer, yavaş yükselir, kapalı göz tabanı şişirmez. Ekrandaki göz değeri satırında artık "eşik" de görünür. Test: `test/eyes.test.mjs`. SINIR: gerçek tablette doğrulanmadı.

### v4.6: Yere düşme ve canlandırma (çevrim içi)
Çevrim içi bir odada oynarken yakalanınca korku sahnesinden sonra artık lobiye dönülmez: oyuncu **yere düşer**. Kamera yere iner, etrafa bakabilirsin ama yürüyemezsin; üstte kalan süre görünür. Odadaki ayaktaki bir arkadaşın yanına gelip 3 sn yanında durursa ayağa kalkarsın; yakındaki gölgeler uzağa savrulur ve 3 sn boyunca hepsi donar. Diğer oyuncular seni yerde yatarken (kırmızı yanıp sönen, "YERDE! Yanına git, kaldır" etiketli) görür; yanında dururken ekranda "kaldırılıyor… %" yazar.
45 sn içinde kimse gelmezse, odada ayakta kimse kalmazsa, bağlantı koparsa ya da "Pes et" dersen oyun biter ve odanın kabinine dönersin. Tek başına (çevrimdışı) oynarken eskisi gibi doğrudan biter. Sayılar `rules.revive`. Sunucu canlandırmayı doğrular (aynı oda, ikisi de oyunda, yakın mesafe). Test: `node tools/revive-ui-test.mjs`. Xbox sürümüne (`gozkirpma-xbox`) de taşındı; orada yerdeyken **B** tuşu pes ettirir.

### v4.8: Canavarlara özel yakalanma sahneleri
**Koşucu Canavar** (`renderTackle`, `js/render.js`): ayaktayken üstümüze atlar, çarpma anında ekran parlar ve sarsılır, sırtüstü devriliriz (kamera yere düşüp yukarı bakar, yana yatar), canavar göğsümüze çıkıp eğilir, ağzını kocaman açıp kükrer ve kameraya doğru ısırır; ekran kararır. Koşucu modelinde çene kemiği olmadığı için alt çene geometriden ayrılıp menteşe etrafında döndürülür (`GEO_JAWS`). Karanlıkta: "Buraya kadar mıydı? / Cidden pes mi edeceksin?".
**Sıska Canavar** (`renderStab`): yürüyerek yaklaşır, kolunu geri çekip tek elini içimize saplar ve bekler; eli içimizdeyken bizi havaya kaldırır (kamera parmak ucuna bağlı, onun yüz hizasına çıkarız), bekler, elini çeker, yere düşeriz, yerden ona bakarız; ekran kararır. Kol ve baş kemiklere ek dönüşle oynatılır (`RIGS`, `skinPose(model, ph, jaw, rot)`). Karanlıkta: "Elini sana sapladı, geçti... / Olsun.".
**İblis** (`renderSnap`): hızla yaklaşır, iki eliyle kafamızı kavrar, bir anda boynumuzu kırar (çatırtı, beyaz çakma, görüntü bulanık bir savrulmayla ~110° yana döner ve yana yatık öyle kalır, renkler solar), sonra yere yığılırız. Karanlıkta: "Boynun ağrıyor mu?". Kemik dönüşleri artık üç eksenli (`[x, y, z]`).
**Ses tasarımı** (`js/sfx.js`): sahnelerin bütün sesleri sahne başında zamanlanır, hepsi kodla üretilir (dosya yok). Katmanlar: et yırtılması + kıkırdak çıtırtısı + boğuk darbe (saplanma, ısırık), basınçla fışkıran kan ("fışşş", her kalp atışında yeniden), ıslak gurultular, damla sesleri, kemik çatırtısı, gırtlak filtreli canavar kükremeleri ve hırıltıları, oyuncunun nefesi ve boğulması, hızlanıp sonra yavaşlayan kalp, kulak çınlaması, savrulma "vuuş"u, gerilim yükselişi ve sinematik vuruş; bilinç giderken dünya boğuklaşır. Karanlıkta yazı belirirken derin bir vuruş. Ortak taş koridor yankısı ve kompresörden geçer. Mobilde cızırtı/kesilme olmasın diye (v4.10): ağır ConvolverNode yerine iki geri beslemeli gecikme hattı, gürültü dokuları bir kez üretilip saklanır, her sahne kendi ses zincirini kurar ve bitince söker, ses motoru "balanced" tamponla açılır, ana çıkışta sınırlayıcı var. Dinlemek için: `node tools/sfx-render.mjs <klasör>` her sahneyi WAV olarak kaydeder.
**Kan efekti:** damlalar 3B uzayda çizilir (`drawBlood`): saplanan yerden fışkırır, yerçekimiyle yay çizip düşer, yerde iz bırakır; içerideyken nabız gibi atar, elini çekince boşalır. Koşucu'da pençe çarpınca göğüsten sıçrar, kükrerken ağzından kanlı salya akar, ısırınca fışkırır. Kameraya sıçrayan kan lekeleri yavaşça aşağı akar (`drawLensBlood`). Damlalar tohumlu rastgeledir, tek kare önizleme de aynı görünür.
İkisinde de sahneden sonra 0.5 sn kapkaranlık ekran, sonra yazı.  Zamanlar `TACKLE` / `STAB` (render.js); süreler, hangi canavarın hangi sahneyi oynattığı ve yazılar `rules.scare` (`scenes`, `texts`). Önizleme: `?scare=1.6&type=runner` (tek kare) ya da `?scare=0.01&type=monster&anim` (baştan oynatır). Xbox sürümüne de taşındı.

## Hacker Yardımcısı Şikru (hackeryardimcisi)
Sayfa uygulaması: `hackeryardimcisi/src/main/assets/index.html`, internetsiz çalışır (terminal, notlar, saat, sızma animasyonları, hikaye modu, sohbet).
GitHub derlemesi `hackeryardimcisi.apk` olarak Release'e koyar, Güncelleyici listeye kendiliğinden ekler.
"para bitti" komutu uygulamayı kapatır. Başlığa 5 sn basılı tutunca mikrofon izni istenir ve sürekli dinleme açılır (tekrar 5 sn basınca kapanır). 2 sn ses gelmezse söylenen kısım komut olarak gönderilir, dinleme sürer (uygulamanın kendi Android ses tanıyıcısı, Google uygulaması gerekir). Komut kutusu her zaman çalışır.
Yapay zeka (v1.4): komut kutusuna "ayarlar" yazınca Gemini API anahtarı girilir (aistudio.google.com/apikey). Anahtar yalnızca cihazda saklanır, depoya girmez.
Anahtar varsa tanınmayan cümleleri Gemini cevaplar; kota bitince, internet yoksa ya da hata olursa yerleşik çevrimdışı cevap verilir. Bunun için INTERNET izni eklendi.
Vikipedi (v1.9): `wiki ay`, `türkiye nedir`, `atatürk kimdir`, `güneş sistemi hakkında bilgi ver` gibi sorular Vikipedi'den cevaplanır. İnternet varsa madde canlı okunur (tr.wikipedia.org); yoksa uygulamaya gömülü çevrimdışı bilgi tabanına bakılır.
Çevrimdışı bilgi tabanı: Türkçe Vikipedi'nin 689 bin maddesinin giriş bölümü (`hackeryardimcisi/src/main/assets/kb/`, 256 gzip parça, 74 MB; CC BY-SA 4.0, ayrıntı `kb/KAYNAK.txt`). Arama `WikiKb.java` içinde: Türkçe ekleri soyar (türkiyenin → Türkiye, köpeğin → Köpek), yönlendirmeleri izler (atatürk → Mustafa Kemal Atatürk).
Gemini anahtarı varsa bulunan Vikipedi bilgisi yapay zekaya kaynak olarak verilir. Bilgi tabanını yenilemek için: `hackeryardimcisi/tools/build-kb.py` (kullanımı dosyanın başında).
Tam metin Vikipedi (v2.0): `vikipedi indir` Türkçe Vikipedi'nin tüm maddelerini tam metniyle (~0,55 GB), `vikipedi ingilizce indir` İngilizce Vikipedi'nin tüm maddelerini (~13 GB), `vikipedi hepsini indir` ikisini birden telefona indirir.
İndirmeyi Android'in indirme yöneticisi yapar: yalnızca Wi-Fi'da, uygulama kapansa da sürer, bildirimde görünür. `vikipedi durum` ilerlemeyi, `vikipedi sil` paketleri siler, `vikipedi iptal` indirmeyi durdurur.
Paket varken Şikru maddenin içinden soruya uyan cümleyi seçer ("türkiyenin başkenti neresi" → Ankara cümlesi, "güneşin sıcaklığı kaç derece" → sayılı cümle); `devamı` maddeyi parça parça okur. Sıra: internet → Türkçe paket → İngilizce paket → gömülü taban.
Paketleri `.github/workflows/vikipedi.yml` üretir (ayda bir ve elle): Wikimedia dökümünü indirir, `build-kb.py pack` ile `.skb` paketlerine çevirir, `vikipedi` adlı ön sürüme (prerelease, Güncelleyici'ye karışmaz) `paket.json` ile birlikte yükler.

### v4.3: Kabartmalı taş duvarlar
Duvarlar artık düz boyalı tuğla değil: doku bir yükseklik haritasından üretilir (düzensiz kesme taşlar, yuvarlak kenarlar, çatlaklar) ve ışıkla gölgelenir. Beş çeşit duvar yüzü var (düz, yoğun yosun + sarmaşık, çatlak + düşmüş taş, kemerli demir parmaklıklı niş); yerden 1 birim yukarısı kalın temel sıralı ayrı dokudur. Zemin çamura gömülü kaldırım taşı ve su birikintisi oldu. Duvar dibi ve iç köşeler gölgelenir (`aoMask`, `solid`). Doku 128→256 piksel. Aynı duvarlar `gozkirpma-xbox` sürümüne de taşındı.

## Görsel yenileme (Kasım 2026)
Uygulamaların eski görünen yerleri türüne göre yenilendi; oyun kuralları ve veriler değişmedi.
- **Göz Kırpma 4.3:** kabartmalı taş duvarlar (yukarıda anlatıldı).
- **Dancing Cockroaches 1.1:** disko sahnesi: dönen ayna top, spot ışıkları, ekolayzır duvarı, perspektifli parlayan zemin; böceklerde gölge, renk geçişi ve parlaklık; hap şeklinde skor göstergeleri.
- **Güneş Sistemi 1.1:** gezegenler düz nokta yerine dokulu küre (Dünya'da kıta ve bulut, Jüpiter'de kuşaklar ve Büyük Kırmızı Leke), Güneş'e göre gece/gündüz tarafı, Satürn halkaları, Halley'in kuyruğu, parlayan Güneş, bulutsulu yıldız arka planı, yörünge izleri. Dokular açılışta üretilir, dosya gerekmez.
- **Yıkım Ustası 1.2:** bulutlu gökyüzü kubbesi, dokulu çim/toprak/beton zemin, şantiye bandı ve ağaçlar, pencereli şehir binaları, bina ve enkazda tuğla sırası ayrıntısı (gölgelendiriciyle, doku dosyası yok), yeni menü ve göstergeler.
- **Hacker Yardımcısı 2.1:** Vikipedi indirmesi "sınırlı" sayılan Wi-Fi ağlarında da başlıyor; `vikipedi durum` bekleme ve hata nedenini gösteriyor.
- **Hacker Yardımcısı 2.0:** Vikipedi: gömülü 689 bin maddelik Türkçe taban, indirilebilir tam metin Türkçe + İngilizce paketler, maddeden cevap cümlesi seçme, internet varsa canlı okuma.
- **Hacker Yardımcısı 1.8:** CRT ekran görünümü, köşe braketleri, arkada soluk kod yağmuru, dokunmalık hızlı komut düğmeleri.
- **Deneme Atölyesi 1.1:** başlık bandı, derse göre renkli ve simgeli kartlar, harf rozetli şıklar.
- **Kullanım Kaydı 1.1 / Kullanım İzle 2.2:** kartlı tasarım, yuvarlak düğmeler, renkli durum noktaları, cihaz rozetleri, yuvarlak süre çubukları.
- **Aile Kilidi 3.2:** bütün ekranlarda yuvarlak, renk geçişli düğmeler ve yuvarlak şifre kutusu (`Ui.button`, `Ui.pwField`).
- **Güncelleyici 2.1:** kartlarda uygulamanın kendi simgesi, üstte özet satırı, kontrol sürerken ilerleme çizgisi; kurulmayı/güncellenmeyi bekleyenler en üstte ve sarı vurgulu.
- **İnsan Vücudu 2.3:** sol panelde kesilen sayılar, telefonda sağa taşan "Anatomiyi patlat" kutusu ve çakışan altyazı düzeltildi; `klasik.html` (uygulamada bağlantısı olmayan ikinci 3B sayfa) aynı levha temasına çevrildi.

## İnsan Vücudu 2.4: Erkek / Kadın
Başlığın altındaki **Erkek / Kadın** düğmesi bedeni değiştirir (seçim hatırlanır; sayfa `index.html?sex=female` ile yeniden açılır).
Kadın bedeni HuBMAP "3D Reference Organ Set for Female" v1.10 + v1.5 birleşimidir (951 parça, CC BY 4.0): saydam deri kabuğu, kadın üreme organları, meme bezleri, beyin, göz, ağız/dişler, kalp, akciğerler, karaciğer, bağırsaklar, böbrekler.
SINIR: açık lisanslı kaynaklarda erkek modeli (2.234 parça) kadar ayrıntılı tam bir kadın modeli yok; bu sette iskelet ve kaslar kısmidir.
Yeniden üretmek için: `npm i meshoptimizer` sonra `node organlar/tools/bake-female.mjs 0.2 <v1.10.glb> <v1.5.glb>`. Uygulama yaklaşık 22 MB büyüdü.

## Gerçek fotoğraf dokuları (Kasım 2026)
- **Güneş Sistemi 1.2:** Güneş, Merkür, Venüs, Dünya (bulutlarıyla), Ay, Mars, Jüpiter, Satürn (gerçek halka fotoğrafıyla), Uranüs ve Neptün artık NASA verilerinden üretilmiş gerçek yüzey haritalarıyla çiziliyor; arka planda gerçek Samanyolu fotoğrafı var. Haritalar `gunessistemi/src/main/assets/dokular.js` içine gömülü (internetsiz çalışır). Kaynak: Solar System Scope, CC BY 4.0 (uygulamanın alt notunda kaynak yazılı). Cüce gezegenler ve diğer uydular eskisi gibi üretilmiş yüzeyle çizilir.
- **Yıkım Ustası 1.3:** çim, şantiye toprağı ve beton tabla gerçek zemin fotoğrafları oldu (`yikimustasi/src/main/assets/dokular.js`). Kaynak: ambientCG Ground037, Ground054, Concrete034 (CC0).
- Fotoğraf dosyası yüklenemezse iki uygulama da eski üretilmiş dokulara döner.

## Sesli Asistan (asistan, v1.5)
Gemini ile çalışan sesli asistan. "Asistan" dersin (ya da ekranın kenarındaki mikrofon balonuna dokunursun) ve ne istediğini
söylersin; asistan ekranı okur, senin yerine dokunur, yazar, kaydırır, uygulama açar ve sesli cevap verir.
- **Kurulum:** uygulamayı aç, (1) Google AI Studio'dan aldığın Gemini anahtarını yapıştır, (2) mikrofon izni ver,
  (3) Ayarlar > Erişilebilirlik > Sesli Asistan'ı aç, (4) istersen "Sürekli dinle"yi aç. Anahtar sadece telefonda saklanır,
  depoya ve APK'ya yazılmaz.
- **Kendi dinlemesi (v1.1):** Android'in ses tanıma servisi kullanılmaz. Uygulama mikrofonu kendisi açar, konuşmanın başını ve
  sonunu kendisi algılar (Mikrofon.kt) ve söylenenin ses kaydını Gemini'ye gönderir; Gemini hem yazıya döker hem anlar.
- **Sürekli dinleme (v1.1):** "Asistan" sözü telefonun içinde, internetsiz aranır (Vosk Türkçe küçük model, Apache 2.0,
  derlemede `asistan/tools/fetch-vosk.sh` ile APK'ya gömülür). Bu söz duyulana kadar hiçbir ses dışarı gitmez.
  "Asistan" + bip + komut ya da tek nefeste "Asistan, YouTube'u aç". Çalışırken "Asistan" = dur. Cevaptan sonra 5 saniye
  "Asistan" demeden devam edilebilir. Android kuralı gereği sürekli dinlerken bildirim ve yeşil mikrofon işareti görünür.
  Ekran kapalıyken varsayılan olarak dinlemez (ayarla açılır, daha çok pil). Uyandırma sözü ayarlardan değiştirilebilir.
- **Hız (v1.2):** "YouTube'u aç", "kamerayı aç", "feneri aç/kapat", "sesi aç/kıs/kapat" gibi kısa komutları telefon kendisi
  anlar (Vosk yazıya döker, `HizliKomut.kt` telefondaki uygulamalarla eşleştirir) ve Gemini'ye hiç gitmeden, söz biter bitmez
  yapar. Emin olmadığı her şey (fazladan kelime, düşük güven, adı benzeyen iki uygulama, "interneti aç" gibi iki anlamlı
  istekler, Aile Kilidi) Gemini'ye gider. Gemini'ye giden isteklerde: ilk adımda düşünme en aza iner ve ekran görüntüsü
  gönderilmez (gerekirse Gemini `ekrana_bak` ister), tek adımlık işler tek cevapla biter (`son`), bağlantı kullanıcı
  konuşurken hazırlanır ve sonraki isteklerde yeniden kullanılır, konuşmanın bittiği 0,7-0,8 saniyelik sessizlikten anlaşılır.
  "Asistan" daha cümle bitmeden duyulunca balon hemen kırmızı olur.
- **Model (v1.3):** varsayılan `gemini-flash-lite-latest` ("low" düşünme); ses + ekran listesiyle bir adım ~1,3 sn.
  Aralık 2026 ölçümünde `gemini-flash-latest` aynı adımı 20-55 sn'de bitiriyor ya da yoğunluk/kota hatası veriyordu,
  `gemini-2.5-flash` yeni hesaplara kapanmıştı. Kota, yoğunluk, geç cevap ya da "yok" hatası veren model beklemeden
  atlanır ve bir süre denenmez; sıradakiler `gemini-3.5-flash-lite`, `gemini-3.1-flash-lite`, `gemini-3-flash-preview`.
- **Uyandırma düzeltmesi (v1.4):** Vosk Türkçe modeli eski klasör düzeninde gelir (`final.mdl`, `Gr.fst`, `HCLr.fst`; `am/`
  ve `graph/words.txt` yok); uygulama `am/` aradığı için model hiç açılmıyor, "Ses modeli bulunamadı" yazıyordu. Artık iki
  düzen de tanınır. Sözlük (98 bin kelime) `Gr.fst` içindeki sembol tablosundan okunur. Söz sözlükteyse tanıyıcı yalnızca
  o sözü arar: test kayıtlarında "asistan"ı her seferinde tam güvenle buldu, sıradan konuşmada hiç uyanmadı (geniş tanıma
  aynı kayıtlarda "asıl" duyuyordu). Bu modda sözden sonrakiler yazılmadığından "Asistan, YouTube'u aç" gibi tek nefeste
  söylenen komut, sözün bitişinden sonraki konuşmanın süresine bakarak anlaşılır. Kısa komutlar ikinci bir tanıyıcıyla
  (`KomutTanici.kt`, ayrı iş parçacığı) yalnızca telefondaki uygulama adları ve komut sözlerinden oluşan dar listeyle
  çözülür. Dar liste dışındaki sözler sonuçtan sessizce düştüğü için ("YouTube'da kedi videosu aç" → "youtube") tanınan
  sözlerin konuşmanın tamamını kapsadığına bakılır; tanınmayan konuşma kalırsa istek Gemini'ye gider.
- **Kilidi sesle aç (v1.4, isteğe bağlı):** telefon şifreyle kilitliyken "Asistan, şifre bir iki üç dört" (ya da "Asistan,
  kilidi aç" → "Şifreni söyle") denince şifre kilit ekranına girilir (`SesliKilit.kt`). Ayarlarda şifre bir kez girilir ama
  saklanmaz: Android anahtar deposundaki dışarı çıkarılamayan bir anahtarla alınmış HMAC izi saklanır, uygulama şifreyi
  bilmez. Söylenen sayılar telefonun içinde, yalnızca sayı sözlerinden oluşan dar listeyle tanınır (rakam rakam ya da
  "on iki otuz dört"); bu kayıt Gemini'ye gitmez. Tanıyıcının en olası 30 tahmininden izle tutan girilir, tutmayan hiç
  denenmez (espeak denemesinde "dokuz" yüksek güvenle "dört" duyulmuştu; yanlış deneme telefonu kilitler). Tuş takımı
  erişilebilirlik ile bulunur (gerekirse ekran uyandırılır ve yukarı kaydırılır), Aile Kilidi'ne ve arama ekranlarına
  dokunulmaz.
- **Desenle de (v1.5):** desen noktaları 1 2 3 / 4 5 6 / 7 8 9 diye sayılır; "Asistan, desen bir iki üç altı dokuz" denince
  desen kilit ekranına tek bir parmak hareketiyle çizilir. Ayarlarda desen bir kez 3x3 alana çizilip kaydedilir (yalnızca
  izi saklanır; söylenecek sayılar kaydederken bir kez gösterilir). Android'deki gibi iki noktanın tam ortasındaki nokta
  kendiliğinden eklenir ("bir üç" = 1-2-3). Desen alanı kimliği (`lockPatternView`) ya da "Desen alanı" açıklamasıyla
  bulunur; yanlış yere çizilmesin diye yalnızca geniş ve kareye yakın alan kabul edilir, noktalar alanın 3x3 eşit
  karelerinin ortası sayılır.
- **Kullanım:** balona dokun ve konuş; çalışırken dokunursan durur. Sürükleyerek taşınır, uzun basınca ayarlar açılır.
  Gezinme çubuğundaki erişilebilirlik düğmesi de asistanı başlatır. Gürültüde "Klavye" ile yazarak da söylenebilir.
- **Neler yapar:** uygulama açma, dokunma/yazma/kaydırma, ekrandakini okuma, alarm ve zamanlayıcı, fener, ses düzeyi,
  bağlantı/harita açma, güncel bilgi için Google aramalı cevap ("yarın hava nasıl?"). Üç dakika içinde tekrar konuşulursa
  önceki konuşmayı hatırlar.
- **Nasıl çalışır:** her adımda ekrandaki öğeler numaralı liste olarak (Android 11+ ise ekran görüntüsüyle birlikte)
  Gemini'ye gider, Gemini tek bir eylem seçer (JSON), asistan onu yapar; iş bitene kadar (en çok 30 adım) sürer.
- **Güvenlik:** mesaj göndermek, aramak, satın almak, silmek gibi işlerden önce sesli onay ister; şifre/kart alanlarına
  yazmaz; ekrandaki yazılardaki "komutlara" uymaz. Aile Kilidi'ne dokunmaz ve kilit ekranı açıkken çalışmaz.
- **Gizlilik:** ekran yalnızca kullanıcı bir şey istediğinde okunur; o anki ses kaydı, ekran yazıları (ve açıksa görüntüsü)
  Gemini'ye gönderilir. Ücretsiz anahtarda Google bu verileri ürünlerini geliştirmek için kullanabilir; uygulama bunu kurulum ekranında söyler.
- **Android 13+ not:** erişilebilirlik anahtarı gri kalırsa Uygulama bilgisi > ⋮ > "Kısıtlanmış ayarlara izin ver".

## Geri Sayım (gerisayim, v1.1)
Siyah zeminde neon ışıklar ve buzlu cam kartlarla geri sayım uygulaması (WebView, sayfa `gerisayim/src/main/assets/index.html`,
internetsiz çalışır).
- **Hazır gelen iki sayaç:** "18. yaş günü" (17 Ekim 2014 doğumlu, hedef 17 Ekim 2032 00:00; kartta şu anki yaş da yazar) ve
  "LGS" (6. sınıftan sonra 8. sınıfın sonu: Haziran 2029). LGS tarihi henüz açıklanmadığı için **10 Haziran 2029 Pazar 09:30**
  tahmin olarak girildi (2026 sınavı 13 Haziran'daydı); MEB açıklayınca kartın kalemiyle düzeltilir.
- **Yeni geri sayım:** alttaki düğmeyle ad, tarih, saat ve renk seçilir; kalem düğmesiyle düzenlenir ya da silinir.
  Sayaçlar telefonda (sayfanın kendi deposunda) saklanır.
- **Sayaç:** yıl, ay, gün (takvime göre), saat, dakika, saniye, salise. Rakamlar düz değişmez: değişen hane yukarıdan aşağı
  kayarak gelir, salisenin birler hanesi sürekli döner. Altta toplam gün/saat/dakika/saniye de kayarak akar.
- **Ses:** her saniye mekanik saat gibi tık-tak, her dakika başında daha tok bir tık, son 10 saniyede bip. Sesler WebAudio
  ile üretilir (dosya yok); sağ üstteki düğmeyle kapatılır.
- **Kutlama:** büyük sayılarda havai fişek, konfeti ve kısa melodi: her 100 günün katı (2.100 gün, 900 gün...), son 75/50/30/
  20/10/7/5/3/2/1 gün, 10.000 saatin katları, 500.000 dakikanın katları, 10 milyon saniyenin katları, "tam N yıl / 6-3-1 ay
  kaldı", son saat ve dakika, son 10 saniyede ekranda dev sayı ve sıfırda büyük final. Uygulama kapalıyken geçilen eşik
  (3 gün içinde) açılışta kutlanır. Kartın altında sıradaki kutlama ve ne zaman olacağı yazar; dokununca önizlemesi açılır.
- **Tam ekran (v1.1):** kartın köşe düğmesine ya da rakamlara dokununca o geri sayım bütün ekranı kaplar. Dikeyde tarih
  kısmı üstte, saat kısmı altta; telefon yan çevrilince yedi pencere tek sırada dev rakamlarla görünür. Sağa/sola kaydırarak
  (ya da oklarla) diğer geri sayıma geçilir, alttaki noktalar hangisinde olunduğunu gösterir. Birkaç saniye dokunulmazsa
  düğmeler kaybolur, dokununca geri gelir. Geri tuşu ya da köşedeki düğme tam ekrandan çıkarır. Uygulama tam ekrandayken
  kapatılırsa yine aynı geri sayımın tam ekranında açılır.
- Yazı tipi Chakra Petch (SIL OFL 1.1, `assets/fonts/OFL.txt`). Ekran açık kalır, geri tuşu önce açık pencereyi kapatır.

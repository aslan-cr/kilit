import 'dart:math';
import '../astro/tonight.dart';
import '../data/models.dart';
import 'alerts.dart';
import 'garden.dart';
import 'nowcast.dart';

String _d(double v) { final r = v.round(); return '${r < 0 ? '−' : ''}${r.abs()}°'; }

/// Maskotun söyleyeceği cümleler, önem sırasıyla (en önemlisi başta). [name] boşsa hitapsız söyler.
/// Saf hesaptır; gerçek veriden üretilir, uydurma bilgi yoktur.
List<String> mascotLines(WeatherSnapshot s, Analysis a, String name, DateTime now, {required String kind}) {
  final n = name.trim();
  // "{n}, ..." → "Ahmet, ..." ya da (ad yoksa) baş harfi büyük "..."
  String say(String text) {
    var t = text;
    if (n.isEmpty) {
      t = t.replaceAll('{n}, ', '').replaceAll(', {n}', '').replaceAll(' {n}', '').replaceAll('{n}', '');
      return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
    }
    return t.replaceAll('{n}', n);
  }

  final out = <String>[];

  // 1) Yağış: şimdi ya da 2 saat içinde
  final nc = Nowcast.of(s.nowcast, now);
  if (nc.wetNow) {
    out.add(say(nc.snow ? '{n}, kar yağıyor! Kardan adam yapmanın tam zamanı.' : '{n}, yağmur yağıyor, şemsiyesiz çıkma!'));
  } else if (nc.startsIn != null) {
    final m = nc.startsIn!;
    out.add(say('{n}, ${Nowcast.when(m, coarse: nc.coarse)} ${nc.snow ? 'kar' : 'yağmur'} ${nc.coarse ? 'başlayabilir' : 'başlıyor'}. ${nc.snow ? 'Atkını' : 'Şemsiyeni'} al!'));
  }

  // 2) Uyarılar (en önemlisi)
  final al = weatherAlerts(s, a, now);
  if (al.isNotEmpty) {
    out.add(say(switch (al.first.key) {
      'storm' => '{n}, gök gürültülü fırtına geliyor. Açık alanda kalma!',
      'blizzard' => '{n}, tipi var! Yola çıkacaksan çok dikkat et.',
      'ice' => '{n}, yollar buz tutabilir. Ayağını sağlam bas!',
      'heavySnow' => '{n}, yoğun kar geliyor. Zincirini unutma!',
      'gale' => '{n}, fırtına esiyor! Şapkanı sıkı tut.',
      'heat' => '{n}, çok sıcak! Gölgede kal, bol su iç.',
      'lentil' => '{n}, mercimek karı yağabilir! Pencereden bak.',
      _ => '{n}, ${al.first.title.toLowerCase()} uyarısı var, dikkat!',
    }));
  }

  // 3) Sıcaklık
  if (s.temp <= -5 || s.feelsLike <= -8) {
    out.add(say('{n}, hava ${_d(s.temp)}, hissedilen ${_d(s.feelsLike)}. Sıkı giyin!'));
  } else if (s.temp >= 30) {
    out.add(say('{n}, tam ${_d(s.temp)}! Gölgede kal, su içmeyi unutma.'));
  }

  // 4) Rüzgâr
  final gust = max(s.windGust, s.windSpeed);
  if (gust >= 12) out.add(say('Rüzgâr saatte ${(gust * 3.6).round()} km hızla esiyor {n}, sıkı tutun!'));

  // 5) UV
  if (s.isDay && s.uv >= 6) out.add(say('{n}, güneş çok güçlü (UV ${s.uv.round()}). Güneş kremi sür!'));

  // 6) Sis
  if (s.visibilityM < 1000) out.add(say('Sis var {n}. Araba kullanıyorsan farlarını yak.'));

  // 7) Bu gece don (bahçe)
  try {
    final g = gardenReport(s, now);
    final f = g.nextFrost;
    if (f != null && !g.snowCover && f.date.difference(DateTime(now.year, now.month, now.day)).inDays <= 0 && now.hour >= 12) {
      out.add(say('Bu gece ${_d(f.air)} don var {n}. Fidanlarını ört!'));
    }
  } catch (_) {}

  // 8) Açık gece: gezegen
  if (!s.isDay && s.cloudCover < 40) {
    try {
      final p = planetsTonight(s.place.lat, s.place.lon, now);
      if (p.isNotEmpty) out.add(say('{n}, gökyüzü açık! Bak, ${p.first.name} görünüyor.'));
    } catch (_) {}
  }

  // 9) Maskotun kendi hâli
  out.add(say(switch (kind) {
    'snow' => 'Brrr! ${_d(s.temp)}, tam benim havam {n}.',
    'melting' => 'Eriyorum {n}! ${_d(s.temp)} bana fazla geldi...',
    'mud' => 'Çamura bulandım ama keyfim yerinde {n}!',
    _ => 'Güneş benim kankam {n}! Gözlüğünü takmayı unutma.',
  }));

  // 10) Yarın
  final tomorrow = s.daily.where((d) => d.date.isAfter(DateTime(now.year, now.month, now.day))).toList();
  if (tomorrow.isNotEmpty) {
    final d = tomorrow.first;
    final wet = d.snowSum >= .5 ? ', kar var' : d.precipSum >= 1 ? ', yağış var' : '';
    out.add(say('{n}, yarın en yüksek ${_d(d.tMax)}, en düşük ${_d(d.tMin)}$wet.'));
  }
  return out;
}

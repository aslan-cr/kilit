// Türkiye'deki kayak merkezleri. tools/places/build.py ile üretilir (elle düzenleme).
// Kaynak: OpenStreetMap katkıcıları (ODbL) lift ve pistleri; adlar OSM, Vikipedi ve GeoNames (CC BY 4.0);
// yükseklikler Copernicus DEM (Open-Meteo Elevation API) ya da SRTM. Konum: pist altındaki en alçak lift istasyonu.
class SkiResort {
  final String name, city;
  /// Pist altı: en alçak lift istasyonunun konumu.
  final double lat, lon;
  /// Pistlerin alt ve üst yüksekliği (m).
  final double base, top;
  final List<String> alt;
  const SkiResort(this.name, this.city, this.lat, this.lon, this.base, this.top, {this.alt = const []});
  double get mid => (base + top) / 2;
  String get fullName => name.contains('Kayak') ? name : '$name Kayak Merkezi';
}

const skiResorts = <SkiResort>[
  SkiResort('Palandöken', 'Erzurum', 39.86779, 41.27572, 2131, 3141, alt: ['Ejder 3200']),
  SkiResort('Konaklı', 'Erzurum', 39.79156, 41.19642, 2320, 3111),
  SkiResort('Kandilli', 'Erzurum', 39.90665, 40.84458, 1738, 1738, alt: ['Kandilli Biathlon']),
  SkiResort('Erciyes', 'Kayseri', 38.59143, 35.46390, 2085, 3331, alt: ['Erciyes Dağı']),
  SkiResort('Uludağ', 'Bursa', 40.10419, 29.14073, 1776, 2135),
  SkiResort('Kartalkaya', 'Bolu', 40.59848, 31.80348, 1854, 2197),
  SkiResort('Kartepe', 'Kocaeli', 40.65097, 30.09530, 1249, 1573),
  SkiResort('Ilgaz', 'Kastamonu', 41.07054, 33.72416, 1820, 2318, alt: ['Ilgaz Dağı', 'Yurduntepe']),
  SkiResort('Sarıkamış', 'Kars', 40.31914, 42.61520, 2153, 2628, alt: ['Cıbıltepe']),
  SkiResort('Davraz', 'Isparta', 37.78280, 30.76200, 1639, 2339, alt: ['Davraz Dağı']),
  SkiResort('Saklıkent', 'Antalya', 36.83786, 30.33377, 1889, 2350),
  SkiResort('Bozdağ', 'İzmir', 38.33166, 28.11534, 1508, 2136),
  SkiResort('Denizli', 'Denizli', 37.31519, 29.19090, 1898, 2297, alt: ['Nikfer', 'Tavas']),
  SkiResort('Salda', 'Burdur', 37.47152, 29.67224, 1805, 1915),
  SkiResort('Ergan', 'Erzincan', 39.63042, 39.50070, 1735, 2960, alt: ['Ergan Dağı']),
  SkiResort('Zigana', 'Gümüşhane', 40.64219, 39.40248, 2049, 2190),
  SkiResort('Mergebütan', 'Hakkâri', 37.57110, 43.67785, 2516, 2826, alt: ['Hakkari Kayak Merkezi']),
  SkiResort('Yedikuyular', 'Kahramanmaraş', 37.64449, 37.04049, 1833, 2029),
  SkiResort('Nemrut', 'Bitlis', 38.57357, 42.27602, 2259, 2782, alt: ['Tatvan']),
  SkiResort('Bitlis', 'Bitlis', 38.40717, 42.09946, 1532, 1741),
  SkiResort('El-Aman', 'Bitlis', 38.48890, 42.19380, 1799, 1799),
  SkiResort('Yıldızdağı', 'Sivas', 40.13686, 36.93630, 1749, 2322, alt: ['Yıldız Dağı']),
  SkiResort('Akdağ', 'Samsun', 40.87680, 35.90819, 1507, 1755, alt: ['Ladik']),
  SkiResort('Abalı', 'Van', 38.27240, 43.21054, 1889, 2414),
  SkiResort('Ovacık', 'Tunceli', 39.34760, 39.21475, 1256, 1404),
  SkiResort('Murat Dağı', 'Kütahya', 38.94450, 29.63080, 1831, 1831),
  SkiResort('Yalnızçam', 'Ardahan', 41.04740, 42.52150, 1962, 1962),
  SkiResort('Atabarı', 'Artvin', 41.14060, 41.76810, 1782, 1782, alt: ['Mersivan']),
  SkiResort('Karacadağ', 'Diyarbakır', 37.71720, 39.83460, 1858, 1858),
  SkiResort('Elmadağ', 'Ankara', 39.80630, 32.96440, 1536, 1536),
  SkiResort('Kop Dağı', 'Bayburt', 40.05909, 40.43196, 1912, 1912),
  SkiResort('Hesarek', 'Bingöl', 38.88689, 40.28880, 1899, 2242),
  SkiResort('Çambaşı', 'Ordu', 40.63509, 37.93955, 1747, 1980, alt: ['Çambaşı Yaylası']),
];

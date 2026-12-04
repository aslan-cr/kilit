#!/usr/bin/env python3
"""SkyNav yer rehberi üreticisi (uygulamanın içinde çalışmaz; veri değişince elle çalıştırılır).

Girdi: Deneme-At-lyesi- deposundaki skynav_places/ dizini. O dizindeki ham veri GitHub Actions ile toplanır
(.github/scripts/skynav_places.py): OpenStreetMap/Overpass (ODbL), GeoNames (CC BY 4.0), Wikidata (CC0),
Vikipedi (CC BY-SA). Yükseklikler OSM "ele" etiketi, Copernicus DEM (Open-Meteo Elevation API) ya da SRTM.

Çıktı:
  assets/places/kahramanmaras.json  Kahramanmaraş'ın yerleri (ilçeler, mahalle ve köyler, mezralar, dağlar,
                                    yaylalar, göller ve barajlar, doğa ve tarihi yerler).
  lib/data/ski_resorts.dart         Türkiye'nin kayak merkezleri (konum: pist altındaki en alçak lift istasyonu).

Hiçbir yer, konum ya da yükseklik uydurulmaz: her satır bir kaynaktaki kayda dayanır. Kayak merkezi listesindeki
adlar da kaynaklardan (OSM alan adları, Vikipedi, GeoNames) gelir; kümelerin hangi merkeze ait olduğu aşağıda
elle eşlenmiştir.

Kullanım: python3 tools/places/build.py <skynav_places dizini>
"""
import collections
import json
import math
import os
import re
import sys

SRC = sys.argv[1] if len(sys.argv) > 1 else '../../Deneme-At-lyesi-/skynav_places'
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))


def load(rel, default=None):
    p = os.path.join(SRC, rel)
    if not os.path.exists(p):
        if default is not None:
            return default
        raise SystemExit(f'eksik: {p}')
    with open(p, encoding='utf-8') as f:
        return json.load(f)


# ---------------------------------------------------------------- ortak

TR_FOLD = {'ç': 'c', 'Ç': 'c', 'ğ': 'g', 'Ğ': 'g', 'ı': 'i', 'I': 'i', 'İ': 'i', 'ö': 'o', 'Ö': 'o', 'ş': 's', 'Ş': 's',
           'ü': 'u', 'Ü': 'u', 'â': 'a', 'Â': 'a', 'î': 'i', 'Î': 'i', 'û': 'u', 'Û': 'u'}


def key(s):
    """Uygulamadaki PlaceCatalog.key ile aynı: "Ahır Dağı" -> "ahir dagi"."""
    s = ''.join(TR_FOLD.get(c, c.lower()) for c in s)
    return ' '.join(re.sub(r'[^a-z0-9]+', ' ', s).split())


def tight(s):
    return key(s).replace(' ', '')


def km(a, b, c, d):
    p = math.pi / 180
    h = math.sin((c - a) * p / 2) ** 2 + math.cos(a * p) * math.cos(c * p) * math.sin((d - b) * p / 2) ** 2
    return 2 * 6371 * math.asin(math.sqrt(h))


def upper_first(s):
    if not s:
        return s
    f = s[0]
    return ({'i': 'İ', 'ı': 'I'}.get(f) or f.upper()) + s[1:]


def num(v):
    if v is None:
        return None
    try:
        m = re.match(r'^\s*(-?\d+(?:[.,]\d+)?)', str(v))
        return float(m.group(1).replace(',', '.')) if m else None
    except ValueError:
        return None


# ---------------------------------------------------------------- Kahramanmaraş

DISTRICTS = ['Afşin', 'Andırın', 'Çağlayancerit', 'Dulkadiroğlu', 'Ekinözü', 'Elbistan', 'Göksun', 'Nurhak',
             'Onikişubat', 'Pazarcık', 'Türkoğlu']
SETTLE = 'cibmkz'          # il merkezi, ilçe merkezi, belde, mahalle, köy, mezra
PRIO = {c: i for i, c in enumerate('cibmkzdygnthl')}


def district(s):
    if not s:
        return None
    s = re.sub(r'\s*[İi]lçesi$', '', str(s)).strip()
    s = re.sub(r',\s*Kahramanmaraş$', '', s)
    return s if s in DISTRICTS else None


def clean_name(n, d=None):
    n = re.sub(r'\s+', ' ', (n or '').strip())
    n = re.sub(r'\s*\((Kahramanmaraş|' + '|'.join(DISTRICTS) + r')[^)]*\)$', '', n)   # Wikidata ayrım ekleri
    n = re.sub(r',\s*(Kahramanmaraş|' + '|'.join(DISTRICTS) + r')$', '', n)
    if d and n.endswith(' ' + d) and len(n) > len(d) + 4:
        n = n[:-len(d) - 1]                                                       # "Kilboz Kalesi Afşin"
    n = re.sub(r'^Kahramanmaraş (?=\S+ Da[ğg])', '', n)                           # "Kahramanmaraş Kızıl Dağı"
    n = re.sub(r'^Kahramanmaraş (?=Boz Dağ)', '', n)
    return upper_first(n.strip())


def strip_mah(n):
    return re.sub(r'\s+(Mahallesi|Mah\.?|Köyü)$', '', n).strip().rstrip('.').strip()


JUNK = re.compile(r'havuz|su deposu|çökeltim|^mezra$|^piknik alanı$|^yeşil alan$|^park$|^anıt$|^lagün$|regülatör|'
                  r'^dsi çağlayancerit$|devlet su işleri|ağaçlık|kayak merkezi|bungalov|karavan|lunapark|kamp alanı', re.I)
GENERIC = {'kale', 'han', 'goz', 'yayla', 'ova', 'mevki', 'mezra', 'koy', 'mahalle', 'mesire yeri', 'piknik yeri'}


def by_name(n, default, peaks=True):
    if re.search(r'[Yy]ayla', n):
        return 'y'
    if re.search(r'Gölyeri$|Göl Yeri$', n):
        return 'n'
    if re.search(r'Göl|Baraj', n):
        return 'g'
    if peaks and re.search(r'Sırtı$|Sırt$|Tepe|Dağ|Burun$|Kayası$|Beli$|Yarı$|Yamacı$|Gediği$|Geçidi$|Kaya$', n):
        return 'd'
    if re.search(r'Kalesi$|[Yy]azıtı$|[Mm]ezarları$|[Hh][öü]y[üu]|Hanı$| Han$|Köprüsü$|Hamamı$|Külliyesi$|Kervansaray', n):
        return 't'
    if re.search(r'Pınar|Ovası$|Vadisi$|Koyağı$|Çukuru$|[Mm]ağara|Gölyeri$|Göl Yeri$|Kanyon|Şelale', n):
        return 'n'
    return default


def classify_osm(t):
    """OSM etiketlerinden (kod, ad). Kod 'm?': şehirde mahalle, kırsalda köy ya da köy mahallesi (sonra karar verilir)."""
    n = clean_name(t.get('name') or '')
    if not n or JUNK.search(n) or key(n) in GENERIC:
        return None
    p = t.get('place')
    if p == 'province':
        return None
    if p == 'city':
        return 'c', n
    if p == 'town':
        return 'i', n
    if p == 'quarter':
        return 'b', n                                        # eski belde merkezleri (Narlı, Helete, Kullar…)
    if p == 'village':
        return 'k', n
    if p in ('neighbourhood', 'suburb') or (t.get('boundary') == 'administrative' and t.get('admin_level') == '8'):
        return 'm?', strip_mah(n)
    if p in ('hamlet', 'isolated_dwelling'):
        return ('y' if re.search(r'[Yy]ayla', n) else 'z'), n
    if p == 'locality':
        return by_name(n, 'l'), n
    nat = t.get('natural')
    if nat in ('peak', 'hill', 'mountain_range', 'scree'):
        return 'd', n
    if nat in ('spring', 'cave_entrance'):
        return 'n', n
    if nat == 'water' or t.get('water'):
        if re.search(r'Göl|Baraj', n):
            return 'g', n
        if re.search(r'Pınar|Sular$', n) or key(n) in ('pinarbasi',):
            return 'n', n
        return 'g', n
    if t.get('waterway') == 'dam':
        return 'g', n
    if t.get('aeroway') == 'aerodrome':
        return 'h', n
    his = t.get('historic')
    if his in ('archaeological_site', 'castle', 'ruins', 'caravanserai', 'tomb', 'monument', 'fort', 'church', 'bridge'):
        return 't', n
    if t.get('leisure') == 'nature_reserve' or t.get('boundary') in ('protected_area', 'national_park'):
        return 'n', n
    if t.get('landuse') == 'forest':
        return ('n', n) if re.search(r'Park|Orman|Koru', n) else None
    tour = t.get('tourism')
    if tour in ('attraction', 'viewpoint', 'picnic_site'):
        return by_name(n, 'n', peaks=False), n          # "Ali Kayası" gezi yeri, dağ değil
    if tour == 'museum':
        return 't', n
    if t.get('mountain_pass') == 'yes':
        return 'd', n
    return None


def same_name(a, b):
    """Aynı yer mi: düzleştirilmiş adlar aynı ya da biri ötekinin eki ("Döngel Mağarası" / "Döngel Mağaraları")."""
    a, b = re.sub('^kahramanmaras', 'maras', a), re.sub('^kahramanmaras', 'maras', b)
    if a == b:
        return True
    if bool(re.search('(lar|ler)i$', a)) != bool(re.search('(lar|ler)i$', b)):
        return False       # "Nurhak Dağları" (sıradağ) ile "Nurhak Dağı" (zirve) ayrı yerler
    n = 0
    for x, y in zip(a, b):
        if x != y:
            break
        n += 1
    short = min(len(a), len(b))
    return short >= 6 and n >= max(6, int(short * .85))


def good_alt(a, name):
    ta, tn = tight(a), tight(name)
    return bool(ta) and ta != tn and not ta.startswith(tn) and key(a) not in GENERIC


def build_km():
    osm = load('km/km_osm.json')
    gn = load('extra/km_geonames.json')
    wd = load('extra2/wd_km_hepsi.json')
    cats = load('extra2/wiki_km_kategoriler.json', {})
    wiki = load('extra/wiki_tr_ilceler.json', {})
    dem_fix = {r[0]: r[1] for r in load('ski2/ski2_dem.json', [])}

    items = []

    def add(name, code, d, lat, lon, ele, alt, src, osm_place=None):
        items.append({'name': name, 'code': code, 'd': d, 'lat': lat, 'lon': lon, 'ele': ele,
                      'alt': {a for a in (alt or []) if good_alt(a, name)}, 'src': src, 'osm_place': osm_place})

    # 1) OpenStreetMap
    for x in osm:
        t = x['tags']
        c = classify_osm(t)
        d = district(x.get('ilce'))
        if not c or not d:
            continue
        code, name = c
        dem = x.get('dem')
        if dem is None:
            dem = dem_fix.get(f"km:{x['t']}{x['id']}")
        ele, odd = dem, False
        if code == 'd':
            e = num(t.get('ele'))
            if e is not None and (dem is None or abs(e - dem) <= 300):
                ele = e                                       # zirve yüksekliği (DEM tepeleri biraz törpüler)
            elif e is not None:
                odd = True                                    # etiket ile konum uyuşmuyor: aynı adlı başka kayıt varsa o kalır
        alt = set()
        for k in ('alt_name', 'old_name', 'loc_name', 'official_name', 'name:tr', 'short_name'):
            for a in str(t.get(k, '')).split(';'):
                alt.add(clean_name(strip_mah(a)) if code == 'm?' else clean_name(a))
        add(name, code, d, x['lat'], x['lon'], ele, alt, 'osm', t.get('place') or ('admin8' if t.get('admin_level') == '8' else None))
        items[-1]['odd'] = odd

    # il merkezi: OSM'deki ele=1164 yanlış (DEM kullanılır); "Maraş" diye de bulunsun
    for it in items:
        if it['code'] == 'c':
            it['alt'].add('Maraş')
            it['d'] = 'Kahramanmaraş'

    # şehir/kasaba merkezleri: yakın VE merkezden çok yüksekte değilse şehir mahallesi (dağ köyleri değil)
    centers = [(it['lat'], it['lon'], {'c': 7.0, 'i': 4.0, 'b': 2.0}[it['code']], it['ele'])
               for it in items if it['code'] in 'cib']

    def urban(lat, lon, ele):
        return any(km(lat, lon, a, b) <= r and (ele is None or ce is None or ele <= ce + 220) for a, b, r, ce in centers)

    # resmi mahalle adları (Vikipedi kategorileri, Wikidata "mahalle" öğeleri, OSM idari sınırları)
    official = collections.defaultdict(set)
    for d, v in cats.items():
        for lst in v.get('members', {}).values():
            for m in lst:
                official[d].add(tight(re.sub(r',\s*' + d + '$', '', m['title'])))
    for x in wd:
        d = district(x.get('admLabel'))
        if d and 'mahalle' in (x.get('types') or ''):
            official[d].add(tight(x['itemLabel']))
    for it in items:
        if it['osm_place'] == 'admin8':
            official[it['d']].add(tight(it['name']))

    # "Karacasu Ferhuş", "Helete Cumhuriyet": yakındaki bir yerleşimin adıyla başlıyorsa onun mahallesi
    named = [(tight(it['name']), it['lat'], it['lon']) for it in items if it['code'] in ('b', 'k', 'l', 'i')]

    def part_of(it):
        w = it['name'].split(' ')
        if len(w) < 2:
            return False
        first = tight(w[0])
        return any(n == first and km(it['lat'], it['lon'], a, b) < 6 for n, a, b in named)

    for it in items:
        if it['code'] in ('m?', 'k') and part_of(it):
            it['code'] = 'm'
        if it['code'] == 'm?':
            if urban(it['lat'], it['lon'], it['ele']):
                it['code'] = 'm'
            else:   # kırsalda: resmi adı varsa eski köy, yoksa köyün bir mahallesi
                it['code'] = 'k' if tight(it['name']) in official[it['d']] else 'm'

    # 2) Onikişubat mahalle tablosu (Vikipedi; koordinatlı)
    extra_settle = []
    txt = (wiki.get('Onikişubat') or {}).get('text', '')
    if '== Mahalleler ==' in txt:
        tab = txt.split('== Mahalleler ==', 1)[1].split('|}', 1)[0]
        for row in tab.split('\n|-\n')[2:]:
            cells = [c.lstrip('|').strip() for c in row.strip().split('\n|') if c.strip()]
            if len(cells) >= 5:
                lat, lon = num(cells[3]), num(cells[4])
                if lat and lon and 37 < lat < 39 and 36 < lon < 38:
                    extra_settle.append((clean_name(cells[0]), 'Onikişubat', lat, lon, 'wiki'))

    # 3) Wikidata
    wd_kind = {'hill': 'd', 'mountain': 'd', 'mountain ridge': 'd', 'mountain range': 'd', 'col': 'd',
               'dam': 'g', 'reservoir': 'g', 'lake': 'g', 'national park': 'n', 'cave': 'n', 'plain': 'n',
               'spring': 'n', 'waterfall': 'n', 'canyon': 'n', 'valley': 'n', 'nature reserve': 'n',
               'yayla': 'y', 'plateau': 'y', 'castle': 't', 'fortress': 't', 'archaeological site': 't',
               'ancient city': 't', 'tell': 't', 'caravanserai': 't'}
    wd_add = []
    for x in wd:
        m = re.match(r'Point\(([-\d.]+) ([-\d.]+)\)', x.get('coord') or '')
        d = district(x.get('admLabel'))
        name = clean_name(x.get('itemLabel') or '', d)
        if not m or not name or re.match(r'^Q\d+$', name) or JUNK.search(name):
            continue
        lon, lat = float(m.group(1)), float(m.group(2))
        types = (x.get('types') or '').split('|')
        if any(t in ('mahalle', 'village of Turkey', 'human settlement') for t in types):
            extra_settle.append((name, d, lat, lon, 'wd'))
            continue
        code = next((wd_kind[t] for t in types if t in wd_kind), None)
        if 'dam' in types or 'hydroelectric power station' in types:
            code = 'g'
            name = re.sub(r'\s+ve Hidroelektrik Santrali$', '', name)
        if code:
            wd_add.append((name, code, d, lat, lon))

    # 4) GeoNames
    gn_kind = {'MT': 'd', 'HLL': 'd', 'MTS': 'd', 'RDGE': 'd', 'PK': 'd', 'PASS': 'd', 'UPLD': 'y', 'DAM': 'g',
               'RSV': 'g', 'LK': 'g', 'SPNG': 'n', 'CAVE': 'n', 'PLN': 'n', 'VAL': 'n', 'GRGE': 'n', 'FLLS': 'n',
               'AIRP': 'h'}
    gn_settle, gn_add = [], []
    for x in gn:
        d = district(re.sub(r'\s*İlçesi$', '', x.get('a2') or ''))
        name = clean_name(x['name'], d)
        ele = num(x.get('ele')) or num(x.get('dem'))
        if ele is not None and ele < -100:
            ele = None
        if x['code'] in ('PPL', 'PPLA3', 'PPLX'):
            gn_settle.append((name, d, x['lat'], x['lon'], ele, x['code']))
        elif x['code'] in gn_kind and not JUNK.search(name):
            gn_add.append((name, gn_kind[x['code']], d, x['lat'], x['lon'], ele))

    # ilçesi bilinmeyenler: en yakın OSM yerleşimine göre (10 km'den uzaksa il dışında sayılır)
    settle_pts = [(it['lat'], it['lon'], it['d']) for it in items if it['code'] in 'ibmkz']

    def nearest_d(lat, lon, limit=10):
        best = min(settle_pts, key=lambda p: km(lat, lon, p[0], p[1]))
        return best[2] if km(lat, lon, best[0], best[1]) <= limit else None

    def find(name, codes, lat, lon, r, d=None):
        tk = tight(name)
        for it in items:
            if it['code'] in codes and (d is None or it['d'] == d) and km(lat, lon, it['lat'], it['lon']) <= r:
                if same_name(tight(it['name']), tk) or any(same_name(tight(a), tk) for a in it['alt']):
                    return it
        return None

    # GeoNames: eşleşen yerleşimlere yükseklik (DEM yoksa) ve eski belde bilgisi
    for name, d, lat, lon, ele, code in gn_settle:
        it = find(name, SETTLE, lat, lon, 4, d)
        if it is not None:
            if it['ele'] is None and ele is not None:
                it['ele'] = ele
            if code == 'PPLA3' and it['code'] in 'kmz':
                it['code'] = 'b'

    def gn_ele(name, d, lat, lon):
        return next((e for n2, d2, la, lo, e, c in gn_settle if tight(n2) == tight(name) and d2 == d and km(lat, lon, la, lo) < 4), None)

    # Wikidata / Vikipedi yerleşimleri: OSM'de yoksa eklenir (aynı ilçede 8 km içinde aynı ad varsa aynı yer sayılır)
    added = collections.Counter()
    for name, d, lat, lon, src in extra_settle:
        d = d or nearest_d(lat, lon)
        if not d or find(name, SETTLE, lat, lon, 8, d):
            continue
        ele = gn_ele(name, d, lat, lon)
        add(name, 'm' if urban(lat, lon, ele) else 'k', d, lat, lon, ele, [], src)
        added[src] += 1

    # GeoNames'te olup Wikidata/Vikipedi adıyla doğrulanan, OSM'de olmayan köyler
    confirmed = collections.defaultdict(set)
    for name, d, lat, lon, src in extra_settle:
        if d:
            confirmed[d].add(tight(name))
    for d, v in official.items():
        confirmed[d] |= v
    for name, d, lat, lon, ele, code in gn_settle:
        if not d or tight(name) not in confirmed[d] or find(name, SETTLE, lat, lon, 8, d):
            continue
        add(name, 'b' if code == 'PPLA3' else ('m' if urban(lat, lon, ele) else 'k'), d, lat, lon, ele, [], 'gn')
        added['gn'] += 1

    # doğal ve tarihi yerler: Wikidata ve GeoNames (aynı adla 4 km içinde herhangi bir kayıt yoksa)
    ALL = 'cibmkzdygnthl'
    for name, code, d, lat, lon in wd_add:
        d = d or nearest_d(lat, lon)
        if not d or find(name, ALL, lat, lon, 4):
            continue
        gele = next((e for n2, c2, d2, la, lo, e in gn_add if tight(n2) == tight(name) and km(lat, lon, la, lo) < 3), None)
        add(name, code, d, lat, lon, gele, [], 'wd')
        added['wd-doğa'] += 1
    for name, code, d, lat, lon, ele in gn_add:
        d = d or nearest_d(lat, lon)
        if not d or find(name, ALL, lat, lon, 4):
            continue
        if code == 'h' and any(it['code'] == 'h' for it in items):
            continue
        add(name, code, d, lat, lon, ele, [], 'gn')
        added['gn-doğa'] += 1

    # baraj ve baraj gölü: aynı barajın iki kaydı (gövde + göl) varsa göl kalır
    def base_water(n):
        return tight(re.sub(r'\s*(Baraj Gölü|Barajı|Baraji|Baraj|Göleti|Gölet|Gölü)\s*$', '', n))

    lakes = [it for it in items if it['code'] == 'g' and re.search(r'Göl', it['name'])]
    for it in items:
        if it['code'] == 'g' and re.search(r'Baraj[ıi]?$', it['name']):
            if any(same_name(base_water(l['name']), base_water(it['name'])) and km(it['lat'], it['lon'], l['lat'], l['lon']) < 15 for l in lakes):
                it['drop'] = True

    # aynı yerin iki kaydı: öncelikli tür ve OSM noktası kalır
    radius = {**{c: 5.0 for c in SETTLE}, 'd': 2.0, 'y': 3.0, 'g': 12.0, 'n': 6.0, 't': 2.0, 'h': 5, 'l': 3.0}
    src_rank = {'osm': 0, 'wiki': 1, 'wd': 2, 'gn': 3}
    items = [it for it in items if not it.get('drop')]
    items.sort(key=lambda it: (PRIO[it['code']], it.get('odd', False), src_rank[it['src']], 0 if it['osm_place'] != 'admin8' else 1))

    def rad(it):
        n = it['name']
        if re.search(r'Dağları$|Parkı$|Alanı$|Sahası$|Ovası$|Gölü$|Vadisi$', n):
            return 25.0
        if it['code'] == 'd' and re.search(r'Dağı$|Dağ$', n):
            return 10.0
        if it['code'] == 'k':
            return 12.0        # resmi köy/mahalle adları ilçede tektir
        return radius[it['code']]

    kept = []
    for it in items:
        tk = tight(it['name'])
        group = 'S' if it['code'] in SETTLE else it['code']
        dup = None
        for o in kept:
            og = 'S' if o['code'] in SETTLE else o['code']
            same_group = og == group or (group == 'l' and og == 'S') or ({og, group} == {'d', 'y'})
            if not same_group or (group == 'S' and o['d'] != it['d']):
                continue
            if km(it['lat'], it['lon'], o['lat'], o['lon']) <= rad(it) and same_name(tight(o['name']), tk):
                dup = o
                break
        if dup is not None:
            dup['alt'] |= {a for a in it['alt'] | {it['name']} if good_alt(a, dup['name'])}
            if dup['ele'] is None:
                dup['ele'] = it['ele']
            continue
        kept.append(it)

    # kırsaldaki mahalle ve mezralar: en yakın köy/belde/ilçe merkezi ("Bertiz yakını")
    hubs = [it for it in kept if it['code'] in 'cibk']
    out = []
    for it in kept:
        alt = sorted(a for a in it['alt'] if good_alt(a, it['name']))[:4]
        row = [it['name'], it['code'], it['d'], round(it['lat'], 5), round(it['lon'], 5),
               None if it['ele'] is None else int(round(it['ele'])), ';'.join(alt)]
        if it['code'] in 'mz' and not urban(it['lat'], it['lon'], it['ele']):
            h = min((h for h in hubs if h is not it), key=lambda h: km(it['lat'], it['lon'], h['lat'], h['lon']))
            if km(it['lat'], it['lon'], h['lat'], h['lon']) < 8 and tight(h['name']) != tight(it['name']):
                row.append(h['name'])
        out.append(row)
    order = {d: i for i, d in enumerate(['Kahramanmaraş'] + DISTRICTS)}
    out.sort(key=lambda r: (order.get(r[2], 99), PRIO[r[1]], key(r[0])))
    return out, added


# ---------------------------------------------------------------- kayak merkezleri

BAD_LIFT = {'pylon', 'abandoned', 'disused', 'proposed', 'no', 'goods', 'zip_line', 'station', 'construction'}
SKI_PISTE = {'downhill', 'yes', 'snow_park', 'sled', 'nordic', 'skitour', 'connection'}

# (kısa ad, il, çapa enlem, çapa boylam, diğer adlar). Adlar ve çapa noktaları kaynaklardan:
# OSM kayak alanı/merkez kaydı, Vikipedi "Türkiye'deki kış sporları merkezleri", GeoNames RSRT, Wikidata.
RESORTS = [
    ('Palandöken', 'Erzurum', 39.8598, 41.2753, ['Ejder 3200']),
    ('Konaklı', 'Erzurum', 39.7832, 41.1992, []),
    ('Kandilli', 'Erzurum', 39.9053, 40.8444, ['Kandilli Biathlon']),
    ('Erciyes', 'Kayseri', 38.5587, 35.4929, ['Erciyes Dağı']),
    ('Uludağ', 'Bursa', 40.1040, 29.1329, []),
    ('Kartalkaya', 'Bolu', 40.5885, 31.8068, []),
    ('Kartepe', 'Kocaeli', 40.6509, 30.0959, []),
    ('Ilgaz', 'Kastamonu', 41.0682, 33.7329, ['Ilgaz Dağı', 'Yurduntepe']),
    ('Sarıkamış', 'Kars', 40.3192, 42.6159, ['Cıbıltepe']),
    ('Davraz', 'Isparta', 37.7723, 30.7517, ['Davraz Dağı']),
    ('Saklıkent', 'Antalya', 36.8382, 30.3332, []),
    ('Bozdağ', 'İzmir', 38.3323, 28.1137, []),
    ('Denizli', 'Denizli', 37.3131, 29.1905, ['Nikfer', 'Tavas']),
    ('Salda', 'Burdur', 37.4892, 29.6817, []),
    ('Ergan', 'Erzincan', 39.6095, 39.4954, ['Ergan Dağı']),
    ('Zigana', 'Gümüşhane', 40.6421, 39.4035, []),
    ('Mergebütan', 'Hakkâri', 37.5704, 43.6806, ['Hakkari Kayak Merkezi']),
    ('Yedikuyular', 'Kahramanmaraş', 37.64806, 37.04168, []),
    ('Nemrut', 'Bitlis', 38.5824, 42.2669, ['Tatvan']),
    ('Bitlis', 'Bitlis', 38.4049, 42.0969, []),
    ('El-Aman', 'Bitlis', 38.4889, 42.1938, []),
    ('Yıldızdağı', 'Sivas', 40.1365, 36.9387, ['Yıldız Dağı']),
    ('Akdağ', 'Samsun', 40.8742, 35.9121, ['Ladik']),
    ('Abalı', 'Van', 38.2638, 43.2078, []),
    ('Ovacık', 'Tunceli', 39.3441, 39.2143, []),
    ('Murat Dağı', 'Kütahya', 38.9445, 29.6308, []),
    ('Yalnızçam', 'Ardahan', 41.0474, 42.5215, []),
    ('Atabarı', 'Artvin', 41.1406, 41.7681, ['Mersivan']),
    ('Karacadağ', 'Diyarbakır', 37.7172, 39.8346, []),
    ('Elmadağ', 'Ankara', 39.8063, 32.9644, []),
    ('Kop Dağı', 'Bayburt', 40.05909, 40.43196, []),
    ('Hesarek', 'Bingöl', 38.8889, 40.2889, []),                  # OSM "Hesarek Kayak Merkezi"
    ('Çambaşı', 'Ordu', 40.6303, 37.9378, ['Çambaşı Yaylası']),   # Kabadüz Çambaşı yaylasındaki liftler
]


def build_ski():
    s = load('ski/ski_osm.json')
    dem_fix = {r[0]: r[1] for r in load('ski2/ski2_dem.json', [])}

    def kind(x):
        t = x['tags']
        if 'aerialway' in t:
            return 'lift'
        if 'piste:type' in t:
            return 'piste'
        return 'alan'

    geo = []
    for x in s:
        t = x['tags']
        k = kind(x)
        if k == 'lift' and (t['aerialway'] in BAD_LIFT or 'water' in t.get('sport', '')):
            continue
        if k == 'piste' and t['piste:type'] not in SKI_PISTE:
            continue
        if k == 'alan' or 'a' not in x:
            continue
        for e in ('a', 'b'):
            if x.get('dem_' + e) is None:
                x['dem_' + e] = dem_fix.get(f"{x['t']}{x['id']}:{e}")
        geo.append(x)

    # tek bağlantılı kümeleme: uçları 2,5 km'den yakın lift/pistler aynı merkez
    pts = []
    for i, x in enumerate(geo):
        pts += [(x['a'][0], x['a'][1], i), (x['b'][0], x['b'][1], i), (x['lat'], x['lon'], i)]
    pts.sort()
    par = list(range(len(geo)))

    def f(i):
        while par[i] != i:
            par[i] = par[par[i]]
            i = par[i]
        return i

    for a in range(len(pts)):
        for b in range(a + 1, len(pts)):
            if pts[b][0] - pts[a][0] > .025:
                break
            if pts[a][2] != pts[b][2] and km(pts[a][0], pts[a][1], pts[b][0], pts[b][1]) < 2.5:
                ra, rb = f(pts[a][2]), f(pts[b][2])
                if ra != rb:
                    par[ra] = rb
    clusters = collections.defaultdict(list)
    for i in range(len(geo)):
        clusters[f(i)].append(geo[i])

    areas = {(round(x['lat'], 4), round(x['lon'], 4)): x for x in s if kind(x) == 'alan'}

    out, report = [], []
    for name, il, alat, alon, alt in RESORTS:
        best = None
        for c in clusters.values():
            dmin = min(min(km(alat, alon, x[e][0], x[e][1]) for e in ('a', 'b')) for x in c)
            if dmin < 4 and (best is None or dmin < best[0]):
                best = (dmin, c)
        if best:
            c = best[1]
            pistes = [x for x in c if kind(x) == 'piste' and x['tags']['piste:type'] in ('downhill', 'yes', 'snow_park')]
            lifts = [x for x in c if kind(x) == 'lift']
            if not pistes and not lifts:
                pistes = [x for x in c if kind(x) == 'piste']          # yalnız kuzey disiplini (Kandilli)
            piste_low = min((min(v for v in (x['dem_a'], x['dem_b']) if v is not None) for x in pistes
                             if x['dem_a'] is not None or x['dem_b'] is not None), default=None)

            def low_end(x):
                ends = [(x['dem_' + e], x[e]) for e in ('a', 'b') if x.get('dem_' + e) is not None]
                return min(ends) if ends else None

            def high(x):
                return max((v for v in (x.get('dem_a'), x.get('dem_b')) if v is not None), default=None)

            ski_lifts = []
            for x in lifts:
                le = low_end(x)
                if le is None:
                    continue
                # şehirden çıkan ulaşım teleferiği (Bursa, Kartepe…): pist altının altından başlıyorsa sayılmaz
                access = x['tags']['aerialway'] in ('gondola', 'cable_car')
                if piste_low is not None and le[0] < piste_low - (100 if access else 250):
                    continue
                ski_lifts.append((le, x))
            if ski_lifts:
                (base, (blat, blon)), _ = min(ski_lifts, key=lambda p: p[0][0])
            elif pistes:
                ends = [(x['dem_' + e], x[e]) for x in pistes for e in ('a', 'b') if x.get('dem_' + e) is not None]
                base, (blat, blon) = min(ends)
            else:
                report.append(f'{name}: yükseklik yok, atlandı')
                continue
            tops = [high(x) for _, x in ski_lifts] + [high(x) for x in pistes]
            top = max([v for v in tops if v is not None] + [base])
            out.append((name, il, blat, blon, base, top, alt))
            report.append(f'{name} ({il}): {len(ski_lifts)} lift, {len(pistes)} pist, {base:.0f}–{top:.0f} m')
        else:
            a = min(areas.values(), key=lambda x: km(alat, alon, x['lat'], x['lon']))
            ele = a.get('dem_c') if km(alat, alon, a['lat'], a['lon']) < .5 else None
            if ele is None:
                g = next((x for x in load('extra/tr_geonames_kayak.json') if km(alat, alon, x['lat'], x['lon']) < .5), None)
                ele = num(g.get('ele')) or num(g.get('dem')) if g else None
            if ele is None:
                report.append(f'{name}: konum/yükseklik yok, atlandı')
                continue
            out.append((name, il, alat, alon, ele, ele, alt))
            report.append(f'{name} ({il}): OSM\'de lift yok; merkez noktası {ele:.0f} m')
    return out, report


def dart_str(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"


def write_ski(resorts):
    lines = ["// Türkiye'deki kayak merkezleri. tools/places/build.py ile üretilir (elle düzenleme).",
             '// Kaynak: OpenStreetMap katkıcıları (ODbL) lift ve pistleri; adlar OSM, Vikipedi ve GeoNames (CC BY 4.0);',
             '// yükseklikler Copernicus DEM (Open-Meteo Elevation API) ya da SRTM. Konum: pist altındaki en alçak lift istasyonu.',
             'class SkiResort {',
             '  final String name, city;',
             '  /// Pist altı: en alçak lift istasyonunun konumu.',
             '  final double lat, lon;',
             '  /// Pistlerin alt ve üst yüksekliği (m).',
             '  final double base, top;',
             '  final List<String> alt;',
             '  const SkiResort(this.name, this.city, this.lat, this.lon, this.base, this.top, {this.alt = const []});',
             '  double get mid => (base + top) / 2;',
             "  String get fullName => name.contains('Kayak') ? name : '$name Kayak Merkezi';",
             '}',
             '',
             'const skiResorts = <SkiResort>[']
    for name, il, lat, lon, base, top, alt in resorts:
        a = f", alt: [{', '.join(dart_str(x) for x in alt)}]" if alt else ''
        lines.append(f'  SkiResort({dart_str(name)}, {dart_str(il)}, {lat:.5f}, {lon:.5f}, {base:.0f}, {top:.0f}{a}),')
    lines.append('];')
    with open(os.path.join(ROOT, 'lib/data/ski_resorts.dart'), 'w', encoding='utf-8') as f:
        f.write('\n'.join(lines) + '\n')


def main():
    km_items, added = build_km()
    os.makedirs(os.path.join(ROOT, 'assets/places'), exist_ok=True)
    with open(os.path.join(ROOT, 'assets/places/kahramanmaras.json'), 'w', encoding='utf-8') as f:
        json.dump({'src': 'OpenStreetMap katkıcıları (ODbL), GeoNames (CC BY 4.0), Wikidata (CC0), Vikipedi (CC BY-SA)',
                   'items': km_items}, f, ensure_ascii=False, separators=(',', ':'))
    c = collections.Counter(r[1] for r in km_items)
    print('Kahramanmaraş:', len(km_items), dict(c), 'eklenen:', dict(added))
    print('ilçe başına:', dict(collections.Counter(r[2] for r in km_items)))
    resorts, report = build_ski()
    write_ski(resorts)
    print('kayak merkezi:', len(resorts))
    for r in report:
        print('  ', r)


if __name__ == '__main__':
    main()

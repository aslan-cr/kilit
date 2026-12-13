#!/bin/sh
# "Asistan" uyandırma sözü için internetsiz Türkçe ses tanıma modelini (Vosk small-tr, Apache 2.0, ~35 MB)
# uygulamanın içine koyar. Derleme sırasında (GitHub Actions) çalışır. Kullanım: sh tools/fetch-vosk.sh [hedef klasör]
set -e
OUT="${1:-$(dirname "$0")/../src/main/assets}"
URL="https://alphacephei.com/vosk/models/vosk-model-small-tr-0.3.zip"
mkdir -p "$OUT"
TMP="$OUT/vosk-tr.zip.indiriliyor"
curl -fsSL --retry 3 "$URL" -o "$TMP"
test -s "$TMP"
if command -v unzip >/dev/null 2>&1; then unzip -tq "$TMP"; fi
mv "$TMP" "$OUT/vosk-tr.zip"
ls -l "$OUT/vosk-tr.zip"
# Bilgi: uyandırma sözü modelin sözlüğünde var mı (yoksa uygulama benzer sözcük aramasıyla çalışır)
if command -v unzip >/dev/null 2>&1 && unzip -p "$OUT/vosk-tr.zip" '*/graph/words.txt' 2>/dev/null | cut -d' ' -f1 | grep -qx "asistan"; then
  echo "asistan sozlukte var"
else
  echo "asistan sozlukte yok ya da sozluk dosyasi yok"
fi

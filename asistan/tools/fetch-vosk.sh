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
if command -v unzip >/dev/null 2>&1; then
  # Model dosyası (yeni düzende am/final.mdl, bu modelin eski düzeninde kökte final.mdl) yoksa uygulama dinleyemez
  unzip -l "$OUT/vosk-tr.zip" | grep -q 'final\.mdl$' || { echo "HATA: modelde final.mdl yok"; exit 1; }
  # Bilgi: uyandırma sözü sözlükte var mı (sözlük graph/words.txt ya da Gr.fst içindeki sembol tablosunda)
  if unzip -p "$OUT/vosk-tr.zip" '*/graph/words.txt' 2>/dev/null | cut -d' ' -f1 | grep -qx "asistan" ||
     unzip -p "$OUT/vosk-tr.zip" '*Gr.fst' 2>/dev/null | grep -aq "asistan"; then
    echo "asistan sozlukte var"
  else
    echo "asistan sozlukte yok (uygulama benzer sozcuk aramasiyla calisir)"
  fi
fi

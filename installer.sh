#!/bin/sh
# CiNo IPTV PRO - OpenATV / OpenPLi telnet kurulumu
# Kullanım (telnet / SSH):
#   wget -q --no-check-certificate "https://raw.githubusercontent.com/cino1406/cino-iptv-pro/main/installer.sh" -O - | /bin/sh
# ADRES = bu betiğin ve ipk dosyasının bulunduğu klasörün internet adresi.

VERSION="1.5.47"
BASE_URL="${CINO_BASE_URL:-https://raw.githubusercontent.com/cino1406/cino-iptv-pro/main}"
PACKAGE="enigma2-plugin-extensions-cinoiptvpro-atv-pli"
IPK="${PACKAGE}_${VERSION}_all.ipk"
TMP_IPK="/tmp/${IPK}"

echo "=================================================="
echo "  CiNo IPTV PRO ${VERSION} kurulumu başlıyor"
echo "=================================================="

if ! command -v opkg >/dev/null 2>&1; then
    echo "HATA: opkg bulunamadı. Bu paket OpenATV / OpenPLi içindir."
    echo "Dreambox (DreamOS) için .deb sürümünü kullanın."
    exit 1
fi

FREE_KB=$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')
if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 20000 ]; then
    echo "HATA: /tmp içinde yeterli boş alan yok (${FREE_KB} KB)."
    exit 1
fi

download() {
    rm -f "$2"
    if command -v wget >/dev/null 2>&1; then
        wget -q --no-check-certificate -T 30 "$1" -O "$2" 2>/dev/null && [ -s "$2" ] && return 0
    fi
    if command -v curl >/dev/null 2>&1; then
        curl -k -s -L --max-time 120 "$1" -o "$2" && [ -s "$2" ] && return 0
    fi
    rm -f "$2"
    return 1
}

echo "> Paket indiriliyor..."
if ! download "${BASE_URL}/${IPK}" "$TMP_IPK"; then
    echo "HATA: Paket indirilemedi. İnternet bağlantısını ve adresi kontrol edin."
    exit 1
fi

echo "> Eski CiNo paketleri kaldırılıyor (ayarlar korunur)..."
for OLD in enigma2-plugin-extensions-cinoiptvpro \
           enigma2-plugin-extensions-cinoiptvprofhd \
           enigma2-plugin-extensions-cinoiptvpro-openatv-pli; do
    if opkg list-installed 2>/dev/null | grep -q "^${OLD} "; then
        opkg remove --force-depends "$OLD" >/dev/null 2>&1
    fi
done

echo "> Paket kuruluyor..."
if ! opkg install --force-reinstall --force-overwrite "$TMP_IPK"; then
    rm -f "$TMP_IPK"
    echo "HATA: Kurulum başarısız oldu."
    exit 1
fi
rm -f "$TMP_IPK"

# İsteğe bağlı oynatıcılar: gömülü altyazı için exteplayer3 (5002) gerekir.
if ! command -v exteplayer3 >/dev/null 2>&1; then
    echo "> ServiceApp / exteplayer3 yükleniyor (gömülü altyazı için)..."
    opkg update >/dev/null 2>&1
    opkg install enigma2-plugin-systemplugins-serviceapp exteplayer3 >/dev/null 2>&1 \
        && echo "  exteplayer3 kuruldu." \
        || echo "  exteplayer3 kurulamadı (imaj deposunda yok); CiNo yine çalışır."
fi

echo "=================================================="
echo "  CiNo IPTV PRO ${VERSION} kuruldu."
echo "  Enigma2 yeniden başlatılıyor..."
echo "=================================================="
sync
sleep 2
if command -v systemctl >/dev/null 2>&1 && systemctl is-active enigma2 >/dev/null 2>&1; then
    systemctl restart enigma2
else
    init 4
    sleep 4
    init 3
fi
exit 0

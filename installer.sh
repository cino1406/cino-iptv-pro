#!/bin/sh
# CiNo IPTV PRO - telnet kurulumu (Dreambox DreamOS + OpenATV / OpenPLi)
# Kullanım (telnet / SSH):
#   wget -q --no-check-certificate "https://raw.githubusercontent.com/cino1406/cino-iptv-pro/main/installer.sh" -O - | /bin/sh
# DreamOS (Dreambox 2.5 / 2.6) -> FHD .deb paketi, diğer imajlar -> ATV/PLi .ipk paketi.

VERSION="1.5.48"
FHD_VERSION="3.0.36"
BASE_URL="${CINO_BASE_URL:-https://raw.githubusercontent.com/cino1406/cino-iptv-pro/main}"
PACKAGE="enigma2-plugin-extensions-cinoiptvpro-atv-pli"
IPK="${PACKAGE}_${VERSION}_all.ipk"
TMP_IPK="/tmp/${IPK}"
FHD_PACKAGE="enigma2-plugin-extensions-cinoiptvprofhd"
DEB="${FHD_PACKAGE}_${FHD_VERSION}_all.deb"

download() {
    rm -f "$2"
    if command -v wget >/dev/null 2>&1; then
        wget -q --no-check-certificate -T 30 -t 3 "$1" -O "$2" 2>/dev/null && [ -s "$2" ] && return 0
    fi
    if command -v curl >/dev/null 2>&1; then
        curl -k -s -L -f --retry 3 --max-time 300 "$1" -o "$2" && [ -s "$2" ] && return 0
    fi
    rm -f "$2"
    return 1
}

restart_enigma2() {
    sync
    sleep 2
    if command -v systemctl >/dev/null 2>&1 && systemctl is-active enigma2 >/dev/null 2>&1; then
        systemctl restart enigma2
    else
        init 4
        sleep 4
        init 3
    fi
}

# DreamOS tanıma: DreamOS'ta "opkg" yalnızca apt'nin kılıfıdır (apt-opkg),
# bu yüzden opkg'nin varlığına bakmak yetmez.
is_dreamos() {
    [ -f /etc/os-release ] && grep -qi '^ID="\?opendreambox' /etc/os-release && return 0
    [ -x /usr/bin/apt-opkg ] && return 0
    command -v dpkg >/dev/null 2>&1 && ! command -v opkg-cl >/dev/null 2>&1 \
        && [ -x /usr/bin/dreamboxctl ] && return 0
    return 1
}

# ---------------------------------------------------------------- DreamOS
if is_dreamos; then
    echo "=================================================="
    echo "  CiNo IPTV PRO FHD ${FHD_VERSION} kurulumu (DreamOS)"
    echo "=================================================="
    [ -f /etc/os-release ] && . /etc/os-release && echo "> İmaj: ${PRETTY_NAME:-DreamOS}"

    PYV=$(python -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)
    if [ "$PYV" != "2.7" ]; then
        echo "HATA: Python 2.7 gerekli (bulunan: ${PYV:-yok})."
        exit 1
    fi

    FREE_KB=$(df -k / 2>/dev/null | awk 'NR==2 {print $4}')
    if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 40000 ]; then
        echo "HATA: Flash'ta yeterli boş alan yok (en az 40 MB gerekli, boş: ${FREE_KB} KB)."
        exit 1
    fi
    FREE_KB=$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')
    if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 20000 ]; then
        echo "HATA: /tmp içinde yeterli boş alan yok (${FREE_KB} KB)."
        exit 1
    fi

    OLD=$(dpkg-query -W -f='${Version}' "$FHD_PACKAGE" 2>/dev/null)
    [ -n "$OLD" ] && echo "> Kurulu sürüm: ${OLD} (ayarlar ve bağlantılar korunur)"

    echo "> Paket indiriliyor..."
    if ! download "${BASE_URL}/${DEB}" /tmp/cinoiptvpro_kurulum.deb; then
        echo "HATA: Paket indirilemedi. İnternet bağlantısını ve adresi kontrol edin."
        exit 1
    fi
    if [ "$(dd if=/tmp/cinoiptvpro_kurulum.deb bs=7 count=1 2>/dev/null)" != "!<arch>" ]; then
        rm -f /tmp/cinoiptvpro_kurulum.deb
        echo "HATA: İnen dosya geçerli bir .deb paketi değil."
        exit 1
    fi

    echo "> Paket kuruluyor..."
    if ! dpkg -i /tmp/cinoiptvpro_kurulum.deb; then
        echo "> Eksik bağımlılıklar tamamlanıyor..."
        apt-get -f -y install
        if ! dpkg -s "$FHD_PACKAGE" 2>/dev/null | grep -q "^Status: install ok installed"; then
            rm -f /tmp/cinoiptvpro_kurulum.deb
            echo "HATA: Kurulum başarısız oldu."
            exit 1
        fi
    fi
    rm -f /tmp/cinoiptvpro_kurulum.deb

    echo "=================================================="
    echo "  CiNo IPTV PRO FHD $(dpkg-query -W -f='${Version}' "$FHD_PACKAGE" 2>/dev/null) kuruldu."
    echo "  Enigma2 yeniden başlatılıyor..."
    echo "=================================================="
    restart_enigma2
    exit 0
fi

# ---------------------------------------------------------------- OpenATV / OpenPLi
echo "=================================================="
echo "  CiNo IPTV PRO ${VERSION} kurulumu başlıyor"
echo "=================================================="

if ! command -v opkg >/dev/null 2>&1; then
    echo "HATA: opkg bulunamadı. Bu paket OpenATV / OpenPLi içindir."
    exit 1
fi

FREE_KB=$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')
if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 20000 ]; then
    echo "HATA: /tmp içinde yeterli boş alan yok (${FREE_KB} KB)."
    exit 1
fi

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
restart_enigma2
exit 0

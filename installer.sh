#!/bin/sh
# CiNo IPTV PRO - telnet kurulumu (Dreambox DreamOS + OpenATV / OpenPLi)
# Kullanım (telnet / SSH):
#   wget -q --no-check-certificate "https://raw.githubusercontent.com/cino1406/cino-iptv-pro/main/installer.sh" -O - | /bin/sh
# DreamOS (Dreambox 2.5 / 2.6) -> FHD .deb paketi, diğer imajlar -> ATV/PLi .ipk paketi.
#
# DreamOS'ta sürüm seçimi (komutun sonuna eklenir):
#   ... | /bin/sh                -> FHD (native kuruluysa kaldırılıp FHD kurulur)
#   ... | /bin/sh -s native      -> CiNo Native (yalnız Dreambox TWO, DreamOS 2.6)
#   ... | /bin/sh -s atlas       -> Atlas (yalnız Dreambox TWO, DreamOS 2.6)
#   ... | /bin/sh -s fhd         -> FHD
# Ayarlar, bağlantılar ve lisans her geçişte korunur.

VERSION="1.5.73"
FHD_VERSION="3.0.76"
NATIVE_VERSION="2.0.104"
ATLAS_VERSION="3.0.89"
BASE_URL="${CINO_BASE_URL:-https://raw.githubusercontent.com/cino1406/cino-iptv-pro/main}"
PACKAGE="enigma2-plugin-extensions-cinoiptvpro-atv-pli"
IPK="${PACKAGE}_${VERSION}_all.ipk"
TMP_IPK="/tmp/${IPK}"
FHD_PACKAGE="enigma2-plugin-extensions-cinoiptvprofhd"
NATIVE_PACKAGE="enigma2-plugin-extensions-cinoiptvpro-native"
ATLAS_PACKAGE="enigma2-plugin-extensions-cinoiptvproatlas"
CHOICE=$(echo "${1:-}" | tr 'A-Z' 'a-z')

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

# dpkg, imajın kendi eklentilerinden dosya listesi eksik olanlar için her
# kurulumda "files list file ... missing" uyarısı yazar. Kurulumla ilgisi
# yoktur; kullanıcı hata sanmasın diye bu satırlar gösterilmez.
dpkg_quiet() {
    LOG=/tmp/cinoiptvpro_dpkg.log
    dpkg "$@" > "$LOG" 2>&1
    RC=$?
    grep -v "files list file for package" "$LOG"
    rm -f "$LOG"
    return $RC
}

deb_installed() {
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"
}

# CiNo Native ve Atlas motorları yalnız Dreambox TWO (aarch64, enigma2 4.5.1) için derlendi.
native_supported() {
    [ "$(cat /proc/stb/info/model 2>/dev/null)" = "two" ] || return 1
    [ "$(uname -m 2>/dev/null)" = "aarch64" ] || return 1
    case "$(dpkg-query -W -f='${Version}' enigma2 2>/dev/null)" in
        4.5.1*) return 0 ;;
    esac
    return 1
}

# Paketin ihtiyaç duyduğu sistem paketleri kurulmadan önce tamamlanır; böylece
# dpkg yarım kalmış bir kurulum bırakmaz. Pillow her iki sürüm için, libcurl4
# ve libssl1.0.2 yalnız CiNo Native ve Atlas motorları için gereklidir.
any_deb_installed() {
    for P in "$@"; do
        deb_installed "$P" && return 0
    done
    return 1
}

apt_install_first() {
    for P in "$@"; do
        apt-get -y install "$P" >/dev/null 2>&1 && deb_installed "$P" && return 0
    done
    return 1
}

ensure_dreamos_prereqs() {
    MISSING=""
    any_deb_installed python-imaging python-pillow python-pil || MISSING="$MISSING pillow"
    if [ "$CHOICE" = "native" ] || [ "$CHOICE" = "atlas" ]; then
        deb_installed libcurl4 || MISSING="$MISSING libcurl4"
        deb_installed libssl1.0.2 || MISSING="$MISSING libssl1.0.2"
    fi
    [ -z "$MISSING" ] && return 0
    echo "> Gerekli sistem paketleri kuruluyor:$MISSING"
    apt-get update >/dev/null 2>&1
    FAILED=""
    for NEED in $MISSING; do
        case "$NEED" in
            pillow) apt_install_first python-imaging python-pillow python-pil ;;
            *) apt_install_first "$NEED" ;;
        esac
        if [ $? -eq 0 ]; then
            echo "  $NEED kuruldu."
        else
            FAILED="$FAILED $NEED"
        fi
    done
    if [ -n "$FAILED" ]; then
        echo "HATA: Şu sistem paketleri imaj deposundan kurulamadı:$FAILED"
        echo "      İnternet bağlantısını ve imajın paket deposunu kontrol edip komutu yeniden çalıştırın."
        return 1
    fi
    return 0
}

# ---------------------------------------------------------------- DreamOS
if is_dreamos; then
    case "$CHOICE" in
        ""|native|atlas|fhd) ;;
        *) echo "HATA: Bilinmeyen seçenek '${1}'. Geçerli seçenekler: native, atlas, fhd"; exit 1 ;;
    esac
    # Seçeneksiz komut her zaman FHD kurar; native ve atlas yalnız seçenekle.
    [ -z "$CHOICE" ] && CHOICE=fhd
    if [ "$CHOICE" != "fhd" ] && ! native_supported; then
        echo "> UYARI: CiNo Native ve Atlas yalnız Dreambox TWO (DreamOS 2.6) içindir; FHD kurulacak."
        CHOICE=fhd
    fi
    if [ "$CHOICE" = "native" ]; then
        TARGET_PACKAGE="$NATIVE_PACKAGE"; OTHER_PACKAGES="$FHD_PACKAGE $ATLAS_PACKAGE"
        TARGET_VERSION="$NATIVE_VERSION"; TARGET_NAME="Native"; NEED_KB=60000
    elif [ "$CHOICE" = "atlas" ]; then
        TARGET_PACKAGE="$ATLAS_PACKAGE"; OTHER_PACKAGES="$FHD_PACKAGE $NATIVE_PACKAGE"
        TARGET_VERSION="$ATLAS_VERSION"; TARGET_NAME="Atlas"; NEED_KB=60000
    else
        TARGET_PACKAGE="$FHD_PACKAGE"; OTHER_PACKAGES="$NATIVE_PACKAGE $ATLAS_PACKAGE"
        TARGET_VERSION="$FHD_VERSION"; TARGET_NAME="FHD"; NEED_KB=40000
    fi
    DEB="${TARGET_PACKAGE}_${TARGET_VERSION}_all.deb"
    # Atlas dosyasının adında büyük harf var; paket adı küçük harflidir.
    [ "$CHOICE" = "atlas" ] && DEB="enigma2-plugin-extensions-cinoiptvproAtlas_${TARGET_VERSION}_all.deb"

    echo "=================================================="
    echo "  CiNo IPTV PRO ${TARGET_NAME} ${TARGET_VERSION} kurulumu (DreamOS)"
    echo "=================================================="
    [ -f /etc/os-release ] && . /etc/os-release && echo "> İmaj: ${PRETTY_NAME:-DreamOS}"

    PYV=$(python -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)
    if [ "$PYV" != "2.7" ]; then
        echo "HATA: Python 2.7 gerekli (bulunan: ${PYV:-yok})."
        exit 1
    fi

    FREE_KB=$(df -k / 2>/dev/null | awk 'NR==2 {print $4}')
    if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt "$NEED_KB" ]; then
        echo "HATA: Flash'ta yeterli boş alan yok (en az $((NEED_KB / 1000)) MB gerekli, boş: ${FREE_KB} KB)."
        exit 1
    fi
    FREE_KB=$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')
    if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt 20000 ]; then
        echo "HATA: /tmp içinde yeterli boş alan yok (${FREE_KB} KB)."
        exit 1
    fi

    if ! ensure_dreamos_prereqs; then
        exit 1
    fi

    if deb_installed "$TARGET_PACKAGE"; then
        echo "> Kurulu sürüm: $(dpkg-query -W -f='${Version}' "$TARGET_PACKAGE" 2>/dev/null) (ayarlar ve bağlantılar korunur)"
    fi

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

    # Diğer sürüm kuruluysa önce o kaldırılır; ayarlar /etc/enigma2'de kalır.
    for OTHER_PACKAGE in $OTHER_PACKAGES; do
        if deb_installed "$OTHER_PACKAGE"; then
            echo "> Kurulu diğer sürüm kaldırılıyor (ayarlar ve bağlantılar korunur)..."
            dpkg -r "$OTHER_PACKAGE" >/dev/null 2>&1
        fi
    done

    echo "> Paket kuruluyor..."
    if ! dpkg_quiet -i /tmp/cinoiptvpro_kurulum.deb; then
        echo "> Eksik bağımlılıklar tamamlanıyor..."
        apt-get -f -y install
        if ! deb_installed "$TARGET_PACKAGE"; then
            rm -f /tmp/cinoiptvpro_kurulum.deb
            echo "HATA: Kurulum başarısız oldu."
            exit 1
        fi
    fi
    rm -f /tmp/cinoiptvpro_kurulum.deb

    echo "=================================================="
    echo "  CiNo IPTV PRO ${TARGET_NAME} $(dpkg-query -W -f='${Version}' "$TARGET_PACKAGE" 2>/dev/null) kuruldu."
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

# Pillow (PIL) kapak, logo ve QR görselleri için gereklidir; yoksa imajın
# deposundan kurulur. enigma2'nin Python sürümüne uygun paket seçilir.
if command -v python3 >/dev/null 2>&1; then
    PYBIN=python3; PIL_PACKAGES="python3-pillow"
else
    PYBIN=python; PIL_PACKAGES="python-pillow python-imaging"
fi
if ! $PYBIN -c 'from PIL import Image' >/dev/null 2>&1; then
    echo "> Gerekli sistem paketi kuruluyor: Pillow"
    opkg update >/dev/null 2>&1
    for P in $PIL_PACKAGES; do
        opkg install "$P" >/dev/null 2>&1 && break
    done
    if $PYBIN -c 'from PIL import Image' >/dev/null 2>&1; then
        echo "  Pillow kuruldu."
    else
        echo "HATA: Pillow imaj deposundan kurulamadı."
        echo "      İnternet bağlantısını ve imajın paket deposunu kontrol edip komutu yeniden çalıştırın."
        exit 1
    fi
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

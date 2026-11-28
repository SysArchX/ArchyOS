#!/usr/bin/env bash
# Executed inside arch-chroot by build_archyos.sh. The ArchyOS tree is already
# present at /opt/archyos, so this script only configures the root filesystem.
set -euo pipefail

APP_DIR=/opt/archyos
PKG_DIR="$APP_DIR/packaging"

log() { printf '\n[archyos] %s\n' "$*"; }

log "inicializando chaves do pacman"
pacman-key --init
pacman-key --populate archlinuxarm

log "sincronizando e atualizando o sistema base"
pacman -Sy --noconfirm archlinuxarm-keyring || true
pacman-key --populate archlinuxarm || true
pacman -Syu --noconfirm --disable-download-timeout

# Arch Linux ARM ships PySide6 as "pyside6"; keep the Debian-style name as a
# fallback in case the mirror is a derivative.
if pacman -Si pyside6 >/dev/null 2>&1; then
    GUI_PKG=pyside6
    GUI_ALT=python-pyside6
elif pacman -Si python-pyside6 >/dev/null 2>&1; then
    GUI_PKG=python-pyside6
    GUI_ALT=pyside6
else
    echo "[archyos] PySide6 não encontrado nos repositórios configurados" >&2
    exit 1
fi

install_required() {
    local pkg
    for pkg in "$@"; do
        if ! pacman -S --needed --noconfirm --disable-download-timeout "$pkg"; then
            if [ "$pkg" = "$GUI_PKG" ] && [ -n "${GUI_ALT:-}" ] \
               && pacman -S --needed --noconfirm "$GUI_ALT"; then
                GUI_PKG="$GUI_ALT"
                continue
            fi
            echo "[archyos] erro: pacote obrigatório indisponível: $pkg" >&2
            exit 1
        fi
    done
}

log "instalando pacotes essenciais"
install_required \
    python \
    python-psutil \
    "$GUI_PKG" \
    networkmanager \
    bluez \
    bluez-utils \
    pipewire \
    pipewire-pulse \
    wireplumber \
    openssh \
    cloud-guest-utils \
    parted \
    libinput

# Optional extras. The shell already falls back to linuxfb/software rendering,
# so a missing Wayland stack or font package must not abort the image build.
log "instalando complementos opcionais"
for pkg in qt6-wayland qt6-virtualkeyboard xorg-xwayland cage noto-fonts ttf-dejavu; do
    pacman -S --needed --noconfirm --disable-download-timeout "$pkg" \
        || echo "[archyos] aviso: $pkg indisponível, seguindo sem ele" >&2
done

# Touch calibration helpers are optional: some mirrors carry them under a
# different name, and the shell falls back to the stored calibration matrix.
log "instalando utilitários de calibração (opcionais)"
for pkg in xinput-calibrator tslib xorg-xinput; do
    pacman -S --needed --noconfirm --disable-download-timeout "$pkg" \
        || echo "[archyos] aviso: $pkg indisponível, seguindo sem ele" >&2
done

log "ativando serviços"
systemctl enable NetworkManager.service
systemctl enable bluetooth.service
systemctl enable sshd.service
systemctl enable systemd-timesyncd.service || true
systemctl set-default multi-user.target
# The graphical shell owns tty1; mask the getty instance so it never races
# with archyos.service on that terminal.
systemctl mask getty@tty1.service >/dev/null 2>&1 || true

log "instalando unidades e scripts do ArchyOS"
install -d /etc/systemd/system
install -m 644 "$PKG_DIR/archyos.service" /etc/systemd/system/archyos.service
install -m 644 "$PKG_DIR/archyos-banner.service" /etc/systemd/system/archyos-banner.service
install -m 644 "$PKG_DIR/archyos-growfs.service" /etc/systemd/system/archyos-growfs.service
install -m 755 "$PKG_DIR/archyos-session" /usr/local/bin/archyos-session
install -m 755 "$PKG_DIR/archyos-growfs" /usr/local/bin/archyos-growfs
install -d /etc/udev/rules.d
install -m 644 "$PKG_DIR/99-archyos-touch.rules" /etc/udev/rules.d/99-archyos-touch.rules
install -m 644 "$PKG_DIR/99-archyos-backlight.rules" /etc/udev/rules.d/99-archyos-backlight.rules
if command -v usermod >/dev/null 2>&1 && getent group video >/dev/null 2>&1; then
    usermod -aG video alarm >/dev/null 2>&1 || true
fi

systemctl enable archyos.service
systemctl enable archyos-banner.service
systemctl enable archyos-growfs.service

log "configurando áudio (pipewire do root com linger)"
systemctl --global enable pipewire.service pipewire.socket pipewire-pulse.service wireplumber.service || true
mkdir -p /var/lib/systemd/linger
touch /var/lib/systemd/linger/root

log "identidade do sistema"
printf 'ArchyOS\n' > /etc/hostname
if ! grep -q '^127.0.1.1' /etc/hosts; then
    printf '127.0.1.1\tArchyOS\n' >> /etc/hosts
fi
ln -sf /usr/share/zoneinfo/America/Sao_Paulo /etc/localtime
if [ -f /etc/locale.gen ]; then
    sed -i 's/^#pt_BR.UTF-8 UTF-8/pt_BR.UTF-8 UTF-8/' /etc/locale.gen
    locale-gen || true
fi

log "permissões da aplicação"
chmod 755 "$APP_DIR/build_archyos.sh" 2>/dev/null || true
find "$APP_DIR/packaging" -maxdepth 1 -name '*.sh' -exec chmod 755 {} +
chown -R root:root "$APP_DIR"
rm -rf "$APP_DIR/__pycache__"
find "$APP_DIR" -name '__pycache__' -type d -prune -exec rm -rf {} +

log "limpeza do cache do pacman"
pacman -Scc --noconfirm >/dev/null 2>&1 || true

log "configuração concluída"

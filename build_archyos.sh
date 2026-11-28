#!/usr/bin/env bash
#
# ArchyOS image builder for the Raspberry Pi 3B+ (aarch64) with a 3.5" SPI
# touchscreen (ILI9486 + XPT2046) running in portrait 320x480.
#
# Run it on an Arch Linux ARM64 (aarch64) host, as root:
#
#   sudo bash build_archyos.sh
#
# Result: ArchyOS.img.xz, ready to flash on an SD card or USB drive.
#
# Required environment (pinned base image, no floating "latest" fetch):
#   BASE_IMAGE_URL       http(s) URL of the Arch Linux ARM aarch64 tarball
#   BASE_IMAGE_SHA256    SHA-256 of that exact tarball (64 hex digits)
#
# Optional environment:
#   ARCHYOS_VERSION      override the version in packaging/release-config.json
#   ARCHYOS_UPDATE_URL   HTTPS URL used in the generated update manifest
#   ARCHYOS_CHANGELOG    changelog text for the generated update manifest
#
# Options:
#   --size 4G          image size (default 4G; use 8G for the full package set)
#   --output PATH      final .img.xz path (default ./ArchyOS.img.xz)
#   --work DIR         working directory (default ./build)
#   --keep-image       keep the uncompressed ArchyOS.img
#   --no-compress      skip xz compression
#   --reuse-download   reuse an already downloaded root tarball
#   -h, --help         show this help
#
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PKG_DIR="$SCRIPT_DIR/packaging"
RELEASE_CONFIG="$PKG_DIR/release-config.json"

WORK_DIR="$SCRIPT_DIR/build"
OUTPUT="$SCRIPT_DIR/ArchyOS.img.xz"
IMG_SIZE="4G"
BOOT_MB=256
KEEP_IMAGE=0
COMPRESS=1
REUSE_DOWNLOAD=0

BASE_IMAGE_URL="${BASE_IMAGE_URL:-}"
BASE_IMAGE_SHA256="${BASE_IMAGE_SHA256:-}"
TARBALL=""
VERSION=""
GIT_SHA="unknown"
BUILD_TIME=""
CATALOG_SHA256=""
CONFIG_SHA256=""
IMG_SHA256=""
UPDATE_URL=""
CHANGELOG=""

IMG="$WORK_DIR/ArchyOS.img"
MNT_ROOT="$WORK_DIR/mnt/root"
MNT_BOOT="$WORK_DIR/mnt/boot"

LOOP=""
BOOT_DEV=""
ROOT_DEV=""
CHROOT_READY=0

usage() { sed -n '2,/^set -Eeuo pipefail$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' | head -n -1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --size) IMG_SIZE="$2"; shift 2 ;;
        --output) OUTPUT="$2"; shift 2 ;;
        --work) WORK_DIR="$2"; shift 2 ;;
        --keep-image) KEEP_IMAGE=1; shift ;;
        --no-compress) COMPRESS=0; shift ;;
        --reuse-download) REUSE_DOWNLOAD=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "opção desconhecida: $1" >&2; usage; exit 1 ;;
    esac
done

# Recompute the derived paths after option parsing.
IMG="$WORK_DIR/ArchyOS.img"
MNT_ROOT="$WORK_DIR/mnt/root"
MNT_BOOT="$WORK_DIR/mnt/boot"

log() { printf '\n\033[1;36m[ArchyOS]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[ArchyOS] aviso:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[ArchyOS] erro:\033[0m %s\n' "$*" >&2; exit 1; }

# A floating "latest" tarball makes builds unreproducible and unsafe to audit.
validate_base_image() {
    [ -n "$BASE_IMAGE_URL" ] || die "BASE_IMAGE_URL é obrigatório (URL exata do rootfs aarch64)"
    case "$BASE_IMAGE_URL" in
        http://*|https://*) ;;
        *) die "BASE_IMAGE_URL deve começar com http:// ou https://" ;;
    esac
    case "$BASE_IMAGE_URL" in
        *[\"\'[:space:]]*) die "BASE_IMAGE_URL contém caracteres inválidos" ;;
    esac
    [[ "$BASE_IMAGE_SHA256" =~ ^[0-9a-fA-F]{64}$ ]] || \
        die "BASE_IMAGE_SHA256 é obrigatório e deve ter 64 dígitos hexadecimais"
    BASE_IMAGE_SHA256="${BASE_IMAGE_SHA256,,}"

    [ -f "$RELEASE_CONFIG" ] || die "config de fábrica ausente: $RELEASE_CONFIG"
    VERSION="${ARCHYOS_VERSION:-$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$RELEASE_CONFIG" | head -n 1)}"
    [ -n "$VERSION" ] || die "campo version ausente em $RELEASE_CONFIG"
    [ -f "$SCRIPT_DIR/store/catalog.json" ] || die "store/catalog.json ausente (não é possível gerar o manifest)"

    local base_name
    base_name="$(basename -- "${BASE_IMAGE_URL%%\?*}")"
    [ -n "$base_name" ] && [ "$base_name" != "/" ] || die "não foi possível derivar o nome do tarball de BASE_IMAGE_URL"
    TARBALL="$WORK_DIR/$base_name"
}

read_release_metadata() {
    GIT_SHA="$(git -C "$SCRIPT_DIR" rev-parse HEAD 2>/dev/null || printf 'unknown')"
    BUILD_TIME="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    CATALOG_SHA256="$(sha256sum "$SCRIPT_DIR/store/catalog.json" | awk '{print $1}')"
    CONFIG_SHA256="$(sha256sum "$RELEASE_CONFIG" | awk '{print $1}')"
}

CODE_FILE_RE='\.(py|pyi|sh|bash|qml|js|ts|jsx|tsx|json|ya?ml|toml|ini|cfg|service|dts|dtsi)$'
COPY_ENTRIES=(main.py Main.qml apps ui backend icons packaging store README.md)
HOST_ONLY_ENTRIES=(.git build data docs .freebuff shots tests tools .github scripts .gitignore .gitattributes build_archyos.sh inject_ui.sh)
# Runtime directories created in the image skeleton. Existing user data is
# never cleared; the injector only creates missing paths.
DATA_DIRS=(trash notes/history calibration vault/recovery vault/backups vault/previews automations alerts profiles logs screenshots)

is_code_file() { [[ "$1" =~ $CODE_FILE_RE ]]; }

is_known_top_entry() {
    local name="$1" known
    for known in "${COPY_ENTRIES[@]}" "${HOST_ONLY_ENTRIES[@]}"; do
        if [ "$name" = "$known" ]; then return 0; fi
    done
    case "$name" in
        Image|0.fat|*.fat|*.dtb|*.img|*.img.xz|*.xz|*.sha256|*.log|*.enc|*.tmp|*.part|build-archyos.log)
            return 0 ;;
    esac
    return 1
}

# Anything code-like outside the explicit image whitelist is a build error:
# the old `tar ... .` silently copied ~24 GB of images into /opt/archyos.
validate_source_tree() {
    local entry name found
    while IFS= read -r entry; do
        if [ "$entry" = "." ]; then continue; fi
        name="$(basename -- "$entry")"
        if is_known_top_entry "$name"; then continue; fi
        if [ -f "$entry" ]; then
            if is_code_file "$name"; then die "arquivo de código fora da whitelist: $entry"; fi
        elif [ -d "$entry" ]; then
            found="$(find "$entry" \( -name build -o -name .git -o -name __pycache__ \) -prune -o -type f -print \
                | grep -Ei "$CODE_FILE_RE" | head -n 1 || true)"
            [ -z "$found" ] || die "código fora da whitelist em $entry: $found"
        fi
    done < <(find "$SCRIPT_DIR" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)
}

release_mount() {
    local target="$1"
    command -v mountpoint >/dev/null 2>&1 || return 0
    mountpoint -q "$target" || return 0
    umount "$target" 2>/dev/null || umount -l "$target" 2>/dev/null || true
}

# proc/sys/dev/run below the target are only mounted by this script for the
# plain chroot fallback: arch-chroot mounts them itself and its setup fails on
# an already mounted /sys ("sys already mounted or mount point busy").
release_api_mounts() {
    local target
    for target in "$MNT_ROOT/dev/pts" "$MNT_ROOT/dev" "$MNT_ROOT/run" "$MNT_ROOT/sys" "$MNT_ROOT/proc"; do
        if mountpoint -q "$target" 2>/dev/null; then
            umount -R "$target" 2>/dev/null || umount -l "$target" 2>/dev/null || true
        fi
    done
    CHROOT_READY=0
}

cleanup() {
    set +e
    release_mount "$MNT_ROOT/boot"
    release_api_mounts
    # The root filesystem is mounted before the chroot stage, so a failure in
    # extract/configure/copy must still release it here.
    release_mount "$MNT_BOOT"
    release_mount "$MNT_ROOT"
    if [ -n "${LOOP:-}" ]; then
        kpartx -ds "$LOOP" >/dev/null 2>&1 || true
        for _ in 1 2 3 4 5; do
            losetup -d "$LOOP" >/dev/null 2>&1 && break
            udevadm settle >/dev/null 2>&1 || true
            sleep 0.5
        done
        LOOP=""
    fi
}
trap cleanup EXIT INT TERM

check_host() {
    [ "$(id -u)" -eq 0 ] || die "execute como root (sudo bash build_archyos.sh)"
    case "$(uname -m)" in
        aarch64|arm64) ;;
        *) die "host precisa ser aarch64 (detectado: $(uname -m)); use uma máquina Linux ARM64" ;;
    esac
    local missing=()
    for cmd in losetup kpartx parted mkfs.vfat mkfs.ext4 tar curl xz blkid mountpoint sha256sum stat e2fsck partprobe udevadm install python3; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done
    [ ${#missing[@]} -eq 0 ] || die "faltam comandos: ${missing[*]} (Ubuntu/Debian: apt install dosfstools e2fsprogs kpartx parted device-tree-compiler xz-utils; Arch: pacman -S dosfstools e2fsprogs multipath-tools parted dtc xz)"
    if ! command -v arch-chroot >/dev/null 2>&1; then
        warn "arch-chroot ausente; usando chroot puro (mesma arquitetura, sem QEMU)"
    fi
    if ! command -v dtc >/dev/null 2>&1; then
        warn "dtc ausente; será usado o overlay piscreen.dtbo do firmware"
    fi
    for f in "$PKG_DIR/chroot-setup.sh" "$PKG_DIR/archyos.service" "$PKG_DIR/archyos-session" \
             "$PKG_DIR/archyos-growfs" "$PKG_DIR/archyos-banner.service" "$PKG_DIR/archyos-growfs.service" \
             "$PKG_DIR/archyos-safe-mode" "$PKG_DIR/archyos-system-update" \
             "$PKG_DIR/archyos-ui-update" \
             "$PKG_DIR/calibrate-touch.sh" "$PKG_DIR/set-brightness.sh" \
             "$PKG_DIR/hardware-selftest.sh" "$PKG_DIR/release-manifest.example.json" \
             "$PKG_DIR/tft35a.dts" "$PKG_DIR/99-archyos-touch.rules" \
             "$PKG_DIR/99-archyos-backlight.rules" "$PKG_DIR/boot-config.txt" "$PKG_DIR/banner.txt"; do
        [ -f "$f" ] || die "arquivo auxiliar ausente: $f"
    done
}

# ---------------------------------------------------------------- image ------
create_image() {
    log "criando imagem de $IMG_SIZE com BOOT (${BOOT_MB}M/FAT32) e ROOT (EXT4)"
    mkdir -p "$WORK_DIR" "$MNT_ROOT" "$MNT_BOOT"

    # Must run before the image is recreated: after rm the old file is a
    # different inode and `losetup -j` no longer matches it, so the loop device
    # would stay pinned to a deleted file for the rest of the session.
    for stale in $(losetup -j "$IMG" 2>/dev/null | cut -d: -f1); do
        kpartx -ds "$stale" >/dev/null 2>&1 || true
        losetup -d "$stale" >/dev/null 2>&1 || true
    done
    # Loops pinned to an image that was already unlinked only show up as
    # "(deleted)" here, so a failed detach would leak a device per build.
    for stale in $(losetup -a 2>/dev/null | grep -F "$WORK_DIR/" | grep -F '(deleted)' | cut -d: -f1); do
        kpartx -ds "$stale" >/dev/null 2>&1 || true
        losetup -d "$stale" >/dev/null 2>&1 || true
    done

    rm -f "$IMG"
    truncate -s "$IMG_SIZE" "$IMG"

    parted -s "$IMG" mklabel msdos
    parted -s "$IMG" mkpart primary fat32 1MiB "$((BOOT_MB + 1))MiB"
    parted -s "$IMG" mkpart primary ext4 "$((BOOT_MB + 1))MiB" 100%
    parted -s "$IMG" set 1 lba on
    parted -s "$IMG" set 1 boot on

    LOOP="$(losetup --find --show --partscan "$IMG")"
    local base
    base="$(basename "$LOOP")"
    # The kernel already exposes the partitions. kpartx is only a fallback:
    # mapping both puts a device-mapper table on top of /dev/loopNp1 and the
    # kernel node then stays busy for mkfs ("Device or resource busy").
    BOOT_DEV="/dev/${base}p1"
    ROOT_DEV="/dev/${base}p2"

    for _ in $(seq 1 40); do
        [ -b "$BOOT_DEV" ] && [ -b "$ROOT_DEV" ] && break
        partprobe "$LOOP" >/dev/null 2>&1 || true
        udevadm settle >/dev/null 2>&1 || true
        sleep 0.25
    done

    if [ ! -b "$BOOT_DEV" ] || [ ! -b "$ROOT_DEV" ]; then
        warn "partições do kernel ausentes; usando kpartx"
        kpartx -as "$LOOP" >/dev/null 2>&1 || warn "kpartx não mapeou o loop"
        BOOT_DEV="/dev/mapper/${base}p1"
        ROOT_DEV="/dev/mapper/${base}p2"
    fi

    for dev in "$BOOT_DEV" "$ROOT_DEV"; do
        for _ in $(seq 1 40); do
            [ -b "$dev" ] && break
            udevadm settle >/dev/null 2>&1 || true
            sleep 0.25
        done
        [ -b "$dev" ] || die "partição não apareceu: $dev"
    done

    wipefs -a "$BOOT_DEV" "$ROOT_DEV" >/dev/null 2>&1 || true
    mkfs.vfat -F 32 -n BOOT "$BOOT_DEV" >/dev/null
    mkfs.ext4 -q -F -L ROOT "$ROOT_DEV"
    sync
}

# ------------------------------------------------------------ rootfs --------
verify_tarball() {
    local candidate="$1" actual
    actual="$(sha256sum "$candidate" | awk '{print $1}')"
    [ "$actual" = "$BASE_IMAGE_SHA256" ] || \
        die "SHA-256 do rootfs não confere: esperado $BASE_IMAGE_SHA256, obtido $actual"
    log "SHA-256 da imagem base validado"
}

download_rootfs() {
    mkdir -p "$WORK_DIR"
    if [ "$REUSE_DOWNLOAD" = 1 ] && [ -s "$TARBALL" ]; then
        log "reutilizando tarball existente ($(du -h "$TARBALL" | cut -f1))"
        verify_tarball "$TARBALL"
        return
    fi
    log "baixando imagem base fixada: $BASE_IMAGE_URL"
    curl -fL --retry 3 --retry-delay 5 -o "$TARBALL.part" "$BASE_IMAGE_URL"
    verify_tarball "$TARBALL.part"
    mv -f "$TARBALL.part" "$TARBALL"
}

extract_rootfs() {
    log "extraindo o rootfs na partição ROOT"
    mount -t ext4 "$ROOT_DEV" "$MNT_ROOT"
    tar -xzf "$TARBALL" -C "$MNT_ROOT" --numeric-owner

    log "movendo /boot para a partição BOOT"
    mount -t vfat "$BOOT_DEV" "$MNT_BOOT"
    if [ -d "$MNT_ROOT/boot" ]; then
        find "$MNT_ROOT/boot" -mindepth 1 -maxdepth 1 -exec mv -f {} "$MNT_BOOT/" \;
    else
        warn "tarball sem diretório /boot; o firmware precisa ser copiado manualmente"
        mkdir -p "$MNT_ROOT/boot"
    fi
    sync
    umount "$MNT_BOOT"
    mount -t vfat "$BOOT_DEV" "$MNT_ROOT/boot"
}

partuuid_of() {
    local dev="$1" uuid=""
    uuid="$(blkid -s PARTUUID -o value "$dev" 2>/dev/null || true)"
    if [ -z "$uuid" ]; then
        uuid="$(lsblk -no PARTUUID "$dev" 2>/dev/null | head -n 1 | tr -d '[:space:]' || true)"
    fi
    printf '%s' "$uuid"
}

# ------------------------------------------------------------ boot cfg ------
configure_boot() {
    local boot_uuid root_uuid
    boot_uuid="$(partuuid_of "$BOOT_DEV")"
    root_uuid="$(partuuid_of "$ROOT_DEV")"

    log "escrevendo fstab, cmdline.txt e config.txt"
    if [ -n "$boot_uuid" ] && [ -n "$root_uuid" ]; then
        cat > "$MNT_ROOT/etc/fstab" <<EOF
# ArchyOS - /etc/fstab
PARTUUID=$root_uuid  /      ext4  rw,noatime  0 1
PARTUUID=$boot_uuid  /boot  vfat  rw,noatime  0 2
EOF
        ROOT_SPEC="PARTUUID=$root_uuid"
    else
        warn "PARTUUID indisponível; usando /dev/mmcblk0p2 (alvo Raspberry Pi)"
        cat > "$MNT_ROOT/etc/fstab" <<'EOF'
# ArchyOS - /etc/fstab
/dev/mmcblk0p2  /      ext4  rw,noatime  0 1
/dev/mmcblk0p1  /boot  vfat  rw,noatime  0 2
EOF
        ROOT_SPEC="/dev/mmcblk0p2"
    fi

    cat > "$MNT_ROOT/boot/cmdline.txt" <<EOF
console=tty1 root=$ROOT_SPEC rootfstype=ext4 rw rootwait fsck.repair=yes systemd.show_status=1 consoleblank=0 vt.global_cursor_default=0
EOF

    if [ ! -f "$MNT_ROOT/boot/config.txt" ]; then
        warn "config.txt ausente no firmware; criando um mínimo"
        printf 'arm_64bit=1\nkernel=kernel8.img\n' > "$MNT_ROOT/boot/config.txt"
    fi
    if ! grep -q '^# --- ArchyOS: 3.5' "$MNT_ROOT/boot/config.txt"; then
        cat "$PKG_DIR/boot-config.txt" >> "$MNT_ROOT/boot/config.txt"
    fi

    log "compilando o overlay tft35a.dtbo"
    # The Arch Linux ARM tarball ships a bare /boot; overlays/ only shows up
    # once the firmware package lands, so create it before writing the dtbo.
    mkdir -p "$MNT_ROOT/boot/overlays"
    if command -v dtc >/dev/null 2>&1; then
        dtc -@ -I dts -O dtb -o "$MNT_ROOT/boot/overlays/tft35a.dtbo" "$PKG_DIR/tft35a.dts"
    elif [ -f "$MNT_ROOT/boot/overlays/piscreen.dtbo" ]; then
        warn "dtc ausente; usando o overlay oficial piscreen.dtbo"
        sed -i 's/^dtoverlay=tft35a:.*/dtoverlay=piscreen,speed=32000000,rotate=0/' "$MNT_ROOT/boot/config.txt"
    else
        die "dtc não encontrado e piscreen.dtbo ausente no firmware"
    fi

    # The firmware needs the panel overlay before the kernel starts fbtft.
    if [ ! -d "$MNT_ROOT/boot/overlays" ]; then
        warn "diretório overlays ausente no firmware"
    fi
}

# ------------------------------------------------------------ app copy ------
copy_application() {
    log "copiando a aplicação para /opt/archyos (whitelist explícita)"
    local entries=("${COPY_ENTRIES[@]}")
    local req
    for req in "$SCRIPT_DIR"/requirements*.txt; do
        if [ -e "$req" ]; then entries+=("$(basename -- "$req")"); fi
    done
    local entry
    for entry in "${entries[@]}"; do
        [ -e "$SCRIPT_DIR/$entry" ] || die "entrada da whitelist ausente: $entry"
    done

    rm -rf "$MNT_ROOT/opt/archyos"
    mkdir -p "$MNT_ROOT/opt/archyos/data"
    local data_dir
    for data_dir in "${DATA_DIRS[@]}"; do
        mkdir -p "$MNT_ROOT/opt/archyos/data/$data_dir"
        chmod 755 "$MNT_ROOT/opt/archyos/data/$data_dir"
    done
    tar -C "$SCRIPT_DIR" -cf - \
        --exclude='build' \
        --exclude='*/build' \
        --exclude='.git' \
        --exclude='*/.git' \
        --exclude='.freebuff' \
        --exclude='*/.freebuff' \
        --exclude='__pycache__' \
        --exclude='*/__pycache__' \
        --exclude='*.pyc' \
        --exclude='*.pyo' \
        --exclude='*.img' \
        --exclude='*.img.xz' \
        --exclude='*.xz' \
        --exclude='Image' \
        --exclude='*.dtb' \
        --exclude='0.fat' \
        --exclude='*.fat' \
        "${entries[@]}" | tar -C "$MNT_ROOT/opt/archyos" -xf -

    chmod 755 "$MNT_ROOT/opt/archyos/packaging/archyos-session" \
              "$MNT_ROOT/opt/archyos/packaging/archyos-growfs" \
              "$MNT_ROOT/opt/archyos/packaging/chroot-setup.sh" \
              "$MNT_ROOT/opt/archyos/packaging/archyos-safe-mode" \
              "$MNT_ROOT/opt/archyos/packaging/archyos-system-update" \
              "$MNT_ROOT/opt/archyos/packaging/archyos-ui-update"
}

write_release_file() {
    local target="$MNT_ROOT/etc/archyos-release"
    log "gravando /etc/archyos-release (v$VERSION)"
    cat > "$target" <<EOF
ARCHYOS_VERSION=$VERSION
ARCHYOS_BUILD_ID=$GIT_SHA
ARCHYOS_BUILD_TIME=$BUILD_TIME
ARCHYOS_BASE_IMAGE_URL=$BASE_IMAGE_URL
ARCHYOS_BASE_IMAGE_SHA256=$BASE_IMAGE_SHA256
ARCHYOS_CATALOG_SHA256=$CATALOG_SHA256
ARCHYOS_CONFIG_SHA256=$CONFIG_SHA256
EOF
    chmod 644 "$target"
}

install_system_tools() {
    log "instalando utilitarios de sistema (safe mode, atualizador A/B)"
    local slots="$MNT_ROOT/var/lib/archyos/update/slots"
    local ui_slots="$MNT_ROOT/var/lib/archyos/ui-update/slots"
    mkdir -p "$MNT_ROOT/usr/local/bin" "$slots/a" "$slots/b" \
             "$MNT_ROOT/var/lib/archyos/update/tmp" \
             "$ui_slots/a" "$ui_slots/b" \
             "$MNT_ROOT/var/lib/archyos/ui-update/tmp"
    install -m 755 "$PKG_DIR/archyos-safe-mode" "$MNT_ROOT/usr/local/bin/archyos-safe-mode"
    install -m 755 "$PKG_DIR/archyos-system-update" "$MNT_ROOT/usr/local/bin/archyos-system-update"
    install -m 755 "$PKG_DIR/archyos-ui-update" "$MNT_ROOT/usr/local/bin/archyos-ui-update"
    install -m 755 "$PKG_DIR/calibrate-touch.sh" "$MNT_ROOT/usr/local/bin/archyos-calibrate-touch"
    install -m 755 "$PKG_DIR/set-brightness.sh" "$MNT_ROOT/usr/local/bin/archyos-set-brightness"
    install -m 755 "$PKG_DIR/hardware-selftest.sh" "$MNT_ROOT/usr/local/bin/archyos-hardware-selftest"
    install -d "$MNT_ROOT/etc/udev/rules.d"
    install -m 644 "$PKG_DIR/99-archyos-backlight.rules" \
        "$MNT_ROOT/etc/udev/rules.d/99-archyos-backlight.rules"
    install -m 644 "$PKG_DIR/release-manifest.example.json" \
        "$MNT_ROOT/etc/archyos-release-manifest.example.json"

    # Slot A is the factory image.  It has no downloadable archive, so the A/B
    # updater treats a slot without image.xz as a valid rollback target.
    cp "$MNT_ROOT/etc/archyos-release" "$slots/a/archyos-release"
    printf '%s\n' "$VERSION" > "$slots/a/version"
    ln -sfn a "$slots/current"
    ln -sfn b "$slots/previous"

    python3 - "$MNT_ROOT/var/lib/archyos/update/state.json" "$VERSION" <<'PY'
import json
import os
import pathlib
import sys
from datetime import datetime, timezone

target, version = pathlib.Path(sys.argv[1]), sys.argv[2]
data = {
    "state": "idle",
    "updateState": "idle",
    "version": version,
    "current": "a",
    "previous": "b",
    "message": "imagem de fabrica; nenhum update pendente",
    "updatedAt": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
}
tmp = target.with_name(target.name + ".tmp-%d" % os.getpid())
tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
os.chmod(tmp, 0o600)
os.replace(tmp, target)
PY
}

# ------------------------------------------------------------ chroot -------
run_chroot() {
    log "preparando o chroot (sem QEMU, host aarch64)"

    # An aborted run can leave the API mounts behind on the work tree.
    release_api_mounts
    for target in "$MNT_ROOT/dev" "$MNT_ROOT/run" "$MNT_ROOT/sys" "$MNT_ROOT/proc"; do
        if mountpoint -q "$target" 2>/dev/null; then
            die "montagem presa em $target (arch-chroot falharia com 'sys already mounted'); limpe com: umount -R $target"
        fi
    done

    # The base tarball plus the pacman transaction must both fit in ROOT.
    # A 4G image leaves too little room once PySide6 and PipeWire land.
    local root_free_kb
    root_free_kb="$(df -Pk "$MNT_ROOT" | awk 'NR == 2 { print $4 }')"
    if [ "$root_free_kb" -lt 2097152 ]; then
        die "ROOT com menos de 2 GiB livres (${root_free_kb} KiB) antes do pacman; refaça a imagem com --size 8G"
    fi

    # Arch Linux ARM ships /etc/resolv.conf as a symlink to the resolved stub,
    # which is dangling before first boot. Replace the link with a real file.
    rm -f "$MNT_ROOT/etc/resolv.conf"
    install -m 644 /etc/resolv.conf "$MNT_ROOT/etc/resolv.conf"

    log "executando a configuração dentro do sistema"
    if command -v arch-chroot >/dev/null 2>&1; then
        # arch-chroot mounts /proc, /sys, /dev, /run and resolv.conf itself and
        # tears everything down on exit, so the tree must stay clean here.
        arch-chroot "$MNT_ROOT" /bin/bash /opt/archyos/packaging/chroot-setup.sh
        return
    fi

    warn "arch-chroot ausente; usando chroot puro"
    CHROOT_READY=1
    mount --rbind /dev "$MNT_ROOT/dev"
    mount --make-rslave "$MNT_ROOT/dev"
    mount -t proc proc "$MNT_ROOT/proc"
    mount --rbind /sys "$MNT_ROOT/sys"
    mount --make-rslave "$MNT_ROOT/sys"
    mount --bind /run "$MNT_ROOT/run"
    chroot "$MNT_ROOT" /usr/bin/env HOME=/root /bin/bash /opt/archyos/packaging/chroot-setup.sh
}

# ------------------------------------------------------- post-chroot -------
# pacman -Syu runs after configure_boot and may replace the firmware files on
# /boot, so the SPI panel setup is reasserted once the system is upgraded.
finalize_boot() {
    local cfg="$MNT_ROOT/boot/config.txt"
    mkdir -p "$MNT_ROOT/boot/overlays"

    if command -v dtc >/dev/null 2>&1; then
        dtc -@ -I dts -O dtb -o "$MNT_ROOT/boot/overlays/tft35a.dtbo" "$PKG_DIR/tft35a.dts" \
            || warn "falha ao recompilar tft35a.dtbo"
    fi

    if [ ! -f "$cfg" ]; then
        warn "config.txt desapareceu durante o upgrade; recriando"
        printf 'arm_64bit=1\nkernel=kernel8.img\n' > "$cfg"
    fi
    if ! grep -q '^# --- ArchyOS: 3.5' "$cfg"; then
        warn "config.txt foi substituído no upgrade; reaplicando o bloco do ArchyOS"
        cat "$PKG_DIR/boot-config.txt" >> "$cfg"
    fi

    cat > "$MNT_ROOT/boot/cmdline.txt" <<EOF
console=tty1 root=$ROOT_SPEC rootfstype=ext4 rw rootwait fsck.repair=yes systemd.show_status=1 consoleblank=0 vt.global_cursor_default=0
EOF
    sync
}

# ------------------------------------------------------------ finish -------
write_release_artifacts() {
    local final="$1" outdir outname
    outdir="$(dirname -- "$final")"
    outname="$(basename -- "$final")"
    mkdir -p "$outdir"
    (cd "$outdir" && sha256sum "$outname" > "$outname.sha256")
    IMG_SHA256="$(awk '{print $1}' "$outdir/$outname.sha256")"

    cat > "$outdir/$outname.manifest.json" <<EOF
{
  "version": "$VERSION",
  "timestamp": "$BUILD_TIME",
  "git_sha": "$GIT_SHA",
  "image": "$outname",
  "image_sha256": "$IMG_SHA256",
  "catalog": "store/catalog.json",
  "catalog_sha256": "$CATALOG_SHA256",
  "config": "packaging/release-config.json",
  "config_sha256": "$CONFIG_SHA256",
  "base_image": {
    "url": "$BASE_IMAGE_URL",
    "sha256": "$BASE_IMAGE_SHA256"
  }
}
EOF
    # This file is consumed by /usr/local/bin/archyos-system-update prepare.
    # The URL is a placeholder unless the caller pins ARCHYOS_UPDATE_URL.
    UPDATE_URL="${ARCHYOS_UPDATE_URL:-https://update.example.com/$outname}"
    CHANGELOG="${ARCHYOS_CHANGELOG:-Ver README.md e o changelog da release.}"
    case "$UPDATE_URL" in
        https://update.example.com/*) warn "ARCHYOS_UPDATE_URL nao definido; edite o campo url do manifest de update" ;;
    esac
    local image_size
    image_size="$(stat -c '%s' "$final")"
    python3 - "$outdir/$outname.update.json" "$VERSION" "$BUILD_TIME" \
        "$IMG_SHA256" "$image_size" "$UPDATE_URL" "$CHANGELOG" <<'PY'
import json
import os
import pathlib
import sys

target, version, released, sha256, size, url, changelog = sys.argv[1:]
data = {
    "version": version,
    "released": released,
    "sha256": sha256,
    "size": int(size),
    "url": url,
    "changelog": changelog,
}
target_path = pathlib.Path(target)
tmp = target_path.with_name(target_path.name + ".tmp-%d" % os.getpid())
tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
os.replace(tmp, target_path)
PY
    log "hash e manifest gravados: $outdir/$outname.sha256, $outdir/$outname.manifest.json, $outdir/$outname.update.json"
}

finish() {
    log "desmontando com segurança"
    sync
    release_mount "$MNT_ROOT/boot"
    release_api_mounts
    umount "$MNT_ROOT" 2>/dev/null || umount -l "$MNT_ROOT"

    log "verificando a partição ROOT com e2fsck -fn"
    if ! e2fsck -fn "$ROOT_DEV"; then
        die "e2fsck -fn encontrou erros na partição ROOT; imagem não publicada"
    fi

    kpartx -ds "$LOOP" >/dev/null 2>&1 || true
    losetup -d "$LOOP"
    LOOP=""

    local final
    if [ "$COMPRESS" = 1 ]; then
        log "comprimindo com xz -T0 -6 (pode levar vários minutos)"
        xz -T0 -6 -f "$IMG"
        mkdir -p "$(dirname -- "$OUTPUT")"
        mv -f "$IMG.xz" "$OUTPUT"
        final="$OUTPUT"
    else
        mkdir -p "$(dirname -- "$OUTPUT")"
        final="${OUTPUT%.xz}"
        mv -f "$IMG" "$final"
    fi
    log "imagem pronta: $final ($(du -h "$final" | cut -f1))"
    write_release_artifacts "$final"

    if [ "$KEEP_IMAGE" = 1 ] && [ "$COMPRESS" = 1 ]; then
        xz -dc "$final" > "$WORK_DIR/ArchyOS.img"
        log "imagem descomprimida mantida em $WORK_DIR/ArchyOS.img"
    fi
}

main() {
    log "ArchyOS build | host $(uname -m) | $(date '+%Y-%m-%d %H:%M')"
    validate_base_image
    read_release_metadata
    check_host
    validate_source_tree
    free_kb="$(df -Pk "$(dirname "$WORK_DIR")" | awk 'NR == 2 { print $4 }')"
    [ "$free_kb" -ge 10485760 ] || warn "menos de 10 GiB livres para imagem + pacotes"
    create_image
    download_rootfs
    extract_rootfs
    configure_boot
    copy_application
    write_release_file
    install_system_tools
    run_chroot
    finalize_boot
    finish
    log "concluído. Grave com: xz -dc $(basename -- "$OUTPUT") | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync"
}

main "$@"

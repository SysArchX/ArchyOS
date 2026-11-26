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

WORK_DIR="$SCRIPT_DIR/build"
OUTPUT="$SCRIPT_DIR/ArchyOS.img.xz"
IMG_SIZE="4G"
BOOT_MB=256
KEEP_IMAGE=0
COMPRESS=1
REUSE_DOWNLOAD=0

TARBALL_URL="http://os.archlinuxarm.org/os/ArchLinuxARM-rpi-aarch64-latest.tar.gz"
TARBALL="$WORK_DIR/ArchLinuxARM-rpi-aarch64-latest.tar.gz"

IMG="$WORK_DIR/ArchyOS.img"
MNT_ROOT="$WORK_DIR/mnt/root"
MNT_BOOT="$WORK_DIR/mnt/boot"

LOOP=""
BOOT_DEV=""
ROOT_DEV=""
CHROOT_READY=0

usage() { sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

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
TARBALL="$WORK_DIR/ArchLinuxARM-rpi-aarch64-latest.tar.gz"
MNT_ROOT="$WORK_DIR/mnt/root"
MNT_BOOT="$WORK_DIR/mnt/boot"

log() { printf '\n\033[1;36m[ArchyOS]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[ArchyOS] aviso:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[ArchyOS] erro:\033[0m %s\n' "$*" >&2; exit 1; }

release_mount() {
    local target="$1"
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
    for cmd in losetup kpartx parted mkfs.vfat mkfs.ext4 tar curl xz blkid mountpoint md5sum partprobe udevadm; do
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
             "$PKG_DIR/tft35a.dts" "$PKG_DIR/99-archyos-touch.rules" "$PKG_DIR/boot-config.txt" "$PKG_DIR/banner.txt"; do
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
download_rootfs() {
    mkdir -p "$WORK_DIR"
    if [ "$REUSE_DOWNLOAD" = 1 ] && [ -s "$TARBALL" ]; then
        log "reutilizando tarball existente ($(du -h "$TARBALL" | cut -f1))"
        return
    fi
    log "baixando Arch Linux ARM (aarch64) oficial"
    curl -fL --retry 3 --retry-delay 5 -o "$TARBALL.part" "$TARBALL_URL"
    if curl -fL --retry 2 -o "$TARBALL.md5" "${TARBALL_URL}.md5" 2>/dev/null; then
        local expected
        expected="$(awk '{print $1}' "$TARBALL.md5")"
        if [ -n "$expected" ] && [ "$(md5sum "$TARBALL.part" | awk '{print $1}')" != "$expected" ]; then
            rm -f "$TARBALL.part"
            die "checksum MD5 não confere para $TARBALL_URL"
        fi
        log "checksum MD5 validado"
    else
        warn "MD5 indisponível, seguindo sem verificação"
    fi
    mv "$TARBALL.part" "$TARBALL"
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
    log "copiando a aplicação para /opt/archyos"
    mkdir -p "$MNT_ROOT/opt/archyos"
    tar -C "$SCRIPT_DIR" -cf - \
        --exclude='./build' \
        --exclude='./.git' \
        --exclude='./.freebuff' \
        --exclude='./__pycache__' \
        --exclude='*/__pycache__' \
        --exclude='*.pyc' \
        --exclude='ArchyOS.img' \
        --exclude='ArchyOS.img.xz' \
        . | tar -C "$MNT_ROOT/opt/archyos" -xf -
    chmod 755 "$MNT_ROOT/opt/archyos/build_archyos.sh" 2>/dev/null || true
    chmod 755 "$MNT_ROOT/opt/archyos/packaging/archyos-session" \
              "$MNT_ROOT/opt/archyos/packaging/archyos-growfs" \
              "$MNT_ROOT/opt/archyos/packaging/chroot-setup.sh"
    mkdir -p "$MNT_ROOT/opt/archyos/data"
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
finish() {
    log "desmontando com segurança"
    sync
    release_mount "$MNT_ROOT/boot"
    release_api_mounts
    umount "$MNT_ROOT" 2>/dev/null || umount -l "$MNT_ROOT"
    kpartx -ds "$LOOP" >/dev/null 2>&1 || true
    losetup -d "$LOOP"
    LOOP=""

    if [ "$COMPRESS" = 1 ]; then
        log "comprimindo com xz -T0 -6 (pode levar vários minutos)"
        xz -T0 -6 -f "$IMG"
        mkdir -p "$(dirname "$OUTPUT")"
        mv -f "$IMG.xz" "$OUTPUT"
        log "imagem pronta: $OUTPUT ($(du -h "$OUTPUT" | cut -f1))"
    else
        mkdir -p "$(dirname "$OUTPUT")"
        mv -f "$IMG" "${OUTPUT%.xz}"
        log "imagem pronta: ${OUTPUT%.xz} ($(du -h "${OUTPUT%.xz}" | cut -f1))"
    fi

    if [ "$KEEP_IMAGE" = 1 ] && [ "$COMPRESS" = 1 ]; then
        xz -dc "$OUTPUT" > "$WORK_DIR/ArchyOS.img"
        log "imagem descomprimida mantida em $WORK_DIR/ArchyOS.img"
    fi
}

main() {
    log "ArchyOS build | host $(uname -m) | $(date '+%Y-%m-%d %H:%M')"
    check_host
    free_kb="$(df -Pk "$(dirname "$WORK_DIR")" | awk 'NR == 2 { print $4 }')"
    [ "$free_kb" -ge 10485760 ] || warn "menos de 10 GiB livres para imagem + pacotes"
    create_image
    download_rootfs
    extract_rootfs
    configure_boot
    copy_application
    run_chroot
    finalize_boot
    finish
    log "concluído. Grave com: xz -dc ArchyOS.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync"
}

main "$@"

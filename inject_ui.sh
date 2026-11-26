#!/usr/bin/env bash
#
# ArchyOS - injeta a interface iOS 18 na imagem pronta, sem recompilar o ARM.
#
# Roda na VPS (Oracle, Arch Linux ARM), dentro de ~/ArchyOS:
#
#   sudo bash inject_ui.sh      # usa losetup + mount (particao ROOT)
#   bash inject_ui.sh           # sem root: edita a ext4 com debugfs
#
# O que ele faz, em ordem:
#   1. descompacta ArchyOS.img.xz -> ArchyOS.img (se o .img ainda nao existir);
#   2. acessa a particao 2 (ROOT): via `losetup -fP --show` + mount quando root,
#      ou extraindo a particao do .img e usando `debugfs` quando nao ha root;
#   3. faz backup de /opt/archyos, remove as pastas de UI antigas e copia
#      main.py, Main.qml, apps/, ui/, backend/, icons/ e data/config.json;
#   4. aplica root:root e permissoes 755/644;
#   5. desmonta, libera o loop device e recompacta em ArchyOS-ios18.img.xz.
#
# Variaveis opcionais: IMG, XZ_SRC, OUT, MNT, SRC, KEEP_WORK.
#
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC="${SRC:-$HERE}"
IMG="${IMG:-$HERE/ArchyOS.img}"
XZ_SRC="${XZ_SRC:-$HERE/ArchyOS.img.xz}"
OUT="${OUT:-$HERE/ArchyOS-ios18.img.xz}"
MNT="${MNT:-/mnt/archyos_inject}"
WORK="${WORK:-$HERE/.inject_work}"
KEEP_WORK="${KEEP_WORK:-0}"
UI_ENTRIES=(main.py Main.qml apps ui backend icons packaging)

LOOP=""
MOUNTED=0

log() { printf '\n\033[1;36m[inject]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[inject] aviso:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[inject] erro:\033[0m %s\n' "$*" >&2; exit 1; }

cleanup() {
    set +e
    if [ "$MOUNTED" = 1 ] && mountpoint -q "$MNT"; then
        sync
        umount "$MNT" 2>/dev/null || umount -l "$MNT" 2>/dev/null || true
    fi
    if [ -n "$LOOP" ]; then
        for _ in 1 2 3 4 5; do
            losetup -d "$LOOP" >/dev/null 2>&1 && break
            udevadm settle >/dev/null 2>&1 || true
            sleep 0.5
        done
    fi
}
trap cleanup EXIT INT TERM

# --------------------------------------------------------------- pre-checks --
[ -d "$SRC" ] || die "origem inexistente: $SRC"
[ -f "$SRC/main.py" ] || die "$SRC/main.py ausente - envie a interface atualizada antes"

# ------------------------------------------------------------ decompress ------
if [ ! -f "$IMG" ]; then
    [ -f "$XZ_SRC" ] || die "nem $IMG nem $XZ_SRC existem; envie a imagem para a VPS"
    command -v xz >/dev/null 2>&1 || die "comando ausente: xz"
    log "descompactando $(basename "$XZ_SRC") ($(du -h "$XZ_SRC" | cut -f1))"
    xz -T0 -dc "$XZ_SRC" > "$IMG"
else
    log "usando a imagem ja descompactada $IMG ($(du -h "$IMG" | cut -f1))"
fi

# ------------------------------------------------------- copy helpers -------
# Remove as pastas de UI antes de copiar: QMLs da interface antiga (AppDrawer,
# QuickPanel, ...) nao podem ficar sobrando em /opt/archyos.
prune_source_dirs() {
    local dest="$1" dir
    for dir in ui apps icons; do
        [ -d "$SRC/$dir" ] && rm -rf "$dest/$dir"
    done
    rm -rf "$dest/backend/__pycache__" "$dest/__pycache__"
}

source_entries() {
    local entry
    for entry in "${UI_ENTRIES[@]}"; do
        [ -e "$SRC/$entry" ] && printf '%s\n' "$entry"
    done
}

fix_ownership() {
    local dest="$1" script
    chown -R root:root "$dest"
    find "$dest" -type d -exec chmod 755 {} +
    find "$dest" -type f -exec chmod 644 {} +
    find "$dest" -name '*.sh' -exec chmod 755 {} + 2>/dev/null || true
    for script in packaging/archyos-session packaging/archyos-growfs \
                  packaging/chroot-setup.sh build_archyos.sh; do
        [ -f "$dest/$script" ] && chmod 755 "$dest/$script"
    done
    rm -rf "$dest/backend/__pycache__" "$dest/__pycache__"
}

copy_ui_into() {
    local dest="$1" ts backup entry
    ts="$(date +%Y%m%d-%H%M%S)"
    backup="$dest.bak-$ts"
    log "backup da interface antiga em $(basename "$backup")"
    cp -a "$dest" "$backup"
    # Mantem apenas os dois backups mais recentes para nao inflar a imagem.
    ls -1d "$dest".bak-* 2>/dev/null | sort | head -n -2 | while read -r old; do
        rm -rf "$old"
    done

    prune_source_dirs "$dest"

    local entries=()
    while IFS= read -r entry; do entries+=("$entry"); done < <(source_entries)
    [ ${#entries[@]} -gt 0 ] || die "nada para copiar em $SRC"

    log "copiando: ${entries[*]}"
    tar -C "$SRC" -cf - \
        --exclude='__pycache__' \
        --exclude='*.pyc' \
        "${entries[@]}" | tar -C "$dest" -xf -

    if [ -f "$SRC/data/config.json" ]; then
        mkdir -p "$dest/data"
        cp -f "$SRC/data/config.json" "$dest/data/config.json"
        log "config.json atualizado"
    fi

    fix_ownership "$dest"
    log "conteudo final de /opt/archyos:"
    ls -1 "$dest"
}

# ------------------------------------------------------- A) root: mount -----
inject_mount() {
    local cmd
    for cmd in losetup mount umount partprobe udevadm; do
        command -v "$cmd" >/dev/null 2>&1 || die "comando ausente: $cmd"
    done

    log "mapeando a imagem com losetup -fP"
    LOOP="$(losetup -fP --show "$IMG")"
    [ -n "$LOOP" ] || die "losetup nao devolveu um dispositivo"
    log "loop device: $LOOP"

    local root_dev="${LOOP}p2"
    for _ in $(seq 1 40); do
        [ -b "$root_dev" ] && break
        partprobe "$LOOP" >/dev/null 2>&1 || true
        udevadm settle >/dev/null 2>&1 || true
        sleep 0.25
    done
    [ -b "$root_dev" ] || die "particao ROOT nao apareceu ($root_dev)"

    mkdir -p "$MNT"
    log "montando $root_dev em $MNT"
    mount -t ext4 "$root_dev" "$MNT" || die "falha ao montar $root_dev"
    MOUNTED=1

    local dest="$MNT/opt/archyos"
    [ -d "$dest" ] || die "$dest nao existe na imagem - a imagem nao e do ArchyOS?"

    copy_ui_into "$dest"

    log "desmontando"
    sync
    umount "$MNT" || umount -l "$MNT"
    MOUNTED=0
    losetup -d "$LOOP"
    LOOP=""
}

# --------------------------------------------- B) sem root: debugfs ---------
partition_geometry() {
    python3 - "$IMG" 2 <<'PY'
import sys
img, want = sys.argv[1], int(sys.argv[2])
with open(img, "rb") as fh:
    mbr = fh.read(512)
for idx in range(4):
    entry = mbr[446 + 16 * idx: 446 + 16 * (idx + 1)]
    if len(entry) < 16 or entry[4] == 0:
        continue
    if idx + 1 == want:
        start = int.from_bytes(entry[8:12], "little")
        size = int.from_bytes(entry[12:16], "little")
        print(start * 512, size * 512)
        break
PY
}

write_debugfs_script() {
    python3 - "$SRC" "$WORK" <<'PY'
import os
import sys

src, work = sys.argv[1], sys.argv[2]
dest_root = "/opt/archyos"
entries = [e for e in ("main.py", "Main.qml", "apps", "ui", "backend", "icons", "packaging")
           if os.path.exists(os.path.join(src, e))]

cmds = []


def quote(path):
    return '"%s"' % path if " " in path else path


def drop(rel):
    """Apaga /opt/archyos/<rel> por completo (o backup esta em $WORK/old)."""
    target = "%s/%s" % (dest_root, rel)
    full = os.path.join(os.path.join(work, "old"), rel)
    if os.path.isdir(full):
        for current, dirs, files in os.walk(full, topdown=False):
            base = os.path.relpath(current, os.path.join(work, "old"))
            for name in files:
                cmds.append("rm %s" % quote("%s/%s/%s" % (dest_root, base, name)))
            for name in dirs:
                cmds.append("rmdir %s" % quote("%s/%s/%s" % (dest_root, base, name)))
        cmds.append("rmdir %s" % quote(target))
    elif os.path.isfile(full):
        cmds.append("rm %s" % quote(target))


# 1. Remove apenas as entradas que serao substituidas; o resto de
#    /opt/archyos (data/, scripts) permanece intacto.
for entry in entries:
    drop(entry)

# 2. Recria a arvore com a interface nova, dono root:root, 644/755.
dirs_to_make = []
files_to_write = []


def walk(rel):
    full = os.path.join(src, rel)
    if os.path.isdir(full):
        dirs_to_make.append(rel)
        for name in sorted(os.listdir(full)):
            walk(os.path.join(rel, name))
    elif os.path.isfile(full):
        files_to_write.append(rel)


for entry in entries:
    walk(entry)

for rel in dirs_to_make:
    cmds.append("mkdir %s" % quote("%s/%s" % (dest_root, rel)))
    cmds.append("sif %s mode 040755" % quote("%s/%s" % (dest_root, rel)))
    cmds.append("sif %s uid 0" % quote("%s/%s" % (dest_root, rel)))
    cmds.append("sif %s gid 0" % quote("%s/%s" % (dest_root, rel)))

for rel in files_to_write:
    target = "%s/%s" % (dest_root, rel)
    cmds.append("write %s %s" % (quote(os.path.join(src, rel)), quote(target)))
    mode = "040755" if rel.endswith(".sh") else "0100644"
    cmds.append("sif %s mode %s" % (quote(target), mode))
    cmds.append("sif %s uid 0" % quote(target))
    cmds.append("sif %s gid 0" % quote(target))

config = os.path.join(src, "data", "config.json")
if os.path.isfile(config):
    cmds.append("rm %s/data/config.json" % dest_root)
    cmds.append("mkdir %s/data" % dest_root)
    cmds.append("write %s %s/data/config.json" % (quote(config), dest_root))
    cmds.append("sif %s/data/config.json mode 0100644" % dest_root)
    cmds.append("sif %s/data/config.json uid 0" % dest_root)
    cmds.append("sif %s/data/config.json gid 0" % dest_root)

with open(os.path.join(work, "debugfs.cmds"), "w", encoding="utf-8") as fh:
    fh.write("\n".join(cmds) + "\n")

print("%d diretorios, %d arquivos" % (len(dirs_to_make), len(files_to_write)))
PY
}

inject_debugfs() {
    local cmd
    for cmd in python3 dd e2fsck debugfs; do
        command -v "$cmd" >/dev/null 2>&1 || die "comando ausente: $cmd"
    done

    local geometry
    geometry="$(partition_geometry)"
    [ -n "$geometry" ] || die "nao foi possivel ler a particao 2 do MBR"
    local offset length
    read -r offset length <<<"$geometry"
    log "particao ROOT: offset ${offset}B, tamanho $((length / 1024 / 1024))MB"

    local avail
    avail="$(df -Pk "$HERE" | awk 'NR == 2 { print $4 }')"
    if [ "$avail" -lt $((length / 1024 + 1048576)) ]; then
        die "espaco insuficiente em $(dirname "$HERE") (precisa de ~$((length / 1024 / 1024 + 1024))MB)"
    fi

    mkdir -p "$WORK"
    rm -rf "$WORK/root.ext4" "$WORK/old"

    log "extraindo a particao (dd, sem loop device)"
    dd if="$IMG" of="$WORK/root.ext4" bs=8M \
        iflag=skip_bytes,count_bytes skip="$offset" count="$length" status=none
    [ "$(stat -c %s "$WORK/root.ext4")" = "$length" ] || die "copia da particao incompleta"

    log "checando a ext4 (somente leitura)"
    e2fsck -fn "$WORK/root.ext4" >/dev/null 2>&1 || warn "e2fsck -fn reportou ajustes pendentes"

    log "extraindo /opt/archyos atual para backup"
    mkdir -p "$WORK/old"
    debugfs -R "rdump /opt/archyos $WORK/old" "$WORK/root.ext4" >/dev/null 2>&1 \
        || die "falha ao ler /opt/archyos da imagem"
    # rdump cria <dest>/archyos; normaliza para $WORK/old espelhar /opt/archyos.
    if [ -d "$WORK/old/archyos" ]; then
        rm -rf "$WORK/old_tree"
        mv "$WORK/old/archyos" "$WORK/old_tree"
        rm -rf "$WORK/old"
        mv "$WORK/old_tree" "$WORK/old"
    fi
    [ -d "$WORK/old" ] || die "backup da interface antiga nao foi extraido"

    log "gerando as operacoes do debugfs"
    write_debugfs_script

    log "gravando a interface nova na imagem"
    debugfs -w -f "$WORK/debugfs.cmds" "$WORK/root.ext4" >"$WORK/debugfs.log" 2>&1 \
        || die "debugfs falhou; veja $WORK/debugfs.log"
    if grep -E '^(write|mkdir|rm|rmdir|sif)' "$WORK/debugfs.log" | grep -vi 'File exists' \
        | grep -qiE 'error|not found|No such'; then
        warn "algumas operacoes reportaram erro (veja $WORK/debugfs.log)"
    fi

    log "conferindo o resultado"
    debugfs -R "ls -l /opt/archyos/ui" "$WORK/root.ext4" 2>/dev/null | tail -n +2 | head -12
    debugfs -R "ls -l /opt/archyos/apps" "$WORK/root.ext4" 2>/dev/null | tail -n +2 | head -12

    log "reparando a ext4"
    e2fsck -fy "$WORK/root.ext4" >/dev/null 2>&1 || true

    log "devolvendo a particao para $IMG"
    dd if="$WORK/root.ext4" of="$IMG" bs=8M \
        oflag=seek_bytes conv=notrunc seek="$offset" status=none

    [ "$KEEP_WORK" = 1 ] || rm -rf "$WORK/root.ext4"
}

# --------------------------------------------------------------- recompress ---
recompress() {
    command -v xz >/dev/null 2>&1 || die "comando ausente: xz"
    log "recompactando com xz -T0 -6 (varios minutos)"
    if [ ! -f "$IMG.xz" ]; then
        # Caminho pedido: mantem o .img (-k) e gera o .img.xz ao lado.
        xz -T0 -6 -k "$IMG"
        mv -f "$IMG.xz" "$OUT"
    else
        # O .img veio do .xz original: escrevemos direto no nome novo.
        xz -T0 -6 -c "$IMG" > "$OUT"
    fi
    log "pronto: $OUT ($(du -h "$OUT" | cut -f1))"
    sha256sum "$OUT" | tee "$OUT.sha256"
    log "baixe com: scp vps:~/ArchyOS/$(basename "$OUT") ."
}

main() {
    log "ArchyOS inject | $(date '+%Y-%m-%d %H:%M') | uid $(id -u)"
    if [ "$(id -u)" -eq 0 ]; then
        inject_mount
    else
        warn "sem root: aplicando a interface via debugfs (sem mount/losetup)"
        inject_debugfs
    fi
    recompress
}

main "$@"

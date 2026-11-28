#!/usr/bin/env bash
#
# ArchyOS - injeta a interface atual numa imagem pronta, sem recompilar o ARM.
#
# Roda na VPS (Oracle, Arch Linux ARM), dentro de ~/ArchyOS:
#
#   bash inject_ui.sh          # sem root: edita a ext4 com debugfs
#   sudo bash inject_ui.sh     # com root: losetup + mount
#
# O que ele faz, em ordem:
#   1. valida a origem, roda main.py --selftest e calcula o digest do payload;
#   2. descompacta ArchyOS.img.xz -> ArchyOS.img, se necessario;
#   3. faz backup de /opt/archyos FORA da imagem ($BACKUP_DIR), nunca dentro do rootfs;
#   4. mescla packaging/release-config.json com data/config.json da imagem:
#      chaves ausentes sao adicionadas, personalizacoes do usuario sao preservadas;
#   5. copia main.py, Main.qml, apps/, ui/, backend/, icons/, packaging/, store/
#      (e opcionalmente a chave cloud) para /opt/archyos de forma idempotente e
#      instala archyos-safe-mode / archyos-system-update em /usr/local/bin;
#   6. roda e2fsck -fy (debugfs) ou -fn (mount), verifica o .xz com xz -t e
#      sha256sum -c e so entao publica $OUT por rename atomico.
#
# Variaveis opcionais:
#   IMG, XZ_SRC, OUT, MNT, SRC, WORK, BACKUP_DIR, KEEP_WORK
#   ARCHYOS_EMBED_CLOUD_KEY  0 = distribuicao (default), 1 = uso pessoal
#   ARCHYOS_SKIP_SELFTEST    1 = pula o selftest (somente se PySide6 nao existir)
#
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SRC="${SRC:-$HERE}"
IMG="${IMG:-$HERE/ArchyOS.img}"
XZ_SRC="${XZ_SRC:-$HERE/ArchyOS.img.xz}"
VERSION="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$HERE/packaging/release-config.json" | head -n 1)"
OUT="${OUT:-$HERE/ArchyOS-${VERSION}.img.xz}"
MNT="${MNT:-/mnt/archyos_inject}"
WORK="${WORK:-$HERE/.inject_work}"
BACKUP_DIR="${BACKUP_DIR:-$HERE/backups}"
KEEP_WORK="${KEEP_WORK:-0}"
EMBED_CLOUD_KEY="${ARCHYOS_EMBED_CLOUD_KEY:-0}"
SKIP_SELFTEST="${ARCHYOS_SKIP_SELFTEST:-0}"

HELPER="$HERE/scripts/archy_inject_helper.py"
FACTORY="$SRC/packaging/release-config.json"
CLOUD_KEY_REL="data/cloud/id_ed25519"
MARKER=".archyos-ui-sha256"
UI_ENTRIES=(main.py Main.qml apps ui backend icons packaging store)
# source:target pairs installed into /usr/local/bin
SYSTEM_TOOLS=(
    packaging/archyos-safe-mode:archyos-safe-mode
    packaging/archyos-system-update:archyos-system-update
    packaging/calibrate-touch.sh:archyos-calibrate-touch
    packaging/set-brightness.sh:archyos-set-brightness
    packaging/hardware-selftest.sh:archyos-hardware-selftest
)
DATA_DIRS=(trash notes/history calibration vault/recovery vault/backups vault/previews automations alerts profiles logs screenshots)

LOOP=""
MOUNTED=0
PAYLOAD_DIGEST=""
EMBED_EFFECTIVE=0
TMP_FILES=()

log() { printf '\n\033[1;36m[inject]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[inject] aviso:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[inject] erro:\033[0m %s\n' "$*" >&2; exit 1; }

cleanup() {
    set +e
    if [ "$MOUNTED" = 1 ] && mountpoint -q "$MNT" 2>/dev/null; then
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
    local tmp
    for tmp in "${TMP_FILES[@]:-}"; do
        [ -n "$tmp" ] && rm -f "$tmp"
    done
}
trap cleanup EXIT INT TERM

require_cmds() {
    local cmd missing=()
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done
    [ ${#missing[@]} -eq 0 ] || die "comandos ausentes: ${missing[*]}"
}

# --------------------------------------------------------------- pre-checks --
preflight() {
    case "$EMBED_CLOUD_KEY" in
        0|1) ;;
        *) die "ARCHYOS_EMBED_CLOUD_KEY deve ser 0 ou 1 (recebido: $EMBED_CLOUD_KEY)" ;;
    esac

    require_cmds python3 xz sha256sum tar cp mv rm find sort date mkdir stat cmp \
                 install du head tail sleep seq id

    [ -d "$SRC" ] || die "origem inexistente: $SRC"
    [ -f "$SRC/main.py" ] || die "$SRC/main.py ausente - envie a interface atualizada antes"
    [ -f "$FACTORY" ] || die "config de fabrica ausente: $FACTORY"
    [ -f "$HELPER" ] || die "helper ausente: $HELPER"
    local tool source_rel
    for tool in "${SYSTEM_TOOLS[@]}"; do
        source_rel="${tool%%:*}"
        [ -f "$SRC/$source_rel" ] || die "utilitario de sistema ausente: $SRC/$source_rel"
    done

    if [ "$EMBED_CLOUD_KEY" = 1 ] && [ -f "$SRC/$CLOUD_KEY_REL" ]; then
        EMBED_EFFECTIVE=1
        warn "ARCHYOS_EMBED_CLOUD_KEY=1: a chave privada sera embutida na imagem (uso pessoal)"
    elif [ "$EMBED_CLOUD_KEY" = 1 ]; then
        warn "ARCHYOS_EMBED_CLOUD_KEY=1, mas $SRC/$CLOUD_KEY_REL nao existe"
    fi

    PAYLOAD_DIGEST="$(python3 "$HELPER" digest --src "$SRC" --embed-key "$EMBED_EFFECTIVE")"
    log "digest do payload: $PAYLOAD_DIGEST"

    if [ "$SKIP_SELFTEST" = 1 ]; then
        warn "ARCHYOS_SKIP_SELFTEST=1: selftest ignorado (imagem nao publicada como verificada)"
    else
        require_cmds python3
        log "rodando selftest da interface (offscreen)"
        if ! (cd "$SRC" && QT_QPA_PLATFORM=offscreen python3 main.py --selftest); then
            die "main.py --selftest falhou; imagem nao sera publicada"
        fi
    fi
}

# ------------------------------------------------------------ decompress ------
prepare_image() {
    if [ -f "$IMG" ]; then
        log "usando a imagem ja descompactada $IMG ($(du -h "$IMG" | cut -f1))"
        return
    fi
    [ -f "$XZ_SRC" ] || die "nem $IMG nem $XZ_SRC existem; envie a imagem para a VPS"
    log "verificando $(basename "$XZ_SRC")"
    xz -t "$XZ_SRC" || die "$XZ_SRC falhou em xz -t"
    log "descompactando $(basename "$XZ_SRC") ($(du -h "$XZ_SRC" | cut -f1))"
    local tmp="$IMG.part-$$"
    TMP_FILES+=("$tmp")
    xz -T0 -dc "$XZ_SRC" > "$tmp"
    mv -f "$tmp" "$IMG"
    TMP_FILES=("${TMP_FILES[@]:1}")
}

# ------------------------------------------------------------ backup ---------
prune_backups() {
    local label="$1"
    ls -1d "$BACKUP_DIR/$label"-* 2>/dev/null | sort | head -n -3 | while IFS= read -r old; do
        log "removendo backup antigo: $old"
        rm -rf "$old"
    done || true
}

backup_tree() {
    local src="$1" label="$2" ts dest
    [ -d "$src" ] || return 0
    mkdir -p "$BACKUP_DIR"
    ts="$(date -u +%Y%m%dT%H%M%SZ)"
    dest="$BACKUP_DIR/$label-$ts"
    log "backup externo: $dest"
    cp -a "$src" "$dest"
    prune_backups "$label"
}

merge_config() {
    local existing="$1" output="$2"
    mkdir -p "$(dirname -- "$output")"
    python3 "$HELPER" merge-config --factory "$FACTORY" \
        --existing "$existing" --output "$output"
}

marker_matches() {
    local marker="$1"
    [ -f "$marker" ] || return 1
    local value
    value="$(tr -d '[:space:]' < "$marker")"
    [ "$value" = "$PAYLOAD_DIGEST" ]
}

config_unchanged() {
    local merged="$1" current="$2"
    [ -f "$current" ] || return 1
    cmp -s "$merged" "$current"
}

# ------------------------------------------------------- copy helpers -------
source_entries() {
    local entry
    for entry in "${UI_ENTRIES[@]}"; do
        if [ -e "$SRC/$entry" ]; then printf '%s\n' "$entry"; fi
    done
    if [ "$EMBED_EFFECTIVE" = 1 ] && [ -f "$SRC/$CLOUD_KEY_REL" ]; then
        printf '%s\n' "$CLOUD_KEY_REL"
    fi
}

build_stage() {
    local stage="$1" entry
    rm -rf "$stage"
    mkdir -p "$stage"
    local entries=()
    while IFS= read -r entry; do entries+=("$entry"); done < <(source_entries)
    [ ${#entries[@]} -gt 0 ] || die "nada para copiar em $SRC"

    log "preparando payload: ${entries[*]}"
    tar -C "$SRC" -cf - \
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
        "${entries[@]}" | tar -C "$stage" -xf -
    printf '%s\n' "$PAYLOAD_DIGEST" > "$stage/$MARKER"
}

prune_source_dirs() {
    local dest="$1" dir
    for dir in ui apps icons store; do
        if [ -d "$SRC/$dir" ]; then rm -rf "$dest/$dir"; fi
    done
    rm -rf "$dest/backend/__pycache__" "$dest/__pycache__"
    if [ "$EMBED_EFFECTIVE" = 0 ]; then
        rm -f "$dest/$CLOUD_KEY_REL"
    fi
}

fix_ownership() {
    local dest="$1" script
    chown -R root:root "$dest"
    find "$dest" -type d -exec chmod 755 {} +
    find "$dest" -type f -exec chmod 644 {} +
    find "$dest" -name '*.sh' -exec chmod 755 {} + 2>/dev/null || true
    find "$dest" -type f \( -name 'id_ed25519' -o -name '*.key' \) -exec chmod 600 {} + 2>/dev/null || true
    for script in packaging/archyos-session packaging/archyos-growfs \
                  packaging/chroot-setup.sh packaging/archyos-safe-mode \
                  packaging/archyos-system-update; do
        if [ -f "$dest/$script" ]; then chmod 755 "$dest/$script"; fi
    done
    rm -rf "$dest/backend/__pycache__" "$dest/__pycache__"
}

install_config_atomic() {
    local merged="$1" target="$2" tmp
    mkdir -p "$(dirname -- "$target")"
    tmp="$target.tmp-$$"
    install -m 644 "$merged" "$tmp"
    mv -f "$tmp" "$target"
}

install_system_tools_mount() {
    local bindir="$1" tool source_rel target_name
    mkdir -p "$bindir"
    for tool in "${SYSTEM_TOOLS[@]}"; do
        source_rel="${tool%%:*}"
        target_name="${tool##*:}"
        [ -f "$SRC/$source_rel" ] || die "utilitario de sistema ausente: $SRC/$source_rel"
        install -m 755 "$SRC/$source_rel" "$bindir/$target_name"
    done
}

ensure_data_dirs_mount() {
    local dest="$1" data_dir
    for data_dir in "${DATA_DIRS[@]}"; do
        mkdir -p "$dest/data/$data_dir"
        chmod 755 "$dest/data/$data_dir"
    done
}

# ------------------------------------------------------- A) root: mount -----
inject_mount() {
    local cmd
    for cmd in losetup mount umount partprobe udevadm e2fsck mountpoint; do
        command -v "$cmd" >/dev/null 2>&1 || die "comando ausente: $cmd"
    done

    log "mapeando a imagem com losetup -fP"
    LOOP="$(losetup -fP --show "$IMG")"
    [ -n "$LOOP" ] || die "losetup nao devolveu um dispositivo"
    log "loop device: $LOOP"

    local root_dev="${LOOP}p2"
    for _ in $(seq 1 40); do
        if [ -b "$root_dev" ]; then break; fi
        partprobe "$LOOP" >/dev/null 2>&1 || true
        udevadm settle >/dev/null 2>&1 || true
        sleep 0.25
    done
    [ -b "$root_dev" ] || die "particao ROOT nao apareceu ($root_dev)"

    mkdir -p "$MNT" "$WORK"
    log "montando $root_dev em $MNT"
    mount -t ext4 "$root_dev" "$MNT" || die "falha ao montar $root_dev"
    MOUNTED=1

    local dest="$MNT/opt/archyos"
    [ -d "$dest" ] || die "$dest nao existe na imagem - a imagem nao e do ArchyOS?"

    backup_tree "$dest" archyos

    local merged="$WORK/config.json" stage="$WORK/payload"
    merge_config "$dest/data/config.json" "$merged"
    local config_changed=1
    if config_unchanged "$merged" "$dest/data/config.json"; then config_changed=0; fi

    if marker_matches "$dest/$MARKER" && [ "$config_changed" = 0 ]; then
        log "payload ja injetado e config inalterado; nada a copiar"
    else
        build_stage "$stage"
        prune_source_dirs "$dest"
        log "copiando payload para $dest"
        cp -a "$stage/." "$dest/"
        install_config_atomic "$merged" "$dest/data/config.json"
        fix_ownership "$dest"
        log "conteudo final de /opt/archyos:"
        ls -1 "$dest"
    fi

    install_system_tools_mount "$MNT/usr/local/bin"
    ensure_data_dirs_mount "$dest"

    log "desmontando"
    sync
    umount "$MNT" || umount -l "$MNT"
    MOUNTED=0

    log "verificando a ext4 com e2fsck -fn"
    if ! e2fsck -fn "$root_dev"; then
        die "e2fsck -fn encontrou erros; imagem nao sera publicada"
    fi
    losetup -d "$LOOP"
    LOOP=""
}

# --------------------------------------------- B) sem root: debugfs ---------
partition_geometry() {
    python3 - "$IMG" <<'PY'
import sys

img = sys.argv[1]
with open(img, "rb") as fh:
    mbr = fh.read(512)
for idx in range(4):
    entry = mbr[446 + 16 * idx: 446 + 16 * (idx + 1)]
    if len(entry) < 16 or entry[4] == 0:
        continue
    if idx + 1 == 2:
        start = int.from_bytes(entry[8:12], "little")
        size = int.from_bytes(entry[12:16], "little")
        print(start * 512, size * 512)
        break
PY
}

check_ext4_fix() {
    local image="$1" rc
    set +e
    e2fsck -fy "$image" > "$WORK/e2fsck.log" 2>&1
    rc=$?
    set -e
    case "$rc" in
        0) ;;
        1) warn "e2fsck -fy corrigiu erros (veja $WORK/e2fsck.log)" ;;
        *) die "e2fsck -fy falhou com codigo $rc (veja $WORK/e2fsck.log)" ;;
    esac
    if ! e2fsck -fn "$image" >/dev/null 2>&1; then
        die "e2fsck -fn ainda encontra erros apos a correcao"
    fi
}

tools_match_debugfs() {
    local tool target_name
    for tool in "${SYSTEM_TOOLS[@]}"; do
        target_name="${tool##*:}"
        debugfs -R "stat /usr/local/bin/$target_name" "$WORK/root.ext4" 2>/dev/null \
            | grep -q 'Size:' || return 1
    done
}

inject_debugfs() {
    local cmd
    for cmd in python3 dd e2fsck debugfs cp stat; do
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
    if [ "$avail" -lt $((length / 1024 + 2097152)) ]; then
        die "espaco insuficiente em $HERE (precisa de ~$((length / 1024 / 1024 + 2048))MB)"
    fi

    mkdir -p "$WORK"
    rm -rf "$WORK/root.ext4" "$WORK/old" "$WORK/oldbin" "$WORK/payload"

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
    if [ -d "$WORK/old/archyos" ]; then
        rm -rf "$WORK/old_tree"
        mv "$WORK/old/archyos" "$WORK/old_tree"
        rm -rf "$WORK/old"
        mv "$WORK/old_tree" "$WORK/old"
    fi
    [ -d "$WORK/old" ] || die "backup da interface antiga nao foi extraido"
    backup_tree "$WORK/old" archyos

    mkdir -p "$WORK/oldbin"
    debugfs -R "rdump /usr/local/bin $WORK/oldbin" "$WORK/root.ext4" >/dev/null 2>&1 \
        || warn "nao foi possivel ler /usr/local/bin da imagem; utilitarios serao regravados"

    local merged="$WORK/config.json"
    merge_config "$WORK/old/data/config.json" "$merged"
    local config_changed=1
    if config_unchanged "$merged" "$WORK/old/data/config.json"; then config_changed=0; fi

    if marker_matches "$WORK/old/$MARKER" && [ "$config_changed" = 0 ] \
       && tools_match_debugfs; then
        log "payload ja injetado, config e utilitarios inalterados; nada a gravar"
    else
        printf '%s\n' "$PAYLOAD_DIGEST" > "$WORK/ui-digest.txt"
        log "gerando as operacoes do debugfs"
        python3 "$HELPER" debugfs-script --src "$SRC" --work "$WORK" \
            --oldbin "$WORK/oldbin" --embed-key "$EMBED_EFFECTIVE"

        log "gravando a interface nova na imagem"
        debugfs -w -f "$WORK/debugfs.cmds" "$WORK/root.ext4" >"$WORK/debugfs.log" 2>&1 \
            || die "debugfs falhou; veja $WORK/debugfs.log"
        if grep -Ei 'error|not found|no such|failed' "$WORK/debugfs.log" \
            | grep -vi 'File exists' >/dev/null; then
            die "debugfs reportou erros; veja $WORK/debugfs.log"
        fi

        log "conferindo o resultado"
        debugfs -R "ls -l /opt/archyos/ui" "$WORK/root.ext4" 2>/dev/null | tail -n +2 | head -12
        debugfs -R "ls -l /opt/archyos/apps" "$WORK/root.ext4" 2>/dev/null | tail -n +2 | head -12

        log "reparando a ext4"
        check_ext4_fix "$WORK/root.ext4"

        log "devolvendo a particao para uma copia temporaria da imagem"
        local img_new="$WORK/ArchyOS.inject.img"
        rm -f "$img_new"
        cp --reflink=auto "$IMG" "$img_new" 2>/dev/null || cp "$IMG" "$img_new"
        dd if="$WORK/root.ext4" of="$img_new" bs=8M \
            oflag=seek_bytes conv=notrunc seek="$offset" status=none
        mv -f "$img_new" "$IMG"
    fi

    [ "$KEEP_WORK" = 1 ] || rm -rf "$WORK/root.ext4"
}

# --------------------------------------------------------------- recompress ---
recompress() {
    command -v xz >/dev/null 2>&1 || die "comando ausente: xz"
    local outdir outname tmp tmp_check
    outdir="$(dirname -- "$OUT")"
    outname="$(basename -- "$OUT")"
    mkdir -p "$outdir"
    tmp="$outdir/.${outname}.tmp-$$"
    tmp_check="$(basename -- "$tmp").sha256"
    TMP_FILES+=("$tmp" "$outdir/$tmp_check")

    log "recompactando com xz -T0 -6 (varios minutos)"
    xz -T0 -6 -c "$IMG" > "$tmp"

    log "verificando o arquivo temporario (xz -t + sha256sum -c)"
    xz -t "$tmp" || die "xz -t falhou no arquivo temporario"
    (cd "$outdir" && sha256sum "$(basename -- "$tmp")" > "$tmp_check")
    (cd "$outdir" && sha256sum -c "$tmp_check") || die "sha256sum -c falhou no arquivo temporario"

    log "publicando $OUT por rename atomico"
    mv -f "$tmp" "$OUT"
    (cd "$outdir" && sha256sum "$outname" > "$outname.sha256")
    (cd "$outdir" && sha256sum -c "$outname.sha256") || die "sha256sum -c falhou no arquivo publicado"
    rm -f "$outdir/$tmp_check"

    log "pronto: $OUT ($(du -h "$OUT" | cut -f1))"
    log "baixe com: scp vps:~/ArchyOS/$(basename "$OUT") ."
}

main() {
    log "ArchyOS inject | $(date '+%Y-%m-%d %H:%M') | uid $(id -u)"
    preflight
    prepare_image
    if [ "$(id -u)" -eq 0 ]; then
        inject_mount
    else
        warn "sem root: aplicando a interface via debugfs (sem mount/losetup)"
        inject_debugfs
    fi
    recompress
}

main "$@"

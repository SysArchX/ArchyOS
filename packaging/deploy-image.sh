#!/usr/bin/env bash
# Publica uma imagem ArchyOS pronta como release atomica no mesmo web root da
# Store, preservando o catalogo e os pacotes da release corrente.
# Uso: bash packaging/deploy-image.sh
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
ROOT="${ARCHY_STORE_DEPLOY_ROOT:-${HOME:-$HERE}/archy-store-server}"
IMAGE="${ARCHYOS_IMAGE:-$REPO/ArchyOS.img.xz}"
MANIFEST="${ARCHYOS_MANIFEST:-$IMAGE.manifest.json}"
SHA_FILE="${ARCHYOS_SHA256:-$IMAGE.sha256}"
SRC_STORE="${ARCHY_STORE_SRC:-$REPO/store}"
PORT="${ARCHY_STORE_PORT:-8090}"
SERVICE="${ARCHY_STORE_SERVICE:-archy-store.service}"
HEALTH_URL="${ARCHY_STORE_HEALTH_URL:-http://127.0.0.1:$PORT/catalog.json}"
KEEP="${ARCHYOS_KEEP_RELEASES:-3}"
USE_SYSTEM="${ARCHY_STORE_SYSTEM:-0}"
EXPECTED="${ARCHYOS_EXPECTED_PACKAGES:-70}"
export EXPECTED

log() { printf '\n\033[1;36m[deploy-image]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[deploy-image] erro:\033[0m %s\n' "$*" >&2; exit 1; }

for cmd in rsync curl python3 git date sleep seq readlink mv ln rm mkdir sha256sum; do
    command -v "$cmd" >/dev/null 2>&1 || die "comando ausente: $cmd"
done
[ -f "$IMAGE" ] || die "imagem ausente: $IMAGE"
[ -f "$MANIFEST" ] || die "manifest ausente: $MANIFEST"
[ -f "$SHA_FILE" ] || die "arquivo .sha256 ausente: $SHA_FILE"

log "validando hash local da imagem"
(cd "$(dirname -- "$IMAGE")" && sha256sum -c "$(basename -- "$SHA_FILE")") \
    || die "hash da imagem nao confere"

ts="$(date -u +%Y%m%dT%H%M%SZ)"
git_sha="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || printf 'nogit')"
release="$ROOT/releases/image-$ts-$git_sha"
log "staging: $release"
mkdir -p "$release" "$ROOT/releases" "$ROOT/logs" "$release/images"

# Seed the new release with the current web root so the catalog stays online.
if [ -d "$ROOT/current" ]; then
    rsync -a --exclude='images/' "$ROOT/current/" "$release/"
else
    [ -d "$SRC_STORE" ] || die "origem da store ausente: $SRC_STORE"
    rsync -a --exclude='__pycache__/' --exclude='*.pyc' \
        "$SRC_STORE/catalog.json" "$SRC_STORE/catalog.json.sha256" \
        "$SRC_STORE/server.py" "$release/"
    rsync -a "$SRC_STORE/packages/" "$release/packages/"
fi

rsync -a "$IMAGE" "$MANIFEST" "$SHA_FILE" "$release/images/"

swap_current() {
    local target="$1" old tmp
    if [ -L "$ROOT/current" ] || [ -e "$ROOT/current" ]; then
        old="$(readlink -f "$ROOT/current" 2>/dev/null || true)"
        if [ -n "$old" ] && [ -d "$old" ]; then
            tmp="$ROOT/previous.tmp-$$"
            ln -sfn "$old" "$tmp"
            mv -Tf "$tmp" "$ROOT/previous"
        fi
    fi
    tmp="$ROOT/current.tmp-$$"
    ln -sfn "$target" "$tmp"
    mv -Tf "$tmp" "$ROOT/current"
}

restart_service() {
    log "reiniciando $SERVICE"
    if [ "$USE_SYSTEM" = 1 ]; then
        sudo systemctl restart "$SERVICE" || die "falha ao reiniciar $SERVICE"
    else
        systemctl --user restart "$SERVICE" || die "falha ao reiniciar $SERVICE"
    fi
}

health_check() {
    log "health check: $HEALTH_URL"
    local attempt
    for attempt in $(seq 1 20); do
        if curl -fsS "$HEALTH_URL" \
            | python3 -c 'import json,os,sys; d=json.load(sys.stdin); assert isinstance(d, list) and len(d) == int(os.environ.get("ARCHYOS_EXPECTED_PACKAGES", "70"))'; then
            log "catalogo respondeu com $EXPECTED apps"
            return 0
        fi
        sleep 1
    done
    die "health check falhou apos 20 tentativas"
}

retain() {
    local old prev
    prev="$(readlink -f "$ROOT/previous" 2>/dev/null || true)"
    ls -1d "$ROOT/releases"/* 2>/dev/null | sort | head -n -"$KEEP" | while IFS= read -r old; do
        if [ "$old" = "$prev" ]; then continue; fi
        log "removendo release antiga: $old"
        rm -rf "$old"
    done || true
}

log "trocando current por $release"
swap_current "$release"
restart_service
health_check
retain
log "publicado: $(readlink -f "$ROOT/current")"

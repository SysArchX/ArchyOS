#!/usr/bin/env bash
# Publica o catalogo e os pacotes da Store na VPS por staging + symlink atomico.
# Uso: bash packaging/deploy-store.sh
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
SRC_STORE="${ARCHY_STORE_SRC:-$REPO/store}"
ROOT="${ARCHY_STORE_DEPLOY_ROOT:-${HOME:-$HERE}/archy-store-server}"
# The systemd unit serves ARCHY_STORE_ROOT=%h/archy-store-server/www, while the
# atomic release swap uses $ROOT/current.  Keep both in sync.
WWW_ROOT="${ARCHY_STORE_WWW_ROOT:-$ROOT/www}"
PORT="${ARCHY_STORE_PORT:-8090}"
SERVICE="${ARCHY_STORE_SERVICE:-archy-store.service}"
HEALTH_URL="${ARCHY_STORE_HEALTH_URL:-http://127.0.0.1:$PORT/catalog.json}"
KEEP="${ARCHYOS_KEEP_RELEASES:-3}"
SKIP_BUILD="${SKIP_BUILD:-0}"
USE_SYSTEM="${ARCHY_STORE_SYSTEM:-0}"
EXPECTED="${ARCHYOS_EXPECTED_PACKAGES:-70}"
export EXPECTED

log() { printf '\n\033[1;36m[deploy-store]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[deploy-store] aviso:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m[deploy-store] erro:\033[0m %s\n' "$*" >&2; exit 1; }

for cmd in cp curl python3 git date sleep seq readlink mv ln rm mkdir find sha256sum; do
    command -v "$cmd" >/dev/null 2>&1 || die "comando ausente: $cmd"
done
[ -d "$SRC_STORE" ] || die "origem da store ausente: $SRC_STORE"

if [ "$SKIP_BUILD" != 1 ]; then
    log "gerando catalogo e pacotes (source-date deterministico)"
    (cd "$REPO" && python3 store/build_packages.py)
fi
[ -f "$SRC_STORE/catalog.json" ] || die "$SRC_STORE/catalog.json ausente"
[ -f "$SRC_STORE/catalog.json.sha256" ] || die "$SRC_STORE/catalog.json.sha256 ausente"
(cd "$SRC_STORE" && sha256sum -c catalog.json.sha256) || die "hash do catalogo nao confere"

log "validando manifesto v2 e hashes dos pacotes"
python3 - "$SRC_STORE/catalog.json" "$SRC_STORE/packages" "$EXPECTED" <<'PY'
import hashlib
import json
import pathlib
import sys

catalog_path = pathlib.Path(sys.argv[1])
packages = pathlib.Path(sys.argv[2])
expected = int(sys.argv[3])
entries = json.loads(catalog_path.read_text(encoding="utf-8"))
if len(entries) != expected:
    raise SystemExit("catalogo com %d apps, esperado %d" % (len(entries), expected))
for entry in entries:
    app_id = str(entry.get("id", ""))
    for key in ("manifestVersion", "version", "permissions", "dependencies",
                "changelog", "minOsVersion", "capabilities", "sha256", "bytes"):
        if key not in entry:
            raise SystemExit("%s sem campo obrigatorio: %s" % (app_id, key))
    if entry["manifestVersion"] != 2:
        raise SystemExit("%s com manifestVersion invalido" % app_id)
    for key in ("permissions", "dependencies", "capabilities"):
        if not isinstance(entry[key], list) or not all(isinstance(v, str) for v in entry[key]):
            raise SystemExit("%s campo invalido: %s" % (app_id, key))
    package = packages / ("%s.tar.gz" % app_id)
    if not package.is_file():
        raise SystemExit("pacote ausente: %s" % package)
    digest = hashlib.sha256(package.read_bytes()).hexdigest()
    if digest != entry["sha256"]:
        raise SystemExit("sha256 nao confere: %s" % app_id)
    if package.stat().st_size != entry["bytes"]:
        raise SystemExit("bytes nao confere: %s" % app_id)
print("catalogo v2 e %d pacotes validados" % expected)
PY

ts="$(date -u +%Y%m%dT%H%M%SZ)"
git_sha="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || printf 'nogit')"
release="$ROOT/releases/store-$ts-$git_sha"
log "staging: $release"
mkdir -p "$release" "$ROOT/releases" "$ROOT/logs"

copy_tree() {
    local src="$1" dst="$2"
    rm -rf "$dst"
    mkdir -p "$dst"
    cp -a "$src"/. "$dst"/
    find "$dst" -type d -name '__pycache__' -prune -exec rm -rf {} + 2>/dev/null || true
    find "$dst" -type f -name '*.pyc' -delete 2>/dev/null || true
}

rm -f "$release"/catalog.json "$release"/catalog.json.sha256 "$release"/server.py
cp -a "$SRC_STORE/catalog.json" "$SRC_STORE/catalog.json.sha256" \
    "$SRC_STORE/server.py" "$release/"
copy_tree "$SRC_STORE/packages" "$release/packages"

# Lightweight UI/config channel (served by server.py allowlist).
mkdir -p "$release/updates/ui"
if [ -d "$SRC_STORE/updates/ui" ]; then
    copy_tree "$SRC_STORE/updates/ui" "$release/updates/ui"
    find "$release/updates/ui" -type f -name '*.tmp-*' -delete 2>/dev/null || true
else
    warn "sem $SRC_STORE/updates/ui; rode scripts/build-ui-update.sh"
fi

# An image deployment may have added a downloadable image to the live release;
# keep it when publishing a new catalog release.
if [ -d "$ROOT/current/images" ]; then
    rsync -a "$ROOT/current/images/" "$release/images/"
fi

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

sync_public_root() {
    local target="$1"
    log "sincronizando raiz publica $WWW_ROOT"
    mkdir -p "$WWW_ROOT"
    rm -f "$WWW_ROOT/catalog.json" "$WWW_ROOT/catalog.json.sha256"
    cp -a "$target/catalog.json" "$target/catalog.json.sha256" "$WWW_ROOT/"
    copy_tree "$target/packages" "$WWW_ROOT/packages"
    copy_tree "$target/updates" "$WWW_ROOT/updates"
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
sync_public_root "$release"
restart_service
health_check
retain
log "publicado: $(readlink -f "$ROOT/current")"

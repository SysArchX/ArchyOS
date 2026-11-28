#!/usr/bin/env bash
# Publica o canal leve de UI/config na VPS usando o deploy atômico da Store.
# Uso (na VPS, após git pull): bash packaging/deploy-ui-update.sh
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
URL="${ARCHY_STORE_URL:-http://127.0.0.1:8090}"
PYTHON="${PYTHON:-python3}"
command -v "$PYTHON" >/dev/null 2>&1 || PYTHON="python"

log() { printf '\n\033[1;36m[deploy-ui]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[deploy-ui] erro:\033[0m %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null 2>&1 || die "curl ausente"

log "gerando bundle determinístico e manifesto"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1700000000}" \
    bash "$REPO/scripts/build-ui-update.sh"

MANIFEST="$REPO/store/updates/ui/ui-update.json"
[ -f "$MANIFEST" ] || die "$MANIFEST não gerado"
VERSION="$("$PYTHON" - "$MANIFEST" <<'PY'
import json
import pathlib
import sys
print(json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))["version"])
PY
)"

log "publicando catálogo + pacotes + canal UI por staging/symlink"
SKIP_BUILD="${SKIP_BUILD:-1}" bash "$REPO/packaging/deploy-store.sh"

log "health check do canal UI ($VERSION)"
export VERSION
for attempt in $(seq 1 20); do
    if curl -fsS "$URL/updates/ui/ui-update.json" \
        | "$PYTHON" -c 'import json,os,sys; d=json.load(sys.stdin); assert d["version"] == os.environ["VERSION"]; assert len(d["sha256"]) == 64; assert d["size"] > 0' ; then
        log "canal UI publicado: $VERSION"
        exit 0
    fi
    sleep 1
done
die "health check do canal UI falhou após 20 tentativas"

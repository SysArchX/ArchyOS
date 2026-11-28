#!/usr/bin/env bash
# Gera um bundle determinístico de poucos MB com UI/config do ArchyOS.
# Uso: bash scripts/build-ui-update.sh
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
OUT_DIR="${ARCHY_UI_UPDATE_OUT:-$REPO/store/updates/ui}"
EPOCH="${SOURCE_DATE_EPOCH:-1700000000}"
RELEASED="${UI_UPDATE_RELEASED:-2023-11-14T22:13:20Z}"
BASE_VERSION="${UI_UPDATE_BASE_VERSION:-1.0.0}"
MIN_OS="${UI_UPDATE_MIN_OS:-1.0.0}"
CHANGELOG="${UI_UPDATE_CHANGELOG:-Interface Archy OS, apps ricos, firmware do display e tema automático.}"
BASE_URL="${ARCHY_UI_UPDATE_BASE_URL:-http://163.176.170.31:8090/updates/ui}"
PYTHON="${PYTHON:-python3}"
command -v "$PYTHON" >/dev/null 2>&1 || PYTHON="python"

for cmd in tar gzip sha256sum wc mkdir rm mv awk sort find; do
    command -v "$cmd" >/dev/null 2>&1 || { printf 'erro: comando ausente: %s\n' "$cmd" >&2; exit 1; }
done

case "$EPOCH" in
    ''|*[!0-9]*) printf 'erro: SOURCE_DATE_EPOCH inválido: %s\n' "$EPOCH" >&2; exit 1 ;;
esac

log() { printf '\n\033[1;36m[ui-update]\033[0m %s\n' "$*"; }

CONFIG="$REPO/packaging/release-config.json"
[ -f "$CONFIG" ] || { printf 'erro: %s ausente\n' "$CONFIG" >&2; exit 1; }

VERSION="$("$PYTHON" - "$CONFIG" <<'PY'
import json
import pathlib
import sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
version = str(data.get("uiUpdateReleaseVersion", data.get("uiUpdateVersion", data.get("version", "0.0.0")))).strip()
if not version:
    raise SystemExit("uiUpdateVersion vazio")
print(version)
PY
)"

BUNDLE_NAME="ui-update-${VERSION}.tar.gz"
MANIFEST="$OUT_DIR/ui-update.json"
BUNDLE="$OUT_DIR/$BUNDLE_NAME"
TMP_LIST="$(mktemp)"
TMP_BUNDLE="$OUT_DIR/.${BUNDLE_NAME}.tmp.$$"

mkdir -p "$OUT_DIR"

log "coletando arquivos permitidos (versão $VERSION)"
find Main.qml apps ui backend icons \
     store/apps_data.py store/build_packages.py store/server.py \
     packaging/release-config.json README.md \
     -type f ! -path '*/__pycache__/*' ! -name '*.pyc' -print \
    | LC_ALL=C sort > "$TMP_LIST"

count="$(wc -l < "$TMP_LIST" | tr -d ' ')"
[ "$count" -gt 10 ] || { printf 'erro: lista de arquivos suspeita (%s)\n' "$count" >&2; exit 1; }

# fixed mtime/uid/gid + gzip without timestamp => byte-identical bundles
tar --format=ustar --sort=name --mtime="@$EPOCH" --owner=0 --group=0 --numeric-owner \
    -cf - -C "$REPO" -T "$TMP_LIST" | gzip -9 -n > "$TMP_BUNDLE"
mv -f "$TMP_BUNDLE" "$BUNDLE"
rm -f "$TMP_LIST"

SHA="$(sha256sum "$BUNDLE" | awk '{print $1}')"
SIZE="$(wc -c < "$BUNDLE" | tr -d ' ')"
URL="$BASE_URL/$BUNDLE_NAME"

log "gravando manifesto $MANIFEST"
"$PYTHON" - "$MANIFEST" "$VERSION" "$RELEASED" "$SHA" "$SIZE" "$URL" \
    "$CHANGELOG" "$BASE_VERSION" "$MIN_OS" <<'PY'
import json
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
data = {
    "version": sys.argv[2],
    "released": sys.argv[3],
    "sha256": sys.argv[4],
    "size": int(sys.argv[5]),
    "url": sys.argv[6],
    "changelog": sys.argv[7],
    "baseVersion": sys.argv[8],
    "minOsVersion": sys.argv[9],
}
path.write_text(
    json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
    encoding="utf-8",
)
PY

log "bundle: $BUNDLE"
log "sha256: $SHA"
log "tamanho: $SIZE bytes"
log "manifestos: $MANIFEST"

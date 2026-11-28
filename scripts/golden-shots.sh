#!/usr/bin/env bash
# Generate the 320x480 golden screenshots used for visual review.
#
# Uso: bash scripts/golden-shots.sh [output-dir]
# Padrão: shots/ na raiz do repositório.
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
OUT="${1:-$REPO/shots}"
PYTHON="${PYTHON:-python3}"

log() { printf '\n\033[1;36m[golden-shots]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[golden-shots] erro:\033[0m %s\n' "$*" >&2; exit 1; }

command -v "$PYTHON" >/dev/null 2>&1 || die "python3 ausente"
[ -f "$REPO/main.py" ] || die "main.py ausente em $REPO"
mkdir -p "$OUT"

generate() {
    local name="$1"
    shift
    log "gerando $name.png"
    (cd "$REPO" && ARCHYOS_SHOT_SIZE=320x480 QT_QPA_PLATFORM=offscreen \
        "$PYTHON" main.py --selftest --skip-onboarding --shot "$OUT/$name.png" "$@")
}

generate Home
generate Store --open store
generate Settings --open settings
generate Cloud --open settings --section cloud
generate Files --open files

log "validando dimensões dos PNGs"
"$PYTHON" - "$OUT" <<'PY'
import pathlib
import struct
import sys

out = pathlib.Path(sys.argv[1])
expected = (320, 480)
for name in ("Home", "Store", "Settings", "Cloud", "Files"):
    path = out / ("%s.png" % name)
    header = path.read_bytes()[:24]
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise SystemExit("PNG invalido: %s" % path)
    width, height = struct.unpack(">II", header[16:24])
    if (width, height) != expected:
        raise SystemExit("%s tem %dx%d, esperado 320x480" % (path, width, height))
    print("%-10s %dx%d" % (name, width, height))
PY

log "capturas prontas em $OUT"

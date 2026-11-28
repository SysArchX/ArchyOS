#!/usr/bin/env bash
# Valida uma release ArchyOS: manifest, catalogo, pacotes, hashes e boot.
# Uso: bash scripts/check-release.sh
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
IMAGE="${ARCHYOS_IMAGE:-$REPO/ArchyOS.img.xz}"
MANIFEST="${ARCHYOS_MANIFEST:-$IMAGE.manifest.json}"
SHA_FILE="${ARCHYOS_SHA256:-$IMAGE.sha256}"
CATALOG="${ARCHYOS_CATALOG:-$REPO/store/catalog.json}"
CATALOG_SHA="${CATALOG}.sha256"
PACKAGES="${ARCHYOS_PACKAGES:-$REPO/store/packages}"
CONFIG="${ARCHYOS_CONFIG:-$REPO/packaging/release-config.json}"
UPDATE_MANIFEST="${ARCHYOS_UPDATE_MANIFEST:-}"
BOOT_CHECKER="${ARCHYOS_IMAGE_CHECKER:-$HERE/check_boot.py}"
EXPECTED="${ARCHYOS_EXPECTED_PACKAGES:-70}"

log() { printf '\n\033[1;36m[check-release]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[check-release] erro:\033[0m %s\n' "$*" >&2; exit 1; }

for cmd in python3 sha256sum xz; do
    command -v "$cmd" >/dev/null 2>&1 || die "comando ausente: $cmd"
done
for file in "$MANIFEST" "$SHA_FILE" "$CATALOG" "$CATALOG_SHA" "$CONFIG" "$BOOT_CHECKER"; do
    [ -f "$file" ] || die "arquivo ausente: $file"
done
[ -d "$PACKAGES" ] || die "diretorio de pacotes ausente: $PACKAGES"
[ -f "$IMAGE" ] || die "imagem ausente: $IMAGE"
if [ -n "$UPDATE_MANIFEST" ]; then
    [ -f "$UPDATE_MANIFEST" ] || die "manifest de update ausente: $UPDATE_MANIFEST"
fi

log "validando hash da imagem e do catalogo"
(cd "$(dirname -- "$SHA_FILE")" && sha256sum -c "$(basename -- "$SHA_FILE")") \
    || die "hash da imagem nao confere"
(cd "$(dirname -- "$CATALOG_SHA")" && sha256sum -c "$(basename -- "$CATALOG_SHA")") \
    || die "hash do catalogo nao confere"

log "validando manifest contra catalogo e config de fabrica"
python3 - "$MANIFEST" "$CATALOG" "$CONFIG" "$EXPECTED" <<'PY'
import hashlib
import json
import pathlib
import sys

manifest_path, catalog_path, config_path, expected = sys.argv[1:]
manifest = json.loads(pathlib.Path(manifest_path).read_text(encoding="utf-8"))
for key in ("version", "timestamp", "git_sha", "catalog_sha256", "config_sha256", "base_image"):
    if key not in manifest:
        raise SystemExit("manifest sem campo obrigatorio: %s" % key)
for key, path in (("catalog_sha256", catalog_path), ("config_sha256", config_path)):
    actual = hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()
    if manifest[key] != actual:
        raise SystemExit("%s do manifest (%s) nao confere com %s (%s)" % (
            key, manifest[key], path, actual))
base = manifest["base_image"]
if not base.get("url") or len(str(base.get("sha256", ""))) != 64:
    raise SystemExit("base_image do manifest incompleta")
entries = json.loads(pathlib.Path(catalog_path).read_text(encoding="utf-8"))
if len(entries) != int(expected):
    raise SystemExit("catalogo com %d apps, esperado %d" % (len(entries), int(expected)))
for entry in entries:
    app_id = str(entry.get("id", ""))
    if int(entry.get("manifestVersion", 0)) != 2:
        raise SystemExit("manifestVersion invalido em %s" % app_id)
    for key in ("version", "permissions", "dependencies", "changelog",
                "minOsVersion", "capabilities", "sha256", "bytes"):
        if key not in entry:
            raise SystemExit("%s sem campo v2: %s" % (app_id, key))
    for key in ("permissions", "dependencies", "capabilities"):
        if not isinstance(entry[key], list) or not all(isinstance(v, str) for v in entry[key]):
            raise SystemExit("%s campo v2 invalido: %s" % (app_id, key))
print("manifest OK (v%s, catalogo v2 e config conferem)" % manifest["version"])
PY

log "validando $EXPECTED pacotes e seus hashes"
python3 - "$CATALOG" "$PACKAGES" "$EXPECTED" <<'PY'
import hashlib
import json
import pathlib
import sys

catalog_path, packages_path, expected = sys.argv[1:]
entries = json.loads(pathlib.Path(catalog_path).read_text(encoding="utf-8"))
packages = pathlib.Path(packages_path)
seen = set()
for entry in entries:
    app_id = str(entry.get("id", ""))
    if not app_id or "/" in app_id or app_id in seen:
        raise SystemExit("id de app invalido ou duplicado: %r" % app_id)
    seen.add(app_id)
    target = packages / ("%s.tar.gz" % app_id)
    if not target.is_file():
        raise SystemExit("pacote ausente: %s" % target)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    if entry.get("sha256") != digest:
        raise SystemExit("sha256 de %s nao confere com o catalogo" % app_id)
    if entry.get("bytes") != target.stat().st_size:
        raise SystemExit("bytes de %s nao confere com o catalogo" % app_id)
extras = sorted(p.name for p in packages.glob("*.tar.gz")
                if p.name not in {"%s.tar.gz" % app_id for app_id in seen})
if extras:
    raise SystemExit("pacotes extras no diretorio: %s" % ", ".join(extras))
print("pacotes OK (%d/%d)" % (len(seen), int(expected)))
PY

if [[ "$IMAGE" == *.xz ]]; then
    log "xz -t na imagem"
    xz -t "$IMAGE" || die "xz -t falhou"
fi

if [ -n "$UPDATE_MANIFEST" ]; then
    log "validando manifest de update para o atualizador A/B"
    python3 - "$UPDATE_MANIFEST" "$MANIFEST" "$IMAGE" <<'PY'
import hashlib
import json
import pathlib
import sys
from urllib.parse import urlparse

update_path, build_path, image_path = map(pathlib.Path, sys.argv[1:])
update = json.loads(update_path.read_text(encoding="utf-8"))
build = json.loads(build_path.read_text(encoding="utf-8"))
for key in ("version", "released", "sha256", "size", "url", "changelog"):
    if key not in update:
        raise SystemExit("update manifest sem campo obrigatorio: %s" % key)
sha = hashlib.sha256()
with image_path.open("rb") as handle:
    for chunk in iter(lambda: handle.read(1024 * 1024), b""):
        sha.update(chunk)
digest = sha.hexdigest()
if update["sha256"] != digest:
    raise SystemExit("sha256 do update manifest nao confere com a imagem")
if int(update["size"]) != image_path.stat().st_size:
    raise SystemExit("size do update manifest nao confere com a imagem")
if update["version"] != build.get("version"):
    raise SystemExit("versao do update manifest difere do manifest de build")
parsed = urlparse(str(update["url"]))
if parsed.scheme != "https" or not parsed.netloc or parsed.username or parsed.password:
    raise SystemExit("url do update manifest deve ser HTTPS sem credenciais")
print("update manifest OK (v%s)" % update["version"])
PY
fi

log "verificando arquivos de boot na imagem"
if [[ "$BOOT_CHECKER" == *.py ]]; then
    python3 "$BOOT_CHECKER" "$IMAGE" || die "verificador de boot falhou"
else
    "$BOOT_CHECKER" "$IMAGE" || die "verificador de boot falhou"
fi

log "release validada: $IMAGE"

#!/usr/bin/env python3
"""Generate the hosted ArchyOS Store catalog and every app package.

Usage:

    python3 store/build_packages.py
    SOURCE_DATE_EPOCH=1700000000 python3 -m store.build_packages

Outputs, relative to this file:

    catalog.json              complete catalog consumed by the Store app
    catalog.json.sha256       checksum for `sha256sum -c catalog.json.sha256`
    packages/<id>.tar.gz      one installable app per catalog entry

The archive bytes are deterministic: fixed member order, fixed uid/gid/mode and
SOURCE_DATE_EPOCH for both tar and the gzip header.  Identical packages are not
rewritten.  The QML bodies come from packaging/store_templates/.
"""

import gzip
import hashlib
import io
import json
import os
import pathlib
import re
import tarfile

try:  # python -m store.build_packages
    from . import apps_data
except ImportError:  # python store/build_packages.py
    import apps_data

BASE = pathlib.Path(__file__).resolve().parent
ROOT = BASE.parent
PACKAGES = BASE / "packages"
CATALOG = BASE / "catalog.json"
CATALOG_SHA = BASE / "catalog.json.sha256"
TEMPLATES = ROOT / "packaging" / "store_templates"

TEMPLATE_FOR_MODE = {
    "calculator": "calc.qml",
    "vault": "vault.qml",
    "draw": "draw.qml",
    "data": "api.qml",
    "static": "info.qml",
}

# Rich hosted apps use the shared rich.qml template; @@KIND@@ identifies the
# app to the backend/UI (the app id is enough).  IDs not listed here keep the
# mode-based template as a compatibility fallback.
RICH_TEMPLATE_IDS = {
    "mail", "browser", "stopwatch", "hashgen", "taxcalc", "pacman", "torrent",
    "music", "gallery", "downloader", "processes", "weather", "currency",
    "tasks", "qrcode", "textedit", "rss", "astronomy", "zip", "vault", "logs",
    "ssh", "ping", "periodic", "temperature",
}
TEMPLATE_FOR_ID = {app_id: "rich.qml" for app_id in RICH_TEMPLATE_IDS}
SAFE_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")


def esc(value):
    return (
        str(value)
        .replace("\\", " ")
        .replace('"', "'")
        .replace("\n", " ")
        .strip()
    )


def render(entry):
    app_id = entry["id"]
    template_name = TEMPLATE_FOR_ID.get(app_id, TEMPLATE_FOR_MODE.get(entry["mode"], "info.qml"))
    template = (TEMPLATES / template_name).read_text(encoding="utf-8")
    replacements = {
        "@@ID@@": app_id,
        "@@KIND@@": app_id,
        "@@NAME@@": esc(entry["name"]),
        "@@DESC@@": esc(entry["description"]),
        "@@CATEGORY@@": esc(entry["category"]),
        "@@ICON@@": entry["icon"],
        "@@TINT@@": entry["tint"],
    }
    for key, value in replacements.items():
        template = template.replace(key, value)
    if re.search(r"@@[A-Z]+@@", template):
        raise SystemExit("placeholder nao substituido em %s (%s)" % (app_id, template_name))
    return template


def source_date_epoch():
    raw = os.environ.get("SOURCE_DATE_EPOCH")
    if raw is not None:
        try:
            epoch = int(raw)
        except ValueError as exc:
            raise SystemExit("SOURCE_DATE_EPOCH invalido: %s" % raw) from exc
        if epoch < 0:
            raise SystemExit("SOURCE_DATE_EPOCH nao pode ser negativo")
        return epoch
    # Fixed default keeps packages byte-identical even before the first commit
    # and on machines without git. Callers may still pin another epoch.
    return 1700000000


def atomic_write(path, data):
    tmp = path.with_name(path.name + ".tmp-%d" % os.getpid())
    tmp.write_bytes(data)
    os.replace(tmp, path)


def package_bytes(app_id, manifest, qml, epoch):
    manifest_bytes = (
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    ).encode("utf-8")
    qml_bytes = qml.encode("utf-8")
    raw = io.BytesIO()
    with gzip.GzipFile(
        filename="", mode="wb", compresslevel=9, fileobj=raw, mtime=epoch
    ) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            for name, payload in (("manifest.json", manifest_bytes), ("app.qml", qml_bytes)):
                info = tarfile.TarInfo(name="%s/%s" % (app_id, name))
                info.size = len(payload)
                info.mtime = epoch
                info.mode = 0o644
                info.uid = 0
                info.gid = 0
                info.uname = ""
                info.gname = ""
                tar.addfile(info, io.BytesIO(payload))
    return raw.getvalue()


V2_FIELDS = (
    "manifestVersion", "version", "permissions", "dependencies",
    "changelog", "minOsVersion", "capabilities",
)


def validate_v2(entry):
    """Check the additive v2 fields before they reach the catalog/packages."""
    if int(entry.get("manifestVersion", 0)) != apps_data.MANIFEST_VERSION:
        raise SystemExit("manifestVersion invalido em %s" % entry.get("id"))
    for field in ("version", "changelog", "minOsVersion"):
        value = entry.get(field)
        if not isinstance(value, str) or not value.strip():
            raise SystemExit("campo v2 vazio ou invalido em %s: %s" % (entry.get("id"), field))
    for field in ("permissions", "dependencies", "capabilities"):
        value = entry.get(field)
        if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
            raise SystemExit("campo v2 deve ser lista de strings em %s: %s" % (
                entry.get("id"), field))
    expected = apps_data.capabilities_for(entry["permissions"])
    if entry["capabilities"] != expected:
        raise SystemExit("capabilities nao conferem com permissions em %s" % entry.get("id"))


def verify_manifest(blob, app_id, expected=None):
    """Read the manifest back out of the archive and check its identity."""
    with tarfile.open(fileobj=io.BytesIO(blob), mode="r:gz") as tar:
        member = tar.getmember("%s/manifest.json" % app_id)
        extracted = tar.extractfile(member)
        if extracted is None:
            raise ValueError("manifest nao pode ser lido em %s" % app_id)
        manifest = json.loads(extracted.read().decode("utf-8"))
    if manifest.get("id") != app_id:
        raise ValueError("manifest.id=%r nao confere com %r" % (manifest.get("id"), app_id))
    if expected is not None:
        for field in V2_FIELDS:
            if field not in manifest:
                raise ValueError("manifest sem campo v2 %s em %s" % (field, app_id))
            if manifest[field] != expected[field]:
                raise ValueError("manifest.%s nao confere em %s" % (field, app_id))
    return manifest


def build():
    epoch = source_date_epoch()
    entries = apps_data.catalog_entries()
    expected = int(os.environ.get("ARCHYOS_EXPECTED_PACKAGES", "70"))
    if len(entries) != expected:
        raise SystemExit("catalogo deve ter %d apps, tem %d" % (expected, len(entries)))

    PACKAGES.mkdir(parents=True, exist_ok=True)
    changed = 0
    expected_ids = set()
    enriched_entries = []

    print("SOURCE_DATE_EPOCH=%d" % epoch)
    for entry in entries:
        app_id = str(entry["id"])
        if not SAFE_ID.fullmatch(app_id):
            raise SystemExit("id de app inseguro: %r" % app_id)
        expected_ids.add(app_id)
        validate_v2(entry)
        version = str(entry["version"])
        manifest = {
            # v1 fields first; old clients ignore the additive v2 block below.
            "id": app_id,
            "name": entry["name"],
            "icon": entry["icon"],
            "tint": entry["tint"],
            "ram": entry["ram"],
            "source": "apps/%s/app.qml" % app_id,
            "category": entry["category"],
            "version": version,
            "command": entry.get("command", ""),
        }
        manifest.update({field: entry[field] for field in V2_FIELDS})
        if manifest["id"] != app_id:
            raise SystemExit("manifest.id nao confere para %s" % app_id)

        blob = package_bytes(app_id, manifest, render(entry), epoch)
        verify_manifest(blob, app_id, manifest)
        digest = hashlib.sha256(blob).hexdigest()

        target = PACKAGES / ("%s.tar.gz" % app_id)
        existed = target.is_file()
        status = "igual"
        if not existed or target.read_bytes() != blob:
            atomic_write(target, blob)
            status = "atualizado" if existed else "novo"
            changed += 1

        enriched = dict(entry)
        enriched["version"] = version
        enriched["sha256"] = digest
        enriched["bytes"] = len(blob)
        enriched_entries.append(enriched)
        print("%-18s %5d B  %s  %s" % (app_id, len(blob), digest[:12], status))

    for stale in PACKAGES.glob("*.tar.gz"):
        stale_id = stale.name[: -len(".tar.gz")]
        if stale_id not in expected_ids:
            stale.unlink()
            print("%-18s removido (fora do catalogo)" % stale_id)
            changed += 1
    for leftover in PACKAGES.glob("*.tmp-*"):
        leftover.unlink()

    catalog_bytes = (
        json.dumps(enriched_entries, ensure_ascii=False, indent=2) + "\n"
    ).encode("utf-8")
    if not CATALOG.is_file() or CATALOG.read_bytes() != catalog_bytes:
        atomic_write(CATALOG, catalog_bytes)
        changed += 1
    sha_bytes = (
        "%s  %s\n" % (hashlib.sha256(catalog_bytes).hexdigest(), CATALOG.name)
    ).encode("ascii")
    if not CATALOG_SHA.is_file() or CATALOG_SHA.read_bytes() != sha_bytes:
        atomic_write(CATALOG_SHA, sha_bytes)

    print("\n%d apps -> %s + %d pacotes (%d arquivos alterados)" % (
        len(enriched_entries), CATALOG.name, len(expected_ids), changed
    ))


if __name__ == "__main__":
    build()

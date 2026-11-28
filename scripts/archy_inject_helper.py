#!/usr/bin/env python3
"""Helpers used by inject_ui.sh.

Three small commands live here so the mount path and the debugfs path share
exactly the same rules:

  digest        deterministic digest of the payload that will be injected
  merge-config  factory defaults + the user's existing config (user always wins)
  debugfs-script generate the debugfs command file for the unprivileged path

Nothing in this file writes inside an image; callers pass paths explicitly.
"""

import argparse
import copy
import hashlib
import json
import os
import pathlib
import sys

PAYLOAD_ENTRIES = ("main.py", "Main.qml", "apps", "ui", "backend", "icons", "packaging", "store")
CLOUD_KEY = "data/cloud/id_ed25519"
MARKER = ".archyos-ui-sha256"
FACTORY_CONFIG = "packaging/release-config.json"
SYSTEM_TOOLS = {
    "archyos-safe-mode": "packaging/archyos-safe-mode",
    "archyos-system-update": "packaging/archyos-system-update",
    "archyos-calibrate-touch": "packaging/calibrate-touch.sh",
    "archyos-set-brightness": "packaging/set-brightness.sh",
    "archyos-hardware-selftest": "packaging/hardware-selftest.sh",
}
DATA_DIRS = (
    "trash", "notes/history", "calibration", "vault/recovery",
    "vault/backups", "vault/previews", "automations", "alerts",
    "profiles", "logs", "screenshots",
)
EXECUTABLE_RELS = set(SYSTEM_TOOLS.values()) | {
    "packaging/archyos-session",
    "packaging/archyos-growfs",
    "packaging/chroot-setup.sh",
}


def is_executable(rel):
    """Mode is explicit so Windows checkouts digest the same as Linux."""
    if rel.startswith("/usr/local/bin/archyos-"):
        return True
    return rel in EXECUTABLE_RELS or rel.endswith(".sh")


def _excluded(rel):
    parts = pathlib.PurePosixPath(rel).parts
    if any(part in ("__pycache__", ".git") or part.startswith(".inject") for part in parts):
        return True
    name = parts[-1] if parts else ""
    if name in ("Image", "0.fat") or name.endswith((".img", ".img.xz", ".xz", ".dtb", ".pyc")):
        return True
    return False


def payload_entries(src, embed_key):
    """Top-level entries copied into /opt/archyos."""
    entries = [entry for entry in PAYLOAD_ENTRIES if (src / entry).exists()]
    if int(embed_key) == 1 and (src / CLOUD_KEY).is_file():
        entries.append(CLOUD_KEY)
    return entries


def payload_files(src, entries):
    for entry in entries:
        full = src / entry
        if full.is_file():
            if not _excluded(entry):
                yield entry, full
            continue
        for path in sorted(full.rglob("*")):
            rel = path.relative_to(src).as_posix()
            if path.is_file() and not _excluded(rel):
                yield rel, path


def cmd_digest(args):
    src = pathlib.Path(args.src).resolve()
    digest = hashlib.sha256()
    digest.update(("embed-cloud-key=%d\0" % int(args.embed_key)).encode("utf-8"))
    files = 0
    for rel, path in sorted(payload_files(src, payload_entries(src, args.embed_key))):
        mode = "755" if is_executable(rel) else "644"
        digest.update(rel.encode("utf-8") + b"\0" + mode.encode("ascii") + b"\0")
        digest.update(path.read_bytes())
        files += 1
    print(digest.hexdigest())
    if args.verbose:
        print("payload files: %d" % files, file=sys.stderr)


def deep_merge(base, overlay):
    """Return base with overlay applied; existing user values are never replaced."""
    result = copy.deepcopy(base)
    if not isinstance(overlay, dict):
        return result
    for key, value in overlay.items():
        if isinstance(value, dict) and isinstance(result.get(key), dict):
            result[key] = deep_merge(result[key], value)
        else:
            result[key] = value
    return result


def _atomic_write(path, text):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp-%d" % os.getpid())
    tmp.write_text(text, encoding="utf-8")
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def cmd_merge_config(args):
    factory = pathlib.Path(args.factory)
    if not factory.is_file():
        raise SystemExit("factory config ausente: %s" % factory)
    defaults = json.loads(factory.read_text(encoding="utf-8"))
    if not isinstance(defaults, dict):
        raise SystemExit("factory config nao e um objeto JSON: %s" % factory)

    existing = {}
    existing_path = pathlib.Path(args.existing) if args.existing else None
    if existing_path and existing_path.is_file():
        try:
            loaded = json.loads(existing_path.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                existing = loaded
        except (OSError, ValueError) as exc:
            print("config atual invalido (%s); usando apenas os defaults" % exc, file=sys.stderr)

    merged = deep_merge(defaults, existing)
    _atomic_write(args.output, json.dumps(merged, ensure_ascii=False, indent=2) + "\n")


def _quote(path):
    return '"%s"' % path.replace('"', '\\"') if (" " in path or '"' in path) else path


def cmd_debugfs_script(args):
    src = pathlib.Path(args.src).resolve()
    work = pathlib.Path(args.work).resolve()
    old = work / "old"
    oldbin = pathlib.Path(args.oldbin) if args.oldbin else work / "oldbin"
    dest_root = "/opt/archyos"
    cmds = []
    emitted_rmdirs = set()

    def target(rel):
        if pathlib.PurePosixPath(rel).is_absolute():
            return rel
        return "%s/%s" % (dest_root, rel)

    def exists_in_old(rel):
        if pathlib.PurePosixPath(rel).is_absolute():
            return pathlib.Path(rel).exists()
        return (old / rel).exists()

    def drop(rel):
        full = old / rel
        if full.is_dir():
            for current, dirs, files in os.walk(full, topdown=False):
                base = pathlib.Path(current).relative_to(old).as_posix()
                for name in sorted(files):
                    child = "%s/%s" % (base, name) if base != "." else name
                    cmds.append("rm %s" % _quote(target(child)))
                for name in sorted(dirs):
                    child = "%s/%s" % (base, name) if base != "." else name
                    if child not in emitted_rmdirs:
                        cmds.append("rmdir %s" % _quote(target(child)))
                        emitted_rmdirs.add(child)
            if rel not in emitted_rmdirs:
                cmds.append("rmdir %s" % _quote(target(rel)))
                emitted_rmdirs.add(rel)
        elif full.is_file():
            cmds.append("rm %s" % _quote(target(rel)))

    entries = payload_entries(src, args.embed_key)
    replace = list(entries)
    # A distribution image must not carry a private key, even if a previous
    # personal injection left one behind.
    if int(args.embed_key) == 0 and (old / CLOUD_KEY).exists():
        replace.append(CLOUD_KEY)
    for extra in (MARKER, "data/config.json"):
        if (old / extra).exists():
            replace.append(extra)

    for rel in dict.fromkeys(replace):
        drop(rel)
    for tool in SYSTEM_TOOLS:
        external = "/usr/local/bin/%s" % tool
        if (oldbin / tool).exists():
            cmds.append("rm %s" % _quote(external))

    dirs = []
    files = []

    def walk(rel, source_path=None):
        full = source_path or src / rel
        if full.is_dir():
            dirs.append(rel)
            for name in sorted(os.listdir(full)):
                child = "%s/%s" % (rel, name)
                walk(child)
        elif full.is_file():
            for parent in _parents(rel):
                if parent not in dirs:
                    dirs.append(parent)
            files.append((rel, full))

    for entry in entries:
        walk(entry)
    walk(MARKER, work / "ui-digest.txt")
    walk("data/config.json", work / "config.json")
    dirs.append("/usr/local/bin")
    for data_dir in DATA_DIRS:
        dirs.append("data/%s" % data_dir)
    for tool, source_rel in SYSTEM_TOOLS.items():
        files.append(("/usr/local/bin/%s" % tool, src / source_rel))

    dirs.sort(key=lambda rel: (rel.count("/"), rel))
    for rel in dirs:
        if rel in emitted_rmdirs or not exists_in_old(rel):
            cmds.append("mkdir %s" % _quote(target(rel)))
        cmds.append("sif %s mode 040755" % _quote(target(rel)))
        cmds.append("sif %s uid 0" % _quote(target(rel)))
        cmds.append("sif %s gid 0" % _quote(target(rel)))

    for rel, full in files:
        cmds.append("write %s %s" % (_quote(str(full)), _quote(target(rel))))
        if rel.endswith((".key", "id_ed25519")):
            mode = "0100600"
        elif is_executable(rel):
            mode = "0100755"
        else:
            mode = "0100644"
        cmds.append("sif %s mode %s" % (_quote(target(rel)), mode))
        cmds.append("sif %s uid 0" % _quote(target(rel)))
        cmds.append("sif %s gid 0" % _quote(target(rel)))

    _atomic_write(work / "debugfs.cmds", "\n".join(cmds) + "\n")
    print("%d diretorios, %d arquivos" % (len(dirs), len(files)))


def _parents(rel):
    parent = pathlib.PurePosixPath(rel).parent.as_posix()
    while parent and parent != ".":
        yield parent
        parent = pathlib.PurePosixPath(parent).parent.as_posix()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("digest")
    p.add_argument("--src", required=True)
    p.add_argument("--embed-key", default="0")
    p.add_argument("--verbose", action="store_true")
    p.set_defaults(func=cmd_digest)

    p = sub.add_parser("merge-config")
    p.add_argument("--factory", required=True)
    p.add_argument("--existing", default="")
    p.add_argument("--output", required=True)
    p.set_defaults(func=cmd_merge_config)

    p = sub.add_parser("debugfs-script")
    p.add_argument("--src", required=True)
    p.add_argument("--work", required=True)
    p.add_argument("--oldbin", default="")
    p.add_argument("--embed-key", default="0")
    p.set_defaults(func=cmd_debugfs_script)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()

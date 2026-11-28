"""Shared filesystem and input-validation helpers.

Every function here is defensive on purpose: the ArchyOS shell runs as root and
consumes data from the hosted Store and from the user, so paths, archives and
JSON writes must never trust their input.
"""

from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import tarfile
import tempfile

APP_ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{1,40}$")
PACKAGE_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._+@-]*$")
SIMPLE_NAME_RE = re.compile(r"^[^/\\\x00]{1,120}$")
FILENAME_RE = re.compile(r"^[^/\\\x00][^/\\\x00]{0,119}$")


class UnsafeInput(ValueError):
    """Raised when a path, identifier or archive entry is not allowed."""


def valid_app_id(value: object) -> bool:
    return isinstance(value, str) and bool(APP_ID_RE.fullmatch(value))


def require_app_id(value: object) -> str:
    if not valid_app_id(value):
        raise UnsafeInput(f"invalid app id: {value!r}")
    return value


def valid_filename(value: object) -> bool:
    """Single path component, no separators, traversal or NUL bytes."""
    text = str(value)
    return (
        isinstance(value, str)
        and bool(FILENAME_RE.fullmatch(text))
        and text not in (".", "..")
        and text.strip() == text
    )


def require_filename(value: object) -> str:
    if not valid_filename(value):
        raise UnsafeInput(f"invalid file name: {value!r}")
    return value


def valid_package(value: object) -> bool:
    return (
        isinstance(value, str)
        and bool(PACKAGE_RE.fullmatch(value))
        and not value.startswith("-")
    )


def require_package(value: object) -> str:
    if not valid_package(value):
        raise UnsafeInput(f"invalid package name: {value!r}")
    return value


def safe_path(root: os.PathLike[str] | str, *parts: object, allow_root: bool = False) -> pathlib.Path:
    """Resolve *parts under root, rejecting absolute/traversal components."""
    base = pathlib.Path(root).resolve()
    candidate = base
    for part in parts:
        text = str(part)
        if not text or text in (".", "..") or "/" in text or "\\" in text or "\x00" in text:
            raise UnsafeInput(f"unsafe path component: {part!r}")
        candidate = candidate / text
    resolved = candidate.resolve()
    if allow_root and resolved == base:
        return resolved
    if resolved == base or base not in resolved.parents:
        raise UnsafeInput(f"path escapes root: {candidate!r}")
    return resolved


def safe_subpath(root: os.PathLike[str] | str, relative: os.PathLike[str] | str) -> pathlib.Path:
    """Resolve a relative path that may contain subdirectories, inside root."""
    base = pathlib.Path(root).resolve()
    raw = str(relative)
    if not raw or raw.startswith(("/", "\\")) or "\x00" in raw:
        raise UnsafeInput(f"unsafe relative path: {relative!r}")
    candidate = (base / raw).resolve()
    if candidate == base or base not in candidate.parents:
        raise UnsafeInput(f"path escapes root: {relative!r}")
    return candidate


def atomic_write_bytes(path: os.PathLike[str] | str, data: bytes, mode: int = 0o600) -> None:
    target = pathlib.Path(path)
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=f".{target.name}.", dir=str(target.parent))
    try:
        os.fchmod(fd, mode)
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, target)
        try:
            directory_fd = os.open(str(target.parent), os.O_RDONLY)
        except OSError:
            return  # Windows does not allow opening directories this way.
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def atomic_write_text(path: os.PathLike[str] | str, text: str, mode: int = 0o600) -> None:
    atomic_write_bytes(path, text.encode("utf-8"), mode)


def atomic_write_json(path: os.PathLike[str] | str, value: object, mode: int = 0o600) -> None:
    atomic_write_text(path, json.dumps(value, ensure_ascii=False, indent=2) + "\n", mode)


def read_json(path: os.PathLike[str] | str, default: object = None) -> tuple[object, bool]:
    """Return (value, ok). Never raises on missing/corrupt JSON."""
    try:
        value = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
        return value, True
    except (OSError, UnicodeError, ValueError):
        return default, False


def safe_extract_tar(
    archive: os.PathLike[str] | str,
    destination: os.PathLike[str] | str,
    *,
    max_bytes: int = 64 * 1024 * 1024,
    max_members: int = 2000,
    allowed_prefix: str | None = None,
) -> None:
    """Extract only regular files/directories, without links/devices or traversal.

    When *allowed_prefix* is given every entry must live below that top-level
    directory (used by Store packages to keep one app per archive).
    """
    root = pathlib.Path(destination).resolve()
    root.mkdir(parents=True, exist_ok=True)
    total = 0

    if allowed_prefix is not None:
        if not valid_filename(allowed_prefix):
            raise UnsafeInput(f"invalid archive prefix: {allowed_prefix!r}")

    with tarfile.open(archive, "r:*") as tar:
        members = tar.getmembers()
        if not members or len(members) > max_members:
            raise UnsafeInput(f"archive has {len(members)} members")

        for member in members:
            name = member.name
            if not name or name.startswith(("/", "\\")) or "\x00" in name:
                raise UnsafeInput(f"unsafe archive entry: {name!r}")
            parts = pathlib.PurePosixPath(name).parts
            if ".." in parts or "." in parts:
                raise UnsafeInput(f"unsafe archive entry: {name!r}")
            if member.issym() or member.islnk() or member.isdev() or member.isfifo():
                raise UnsafeInput(f"archive entry is not a regular file: {name!r}")
            if allowed_prefix is not None and (not parts or parts[0] != allowed_prefix):
                raise UnsafeInput(f"archive entry outside {allowed_prefix!r}: {name!r}")
            if member.size < 0 or member.size > max_bytes:
                raise UnsafeInput(f"archive entry too large: {name!r}")
            target = safe_subpath(root, name)
            if member.isfile():
                total += member.size
                if total > max_bytes:
                    raise UnsafeInput("archive exceeds size limit")
                mode = 0o755 if member.mode & 0o111 else 0o644
                member.mode = mode

        try:
            tar.extractall(root, members=members, filter="data")
            return
        except TypeError:
            pass

        for member in members:
            target = safe_subpath(root, member.name)
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
                os.chmod(target, 0o755)
                continue
            if not member.isfile():
                raise UnsafeInput(f"unsupported archive entry: {member.name!r}")
            target.parent.mkdir(parents=True, exist_ok=True)
            source = tar.extractfile(member)
            if source is None:
                raise UnsafeInput(f"cannot read archive entry: {member.name!r}")
            remaining = member.size
            with source, target.open("wb") as output:
                while remaining > 0:
                    block = source.read(min(1024 * 1024, remaining))
                    if not block:
                        break
                    output.write(block)
                    remaining -= len(block)
                output.flush()
                os.fsync(output.fileno())
            if remaining:
                raise UnsafeInput(f"truncated archive entry: {member.name!r}")
            os.chmod(target, member.mode)

#!/usr/bin/env python3
"""Check boot files inside an ArchyOS image (plain .img or .img.xz).

Only the first ARCHYOS_BOOT_WINDOW_MB (default 128) of the file are read, which
is enough for the 256 MiB FAT32 boot partition and its small kernel/dtb files.
"""

import lzma
import os
import pathlib
import sys

REQUIRED = ("config.txt", "cmdline.txt", "kernel8.img")
OVERLAY_CANDIDATES = ("overlays/tft35a.dtbo", "overlays/piscreen.dtbo")
WINDOW_BYTES = int(os.environ.get("ARCHYOS_BOOT_WINDOW_MB", "256")) * 1024 * 1024 + 2 * 1024 * 1024


def u16(data, offset):
    return int.from_bytes(data[offset:offset + 2], "little")


def u32(data, offset):
    return int.from_bytes(data[offset:offset + 4], "little")


class Head:
    def __init__(self, path):
        opener = lzma.open if str(path).endswith(".xz") else open
        with opener(path, "rb") as fh:
            self.data = fh.read(WINDOW_BYTES)

    def read(self, offset, size):
        chunk = self.data[offset:offset + size]
        if len(chunk) != size:
            raise ValueError("arquivo termina antes do offset %d" % offset)
        return chunk


class FAT32:
    def __init__(self, head, base):
        self.head = head
        self.base = base
        bpb = head.read(base, 512)
        self.bps = u16(bpb, 11)
        self.spc = bpb[13]
        self.reserved = u16(bpb, 14)
        self.fats = bpb[16]
        self.fat_size = u32(bpb, 36)
        self.root = u32(bpb, 44)
        if self.bps not in (512, 1024, 2048, 4096) or not self.spc or not self.fat_size:
            raise ValueError("BPB FAT32 invalido")
        self.visited = set()

    def cluster_offset(self, cluster):
        sectors = self.reserved + self.fats * self.fat_size + (cluster - 2) * self.spc
        return self.base + sectors * self.bps

    def chain(self, cluster):
        out = []
        seen = set()
        while 2 <= cluster < 0x0FFFFFF8 and cluster not in seen:
            seen.add(cluster)
            out.append(cluster)
            if len(out) > 4096:
                break
            fat = self.head.read(self.base + self.reserved * self.bps + cluster * 4, 4)
            cluster = u32(fat, 0) & 0x0FFFFFFF
        return out

    def read_dir(self, cluster):
        data = b"".join(self.head.read(self.cluster_offset(c), self.spc * self.bps)
                        for c in self.chain(cluster))
        entries = []
        lfn = []
        for offset in range(0, len(data) - 31, 32):
            entry = data[offset:offset + 32]
            first = entry[0]
            if first == 0:
                break
            if first == 0xE5:
                lfn = []
                continue
            attr = entry[11]
            if attr == 0x0F:
                piece = b"".join([entry[1:11], entry[14:26], entry[28:32]])
                lfn.append(piece.decode("utf-16-le", errors="replace"))
                continue
            if lfn:
                name = "".join(reversed(lfn)).split("\x00", 1)[0].replace("\uffff", "")
            else:
                name = entry[:11].decode("latin-1").strip()
            name = name.strip()
            lfn = []
            if name in (".", "..") or not name:
                continue
            child = u16(entry, 26) | (u16(entry, 20) << 16)
            entries.append((name, child, bool(attr & 0x10)))
        return entries

    def walk(self, cluster, prefix=""):
        key = "%s:%d" % (prefix, cluster)
        if key in self.visited:
            return []
        self.visited.add(key)
        found = []
        for name, child, is_dir in self.read_dir(cluster):
            rel = prefix + name
            found.append((rel.lower(), is_dir, child))
            if is_dir and child >= 2:
                found.extend(self.walk(child, rel + "/"))
        return found


def check(path):
    head = Head(path)
    mbr = head.read(0, 512)
    entries = [mbr[446 + 16 * i: 446 + 16 * (i + 1)] for i in range(4)]
    boot = next((e for e in entries if e[4] in (0x0B, 0x0C) and e[4] != 0), None)
    if boot is None:
        raise ValueError("particao BOOT FAT32 nao encontrada na tabela de particoes")
    base = int.from_bytes(boot[8:12], "little") * 512
    fat = FAT32(head, base)
    files = {rel for rel, is_dir, _ in fat.walk(fat.root) if not is_dir}
    missing = [name for name in REQUIRED if name not in files]
    if not any(name.endswith(".dtb") for name in files):
        missing.append("*.dtb")
    if not any(name in files for name in OVERLAY_CANDIDATES):
        missing.append("overlays/tft35a.dtbo ou overlays/piscreen.dtbo")
    if missing:
        raise ValueError("arquivos de boot ausentes: %s" % ", ".join(missing))
    print("boot OK: %d entradas, %s, dtb e overlay presentes" % (
        len(files), ", ".join(REQUIRED)
    ))


def main():
    if len(sys.argv) != 2:
        raise SystemExit("uso: check_boot.py CAMINHO_DO_IMG[_XZ]")
    path = pathlib.Path(sys.argv[1])
    if not path.is_file():
        raise SystemExit("imagem nao encontrada: %s" % path)
    try:
        check(path)
    except (OSError, ValueError) as exc:
        raise SystemExit("boot check falhou: %s" % exc) from exc


if __name__ == "__main__":
    main()

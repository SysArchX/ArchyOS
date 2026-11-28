#!/usr/bin/env bash
# Executar SOMENTE depois de o novo build ser validado (BOOT_OK + hash conferido).
set -euo pipefail
cd /home/lazaro/ArchyOS

# Raw de 8 GB e cache de build: o .xz validado é a fonte de verdade.
rm -f ArchyOS.img
rm -rf build _src .inject_work

# Backups internos antigos deixados pelo inject anterior.
rm -rf .inject_work/old

echo FINAL_VPS_CLEANUP_DONE
du -sh /home/lazaro/ArchyOS /home/lazaro/archy-store-server /home/lazaro/ArchyCloudBackup

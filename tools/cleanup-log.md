# Limpeza segura

Arquivos removidos intencionalmente. Nenhum arquivo de usuário preservado foi tocado:
`0.fat`, `Image`, `bcm2710-rpi-3-b-plus.dtb`, `ArchyOS-ios18.img.xz`, `.sha256`, código-fonte e pacotes da Store.

## Host (Windows)

- `1.img`
- `ArchyOS_teste.img`
- `ArchyOS.img.xz`
- `ArchyOS-ios18.img`
- diretórios `__pycache__` e arquivos `*.pyc`

## VPS (Oracle)

- `ArchyOS/ArchyOS.img.xz` (imagem antiga redundante)
- `ArchyOS/.inspect_boot`, `.verify_boot`, `.verify_boot2`
- scripts temporários de verificação/download: `inspect_boot.sh`, `inspect_part.py`,
  `ranged_store_server.py`, `read_fat_file.py`, `verify_boot.sh`,
  `verify_final_image.sh`, `wait_inject.sh`, `check_hosting.py`,
  `patch_inject.py`, `remote_check*.py`, `test_cloud.py`,
  `verify_restore.py`, `vps_meta.py`, `vps_net_meta.py`
- logs/tars de deploy antigos: `ranged-store.log`, `store.sha256`,
  `archyos-*.tar.gz`, `build-archyos.log`

Preservados na VPS: `ArchyOS.img` (até o novo build), `ArchyOS-ios18.img.xz`,
`.sha256`, `_src`, `build/`, `data/`, `store/`, `ArchyCloudBackup`, `.ssh` e o
serviço da Store.

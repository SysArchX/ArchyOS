# ArchyOS

**Version: 1.0.0** (factory defaults live in `packaging/release-config.json`).

Touch-first desktop shell for a Raspberry Pi 3B+ driving a 3.5 inch SPI screen at 320x480, written with PySide6 and a hand-built QML interface.

## What it is

ArchyOS replaces a conventional desktop session with a phone-style shell: a home screen with app icons and a dock, a lock screen with PIN or password, control and notification centers pulled from the two top corners, and a bottom home indicator that returns to the home screen or opens the app switcher. Every app is a QML page bound to the bridge in `backend/`, which talks to NetworkManager, PipeWire, systemd and the sysfs thermal sensors.

## Features

- iOS 18 dark home screen with a paged icon grid, a single clock widget and a frosted dock
- Lock screen with a large clock, numeric PIN keypad and password fallback
- Split top-edge gestures: Control Center on the right half, Notification Center on the left half
- Control Center with Wi-Fi, Bluetooth, hotspot, SSH and web sharing toggles, vertical brightness and volume sliders, and power actions
- Notification Center backed by real system events: USB mounts, HTTP share state, SSH state and temperature alerts
- Home indicator: tap to go home, swipe up and hold for the app switcher, swipe a card up to quit the app
- Apps: Files, Terminal, Notes, Monitor, Wi-Fi, Energia and Ajustes, all in the same dark list style with a blue back button
- Hosted Store with 70 downloadable apps, served from the VPS
- QML keyboard with a prediction strip, drawn entirely in QML so it works without an input method
- Pre-rendered squircle app icons in `icons/generated/`, produced from local artwork and Lucide vectors

### Store catalog

The hosted catalog has exactly **70 apps**. Deduplication is enforced: `feeds`
(duplicate of `rss`) and `podcast-player` (duplicate of `podcasts`) were removed,
and their historical `.tar.gz` packages are deleted when the catalog is rebuilt.
The seven new v2 entries are `mail`, `browser`, `stopwatch`, `hashgen`,
`taxcalc`, `pacman` and `torrent`. Rich apps render through
`packaging/store_templates/rich.qml`; the mode templates remain as a fallback.

## Requirements

- Raspberry Pi 3B+ with the ILI9486 panel and XPT2046 touch controller, or any machine for development
- Python 3.11 or newer
- PySide6 6.6 or newer
- NetworkManager for the Wi-Fi app, PipeWire or ALSA for volume, systemd for power actions

On Arch Linux ARM:

```
sudo pacman -S python python-pyside6 networkmanager pipewire
```

## Run

```
python main.py
```

Verify that the QML tree loads and grab a screenshot from the command line:

```
python main.py --selftest
QT_QPA_PLATFORM=offscreen python main.py --selftest
python main.py --shot shots/home.png
python main.py --skip-onboarding --open settings --section cloud
ARCHYOS_SHOT_SIZE=320x480 python main.py --selftest --shot shots/Home.png
```

`--skip-onboarding` keeps the wizard from blocking automation: it sets
`ARCHYOS_SKIP_ONBOARDING=1` and marks `onboardingComplete` in memory only, so
the user's `data/config.json` is not changed. `--selftest` and `--shot` already
imply it. `bash scripts/golden-shots.sh` regenerates the five 320x480 golden
images (Home, Store, Settings, Cloud, Files) in `shots/`.

A barra inferior volta à Home com um toque ou swipe curto para cima; pressão
longa abre o seletor de apps. Quando o fullscreen por app está habilitado,
**duplo toque no topo** volta à Home sem encerrar o app. A borda esquerda
superior abre notificações e a direita abre o Centro de Controle.

### Caneta do painel resistivo

As telas TFT 3.5" usam painel **resistivo XPT2046**. A caneta é **passiva**, sem
botão: canetas com botão são capacitivas e não funcionam nesse painel. Gestos
com a caneta passiva:

| Gesto | Ação |
| --- | --- |
| Toque duplo | Voltar (ou Home quando o app está em fullscreen). |
| Toque longo | Menu de contexto. |
| Arrastar | Desenhar ou selecionar, conforme o app. |
| Swipe da borda esquerda | Voltar. |

Um botão externo via GPIO é **opcional e desligado por padrão**. Configure
`penButtonGpio` em `packaging/release-config.json` com o número do pino quando
o hardware tiver um botão físico ligado à GPIO; `null` mantém o comportamento
padrão de caneta passiva.

## Build the image

The image builder needs an aarch64 Arch Linux host and root, because it partitions the image and runs pacman inside a chroot. The base image is pinned by URL **and** SHA-256; there is no silent `latest` download.

```
BASE_IMAGE_URL='https://os.archlinuxarm.org/os/ArchLinuxARM-rpi-aarch64-<pinned>.tar.gz' \
BASE_IMAGE_SHA256='<64 hex digits>' \
sudo bash build_archyos.sh --size 8G
```

Only `main.py`, `Main.qml`, `apps/`, `ui/`, `backend/`, `icons/`, `packaging/`, `store/`, `README.md` and optional `requirements*.txt` are copied into `/opt/archyos`. Code outside that whitelist fails the build; `*.img`, `*.img.xz`, `Image`, `*.dtb`, `0.fat`, `build/`, `.git`, `__pycache__` and `*.pyc` are always excluded. This is what prevents the ~24 GB of local images from being copied into the rootfs. New QML pages for Spotlight, widgets and future apps are picked up automatically because whole `apps/` and `ui/` trees are whitelisted; no extra build entry is needed.

The builder writes `/etc/archyos-release` inside the image, runs a final `e2fsck -fn`, and produces three files next to the output image:

```
ArchyOS.img.xz
ArchyOS.img.xz.sha256
ArchyOS.img.xz.manifest.json
ArchyOS.img.xz.update.json
```

The manifest records version, UTC timestamp, git SHA, image SHA-256, catalog SHA-256, factory-config SHA-256 and the pinned base image URL/SHA-256. The `.update.json` file is the A/B updater release manifest (`version`, `released`, `sha256`, `size`, `url`, `changelog`); set `ARCHYOS_UPDATE_URL` to the real HTTPS URL and `ARCHYOS_CHANGELOG` before publishing, otherwise the URL is a `update.example.com` placeholder.

The image installs `/usr/local/bin/archyos-safe-mode`,
`archyos-system-update`, `archyos-calibrate-touch`, `archyos-set-brightness`
and `archyos-hardware-selftest`. Calibration packages (`xinput-calibrator`,
`tslib`, `xorg-xinput`) are installed when the mirror provides them; results
are stored in `data/calibration/`. The udev rule
`99-archyos-backlight.rules` gives the `video` group write access to
`/sys/class/backlight/*/brightness`, used by `archyos-set-brightness`.
Runtime directories such as `data/trash`, `data/notes/history`,
`data/calibration`, `data/vault/recovery` and `data/automations` are created
without clearing existing user data.

Flash it with:

```
xz -dc ArchyOS.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

## Update an existing image (inject)

`inject_ui.sh` copies the current interface into `/opt/archyos` of a built image and recompresses it, without rebuilding the rootfs. It is idempotent: an unchanged payload is skipped. Backups of `/opt/archyos` are written to `backups/` **outside** the image, config writes and the final publication are atomic (`temp` + `rename`), and the output is checked with `xz -t`, `sha256sum -c` and `main.py --selftest` before being published.

```
bash inject_ui.sh          # unprivileged, edits the ext4 partition through debugfs
sudo bash inject_ui.sh     # loop device plus mount
```

`data/config.json` inside the image is **never replaced**. `packaging/release-config.json` is the versioned factory base: missing keys are merged in, while every existing user value (theme, wallpaper, PIN, pinned apps, cloud settings, custom keys) is preserved. The same pass installs the five `/usr/local/bin/archyos-*` utilities and any missing runtime directories in both the mount and debugfs paths.

The cloud SSH key is not distributed by default:

```
bash inject_ui.sh                          # default: no key embedded
ARCHYOS_EMBED_CLOUD_KEY=1 bash inject_ui.sh # personal use only: embeds data/cloud/id_ed25519
```

With `ARCHYOS_EMBED_CLOUD_KEY=1`, make sure `data/cloud/id_ed25519` exists and has mode `0600`. To rotate the key, replace that file, re-run the injection with the flag `1` and re-deploy the image. Never publish an image built with the flag enabled. If PySide6 is not installed on the injection host, set `ARCHYOS_SKIP_SELFTEST=1` explicitly; the image is then published without the selftest guarantee.

Both paths keep `root:root` ownership and write `ArchyOS-<version>.img.xz` next to the source image; the current release file is `ArchyOS-1.1.0.img.xz` (the iOS 18 look is the interface style, not part of the file name). **The current image already validated with BOOT_OK remains valid until the newly built image passes `scripts/check-release.sh` and is deployed** — there is no need to reflash or roll back devices before that.

## Store and VPS

`store/server.py` serves only `/catalog.json`, `/catalog.json.sha256`, `/packages/<id>.tar.gz`, `/updates/ui/ui-update.json` and `/updates/ui/ui-update-<version>.tar.gz`; it disables directory listing, never sends CORS `*` and uses exact origins from `ARCHY_STORE_CORS_ORIGIN`. `store/build_packages.py` produces deterministic archives (`SOURCE_DATE_EPOCH`), emits manifest v2 fields (`manifestVersion`, `version`, `permissions`, `dependencies`, `changelog`, `minOsVersion`, `capabilities`) in both the catalog and each package's `manifest.json`, validates `manifest.id`, skips unchanged packages and writes `store/catalog.json.sha256`. `packaging/deploy-store.sh` rechecks the catalog hash and every package hash/size before swapping `current`.

```
SOURCE_DATE_EPOCH="$(git log -1 --format=%ct)" python store/build_packages.py
python -m store.build_packages               # also supported
(cd store && sha256sum -c catalog.json.sha256)
bash scripts/build-ui-update.sh               # deterministic ArchyOS UI patch (~200 KB)
bash packaging/deploy-ui-update.sh            # Store + ArchyOS UI, atomic symlink + health check
bash packaging/deploy-store.sh               # staging + atomic symlink + health check
bash packaging/deploy-image.sh               # same flow for ArchyOS.img.xz
bash scripts/check-release.sh                # full release validation
ARCHYOS_UPDATE_MANIFEST="$PWD/ArchyOS.img.xz.update.json" bash scripts/check-release.sh
bash scripts/golden-shots.sh                 # 320x480 screenshots in shots/
bash scripts/release-notes.sh --output RELEASE_NOTES.md
```

Exact VPS commands, firewall, `systemd --user`, health checks and rollback are in [`packaging/VPS.md`](packaging/VPS.md).

### Store environment variables

| Variable | Meaning | Default |
| --- | --- | --- |
| `ARCHY_STORE_BIND` | bind address | `0.0.0.0` |
| `ARCHY_STORE_PORT` | port | `8090` |
| `ARCHY_STORE_ROOT` | web root | `store/www` locally, `~/archy-store-server/current` in the unit |
| `ARCHY_STORE_CORS_ORIGIN` | exact comma-separated origins | empty (CORS disabled) |
| `ARCHY_STORE_LOG` | rotating log file (1 MiB × 3) | `store/server.log` locally |
| `ARCHY_STORE_DEPLOY_ROOT` | release root for deploy scripts | `~/archy-store-server` |
| `ARCHYOS_KEEP_RELEASES` | retained releases | `3` |

### Inject environment variables

| Variable | Meaning | Default |
| --- | --- | --- |
| `IMG` / `XZ_SRC` / `OUT` | source image, compressed source, output | `ArchyOS.img` / `ArchyOS.img.xz` / `ArchyOS-1.1.0.img.xz` |
| `SRC` | source tree to inject | repository root |
| `WORK` / `BACKUP_DIR` | staging and external backup directories | `.inject_work/` / `backups/` |
| `KEEP_WORK` | keep extracted ext4 partition | `0` |
| `ARCHYOS_EMBED_CLOUD_KEY` | embed the private cloud key | `0` |
| `ARCHYOS_SKIP_SELFTEST` | skip the QML selftest | `0` |

## Feature flags, Safe Mode e atualizador

`packaging/release-config.json` defines `enableCloud`, `enableStoreUpdates`,
`enableUiUpdates`, `enableWidgets`, `enableSafeMode`, `enableOnboarding`,
`enableEcoMode`, `enableExternalApps` and `enableTelemetry` (defaults: essentials
on, external apps and telemetry off), plus `uiUpdateVersion` (installed in the
factory image), `uiUpdateReleaseVersion` (version built by
`scripts/build-ui-update.sh`), `uiUpdateManifestUrl`, `onboardingVersion`,
`timezone`, `deviceName` and `cloudEnabled`. The wizard writes `onboardingComplete` to the user config via
`sys.completeOnboarding(json)`; automation uses `--skip-onboarding`.

Enter Safe Mode with `archyos-safe-mode enable` (creates `/boot/archyos-safe`
and reboots), leave it with `archyos-safe-mode disable`; `status` does not
reboot. `sys.rebootSafeMode()` toggles the marker.

For A/B updates:

```
archyos-system-update status
archyos-system-update prepare /etc/archyos-release-manifest.example.json
archyos-system-update commit
archyos-system-update rollback
```

`prepare` requires HTTPS, a 64-hex SHA-256 and a positive size; it downloads
with `curl`, verifies the hash and writes the inactive slot. `commit` swaps
`current`/`previous` and rewrites `/etc/archyos-release`; `rollback` restores
the previous slot. State is published at
`/var/lib/archyos/update/state.json` for `sys.updateState`/`sys.updateInfo`.
The full QML → backend → VPS contract and capability table are in
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

### ArchyOS UI, ArchyOS System e ArchyOS Update

Os canais têm nomes próprios e não são genéricos:

| Nome | Conteúdo | Tamanho | Aplicação |
| --- | --- | --- | --- |
| **ArchyOS UI** | `Main.qml`, `apps/`, `ui/`, `backend/`, `store/` e `packaging/release-config.json` | poucos MB (~200 KB na release atual) | troca de slots A/B própria, sem reboot |
| **ArchyOS System** | imagem completa `.img.xz` (kernel/rootfs) | ~1,6 GB | A/B com reboot |

**ArchyOS Update** é o único painel de atualização na tela de ajustes: ele
verifica os dois canais e baixa o que estiver disponível, começando pelo
ArchyOS UI. Não há mais cards separados por canal. Nada é aplicado
automaticamente — download e aplicação têm confirmações separadas, e o botão
**Desfazer** reverte os canais aplicados.

O contrato QML é `sys.checkSystemUpdate()`, `sys.uiUpdateState`,
`sys.uiUpdateInfo`, `sys.uiUpdateAvailable`, `sys.uiUpdateSlots`,
`sys.uiUpdateError`, `sys.checkUiUpdate()`, `sys.prepareUiUpdate(manifestJson)`,
`sys.applyUiUpdate()` e `sys.rollbackUiUpdate()`. O estado fica em
`data/ui-update/state.json`; no Linux o helper
`/usr/local/bin/archyos-ui-update` troca `current`/`previous` por symlink
atômico em `/var/lib/archyos/ui-update/`. Nenhum arquivo de `data/notes`,
cofre, lixeira ou `data/config.json` entra no bundle.

| Variable | Meaning | Default |
| --- | --- | --- |
| `ARCHYOS_UPDATE_URL` | HTTPS URL in the generated update manifest | `https://update.example.com/<image>` |
| `ARCHYOS_CHANGELOG` | changelog in the generated update manifest | generic message |
| `ARCHYOS_SHOT_SIZE` | screenshot size used by `--shot` | `320x480` |

## Verify a release

```
sha256sum -c ArchyOS.img.xz.sha256
python scripts/check_boot.py ArchyOS.img.xz
bash scripts/check-release.sh
```

`check-release.sh` checks the manifest against the catalog and factory config, manifest v2 fields, the 70 packages and their hashes/byte counts, the catalog `.sha256`, the image `.sha256`, `xz -t`, and the presence of `config.txt`, `cmdline.txt`, `kernel8.img`, a `*.dtb` and an overlay in the boot partition. Set `ARCHYOS_EXPECTED_PACKAGES` to override the expected count (default `70`). When `ARCHYOS_UPDATE_MANIFEST` is set, it also validates the A/B update manifest against the final image.

## Rollback

Each deploy keeps `current` and `previous` symlinks and up to three releases:

```
ROOT=~/archy-store-server
TARGET="$(readlink -f "$ROOT/previous")"
ln -sfn "$TARGET" "$ROOT/current.tmp-rollback"
mv -Tf "$ROOT/current.tmp-rollback" "$ROOT/current"
systemctl --user restart archy-store.service
curl -fsS http://127.0.0.1:8090/catalog.json >/dev/null && echo rollback OK
```

## Layout

```
apps/        one QML page per app, plus a manifest.json per app folder
ui/          shared components: AppIcon, IOSPage, IOSGroup, ControlCenter, Keyboard, LockScreen
backend/     bridge, network, audio, files, notes, monitor and config helpers
icons/       source artwork and the generated squircle PNGs
packaging/   image build scripts, systemd units, release config and VPS runbook
store/       catalog, reproducible packages and the hardened HTTP server
scripts/     release validation, injection helpers, golden shots and release notes
docs/        architecture, QML↔backend↔VPS contract and capability tables
data/        runtime state, created on first launch
```

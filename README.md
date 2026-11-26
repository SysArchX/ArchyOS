# ArchyOS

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
- QML keyboard with a prediction strip, drawn entirely in QML so it works without an input method
- Pre-rendered squircle app icons in `icons/generated/`, produced from local artwork and Lucide vectors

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
python main.py --shot shots/home.png
```

## Build the image

The image builder needs an aarch64 Arch Linux host and root, because it partitions the image and runs pacman inside a chroot:

```
sudo bash build_archyos.sh --size 8G
```

The result is `ArchyOS.img.xz`, ready to flash:

```
xz -dc ArchyOS.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

## Update an existing image

`inject_ui.sh` copies the current interface into `/opt/archyos` of a built image and recompresses it, without rebuilding the rootfs:

```
bash inject_ui.sh          # unprivileged, edits the ext4 partition through debugfs
sudo bash inject_ui.sh     # loop device plus mount
```

Both paths keep `root:root` ownership, back up the previous `/opt/archyos` and write `ArchyOS-ios18.img.xz` next to the source image.

## Layout

```
apps/        one QML page per app, plus a manifest.json per app folder
ui/          shared components: AppIcon, IOSPage, IOSGroup, ControlCenter, Keyboard, LockScreen
backend/     bridge, network, audio, files, notes, monitor and config helpers
icons/       source artwork and the generated squircle PNGs
packaging/   image build scripts, systemd units and icon generation
data/        runtime state, created on first launch
```

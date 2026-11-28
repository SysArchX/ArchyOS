#!/bin/sh
# Read or set the touchscreen backlight.
#
# Installed as /usr/local/bin/archyos-set-brightness.
#
# Usage:
#   archyos-set-brightness                 # print brightness/max/percent
#   archyos-set-brightness 80              # set 80 percent
#   archyos-set-brightness 128 raw         # set raw sysfs value
#   ARCHY_BACKLIGHT=/sys/class/backlight/fb0_bl archyos-set-brightness 60
#
# The udev rule 99-archyos-backlight.rules gives the video group write access
# to /sys/class/backlight/*/brightness; no chmod is needed at runtime.

set -eu

BACKLIGHT="${ARCHY_BACKLIGHT:-}"
BACKLIGHT_DIR=""

die() {
    printf 'archyos-set-brightness: %s\n' "$*" >&2
    exit 1
}

for binary in /usr/bin/cat /usr/bin/printf /usr/bin/find /usr/bin/head; do
    [ -x "$binary" ] || die "comando ausente: $binary"
done

find_backlight() {
    if [ -n "$BACKLIGHT" ]; then
        if [ -f "$BACKLIGHT/brightness" ] && [ -f "$BACKLIGHT/max_brightness" ]; then
            BACKLIGHT_DIR="$BACKLIGHT"
            return 0
        fi
        die "BACKLIGHT invalido: $BACKLIGHT"
    fi
    for candidate in /sys/class/backlight/*; do
        if [ -f "$candidate/brightness" ] && [ -f "$candidate/max_brightness" ]; then
            BACKLIGHT_DIR="$candidate"
            return 0
        fi
    done
    die "nenhum backlight encontrado em /sys/class/backlight"
}

read_value() {
    VALUE=""
    IFS= read -r VALUE < "$1" || true
    case "$VALUE" in
        ''|*[!0-9]*) die "valor numerico invalido em $1: $VALUE" ;;
    esac
    printf '%s' "$VALUE"
}

find_backlight
brightness_file="$BACKLIGHT_DIR/brightness"
max_file="$BACKLIGHT_DIR/max_brightness"

if [ "$#" -eq 0 ]; then
    current="$(read_value "$brightness_file")"
    maximum="$(read_value "$max_file")"
    if [ "$maximum" -gt 0 ]; then
        percent=$(( current * 100 / maximum ))
    else
        percent=0
    fi
    printf 'backlight=%s\nbrightness=%s\nmax_brightness=%s\npercent=%s\n' \
        "$BACKLIGHT_DIR" "$current" "$maximum" "$percent"
    exit 0
fi

requested="${1:-}"
[ "$#" -eq 2 ] && [ "$2" = "raw" ] || [ "$#" -eq 1 ] \
    || die "uso: archyos-set-brightness <1-100|raw> [raw]"
case "$requested" in
    ''|*[!0-9]*) die "valor deve ser inteiro" ;;
esac

maximum="$(read_value "$max_file")"
[ "$maximum" -gt 0 ] || die "max_brightness invalido: $maximum"
if [ "$#" -eq 2 ]; then
    target="$requested"
else
    [ "$requested" -ge 1 ] && [ "$requested" -le 100 ] \
        || die "percentual deve estar entre 1 e 100"
    target=$(( requested * maximum / 100 ))
fi
[ "$target" -ge 1 ] && [ "$target" -le "$maximum" ] \
    || die "valor fora da faixa: $target (max $maximum)"
printf '%s\n' "$target" > "$brightness_file" \
    || die "sem permissao para escrever em $brightness_file"
printf 'brightness=%s/%s (%s%%)\n' "$target" "$maximum" "$(( target * 100 / maximum ))"

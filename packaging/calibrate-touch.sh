#!/bin/sh
# Calibrate the XPT2046 touch panel and persist the result under
# /opt/archyos/data/calibration.  Installed as /usr/local/bin/archyos-calibrate-touch.
#
# Usage:
#   archyos-calibrate-touch            # show existing calibration, or run it
#   archyos-calibrate-touch --force    # run calibration again
#   ARCHY_TOUCH_DEVICE="XPT2046" archyos-calibrate-touch --force
#
# xinput-calibrator is preferred; tslib's ts_calibrate is used when available.
# No shell interpolation is used for the device name or calibration numbers.

set -eu

DATA_DIR="/opt/archyos/data/calibration"
DEVICE="${ARCHY_TOUCH_DEVICE:-}"
FORCE="${1:-}"

die() {
    printf 'archyos-calibrate-touch: %s\n' "$*" >&2
    exit 1
}

for binary in /usr/bin/mkdir /usr/bin/cp /usr/bin/cat /usr/bin/rm /usr/bin/grep \
              /usr/bin/head /usr/bin/awk /usr/bin/sed /usr/bin/install; do
    [ -x "$binary" ] || die "comando ausente: $binary"
done
/usr/bin/mkdir -p "$DATA_DIR"

if [ -f "$DATA_DIR/matrix.txt" ] && [ "$FORCE" != "--force" ]; then
    printf 'calibracao atual: '
    /usr/bin/cat "$DATA_DIR/matrix.txt" 2>/dev/null || true
    exit 0
fi

detect_device() {
    [ -n "$DEVICE" ] && return 0
    [ -x /usr/bin/xinput ] || return 0
    DEVICE="$(/usr/bin/xinput list --name-only 2>/dev/null \
        | /usr/bin/grep -iE 'touch|xpt|ili9|tsc' | /usr/bin/head -n 1 || true)"
}

if [ -x /usr/bin/xinput_calibrator ]; then
    detect_device
    [ -n "$DEVICE" ] || die "nenhum dispositivo de toque detectado; defina ARCHY_TOUCH_DEVICE"
    raw="$DATA_DIR/xinput-calibrator.conf.tmp"
    /usr/bin/xinput_calibrator --outputtype xinput --device "$DEVICE" > "$raw" \
        || die "xinput_calibrator falhou para $DEVICE"
    /usr/bin/install -m 644 "$raw" "$DATA_DIR/xinput-calibrator.conf"

    line="$(/usr/bin/grep -i 'Coordinate Transformation Matrix' "$raw" | /usr/bin/head -n 1 || true)"
    matrix="$(printf '%s\n' "$line" | /usr/bin/awk -F'"' 'NF >= 5 { print $5 }')"
    [ -n "$matrix" ] || die "nao foi possivel ler a matriz de calibracao da saida"

    # The calibrator output is trusted only after this strict numeric check.
    # shellcheck disable=SC2086
    set -- $matrix
    [ "$#" -eq 9 ] || die "matriz de calibracao deve ter 9 valores"
    for value in "$@"; do
        case "$value" in
            ''|*[!0-9.eE+-]*) die "valor de calibracao invalido: $value" ;;
        esac
    done
    [ -x /usr/bin/xinput ] || die "xinput ausente; nao foi possivel aplicar a matriz"
    /usr/bin/xinput set-prop "$DEVICE" "Coordinate Transformation Matrix" \
        "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9" \
        || die "falha ao aplicar a matriz em $DEVICE"
    printf '%s\n' "$matrix" > "$DATA_DIR/matrix.txt"
    printf 'device: %s\nmatrix: %s\n' "$DEVICE" "$matrix" > "$DATA_DIR/calibration.txt"
    printf 'calibracao aplicada em %s\n' "$DEVICE"
elif [ -x /usr/bin/ts_calibrate ]; then
    /usr/bin/ts_calibrate || die "ts_calibrate falhou"
    if [ -f /etc/pointercal ]; then
        /usr/bin/install -m 644 /etc/pointercal "$DATA_DIR/pointercal"
        printf 'calibracao tslib salva em %s\n' "$DATA_DIR/pointercal"
    else
        die "ts_calibrate nao gerou /etc/pointercal"
    fi
else
    die "nem xinput-calibrator nem ts_calibrate estao instalados"
fi

/usr/bin/rm -f "$DATA_DIR/xinput-calibrator.conf.tmp"

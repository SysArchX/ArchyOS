#!/bin/sh
# Non-destructive hardware self-test for the ArchyOS shell.
#
# Installed as /usr/local/bin/archyos-hardware-selftest and exposed through the
# bridge as sys.runHardwareSelfTest()/sys.hardwareSelfTest().  It prints one
# JSON object on stdout so backend callers do not need to parse shell text.
#
# Usage: archyos-hardware-selftest

set -u

TMP=""
cleanup() {
    set +e
    [ -n "$TMP" ] && /usr/bin/rm -f "$TMP"
}
trap cleanup EXIT HUP INT TERM

die() {
    printf 'archyos-hardware-selftest: %s\n' "$*" >&2
    exit 1
}

for binary in /usr/bin/mktemp /usr/bin/rm /usr/bin/python3 /usr/bin/cat \
              /usr/bin/grep /usr/bin/tr /usr/bin/awk /usr/bin/ip /usr/bin/df \
              /usr/bin/date; do
    [ -x "$binary" ] || die "comando ausente: $binary"
done

TMP="$("/usr/bin/mktemp" /tmp/archyos-selftest.XXXXXX)" || die "falha ao criar arquivo temporario"
: > "$TMP"

emit() {
    detail="$(printf '%s' "$3" | /usr/bin/tr '\r\n\t' '   ')"
    printf '%s\t%s\t%s\n' "$1" "$2" "$detail" >> "$TMP"
}

check_file() {
    if [ -e "$2" ]; then emit "$1" 1 "$2"; else emit "$1" 0 "ausente: $2"; fi
}

check_file framebuffer /dev/fb0
check_file touch_device /dev/input/event0
check_file backlight /sys/class/backlight

if [ -x /usr/bin/xinput ] && /usr/bin/xinput list --name-only 2>/dev/null \
        | /usr/bin/grep -iqE 'touch|xpt|ili9|tsc'; then
    emit touch_input 1 "dispositivo de toque visivel para xinput"
else
    emit touch_input 0 "nenhum dispositivo de toque reconhecido"
fi

if [ -d /sys/class/backlight ]; then
    found=0
    for candidate in /sys/class/backlight/*; do
        if [ -f "$candidate/brightness" ] && [ -w "$candidate/brightness" ]; then
            found=1
            emit backlight_write 1 "$candidate/brightness"
            break
        fi
    done
    [ "$found" = 1 ] || emit backlight_write 0 "brightness nao gravavel (verifique o grupo video)"
else
    emit backlight_write 0 "sem backlight"
fi

if /usr/bin/ip -o link show 2>/dev/null | /usr/bin/grep -q 'wlan'; then
    emit wifi 1 "interface wlan presente"
else
    emit wifi 0 "interface wlan ausente"
fi

if [ -x /usr/bin/aplay ] && /usr/bin/aplay -l >/dev/null 2>&1; then
    emit audio 1 "dispositivo de reproducao disponivel"
else
    emit audio 0 "nenhum dispositivo ALSA disponivel"
fi

check_file thermal /sys/class/thermal/thermal_zone0/temp

available="$(/usr/bin/df -Pk /opt/archyos 2>/dev/null | /usr/bin/awk 'NR == 2 { print $4 }')"
case "$available" in
    ''|*[!0-9]*) emit storage 0 "nao foi possivel medir espaco livre" ;;
    *) [ "$available" -ge 65536 ] \
        && emit storage 1 "$available KiB livres" \
        || emit storage 0 "pouco espaco: $available KiB" ;;
esac

clock="$(/usr/bin/date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || true)"
[ -n "$clock" ] && emit clock 1 "$clock" || emit clock 0 "relogio indisponivel"

/usr/bin/python3 - "$TMP" <<'PY'
import json
import pathlib
import sys

checks = []
for line in pathlib.Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    parts = line.split("\t", 2)
    if len(parts) != 3:
        continue
    name, ok, detail = parts
    checks.append({"check": name, "ok": ok == "1", "detail": detail.strip()})
print(json.dumps({"ok": all(item["ok"] for item in checks), "checks": checks},
                 ensure_ascii=False))
PY

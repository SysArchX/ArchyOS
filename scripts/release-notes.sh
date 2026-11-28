#!/usr/bin/env bash
# Gera release notes a partir do git log desde a última tag.
#
# Uso:
#   bash scripts/release-notes.sh
#   bash scripts/release-notes.sh --output RELEASE_NOTES.md
#   bash scripts/release-notes.sh --since v1.0.0
set -Eeuo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd -- "$HERE/.." && pwd)"
OUTPUT=""
SINCE=""
VERSION=""

log() { printf '\n\033[1;36m[release-notes]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[release-notes] erro:\033[0m %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --output) OUTPUT="$2"; shift 2 ;;
        --since) SINCE="$2"; shift 2 ;;
        --version) VERSION="$2"; shift 2 ;;
        -h|--help)
            sed -n '2,/^set -Eeuo pipefail$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' | head -n -1
            exit 0 ;;
        *) die "opção desconhecida: $1" ;;
    esac
done

command -v git >/dev/null 2>&1 || die "git ausente"
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || die "$REPO não é um repositório git"

if [ -z "$SINCE" ]; then
    SINCE="$(git -C "$REPO" describe --tags --abbrev=0 2>/dev/null || true)"
fi
if [ -n "$SINCE" ]; then
    RANGE="$SINCE..HEAD"
    LABEL="desde $SINCE"
else
    RANGE="HEAD"
    LABEL="histórico completo (sem tag anterior)"
fi
[ -z "$VERSION" ] && VERSION="$(git -C "$REPO" describe --tags --always --dirty 2>/dev/null || printf 'untagged')"

{
    printf '# ArchyOS %s\n\n' "$VERSION"
    printf 'Alterações %s.\n\n' "$LABEL"
    git -C "$REPO" log "$RANGE" --no-merges \
        --pretty=format:'- %s (%h)' \
        | sed '/^$/d'
    printf '\n'
} > "$REPO/.release-notes.tmp-$$"

if [ -n "$OUTPUT" ]; then
    mkdir -p "$(dirname -- "$OUTPUT")"
    mv -f "$REPO/.release-notes.tmp-$$" "$OUTPUT"
    log "release notes gravadas em $OUTPUT"
else
    cat "$REPO/.release-notes.tmp-$$"
    rm -f "$REPO/.release-notes.tmp-$$"
fi

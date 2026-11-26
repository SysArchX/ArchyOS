#!/usr/bin/env bash
#
# Start the ArchyOS image build inside a detached tmux session.
#
# Run it on the aarch64 host as a normal user:
#
#   bash packaging/run-build-tmux.sh
#
# The script installs tmux and device-tree-compiler when they are missing and
# asks for the root password once, inside the tmux pane. The build keeps
# running after an ssh disconnect; reattach with:
#
#   tmux attach -t archyos-build
#
# Environment:
#   ARCHYOS_TMUX_SESSION   session name (default: archyos-build)
#   ARCHYOS_IMAGE_SIZE     image size passed to the builder (default: 4G;
#                          use 8G when the full package set must fit)
#
set -euo pipefail

APP_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$APP_DIR/build_archyos.sh"
LOG="$APP_DIR/build-archyos.log"
SESSION="${ARCHYOS_TMUX_SESSION:-archyos-build}"
IMAGE_SIZE="${ARCHYOS_IMAGE_SIZE:-4G}"

note() { printf '[run-build-tmux] %s\n' "$*"; }
die() { printf '[run-build-tmux] erro: %s\n' "$*" >&2; exit 1; }

install_pkg() {
    local bin="$1" pkg="$2"
    command -v "$bin" >/dev/null 2>&1 && return 0
    note "instalando $pkg"
    if command -v apt-get >/dev/null 2>&1; then
        sudo apt-get update -qq && sudo apt-get install -y "$pkg"
    elif command -v pacman >/dev/null 2>&1; then
        sudo pacman -S --needed --noconfirm "$pkg"
    elif command -v dnf >/dev/null 2>&1; then
        sudo dnf install -y "$pkg"
    else
        die "nenhum gerenciador de pacotes conhecido para instalar $pkg"
    fi
}

[ -f "$BUILD" ] || die "build_archyos.sh não encontrado em $APP_DIR"

arch="$(uname -m)"
case "$arch" in
    aarch64|arm64) ;;
    *) note "aviso: host $arch; o build exige aarch64 (arm64)" ;;
esac

install_pkg tmux tmux
if ! install_pkg dtc device-tree-compiler; then
    note "aviso: dtc indisponível; o build usa o overlay piscreen.dtbo"
fi

if tmux has-session -t "$SESSION" 2>/dev/null; then
    dead="$(tmux list-panes -t "$SESSION" -F '#{pane_dead}' 2>/dev/null | head -n 1)"
    if [ "$dead" = "1" ]; then
        note "sessão '$SESSION' terminou na rodada anterior; recriando"
        tmux kill-session -t "$SESSION"
    else
        note "sessão '$SESSION' em execução; anexando"
    fi
fi

if ! tmux has-session -t "$SESSION" 2>/dev/null; then
    # remain-on-exit keeps the output visible after the build ends, so the pane
    # can leave as soon as it finishes instead of holding a stale session open.
    inner="bash -lc 'sudo bash $BUILD --size $IMAGE_SIZE --reuse-download 2>&1 | tee -a $LOG; echo; echo BUILD_ENCERRADO'"
    tmux new-session -d -s "$SESSION" -c "$APP_DIR" "$inner"
    # Keep the output on screen after the build ends, so a failure is visible
    # instead of vanishing when the pane exits.
    tmux set-option -t "$SESSION" -w remain-on-exit on
    note "sessão '$SESSION' criada"
fi

note "log: $LOG"
note "para reanexar depois: tmux attach -t $SESSION"
exec tmux attach -t "$SESSION"

#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: $0 [--all | --windows | --linux | --server]"
}

target=${1:---all}
if (( $# > 1 )); then usage >&2; exit 2; fi
case "$target" in
    --all|--windows|--linux|--server) ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

godot_override=${GODOT_BIN:-}
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
GODOT_BIN=${godot_override:-$GODOT_BIN}
case "$(uname -s)" in
    Darwin) data_dir="$HOME/Library/Application Support/Godot" ;;
    MINGW*|MSYS*|CYGWIN*) data_dir="$APPDATA/Godot" ;;
    *) data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/godot" ;;
esac
templates="$data_dir/export_templates/4.8.stable"

require_file() {
    if [[ ! -s "$1" ]]; then
        echo "Fichier absent ou vide : $1" >&2
        exit 1
    fi
}

if [[ $target == --all || $target == --windows ]]; then
    require_file "$templates/windows_release_x86_64.exe"
fi
if [[ $target != --windows ]]; then
    require_file "$templates/linux_release.x86_64"
fi

"$GODOT_BIN" --headless --path "$GAME_DIR" --import --quit

# Un ancien binaire ne doit jamais valider un nouvel export vide.
build="$PROJECT_ROOT/build"
mkdir -p "$build"
stage=$(mktemp -d "$build/.export.XXXXXX")
trap 'rm -rf "$stage"' EXIT

export_target() {
    local preset=$1 folder=$2 binary=$3
    local output="$stage/$folder"
    mkdir -p "$output" "$build/$folder"
    printf '\n>>> %s\n' "$preset"
    "$GODOT_BIN" --headless --path "$GAME_DIR" --export-release "$preset" "$output/$binary"
    require_file "$output/$binary"
    if [[ $folder != windows ]]; then
        chmod +x "$output/$binary"
    fi
    if [[ $folder == dedicated-server ]]; then
        cp "$PROJECT_ROOT/server/run_dedicated_server.sh" "$PROJECT_ROOT/server/server_config.json" \
           "$PROJECT_ROOT/SERVER_DEPLOYMENT.md" "$output/"
        chmod +x "$output/run_dedicated_server.sh"
    fi
    for artifact in "$output"/*; do
        require_file "$artifact"
        mv -f "$artifact" "$build/$folder/"
    done
    file "$build/$folder/$binary"
    ls -lh "$build/$folder/"
}

if [[ $target == --all || $target == --windows ]]; then
    export_target "Windows Desktop" windows LeDernierComptoir.exe
fi
if [[ $target == --all || $target == --linux ]]; then
    export_target "Linux" linux LeDernierComptoir.x86_64
fi
if [[ $target == --all || $target == --server ]]; then
    export_target "Linux Dedicated Server" dedicated-server LeDernierComptoirServer.x86_64
fi

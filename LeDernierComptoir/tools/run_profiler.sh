#!/usr/bin/env bash
# Phase 6 runtime profiler for Le Dernier Comptoir.
# Outputs JSON lines on stdout, diagnostics on stderr. Fails on any SCRIPT ERROR / Parse Error.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
if [[ ! -x "$GODOT_BIN" ]]; then
    echo "Godot not found: $GODOT_BIN" >&2
    exit 1
fi

SCRIPT_PATH="$PROJECT_ROOT/tests/profile_runtime.gd"
MODE="all"
RENDER_METHOD="mobile"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --all) MODE="all" ;;
        --render-only) MODE="render" ;;
        --sim-only) MODE="sim" ;;
        --headless) MODE="headless" ;;
        --rendering-method=*) RENDER_METHOD="${1#*=}" ;;
        *)
            echo "Usage: $0 [--all|--render-only|--sim-only|--headless] [--rendering-method=mobile]" >&2
            exit 2
            ;;
    esac
    shift
done

check_errors() {
    local output="$1"
    if printf '%s\n' "$output" | grep -qE 'SCRIPT ERROR:|Parse Error:|ERROR: Failed to load script|ERROR: Couldn'\''t load'; then
        echo "Detected script/parse error in Godot output!" >&2
        printf '%s\n' "$output" >&2
        return 1
    fi
    return 0
}

run_render_case() {
    local preset="$1"
    local optimized="$2"
    local extra_flags=("$@")
    local label="before"
    [[ "$optimized" == "1" ]] && label="after"
    echo "Profiling render [$RENDER_METHOD] preset=$preset ($label)..." >&2

    local output json
    if [[ "$MODE" == "headless" ]]; then
        output=$(perl -e 'alarm 90; exec @ARGV or die "exec Godot: $!"' \
            "$GODOT_BIN" --headless --path "$GAME_DIR" --audio-driver Dummy --quit-after 250 \
            --script "$SCRIPT_PATH" -- --mode=render --preset="$preset" --optimized="$optimized" 2>&1)
    else
        output=$(perl -e 'alarm 90; exec @ARGV or die "exec Godot: $!"' \
            "$GODOT_BIN" --path "$GAME_DIR" --audio-driver Dummy --quit-after 250 \
            --rendering-method "$RENDER_METHOD" \
            --windowed --resolution 1920x1080 --disable-vsync --max-fps 0 \
            --script "$SCRIPT_PATH" -- --mode=render --preset="$preset" --optimized="$optimized" 2>&1)
    fi

    check_errors "$output"
    printf '%s\n' "$output" | grep -v '^{' >&2 || true
    json=$(printf '%s\n' "$output" | grep '^{' | grep -F '"mode":"render"') || {
        echo "Missing JSON output for render preset=$preset optimized=$optimized" >&2
        return 1
    }
    printf '%s\n' "$json"
}

run_sim_bench() {
    echo "Profiling headless simulation (500 ticks) & ENet payload budget..." >&2
    local output json
    output=$(perl -e 'alarm 90; exec @ARGV or die "exec Godot: $!"' \
        "$GODOT_BIN" --headless --path "$GAME_DIR" --audio-driver Dummy \
        --script "$SCRIPT_PATH" -- --mode=sim_bench 2>&1)

    check_errors "$output"
    printf '%s\n' "$output" | grep -v '^{' >&2 || true
    json=$(printf '%s\n' "$output" | grep '^{' | grep -F '"mode":"sim_bench"') || {
        echo "Missing JSON output for sim_bench" >&2
        return 1
    }
    printf '%s\n' "$json"
}

if [[ "$MODE" == "all" || "$MODE" == "render" || "$MODE" == "headless" ]]; then
    for preset in low medium high; do
        run_render_case "$preset" 0
        run_render_case "$preset" 1
    done
fi

if [[ "$MODE" == "all" || "$MODE" == "sim" || "$MODE" == "headless" ]]; then
    run_sim_bench
fi

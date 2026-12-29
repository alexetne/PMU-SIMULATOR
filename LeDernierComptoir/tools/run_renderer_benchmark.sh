#!/usr/bin/env bash
# JSON on stdout, Godot diagnostics on stderr. Run from any working directory.
set -eu
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
if [[ ! -x "$GODOT_BIN" ]]; then
    echo "Godot not found: $GODOT_BIN" >&2
    exit 1
fi

run_godot() {
    # --quit-after limits iterations. Also bound driver startup on macOS (no GNU timeout).
    perl -e 'alarm 60; exec @ARGV or die "exec Godot: $!"' \
        "$GODOT_BIN" --path "$GAME_DIR" --audio-driver Dummy --quit-after 200 \
        --windowed --resolution 1920x1080 --disable-vsync --max-fps 0 \
        --script "$PROJECT_ROOT/tests/bench_renderer.gd" "$@"
}

run_case() {
    local marker='"avg_fps":' output json
    if [[ "$1" == --headless ]]; then
        marker='"headless":true'
    fi
    if ! output=$(run_godot "$@"); then
        echo "$output" >&2
        return 1
    fi
    printf '%s\n' "$output" | grep -v '^{' >&2 || true
    # Godot may exit successfully after --quit-after without completing the test.
    json=$(printf '%s\n' "$output" | grep '^{' | grep -F "$marker") || return 1
    printf '%s\n' "$json"
}

case "$*" in
    --headless) run_case --headless; exit 0 ;;
    "") ;;
    *) echo "Usage: $0 [--headless]" >&2; exit 2 ;;
esac

successes=0
for method in mobile gl_compatibility forward_plus; do
    echo "Benchmark: $method" >&2
    if run_case --rendering-method "$method" -- "$method"; then
        successes=$((successes + 1))
    else
        echo "Skipped $method (failed, timed out or unsupported)" >&2
    fi
done
# Keep valid measurements if one driver is unavailable.
(( successes > 0 ))

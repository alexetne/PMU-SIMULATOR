#!/usr/bin/env bash
set -euo pipefail

godot_override=${GODOT_BIN:-}
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
GODOT_BIN=${godot_override:-$GODOT_BIN}
tests_dir="$PROJECT_ROOT/tests"
manifest=$(mktemp)
trap 'rm -f "$manifest"' EXIT

if [[ -d "$tests_dir" ]]; then
    find "$tests_dir" -type f -name 'test_*.gd' -print0 > "$manifest"
fi
if [[ ! -s "$manifest" ]]; then
    echo "Phase 0 — aucun test_*.gd dans tests/ (0 test, 0 échec)."
    exit 0
fi

# L'import initialise notamment le cache des classes globales sur un clone neuf.
"$GODOT_BIN" --headless --path "$GAME_DIR" --import --quit

total=0
failed=0
rows=()
while IFS= read -r -d '' test_path; do
    name=${test_path#"$tests_dir/"}
    printf '\n>>> %s\n' "$name"
    out_file=$(mktemp)
    set +e
    "$GODOT_BIN" --headless --path "$GAME_DIR" -s "$test_path" </dev/null 2>&1 | tee "$out_file"
    rc=${PIPESTATUS[0]}
    set -e
    has_ok=0
    if grep -qE '^TEST_OK([[:space:]]|$)' "$out_file"; then
        has_ok=1
    fi
    has_script_err=0
    if grep -qE 'SCRIPT ERROR:|Parse Error:|ERROR: Failed to load script|ERROR: Couldn'\''t load' "$out_file"; then
        has_script_err=1
    fi
    rm -f "$out_file"
    if [[ "$rc" -eq 0 && "$has_ok" -eq 1 && "$has_script_err" -eq 0 ]]; then
        rows+=("PASS" 0 "$name")
    else
        eff_rc=$rc
        if [[ "$eff_rc" -eq 0 ]]; then
            eff_rc=1
        fi
        rows+=("FAIL" "$eff_rc" "$name")
        failed=$((failed + 1))
    fi
    total=$((total + 1))
done < "$manifest"

printf '\n%-8s %4s  %s\n' 'Résultat' Code Test
printf '%-8s %4s  %s\n' "${rows[@]}"
printf 'Total : %d | PASS : %d | FAIL : %d\n' "$total" "$((total - failed))" "$failed"
exit "$((failed > 0))"

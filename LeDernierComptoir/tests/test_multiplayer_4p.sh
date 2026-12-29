#!/usr/bin/env bash
# QA T4-01B : section 18, étapes 14 à 17.
# Un vrai serveur dédié et quatre vrais clients, chacun dans son processus Godot,
# reliés par ENet (UDP) sur 127.0.0.1.
#
# Usage : tests/test_multiplayer_4p.sh [port]     KEEP_LOGS=1 garde les journaux.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/tools/env.sh"
PORT="${1:-$((20000 + RANDOM % 20000))}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ldc_4p.XXXXXX")"
SYNC="$TMP/sync"
SAVES="$TMP/saves"
LIMIT_SEC=900
PIDS=()
SERVER_PID=""
FAILED=0
mkdir -p "$SYNC" "$SAVES"

cleanup() {
    local status=$?
    trap - EXIT INT TERM
    for pid in "${PIDS[@]}"; do kill -9 "$pid" 2>/dev/null; done
    wait 2>/dev/null
    # Le dossier temporaire est unique : il désigne tous nos processus et eux seuls.
    if pgrep -f "$TMP" >/dev/null; then
        echo "FAIL processus orphelins :"; pgrep -fl "$TMP"
        pkill -9 -f "$TMP"
        status=1
    else
        echo "ok   aucun processus Godot orphelin"
    fi
    if [[ -n "${KEEP_LOGS:-}" ]]; then echo "Journaux : $TMP"; else rm -rf "$TMP"; fi
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

fail() { echo "FAIL $*"; FAILED=1; }

start_server() { # $1 = journal
    "$GODOT_BIN" --headless --path "$GAME_DIR" -- --server --port "$PORT" --save-dir "$SAVES" \
        --max-players 4 --day-duration-sec 900 --autosave-interval-sec 3600 </dev/null >"$TMP/$1" 2>&1 &
    SERVER_PID=$!
    PIDS+=("$SERVER_PID")
    for _ in $(seq 1 150); do
        grep -q "Server ready" "$TMP/$1" && return 0
        kill -0 "$SERVER_PID" 2>/dev/null || break
        sleep 0.2
    done
    fail "le serveur ne démarre pas"; cat "$TMP/$1"; exit 1
}

start_peer() { # $1 = rôle, $2 = étape, $3 = journal
    "$GODOT_BIN" --headless --path "$GAME_DIR" -s "$ROOT/tests/mp_harness_peer.gd" -- \
        "--identity-file=$TMP/id_p$1.txt" "--role=$1" "--port=$PORT" "--dir=$SYNC" \
        "--save-dir=$SAVES" "--stage=$2" </dev/null >"$TMP/$3" 2>&1 &
    LAST_PID=$!
    PIDS+=("$LAST_PID")
}

# Attend un fichier de synchronisation, tant que les clients vivent et que le temps le permet.
wait_for() {
    until [[ -f "$SYNC/$1" ]]; do
        if (( SECONDS > LIMIT_SEC )); then fail "délai dépassé en attendant $1"; return 1; fi
        if ! kill -0 "$P1" 2>/dev/null; then fail "P1 s'est arrêté avant $1"; return 1; fi
        sleep 0.1
    done
}

scenario() {
    wait_for overflow_go || return 1
    start_peer 5 overflow p5.log

    wait_for p3_ready_to_die || return 1
    kill -9 "$P3"; wait "$P3" 2>/dev/null
    echo "ok   P3 (pid $P3) tué en pleine partie"
    touch "$SYNC/p3_killed.tmp"; echo '{}' >"$SYNC/p3_killed.tmp"; mv "$SYNC/p3_killed.tmp" "$SYNC/p3_killed"
    wait_for p3_may_return || return 1
    start_peer 3 rejoin p3_retour.log; P3=$LAST_PID
    echo "ok   P3 relancé (pid $P3) avec le même fichier d'identité"

    wait_for server_may_die || return 1
    kill -9 "$SERVER_PID"; wait "$SERVER_PID" 2>/dev/null
    echo "ok   serveur (pid $SERVER_PID) tué après sauvegarde"
    echo '{}' >"$SYNC/server_killed.tmp"; mv "$SYNC/server_killed.tmp" "$SYNC/server_killed"
    start_server serveur_2.log
    grep -q "World loaded" "$TMP/serveur_2.log" && echo "ok   serveur relancé (pid $SERVER_PID), monde rechargé" \
        || fail "le serveur relancé n'a pas rechargé le monde"
    echo '{}' >"$SYNC/server_back.tmp"; mv "$SYNC/server_back.tmp" "$SYNC/server_back"
}

echo "Port $PORT, dossier $TMP"
start_server serveur_1.log
echo "ok   serveur dédié prêt (pid $SERVER_PID)"
start_peer 1 main p1.log; P1=$LAST_PID
start_peer 2 main p2.log; P2=$LAST_PID
start_peer 3 main p3.log; P3=$LAST_PID
start_peer 4 main p4.log; P4=$LAST_PID
echo "ok   quatre clients lancés (pids $P1 $P2 $P3 $P4)"

if scenario; then
    for pid in "$P1" "$P2" "$P3" "$P4"; do
        while kill -0 "$pid" 2>/dev/null && (( SECONDS <= LIMIT_SEC )); do sleep 0.2; done
    done
fi

echo; echo "=== Relevés des clients ==="
for log in p1 p2 p3 p4 p5 p3_retour; do
    [[ -f "$TMP/$log.log" ]] || { fail "$log n'a jamais démarré"; continue; }
    grep -E "^P[0-9] (FAIL|INFO)|^  ÉCHEC|réussies" "$TMP/$log.log" | grep -v '^  ÉCHEC' | cut -c1-600
    # P3 est tué exprès : il ne termine que dans p3_retour.
    [[ "$log" == p3 ]] || grep -q "^PEER_DONE" "$TMP/$log.log" || { fail "$log ne va pas au bout"; tail -15 "$TMP/$log.log"; }
    grep -q "^P[0-9] FAIL" "$TMP/$log.log" && FAILED=1
done
echo; echo "=== Erreurs de script ==="
if grep -nE "SCRIPT ERROR:|Parse Error:|\[ERROR\]" "$TMP"/*.log | cut -c1-300 | sort | uniq -c | head -20 | grep .; then FAILED=1; else echo "aucune"; fi
echo; echo "Vérifications réussies : $(cat "$TMP"/p*.log | grep -cE '^P[0-9] ok  '), échouées : $(cat "$TMP"/p*.log | grep -cE '^P[0-9] FAIL') ; durée ${SECONDS} s"
if (( FAILED )); then echo "TEST_FAIL test_multiplayer_4p"; exit 1; fi
echo "TEST_OK test_multiplayer_4p"

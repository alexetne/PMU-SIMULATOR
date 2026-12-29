#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
# Le même lanceur sert au paquet Linux et au projet de développement.
if [[ -f ./LeDernierComptoirServer.x86_64 ]]; then
    command=(./LeDernierComptoirServer.x86_64 --headless)
elif [[ -f ../game/project.godot ]]; then
    if [[ -z ${GODOT_BIN:-} ]]; then
        source ../tools/env.sh
    fi
    command=("$GODOT_BIN" --headless --path "$PWD/../game")
else
    echo "Binaire serveur et projet Godot introuvables dans cette installation." >&2
    exit 1
fi

# JSON et arguments restent des données. exec transmet les signaux à Godot.
exec python3 - "${command[@]}" -- "$@" <<'PY'
import argparse
import json
import os
from pathlib import Path
import sys

split = sys.argv.index("--")
command = sys.argv[1:split]
parser = argparse.ArgumentParser(prog="run_dedicated_server.sh", allow_abbrev=False)
keys = ("port", "max_players", "save_dir", "day_duration_sec", "autosave_interval_sec", "log_level")
for key in keys:
    parser.add_argument("--" + key.replace("_", "-"))
cli = vars(parser.parse_args(sys.argv[split + 1:]))

try:
    config = json.loads(Path("server_config.json").read_text(encoding="utf-8"))
except (OSError, ValueError) as error:
    parser.error(f"server_config.json : {error}")
if not isinstance(config, dict):
    parser.error("server_config.json doit contenir un objet JSON")

args = ["--", "--server"]
for key in keys:
    value = cli[key] if cli[key] is not None else os.environ.get(key.upper(), config.get(key))
    if key in ("save_dir", "log_level"):
        if not isinstance(value, str) or not value.strip() or "\0" in value:
            parser.error(f"{key} doit être une chaîne non vide")
        if key == "save_dir":
            value = os.path.abspath(value)
            save_dir = Path(value)
    else:
        if not str(value).isdecimal() or int(value) < 1:
            parser.error(f"{key} doit être un entier positif")
        if key == "port" and int(value) > 65535:
            parser.error("port doit être compris entre 1 et 65535")
    args.extend(["--" + key.replace("_", "-"), str(value)])

try:
    save_dir.mkdir(parents=True, exist_ok=True)
    if not os.access(save_dir, os.W_OK | os.X_OK):
        parser.error(f"écriture impossible dans {save_dir}")
    os.execvp(command[0], command + args)
except OSError as error:
    parser.error(str(error))
PY

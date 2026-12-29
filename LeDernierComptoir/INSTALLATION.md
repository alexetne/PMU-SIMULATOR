# Installation et exports

Exécuter les commandes depuis `LeDernierComptoir/`. Le dossier `game/` contient le fichier à importer dans le gestionnaire de projets Godot.

## Préparer le poste de développement

1. Installer l’[éditeur Godot standard](https://godotengine.org/download/archive/) **4.8.stable**. Pour travailler en ligne de commande, vérifier sa version avec `--version`.
2. Pour les exports, ouvrir **Éditeur → Gérer les modèles d’exportation** et installer les modèles officiels de la même version. Cette étape est facultative pour les tests.
3. Utiliser Bash, `find`, `file` et les utilitaires Unix habituels pour les scripts. Le lanceur du serveur demande aussi Python 3.8 ou plus récent. Les clients exportés ne nécessitent ni éditeur ni Python.

### macOS

```bash
source tools/env.sh
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path game --import --quit
"$GODOT_BIN" --editor --path game
```

Le chemin fourni est `/Applications/Godot.app/Contents/MacOS/Godot`. Pour une autre installation, définir `GODOT_BIN` après avoir chargé `env.sh`.

### Linux

```bash
export GODOT_BIN="$(command -v godot)"
"$GODOT_BIN" --version
"$GODOT_BIN" --headless --path game --import --quit
"$GODOT_BIN" --editor --path game
```

Si le binaire porte un autre nom, indiquer son chemin absolu dans `GODOT_BIN`. Les scripts conservent cette valeur quand ils chargent `env.sh`.

### Windows

Dans PowerShell, adapter le chemin du binaire console à l’installation locale.

```powershell
$godot = 'C:\Godot\Godot_v4.8-stable_win64_console.exe'
& $godot --version
& $godot --headless --path game --import --quit
& $godot --editor --path game
```

## Lancer une partie

En phase 0, vérifier d’abord que `game/project.godot` définit `run/main_scene`. Si Godot signale « no main scene defined », l’import et les exports restent disponibles sur cette branche. Les étapes de jeu ci-dessous concernent une version qui intègre la scène et les modes correspondants.

- **Solo.** Lancer avec F5 dans l’éditeur, avec `"$GODOT_BIN" --path game` ou avec le client exporté. Démarrer une partie locale.
- **Réseau local.** Démarrer le [serveur](SERVER_DEPLOYMENT.md) sur un poste Linux, puis joindre son adresse privée depuis le client de même version, par exemple `192.168.1.20` et le port UDP `7777`. Sur le même poste, utiliser `127.0.0.1`.
- **Internet.** Après avoir validé le réseau local, utiliser le nom DNS ou l’adresse publique du serveur et le port UDP publié. Pour une box ou un VPS, suivre les règles du guide de déploiement.

## Tester

```bash
./tools/test_runner.sh
```

Le lanceur cherche récursivement les fichiers `tests/test_*.gd` et ceux des sous-dossiers. Si aucun test n’existe, il l’indique et renvoie 0. Sinon, il importe le projet une fois puis exécute chaque script dans un processus Godot distinct. Un test autonome qui étend `SceneTree` doit terminer par `quit(0)` en cas de réussite ou `quit(1)` en cas d’échec. Le bilan utilise les codes de sortie. Un simple message d’erreur ne suffit pas à signaler un échec.

## Produire les paquets x86-64

Les trois préréglages intègrent le PCK à l’exécutable. Les modèles se trouvent sous `export_templates/4.8.stable/` dans le dossier de données Godot, en général `~/Library/Application Support/Godot/` sur macOS, `~/.local/share/godot/` sur Linux ou `%APPDATA%\Godot\` sous Windows.

Sur macOS ou Linux, choisir une seule commande parmi les suivantes.

```bash
./tools/export_all.sh --all       # valeur par défaut
./tools/export_all.sh --windows
./tools/export_all.sh --linux
./tools/export_all.sh --server
```

Sous Windows, exécuter d’abord l’import PowerShell ci-dessus, puis utiliser les chemins de sortie enregistrés dans les préréglages.

```powershell
foreach ($dir in 'windows', 'linux', 'dedicated-server') {
    New-Item -ItemType Directory -Force "build/$dir" | Out-Null
}
foreach ($preset in 'Windows Desktop', 'Linux', 'Linux Dedicated Server') {
    & $godot --headless --path game --export-release $preset
    if ($LASTEXITCODE -ne 0) { throw "Échec de l’export $preset" }
}
Copy-Item server/run_dedicated_server.sh,server/server_config.json,SERVER_DEPLOYMENT.md build/dedicated-server/
Get-ChildItem build -Recurse -File | Where-Object Length -gt 0
```

Sur les trois systèmes, **Projet → Exporter** permet aussi de sélectionner chaque préréglage et d’exporter en mode release. Pour un export manuel du serveur, copier le lanceur, le JSON et le guide comme dans l’exemple PowerShell.

| Préréglage | Exécutable sous `build/` |
| --- | --- |
| Windows Desktop | `windows/LeDernierComptoir.exe` |
| Linux | `linux/LeDernierComptoir.x86_64` |
| Linux Dedicated Server | `dedicated-server/LeDernierComptoirServer.x86_64` |

Conserver les fins de ligne LF des scripts et rétablir les droits d’exécution après un transfert depuis Windows avec `chmod +x build/linux/*.x86_64 build/dedicated-server/*.x86_64 build/dedicated-server/*.sh`. Chaque nouvel export serveur recopie le JSON d’origine. Conserver la configuration d’exploitation et les sauvegardes hors de `build/`.

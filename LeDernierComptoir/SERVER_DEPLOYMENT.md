# Héberger Le Dernier Comptoir

Le paquet cible **Linux x86-64** et utilise **UDP 7777** par défaut. Prévoir Bash, Python 3.8+ et la bibliothèque d’exécution C++ (`libstdc++6` sous Debian). Docker fournit ces dépendances.

**Phase 0.** Le lanceur prépare le dossier de sauvegarde et transmet les paramètres à Godot. L’écoute réseau, la sauvegarde et la reprise de partie dépendent du code du jeu. Avant de publier un port ou d’activer le redémarrage automatique, vérifier que la version déployée contient une scène principale, traite `--server` et accepte une connexion locale.

## Premier lancement

Depuis les sources, à la racine de `LeDernierComptoir/`, produire le paquet avec `./tools/export_all.sh --server`. Transférer tout le contenu de `build/dedicated-server/` sur le serveur. Dans ce dossier, lancer au premier plan sous un compte ordinaire.

```bash
chmod +x LeDernierComptoirServer.x86_64 run_dedicated_server.sh
./run_dedicated_server.sh --help
./run_dedicated_server.sh --port 7777 --max-players 4 --save-dir "$HOME/parties" --log-level info
```

En développement, `GODOT_BIN=/chemin/vers/godot ./server/run_dedicated_server.sh` lance le projet voisin `game/` en mode headless. Le paquet privilégie toujours son binaire local. Les paramètres du jeu suivent le séparateur `--` de Godot et commencent par `--server`.

### Configuration

Le lanceur lit le fichier `server_config.json` situé à ses côtés. Pour chaque valeur, la ligne de commande prime sur l’environnement, qui prime sur le JSON. Les chemins relatifs partent du dossier du lanceur.

| Clé JSON | Variable | Option | Défaut |
| --- | --- | --- | --- |
| `port` | `PORT` | `--port` | 7777 |
| `max_players` | `MAX_PLAYERS` | `--max-players` | 4 |
| `save_dir` | `SAVE_DIR` | `--save-dir` | `./saves` |
| `day_duration_sec` | `DAY_DURATION_SEC` | `--day-duration-sec` | 900 s |
| `autosave_interval_sec` | `AUTOSAVE_INTERVAL_SEC` | `--autosave-interval-sec` | 60 s |
| `log_level` | `LOG_LEVEL` | `--log-level` | `info` |

Exemple pour une seconde instance sur le même hôte, avec son propre dossier de sauvegarde.

```bash
PORT=7778 SAVE_DIR="$HOME/parties-2" ./run_dedicated_server.sh
```

## Réseau local et Internet

1. Vérifier l’écoute avec `ss -lunp | grep ':7777 '` sur l’hôte Linux. Pour un accès LAN, l’écoute doit inclure l’interface réseau. Tester avec un client de même version sur le réseau local.
2. Sur un LAN, communiquer l’adresse privée de l’hôte aux joueurs, par exemple `192.168.1.20`, et le port `7777`. Aucune redirection sur la box n’est nécessaire.
3. Pour héberger sur Internet derrière une box, réserver cette adresse privée via DHCP et rediriger le port externe **7777/UDP** vers **192.168.1.20:7777/UDP**. Partager l’adresse publique ou le nom DNS. Tester depuis un autre accès Internet. En cas de NAT opérateur (CGNAT), demander une adresse publique à l’opérateur ou utiliser un VPS.
4. Sur un VPS, autoriser aussi le port UDP dans le pare-feu de l’hébergeur, si possible uniquement pour les adresses des participants. Choisir **une** des méthodes de déploiement ci-dessous. Adapter toutes les règles si le port change.

### Pare-feu de l’hôte

Avec [UFW](https://documentation.ubuntu.com/server/how-to/security/firewalls/) actif, choisir la règle adaptée. Remplacer le sous-réseau par celui du LAN. Sur une machine distante, préserver l’accès SSH avant toute modification du pare-feu.

```bash
sudo ufw allow proto udp from 192.168.1.0/24 to any port 7777  # LAN
sudo ufw status verbose
```

Pour un serveur public accessible depuis toute adresse, remplacer la première commande par `sudo ufw allow 7777/udp`.

Si Windows héberge le projet en développement, [autoriser le sous-réseau local](https://learn.microsoft.com/powershell/module/netsecurity/new-netfirewallrule) dans PowerShell administrateur sur un réseau privé. Un simple client n’a pas besoin de cette règle entrante.

```powershell
New-NetFirewallRule -DisplayName "Le Dernier Comptoir LAN" -Direction Inbound -Action Allow -Protocol UDP -LocalPort 7777 -Profile Private -RemoteAddress LocalSubnet
```

## VPS avec systemd

Sur Debian ou Ubuntu, depuis `LeDernierComptoir/` avec le paquet déjà exporté, effectuer cette première installation. L’unité et le Dockerfile sont fournis dans le dossier `server/` des sources.

```bash
sudo apt-get install bash python3 libstdc++6
sudo useradd --system --user-group --home-dir /var/lib/le-dernier-comptoir --shell /usr/sbin/nologin comptoir
dest=/opt/le-dernier-comptoir
sudo install -d "$dest"
sudo install -m 755 build/dedicated-server/{LeDernierComptoirServer.x86_64,run_dedicated_server.sh} "$dest/"
sudo install -m 644 build/dedicated-server/server_config.json "$dest/"
sudo install -m 644 server/le-dernier-comptoir.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now le-dernier-comptoir
sudo systemctl status le-dernier-comptoir
sudo journalctl -u le-dernier-comptoir -f
```

Le service utilise `/var/lib/le-dernier-comptoir/saves`. Modifier le JSON installé puis exécuter `sudo systemctl restart le-dernier-comptoir`. Pour une mise à jour, arrêter le service, sauvegarder les données, puis remplacer le binaire et le lanceur en conservant le JSON local.

## VPS avec Docker

Sur un hôte Linux x86-64 équipé de Docker, exécuter ces commandes depuis `LeDernierComptoir/`. Le contexte de construction se limite au dossier exporté. La publication ci-dessous écoute sur toutes les interfaces. Pour limiter l’accès au LAN, utiliser par exemple `-p 192.168.1.20:7777:7777/udp`. Vérifier les règles réseau de l’hébergeur car [les ports publiés par Docker peuvent contourner UFW](https://docs.docker.com/engine/network/packet-filtering-firewalls/#docker-and-ufw).

```bash
docker build --platform linux/amd64 -t comptoir:0.1.0 -f server/Dockerfile build/dedicated-server
docker volume create comptoir-saves
docker run -d --name comptoir --restart unless-stopped \
  -p 7777:7777/udp -e MAX_PLAYERS=4 \
  -v comptoir-saves:/data/saves comptoir:0.1.0
docker logs -f comptoir
```

Le processus utilise l’UID 10001. Si un dossier hôte remplace le volume nommé, lui donner les droits d’écriture pour cet UID. Pour changer le port externe seul, utiliser par exemple `-p 7778:7777/udp` et communiquer 7778 aux clients.

## Sauvegardes versionnées et restauration

Quand le jeu écrit des sauvegardes, conserver ensemble leur dossier complet, la version exacte du jeu et la configuration active. Vérifier les derniers enregistrements avant l’arrêt. Archiver à l’arrêt pour éviter les écritures concurrentes. Voici un exemple pour systemd.

```bash
archive="$HOME/comptoir-0.1.0-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"
sudo systemctl stop le-dernier-comptoir
sudo tar -czf "$archive" -C /var/lib/le-dernier-comptoir saves -C /opt/le-dernier-comptoir server_config.json
sudo tar -tzf "$archive"
sudo systemctl start le-dernier-comptoir
```

Avec Docker, arrêter le conteneur avec `docker stop comptoir`, puis copier `docker cp comptoir:/data/saves ./saves-0.1.0` vers un dossier inédit. Conserver aussi le JSON et les variables de lancement. Relancer avec `docker start comptoir`.

Garder plusieurs générations sur un autre disque. Pour restaurer, arrêter le serveur, extraire l’archive dans un dossier vide et tester la copie avec la version correspondante. Conserver les données actuelles à part avant de remplacer le dossier actif. Réparer les droits du compte `comptoir` ou de l’UID Docker puis redémarrer. La compatibilité des sauvegardes entre versions reste à vérifier avant chaque migration.

## Reconnexion et dépannage

- **Déconnexion** — vérifier la disponibilité du serveur puis rejoindre de nouveau la même adresse avec le même client. La récupération de la session dépend de la version du jeu et de la dernière sauvegarde valide.
- **Aucune écoute** — consulter les journaux, vérifier la scène principale, le traitement de `--server` et la disponibilité du port. Une erreur « no main scene defined » indique un projet sans scène de démarrage.
- **LAN fonctionnel, Internet inaccessible** — contrôler le protocole UDP, le port publié, la redirection et le pare-feu du fournisseur. Un test TCP ne confirme pas l’accès UDP.
- **Lancement impossible** — vérifier l’architecture avec `uname -m`, les droits d’exécution, les fins de ligne LF et la présence de Python 3. Contrôler le JSON avec `python3 -m json.tool server_config.json`.
- **Partie introuvable** — vérifier la valeur effective de `SAVE_DIR`, le montage du volume et les droits en écriture avant de créer une nouvelle partie.

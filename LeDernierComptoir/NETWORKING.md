# Réseau — Le Dernier Comptoir

Protocole multijoueur : 1 à 4 joueurs, serveur autoritaire, ENet (UDP). Les API et les systèmes cités sont décrits dans [ARCHITECTURE.md](ARCHITECTURE.md). Le déploiement pas à pas est dans [SERVER_DEPLOYMENT.md](SERVER_DEPLOYMENT.md).

---

## 1. Modes de jeu

| Mode | Autorité | `MultiplayerPeer` | `peer_id` local |
|---|---|---|---|
| Solo | le jeu lui-même | `OfflineMultiplayerPeer` | 1 |
| Hôte (LAN ou Internet) | le jeu de l'hôte | `ENetMultiplayerPeer.create_server()` | 1 |
| Client | le serveur distant | `ENetMultiplayerPeer.create_client()` | attribué par ENet, supérieur à 1 |
| Serveur dédié | le serveur headless | `ENetMultiplayerPeer.create_server()` | 1, sans joueur |

**Règle absolue : le solo utilise le chemin du serveur.** `CommandRouter.submit()` appelle directement `execute(1, …)` en solo et chez l'hôte, et passe par le réseau chez un client. Les validations, les verrous, les deltas et les signaux sont les mêmes. Une fonctionnalité qui marche en solo sans passer par `CommandRouter` est un bug.

En solo aucun port n'est ouvert et aucune connexion Internet n'est nécessaire.

---

## 2. Canaux

| Canal ENet | Mode | Sens | Contenu |
|---|---|---|---|
| 0 | fiable | les deux | poignée de main, refus, déconnexion, latence |
| 1 | fiable, ordonné | les deux | commandes, résultats, deltas, snapshot |
| 2 | non fiable, ordonné | les deux | position des joueurs, 20 Hz |
| 3 | non fiable, ordonné | serveur → clients | position des PNJ, 10 Hz |

Résultats, deltas et snapshots partagent le canal 1 **volontairement** : ENet ne garantit l'ordre qu'à l'intérieur d'un canal. Un client reçoit ainsi toujours le delta avant le résultat de sa commande, et le snapshot avant les deltas qui le suivent.

Les RPC sont portés par les autoloads `NetworkManager` et `CommandRouter`, dont le chemin est identique partout. `TransformSync` est un nœud enfant de `NetworkManager`.

```gdscript
# CommandRouter
@rpc("any_peer", "call_remote", "reliable", 1)
func _rpc_submit(request_id: int, cmd_type: String, payload: Dictionary) -> void
@rpc("authority", "call_remote", "reliable", 1)
func _rpc_result(request_id: int, cmd_type: String, result: Dictionary) -> void
@rpc("authority", "call_remote", "reliable", 1)
func _rpc_delta(revision: int, system_id: String, delta: Dictionary) -> void
@rpc("authority", "call_remote", "reliable", 1)
func _rpc_snapshot_chunk(index: int, count: int, raw_size: int, chunk: PackedByteArray) -> void

# NetworkManager
@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_hello(info: Dictionary) -> void
@rpc("authority", "call_remote", "reliable", 0)
func _rpc_welcome(info: Dictionary) -> void
@rpc("authority", "call_remote", "reliable", 0)
func _rpc_refuse(code: String) -> void
@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_ready(revision: int) -> void

# TransformSync
@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _rpc_player_input(sequence: int, position: Vector3, yaw: float, pitch: float, flags: int) -> void
@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_player_states(states: Array) -> void
@rpc("authority", "call_remote", "unreliable_ordered", 3)
func _rpc_npc_states(ids: PackedStringArray, data: PackedFloat32Array) -> void
```

Dans un RPC `any_peer`, l'expéditeur est **toujours** `multiplayer.get_remote_sender_id()`. Ne jamais lire un `peer_id` dans le contenu du message.

---

## 3. Commandes

### 3.1 Traitement

Le client génère un `request_id` croissant, puis envoie la commande. Le serveur applique ces étapes dans l'ordre et s'arrête au premier refus :

| # | Contrôle | Code en cas d'échec |
|---|---|---|
| 1 | Le joueur a fini son chargement | `ERR_NOT_CONNECTED` |
| 2 | Au plus 30 commandes par seconde et par joueur | `ERR_RATE_LIMITED` |
| 3 | `request_id` déjà traité : renvoyer **le résultat mémorisé**, sans réexécuter | résultat d'origine |
| 4 | `CommandTypes.validate_payload()` : champs, types, `NaN`, tailles | `ERR_INVALID_CMD`, `ERR_INVALID_PAYLOAD` |
| 5 | Commande réservée à l'administrateur (§3.4) | `ERR_UNAUTHORIZED` |
| 6 | Distance entre le joueur et la cible, si la commande est physique | `ERR_OUT_OF_RANGE` |
| 7 | Verrou de la cible (§4) | `ERR_LOCKED` |
| 8 | Règles du système propriétaire | code propre à la règle |

Ensuite : le système modifie son état, `publish_delta()` diffuse le changement, le résultat repart vers l'expéditeur.

- Le serveur mémorise les 64 derniers résultats de chaque joueur (étape 3).
- La distance maximale est `INTERACTION_RANGE + INTERACTION_RANGE_TOLERANCE`, mesurée avec la position **connue du serveur**.
- Une commande valide sans système pour la traiter, ou une réponse mal formée d'un système, donne `ERR_INTERNAL` et une ligne `error` dans le journal : c'est toujours un bug.
- Sans réponse après 5 s, le client termine la commande avec `ERR_TIMEOUT`. Il ne la renvoie pas sous un autre `request_id`.
- L'UI n'anticipe jamais un gain d'argent ni un mouvement de stock. Elle peut jouer tout de suite un son ou une animation.

### 3.2 Réponse

```gdscript
{"ok": bool, "code": String, "data": Dictionary, "revision": int}
```

| Champ | Sens |
|---|---|
| `ok` | la commande a été appliquée |
| `code` | `"OK"` ou une constante `GameConstants.ERR_*` |
| `data` | résultat utile, ou détail du refus ; `{}` par défaut |
| `revision` | révision du monde après la commande ; `-1` en cas de refus ou si rien n'a changé |

Le client reçoit `EventBus.command_completed(request_id, cmd_type, result)`. En cas de refus, `command_rejected(request_id, cmd_type, code)` suit.

### 3.3 Table des commandes

Champs obligatoires, puis champs facultatifs suivis de `?`. Tout champ inconnu est refusé. Un `int` est accepté à la place d'un `float`, jamais l'inverse. Constante GDScript : `CommandTypes.CMD_` suivi du nom en majuscules.

Codes possibles pour toutes les commandes et non répétés : ceux des étapes 1 à 5, et `ERR_NOT_FOUND` quand un identifiant n'existe pas.

◆ : commande physique, distance contrôlée. ★ : réservée à l'administrateur.

**Service et caisse**

| Commande | Payload | Système | Effet | `data` si `OK` | Refus propres |
|---|---|---|---|---|---|
| `interact_station` ◆ | `station_id: String`<br>`action: String`<br>`product_id?: String`<br>`quantity?: int` | `players` | Utiliser une station | `item_id?` | `ERR_STATION_BROKEN`, `ERR_INSUFFICIENT_STOCK`, `ERR_HANDS_FULL` |
| `prepare_drink` ◆ | `station_id: String`<br>`product_id: String` | `maintenance` | Lancer une préparation | `duration_sec` | `ERR_STATION_BROKEN`, `ERR_STATION_BUSY`, `ERR_INSUFFICIENT_STOCK` |
| `serve_customer` ◆ | `customer_id: String`<br>`item_id?: String` | `customers` | Donner l'objet tenu | `product_id`, `order_complete` | `ERR_HANDS_EMPTY`, `ERR_WRONG_STATE` |
| `checkout_customer` ◆ | `customer_id: String`<br>`phase?: String`<br>`change_given?: float` | `customers` | Encaisser | `total`, `tip`, `change_due` | `ERR_WRONG_STATE`, `ERR_AGE_CHECK_REQUIRED`, `ERR_ALREADY_DONE` |
| `age_check` ◆ | `customer_id: String`<br>`approved: bool` | `customers` | Accepter ou refuser la vente | `was_correct` | `ERR_WRONG_STATE`, `ERR_AGE_REFUSED` |

**Objets et stocks**

| Commande | Payload | Système | Effet | `data` si `OK` | Refus propres |
|---|---|---|---|---|---|
| `pickup_item` ◆ | `item_id: String` | `players` | Prendre un objet ou un carton | `item` | `ERR_HANDS_FULL` |
| `drop_item` ◆ | `position: Vector3`<br>`item_id?: String`<br>`target_id?: String` | `players` | Poser, ou jeter dans `target_id` | `item_id` | `ERR_HANDS_EMPTY`, `ERR_CELL_BLOCKED` |
| `stock_shelf` ◆ | `station_id: String`<br>`product_id: String`<br>`quantity: int` | `players` | Réserve ou carton tenu → rayon | `moved`, `quantity` | `ERR_INSUFFICIENT_STOCK`, `ERR_CAPACITY_FULL` |
| `receive_crate` ◆ | `crate_id: String` | `players` | Ranger un carton en réserve | `product_id`, `quantity` | `ERR_CAPACITY_FULL`, `ERR_ALREADY_DONE` |
| `set_reorder_threshold` | `product_id: String`<br>`threshold: int` | `inventory` | Seuil d'alerte et de commande auto | `threshold` | `ERR_INVALID_PAYLOAD` |

**Gestion**

| Commande | Payload | Système | Effet | `data` si `OK` | Refus propres |
|---|---|---|---|---|---|
| `set_price` | `product_id: String`<br>`price: float` | `economy` | Changer un prix de vente | `price` | `ERR_INVALID_PAYLOAD` |
| `order_supplier` | `supplier_id: String`<br>`items: Dictionary` | `suppliers` | Commander et payer | `order_id`, `total`, `eta_sec` | `ERR_INSUFFICIENT_FUNDS`, `ERR_INVALID_PAYLOAD` |
| `report_discrepancy` | `order_id: String`<br>`counted: Dictionary` | `suppliers` | Signaler une erreur de livraison | `refund` | `ERR_ALREADY_DONE`, `ERR_WRONG_STATE` |
| `pay_debt` | `amount: float` | `economy` | Rembourser | `remaining` | `ERR_INSUFFICIENT_FUNDS`, `ERR_ALREADY_DONE` |
| `buy_upgrade` | `upgrade_id: String` | `upgrades` | Acheter une amélioration | `upgrade_id`, `effects` | `ERR_INSUFFICIENT_FUNDS`, `ERR_PREREQ_MISSING`, `ERR_ALREADY_DONE` |
| `hire_employee` | `role: String` | `employees` | Embaucher | `employee` | `ERR_INSUFFICIENT_FUNDS`, `ERR_PREREQ_MISSING`, `ERR_CAPACITY_FULL` |
| `fire_employee` | `employee_id: String` | `employees` | Licencier | — | — |

**Construction et entretien**

| Commande | Payload | Système | Effet | `data` si `OK` | Refus propres |
|---|---|---|---|---|---|
| `place_furniture` | `furniture_id: String`<br>`cell_x: int`<br>`cell_z: int`<br>`rotation: int` | `construction` | Acheter et poser un meuble | `uid` | `ERR_INSUFFICIENT_FUNDS`, `ERR_PREREQ_MISSING`, `ERR_CELL_BLOCKED`, `ERR_NAV_BLOCKED`, `ERR_ZONE_FORBIDDEN` |
| `move_furniture` | `furniture_uid: String`<br>`cell_x: int`<br>`cell_z: int`<br>`rotation: int` | `construction` | Déplacer | — | `ERR_CELL_BLOCKED`, `ERR_NAV_BLOCKED`, `ERR_ZONE_FORBIDDEN` |
| `remove_furniture` | `furniture_uid: String` | `construction` | Revendre | `refund` | `ERR_WRONG_STATE` (stock dedans, station occupée) |
| `renovate_surface` | `surface_id: String`<br>`style_id: String` | `construction` | Changer un revêtement ou ouvrir une pièce | — | `ERR_INSUFFICIENT_FUNDS`, `ERR_PREREQ_MISSING` |
| `clean_spot` ◆ | `spot_id: String` | `maintenance` | Nettoyer | `cleanliness` | — |
| `repair_station` ◆ | `station_id: String` | `maintenance` | Réparer | `duration_sec`, `cost` | `ERR_WRONG_STATE`, `ERR_INSUFFICIENT_FUNDS` |

**Journée**

| Commande | Payload | Système | Effet | `data` si `OK` | Refus propres |
|---|---|---|---|---|---|
| `open_bar` | — | `day_cycle` | Ouvrir | — | `ERR_WRONG_STATE` |
| `close_bar` | — | `day_cycle` | Fermer aux nouveaux clients | — | `ERR_WRONG_STATE` |
| `next_day` | — | `day_cycle` | Quitter le bilan | `day` | `ERR_WRONG_STATE` |
| `set_day_duration` ★ | `seconds: float` | `day_cycle` | Durée des journées, dès la suivante | `seconds` | `ERR_INVALID_PAYLOAD` |
| `set_time_paused` ★ | `paused: bool` | `day_cycle` | Pause | — | `ERR_WRONG_STATE` |

**Narration et divers**

| Commande | Payload | Système | Effet | `data` si `OK` | Refus propres |
|---|---|---|---|---|---|
| `start_dialogue` ◆ | `villager_id: String`<br>`dialogue_id?: String` | `narrative` | Parler à un habitant | `dialogue_id`, `node_id` | `ERR_LOCKED`, `ERR_WRONG_STATE` |
| `dialogue_choice` | `dialogue_id: String`<br>`node_id: String`<br>`choice_id: String` | `narrative` | Choisir une réponse | `next` | `ERR_WRONG_STATE` |
| `read_letter` | `letter_id: String` | `narrative` | Lire une lettre | — | `ERR_PREREQ_MISSING` |
| `accept_quest` | `quest_id: String` | `quests` | Accepter une mission | — | `ERR_PREREQ_MISSING`, `ERR_ALREADY_DONE` |
| `resolve_event` | `event_id: String`<br>`choice_id: String` | `events` | Répondre à un événement | `outcome` | `ERR_ALREADY_DONE`, `ERR_INSUFFICIENT_FUNDS` |
| `place_virtual_race_ticket` | `race_id: String`<br>`horse_id: String`<br>`customer_id?: String` | `horse_races` | Enregistrer un ticket fictif | `ticket_id`, `price` | `ERR_WRONG_STATE`, `ERR_AGE_CHECK_REQUIRED` |
| `save_game` ★ | `slot?: String` | `SaveManager` | Sauvegarder | `slot` | `ERR_IO` |

Précisions :

- **`interact_station.action`** : `take` (prendre un produit, avec `product_id` et `quantity`), `use` (évier, poubelle), `watch` (télévision). Les autres usages ont leur propre commande.
- **`checkout_customer.phase`** : `begin` ouvre la caisse et prend le verrou, `confirm` encaisse, `cancel` libère. Sans `phase`, la commande vaut `confirm` et prend le verrou le temps de son exécution. `change_given` est la monnaie rendue ; absente, elle est considérée comme exacte.
- **`order_supplier.items`** et **`report_discrepancy.counted`** : `{product_id: quantité}`, quantités entières positives ou nulles, 64 lignes au plus.
- **`renovate_surface.surface_id`** : le champ `type` de la rénovation (`wall`, `floor`, `facade`, `lighting`, `room`). `style_id` est l'`id` de la rénovation.
- **`place_virtual_race_ticket`** : activité entièrement fictive. Le joueur enregistre le ticket d'un client et le bar touche une commission en monnaie du jeu. Aucun argent réel, aucun opérateur.

### 3.4 Administrateur

Certaines commandes affectent tout le monde. Elles sont réservées à l'administrateur de la session : le joueur local en solo, l'hôte en partie hébergée, et sur un serveur dédié le joueur connecté depuis le plus longtemps. S'il part, le rôle passe au suivant (`admin_changed`).

Un serveur dédié sauvegarde aussi tout seul. `set_time_paused` y est refusée (`ERR_WRONG_STATE`) tant que plusieurs joueurs sont connectés.

---

## 4. Concurrence

Le serveur traite les commandes **une par une**, sur le fil principal. Deux commandes simultanées ont donc toujours un ordre. Une commande vérifie puis modifie sans `await` entre les deux : c'est ce qui la rend atomique.

Un verrou n'est utile que pour une action qui **dure** entre deux commandes.

```gdscript
class_name LockTable
extends RefCounted

func acquire(key: String, peer_id: int, ttl_sec: float = GameConstants.LOCK_TTL_SEC) -> bool  # vrai si déjà à lui
func release(key: String, peer_id: int) -> void
func release_all(peer_id: int) -> void                               # à la déconnexion
func is_locked_for(key: String, peer_id: int) -> bool                # tenu par quelqu'un d'autre
func tick(delta: float) -> void                                      # expiration
```

| Ressource | Clé | Pris par | Libéré par |
|---|---|---|---|
| Encaissement | `checkout:<customer_id>` | `checkout_customer` (`begin`) | `confirm`, `cancel`, départ du client |
| Objet | `item:<item_id>` | `pickup_item`, durée de la commande | fin de la commande |
| Station | `station:<station_id>` | `prepare_drink`, `repair_station` | fin de la préparation ou de la réparation |
| Meuble | `furniture:<uid>` | `move_furniture`, durée de la commande | fin de la commande |
| Cellules | `cell:<x>,<z>` | placement, durée de la commande | fin de la commande |

Tous expirent après `LOCK_TTL_SEC` (15 s), sauf pour une station, où le verrou dure autant que l'action. Une déconnexion libère tout.

Garanties à tester (ticket T4-01) :

| Conflit | Résultat attendu |
|---|---|
| Deux joueurs encaissent le même client | un `OK` ; l'autre `ERR_LOCKED` ou `ERR_ALREADY_DONE` ; la caisse n'augmente qu'une fois |
| Deux joueurs ramassent le même objet | un `OK` ; l'autre `ERR_LOCKED` ou `ERR_NOT_FOUND` ; un seul objet existe |
| Deux meubles sur les mêmes cellules | un `OK` ; l'autre `ERR_CELL_BLOCKED` ; un seul débit |
| Deux commandes pour la dernière unité en stock | une réservation ; l'autre `ERR_INSUFFICIENT_STOCK` ; stock jamais négatif |
| Deux achats de la même amélioration | un `OK` ; l'autre `ERR_ALREADY_DONE` ; un seul débit |
| La même commande reçue deux fois | même résultat, un seul effet |

**Réservation de stock.** Quand un client commande, `InventorySystem.reserve()` retire l'unité du stock disponible sans la supprimer. Le service la consomme. L'abandon la libère. À tout moment : `disponible + réservé = quantité physique`.

---

## 5. Réplication

### 5.1 Révisions et deltas

`publish_delta(system_id, delta)` incrémente un compteur global, la **révision**, puis envoie `(revision, system_id, delta)` à tous les clients chargés.

- Un delta contient de **nouvelles valeurs absolues**, pas des différences : `{"cash": 514.6}` et non `{"cash_add": 2.2}`. Le réappliquer est sans danger.
- Le client applique la révision `n + 1` après `n`. Une révision déjà connue est ignorée. Un trou est anormal sur un canal fiable : journaliser en `error` et demander un nouveau snapshot.
- L'horloge est envoyée une fois par seconde. Le client interpole.
- Regrouper dans un seul delta les changements d'un même système pendant un tick.

### 5.2 Positions des joueurs

1. Le client déplace son personnage immédiatement et envoie sa position à 20 Hz (`PLAYER_SYNC_HZ`), seulement si elle a changé, avec un rappel chaque seconde.
2. Le serveur vérifie que les valeurs sont finies, que la position est dans `WORLD_BOUNDS` et hors des murs, et que la vitesse ne dépasse pas la vitesse de course de plus de 25 %. En cas d'écart, il renvoie la dernière position valide et le client s'y replace.
3. Le serveur rediffuse les positions de tous à 20 Hz.
4. Les autres clients affichent le personnage avec 100 ms de retard, en interpolant entre deux positions reçues. Au-delà de 3 m d'écart, ils le téléportent.

Les PNJ suivent le même principe à 10 Hz, du serveur vers les clients. Un client ne calcule aucun chemin. Un paquet perdu n'est pas renvoyé : le suivant le remplace.

### 5.3 Budget réseau

Objectif : moins de **32 Ko/s descendants par client**, à 4 joueurs et 15 PNJ. Estimation, à mesurer par le ticket T4-02 :

| Flux | Calcul | Débit |
|---|---|---|
| Joueurs | 3 autres × 20 Hz × environ 80 o | environ 5 Ko/s |
| PNJ | 15 × 10 Hz × environ 30 o | environ 5 Ko/s |
| Deltas | environ 10 par seconde × 150 o | environ 2 Ko/s |

Garder chaque paquet non fiable sous 1 200 octets : au-delà il est fragmenté, et la perte d'un fragment perd tout. Découper la liste des PNJ si nécessaire.

---

## 6. Connexion et arrivée en cours de partie

```text
 Client                                     Serveur
   │ ── connexion ENet ──────────────────────► │
   │ ── _rpc_hello {version, jeton, nom} ────► │ contrôle version, places, jeton
   │ ◄── _rpc_welcome  (ou _rpc_refuse) ────── │
   │ ◄── _rpc_snapshot_chunk × n ───────────── │ figé à la révision R
   │ ◄── _rpc_delta R+1, R+2 … ─────────────── │ dès la fin du snapshot
   │ charge la scène, applique, puis deltas    │
   │ ── _rpc_ready(R) ───────────────────────► │ crée le joueur, émet peer_joined
```

| Message | Contenu |
|---|---|
| `hello` | `protocol_version`, `game_version`, `data_hash`, `player_token`, `player_name` |
| `welcome` | `peer_id`, `admin_peer_id`, `is_reconnection`, `players` |

- `data_hash` est le SHA-256 des fichiers `res://data/*.json`, dans l'ordre alphabétique. Deux équilibrages différents ne peuvent pas jouer ensemble.
- Refus possibles : `ERR_VERSION_MISMATCH`, `ERR_SERVER_FULL`. Sans `hello` valide sous 5 s, le serveur coupe la connexion.
- Créer le serveur avec **deux places de plus** que `max_players` (`create_server(port, max_players + 2)`) et compter les joueurs dans `hello`. Sinon ENet refuse sans message et le joueur ne sait pas que la partie est pleine.
- `player_name` : 24 caractères au plus, sans caractère de contrôle ni BBCode.

### 6.1 `LateJoinSnapshot`

```gdscript
class_name LateJoinSnapshot
extends RefCounted

static func build(root: SimulationRoot, revision: int) -> Dictionary
static func apply(root: SimulationRoot, snapshot: Dictionary) -> void
static func to_chunks(snapshot: Dictionary) -> Array[PackedByteArray]
static func from_chunks(chunks: Array[PackedByteArray], raw_size: int) -> Dictionary   # {} si invalide
```

```gdscript
{"protocol_version": 1, "revision": 1284, "systems": {}, "players": [], "runtime": {}}
```

- `systems` vient de `WorldSerializer`, donc du même code que les sauvegardes.
- `runtime` contient ce qu'une sauvegarde omet : position des PNJ, préparations en cours, course en cours.
- Encodage : `var_to_bytes()`, compression ZSTD, morceaux de 16 Ko. Lire avec `bytes_to_var()`, **jamais** `bytes_to_var_with_objects()`.
- Taille décompressée limitée à 4 Mo : refuser un `raw_size` supérieur avant toute allocation.
- La partie continue pour les autres pendant le chargement. Au-delà de 30 s sans `_rpc_ready`, le serveur coupe la connexion.
- Après application, `snapshot_applied(revision)` demande à l'UI et au monde 3D de se reconstruire entièrement. `from_save_dict()` n'émettant rien, ce signal est le seul déclencheur.

### 6.2 Déconnexion et reconnexion

Un joueur est identifié par un **jeton**, pas par son `peer_id`, qui change à chaque connexion. Le jeton (128 bits aléatoires, `Crypto.generate_random_bytes(16)` en hexadécimal) est créé au premier lancement dans `user://player_identity.cfg`.

À la perte de connexion, le serveur :

1. libère les verrous et annule les préparations du joueur ;
2. pose son objet au sol, à sa dernière position. Rien n'est perdu ni bloqué ;
3. conserve sa fiche : nom, position, statistiques ;
4. transmet le rôle d'administrateur si besoin, puis émet `peer_left`.

Le client tente de revenir après 1, 2, 4, 8 puis 15 s (`connection_state_changed("reconnecting")`). Avec le même jeton, il retrouve sa fiche et reçoit un nouveau snapshot ; le serveur émet `peer_reconnected`. Pendant `RECONNECT_GRACE_SEC` (120 s), sa place lui est réservée. Ensuite il peut toujours revenir, s'il reste une place.

- Un jeton déjà connecté remplace l'ancienne connexion : le serveur coupe l'ancienne. C'est le cas d'un client planté dont ENet n'a pas encore détecté la perte.
- Une commande sans réponse au moment de la coupure se termine en `ERR_TIMEOUT`. Le snapshot indique si elle a été appliquée.
- Si l'hôte quitte, le serveur sauvegarde, puis prévient les clients (`session_ended("server_closed")`). Il n'y a pas de migration d'hôte.

---

## 7. Serveur dédié

```bash
# Binaire exporté
./LeDernierComptoirServer.x86_64 --headless -- --server --port=7777 --save-dir=/data/saves --max-players=4

# Depuis les sources
"$GODOT_BIN" --headless --path LeDernierComptoir/game -- --server --port=7777 --save-dir=./saves --max-players=4
```

Les options du jeu se placent **après `--`**. Celles de Godot (`--headless`, `--path`, `--quit-after`) se placent **avant**.

| Option | Défaut | Rôle |
|---|---|---|
| `--server` | — | démarre sans menu, UI ni son |
| `--port` | `7777` | port UDP, 1 à 65535 |
| `--save-dir` | `user://saves` | dossier des sauvegardes |
| `--max-players` | `4` | 1 à 4 |
| `--day-duration-sec` | valeur des données | durée d'une journée |
| `--autosave-interval-sec` | `60` | sauvegarde automatique |
| `--log-level` | `info` | `debug`, `info`, `warn`, `error`, `off` |
| `--app-log-file` | — | copie du journal dans un fichier |

- `ServerBootstrap` accepte **les deux écritures**, `--port=7777` et `--port 7777` : `run_dedicated_server.sh` utilise la seconde. Il lit `OS.get_cmdline_user_args()`.
- Une valeur invalide ou un port occupé arrête le processus avec le code 1 et un message `error`. Pas de valeur de remplacement silencieuse.
- Au démarrage, le serveur charge l'emplacement `server`, sinon il crée une partie. Si le fichier existe mais est illisible, il **s'arrête** au lieu de l'écraser.
- Sans joueur, la simulation est en pause : l'argent et le stock ne bougent pas.
- Il journalise `Server ready` avec le port lorsqu'il accepte les connexions. Les tests attendent cette ligne.
- **Arrêt.** Godot ne garantit pas de pouvoir exécuter du code sur `SIGTERM`. La protection contre la perte de données est la sauvegarde automatique : au pire, `--autosave-interval-sec` de jeu est perdu. À mesurer par le ticket T4-03.

---

## 8. LAN et Internet

| Situation | Marche à suivre |
|---|---|
| LAN | l'hôte autorise le port UDP 7777 dans son pare-feu ; les autres saisissent son adresse locale (`192.168.x.x`) |
| Internet, hôte chez lui | rediriger le port UDP 7777 de la box vers son ordinateur, puis donner son adresse publique |
| Internet, serveur dédié | ouvrir UDP 7777 sur la machine et chez l'hébergeur |
| Adresse partagée (CGNAT, 4G) | impossible d'héberger directement : utiliser un serveur dédié ou un VPN |

- L'écran « Rejoindre » accepte une adresse IPv4, IPv6 ou un nom de domaine, et un port.
- **ENet utilise UDP.** Ouvrir le port en TCP ne sert à rien.
- Un test en `localhost` ou en LAN ne valide pas Internet. Le rapport de test distingue ces cas et marque « non vérifié » ce qui n'a pas été exécuté.
- Hors MVP : découverte automatique en LAN, UPnP, relais, Steam.

### 8.1 Conditions dégradées

Le jeu doit rester jouable avec 150 ms d'aller-retour, 30 ms de gigue et 2 % de pertes. Le ticket T4-03 le vérifie avec un simulateur (`tc netem` sous Linux, Network Link Conditioner sous macOS).

---

## 9. Sécurité

- Tout ce qui vient d'un client est suspect : type, taille, bornes, distance, droits et fréquence sont contrôlés (§3.1).
- `SceneMultiplayer.allow_object_decoding` reste à `false` : le décodage d'objets permettrait d'exécuter du code.
- Le jeton de reconnexion fait office de mot de passe : jamais diffusé aux autres joueurs, jamais journalisé, stocké sous forme de SHA-256.
- Après 20 messages invalides en une minute, le serveur déconnecte le joueur (`kicked`).
- **Limite connue :** le trafic ENet n'est pas chiffré. Un observateur du réseau peut lire le jeton. Le risque se limite à une usurpation de place dans une partie. Godot propose DTLS pour ENet ; à étudier après le MVP. D'ici là, ne partager l'adresse qu'avec des personnes de confiance.
- Pas de mot de passe de partie dans le MVP.

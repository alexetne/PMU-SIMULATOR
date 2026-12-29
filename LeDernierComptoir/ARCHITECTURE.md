# Architecture — Le Dernier Comptoir

Document de référence des développeurs. Il fixe **où va le code**, **qui possède quel état** et **par quelles fonctions les modules se parlent**.

- Protocole réseau et liste des commandes : [NETWORKING.md](NETWORKING.md)
- Phases et critères de passage : [ROADMAP.md](ROADMAP.md) — tickets : [BACKLOG.md](BACKLOG.md)

**Statut des contrats.** Les six scripts décrits en §4 existent et sont testés. Les autres API (§7 à §9) sont des contrats : le ticket propriétaire les implémente avec ces noms et ces types. Pour changer un contrat, modifier d'abord ce document, dans le même commit que le code, et prévenir l'orchestrateur.

---

## 1. Principes

1. **Un seul chemin de simulation.** Le solo est un serveur local sans réseau (`peer_id = 1`). Aucun code de jeu ne teste « suis-je en solo ? ».
2. **Le serveur décide.** Un client envoie une commande et attend le résultat. Il ne modifie jamais l'état partagé lui-même.
3. **Un état, un propriétaire.** Chaque donnée appartient à un seul système (§7.2). Les autres la lisent par son API.
4. **La simulation ignore le rendu.** Un système fonctionne en `--headless`, sans caméra, ni UI, ni animation.
5. **Les valeurs d'équilibrage sont dans `res://data/*.json`.** `GameConstants` ne contient que des identifiants, des limites techniques et la convention spatiale.

```text
 Entrées joueur / UI
        │ CommandRouter.submit(cmd, payload)
        ▼
 CommandRouter ── RPC (client distant) ──► CommandRouter du serveur
        │                                        │ validation, idempotence, droits
        │ appel direct (solo ou hôte)            ▼
        └───────────────────────────────► SimSystem.handle_command()
                                                 │ modifie son état
                                                 ▼
                                   CommandRouter.publish_delta()
                                     │                    │
                          EventBus (serveur)     RPC fiable vers les clients
                                     │                    ▼
                                     │          SimSystem.apply_delta()
                                     ▼                    ▼
                              UI, audio, 3D ◄──── EventBus (client)
```

---

## 2. Arborescence et responsabilités

Racine du code : `LeDernierComptoir/game/scripts/`. Les tests sont hors du projet Godot, dans `LeDernierComptoir/tests/`, pour ne pas être exportés.

| # | Dossier | Responsabilité | Fichiers attendus |
|---|---|---|---|
| 1 | `core` | Constantes, bus, logs, données, types de commandes, FSM, réglages graphiques | `game_constants.gd`, `event_bus.gd`, `app_logger.gd`, `data_loader.gd`, `command_types.gd`, `state_machine.gd`, `graphics_settings.gd` |
| 2 | `simulation` | Classe de base des systèmes, orchestration du tick, horloge, entretien, courses fictives | `sim_system.gd`, `simulation_root.gd`, `day_cycle_system.gd`, `maintenance_system.gd`, `horse_race_system.gd` |
| 3 | `world` | Scène du bar, stations 3D, grille de navigation, états visuels, optimisation | `bar_world.gd`, `station_node.gd`, `floor_navigation_grid.gd`, `visual_tier_applier.gd`, `performance_optimizer.gd` |
| 4 | `player` | Contrôleur première personne, visée, objet tenu, état serveur des joueurs | `player_controller.gd`, `interaction_controller.gd`, `held_item_view.gd`, `player_system.gd` |
| 5 | `networking` | Session ENet, routage des commandes, verrous, transforms, snapshots | `network_manager.gd`, `command_router.gd`, `lock_table.gd`, `transform_sync.gd`, `late_join_snapshot.gd`, `server_bootstrap.gd` |
| 6 | `economy` | Trésorerie, dette, prix, réputation, bilan, améliorations | `economy_system.gd`, `upgrade_system.gd` |
| 7 | `inventory` | Réserve, rayons, cartons, objets posés, réservations, péremption | `inventory_system.gd` |
| 8 | `customers` | Besoins, file, commande, satisfaction, encaissement | `customer_system.gd`, `customer_brain.gd` |
| 9 | `npc` | Corps, déplacement et animation communs aux clients et employés | `npc_mover.gd`, `npc_body.gd` |
| 10 | `employees` | Embauche, tâches automatiques, salaires | `employee_system.gd`, `employee_brain.gd` |
| 11 | `suppliers` | Commandes, livraisons, erreurs, réclamations | `supplier_system.gd` |
| 12 | `construction` | Placement, déplacement, revente, rénovations, pièces | `construction_system.gd`, `build_mode_controller.gd` |
| 13 | `quests` | Missions et objectifs | `quest_system.gd` |
| 14 | `events` | Événements aléatoires et leurs choix | `game_event_system.gd` |
| 15 | `narrative` | Dialogues, lettres, relations, chapitres | `narrative_system.gd` |
| 16 | `save_system` | Fichiers, sérialisation du monde, migrations | `save_manager.gd`, `world_serializer.gd`, `save_migrator.gd` |
| 17 | `audio` | Bus audio, effets, ambiances | `audio_manager.gd` |
| 18 | `ui` | Menus, HUD, panneaux, bilan | `hud.gd`, `main_menu.gd`, un script par panneau |
| 19 | `localization` | Langue active, traductions | `localization_manager.gd` |
| 20 | `tests` | Tests automatisés (`LeDernierComptoir/tests/`) | `test_*.gd`, `test_multiplayer_4p.sh`, `mp_harness_peer.gd` |

### 2.1 Dépendances autorisées

Une couche ne dépend que des couches situées au-dessus d'elle dans ce tableau.

| Couche | Dossiers |
|---|---|
| 1. Socle | `core` |
| 2. Services | `localization`, `audio`, `save_system`, `networking` |
| 3. Simulation | `simulation`, `economy`, `inventory`, `suppliers`, `construction`, `customers`, `employees`, `events`, `quests`, `narrative`, `player/player_system.gd`, `npc/npc_mover.gd`, `world/floor_navigation_grid.gd` |
| 4. Présentation | `world`, `player`, `npc/npc_body.gd`, `ui` |

- La simulation n'importe jamais `ui`, ni une scène 3D.
- Les services de la couche 2 connaissent `SimSystem` et `SimulationRoot` **uniquement** par leur interface (§7.1).
- Deux systèmes qui ont besoin l'un de l'autre : l'un appelle, l'autre réagit par `EventBus`. Jamais deux appels croisés.

---

## 3. Autoloads

Ordre exact à déclarer dans `project.godot`. Un autoload peut utiliser ceux qui le précèdent, jamais ceux qui le suivent.

| Ordre | Nom | Script | Dépend de |
|---|---|---|---|
| 1 | `AppLogger` | `res://scripts/core/app_logger.gd` | — |
| 2 | `EventBus` | `res://scripts/core/event_bus.gd` | — |
| 3 | `DataLoader` | `res://scripts/core/data_loader.gd` | `AppLogger` |
| 4 | `GraphicsSettings` | `res://scripts/core/graphics_settings.gd` | — |
| 5 | `LocalizationManager` | `res://scripts/localization/localization_manager.gd` | `AppLogger`, `EventBus` |
| 6 | `AudioManager` | `res://scripts/audio/audio_manager.gd` | `AppLogger`, `EventBus` |
| 7 | `SaveManager` | `res://scripts/save_system/save_manager.gd` | `AppLogger`, `EventBus`, `DataLoader` |
| 8 | `NetworkManager` | `res://scripts/networking/network_manager.gd` | `AppLogger`, `EventBus` |
| 9 | `CommandRouter` | `res://scripts/networking/command_router.gd` | tous les précédents |

```ini
[autoload]
AppLogger="*res://scripts/core/app_logger.gd"
EventBus="*res://scripts/core/event_bus.gd"
DataLoader="*res://scripts/core/data_loader.gd"
GraphicsSettings="*res://scripts/core/graphics_settings.gd"
LocalizationManager="*res://scripts/localization/localization_manager.gd"
AudioManager="*res://scripts/audio/audio_manager.gd"
SaveManager="*res://scripts/save_system/save_manager.gd"
NetworkManager="*res://scripts/networking/network_manager.gd"
CommandRouter="*res://scripts/networking/command_router.gd"
```

- N'enregistrer un autoload que lorsque son script existe : en Phase 0, seulement les quatre premiers.
- Un script d'autoload n'a **pas** de `class_name` identique à son nom d'autoload.
- Pas de dixième autoload sans décision d'architecture. Les systèmes de jeu sont des nœuds de la scène.

---

## 4. Scripts du socle

### 4.1 `GameConstants` (`class_name`)

Identifiants, codes de résultat, géométrie et fonctions pures. Les plus utiles :

```gdscript
static func world_to_cell(position: Vector3) -> Vector2i
static func cell_to_world(cell: Vector2i) -> Vector3                # centre de la cellule
static func cell_to_key(cell: Vector2i) -> String                  # "x,z" pour JSON
static func key_to_cell(key: String, fallback := Vector2i.MAX) -> Vector2i
static func get_footprint(cell: Vector2i, size: Vector2i, rotation: int) -> Rect2i
static func get_footprint_center(footprint: Rect2i) -> Vector3
static func is_cell_in_bounds(cell: Vector2i) -> bool
static func is_structural_cell(cell: Vector2i) -> bool             # mur ou hors zone
static func get_zone_at(position: Vector3) -> String
static func is_placement_allowed(placement: String, zone_id: String) -> bool
static func round_money(amount: float) -> float
```

> **Piège.** `OK`, `ERR_LOCKED` ou `ERR_UNAUTHORIZED` existent aussi comme entiers globaux dans Godot. Toujours écrire `GameConstants.ERR_LOCKED`. Sans préfixe, on compare un `String` à un `int`.

### 4.2 `AppLogger` (autoload)

```gdscript
func debug(module: String, message: String, context: Dictionary = {}) -> void
func info(module: String, message: String, context: Dictionary = {}) -> void
func warn(module: String, message: String, context: Dictionary = {}) -> void
func error(module: String, message: String, context: Dictionary = {}) -> void
func get_recent_logs(count: int = 50) -> Array[Dictionary]          # du plus ancien au plus récent
func set_min_level_by_name(level_name: String) -> bool
func enable_file_output(path: String) -> bool
signal entry_logged(entry: Dictionary)
```

`entry` : `{timestamp, ticks_msec, level, module, message, context}`. Les 500 dernières entrées sont conservées.

### 4.3 `DataLoader` (autoload)

```gdscript
func reload_all(data_dir: String = "res://data/") -> bool
func validate_schemas() -> Array[String]                            # vide = données valides
func is_valid() -> bool
func has_file(file_key: String) -> bool
func get_errors() -> Array[String]
func get_warnings() -> Array[String]

func get_product(id: String) -> Dictionary
func get_all_products() -> Array[Dictionary]
func get_products_by_category(category: String) -> Array[Dictionary]
func get_supplier(id: String) -> Dictionary
func get_all_suppliers() -> Array[Dictionary]
func get_upgrade(id: String) -> Dictionary
func get_all_upgrades() -> Array[Dictionary]
func get_furniture(id: String) -> Dictionary
func get_all_furniture() -> Array[Dictionary]
func get_renovation(id: String) -> Dictionary
func get_all_renovations() -> Array[Dictionary]
func get_customer_profile(id: String) -> Dictionary                 # archétype ou habitant
func get_customer_archetypes() -> Array[Dictionary]
func get_villager(id: String) -> Dictionary
func get_villagers() -> Array[Dictionary]
func get_economy_balance() -> Dictionary                            # fichier entier
func get_horse_races() -> Dictionary                                # fichier entier
func get_horse(id: String) -> Dictionary
func get_events() -> Array[Dictionary]
func get_event(id: String) -> Dictionary
func get_dialogues() -> Array[Dictionary]
func get_dialogue(id: String) -> Dictionary
func get_letters() -> Array[Dictionary]
func get_letter(id: String) -> Dictionary
func get_quests() -> Array[Dictionary]
func get_quest(id: String) -> Dictionary
```

- Un identifiant inconnu renvoie `{}`. Tester avec `is_empty()`.
- Les entrées sont **en lecture seule**. Pour en modifier une : `entry.duplicate(true)`.
- JSON transforme tous les nombres en `float`. `DataLoader` reconvertit les champs entiers déclarés dans `COLLECTIONS`, ainsi que `starting_inventory` et `starting_furniture`. Les autres entiers imbriqués restent des `float` : les entourer de `int()`.
- `dialogues.json` et `quests.json` sont facultatifs : leur absence produit un avertissement. Les huit autres fichiers sont obligatoires : leur absence produit une erreur, sans arrêter le jeu.

Format attendu des deux fichiers narratifs (ticket T5-01) :

```json
{"schema_version": 1,
 "dialogues": [{"id": "gerard_intro", "speaker_id": "gerard", "conditions": {},
   "nodes": [{"id": "start", "text_key": "DLG_GERARD_INTRO_START", "text_fr": "…",
     "choices": [{"id": "coffee", "label_key": "…", "label_fr": "…", "next": "", "effects": {}}]}]}],
 "letters": [{"id": "letter_1", "title_fr": "…", "body_fr": "…", "unlock": {}}]}
```

```json
{"schema_version": 1,
 "quests": [{"id": "first_coffee", "name_key": "…", "title_fr": "…", "description_fr": "…",
   "chapter_id": "chapter_1", "prerequisites": [],
   "objectives": [{"id": "serve", "type": "serve_product", "target_id": "espresso_vallee", "count": 3}],
   "rewards": {"cash": 30.0, "reputation": 1.0}}]}
```

Un `next` vide termine le dialogue. `effects` utilise les mêmes clés que `events.json` : `cash`, `reputation`, `satisfaction`, `relationship`.

### 4.4 `CommandTypes` (`class_name`)

```gdscript
static func is_valid(cmd_type: String) -> bool
static func is_admin_only(cmd_type: String) -> bool
static func get_all() -> Array[String]
static func get_required_fields(cmd_type: String) -> Array[String]
static func get_optional_fields(cmd_type: String) -> Array[String]
static func validate_payload(cmd_type: String, payload: Dictionary) -> Dictionary
static func make_result(ok: bool, code: String, data: Dictionary = {}, revision: int = -1) -> Dictionary
```

### 4.5 `StateMachine` (`class_name`)

```gdscript
signal state_changed(previous_state: String, new_state: String, ctx: Dictionary)
var current_state: String                                            # lecture seule
var time_in_state: float                                             # lecture seule
func add_state(state: String, callbacks: Dictionary = {}) -> void    # enter(ctx), exit(next_state), tick(delta)
func add_states(definitions: Dictionary) -> void
func set_allowed_transitions(from_state: String, to_states: Array[String]) -> void
func has_state(state: String) -> bool
func can_change_to(next_state: String) -> bool
func change_state(next_state: String, ctx: Dictionary = {}) -> bool
func tick(delta: float) -> void
func restore_state(state: String, elapsed: float = 0.0) -> bool      # chargement, sans callback ni signal
```

- L'ordre d'une transition est toujours : `exit` de l'ancien état, `state_changed`, puis `enter` du nouveau.
- `change_state()` appelé depuis un callback est mis en attente, puis appliqué juste après.
- `tick()` n'est pas automatique : le système propriétaire l'appelle.
- C'est un `Node` : l'ajouter à l'arbre ou appeler `free()`.

---

## 5. Convention spatiale

**Axes.** Y vers le haut, unité le mètre, sol fini à Y = 0. La rue est côté +Z, la réserve côté −Z. En entrant dans le bar on regarde vers −Z, l'avant par défaut d'un nœud Godot.

| Zone | Constante | X | Z | Taille |
|---|---|---|---|---|
| Salle principale | `ZONE_BAR` | [−6, 6] | [−5, 5] | 12 × 10 m |
| Réserve | `ZONE_RESERVE` | [−6, 0] | [−10, −5] | 6 × 5 m |
| Sanitaires | `ZONE_RESTROOM` | [0, 3] | [−8, −5] | 3 × 3 m |
| Terrasse | `ZONE_TERRACE` | [−6, 6] | [5, 9] | 12 × 4 m |
| Rue et trottoir | `ZONE_STREET` | [−14, 14] | [9, 15] | 28 × 6 m |

```text
 Z=-10 ┌───────────────┐
       │    RÉSERVE    │
 Z=-8  │  étagères     ├───────┐
       │  livraisons   │  WC   │
 Z=-5  ├────[porte]────┴─[p.]──┴────────────┐
       │ café   évier frigo tabac    TV     │
       │        (côté personnel)     rayon  │
 Z=-2.5│▓▓▓▓▓▓▓▓ COMPTOIR ▓▓▓▓      presse  │
       │            file ↓                  │
       │  table 3   d'attente      table 1  │
       │                           table 2  │
 Z=5   ├────────────[ ENTRÉE ]──────────────┤
       │              TERRASSE              │
 Z=9 ──┴────────────────────────────────────┴──
                  TROTTOIR ET RUE
 Z=15 ─────────────────────────────────────────
      X=-6            X=0                 X=6
```

### 5.1 Grille

- Cellule de 0,5 m. `Vector2i.x` correspond à X, `Vector2i.y` correspond à **Z**.
- Région : `GameConstants.GRID_REGION = Rect2i(-28, -20, 56, 50)`, soit X [−14, 14] et Z [−10, 15].
- La cellule `(0, 0)` couvre X [0 ; 0,5[ et Z [0 ; 0,5[. Son centre est `(0,25 ; 0 ; 0,25)`.

### 5.2 Murs et portes

`AStarGrid2D` bloque des cellules, pas des arêtes. Un mur posé exactement entre deux cellules laisserait passer les PNJ. **Chaque mur occupe donc une bande d'une cellule, à l'extérieur de la salle principale** (`WALL_BANDS`).

| Mur | Bande pleine | Ouverture (`DOORS`) |
|---|---|---|
| Façade | Z [5 ; 5,5], X [−6, 6] | `door_main` : X [−1, 1] |
| Salle / réserve | Z [−5,5 ; −5], X [−6, 0] | `door_reserve` : X [−4, −3] |
| Salle / sanitaires | Z [−5,5 ; −5], X [0, 3] | `door_restroom` : X [1, 2] |
| Réserve / sanitaires | X [0 ; 0,5], Z [−8, −5] | aucune |

Le mur 3D (0,2 m d'épaisseur, 3 m de haut) se place **dans** sa bande, contre la salle. Le volume visible de la salle reste ainsi 12 × 10 m. Les limites extérieures n'ont pas de bande : hors zone, une cellule est déjà pleine.

### 5.3 Meubles

- `cell` est toujours le coin de l'emprise ayant le plus petit X et le plus petit Z, **quelle que soit la rotation**.
- `rotation` compte des quarts de tour. Face utile : 0 = +Z, 1 = +X, 2 = −Z, 3 = −X. Dans Godot : `rotation.y = rotation * PI / 2`.
- Une rotation impaire échange largeur et profondeur. Utiliser `get_footprint()`.
- L'origine d'un modèle `.glb` est au centre de son emprise, à la base, face utile vers +Z. Sa position est `get_footprint_center()` ; ajouter `elevation` en Y si elle est définie.

### 5.4 Implantation de départ

`DEFAULT_STATIONS`, `DEFAULT_CHAIRS` et `DEFAULT_COUNTER_CELLS` donnent la position de chaque équipement d'une nouvelle partie. Le monde 3D et la simulation lisent ces tableaux : **ne recopier aucune coordonnée**. Les quantités correspondent à `starting_furniture` de `economy_balance.json`.

Autres repères : `PLAYER_SPAWNS`, `STREET_SPAWNS`, `DELIVERY_DROP_POINT`, `QUEUE_HEAD` et `QUEUE_SPACING` (la file s'étend vers +Z).

---

## 6. `FloorNavigationGrid`

`scripts/world/floor_navigation_grid.gd`, `class_name FloorNavigationGrid extends RefCounted`. Enveloppe un `AStarGrid2D`, sans `NavigationServer` ni maillage à précalculer. Le résultat est identique sur le serveur headless et chez les clients.

```gdscript
func setup() -> void                                                 # région, murs, portes
func set_cells_solid(area: Rect2i, is_solid: bool) -> void
func is_walkable(cell: Vector2i) -> bool
func find_path(from: Vector3, to: Vector3) -> PackedVector3Array     # centres de cellules, vide si impossible
func get_access_cell(footprint: Rect2i, from: Vector3) -> Vector2i   # cellule libre voisine atteignable, sinon Vector2i.MAX
func would_block(area: Rect2i, ignored_area: Rect2i = Rect2i()) -> bool
```

Réglages obligatoires :

```gdscript
grid.region = GameConstants.GRID_REGION
grid.cell_size = Vector2.ONE * GameConstants.CELL_SIZE
grid.offset = grid.cell_size / 2.0                                   # points au centre des cellules
grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES  # ne coupe pas les angles
grid.update()                                                        # avant set_point_solid()
```

Règles :

1. `setup()` rend pleine toute cellule pour laquelle `GameConstants.is_structural_cell()` est vrai, puis `DEFAULT_COUNTER_CELLS`.
2. `ConstructionSystem` est le seul à appeler `set_cells_solid()`, puis il émet `navigation_changed(region)`. Les PNJ dont le chemin traverse cette région le recalculent.
3. Une emprise peut couvrir plusieurs meubles superposés (télévision murale) : la grille compte les occupants par cellule au lieu de stocker un booléen.
4. `would_block()` simule le placement. Il est refusé (`ERR_NAV_BLOCKED`) si, depuis `STREET_SPAWNS[0]`, on n'atteint plus `QUEUE_HEAD`, `DELIVERY_DROP_POINT`, l'accès à une station ou une chaise. Il est aussi refusé si un joueur ou un PNJ occupe la zone.
5. Une pièce verrouillée garde sa porte pleine jusqu'à `room_unlocked`.

---

## 7. Systèmes de simulation

### 7.1 Contrat commun

```gdscript
class_name SimSystem
extends Node

var root: SimulationRoot                                             # affecté avant setup()

func get_system_id() -> String                                       # identifiant du tableau 7.2
func get_handled_commands() -> Array[String]
func setup() -> void                                                 # nouvelle partie, valeurs initiales
func tick(delta: float) -> void                                      # serveur seulement, 10 Hz
func handle_command(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary
func to_save_dict() -> Dictionary                                    # compatible JSON (§8.1)
func from_save_dict(data: Dictionary) -> void                        # n'émet aucun signal
func apply_delta(delta: Dictionary) -> void                          # client : met à jour puis émet EventBus
```

```gdscript
class_name SimulationRoot
extends Node

func get_system(system_id: String) -> SimSystem
func get_systems() -> Array[SimSystem]                               # ordre du tableau 7.2
func start_new_game() -> void
func is_authority() -> bool                                          # vrai en solo, hôte et serveur dédié
```

`SimulationRoot` est l'enfant `Simulation` de `scenes/world/BarWorld.tscn`. Il appelle `CommandRouter.bind_simulation(self)` dans `_ready()` et `unbind_simulation()` dans `_exit_tree()`. Il accumule `delta` et exécute les systèmes à pas fixe (`SIM_TICK_HZ`), uniquement si `is_authority()`.

Règles pour tous les systèmes :

- `handle_command()` **valide tout avant de modifier quoi que ce soit**. Un refus ne laisse aucun effet partiel.
- Tout changement d'état partagé, y compris dans `tick()`, passe par `CommandRouter.publish_delta(system_id, delta)`, puis émet les signaux.
- `apply_delta()` émet les mêmes signaux que le serveur, avec les mêmes arguments.
- Les signaux arrivent aussi chez les clients. Un système qui **réagit** à `EventBus` pour modifier l'état commence par `if not root.is_authority(): return`.
- Le hasard vient de `RandomNumberGenerator` propres au système, sauvegardés (§8.1). Pas de `randf()` global dans la simulation.

### 7.2 Propriété de l'état et ordre du tick

| Ordre | `system_id` | Classe | Possède | Peut appeler |
|---|---|---|---|---|
| 1 | `day_cycle` | `DayCycleSystem` | jour, heure, phase, pause, durée | `economy`, `customers` |
| 2 | `upgrades` | `UpgradeSystem` | améliorations achetées, modificateurs | `economy` |
| 3 | `economy` | `EconomySystem` | caisse, dette, prix, réputation, bilans | — |
| 4 | `inventory` | `InventorySystem` | stocks, cartons, objets, réservations, seuils | `upgrades` |
| 5 | `suppliers` | `SupplierSystem` | commandes, livraisons, litiges | `economy`, `inventory`, `upgrades` |
| 6 | `construction` | `ConstructionSystem` | meubles, surfaces, pièces, grille de navigation | `economy`, `upgrades` |
| 7 | `maintenance` | `MaintenanceSystem` | état des stations, taches, propreté, préparations en cours | `economy`, `inventory`, `upgrades` |
| 8 | `players` | `PlayerSystem` | fiches joueurs, objet tenu, position validée | `inventory`, `maintenance` |
| 9 | `customers` | `CustomerSystem` | clients, file, commandes, satisfaction, encaissement | `economy`, `inventory`, `maintenance`, `construction`, `upgrades`, `players` |
| 10 | `employees` | `EmployeeSystem` | employés, tâches | `economy`, `inventory`, `maintenance`, `customers`, `construction`, `upgrades` |
| 11 | `horse_races` | `HorseRaceSystem` | programme, course, tickets virtuels | `economy`, `customers`, `upgrades` |
| 12 | `events` | `GameEventSystem` | événements actifs | `economy`, `customers`, `maintenance`, `narrative` |
| 13 | `narrative` | `NarrativeSystem` | dialogues, lettres, relations, chapitres | `economy`, `customers` |
| 14 | `quests` | `QuestSystem` | missions, progression | `economy`, `narrative` |

« Peut appeler » concerne les méthodes qui **modifient**. La lecture est libre. Dans l'autre sens, écouter `EventBus`. Exemple : `economy` n'appelle pas `quests` ; `quests` écoute `checkout_completed`.

### 7.3 API publiques

Toutes les mutations ci-dessous s'exécutent côté serveur. Celles qui peuvent échouer renvoient le format `{ok, code, data, revision}`.

```gdscript
# DayCycleSystem
func get_day() -> int
func get_game_hour() -> float
func get_phase() -> String
func is_open() -> bool
func get_day_progress() -> float

# EconomySystem
func get_cash() -> float
func can_afford(amount: float) -> bool
func credit(amount: float, reason: String, context: Dictionary = {}) -> Dictionary
func debit(amount: float, reason: String, context: Dictionary = {}) -> Dictionary   # ERR_INSUFFICIENT_FUNDS
func get_debt() -> float
func get_price(product_id: String) -> float
func get_reputation() -> float
func change_reputation(delta: float, reason: String) -> void
func build_day_report() -> Dictionary

# UpgradeSystem
func has_upgrade(upgrade_id: String) -> bool
func get_modifier(key: String, default_value: float = 1.0) -> float
func has_flag(key: String) -> bool                                   # unlock_*, auto_*

# InventorySystem
func get_quantity(product_id: String, location: String) -> int
func get_total(product_id: String) -> int
func reserve(product_id: String, quantity: int, reservation_id: String) -> Dictionary
func consume_reservation(reservation_id: String) -> Dictionary
func release_reservation(reservation_id: String) -> void
func move_to_shelf(station_id: String, product_id: String, quantity: int) -> Dictionary
func add_crate(order_id: String, product_id: String, quantity: int) -> String
func spawn_item(item: Dictionary) -> String
func remove_item(item_id: String) -> bool

# SupplierSystem
func place_order(supplier_id: String, items: Dictionary) -> Dictionary
func get_pending_orders() -> Array[Dictionary]

# ConstructionSystem
func get_navigation() -> FloorNavigationGrid
func can_place(furniture_id: String, cell: Vector2i, rotation: int, ignored_uid: String = "") -> Dictionary
func get_furniture_list() -> Array[Dictionary]
func get_station_ids(station_type: String) -> Array[String]
func get_free_seat() -> Dictionary                                   # {} si complet

# MaintenanceSystem
func get_cleanliness() -> float
func is_station_usable(station_id: String) -> bool
func start_preparation(station_id: String, product_id: String, peer_id: int) -> Dictionary
func clean_spot(spot_id: String, peer_id: int) -> Dictionary
func break_down(station_id: String) -> void

# PlayerSystem
func get_player(peer_id: int) -> Dictionary
func get_position(peer_id: int) -> Vector3
func is_in_range(peer_id: int, target: Vector3) -> bool
func get_held_item(peer_id: int) -> Dictionary                       # {} = mains vides
func give_item(peer_id: int, item_id: String) -> Dictionary          # ERR_HANDS_FULL
func take_held_item(peer_id: int, item_id: String = "") -> Dictionary  # ERR_HANDS_EMPTY

# CustomerSystem
func get_customer(customer_id: String) -> Dictionary
func get_queue() -> Array[String]
func serve(customer_id: String, item_id: String, peer_id: int) -> Dictionary
func checkout(customer_id: String, peer_id: int, change_given: float = -1.0) -> Dictionary
func send_everyone_home() -> void
func change_satisfaction(delta: float) -> void

# EmployeeSystem
func get_employees() -> Array[Dictionary]

# NarrativeSystem
func get_relationship(villager_id: String) -> float
func change_relationship(villager_id: String, delta: float) -> void

# QuestSystem
func get_active_quests() -> Array[Dictionary]
```

`PlayerSystem` traite toutes les commandes qui remplissent ou vident les mains (`pickup_item`, `drop_item`, `stock_shelf`, `receive_crate`, `interact_station`), car lui seul possède l'objet tenu.

Les employés utilisent les mêmes méthodes que les joueurs (`serve`, `checkout`, `move_to_shelf`, `clean_spot`) avec `peer_id = 0`. Dans ce cas `item_id` désigne un objet posé sur une station, pas un objet tenu.

### 7.4 Modificateurs d'amélioration

`UpgradeSystem` fusionne les `effects` de toutes les améliorations possédées, puis applique les bornes `modifier_caps` de `economy_balance.json`.

| Forme de la clé | Fusion | Valeur sans amélioration |
|---|---|---|
| `*_mult` | produit | 1.0 |
| `*_bonus` | somme | 0.0 |
| `unlock_*`, `auto_*` | vrai si une seule est vraie | `false` |
| `visual_tier_*`, `tray_capacity` | maximum | 1 |

Sens des multiplicateurs : `*_time_mult` multiplie une **durée** (0,85 = plus rapide). `*_speed_mult` multiplie une **vitesse** : diviser la durée par cette valeur (1,25 = plus rapide).

### 7.5 Cycle d'une journée

| Phase | Entrée | Contenu |
|---|---|---|
| `preparation` | nouvelle partie ou `next_day` | commandes, rayons, travaux ; l'horloge attend l'ouverture |
| `open` | `open_bar` | l'horloge avance, les clients arrivent |
| `closing` | `close_bar` ou heure de fermeture | plus d'arrivée ; les clients présents terminent |
| `summary` | dernier client parti | charges, salaires, péremption, bilan, sauvegarde automatique |

Les heures d'ouverture et les durées minimale et maximale viennent de `day_cycle` dans `economy_balance.json`.

Le bilan (`day_ended.report`) contient : `{day, revenue, cost_of_goods, fixed_charges, wages, other_expenses, profit, customers_served, customers_lost, average_satisfaction, reputation, cleanliness, spoiled_value, cash, debt}`.

### 7.6 États d'un client

```text
entering ─► browsing ─► queueing ─► ordering ─► waiting_order ─► going_to_seat ─► consuming ─► paying
                                                     │                                          ▲ │
                                                     └────────── achat à emporter ──────────────┘ ▼
   patience épuisée, avant paiement ─► leaving_angry ─► gone          chatting (option) ─► leaving ─► gone
```

- `ordering` réserve le stock. `leaving_angry` libère la réservation et le verrou d'encaissement.
- Un produit avec `requires_age_check` bloque l'encaissement (`ERR_AGE_CHECK_REQUIRED`) jusqu'à `age_check`.

---

## 8. Sauvegardes

### 8.1 Règles

- Emplacement : `user://saves/<slot>.json`, ou `<save-dir>/<slot>.json` sur serveur dédié. `slot` ne contient que `[a-z0-9_-]` (32 caractères au plus) : refuser le reste évite d'écrire hors du dossier.
- Écriture sûre : écrire `<slot>.json.tmp`, relire et vérifier, renommer l'ancien fichier en `.bak`, puis renommer le `.tmp`.
- Seul le serveur sauvegarde : commande `save_game`, fin de journée, intervalle automatique, arrêt propre.
- `WorldSerializer` produit le même dictionnaire pour les sauvegardes et pour `LateJoinSnapshot`.

Contraintes JSON, à respecter dans `to_save_dict()` et `from_save_dict()` :

| Type | Écriture | Lecture |
|---|---|---|
| `int` | nombre | `int(value)`, car JSON rend un `float` |
| `int` 64 bits (graine et état du RNG) | **chaîne** | `String.to_int()` ; un nombre perd sa précision au-delà de 2^53 |
| `Vector3` | `[x, y, z]` | reconstruction explicite |
| Cellule | `"x,z"` avec `cell_to_key()` | `key_to_cell()` |
| Clé de dictionnaire | toujours `String` | conversion explicite |

```gdscript
# SaveManager (autoload)
func save_game(slot: String) -> Dictionary
func load_game(slot: String) -> Dictionary                           # data.state = état migré
func list_saves() -> Array[Dictionary]                               # {slot, saved_at, day, cash, schema_version}
func delete_save(slot: String) -> Dictionary
func set_save_dir(path: String) -> void

# WorldSerializer
static func serialize(root: SimulationRoot) -> Dictionary
static func deserialize(root: SimulationRoot, state: Dictionary) -> void

# SaveMigrator
static func migrate(data: Dictionary) -> Dictionary                  # résultat standard, data.save
```

### 8.2 Schéma v1 (tranche verticale)

Format plat de la Phase 1. Plus jamais écrit, toujours lisible.

```json
{"schema_version": 1, "saved_at": "2026-12-29T14:00:00", "day": 2,
 "cash": 512.4, "reputation": 36.0,
 "stock": {"espresso_vallee": 38},
 "upgrades": ["svc_moulin_regle"],
 "furniture": [{"id": "bistro_table", "x": 3.5, "z": 1.5, "rot_deg": 0}]}
```

`x` et `z` désignent le centre du meuble, en mètres.

### 8.3 Schéma v2 (actuel)

```json
{"schema_version": 2, "game_version": "0.1.0", "saved_at": "2026-12-29T14:00:00",
 "checksum": "<sha256 de JSON.stringify(systems, \"\", true)>",
 "systems": {
  "day_cycle": {"day": 2, "game_hour": 6.5, "phase": "preparation", "day_duration_sec": 900.0},
  "upgrades": {"owned": ["svc_moulin_regle"]},
  "economy": {"cash": 512.4, "debt": 3000.0, "reputation": 36.0, "prices": {}, "ledger": [], "reports": []},
  "inventory": {"reserve": {}, "shelves": {"shelf_1": {}}, "batches": [], "crates": [], "items": [], "thresholds": {}},
  "suppliers": {"orders": [], "history": []},
  "construction": {"furniture": [{"uid": "furn_1", "furniture_id": "bistro_table", "cell": "6,2", "rotation": 0}],
                   "surfaces": {"wall": "wall_marcel_yellowed"}, "rooms": []},
  "maintenance": {"cleanliness": 72.0, "stations": {}, "spots": []},
  "players": {"records": {"<token_hash>": {"name": "Alex", "position": [0, 0, 0], "held_item": {}}}},
  "customers": {"queue": [], "active": []},
  "employees": {"hired": []},
  "horse_races": {"schedule": [], "tickets": []},
  "events": {"active": [], "history": []},
  "narrative": {"relationships": {}, "letters": {}, "chapter_id": "", "flags": {}},
  "quests": {"active": {}, "completed": []}
 },
 "rng": {"customers": {"seed": "…", "state": "…"}}}
```

- Chaque système définit le contenu de sa propre section. Un champ absent prend sa valeur de `setup()`.
- Ajouter un champ facultatif ne change pas la version. Renommer, supprimer ou changer le sens d'un champ impose la version 3 et une migration.
- `token_hash` est le SHA-256 du jeton de reconnexion. Le jeton lui-même n'est jamais écrit.
- **Vérification :** calculer la somme après une relecture JSON (`JSON.parse_string(JSON.stringify(systems))`), à l'écriture comme à la lecture. Sinon `3` et `3.0` donnent deux textes différents.

### 8.4 Migration v1 → v2

`SaveMigrator` enchaîne une fonction par version (`_migrate_1_to_2`), sur une copie. Le fichier d'origine reste en `.bak`.

| v1 | v2 | Règle |
|---|---|---|
| `day` | `systems.day_cycle.day` | `phase = "preparation"`, heure de début de journée |
| `cash` | `systems.economy.cash` | `round_money()` |
| `reputation` | `systems.economy.reputation` | borné à 0..100 |
| absent | `systems.economy.debt` | `starting_debt` |
| absent | `systems.economy.prices` | `{}` : prix par défaut du produit |
| `stock` | `systems.inventory.reserve` | tout va en réserve ; produit inconnu ignoré avec avertissement |
| `upgrades` | `systems.upgrades.owned` | identifiant inconnu ignoré avec avertissement |
| `furniture[].x/z` | `cell` | coin de l'emprise : `world_to_cell(centre − emprise / 2 + 0,01 m)` |
| `furniture[].rot_deg` | `rotation` | `posmod(roundi(rot_deg / 90), 4)` |
| absent | autres sections | valeurs de `setup()` |
| absent | `rng` | nouvelles graines |

| Situation | Résultat |
|---|---|
| `schema_version` supérieur à 2 | `ERR_SAVE_TOO_RECENT`, fichier intact |
| JSON illisible, ou somme de contrôle incorrecte | essayer `.bak`, sinon `ERR_SAVE_CORRUPTED` |
| `schema_version` absent ou inférieur à 1 | `ERR_SAVE_CORRUPTED` |
| Écriture impossible | `ERR_IO`, la partie continue et l'UI prévient |

---

## 9. Autres contrats de service

```gdscript
# NetworkManager (autoload) — détails dans NETWORKING.md
func start_solo() -> Dictionary
func host_game(port: int = 7777, max_players: int = 4) -> Dictionary
func join_game(address: String, port: int = 7777) -> Dictionary
func start_dedicated_server(port: int, max_players: int) -> Dictionary
func leave_session(reason: String = "user") -> void
func is_authority() -> bool
func get_local_peer_id() -> int
func get_admin_peer_id() -> int
func get_players() -> Array[Dictionary]                              # {peer_id, name, latency_ms}

# CommandRouter (autoload)
func bind_simulation(root: Node) -> void
func unbind_simulation() -> void
func submit(cmd_type: String, payload: Dictionary = {}) -> int       # request_id ; réponse : command_completed
func submit_and_wait(cmd_type: String, payload: Dictionary = {}) -> Dictionary   # à appeler avec await
func execute(peer_id: int, cmd_type: String, payload: Dictionary) -> Dictionary  # serveur seulement
func publish_delta(system_id: String, delta: Dictionary) -> int      # nouvelle révision
func get_revision() -> int

# LocalizationManager (autoload)
func set_locale(locale: String) -> void                              # "fr" ou "en"
func get_locale() -> String
func localize_entry(entry: Dictionary, field: String = "display_name") -> String  # tr(name_key), sinon <field>_fr

# AudioManager (autoload)
func play_ui(sound_id: String) -> void
func play_at(sound_id: String, position: Vector3) -> void
func set_bus_volume(bus_name: String, linear: float) -> void

# GraphicsSettings (autoload)
signal quality_changed(preset: int)                                  # 0 bas, 1 moyen, 2 élevé
func set_quality(preset: int) -> void

# StationNode (world) — nœud 3D d'une station
@export var station_id: String
@export var station_type: String
func get_interactions(held_item: Dictionary) -> Array[Dictionary]    # {action, label_key, cmd_type, payload}
```

La visée du joueur utilise un `RayCast3D` sur la **couche de collision 3**. Couches : 1 décor, 2 personnages, 3 interactif, 4 objets portables.

---

## 10. `EventBus` : signaux

Signatures exactes, extraites de `event_bus.gd`.

```gdscript
# Simulation: clock, day, phases
signal simulation_started(day: int)
signal simulation_stopped(reason: String)
signal simulation_paused_changed(is_paused: bool)
signal clock_ticked(day: int, game_hour: float, day_progress: float)
signal day_started(day: int)
signal day_phase_changed(previous_phase: String, new_phase: String)
signal bar_opened(day: int)
signal bar_closed(day: int)
signal day_ended(day: int, report: Dictionary)
signal day_duration_changed(seconds: float)

# Economy, reputation, cleanliness
signal cash_changed(balance: float, delta: float, reason: String)
signal transaction_recorded(transaction: Dictionary)
signal debt_changed(remaining: float, paid: float)
signal debt_milestone_reached(milestone: float)
signal price_changed(product_id: String, old_price: float, new_price: float)
signal reputation_changed(value: float, delta: float, reason: String)
signal cleanliness_changed(value: float, delta: float)
signal satisfaction_changed(average: float)
signal establishment_value_changed(value: float)
signal funds_warning(balance: float)

# Inventory, crates, spoilage
signal stock_changed(product_id: String, location: String, quantity: int)
signal shelf_restocked(station_id: String, product_id: String, quantity: int)
signal stock_low(product_id: String, quantity: int, threshold: int)
signal stock_depleted(product_id: String, location: String)
signal stock_reserved(reservation_id: String, product_id: String, quantity: int)
signal stock_reservation_released(reservation_id: String)
signal reorder_threshold_changed(product_id: String, threshold: int)
signal stock_spoiled(product_id: String, quantity: int, loss: float)
signal crate_spawned(crate: Dictionary)
signal crate_received(crate_id: String, peer_id: int)
signal world_item_spawned(item: Dictionary)
signal world_item_removed(item_id: String)

# Suppliers and deliveries
signal supplier_order_placed(order: Dictionary)
signal delivery_scheduled(order_id: String, eta_sec: float)
signal delivery_delayed(order_id: String, extra_sec: float)
signal delivery_arrived(order_id: String, crate_ids: Array[String])
signal delivery_completed(order_id: String)
signal discrepancy_reported(order_id: String, refund: float)

# Customers, orders, age check, checkout
signal customer_spawned(customer: Dictionary)
signal customer_state_changed(customer_id: String, previous_state: String, new_state: String)
signal customer_queued(customer_id: String, slot: int)
signal customer_ordered(customer_id: String, order: Dictionary)
signal customer_served(customer_id: String, product_id: String, peer_id: int)
signal customer_satisfaction_changed(customer_id: String, value: float)
signal customer_left(customer_id: String, reason: String, satisfaction: float)
signal age_check_requested(customer_id: String, product_id: String)
signal age_check_resolved(customer_id: String, approved: bool, was_correct: bool)
signal checkout_started(customer_id: String, peer_id: int)
signal checkout_completed(customer_id: String, total: float, tip: float, peer_id: int)
signal checkout_cancelled(customer_id: String)

# Stations, maintenance, breakdowns
signal station_interacted(station_id: String, action: String, peer_id: int)
signal preparation_started(station_id: String, product_id: String, duration_sec: float, peer_id: int)
signal preparation_completed(station_id: String, product_id: String, item_id: String)
signal preparation_cancelled(station_id: String, reason: String)
signal station_condition_changed(station_id: String, condition: float)
signal station_broken_down(station_id: String)
signal repair_started(station_id: String, duration_sec: float, peer_id: int)
signal station_repaired(station_id: String, peer_id: int)
signal spot_dirtied(spot: Dictionary)
signal spot_cleaned(spot_id: String, peer_id: int)
signal compliance_inspected(is_compliant: bool, fine: float)

# Fictional horse races
signal race_scheduled(race: Dictionary)
signal race_started(race_id: String, horse_ids: Array[String])
signal race_progressed(race_id: String, progress: Dictionary)
signal race_finished(race_id: String, ranking: Array[String])
signal virtual_race_ticket_placed(ticket: Dictionary)
signal virtual_race_commission_earned(race_id: String, amount: float)

# Construction, renovations, upgrades
signal furniture_placed(furniture: Dictionary)
signal furniture_moved(furniture_uid: String, cell: Vector2i, rotation: int)
signal furniture_removed(furniture_uid: String, refund: float)
signal surface_renovated(surface_id: String, style_id: String)
signal room_unlocked(room_id: String)
signal upgrade_purchased(upgrade_id: String, peer_id: int)
signal modifiers_changed(modifiers: Dictionary)
signal visual_tier_changed(element_id: String, tier: int)
signal navigation_changed(region: Rect2i)

# Employees
signal employee_hired(employee: Dictionary)
signal employee_fired(employee_id: String, reason: String)
signal employee_state_changed(employee_id: String, previous_state: String, new_state: String)
signal employee_task_started(employee_id: String, task: Dictionary)
signal employee_task_completed(employee_id: String, task: Dictionary)
signal wages_paid(total: float)

# Quests, narrative, relationships, events
signal quest_available(quest_id: String)
signal quest_accepted(quest_id: String)
signal quest_progressed(quest_id: String, objective_id: String, current: int, target: int)
signal quest_completed(quest_id: String, rewards: Dictionary)
signal quest_failed(quest_id: String, reason: String)
signal chapter_started(chapter_id: String)
signal dialogue_started(dialogue_id: String, speaker_id: String, peer_id: int)
signal dialogue_node_changed(dialogue_id: String, node_id: String, peer_id: int)
signal dialogue_ended(dialogue_id: String, peer_id: int)
signal relationship_changed(villager_id: String, value: float, delta: float)
signal letter_unlocked(letter_id: String)
signal letter_read(letter_id: String, peer_id: int)
signal game_event_triggered(event: Dictionary)
signal game_event_resolved(event_id: String, choice_id: String, outcome: Dictionary)

# Networking, commands, snapshots
signal session_started(mode: String)
signal session_ended(reason: String)
signal connection_state_changed(state: String)
signal connection_failed(code: String)
signal peer_joined(peer_id: int, player_name: String)
signal peer_left(peer_id: int, reason: String)
signal peer_reconnected(peer_id: int, player_name: String)
signal admin_changed(peer_id: int)
signal latency_updated(peer_id: int, milliseconds: int)
signal command_completed(request_id: int, cmd_type: String, result: Dictionary)
signal command_rejected(request_id: int, cmd_type: String, code: String)
signal snapshot_requested(peer_id: int)
signal snapshot_applied(revision: int)
signal delta_applied(system_id: String, revision: int)

# Players, interaction, held item
signal player_spawned(peer_id: int)
signal player_despawned(peer_id: int)
signal interaction_focus_changed(target: Dictionary)
signal held_item_changed(peer_id: int, item: Dictionary)
signal build_mode_changed(is_active: bool, furniture_id: String)

# UI (local to each client, never replicated)
signal ui_panel_toggle_requested(panel_id: String)
signal ui_panel_visibility_changed(panel_id: String, is_open: bool)
signal toast_requested(message_key: String, args: Dictionary, severity: String)
signal modal_requested(modal: Dictionary)
signal modal_closed(modal_id: String, choice_id: String)
signal locale_changed(locale: String)
signal sound_requested(sound_id: String, position: Vector3)

# Save and load
signal save_started(slot: String)
signal save_completed(slot: String, path: String)
signal save_failed(slot: String, code: String)
signal load_started(slot: String)
signal load_completed(slot: String, day: int)
signal load_failed(slot: String, code: String)
signal save_migrated(from_version: int, to_version: int)
```

### 10.1 Contenu des dictionnaires

| Argument | Clés |
|---|---|
| `transaction` | `id, day, game_hour, amount, balance, reason, context` |
| `crate` | `crate_id, order_id, product_id, quantity, position` |
| `item` (monde ou tenu) | `item_id, kind, product_id, quantity, position` ; `kind` : `drink`, `crate`, `product`, `trash` ; `{}` = mains vides |
| `order` (fournisseur) | `order_id, supplier_id, items, total, eta_sec` |
| `order` (client) | `lines` (`[{product_id, quantity, served}]`), `is_takeaway` |
| `customer` | `customer_id, profile_id, state, position, queue_slot, satisfaction` |
| `spot` | `spot_id, kind, position, station_id` ; `kind` : `dirty_table`, `trash`, `floor` |
| `race` | `race_id, track_id, horse_ids, start_hour` |
| `progress` | `{horse_id: avancement de 0.0 à 1.0}` |
| `ticket` | `ticket_id, race_id, horse_id, customer_id, price` |
| `furniture` | `uid, furniture_id, cell, rotation, station_id` |
| `employee` | `employee_id, role, name, state` |
| `task` | `type, target_id` |
| `event` | `event_id, choices` |
| `outcome` | `cash, reputation, satisfaction, relationship` |
| `target` (visée) | `id, type, interactions` ; `{}` = rien |
| `modal` | `modal_id, title_key, body_key, args, choices` |
| `result` | `ok, code, data, revision` |

### 10.2 Valeurs des arguments texte

| Argument | Valeurs |
|---|---|
| `session_started.mode` | `solo`, `host`, `client`, `dedicated` |
| `connection_state_changed.state` | `disconnected`, `connecting`, `handshaking`, `loading`, `connected`, `reconnecting` |
| `peer_left.reason`, `session_ended.reason` | `user`, `timeout`, `kicked`, `server_closed`, `error` |
| `cash_changed.reason` | `sale`, `tip`, `supplier`, `refund`, `upgrade`, `furniture`, `renovation`, `wages`, `hire`, `rent`, `repair`, `fine`, `debt`, `event`, `quest`, `race_commission` |
| `customer_left.reason` | `done`, `angry`, `refused`, `closed` |
| `stock_changed.location` | `GameConstants.STOCK_LOCATIONS` |

Les signaux de la région « UI » et `interaction_focus_changed` sont **locaux** : jamais envoyés sur le réseau.

---

## 11. Erreurs et journaux

- Une fonction de jeu qui peut échouer renvoie `{ok, code, data, revision}`, avec un code de `GameConstants`. Pas de `null`, ni de booléen seul pour une commande.
- L'UI traduit un code avec la clé `RESULT_<code>`, par exemple `RESULT_ERR_LOCKED`. Aucun texte français dans les systèmes.
- `assert()` signale une faute de programmation. Il disparaît des exports : ne jamais y mettre une validation réseau ou une instruction utile.

| Niveau | Usage |
|---|---|
| `debug` | détail de diagnostic, désactivé par défaut |
| `info` | démarrage, connexion, début et fin de journée, sauvegarde |
| `warn` | situation anormale mais gérée : commande malformée, donnée facultative absente |
| `error` | perte de fonction : sauvegarde impossible, donnée obligatoire absente, état incohérent |

- Un refus de jeu normal (fonds insuffisants, client déjà encaissé) se journalise en `debug`.
- `module` est le nom du dossier (`economy`, `networking`…). Les variables vont dans `context`, pas dans le message.
- Ne jamais journaliser un jeton de reconnexion. L'adresse IP d'un joueur seulement en `debug`.
- Options, après `--` : `--log-level=debug` et `--app-log-file=<chemin>`. `--log-file` appartient à Godot.

---

## 12. Conventions de code

- GDScript typé partout, y compris les retours, les tableaux et les boucles (`for id: String in ids`).
- Code et identifiants en anglais. Textes du joueur par clé de traduction. Documentation en français.
- Fichiers en `snake_case.gd`, classes en `PascalCase`, scènes en `PascalCase.tscn`.
- Identifiants d'instance : `<type>_<compteur>` (`cust_42`, `crate_7`), créés par le serveur. Ne jamais réutiliser un numéro dans une partie.
- Montants en euros, `float`, toujours arrondis par `round_money()`.
- Viser moins de 400 lignes par script. Au-delà, extraire une responsabilité.
- Seul l'orchestrateur modifie `project.godot`.

### 12.1 Vérifier un script

Comportements **mesurés** sur Godot 4.8.stable, à connaître avant de se fier à un résultat :

1. `--check-only` renvoie le code **0 même en cas d'erreur**. Il faut chercher `ERROR` dans la sortie.
2. `--check-only` échoue avec `Identifier not found` sur tout script qui utilise un autoload, **même enregistré**. Il ne convient qu'aux scripts sans autoload.
3. Un `class_name` n'est reconnu qu'après `--import`. Les scripts de `core` utilisent `preload` pour s'en passer.

Pour un script qui utilise des autoloads, le charger depuis une boucle principale :

```gdscript
extends SceneTree

func _initialize() -> void:
	await process_frame
	var script: GDScript = load("res://scripts/economy/economy_system.gd") as GDScript
	var is_loaded: bool = script != null and script.can_instantiate()
	print("CHECK ", "OK" if is_loaded else "KO")
	quit(0 if is_loaded else 1)
```

### 12.2 Écrire un test

Un test est un script `extends SceneTree` dans `LeDernierComptoir/tests/`, lancé par `tools/test_runner.sh`.

- Attendre `await process_frame` avant tout : les autoloads existent dans `_initialize()`, mais leur `_ready()` n'a pas encore été appelé.
- Accéder aux autoloads par `root.get_node("DataLoader")`. L'identifiant global ne compile pas dans le script passé à `-s`.
- Terminer par `quit(0)` ou `quit(1)`, **et** afficher en dernier `TEST_OK <nom>` en cas de réussite. Un test qui ne compile pas renvoie le code 0 : seul ce marqueur prouve qu'il a tourné.
- Fixer la graine de chaque RNG. Aucun test ne dépend de l'heure ni du réseau extérieur.

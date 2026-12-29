# Backlog — Le Dernier Comptoir

Tickets de T0-01 à T7-02. Les phases et leurs portes sont dans [ROADMAP.md](ROADMAP.md), les contrats dans [ARCHITECTURE.md](ARCHITECTURE.md) et [NETWORKING.md](NETWORKING.md).

**Origine des tickets.** « Plan » : repris du plan directeur de l'orchestrateur. « Proposé » : découpage établi par l'architecte, car la partie du plan couvrant les phases 1 à 3 et 5 n'était pas lisible au moment de la rédaction. **L'orchestrateur doit confirmer ou remplacer les tickets « proposés » avant de lancer la vague 1A.**

## Règles

- Un agent ne modifie que ses **chemins autorisés**, relatifs à `LeDernierComptoir/`. Un chemin terminé par `/` couvre tout le dossier.
- Deux tickets d'une même vague n'ont aucun chemin commun. Ils peuvent s'exécuter en parallèle.
- `game/project.godot` n'appartient qu'à l'orchestrateur, qui déclare les autoloads à l'intégration.
- Un ticket est terminé lorsqu'il est intégré, testé par un autre agent, et que la sortie des tests est jointe.
- Les tests d'un développeur s'appellent `test_unit_*.gd`. Les autres noms de tests sont réservés à l'agent QA.
- Statuts : À faire, En cours, En revue, Bloqué, Terminé.

## Vue d'ensemble

Les vagues s'exécutent dans l'ordre du tableau. Le premier chiffre d'un identifiant indique son thème, pas sa date : la campagne T4-01 et T4-02 passe après le contenu, pour tester le jeu complet.

| Vague | Ticket | Titre | Agent | Modèle | Dépend de | Origine | Statut |
|---|---|---|---|---|---|---|---|
| 0A | [T0-01](#t0-01) | Architecture, contrats et scripts du socle | 01 Lead Architect | `claude-opus-5-6` | — | Plan | En revue |
| 0A | [T0-02](#t0-02) | Game Design Document et données d'équilibrage | 02 Game Designer | `claude-opus-5-6` | — | Plan | En cours |
| 0A | [T0-03](#t0-03) | Benchmark du moteur de rendu et réglages graphiques | 10 Performance Engineer | `gpt-6.3-astra` | — | Plan | En cours |
| 0A | [T0-04](#t0-04) | Exports, lanceur de tests et kit serveur | 12 Build & Release Engineer | `gpt-6.3-astra` | — | Plan | En cours |
| 1A | [T1-01](#t1-01) | Bar 3D visitable et premiers modèles | 07 World & 3D Developer | `gpt-6.3-astra` | T0-01, T0-02, T0-03 | Proposé | À faire |
| 1A | [T1-02](#t1-02) | Contrôleur joueur et interactions | 03 Gameplay Developer | `gpt-6.3-astra` | T0-01 | Proposé | À faire |
| 1A | [T1-03](#t1-03) | Session réseau, routage des commandes et sauvegardes | 04 Network Engineer | `claude-opus-5-6` | T0-01 | Proposé | À faire |
| 1A | [T1-04](#t1-04) | Base de la simulation et premier client | 05 Simulation Developer | `gpt-6.3-astra` | T0-01, T0-02 | Proposé | À faire |
| 1B | [T1-05](#t1-05) | Menu principal, HUD minimal et assemblage | 08 UI/UX Developer | `gpt-6.3-astra` | T1-01, T1-02, T1-03, T1-04 | Proposé | À faire |
| 1C | [T1-06](#t1-06) | Validation indépendante de la tranche verticale | 11 QA Engineer | `claude-opus-5-6` | T1-05 | Proposé | À faire |
| 2A | [T2-01](#t2-01) | Journée complète, clients et entretien | 05 Simulation Developer | `gpt-6.3-astra` | T1-06 | Proposé | À faire |
| 2A | [T2-02](#t2-02) | Économie, stocks et fournisseurs | 06 Economy Developer | `gpt-6.3-astra` | T1-06 | Proposé | À faire |
| 2A | [T2-03](#t2-03) | Gestes du quotidien | 03 Gameplay Developer | `gpt-6.3-astra` | T1-06 | Proposé | À faire |
| 2B | [T2-04](#t2-04) | Interfaces de gestion quotidienne | 08 UI/UX Developer | `gpt-6.3-astra` | T2-01, T2-02, T2-03 | Proposé | À faire |
| 3A | [T3-01](#t3-01) | Améliorations et mode construction | 06 Economy Developer | `gpt-6.3-astra` | T2-04 | Proposé | À faire |
| 3A | [T3-02](#t3-02) | Employés et automatisation | 05 Simulation Developer | `gpt-6.3-astra` | T2-04 | Proposé | À faire |
| 3A | [T3-03](#t3-03) | États visuels et contenu 3D de la progression | 07 World & 3D Developer | `gpt-6.3-astra` | T2-04 | Proposé | À faire |
| 3A | [T4-03](#t4-03) | Multijoueur complet et serveur dédié | 04 Network Engineer | `claude-opus-5-6` | T2-04 | Proposé | À faire |
| 3B | [T3-04](#t3-04) | Interfaces de progression | 08 UI/UX Developer | `gpt-6.3-astra` | T3-01, T3-02, T3-03 | Proposé | À faire |
| 5A | [T5-01](#t5-01) | Histoire, dialogues et missions | 09 Narrative Designer | `claude-opus-5-6` | T3-04 | Proposé | À faire |
| 5A | [T5-02](#t5-02) | Événements et courses fictives | 05 Simulation Developer | `gpt-6.3-astra` | T3-04 | Proposé | À faire |
| 5B | [T5-03](#t5-03) | Interfaces narratives, paramètres et son | 08 UI/UX Developer | `gpt-6.3-astra` | T5-01, T5-02, T4-03 | Proposé | À faire |
| 6A | [T6-01](#t6-01) | Finition artistique et animations | 07 World & 3D Developer | `gpt-6.3-astra` | T5-03 | Proposé | À faire |
| 4A | [T4-01](#t4-01) | Campagne de tests automatisés et à quatre joueurs | 11 QA Engineer | `claude-opus-5-6` | T6-01 | Plan | À faire |
| 4A | [T4-02](#t4-02) | Profilage et optimisation | 10 Performance Engineer | `gpt-6.3-astra` | T6-01 | Plan | À faire |
| 4B | [T6-02](#t6-02) | Équilibrage et prise en main | 02 Game Designer | `claude-opus-5-6` | T4-01, T4-02 | Proposé | À faire |
| 4C | [T4-04](#t4-04) | Corrections issues des tests | 01 Lead Architect | `claude-opus-5-6` | T6-02 | Plan | À faire |
| 7A | [T7-01](#t7-01) | Exports finaux et documentation | 12 Build & Release Engineer | `gpt-6.3-astra` | T4-04 | Plan | À faire |
| 7B | [T7-02](#t7-02) | Validation finale indépendante | 11 QA Engineer | `claude-opus-5-6` | T7-01 | Plan | À faire |

---

## Détail

### T0-01

**Architecture, contrats et scripts du socle**

- **Phase / vague :** 0 / 0A
- **Agent :** 01 Lead Architect — `claude-opus-5-6`
- **Dépendances :** aucune
- **Statut :** En revue
- **Chemins autorisés :** `ARCHITECTURE.md`, `NETWORKING.md`, `ROADMAP.md`, `BACKLOG.md`, `game/scripts/core/event_bus.gd`, `game/scripts/core/game_constants.gd`, `game/scripts/core/app_logger.gd`, `game/scripts/core/data_loader.gd`, `game/scripts/core/command_types.gd`, `game/scripts/core/state_machine.gd`
- **Livrables :**
  - Quatre documents de référence
  - Six scripts typés du socle
- **Critères d'acceptation :**
  - Les six scripts se chargent sans erreur ni avertissement
  - Les tables des documents correspondent au code
- **Tests attendus :**
  - `--check-only` sur chaque script, sortie sans `ERROR`

### T0-02

**Game Design Document et données d'équilibrage**

- **Phase / vague :** 0 / 0A
- **Agent :** 02 Game Designer — `claude-opus-5-6`
- **Dépendances :** aucune
- **Statut :** En cours
- **Chemins autorisés :** `GAME_DESIGN.md`, `game/data/products.json`, `game/data/suppliers.json`, `game/data/upgrades.json`, `game/data/furniture.json`, `game/data/customer_profiles.json`, `game/data/economy_balance.json`, `game/data/horse_races.json`, `game/data/events.json`
- **Livrables :**
  - GDD en français
  - Huit fichiers JSON : 18 produits, 3 fournisseurs, 24 améliorations, au moins 16 meubles, 12 archétypes, 7 habitants, 12 chevaux, 4 pistes, 8 événements
- **Critères d'acceptation :**
  - Toutes les références croisées existent
  - Univers entièrement fictif, aucune marque réelle
- **Tests attendus :**
  - Script Python de validation
  - `DataLoader.get_errors()` renvoie une liste vide

### T0-03

**Benchmark du moteur de rendu et réglages graphiques**

- **Phase / vague :** 0 / 0A
- **Agent :** 10 Performance Engineer — `gpt-6.3-astra`
- **Dépendances :** aucune
- **Statut :** En cours
- **Chemins autorisés :** `PERFORMANCE_REPORT.md`, `tools/run_renderer_benchmark.sh`, `tests/bench_renderer.gd`, `game/scripts/core/graphics_settings.gd`
- **Livrables :**
  - Mesures `mobile`, `gl_compatibility` et `forward_plus`
  - Trois préréglages de qualité persistants
- **Critères d'acceptation :**
  - Chiffres réellement mesurés, matériel indiqué
  - Une recommandation de moteur de rendu argumentée
- **Tests attendus :**
  - Exécution du benchmark
  - `--check-only` sur `graphics_settings.gd`

### T0-04

**Exports, lanceur de tests et kit serveur**

- **Phase / vague :** 0 / 0A
- **Agent :** 12 Build & Release Engineer — `gpt-6.3-astra`
- **Dépendances :** aucune
- **Statut :** En cours
- **Chemins autorisés :** `game/export_presets.cfg`, `tools/test_runner.sh`, `tools/export_all.sh`, `server/`, `README.md`, `INSTALLATION.md`, `SERVER_DEPLOYMENT.md`, `CHANGELOG.md`
- **Livrables :**
  - Trois préréglages d'export
  - Scripts d'export, de test et de lancement serveur
  - Documentation d'installation et de déploiement
- **Critères d'acceptation :**
  - Les scripts passent `bash -n`
  - `test_runner.sh` signale en échec un test qui ne compile pas (marqueur `TEST_OK`, ARCHITECTURE.md §12.2)
- **Tests attendus :**
  - Lancement de `test_runner.sh` sans test, puis avec un test volontairement cassé

### T1-01

**Bar 3D visitable et premiers modèles**

- **Phase / vague :** 1 / 1A
- **Agent :** 07 World & 3D Developer — `gpt-6.3-astra`
- **Dépendances :** T0-01, T0-02, T0-03
- **Statut :** À faire
- **Chemins autorisés :** `game/assets/models/`, `game/assets/textures/`, `assets/blender/`, `game/scenes/world/`, `game/scenes/props/`, `game/scripts/world/bar_world.gd`, `game/scripts/world/station_node.gd`, `game/scripts/world/visual_tier_applier.gd`, `ASSET_LICENSES.md`, `tests/test_unit_world_layout.gd`
- **Livrables :**
  - `BarWorld.tscn` : salle, réserve, sanitaires, terrasse, rue
  - Scripts Blender reproductibles et modèles `.glb` cités par `furniture.json`
  - Collisions et couches de collision
- **Critères d'acceptation :**
  - Zones, murs et portes conformes à ARCHITECTURE.md §5
  - Équipements placés depuis `DEFAULT_STATIONS`, aucune coordonnée recopiée
  - Chaque modèle figure dans `ASSET_LICENSES.md`
- **Tests attendus :**
  - `test_unit_world_layout.gd` : toute station de `DEFAULT_STATIONS` a un nœud, au bon endroit
  - Capture d'écran de chaque zone

### T1-02

**Contrôleur joueur et interactions**

- **Phase / vague :** 1 / 1A
- **Agent :** 03 Gameplay Developer — `gpt-6.3-astra`
- **Dépendances :** T0-01
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/player/`, `game/scenes/player/`, `tests/test_unit_player.gd`
- **Livrables :**
  - Déplacement, course, accroupissement, caméra
  - Visée `RayCast3D`, objet tenu, invite d'interaction
  - `PlayerSystem`
- **Critères d'acceptation :**
  - Clavier AZERTY et QWERTY sans réglage
  - Impossible de traverser un mur
  - Toute action passe par `CommandRouter.submit()`
- **Tests attendus :**
  - `test_unit_player.gd` : collisions, portée, mains pleines

### T1-03

**Session réseau, routage des commandes et sauvegardes**

- **Phase / vague :** 1 / 1A
- **Agent :** 04 Network Engineer — `claude-opus-5-6`
- **Dépendances :** T0-01
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/networking/`, `game/scripts/save_system/`, `tests/test_unit_command_router.gd`, `tests/test_unit_save.gd`
- **Livrables :**
  - `NetworkManager`, `CommandRouter`, `LockTable`, `TransformSync`, `ServerBootstrap`
  - `SaveManager`, `WorldSerializer`, `SaveMigrator`
- **Critères d'acceptation :**
  - Solo et hôte passent par le même `execute()`
  - Une commande rejouée avec le même `request_id` n'a qu'un effet
  - Deux processus se connectent en local et se voient bouger
- **Tests attendus :**
  - `test_unit_command_router.gd` : droits, débit, idempotence, verrous
  - `test_unit_save.gd` : aller-retour, migration v1 vers v2, fichier corrompu

### T1-04

**Base de la simulation et premier client**

- **Phase / vague :** 1 / 1A
- **Agent :** 05 Simulation Developer — `gpt-6.3-astra`
- **Dépendances :** T0-01, T0-02
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/simulation/`, `game/scripts/customers/`, `game/scripts/npc/`, `game/scripts/economy/economy_system.gd`, `game/scripts/inventory/`, `game/scripts/world/floor_navigation_grid.gd`, `game/scenes/npc/`, `tests/test_unit_navigation.gd`, `tests/test_unit_slice_sim.gd`
- **Livrables :**
  - `SimSystem`, `SimulationRoot`, `FloorNavigationGrid`
  - Versions minimales de `day_cycle`, `economy`, `inventory`, `maintenance`, `customers`
- **Critères d'acceptation :**
  - Un client entre, commande un café, est servi, paie et repart
  - La même graine donne le même résultat
- **Tests attendus :**
  - `test_unit_navigation.gd` : chaque station est atteignable depuis la rue, une porte fermée bloque
  - `test_unit_slice_sim.gd` : une vente complète sans scène 3D

### T1-05

**Menu principal, HUD minimal et assemblage**

- **Phase / vague :** 1 / 1B
- **Agent :** 08 UI/UX Developer — `gpt-6.3-astra`
- **Dépendances :** T1-01, T1-02, T1-03, T1-04
- **Statut :** À faire
- **Chemins autorisés :** `game/scenes/main/`, `game/scenes/ui/`, `game/scripts/ui/`, `game/scripts/localization/`, `game/translations/`
- **Livrables :**
  - Scène de démarrage, menus Nouvelle partie, Charger, Héberger, Rejoindre
  - HUD : argent, heure, invite d'interaction, notifications
  - `LocalizationManager`
- **Critères d'acceptation :**
  - Aucun bouton sans effet
  - Une vente est jouable de bout en bout à la souris et au clavier
- **Tests attendus :**
  - Lancement graphique avec capture d'écran
  - Lancement `--headless` sans erreur

### T1-06

**Validation indépendante de la tranche verticale**

- **Phase / vague :** 1 / 1C
- **Agent :** 11 QA Engineer — `claude-opus-5-6`
- **Dépendances :** T1-05
- **Statut :** À faire
- **Chemins autorisés :** `tests/test_vertical_slice.gd`, `tests/test_slice_2p.sh`, `tests/slice_2p_peer.gd`, `TEST_REPORT.md`
- **Livrables :**
  - Rapport de la porte G1
- **Critères d'acceptation :**
  - Chaque critère de G1 est accompagné d'une preuve d'exécution
- **Tests attendus :**
  - Solo complet
  - Deux processus réels en local, encaissement simultané

### T2-01

**Journée complète, clients et entretien**

- **Phase / vague :** 2 / 2A
- **Agent :** 05 Simulation Developer — `gpt-6.3-astra`
- **Dépendances :** T1-06
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/simulation/`, `game/scripts/customers/`, `game/scripts/npc/`, `tests/test_unit_day_cycle.gd`, `tests/test_unit_customers.gd`, `tests/test_unit_maintenance.gd`
- **Livrables :**
  - Quatre phases de journée
  - 12 archétypes et 7 habitants, file, places assises, patience, contrôle d'âge
  - Saleté, pannes, réparations, propreté
- **Critères d'acceptation :**
  - Une journée se termine toujours : aucun client bloqué
  - 15 PNJ simulés en moins de 2 ms par tick en moyenne sur la machine de développement
- **Tests attendus :**
  - Journée accélérée avec 5 graines différentes
  - File pleine, stock vide, fermeture avec clients présents

### T2-02

**Économie, stocks et fournisseurs**

- **Phase / vague :** 2 / 2A
- **Agent :** 06 Economy Developer — `gpt-6.3-astra`
- **Dépendances :** T1-06
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/economy/economy_system.gd`, `game/scripts/inventory/`, `game/scripts/suppliers/`, `tests/test_unit_economy.gd`, `tests/test_unit_inventory.gd`, `tests/test_unit_suppliers.gd`
- **Livrables :**
  - Livre de comptes, dette, prix, charges, bilan
  - Rayons, réserve, réservations, péremption, seuils
  - Commandes, retards, erreurs de livraison, litiges
- **Critères d'acceptation :**
  - Aucun stock négatif, quelle que soit la séquence
  - La somme des transactions égale la variation de la caisse
- **Tests attendus :**
  - Séquences aléatoires de 1 000 opérations avec contrôle des invariants

### T2-03

**Gestes du quotidien**

- **Phase / vague :** 2 / 2A
- **Agent :** 03 Gameplay Developer — `gpt-6.3-astra`
- **Dépendances :** T1-06
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/player/`, `game/scenes/player/`, `tests/test_unit_service_flow.gd`
- **Livrables :**
  - Préparer, servir, encaisser avec rendu de monnaie, ranger, nettoyer, réparer, jeter
  - Plateau à plusieurs objets
- **Critères d'acceptation :**
  - Chaque geste demande au plus deux actions
  - Un refus du serveur est expliqué au joueur
- **Tests attendus :**
  - `test_unit_service_flow.gd` : chaque commande physique, réussite et refus

### T2-04

**Interfaces de gestion quotidienne**

- **Phase / vague :** 2 / 2B
- **Agent :** 08 UI/UX Developer — `gpt-6.3-astra`
- **Dépendances :** T2-01, T2-02, T2-03
- **Statut :** À faire
- **Chemins autorisés :** `game/scenes/ui/`, `game/scripts/ui/`, `game/translations/`
- **Livrables :**
  - Inventaire, catalogue fournisseur, caisse, tableau de bord, bilan de fin de journée
- **Critères d'acceptation :**
  - Lisible de 1280×720 à 2560×1440
  - Chaque panneau se ferme avec Échap
  - Les valeurs affichées viennent des systèmes, pas d'une copie
- **Tests attendus :**
  - Captures d'écran à trois résolutions

### T3-01

**Améliorations et mode construction**

- **Phase / vague :** 3 / 3A
- **Agent :** 06 Economy Developer — `gpt-6.3-astra`
- **Dépendances :** T2-04
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/economy/upgrade_system.gd`, `game/scripts/construction/`, `game/scripts/world/floor_navigation_grid.gd`, `tests/test_unit_upgrades.gd`, `tests/test_unit_construction.gd`
- **Livrables :**
  - 24 améliorations actives
  - Placement, rotation, aperçu, déplacement, revente, revêtements, pièces
- **Critères d'acceptation :**
  - Chaque amélioration a un effet mesuré par un test
  - Un placement qui enferme une station est refusé
- **Tests attendus :**
  - Les 24 améliorations une par une
  - Placements valides, bloqués, hors zone et bloquant le passage

### T3-02

**Employés et automatisation**

- **Phase / vague :** 3 / 3A
- **Agent :** 05 Simulation Developer — `gpt-6.3-astra`
- **Dépendances :** T2-04
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/employees/`, `tests/test_unit_employees.gd`
- **Livrables :**
  - Serveur, agent d'entretien, magasinier
  - Salaires, embauche, licenciement
- **Critères d'acceptation :**
  - Un employé et un joueur ne traitent jamais la même tâche deux fois
  - Sans tâche, l'employé attend sans bloquer le passage
- **Tests attendus :**
  - Une journée tenue par chaque rôle seul

### T3-03

**États visuels et contenu 3D de la progression**

- **Phase / vague :** 3 / 3A
- **Agent :** 07 World & 3D Developer — `gpt-6.3-astra`
- **Dépendances :** T2-04
- **Statut :** À faire
- **Chemins autorisés :** `game/assets/models/`, `game/assets/textures/`, `assets/blender/`, `game/scenes/world/`, `game/scenes/props/`, `game/scripts/world/visual_tier_applier.gd`, `ASSET_LICENSES.md`
- **Livrables :**
  - Niveaux visuels : comptoir, machine à café, caisse, réfrigérateur, façade
  - Revêtements, éclairages, terrasse, arrière-salle
- **Critères d'acceptation :**
  - Chaque clé `visual_tier_*` et chaque rénovation change l'aspect du bar
- **Tests attendus :**
  - Capture avant et après de chaque niveau

### T4-03

**Multijoueur complet et serveur dédié**

- **Phase / vague :** 4 / 3A
- **Agent :** 04 Network Engineer — `claude-opus-5-6`
- **Dépendances :** T2-04
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/networking/`, `game/scripts/save_system/`, `tests/test_unit_late_join.gd`, `tests/run_degraded_network.sh`
- **Livrables :**
  - Arrivée en cours de partie, reconnexion, transfert d'administrateur
  - Serveur dédié et ses options
  - Synchronisation des PNJ
- **Critères d'acceptation :**
  - Après une coupure en pleine action, le joueur revient sans perte ni doublon
  - Jouable avec 150 ms, 30 ms de gigue et 2 % de pertes
  - Perte mesurée après un arrêt brutal inférieure à l'intervalle de sauvegarde
- **Tests attendus :**
  - Snapshot construit puis appliqué : état identique
  - Arrêt brutal puis relance du serveur

### T3-04

**Interfaces de progression**

- **Phase / vague :** 3 / 3B
- **Agent :** 08 UI/UX Developer — `gpt-6.3-astra`
- **Dépendances :** T3-01, T3-02, T3-03
- **Statut :** À faire
- **Chemins autorisés :** `game/scenes/ui/`, `game/scripts/ui/`, `game/translations/`
- **Livrables :**
  - Arbre d'améliorations, catalogue de construction, gestion des employés
- **Critères d'acceptation :**
  - Une amélioration verrouillée indique ce qui lui manque
- **Tests attendus :**
  - Achat, placement et embauche au clavier et à la souris, avec captures

### T5-01

**Histoire, dialogues et missions**

- **Phase / vague :** 5 / 5A
- **Agent :** 09 Narrative Designer — `claude-opus-5-6`
- **Dépendances :** T3-04
- **Statut :** À faire
- **Chemins autorisés :** `game/data/dialogues.json`, `game/data/quests.json`, `game/scripts/narrative/`, `game/scripts/quests/`, `tests/test_unit_narrative.gd`
- **Livrables :**
  - Introduction, chapitres, lettres de Marcel, 7 habitants
  - 7 missions
  - `NarrativeSystem`, `QuestSystem`
- **Critères d'acceptation :**
  - Aucun dialogue sans sortie
  - Le commerce reste jouable sans suivre l'histoire
  - Une mission ne peut pas devenir impossible
- **Tests attendus :**
  - Parcours automatique de tous les nœuds de dialogue
  - Chaque mission terminée par un test

### T5-02

**Événements et courses fictives**

- **Phase / vague :** 5 / 5A
- **Agent :** 05 Simulation Developer — `gpt-6.3-astra`
- **Dépendances :** T3-04
- **Statut :** À faire
- **Chemins autorisés :** `game/scripts/events/`, `game/scripts/simulation/horse_race_system.gd`, `tests/test_unit_events.gd`, `tests/test_unit_horse_races.gd`
- **Livrables :**
  - 8 événements avec leurs choix
  - Courses télévisées, tickets virtuels, réactions des clients
- **Critères d'acceptation :**
  - Un événement ignoré se termine seul
  - Aucun argent réel ni opérateur
- **Tests attendus :**
  - Chaque choix de chaque événement
  - 1 000 courses : aucun cheval ne gagne plus de 40 % du temps

### T5-03

**Interfaces narratives, paramètres et son**

- **Phase / vague :** 5 / 5B
- **Agent :** 08 UI/UX Developer — `gpt-6.3-astra`
- **Dépendances :** T5-01, T5-02, T4-03
- **Statut :** À faire
- **Chemins autorisés :** `game/scenes/ui/`, `game/scripts/ui/`, `game/scripts/audio/`, `game/scripts/localization/`, `game/assets/audio/`, `game/translations/`, `assets/audio/`
- **Livrables :**
  - Dialogues, journal des missions, événements
  - Paramètres graphiques, audio et touches
  - `AudioManager`, effets et ambiances originaux
  - Traduction anglaise
- **Critères d'acceptation :**
  - Aucune clé de traduction affichée brute
  - Touches remappables et conservées
  - Provenance de chaque son consignée
- **Tests attendus :**
  - Comparaison automatique des clés FR et EN
  - Passage complet en anglais

### T6-01

**Finition artistique et animations**

- **Phase / vague :** 6 / 6A
- **Agent :** 07 World & 3D Developer — `gpt-6.3-astra`
- **Dépendances :** T5-03
- **Statut :** À faire
- **Chemins autorisés :** `game/assets/models/`, `game/assets/textures/`, `assets/blender/`, `game/scenes/world/`, `game/scenes/props/`, `game/scenes/npc/`, `game/scripts/npc/npc_body.gd`, `ASSET_LICENSES.md`
- **Livrables :**
  - Éclairage final, animations des PNJ, effets légers
- **Critères d'acceptation :**
  - Plus aucun élément temporaire visible
  - Budget de draw calls du rapport de performance respecté
- **Tests attendus :**
  - Captures de référence de chaque zone, matin et soir

### T4-01

**Campagne de tests automatisés et à quatre joueurs**

- **Phase / vague :** 4 / 4A
- **Agent :** 11 QA Engineer — `claude-opus-5-6`
- **Dépendances :** T6-01
- **Statut :** À faire
- **Chemins autorisés :** `tests/`, `TEST_REPORT.md` (sauf `tests/profile_runtime.gd`, réservé à T4-02)
- **Livrables :**
  - `test_economy_and_pricing.gd`, `test_inventory_and_suppliers.gd`, `test_upgrades_and_construction.gd`, `test_save_and_migration.gd`, `test_simulation_and_npc.gd`
  - `test_economy_soak_10days.gd`, `test_e2e_17_steps.gd`
  - `test_multiplayer_4p.sh` et `mp_harness_peer.gd`
  - Rapport préliminaire
- **Critères d'acceptation :**
  - 1 serveur dédié et 4 clients dans de vrais processus
  - Chaque conflit de NETWORKING.md §4 est provoqué et vérifié
  - Chaque bug a une procédure de reproduction
- **Tests attendus :**
  - Exécution complète de `tools/test_runner.sh`

### T4-02

**Profilage et optimisation**

- **Phase / vague :** 6 / 4A
- **Agent :** 10 Performance Engineer — `gpt-6.3-astra`
- **Dépendances :** T6-01
- **Statut :** À faire
- **Chemins autorisés :** `PERFORMANCE_REPORT.md`, `tests/profile_runtime.gd`, `tools/run_profiler.sh`, `game/scripts/core/graphics_settings.gd`, `game/scripts/world/performance_optimizer.gd`, `game/scenes/world/BarWorld.tscn`
- **Livrables :**
  - Mesures FPS, temps par image, draw calls, mémoire, tick serveur, réseau
  - `performance_optimizer.gd`
- **Critères d'acceptation :**
  - Mesures avant et après chaque optimisation
  - Débit sous 32 Ko/s par client
  - L'écart avec une GTX 1650 est déclaré, pas supposé
- **Tests attendus :**
  - Profil avec au moins 15 PNJ, en rendu réel et en headless

### T6-02

**Équilibrage et prise en main**

- **Phase / vague :** 6 / 4B
- **Agent :** 02 Game Designer — `claude-opus-5-6`
- **Dépendances :** T4-01, T4-02
- **Statut :** À faire
- **Chemins autorisés :** `GAME_DESIGN.md`, `game/data/`
- **Livrables :**
  - Données ajustées d'après la simulation de 10 jours
  - Missions d'introduction servant de tutoriel
- **Critères d'acceptation :**
  - 30 à 60 minutes de progression réelle
  - Ni faillite inévitable ni richesse sans effort sur 10 jours
- **Tests attendus :**
  - `test_economy_soak_10days.gd` avant et après

### T4-04

**Corrections issues des tests**

- **Phase / vague :** 4 / 4C
- **Agent :** 01 Lead Architect — `claude-opus-5-6`
- **Dépendances :** T6-02
- **Statut :** À faire
- **Chemins autorisés :** Fichiers du module fautif, précisés par l'orchestrateur dans chaque sous-ticket
- **Livrables :**
  - Un sous-ticket `T4-04-n` par bug, confié à l'agent du module (1 : coordination)
- **Critères d'acceptation :**
  - Un test échouait avant la correction et passe après
  - Toute la suite est verte
- **Tests attendus :**
  - Relance complète de la suite

### T7-01

**Exports finaux et documentation**

- **Phase / vague :** 7 / 7A
- **Agent :** 12 Build & Release Engineer — `gpt-6.3-astra`
- **Dépendances :** T4-04
- **Statut :** À faire
- **Chemins autorisés :** `game/export_presets.cfg`, `tools/export_all.sh`, `build/`, `server/`, `README.md`, `INSTALLATION.md`, `SERVER_DEPLOYMENT.md`, `CHANGELOG.md`
- **Livrables :**
  - Exécutable Windows, exécutable Linux, serveur dédié Linux
- **Critères d'acceptation :**
  - Formats vérifiés avec `file`, tailles non nulles
  - Le serveur exporté démarre et accepte une connexion
- **Tests attendus :**
  - `Godot --headless --quit-after 600 --main-pack <pck> -- --server --port=17777` : `--quit-after` se place avant `--`, sinon Godot l'ignore

### T7-02

**Validation finale indépendante**

- **Phase / vague :** 7 / 7B
- **Agent :** 11 QA Engineer — `claude-opus-5-6`
- **Dépendances :** T7-01
- **Statut :** À faire
- **Chemins autorisés :** `TEST_REPORT.md`
- **Livrables :**
  - Rapport final avec preuves
  - Audit des 12 documents et de la liste MVP
- **Critères d'acceptation :**
  - Suite complète, 10 jours, 17 étapes et 4 joueurs exécutés sur le commit final
  - L'exécution native sous Windows est marquée « non vérifiée » si elle n'a pas eu lieu
- **Tests attendus :**
  - Tous les tests ci-dessus, plus un lancement graphique réel

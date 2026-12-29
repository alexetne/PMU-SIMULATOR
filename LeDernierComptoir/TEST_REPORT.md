# Le Dernier Comptoir — Rapport de tests (T4-01B)

**Verdict : la version n'est pas livrable en l'état. Un bug critique gèle le jeu au 6ᵉ message affiché en moins de 4 secondes.** Le reste du socle est solide : l'économie tient 10 jours, le parcours solo va jusqu'au rechargement, et quatre joueurs partagent le même monde sans doublon ni écart. Douze autres bugs sont confirmés ; plusieurs concernent des achats qui ne produisent aucun effet.

Testé le 29 décembre 2026 sur `main` à `d13eb23`, Godot 4.8.stable.official.6b1d9928d, macOS 26.6.2, Apple M5 Pro, sans affichage (`--headless`). Aucun fichier de `game/` n'a été modifié.

## Résultats

| Test | Réussies | Échouées | Anomalies | Résultat |
|:---|---:|---:|---:|:---|
| `test_economy_and_pricing.gd` | 246 | 0 | 0 | **PASS** |
| `test_inventory_and_suppliers.gd` | 221 | 2 | 1 | **FAIL** (B4) |
| `test_upgrades_and_construction.gd` | 459 | 5 | 0 | **FAIL** (B1, B2, B3, B5) |
| `test_save_and_migration.gd` | 248 | 4 | 0 | **FAIL** (B6, B7) |
| `test_simulation_and_npc.gd` | 1 945 | 8 | 1 | **FAIL** (C0, B3, B8 à B12) |
| `test_economy_soak_10days.gd` | 1 342 | 0 | 1 | **PASS** |
| `test_e2e_17_steps.gd` | 96 | 0 | 2 | **PASS** |
| `test_multiplayer_4p.sh` | 419 | 0 | 0 | **PASS** |
| **Total** | **4 976** | **19** | **5** | **4 PASS, 4 FAIL** |

`tools/test_runner.sh` lance les sept fichiers `.gd` : `Total : 7 | PASS : 3 | FAIL : 4`, code 1, en 55 s. Il ne lance pas le test à quatre joueurs, qui a sa propre commande. Les 19 échecs correspondent à 13 bugs du jeu.

Un **échec** contredit une règle écrite (GAME_DESIGN, ARCHITECTURE, NETWORKING) ou bloque le jeu. Une **anomalie** est un comportement douteux sans règle claire : elle est signalée sans faire échouer la suite.

```bash
LeDernierComptoir/tools/test_runner.sh
bash LeDernierComptoir/tests/test_multiplayer_4p.sh        # KEEP_LOGS=1 garde les journaux
```

## Bugs, par priorité

Les chemins partent de `game/scripts/`.

| # | Gravité | Bug | Emplacement |
|:---|:---|:---|:---|
| C0 | **Critique** | Le 6ᵉ message du HUD gèle le jeu | `ui/hud_controller.gd:796` |
| B6 | Haute | Un joueur absent reste présent après rechargement | `player/player_system.gd:446` |
| B1 | Haute | La décoration n'améliore pas la satisfaction | `customers/customer_brain.gd:183` |
| B2 | Haute | Sols et poubelles ne ralentissent pas la saleté | `simulation/maintenance_system.gd:86` |
| B3 | Haute | Les plateaux ne servent à rien | `player/player_system.gd:369` |
| B7 | Moyenne | Une sauvegarde mal formée masque toutes les autres | `save_system/save_manager.gd:101` |
| B8 | Moyenne | Charges fixes non réduites pour une journée courte | `economy/economy_system.gd:307` |
| B4 | Moyenne | Les meubles de rangement n'ajoutent aucune place | `inventory/inventory_system.gd:89` |
| B5 | Moyenne | On peut vendre la chaise d'un client assis | `construction/construction_system.gd:147` |
| B9 | Moyenne | Avantages d'habitués absents | aucun code |
| B10 | Moyenne | Patrick ne peut pas être appelé | `simulation/maintenance_system.gd:214` |
| B11 | Basse | « La livraison d'un autre village » ne bloque rien | aucun code |
| B12 | Basse | `reputation_weight` ignoré | aucun code |

### C0 — Gel complet du jeu
`show_toast()` retire les messages en trop avec `while get_child_count() > 5: get_child(0).queue_free()`. Or `queue_free()` n'agit qu'en fin d'image : le compte ne baisse jamais, la boucle est sans fin et la mémoire gonfle (8 Go relevés en 14 s).
- **Reproduction :** ouvrir `Main.tscn`, nouvelle partie, puis six actions refusées en moins de 4 s, par exemple six fois `close_bar` bar fermé. Une rafale de clics sur « Appliquer » dans les prix suffit aussi, à cause des refus de la limite de commandes.
- **Attendu :** les anciens messages disparaissent. **Obtenu :** le processus ne répond plus ; le test l'arrête au bout de 15 s.
- **Portée sur les autres tests :** l'essai des boutons, le parcours solo et les clients à quatre joueurs vident eux-mêmes la liste des messages. Sans cela, ils risqueraient de geler. Leurs résultats ne prouvent donc pas qu'une vraie partie est à l'abri de C0.

### B6 — Joueurs fantômes
`from_save_dict()` remet tous les joueurs enregistrés parmi les actifs, même absents.
- **Reproduction :** sauvegarder avec le joueur 1001, recharger sans lui, puis poser un meuble à sa place.
- **Attendu :** seul le joueur 1 est actif. **Obtenu :** `get_active_peer_ids()` = `[1001, 1]` et la pose est refusée (`ERR_NAV_BLOCKED`).
- Constaté dans un seul processus. Le test réseau ne le montre pas, car les quatre joueurs reviennent tous après le redémarrage.

### B1 — Décoration sans effet
Le calcul de satisfaction cherche `get_appeal()`, qui n'existe pas ; la construction expose `get_total_appeal_bonus()` (`construction_system.gd:182`). Le garde `has_method` masque l'erreur.
- **Reproduction :** acheter pour 790 € de rénovations et de décoration (+12,7 d'attrait), puis comparer la satisfaction d'un même client.
- **Attendu :** +1,905 point. **Obtenu :** 0.

### B2 — Hygiène des meubles sans effet
Même cause : `get_cleanliness_decay_mult()` n'existe pas dans la construction.
- **Reproduction :** poser le sol en damier (×0,96) et une poubelle (×0,92).
- **Attendu :** saleté ×0,8832. **Obtenu :** ×1.

### B3 — Plateaux sans effet
`tray_capacity` (2, puis 4) n'est lu par aucune règle de jeu.
- **Sans plateau :** `take` avec `quantity = 10` est accepté, alors qu'on ne devrait porter qu'un article.
- **Avec le Plateau en Zinc (95 €) :** une seconde boisson est refusée (`ERR_HANDS_FULL`).

### B7 — Une sauvegarde mal formée masque les autres
La ligne 101 compare la version à un nombre sans vérifier son type.
- **Reproduction :** placer dans le dossier un fichier contenant `"schema_version": "2"` (texte).
- **Attendu :** `ERR_SAVE_CORRUPTED` pour ce fichier, les autres restent listés. **Obtenu :** `SCRIPT ERROR` (« Invalid operands 'String' and 'int' »), `load_world()` rend `{}` et `list_saves()` ne rend plus rien.
- Le jeu n'écrit jamais ce format lui-même : il faut un fichier modifié ou abîmé.

### B8 — Charges fixes d'une journée courte
GAME_DESIGN §3 multiplie clients, charges et salaires par `durée / 900`. Clients et salaires suivent la règle, pas les charges.
- **Reproduction :** jouer une journée de 450 s. **Attendu :** 31,50 €. **Obtenu :** 63 €.
- Avec cette règle, une journée de 1 800 s paierait à l'inverse deux fois trop peu (déduit, non mesuré).

### B4 — Meubles de rangement
Les capacités ne lisent que les améliorations, jamais le `capacity_bonus` des meubles.
- **Étagère de réserve (+30) :** 160 au lieu de 190. **Rayonnage (+12) :** le rayon reste à 24.

### B5 — Chaise occupée
La vérification appelle `is_seat_occupied()`, absent du système des clients.
- **Reproduction :** asseoir un client, puis revendre sa chaise. **Attendu :** refus. **Obtenu :** vendue 9 €.

### B9 — Avantages des habitués à 75 de relation
- **Gérard** (patience +10 % quand il est au comptoir) : 55 s au lieu de 60,5 s.
- **Camille** (un article favorable, +3, par semaine) : aucun article en sept jours.
- **Monique, René et Henri :** aucun code trouvé à la lecture ; non mesuré. Seuls Luc et Patrick ont du code.

### B10 — Patrick
La réparation à 45 €, moitié prix à 75 de relation (GAME_DESIGN §4.7), est écrite dans `repair_with_patrick()`, mais aucune commande ne l'appelle. Seule la réparation manuelle de 25 s est accessible.

### B11 et B12 — Données sans effet
`blocks_delivery_zone` et `reputation_weight` sont dans les données et dans GAME_DESIGN, mais aucun code ne les utilise. Ces deux contrôles sont des recherches dans le code source, pas des mesures en jeu.

## Anomalies à trancher

| # | Constat | Emplacement |
|:---|:---|:---|
| A1 | Une commande est livrée pendant que le jeu est en pause. | `suppliers/supplier_system.gd:240` |
| A2 | On peut parler à Gérard à 6 h 30, bar fermé, alors qu'il est absent. | `narrative/narrative_system.gd:222` |
| A3 | La propreté est à 100 tous les soirs ; le modèle de GAME_DESIGN §6.5 suppose environ 68. Nettoyer une table rend 6 points, un client n'en coûte que 0,45. | `simulation/maintenance_system.gd` |
| A4 | Chaque carton est affiché deux fois, par deux scripts. Les taches semblent suivre le même schéma (lecture seule). | `main/world_session_binder.gd:393`, `player/interaction_controller.gd:111` |
| A5 | Le regard touche la zone de livraison (0,25 m) et jamais le carton posé dedans (0,22 m). On peut seulement le « recevoir », pas le prendre en main. | `player/interaction_controller.gd:111` |

Écarts avec la documentation, vus à la lecture :
- Le verrou de caisse s'appelle `customer:<id>` dans le code (`networking/command_router.gd:439`) et `checkout:<id>` dans `NETWORKING.md:217`.
- Embaucher au-delà du maximum rend `ERR_ALREADY_DONE` (`employees/employee_system.gd:76`) ; `NETWORKING.md:146` annonce `ERR_CAPACITY_FULL`.

Six des sept suites `.gd` affichent aussi « ObjectDB instances were leaked at exit ». La cause n'a pas été cherchée : cela peut venir des tests comme du jeu.

## Endurance : jours 1 à 10

Un joueur simulé tient le bar seul, avec les vraies commandes, en temps accéléré (pas de 0,1 s). Moyenne de trois parties (graines 11, 23 et 37) :

| Jour | Entrés | Servis | Perdus | Ventes | Résultat | Caisse soir | Dette | Réputation | Propreté | Améliorations |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 35 | 32 | 0 | 405 € | 221 € | 297 € | 3 000 € | 42,2 | 100 | 5 |
| 2 | 40 | 38 | 0 | 409 € | 202 € | 317 € | 3 000 € | 47,4 | 100 | 6 |
| 3 | 43 | 40 | 2 | 398 € | 182 € | 336 € | 3 000 € | 49,8 | 100 | 6 |
| 4 | 45 | 41 | 1 | 442 € | 197 € | 350 € | 3 000 € | 53,5 | 100 | 7 |
| 5 | 50 | 42 | 7 | 410 € | 176 € | 507 € | 3 000 € | 55,4 | 100 | 7 |
| 6 | 54 | 42 | 8 | 411 € | 169 € | 657 € | 3 000 € | 56,8 | 100 | 7 |
| 7 | 45 | 40 | 1 | 387 € | 167 € | 782 € | 3 000 € | 61,5 | 100 | 7 |
| 8 | 47 | 41 | 4 | 419 € | 172 € | 182 € | 2 250 € | 64,8 | 100 | 7 |
| 9 | 49 | 42 | 3 | 406 € | 174 € | 386 € | 2 250 € | 69,5 | 100 | 7 |
| 10 | 52 | 38 | 11 | 366 € | 153 € | 496 € | 2 250 € | 70,4 | 100 | 7 |

- **Comparé à GAME_DESIGN §6.3 :** clients servis ×0,99, ventes ×1,11, résultat ×0,96. Le test accepte ±30 % en moyenne sur dix jours.
- **Écart de rythme :** le jour 1 rapporte trop (221 € pour 152 € visés) et le jour 10 pas assez (153 € pour 212 €). Le résultat baisse au fil des jours alors que la cible monte.
- **Intégrité :** aucun NaN, aucun stock négatif, aucune réservation oubliée, jamais plus de 370 € de résultat par jour.
- **Bar laissé à l'abandon dix jours :** caisse la plus basse 19,20 €, deux aides de René, réputation 0.
- **Avec les trois employés :** −248 € le premier jour, puis 55 à 106 € par jour, contre 153 à 221 € sans personnel. Embaucher semble donc peu rentable ; à vérifier avec de vrais joueurs.

## Quatre joueurs en ENet

Un serveur dédié et quatre clients, chacun dans son processus Godot et avec son fichier d'identité, reliés en UDP sur `127.0.0.1`. Pour chaque course, les quatre clients attendent la même heure à la milliseconde, puis envoient la commande.

Extrait du passage de référence (port 22397, 180 s ; ordre P1, P2, P3, P4) :

```text
ok   serveur dédié prêt (pid 51226)
ok   quatre clients lancés (pids 51235 51236 51237 51238)
course pickup_item_1     : ERR_NOT_FOUND, ERR_NOT_FOUND, OK, ERR_NOT_FOUND
course prepare_drink     : ERR_LOCKED, ERR_LOCKED, ERR_LOCKED, OK
course checkout_customer : ERR_ALREADY_DONE, ERR_ALREADY_DONE, ERR_ALREADY_DONE, OK
course checkout_begin    : OK, ERR_LOCKED, ERR_LOCKED, ERR_LOCKED
course place_furniture   : ERR_CELL_BLOCKED, OK, ERR_CELL_BLOCKED, ERR_CELL_BLOCKED
course prise_de_stock    : ERR_INSUFFICIENT_STOCK, ERR_INSUFFICIENT_STOCK, OK, OK
course pickup_crate      : OK, ERR_NOT_FOUND, ERR_NOT_FOUND, ERR_NOT_FOUND
course buy_upgrade       : ERR_ALREADY_DONE, ERR_ALREADY_DONE, OK, ERR_ALREADY_DONE
course pay_debt          : ERR_INSUFFICIENT_FUNDS, ERR_INSUFFICIENT_FUNDS, OK, OK
etat_avant_coupure       : 2612 révisions comparées entre les 4 clients
ok   P3 (pid 51237) tué en pleine partie          départ vu après 7952 ms
ok   P3 relancé (pid 52953) avec le même fichier d'identité
etat_apres_retour_P3     : 123 révisions comparées entre les 4 clients
ok   serveur (pid 51226) tué après sauvegarde
ok   serveur relancé (pid 53718), monde rechargé
état persisté            : jour 2, caisse 46.29 €, dette 2700.00 €, 18 meubles
Vérifications réussies : 419, échouées : 0 ; durée 180 s
TEST_OK test_multiplayer_4p
ok   aucun processus Godot orphelin
```

| Scénario | Résultat |
|:---|:---|
| Quatre connexions simultanées | Quatre joueurs chez tous ; un 5ᵉ est refusé (`ERR_SERVER_FULL`) ; écart de position 0,000 m à l'arrêt |
| Même client encaissé par quatre joueurs | Un seul gagnant, une seule vente au grand livre, montant égal au ticket |
| Même tasse (cinq fois), même carton | Un seul gagnant à chaque fois, aucun doublon |
| Meuble sur la même case | Un seul posé, un seul payé |
| Stock demandé par quatre joueurs | Deux prises servies par les 12 unités, deux refus, jamais négatif |
| Synchronisation | Même état chez les quatre clients à chaque révision comparée : jour, caisse, dette, réputation, propreté, stocks, et nombre de meubles, clients et objets |
| P3 coupé brutalement | Le monde continue ; la tasse de P3 tombe à ses pieds ; P3 retrouve sa place et le même état que les autres |
| Serveur sauvegardé, tué, relancé | Les quatre clients se reconnectent seuls ; jour, caisse, dette, réputation, stocks, meubles et amélioration conservés |

**Stabilité :** le scénario final a été joué deux fois de suite sans échec (180 s et 232 s). Le passage complet précédent avait un seul contrôle rouge, par ma faute : il cherchait la tasse de P3 par son identifiant, alors que le jeu en donne un nouveau à tout objet reposé. Il vérifie maintenant la place et le nombre exact de tasses.

## Ce qui n'a pas été vérifié

- **Windows** : aucun PC physique, ni jeu, ni export, ni serveur dédié.
- **Linux** : serveur dédié non lancé.
- **Internet réel** : ni NAT, ni redirection de port, ni pare-feu, ni latence, ni perte de paquets. Tout s'est joué sur une seule machine.
- **Réseau local** entre plusieurs machines.
- **Jeu exporté** : tests lancés depuis le projet, pas depuis un exécutable.
- **Image, son et performances** : tout a tourné sans affichage. Ni le rendu, ni l'audio entendu, ni la fluidité n'ont été jugés.
- **Clavier, souris, manette** : les commandes et les boutons sont déclenchés par script. Aucune personne n'a joué.
- **Longue durée en réseau** : trois à quatre minutes par passage, sur une journée écourtée et le début de la suivante. Les dix jours d'endurance sont en solo accéléré.
- **Coupure pendant une écriture sur disque** : testée avec des fichiers abîmés, pas avec une vraie panne de courant. Le serveur a été tué après sa sauvegarde, pas pendant.

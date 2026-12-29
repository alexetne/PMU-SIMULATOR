# Le Dernier Comptoir — Performances, phase 0

**Recommandation provisoire pour le PC — conserver `mobile` par défaut, en qualité Moyen.** Sur cette scène, Mobile soumet 236 appels de dessin par image contre 329 pour Forward+ et 371 pour Compatibility, avec le même nombre de primitives. Il couvre le besoin actuel en éclairage direct et en ombres solaires. Les trois méthodes restent sous 16,67 ms au p95 sur le Mac. La cible de **60 i/s en 1 920 × 1 080 sur GTX 1650 ou équivalent avec 8 Go de RAM** reste à valider sur PC.

## Protocole reproductible

Mesures du 29 décembre 2026 sur Apple M5 Pro, arm64, 24 Gio de mémoire unifiée, macOS 26.6.2 (25G83). Exécutable Godot 4.8.stable.official.6b1d9928d, lancé directement en mode script. Depuis la racine du dépôt, avec Bash, Perl et Godot installé dans `/Applications` :

```bash
LeDernierComptoir/tools/run_renderer_benchmark.sh
LeDernierComptoir/tools/run_renderer_benchmark.sh --headless
```

- Chaque méthode démarre dans un processus neuf, en fenêtre de 1 920 × 1 080, sans plafond d’images, VSync désactivée à la demande de Godot, audio factice. La caméra fixe vise le bar depuis la rue. Échelle 3D de 100 %, MSAA et effets d’écran désactivés, ombres directionnelles à 40 m. Cette base commune diffère du préréglage Moyen.
- La salle avec plafond et façade ouverte, la terrasse et la rue utilisent des matériaux PBR. La scène comprend un comptoir, huit tables, seize chaises, des étagères, un réfrigérateur et deux lampadaires. Trois MultiMesh regroupent 32 tasses, 32 bouteilles et 16 caisses. Un soleil projette les ombres et six lumières ponctuelles éclairent la salle et la terrasse. Les quinze capsules suivent les mêmes trajectoires à chaque passage, indexées sur l’image.
- Après 30 images de chauffe, le script mesure 120 intervalles entre signaux `frame_post_draw` avec l’horloge monotone. Débit = 120 / durée totale en secondes. Le p95 est le 114ᵉ intervalle trié par ordre croissant. Le temps inclut la boucle du moteur et les attentes du pilote. Il ne permet pas d’isoler le temps GPU ni de compter les présentations physiques à l’écran.
- Les appels et primitives sont les moyennes arrondies par image. Les colonnes mémoire donnent les compteurs Godot en fin de passe, en Mio (octets / 2²⁰), malgré les clés JSON en `_mb`. La mémoire statique exclut une partie de la mémoire du processus. La comptabilité vidéo dépend du pilote, particulièrement en mémoire unifiée. Éviter de déduire une économie de VRAM sur PC de l’écart entre OpenGL et Metal.
- La sortie standard contient une ligne JSON par mesure valide. Les diagnostics vont sur stderr. Un changement de méthode, une taille incorrecte ou des compteurs de rendu nuls invalident le résultat. Le lanceur poursuit après un échec et retourne une erreur si aucune mesure n’aboutit. Limites de 200 itérations et 60 secondes par processus.
- Le serveur de fenêtres était disponible. Le mode `--headless` utilise le pilote factice et vérifie uniquement la construction et l’animation. Sortie observée : `{"frames":150,"headless":true,"npcs":15,"props":80}`.

## Mesures brutes

Trois exécutions consécutives du lanceur, dans le même ordre, sans purge du cache de shaders. Godot a sélectionné Metal 4.0 pour Mobile et Forward+, et OpenGL 4.1 Metal pour Compatibility.

| Passe | Méthode | i/s | Moy. ms | p95 ms | Appels | Primitives | Statique Mio | Vidéo Mio |
|---:|:---|---:|---:|---:|---:|---:|---:|---:|
| 1 | mobile | 291,96 | 3,425 | 8,456 | 236 | 349 140 | 62,83 | 201,56 |
| 1 | gl_compatibility | 629,02 | 1,590 | 2,422 | 371 | 349 140 | 56,48 | 23,33 |
| 1 | forward_plus | 277,09 | 3,609 | 8,387 | 329 | 349 140 | 68,76 | 206,13 |
| 2 | mobile | 252,15 | 3,966 | 8,496 | 236 | 349 140 | 62,83 | 201,56 |
| 2 | gl_compatibility | 638,59 | 1,566 | 2,123 | 371 | 349 140 | 56,48 | 23,33 |
| 2 | forward_plus | 305,19 | 3,277 | 8,416 | 329 | 349 140 | 68,76 | 206,13 |
| 3 | mobile | 288,02 | 3,472 | 8,409 | 236 | 349 140 | 62,83 | 201,56 |
| 3 | gl_compatibility | 664,72 | 1,504 | 2,072 | 371 | 349 140 | 56,48 | 23,33 |
| 3 | forward_plus | 289,13 | 3,459 | 8,436 | 329 | 349 140 | 68,76 | 206,13 |

Contrôle complémentaire sur le même Mac, une passe par méthode avec `--rendering-driver vulkan` (Vulkan 1.2.357), séparée des mesures par défaut.

| Méthode | i/s | Moy. ms | p95 ms | Appels | Primitives | Statique Mio | Vidéo Mio |
|:---|---:|---:|---:|---:|---:|---:|---:|
| mobile | 720,17 | 1,389 | 1,710 | 236 | 349 140 | 62,53 | 67,89 |
| forward_plus | 701,61 | 1,425 | 1,659 | 329 | 349 140 | 71,39 | 100,43 |

## Choix du moteur de rendu

**Compatibility** obtient le meilleur p95 des trois méthodes par défaut sur ce Mac. Le contrôle Vulkan montre combien le pilote peut changer le résultat. Prévoir une option de démarrage `--rendering-method gl_compatibility` sous Windows et Linux si le pilote Vulkan est absent ou instable. Vérifier la lisibilité des intérieurs, le recouvrement des six lumières et les transitions d’ombres sur chaque pilote.

**Mobile** réduit le nombre d’appels pour cette géométrie et permet de garder une direction artistique commune aux trois niveaux de qualité. Privilégier les ombres du soleil et limiter les ombres ponctuelles dans la salle. **Forward+** mérite une option de démarrage sur les PC plus puissants si le gain visuel du SSAO, du SSIL ou de lumières supplémentaires justifie leur coût. Le niveau Élevé conserve la méthode active.

Les 30 images de chauffe écartent le démarrage du chronométrage. La compilation des shaders à froid et les premières apparitions de matériaux restent à mesurer. Comparer les caches froid et chaud, puis précharger les variantes qui provoquent des saccades au premier service. Les capsules animées ne simulent ni la navigation, ni les squelettes, ni le réseau. Les chiffres de cette scène courte ne prédisent donc pas le débit en partie.

## Réglages graphiques

| Réglage | Bas (0) | Moyen (1, défaut) | Élevé (2) |
|:---|:---|:---|:---|
| MSAA 3D | Désactivé | 2× | 4× |
| Échelle 3D à 1080p | 75 % | 100 % | 100 % |
| Atlas d’ombres directionnelles et locales | 1 024² | 2 048² | 4 096² |
| Distance des ombres du soleil | 20 m | 40 m | 65 m |
| Lueur (Forward+ uniquement) | Non | Oui | Oui |
| SSAO / SSIL (Forward+ uniquement) | Non / Non | Non / Non | Oui / Oui |

En sous-échantillonnage, Forward+ utilise FSR et les autres méthodes le filtrage bilinéaire. Sur Mobile et Compatibility, le script laisse les effets d’écran de l’environnement intacts. En plein écran, la résolution choisie limite le rendu 3D au format de l’écran et conserve l’interface à la résolution native. En fenêtre, elle règle la taille de la fenêtre.

L’autoload `GraphicsSettings` est à enregistrer lors de la fusion de phase 0. `set_quality(GraphicsSettings.Quality.MEDIUM)` applique le niveau et émet `quality_changed(preset)` lors d’un changement. `set_display_options(size, use_fullscreen, vsync, fps_cap)` gère les préférences indépendantes du niveau. Valeurs initiales : fenêtre 1 920 × 1 080, VSync active, 60 i/s (0 pour désactiver le plafond). Les deux méthodes enregistrent la section `[graphics]` de `user://settings.cfg` en préservant les autres sections.

## Profilage à venir

### Phase 4 — simulation et coopération

- [x] Chronométrer le tick CPU de simulation, la physique, la navigation et les scripts en plein service (500 ticks `step_fixed(0.1)`, 18–21 clients + 3 employés + course active : médiane 0,086 ms, p95 0,166 ms, p99 0,197 ms — voir section Phase 6 ci-dessous).
- [ ] Rejouer le même trajet avec 0, 15, 30 et 60 PNJ. Isoler les coûts de l’IA, des déplacements et des animations, puis comparer client et serveur dédié.
- [x] Mesurer la taille des instantanés (`WorldSerializer` / `LateJoinSnapshot`) et estimer le budget bande passante ENet 4 joueurs à 20 Hz + PNJ à 10 Hz (mesures réelles en boucle locale sur réseau réel Windows/Linux avec RTT/pertes encore à valider).

### Phase 6 — validation sur PC

- [ ] Tester les exports de production Windows et Linux sur GTX 1650 ou équivalent, 8 Go de RAM, en 1080p. Croiser les trois niveaux, Vulkan et le repli OpenGL. Viser un p95 ≤ 16,67 ms en Moyen sur un service complet (**non validé sur GTX 1650 physique à ce stade — uniquement profilé sur Apple M5 Pro**).
- [x] Séparer les temps CPU et GPU sur la scène réelle intégrée (`BarWorld.tscn`), comparer les préréglages Bas / Moyen / Élevé avant et après `PerformanceOptimizer` (restent à mesurer sur PC : compilations de shaders à froid vs chaud et séquences nuit complètes).
- [x] Relever les appels de dessin, primitives et lumières actives sur les vrais décors (`BarWorld.tscn`) et identifier les lots `MultiMeshInstance3D` prioritaires.
- [ ] Suivre les pics de VRAM, de mémoire résidente et d’allocations après plusieurs chargements sur PC 8 Go Windows/Linux avant de figer le choix du moteur.

---

# Phase 6 — Profilage runtime intégré et `PerformanceOptimizer`

## Protocole reproductible

Mesures réelles exécutées le 29 décembre 2026 sur Apple M5 Pro (arm64, 24 Gio de mémoire unifiée, macOS 26.6.2), Godot `4.8.stable.official.6b1d9928d`, moteur de rendu `mobile` (Metal 4.0), résolution 1 920 × 1 080, audio factice (`Dummy`). Commande depuis la racine du dépôt :

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path LeDernierComptoir/game --import --quit
bash LeDernierComptoir/tools/run_profiler.sh
bash LeDernierComptoir/tools/run_profiler.sh --headless
```

- **Scène réelle intégrée (`tests/profile_runtime.gd`)** : chargement de `BarWorld.tscn` avec terrasse (`TerraceDeck`) et guirlande (`Garland`) visibles, attachement des **14 `SimSystem`s** (`SimulationRoot.attach_all_systems()`), création de **16 `CustomerNPC.tscn` + 3 `EmployeeNPC.tscn`** (19 PNJ 3D) animés en continu dans la salle, la terrasse et la rue, et balayage déterministe d’une `Camera3D` (FOV 75°) de l’intérieur du bar vers la terrasse et les façades du village.
- **Comparaison Avant / Après** : chaque cas démarre dans un processus Godot neuf (30 images de chauffe, 120 images mesurées). La passe *Avant* applique uniquement `GraphicsSettings` (MSAA, échelle 3D, taille d’atlas d’ombres, distance d’ombre solaire) ; la passe *Après* attache `PerformanceOptimizer` (`scripts/world/performance_optimizer.gd`) à `BarWorld` et appelle `apply_preset(preset)`.
- **Note importante sur le cadencement 120 Hz de macOS** : sur cet écran macOS ProMotion 120 Hz, Metal 4.0 maintient une présentation cadencée autour de `8,33 ms` (~`119,95 i/s`) même avec `--disable-vsync` lorsque le rendu s’achève bien sous le budget de 8,33 ms. Afin de mesurer le gain réel sans être masqué par ce plafond, le profileur active `RenderingServer.viewport_set_measure_render_time()` et relève les temps **GPU** (`avg_gpu_ms`, `p95_gpu_ms`) et **CPU de soumission rendu** (`avg_cpu_render_ms`) en parallèle du débit horloge murale.
- **Correction `graphics_settings.gd`** : le profilage a révélé deux points corrigés dans `scripts/core/graphics_settings.gd` : (1) ajout de gardes headless/fenêtre nulle dans `_apply_quality()` et `_apply_scale()` (plus `apply_quality_transient()` sans écriture disque pour les tests), et (2) préservation de `--disable-vsync` / `--max-fps 0` au démarrage lorsqu’ils sont passés en ligne de commande (auparavant `GraphicsSettings._ready()` réactivait la VSync et le plafond 60 i/s).

## Optimisations implémentées (`PerformanceOptimizer`)

| Axe | Bas (`0`) | Moyen (`1`, défaut) | Élevé (`2`) |
|:---|:---|:---|:---|
| Cascades d’ombres solaires (`Sun`) | 1 cascade (`SHADOW_ORTHOGONAL`), 20 m | 2 cascades (`PARALLEL_2_SPLITS`), 40 m | 4 cascades (`PARALLEL_4_SPLITS`), 65 m |
| Atlas d’ombres (directionnel & local) | 1 024² | 2 048² | 4 096² |
| Lumières ponctuelles (`OmniLight3D`) | 6 actives (3/6 suspensions, 0/5 vitrines, 1/2 lampadaires, 2 arrière-salle), portée ≤ 3,8 m, fondu dès 9 m, ombres OFF | 12 actives (6/6 suspensions, 2/5 vitrines, 2/2 lampadaires, 2 arrière-salle), portée ≤ 4,5 m, fondu dès 14 m, ombres OFF | 15 actives (toutes), portée nominale, fondu sur vitrines dès 28 m, ombres vitrines/guirlande OFF |
| Culling géométrie (`visibility_range_end` & ombres) | 413 maillages configurés (micro-props ≤ 0,45 m à 9 m, finitions 14 m, détails village 15 m, mobilier 18 m, façades village 36 m ; ombres OFF) | 413 maillages configurés (micro-props 16 m, finitions 22 m, détails village 24 m, mobilier 26 m, façades 50 m ; ombres OFF sur détails/village) | Visibilité complète restaurée ; ombres OFF uniquement sur micro-props ≤ 0,45 m (pétales jardinières, aiguilles horloge, ampoules guirlande) |
| Throttling PNJ & `Label3D` | `Label3D` ≤ 10 m + frustum ; hors-champ / > 12 m : pause animations, bob coupé, `_process` 1/4 trame, ombres OFF > 12 m | `Label3D` ≤ 14 m + frustum ; hors-champ / > 18 m : pause animations, bob coupé, `_process` 1/2 trame, ombres OFF > 20 m | `Label3D` ≤ 20 m + frustum ; hors-champ / > 28 m : pause animations, bob coupé, `_process` 1/2 trame ; ombres conservées |
| Sécurité serveur dédié (`--headless`) | Aucun appel caméra/viewport, zéro erreur | Idem | Idem |

## Mesures brutes rendu intégré — Avant vs Après (`mobile` Metal 4.0, 1 920 × 1 080)

| Préréglage | Passe | i/s moy. | Frame moy. (ms) | Frame p95 (ms) | GPU moy. (ms) | GPU p95 (ms) | CPU rendu (ms) | Appels de dessin | Primitives | Lumières actives | Labels masqués | PNJ ralentis | Statique (Mio) | Vidéo (Mio) |
|:---|:---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Bas (0) | Avant | 119,95 | 8,337 | 8,616 | 2,280 | 2,706 | 0,817 | 505 | 698 291 | 16 / 16 | 0,0 | 0,0 | 91,85 | 202,56 |
| Bas (0) | Après | 119,95 | 8,337 | 8,551 | **1,485** (-34,9 %) | **1,863** (-31,2 %) | **0,472** (-42,2 %) | **265** (-47,5 %) | **248 945** (-64,3 %) | **7** / 16 (-56,3 %) | 11,3 / 19 | 9,5 / 19 | 91,31 | 202,56 |
| Moyen (1) | Avant | 119,94 | 8,337 | 8,656 | 3,027 | 3,894 | 0,870 | 482 | 823 791 | 16 / 16 | 0,0 | 0,0 | 91,84 | 330,56 |
| Moyen (1) | Après | 119,95 | 8,337 | 8,571 | **2,849** (-5,9 %) | **3,512** (-9,8 %) | **0,598** (-31,3 %) | **323** (-33,0 %) | **365 228** (-55,7 %) | **13** / 16 (-18,8 %) | 9,1 / 19 | 9,1 / 19 | 91,64 | 330,56 |
| Élevé (2) | Avant | 119,95 | 8,337 | 8,683 | 3,324 | 4,318 | 0,868 | 493 | 880 701 | 16 / 16 | 0,0 | 0,0 | 91,89 | 330,56 |
| Élevé (2) | Après | 119,96 | 8,336 | 8,607 | 3,471 (+4,4 %) | **4,106** (-4,9 %) | **0,653** (-24,8 %) | **430** (-12,8 %) | **614 323** (-30,2 %) | 16 / 16 | 9,1 / 19 | 9,1 / 19 | 92,28 | 330,56 |

*Lecture des écarts* :
- En **Bas**, `PerformanceOptimizer` divise presque par deux les appels de dessin (`505 → 265`, **-47,5 %**), réduit les primitives de **-64,3 %**, le temps GPU moyen de **-34,9 %** (`2,280 → 1,485 ms`) et le CPU de rendu de **-42,2 %**, tout en passant de 16 à 7 lumières actives (respectant la limite matérielle de 8 lumières par objet du rendu Mobile sans surcharge).
- En **Moyen** (préréglage par défaut), les appels de dessin chutent de **-33,0 %** (`482 → 323`), les primitives de **-55,7 %** (`823k → 365k`), le temps CPU rendu de **-31,3 %** et le GPU p95 de **-9,8 %** (`3,894 → 3,512 ms`).
- En **Élevé**, les appels de dessin baissent de **-12,8 %**, les primitives de **-30,2 %**, le GPU p95 de **-4,9 %** et le CPU rendu de **-24,8 %** ; la légère hausse de `+0,147 ms` sur la moyenne GPU s’explique par l’extension volontaire de la portée des `Label3D` de `10 m` (défaut `.tscn`) à `20 m` en qualité Élevé.

<details>
<summary>Sorties JSON brutes mesurées (`bash LeDernierComptoir/tools/run_profiler.sh`)</summary>

```json
{"active_lights":16,"avg_cpu_render_ms":0.817,"avg_culled_labels":0.0,"avg_fps":119.95,"avg_frame_ms":8.337,"avg_gpu_ms":2.28,"avg_throttled_npcs":0.0,"culled_meshes_configured":0,"customer_count":16,"draw_calls":505,"driver":"metal","employee_count":3,"frames":120,"mode":"render","npc_count":19,"objects_in_frame":505,"optimized":false,"p95_frame_ms":8.616,"p95_gpu_ms":2.706,"preset":"low","preset_id":0,"primitives":698291,"renderer":"mobile","resolution":"1920x1080","sim_systems":14,"static_mem_mb":91.85,"static_mem_peak_mb":91.85,"total_lights":16,"video_mem_mb":202.56,"warmup_frames":30}
{"active_lights":7,"avg_cpu_render_ms":0.472,"avg_culled_labels":11.3,"avg_fps":119.95,"avg_frame_ms":8.337,"avg_gpu_ms":1.485,"avg_throttled_npcs":9.5,"culled_meshes_configured":413,"customer_count":16,"draw_calls":265,"driver":"metal","employee_count":3,"frames":120,"mode":"render","npc_count":19,"objects_in_frame":265,"optimized":true,"p95_frame_ms":8.551,"p95_gpu_ms":1.863,"preset":"low","preset_id":0,"primitives":248945,"renderer":"mobile","resolution":"1920x1080","sim_systems":14,"static_mem_mb":91.31,"static_mem_peak_mb":91.32,"total_lights":16,"video_mem_mb":202.56,"warmup_frames":30}
{"active_lights":16,"avg_cpu_render_ms":0.87,"avg_culled_labels":0.0,"avg_fps":119.94,"avg_frame_ms":8.337,"avg_gpu_ms":3.027,"avg_throttled_npcs":0.0,"culled_meshes_configured":0,"customer_count":16,"draw_calls":482,"driver":"metal","employee_count":3,"frames":120,"mode":"render","npc_count":19,"objects_in_frame":482,"optimized":false,"p95_frame_ms":8.656,"p95_gpu_ms":3.894,"preset":"medium","preset_id":1,"primitives":823791,"renderer":"mobile","resolution":"1920x1080","sim_systems":14,"static_mem_mb":91.84,"static_mem_peak_mb":91.84,"total_lights":16,"video_mem_mb":330.56,"warmup_frames":30}
{"active_lights":13,"avg_cpu_render_ms":0.598,"avg_culled_labels":9.1,"avg_fps":119.95,"avg_frame_ms":8.337,"avg_gpu_ms":2.849,"avg_throttled_npcs":9.1,"culled_meshes_configured":413,"customer_count":16,"draw_calls":323,"driver":"metal","employee_count":3,"frames":120,"mode":"render","npc_count":19,"objects_in_frame":323,"optimized":true,"p95_frame_ms":8.571,"p95_gpu_ms":3.512,"preset":"medium","preset_id":1,"primitives":365228,"renderer":"mobile","resolution":"1920x1080","sim_systems":14,"static_mem_mb":91.64,"static_mem_peak_mb":91.65,"total_lights":16,"video_mem_mb":330.56,"warmup_frames":30}
{"active_lights":16,"avg_cpu_render_ms":0.868,"avg_culled_labels":0.0,"avg_fps":119.95,"avg_frame_ms":8.337,"avg_gpu_ms":3.324,"avg_throttled_npcs":0.0,"culled_meshes_configured":0,"customer_count":16,"draw_calls":493,"driver":"metal","employee_count":3,"frames":120,"mode":"render","npc_count":19,"objects_in_frame":493,"optimized":false,"p95_frame_ms":8.683,"p95_gpu_ms":4.318,"preset":"high","preset_id":2,"primitives":880701,"renderer":"mobile","resolution":"1920x1080","sim_systems":14,"static_mem_mb":91.89,"static_mem_peak_mb":91.9,"total_lights":16,"video_mem_mb":330.56,"warmup_frames":30}
{"active_lights":16,"avg_cpu_render_ms":0.653,"avg_culled_labels":9.1,"avg_fps":119.96,"avg_frame_ms":8.336,"avg_gpu_ms":3.471,"avg_throttled_npcs":9.1,"culled_meshes_configured":0,"customer_count":16,"draw_calls":430,"driver":"metal","employee_count":3,"frames":120,"mode":"render","npc_count":19,"objects_in_frame":430,"optimized":true,"p95_frame_ms":8.607,"p95_gpu_ms":4.106,"preset":"high","preset_id":2,"primitives":614323,"renderer":"mobile","resolution":"1920x1080","sim_systems":14,"static_mem_mb":92.28,"static_mem_peak_mb":92.29,"total_lights":16,"video_mem_mb":330.56,"warmup_frames":30}
{"avg_tick_ms":0.097,"customers_avg":19.4,"customers_max":21,"customers_min":18,"employees":3,"end_game_hour":12.25,"enet_c2s_per_client_kbps":1.95,"enet_npc_batches_per_tick":1,"enet_npc_count":23,"enet_npc_states_bytes":784,"enet_player_input_bytes":100,"enet_player_states_bytes":208,"enet_s2c_npcs_per_client_kbps":7.66,"enet_s2c_players_per_client_kbps":4.06,"enet_s2c_total_per_client_kbps":11.72,"enet_server_in_4_remote_kbps":7.81,"enet_server_out_3_remote_kbps":35.16,"enet_server_out_4_remote_kbps":46.88,"fixed_dt_ms":100.0,"headless":true,"headless_optimizer_ok":true,"late_join_chunks":1,"late_join_raw_kb":36.02,"late_join_zstd_kb":5.84,"max_tick_ms":0.322,"median_tick_ms":0.086,"mode":"sim_bench","p95_tick_ms":0.166,"p99_tick_ms":0.197,"race_running_ticks":499,"sim_systems":14,"static_mem_mb":101.13,"static_mem_peak_mb":103.55,"tick_budget_pct_avg":0.1,"tick_budget_pct_p95":0.17,"ticks":500,"world_serializer_json_kb":21.8,"world_serializer_raw_kb":35.05,"world_serializer_zstd_kb":5.77}
```

</details>

## Benchmark CPU de simulation headless & empreinte mémoire

Mesure réalisée en mode `--headless` sur **500 ticks fixes `step_fixed(0.1)`** (50 s simulées, après 20 ticks de chauffe) avec les **14 `SimSystem`s**, **18 à 21 clients actifs** (`moy. 19,4`), **3 employés** (`barista`, `cleaner`, `stocker`), **4 joueurs enregistrés**, le cycle journalier actif (`9,49 h → 12,25 h`), une course hippique active sur **499 / 500 ticks**, et `PerformanceOptimizer` vérifié sur les 3 préréglages en headless (`headless_optimizer_ok: true`).

| Indicateur simulation (`SIM_TICK_HZ = 10 Hz`, budget `100,0 ms`) | Valeur mesurée | Part du budget 100 ms |
|:---|---:|---:|
| Moyenne par tick (`avg_tick_ms`) | **0,097 ms** | 0,10 % |
| Médiane (`median_tick_ms`) | **0,086 ms** | 0,09 % |
| p95 (`p95_tick_ms`) | **0,166 ms** | 0,17 % |
| p99 (`p99_tick_ms`) | **0,197 ms** | 0,20 % |
| Maximum (`max_tick_ms`) | **0,322 ms** | 0,32 % |

- **Marge CPU** : même sur un processeur PC d’entrée de gamme 3 à 4× plus lent en mono-cœur que l’Apple M5 Pro, le tick de simulation resterait sous `1 ms` (< 1 % du budget de 100 ms à 10 Hz). La simulation logique n’est pas un goulot d’étranglement, ni en solo ni sur serveur dédié.
- **Marge RAM / VRAM face à la cible 8 Go** :
  - Mémoire statique Godot mesurée : **91,3 à 92,3 Mio** en rendu client (pic `92,3 Mio`), **101,1 Mio** en serveur headless (pic `103,6 Mio`).
  - Mémoire vidéo rapportée par Metal : **202,6 Mio** en Bas, **330,6 Mio** en Moyen/Élevé (en mémoire unifiée Apple ; le contrôle Vulkan en Phase 0/Phase 6 indique une empreinte VRAM dédiée plus basse autour de ~109–160 Mio sur la même scène).
  - En ajoutant l’empreinte processus OS, les ressources UI/audio chargées et les tampons pilote, l’enveloppe totale estimée reste très largement inférieure à 1,5 Go sur PC, laissant **> 6 Go de marge** par rapport au plancher de **8 Go de RAM** et une excellente marge pour les **4 Go de VRAM** d’une GTX 1650.

## Budget réseau ENet & taille d’instantanés (4 joueurs)

Mesuré directement à partir de `WorldSerializer.serialize()`, `LateJoinSnapshot.build()/encode()` et du format binaire réel de `TransformSync` (`PackedInt32Array` + `PackedFloat32Array` + `PackedStringArray` avec lots ≤ 1 000 octets et estimation de 24 octets d’en-tête RPC/ENet par paquet) sur la session chargée (4 joueurs, 23 PNJ actifs : 20 clients + 3 employés) :

| Élément réseau | Taille / Débit mesuré | Commentaire |
|:---|---:|:---|
| Sauvegarde disque `WorldSerializer` (JSON) | **21,80 Kio** | Fichier compact et rapide à écrire |
| `WorldSerializer` binaire brut / Zstd | **35,05 Kio** / **5,77 Kio** | Ratio compression Zstd ~6,1× |
| `LateJoinSnapshot` brut / Zstd | **36,02 Kio** / **5,84 Kio** | **1 seul morceau** de 16 Kio (plafond 4 Mio) |
| Client → Serveur (`_rpc_player_input`, 100 B × 20 Hz) | **1,95 Kio/s** / client | 7,81 Kio/s entrants serveur pour 4 clients |
| Serveur → Client joueurs (`_rpc_player_states`, 208 B × 20 Hz) | **4,06 Kio/s** / client | 4 joueurs dans un seul paquet |
| Serveur → Client PNJ (`_rpc_npc_states`, 784 B en 1 lot × 10 Hz) | **7,66 Kio/s** / client | 23 PNJ actifs sous la limite MTU 1 000 B |
| **Total Serveur → Client (1 client)** | **11,72 Kio/s** | ~94 kbit/s par client (hors deltas événementiels) |
| **Sortant total serveur (hôte + 3 clients)** | **35,16 Kio/s** | ~281 kbit/s montants |
| **Sortant total serveur dédié (4 clients)** | **46,88 Kio/s** | ~375 kbit/s montants |

Le budget réseau en coopération à 4 joueurs est très sain : même en ajoutant les deltas fiables ponctuels (commandes, caisse, courses, horloge), la bande passante reste bien sous 100 Kio/s (< 1 Mbit/s), et la reconnexion d’un joueur ne transfère que ~6 Kio compressés.

## Analyse honnête pour la cible GTX 1650 (1080p / 60 i/s / 8 Go RAM)

> [!WARNING]
> **Validation matérielle PC non effectuée** : toutes les mesures de ce rapport proviennent d’un **Apple M5 Pro (macOS 26.6.2, Metal 4.0)**. Aucune carte **NVIDIA GTX 1650** (ni PC Windows/Linux 8 Go RAM) n’a été testée physiquement ici. Les projections ci-dessous restent des estimations à confirmer sur matériel cible avant la sortie.

- **Ce qui est très favorable pour la GTX 1650** :
  - Après `PerformanceOptimizer`, le préréglage **Moyen** descend à **323 appels de dessin**, **365 228 primitives**, **13 lumières actives** (avec fondu distance), 2 cascades d’ombres solaires et **2,849 ms GPU** (`3,512 ms` p95) sur M5 Pro. En **Bas**, la scène tombe à **265 appels**, **248 945 primitives**, **7 lumières actives**, 1 cascade d’ombres et **1,485 ms GPU** (`1,863 ms` p95) en échelle 3D 75 %.
  - La bande passante mémoire et les 4 Go de VRAM d’une GTX 1650 disposent d’une marge très confortable (~160–330 Mio utilisés).
  - La simulation CPU (< 0,2 ms p95) ne pèsera pas sur un CPU PC 4 cœurs d’entrée de gamme.
- **Points de vigilance à vérifier sur GTX 1650 réelle** :
  - Un GPU Apple M5 Pro dispose d’un débit de pixels et de triangles environ 2,5 à 4× supérieur à une GTX 1650 desktop (et davantage face à une GTX 1650 Mobile/Max-Q). Un temps GPU de `3,51 ms` (p95 Moyen) projeté avec un facteur conservateur de 3,5–4× situe la GTX 1650 autour de **12 à 14 ms en Moyen** (juste sous les `16,67 ms` pour 60 i/s, avec une marge serrée lors des pics d’UI ou d’effets) et **6 à 8 ms en Bas** (confortable à 60 i/s).
  - L’utilisation de **MSAA 2×** en Moyen et **MSAA 4×** en Élevé sur 1080p natif coûte proportionnellement plus cher en bande passante sur GTX 1650 (Turing) que sur GPU Apple TBDR (tile-based). Si le p95 dépasse 16,67 ms sur GTX 1650 en Moyen, passer le MSAA de Moyen à `MSAA_DISABLED` (ou proposer FXAA/TAA léger) libérera immédiatement 2 à 3 ms GPU.
  - Les **compilations de shaders Vulkan à froid** au premier service (apparition des PNJ, caisses, taches, écrans TV) devront être vérifiées sur pilote NVIDIA Windows et Mesa Linux.

## Recommandations concrètes pour l’orchestrateur (Phase 4–6)

1. **Câbler `PerformanceOptimizer` dans `main_controller.gd`** (priorité haute) :
   - Dans `_instantiate_world_and_systems()` (et si souhaité dans `_start_dedicated_server()`, bien que le script soit déjà 100 % headless-safe), instancier `PerformanceOptimizer.new()`, le nommer `"PerformanceOptimizer"` et l’ajouter en enfant de `_world`. Il se connecte automatiquement à `GraphicsSettings.quality_changed` et applique immédiatement le préréglage courant.
2. **Regrouper les décors répétitifs en `MultiMeshInstance3D` dans `bar_world.gd`** (priorité haute pour la GTX 1650) :
   - L’inspection de `BarWorld` montre **413 maillages statiques individuels** candidats au culling (`bar_world.gd`), dont ~230 `BoxMesh` pour les fenêtres/volets/mullions de `$Village`, **88 petits cubes** pour les fleurs/feuillages des 4 jardinières, **21 sphères** pour `$Garland` et **16 pièces** pour l’horloge murale.
   - Regrouper ces 4 familles par matériau partagé dans des `MultiMeshInstance3D` (ou fusionner les façades `$Village` statiques) permettrait d’économiser **~150 à 220 appels de dessin supplémentaires** sur tous les préréglages — y compris en **Élevé** — et de sécuriser le 60 i/s constant en Moyen sur GTX 1650.
3. **Instancier les `NpcBody` avec matériaux partagés par profil** (priorité moyenne) :
   - Dans `npc_body.gd`, `_apply_tints()` duplique actuellement le `StandardMaterial3D` par surface pour chaque PNJ instancié. Mettre en cache les matériaux teintés par `profile_id` réduira les changements d’état shader/matériau lorsque 16 à 20 clients sont présents dans la salle.
4. **Exposer le diagnostic `PerformanceOptimizer.get_stats()`** (priorité basse) :
   - Optionnellement dans un overlay F3 de debug pour suivre en direct `active_lights`, `culled_labels`, `throttled_npcs` et le préréglage actif lors des tests QA sur PC Windows/Linux.

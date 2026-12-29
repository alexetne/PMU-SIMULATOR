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

- [ ] Chronométrer le tick CPU de simulation, la physique, la navigation et les scripts au repos et en plein service. Relever médiane, p95 et p99 par rapport au pas de simulation.
- [ ] Rejouer le même trajet avec 0, 15, 30 et 60 PNJ. Isoler les coûts de l’IA, des déplacements et des animations, puis comparer client et serveur dédié.
- [ ] Mesurer avec ENet les octets/s entrants et sortants par client et par serveur, les paquets/s, les pointes de réplication, le RTT et les pertes selon le nombre de joueurs.

### Phase 6 — validation sur PC

- [ ] Tester les exports de production Windows et Linux sur GTX 1650 ou équivalent, 8 Go de RAM, en 1080p. Croiser les trois niveaux, Vulkan et le repli OpenGL. Viser un p95 ≤ 16,67 ms en Moyen sur un service complet.
- [ ] Séparer les temps CPU et GPU, consigner le p99, les images au-delà de 33 ms et les compilations à froid puis à chaud. Rejouer les passages salle, terrasse et rue de jour et de nuit.
- [ ] Relever les appels de dessin, primitives et passes d’ombres par vue. Comparer les lots MultiMesh et les distances d’ombres avec les vrais décors.
- [ ] Suivre les pics de VRAM, de mémoire résidente et d’allocations après plusieurs chargements. Vérifier la stabilité sur 8 Go et la qualité des ombres et de l’éclairage avant de figer le choix du moteur.

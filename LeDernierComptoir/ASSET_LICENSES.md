# Registre des créations du studio — Le Dernier Comptoir

Les 29 modèles et les 8 textures ci-dessous sont des créations originales du studio pour *Le Dernier Comptoir*. Le studio conserve les droits sur ces ressources sous licence propriétaire. Leur utilisation, leur modification et leur distribution dans le jeu et ses versions de développement sont autorisées. Toute redistribution indépendante requiert l'accord du studio.

Le script `tools/generate_3d_assets.py` produit les maillages, matériaux, motifs, illustrations et lettres de l'enseigne avec Blender 5.3.1 et NumPy. Aucun modèle, cliché, fichier de police, logo ou visuel de marque tiers n'est incorporé. Les fichiers `.import` sont des paramètres techniques de Godot. Les licences des outils de production restent distinctes de celles des ressources.

## Modèles dans `game/assets/models/`

| Fichier | Désignation |
|---|---|
| `bistro_chair.glb` | Chaise cannée à dossier croisé |
| `bistro_table.glb` | Guéridon en bois cerclé de laiton |
| `cash_register_modern.glb` | Caisse à écran incliné |
| `cash_register_vintage.glb` | Caisse mécanique à touches et manivelle |
| `chalkboard_sign.glb` | Ardoise sur chevalet |
| `character_stylized.glb` | Personnage à casquette et tablier |
| `cleaning_mop.glb` | Balai à franges |
| `coffee_cup.glb` | Tasse, café et soucoupe |
| `coffee_machine_basic.glb` | Machine à expresso à un groupe |
| `coffee_machine_pro.glb` | Machine à expresso à deux groupes |
| `counter_old.glb` | Module de comptoir ancien |
| `counter_renovated.glb` | Module rénové en chêne, zinc et laiton |
| `delivery_crate.glb` | Caisse de livraison à lattes |
| `drink_glass.glb` | Verre de boisson ambrée |
| `facade_awning_new.glb` | Store rayé bordeaux à galon doré |
| `facade_awning_old.glb` | Store rayé délavé |
| `fridge_basic.glb` | Réfrigérateur d'appoint émaillé |
| `fridge_pro.glb` | Vitrine réfrigérée à deux battants |
| `newspaper_stand.glb` | Présentoir de presse à trois niveaux |
| `serving_tray.glb` | Plateau de service en zinc |
| `shelf_unit.glb` | Rayonnage garni du bar et de la réserve |
| `street_lamp.glb` | Réverbère de village |
| `tap_dispenser.glb` | Tireuse à deux becs |
| `terrace_table.glb` | Guéridon de terrasse émaillé |
| `tobacco_cabinet.glb` | Meuble fermé à tiroirs |
| `trash_bin.glb` | Poubelle à pédale |
| `wall_tv.glb` | Télévision murale |
| `wc_sink.glb` | Lavabo sur colonne |
| `wc_toilet.glb` | Cuvette et réservoir |

## Textures dans `game/assets/textures/`

| Fichier | Désignation |
|---|---|
| `affiche_loirette.png` | Affiche illustrée du village fictif de Loirette |
| `aged_plaster.png` | Plâtre ancien, motif raccordable |
| `checkerboard.png` | Carrelage en damier, motif raccordable |
| `cobblestone.png` | Pavés de la rue, motif raccordable |
| `enseigne_comptoir.png` | Enseigne originale « LE DER. COMPTOIR — CAFÉ • TABAC • PRESSE » |
| `facade_stucco.png` | Crépi extérieur, motif raccordable |
| `oak_floor.png` | Lames de chêne, motif raccordable |
| `terracotta.png` | Carreaux de terre cuite, motif raccordable |

## Audio dans `game/assets/audio/`

Les 17 sons sont des créations originales du studio, soumises aux mêmes conditions de licence propriétaire que les modèles et les textures. Le script `tools/generate_audio_assets.py` synthétise chaque son en Python à partir d’oscillateurs, de bruit filtré et d’enveloppes. Les motifs de course et de récompense sont des compositions originales. Aucun échantillon tiers, enregistrement externe ou extrait de musique préexistante protégée n’est utilisé.

Les fichiers WAV sont en PCM mono 16 bits à 44,1 kHz. Les trois ambiances comportent un fondu enchaîné d’une seconde au raccord. Les fichiers `.import` règlent la lecture en boucle dans Godot.

| Fichier | Désignation |
|---|---|
| `coffee_brew.wav` | Pompe et vapeur de la machine à expresso |
| `cup_clink.wav` | Tintement d’une tasse en céramique |
| `cash_register.wav` | Tiroir et sonnette de la caisse mécanique |
| `door_bell.wav` | Carillon en laiton de la porte du café |
| `footstep_wood.wav` | Pas sur le parquet en chêne |
| `pickup_item.wav` | Prise en main d’un objet |
| `place_furniture.wav` | Choc d’un meuble posé sur le sol |
| `clean_scrub.wav` | Frottement d’une brosse |
| `machine_breakdown.wav` | Ratés et arrêt d’une machine |
| `repair_wrench.wav` | Clics d’une clé à cliquet |
| `race_fanfare.wav` | Courte fanfare des courses fictives du village |
| `ui_click.wav` | Clic de l’interface |
| `quest_complete.wav` | Accord de fin de mission |
| `day_end_bell.wav` | Cloche de fermeture |
| `crowd_murmur_loop.wav` | Brouhaha du café en boucle |
| `rain_ambience_loop.wav` | Pluie sur le village en boucle |
| `village_street_loop.wav` | Brise et grondement lointain de la rue en boucle |

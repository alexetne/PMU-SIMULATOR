# Le Dernier Comptoir

Simulateur de gestion d’un bar-tabac de village français pour PC, développé avec Godot 4.8. L’objectif est de tenir le comptoir seul ou à plusieurs, de gérer les stocks et les fournisseurs, puis d’aménager l’établissement. Le serveur dédié est configuré pour quatre joueurs par défaut.

**Version 0.1.0 · Phase 0.** Le socle comprend les commandes, les outils de test et les exports Windows et Linux. Sur une branche sans scène principale, on peut importer le projet et fabriquer les paquets. Pour jouer ou accepter des connexions, il faut aussi intégrer la scène de démarrage et le code du jeu.

## Démarrage rapide

Depuis le dossier `LeDernierComptoir/`, sur macOS avec Godot installé dans Applications, ouvrir le projet avec les commandes suivantes.

```bash
source tools/env.sh
"$GODOT_BIN" --editor --path game
```

Dans un autre terminal, depuis le même dossier, lancer les vérifications et les exports souhaités. Les exports nécessitent les modèles Godot **4.8.stable**.

```bash
./tools/test_runner.sh
./tools/export_all.sh             # les trois cibles
./tools/export_all.sh --server    # uniquement le serveur Linux
```

Sous Linux, définir au préalable `export GODOT_BIN="$(command -v godot)"` si l’éditeur se nomme `godot`. Pour Windows, voir [Installation](INSTALLATION.md).

## Commandes prévues

Les actions de `game/project.godot` utilisent la position physique des touches. Leur effet dépend de la scène active.

| Action | AZERTY | QWERTY |
| --- | --- | --- |
| Avancer, gauche, reculer, droite | Z Q S D | W A S D |
| Se déplacer avec les flèches | ↑ ← ↓ → | ↑ ← ↓ → |
| Courir / s’accroupir | Maj / Ctrl | Maj / Ctrl |
| Interagir / action secondaire | E / F | E / F |
| Déposer un objet | G | G |
| Inventaire | Tab ou I | Tab ou I |
| Fournisseurs / construction | B / C | B / C |
| Rotation gauche / droite | A / R | Q / R |
| Améliorations / tableau de bord | U / K | U / K |
| Quêtes / employés | J / H | J / H |
| Pause | Échap | Échap |

## Repères dans le dépôt

| Dossier | Contenu |
| --- | --- |
| `game/` | Projet Godot, ressources embarquées et préréglages d’export |
| `assets/` | Sources artistiques hors du projet Godot |
| `tools/` | Environnement, tests et fabrication des paquets |
| `tests/` | Scripts autonomes `test_*.gd` dès l’ajout des premiers tests |
| `server/` | Lanceur, configuration, unité systemd et Dockerfile |
| `build/` | Sorties locales `windows/`, `linux/` et `dedicated-server/` |
| `docs/` | Notes complémentaires du projet |

## Guides

- [Installation](INSTALLATION.md) pour préparer un poste, lancer le jeu et produire les exports.
- [Déploiement du serveur](SERVER_DEPLOYMENT.md) pour configurer le réseau, le service Linux et les sauvegardes.
- [Journal des versions](CHANGELOG.md) pour suivre les changements.

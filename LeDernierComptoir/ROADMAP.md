# Feuille de route — Le Dernier Comptoir

Huit phases, chacune fermée par une **porte**. Une porte est franchie lorsque chaque critère est accompagné d'une preuve d'exécution : sortie de test, mesure ou capture. Un critère non exécuté est noté « non vérifié », jamais « réussi ».

Tickets détaillés : [BACKLOG.md](BACKLOG.md).

## Ordre d'exécution

```text
Phase 0 ─► Phase 1 ─► Phase 2 ─► Phase 3 ─► Phase 5 ─► Phase 6 (art) ─► Phase 4 (tests) ─► Phase 7
                                 + réseau                               + optimisation
                                   (T4-03)                              + équilibrage
```

Le réseau n'attend pas la phase 4 : il existe dès la phase 1 et il est complété pendant la phase 3. La campagne de tests à quatre joueurs passe après le contenu, pour valider le jeu réellement livré.

| Phase | Objectif | Tickets |
|---|---|---|
| 0 | Socle, contrats, données | T0-01 à T0-04 |
| 1 | Tranche verticale jouable | T1-01 à T1-06 |
| 2 | Journée complète | T2-01 à T2-04 |
| 3 | Progression | T3-01 à T3-04 |
| 4 | Multijoueur validé | T4-01, T4-03, T4-04 |
| 5 | Contenu | T5-01 à T5-03 |
| 6 | Finition | T6-01, T6-02, T4-02 |
| 7 | Livraison | T7-01, T7-02 |

## Contrôles communs à toutes les portes

1. `--import` se termine sans erreur sur un clone neuf.
2. `tools/test_runner.sh` est vert, et chaque test affiche son marqueur `TEST_OK`.
3. Le jeu démarre en rendu réel et en `--headless`, sans ligne `ERROR` dans la sortie.
4. `DataLoader.get_errors()` renvoie une liste vide.
5. L'auteur d'un ticket n'est pas celui qui le valide.
6. Aucun bouton ni menu sans effet.

---

## Phase 0 — Initialisation

**Livrables :** dépôt Git, projet Godot 4.8, documents d'architecture, GDD, données JSON, benchmark de rendu, chaîne d'export, lanceur de tests.

**Porte G0**

- [ ] Les quatre tickets T0 sont fusionnés sans conflit.
- [ ] Les autoloads `AppLogger`, `EventBus`, `DataLoader` et `GraphicsSettings` sont déclarés dans cet ordre.
- [ ] `DataLoader` charge les huit fichiers de T0-02 sans erreur.
- [ ] Le moteur de rendu par défaut est choisi à partir de mesures.
- [ ] Un export vide se génère pour Windows et Linux.

## Phase 1 — Tranche verticale

**Livrables :** bar visitable, joueur contrôlable, un client, un café, un encaissement, une sauvegarde, une connexion à deux.

**Porte G1**

- [ ] Le joueur parcourt la salle, la réserve, les sanitaires, la terrasse et la rue sans traverser de mur.
- [ ] Un client entre, commande un café, est servi, paie et repart. La caisse augmente du bon montant.
- [ ] Sauvegarder, quitter et recharger redonne la même caisse et le même stock.
- [ ] Deux processus se connectent, se voient bouger, et un double encaissement ne crédite qu'une fois.
- [ ] Le solo passe par `CommandRouter`, vérifié par un test.

**Ne pas lancer la phase 2 tant que G1 n'est pas franchie.** Un défaut du chemin commande → delta → signal se paierait ensuite dans tous les modules.

## Phase 2 — Simulation

**Livrables :** cycle de journée, 12 archétypes et 7 habitants, stocks, fournisseurs, livraisons, service, entretien, bilan.

**Porte G2**

- [ ] Une journée complète se joue à la main, de la préparation au bilan.
- [ ] Dix journées accélérées se terminent, sans client bloqué, stock négatif ni valeur `NaN`.
- [ ] Le bilan du jour correspond à la somme des transactions, au centime près.
- [ ] Une erreur de livraison peut être constatée, signalée et remboursée.
- [ ] Vendre un produit réglementé à un mineur a une conséquence.

## Phase 3 — Progression

**Livrables :** 24 améliorations, mode construction, rénovations, employés, automatisation, changements visuels. En parallèle : multijoueur complet (T4-03).

**Porte G3**

- [ ] Chacune des 24 améliorations a un effet prouvé par un test.
- [ ] Un meuble mal placé est refusé avec une raison compréhensible, y compris s'il bloque le passage.
- [ ] Un employé tient son poste pendant une journée entière.
- [ ] Le bar change visiblement d'aspect.
- [ ] Sauvegarder et recharger conserve le mobilier, les améliorations et les employés.

## Phase 4 — Multijoueur

**Livrables :** arrivée en cours de partie, reconnexion, serveur dédié, campagne à quatre joueurs, corrections.

**Porte G4**

- [ ] Un serveur dédié et quatre clients, dans cinq processus réels, jouent une journée.
- [ ] Les six conflits de [NETWORKING.md](NETWORKING.md) §4 donnent le résultat attendu.
- [ ] Un joueur coupé en pleine action revient sans perte ni doublon.
- [ ] Le serveur redémarré retrouve la partie.
- [ ] À la fin, les cinq processus ont le même état : caisse, stock, mobilier, améliorations.
- [ ] Le jeu reste jouable avec 150 ms, 30 ms de gigue et 2 % de pertes simulés.
- [ ] La connexion par Internet est testée, ou déclarée « non vérifiée ».

## Phase 5 — Contenu

**Livrables :** introduction, chapitres, dialogues, lettres, 7 missions, 8 événements, courses fictives, sons, anglais.

**Porte G5**

- [ ] Chaque mission se termine dans un test.
- [ ] Tous les dialogues ont une sortie.
- [ ] Chaque choix d'événement produit l'effet annoncé.
- [ ] Le jeu est entièrement utilisable en français et en anglais.
- [ ] Aucune marque réelle, et la provenance de chaque ressource est consignée.

## Phase 6 — Finition

**Livrables :** direction artistique finale, animations, optimisation, équilibrage, prise en main.

**Porte G6**

- [ ] Les performances sont mesurées, avant et après optimisation, avec le matériel indiqué.
- [ ] L'objectif de 60 images par seconde en 1080p sur GTX 1650 est mesuré, ou déclaré « non vérifié ».
- [ ] Débit réseau inférieur à 32 Ko/s par client.
- [ ] La simulation de dix jours suit la courbe du GDD : ni faillite inévitable, ni richesse incontrôlée.
- [ ] Un nouveau joueur comprend la première journée sans aide extérieure.

## Phase 7 — Livraison

**Livrables :** exécutables Windows et Linux, serveur dédié, documentation, rapport final.

**Porte G7**

- [ ] Les trois exports sont générés par `tools/export_all.sh`.
- [ ] Le serveur exporté démarre et accepte une connexion.
- [ ] Les 17 étapes du scénario de validation passent sur le commit final.
- [ ] Les 12 documents demandés existent et décrivent le jeu livré.
- [ ] L'exécution sur une vraie machine Windows est prouvée, ou déclarée « non vérifiée ».

---

## Principaux risques

| Risque | Signe d'alerte | Réponse |
|---|---|---|
| Un module contourne `CommandRouter` | fonctionne en solo, pas chez un client | test à deux processus à chaque porte dès G1 |
| Faux succès de tests | code 0 sans marqueur `TEST_OK` | le lanceur exige le marqueur |
| PNJ bloqués après construction | clients immobiles | `would_block()` et test d'accessibilité |
| Économie qui s'emballe | caisse exponentielle sur 10 jours | bornes `modifier_caps`, simulation à chaque changement de données |
| Conflits de fusion | deux tickets sur un même fichier | chemins autorisés disjoints dans chaque vague |
| Périmètre trop large | une porte échoue deux fois | simplifier la fonctionnalité, le documenter, garder le jeu jouable |

## Hors MVP

Relais et intégration Steam, découverte automatique en LAN, chiffrement DTLS, migration d'hôte, langues autres que le français et l'anglais.

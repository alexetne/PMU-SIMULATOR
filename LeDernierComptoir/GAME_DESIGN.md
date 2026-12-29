# Le Dernier Comptoir : document de game design

> Version 1 du GDD, ticket T0-02. Moteur : Godot 4.8. Plateforme : PC, solo ou coopération jusqu'à 4 joueurs.
> Les valeurs chiffrées viennent des fichiers de `game/data/`. En cas d'écart, **le JSON fait foi**.

## Sommaire

1. [Vision](#1-vision)
2. [Univers](#2-univers)
3. [Boucle de jeu quotidienne](#3-boucle-de-jeu-quotidienne)
4. [Mécaniques](#4-mécaniques)
5. [Progression et arbre d'améliorations](#5-progression-et-arbre-daméliorations)
6. [Économie et rythme](#6-économie-et-rythme)
7. [Schémas JSON](#7-schémas-json)
8. [Règles de contenu](#8-règles-de-contenu)

---

## 1. Vision

**En une phrase.** Vous héritez du dernier bar-tabac d'un village français, de sa dette et de ses habitués ; à vous de le garder ouvert, seul ou entre amis, à la première personne.

**Fantasme du joueur.** Devenir la personne dont tout le village connaît le prénom. Au premier jour, on court après les cafés dans une salle jaunie. Au quinzième, on traverse une salle pleine, on salue Gérard sans regarder, et tout roule parce qu'on l'a organisé ainsi.

**Ton.** Chaleureux, pince-sans-rire, jamais méchant. L'humour vient des personnages et des situations. On rit avec le village, pas de lui.

| Pilier | Ce que cela impose |
|---|---|
| **Accessible** | Une touche d'interaction, des commandes lisibles au-dessus des têtes, aucun écran de défaite définitif. |
| **Immersif** | Tout se passe dans le lieu : on moud, on sert, on range, on encaisse à la main. Les améliorations se voient. |
| **Drôle** | Chaque journée produit au moins une anecdote à raconter. |
| **Cosy et stratégique** | La pression vient du choix (quoi acheter, qui servir, quand rembourser), pas de la punition. |

**Public et session.** Joueurs de simulation de gestion et groupes d'amis. Une journée dure 15 minutes par défaut ; une session agréable compte 2 à 4 journées.

## 2. Univers

### Saint-Rémy-sur-Loirette

Une place, un clocher qui retarde de quatre minutes, une fanfare qui ne connaît qu'un morceau, un arrêt de car. La boulangerie tient bon, la poste a fermé, et le bar-tabac est le dernier endroit où l'on se croise sans rendez-vous.

### L'héritage de Marcel

**Oncle Marcel Delacroix** a tenu le comptoir quarante ans. Il réparait la machine à café d'un coup de paume, faisait crédit à tout le monde et notait les dettes dans un carnet… que personne n'a retrouvé. Il laisse un fonds de commerce, 450 € en caisse, 3 000 € de dette et une arrière-salle condamnée.

Chaque tranche de dette remboursée débloque un souvenir :

| Tranche | Total remboursé | Souvenir débloqué |
|---|---|---|
| 1 | 750 € | Une photo de l'inauguration, retrouvée sous le tiroir-caisse. |
| 2 | 1 500 € | Le carnet de crédit : la moitié du village y figure, le Maire deux fois. |
| 3 | 2 250 € | La lettre où Marcel refuse la première offre de BétonPlus. |
| 4 | 3 000 € | L'acte de propriété, et la vraie raison pour laquelle il n'a jamais vendu. |

### M. Vasseur et BétonPlus

**M. Vasseur** dirige le groupe immobilier **BétonPlus**. Il veut raser le bar pour bâtir la « Résidence Les Terrasses du Bar », sans terrasse et sans bar. Toujours courtois, il passe déposer une offre de rachat après chaque échéance indicative manquée. Refuser ne coûte rien : la menace est narrative et n'interrompt jamais la partie. Quand la dette est soldée, il revient en client. Il commande un café. Il laisse un pourboire. C'est sa façon de perdre.

### Les sept habitués

Leur relation va de 0 à 100 et évolue avec le service et les choix d'événements.

| Habitué | Rôle | Réplique | Avantage |
|---|---|---|---|
| **Gérard**, 67 ans | Pilier de comptoir, ancien garde champêtre | « Moi je dis ça, je dis rien. Mais je le dis. » | À 75 de relation : ses histoires calment la file (patience des clients +10 % quand il est au comptoir). |
| **Monique**, 71 ans | Institutrice retraitée, agence de presse officieuse | « Je ne répète jamais rien. Donc écoutez bien. » | À 75 de relation : annonce la veille l'événement du lendemain. |
| **Patrick**, 48 ans | Plombier-chauffagiste et bricoleur universel | « C'est le joint. C'est toujours le joint. » | À 75 de relation : réparations à moitié prix. |
| **Luc**, 29 ans | Livreur des Messageries de Loirette | « J'avais noté l'adresse. Sur l'autre camion. » | À 75 de relation : probabilité d'erreur des Messageries divisée par deux. |
| **René**, 78 ans | Doyen du village, meilleur ami de Marcel | « Marcel l'aurait fait autrement. En moins bien. » | À 75 de relation : ajoute une anecdote inédite à chaque souvenir de Marcel débloqué. |
| **Camille**, 23 ans | Journaliste débutante à L'Écho de Loirette | « Je peux vous citer ? Trop tard, c'est noté. » | À 75 de relation : un article favorable par semaine (réputation +3). |
| **Henri Moreau**, 59 ans | Maire de Saint-Rémy-sur-Loirette | « En tant que Maire, et surtout en tant que client… » | À 75 de relation : prévient un jour avant chaque inspection. |

### Les archétypes de clients

| Archétype | Âge | Passage | Patience | Budget | En bref |
|---|---|---|---|---|---|
| Retraité matinal | 63–84 | 7 h – 11 h 30 | 100 s | 5–14 € | Lit le journal, commente le journal, repose le journal. |
| Ouvrier du chantier | 22–58 | 7 h – 14 h | 55 s | 10–27 € | Dix minutes de pause, pas onze. |
| Agriculteur entre deux champs | 30–68 | 7 h – 13 h | 90 s | 10–29 € | Gare le tracteur en double file. Personne ne dit rien. |
| Parent pressé | 28–49 | 7 h 30 – 18 h | 50 s | 8–22 € | Trois sacs, deux enfants, une minute. |
| Lycéen du car de 16 h | 16–17 | 16 h – 19 h | 70 s | 3–14 € | Jure qu'il a 18 ans « depuis longtemps ». Son sac à dos dit le contraire. |
| Apprentie en pause | 16–17 | 10 h – 18 h | 60 s | 5–14 € | Dix-sept ans, un CAP, et une carte d'identité « oubliée au vestiaire ». |
| Jeune adulte au visage d'ado | 18–24 | 11 h – 20 h | 70 s | 6–26 € | Vingt ans, en paraît quinze. Sa carte est usée à force de la montrer. |
| Touriste égaré | 25–72 | 10 h – 18 h 30 | 95 s | 13–35 € | Cherche le château. Il n'y a pas de château. |
| Télétravailleur nomade | 24–48 | 8 h 30 – 17 h 30 | 120 s | 8–21 € | Un crème, une prise, quatre visioconférences. |
| Cycliste du dimanche (tous les jours) | 26–70 | 8 h – 17 h | 75 s | 8–22 € | Claque des cales jusqu'au comptoir et parle de dénivelé. |
| Passionné de courses fictives | 35–80 | 9 h – 20 h | 105 s | 13–32 € | A un système infaillible. Il change chaque jour. |
| Émissaire de BétonPlus | 28–50 | 9 h – 18 h | 45 s | 6–19 € | Mesure la salle en pas pendant que son café refroidit. |

## 3. Boucle de jeu quotidienne

Une journée dure **900 secondes** par défaut, réglables de **300 à 1 800** (5 à 30 min). L'horloge va de 6 h 30 à 20 h 30, portes ouvertes de 7 h à 20 h ; une heure de jeu vaut donc environ 64 secondes. Les délais, la patience et les temps de préparation restent en secondes réelles : le nombre de clients, les charges fixes et les salaires sont multipliés par `durée / 900`, pour qu'une journée courte reste aussi rentable à la minute. Le bilan du soir met l'horloge en pause.

| # | Étape | Heure | Ce que fait le joueur | Décision intéressante |
|---|---|---|---|---|
| 1 | **Réveil** | 6 h 30 | Lit la météo, L'Écho et les ragots de Monique. | Anticiper l'affluence du jour. |
| 2 | **Mise en place** | 6 h 30 – 7 h | Allume la machine, garnit les rayons, balaie. | Que préparer en priorité en 30 secondes ? |
| 3 | **Ouverture** | 7 h | Retourne la pancarte. René est déjà devant. | Ouvrir prêt, ou ouvrir vite. |
| 4 | **Rush du matin** | 7 h – 10 h | Enchaîne cafés, croissants et journaux. | Servir dans l'ordre, ou grouper sur le plateau. |
| 5 | **Livraisons** | dès 7 h | Contrôle les bons, range les cartons. | Vérifier Luc, ou lui faire confiance (erreur). |
| 6 | **Première course fictive** | 9 h 30 | Vend des tickets virtuels aux clients majeurs, allume la télévision. | Encaisser les tickets, ou servir la salle. |
| 7 | **Midi** | 12 h – 14 h | Sert casse-croûte et boissons ; deuxième course à 12 h. | Réapprovisionner maintenant, ou tenir. |
| 8 | **Creux de l'après-midi** | 14 h – 16 h | Nettoie, répare, réaménage, commande. | Entretenir, ou produire. |
| 9 | **Car de 16 h** | 16 h – 19 h | Accueille les lycéens et vérifie les âges. | Contrôler (3 s) alors que la file s'allonge. |
| 10 | **Apéritif et dernières courses** | 17 h – 20 h | Sert les habitués, arbitre les débats. | Soigner la relation, ou la cadence. |
| 11 | **Fermeture** | 20 h – 20 h 30 | Encaisse, nettoie, jette les périmés. | Brader avant la fermeture, ou jeter. |
| 12 | **Bilan et stratégie** | pause | Lit le bilan, commande, améliore, recrute, rembourse. | Investir, ou solder la dette. |

**Le « encore une journée ».** Le bilan affiche toujours trois choses : ce qui a marché, l'amélioration la plus proche (« encore 42 € »), et une accroche pour demain.

### Contenu du MVP

En 30 à 60 minutes et plus (2 à 4 journées de 15 minutes), un joueur solo achète 5 améliorations dès le premier soir et environ 7 au quatrième. Il rencontre les sept habitués, gère ses premiers refus de vente, subit au moins une livraison de Luc et peut viser la première tranche de dette.

- **Journée 1, guidée.** Servir un café, encaisser, regarnir un rayon, refuser une vente à un mineur, commander, acheter une amélioration. Aucune panne ce jour-là.
- **Journée 2.** Les pannes deviennent possibles, comme l'averse et la livraison d'un autre village.
- **Journée 3.** Fanfare et inspection du Maire entrent en jeu.

## 4. Mécaniques

### 4.1 Service au bar

1. Le client entre, choisit 1 à 3 articles (15 %, 45 % et 40 %) selon ses préférences et son budget, puis fait la queue.
2. Le joueur prépare au poste demandé. Machine à café, tirage et comptoir réglementé **occupent le joueur** ; étagères et présentoir à journaux sont en **libre-service** et ne demandent que l'encaissement.
3. Il porte la commande : 1 article à la fois au départ, 2 puis 4 avec les plateaux.
4. Il encaisse (4,5 s de base, divisées par la vitesse de caisse).

La **patience** décompte pendant l'attente. À zéro, le client part et la réputation perd 0,25.

**Satisfaction (0 à 100)** = somme pondérée de cinq notes sur 100 :

| Facteur | Poids | Note |
|---|---|---|
| Attente | 0,35 | `100 × clamp(1 − attente / (patience × 1,3), 0, 1)` |
| Prix | 0,20 | `clamp(75 − 75 × (prix − conseillé) / (max_juste − conseillé), 0, 100)` |
| Propreté | 0,20 | Propreté actuelle du bar. |
| Exactitude | 0,15 | 100 si tout est servi, 50 si un article manque, 0 si la commande est fausse. |
| Ambiance | 0,10 | `min(100, 40 + 1,5 × min(attrait, 40))` |

**Pourboire**, si la satisfaction atteint 60 : `panier × 0,12 × tip_multiplier × satisfaction / 100 × bonus`.

**Réputation** par client servi, avec `x = (satisfaction − 50) / 50` :

- si `x > 0` : `+0,24 × x × (1 − réputation / 108) × bonus` ;
- sinon : `0,32 × x`.

Le gain faiblit à mesure que la réputation monte. Le résultat est borné entre 0 et 100. Chaque ligne de produit pèse selon son `reputation_weight` (moyenne du panier).

### 4.2 Commerce et prix

| Produit | Catégorie | Gros | Conseillé | Max juste | Périme |
|---|---|---|---|---|---|
| Petit Noir « Café de la Vallée » | Boisson chaude | 0,40 € | 2,50 € | 3,60 € | non |
| Grand Crème du Comptoir | Boisson chaude | 0,75 € | 4,40 € | 6,20 € | 12 j |
| Chocolat Chaud de Mamie Jeanne | Boisson chaude | 0,95 € | 4,90 € | 6,90 € | non |
| Limonade La Pétillante | Boisson fraîche | 0,90 € | 4,50 € | 6,30 € | non |
| Menthe à l'Eau du Lavoir | Boisson fraîche | 0,60 € | 3,80 € | 5,40 € | non |
| Jus de Pomme des Vergers du Coteau | Boisson fraîche | 1,40 € | 5,20 € | 7,20 € | 10 j |
| Croissant Pur Beurre du Fournil | En-cas | 0,65 € | 2,40 € | 3,40 € | 1 j |
| Casse-Croûte du Bourg | En-cas | 2,60 € | 8,20 € | 11,00 € | 2 j |
| Part de Tarte aux Pommes de Simone | En-cas | 1,60 € | 5,60 € | 7,80 € | 3 j |
| L'Écho de Loirette | Presse | 1,10 € | 2,60 € | 3,40 € | 1 j |
| Moissons & Moteurs de Loirette | Presse | 3,30 € | 7,50 € | 9,50 € | 14 j |
| Les Mots Croisés de Tata Odile | Presse | 2,30 € | 5,80 € | 7,60 € | non |
| Pastilles du Clocher | Confiserie | 1,00 € | 3,50 € | 4,90 € | non |
| Caramels Mous du Lavoir | Confiserie | 0,90 € | 3,20 € | 4,50 € | non |
| Sucette de la Fanfare | Confiserie | 0,30 € | 1,40 € | 2,00 € | non |
| Blondines Saint-Rémy | Réglementé (18+) | 9,60 € | 13,00 € | 14,50 € | non |
| Apéritif du Vieux Marcel | Réglementé (18+) | 1,40 € | 5,90 € | 8,20 € | non |
| Ticket « Loterie du Clocher » | Réglementé (18+) | 4,00 € | 5,00 € | 5,50 € | non |

Le joueur fixe librement ses prix. La demande suit :

`demande = clamp(1 − 1,4 × (prix / conseillé − 1), 0,2, 1,25)`

Ce facteur est la probabilité de garder l'article dans le panier ; au-dessus de 1, il donne une chance d'en ajouter un second. Au-delà du prix juste maximal, 80 % des clients refusent l'article et chaque refus coûte 0,4 point de réputation. Avec cette pente et les marges moyennes, augmenter de 10 % rapporte à peu près autant par client que le prix conseillé ; augmenter de 20 % rapporte moins. Seuls les articles réglementés, à faible marge, supportent mieux la hausse.

### 4.3 Produits réglementés et contrôle d'âge

Trois articles exigent la majorité : *Blondines Saint-Rémy*, *Apéritif du Vieux Marcel* et *Loterie du Clocher*. Les tickets de course fictive suivent la même règle.

- Deux archétypes ont 16 ou 17 ans et tentent parfois d'acheter un article réglementé (35 % et 25 % des visites). La tentative a lieu quel que soit leur budget.
- Le **jeune adulte** a 18 à 24 ans mais paraît mineur, et Camille aussi. Refuser au jugé est donc une erreur : il faut vérifier.
- Le joueur demande la carte (3 s). La carte **fictive** affiche un prénom, une photo et une date de naissance ; il compare et décide.

| Décision | Effet |
|---|---|
| Refuser un mineur | Réputation **+0,8** |
| Vendre à un mineur | Réputation **−8** et une infraction au registre |
| Refuser un adulte en règle | Satisfaction du client **−25** |
| Servir un adulte | Vente normale |

Chaque infraction inscrite coûte **120 €** à l'inspection suivante du Maire, puis elle est effacée. Aucun mineur ne peut être montré en train de consommer un article réglementé.

### 4.4 Courses fictives sur la télévision murale

Cinq courses par jour (9 h 30, 12 h, 14 h 30, 17 h, 19 h 30), 35 secondes chacune, 6 partants tirés parmi 12 chevaux imaginaires.

- Les **clients majeurs** achètent un ticket virtuel à 5 €, jusqu'à 10 secondes avant le départ. Leur `race_interest` donne la probabilité d'achat.
- Le bar touche une **commission de service de 12 %**, soit 0,60 € par ticket (17 % avec le guichet). C'est le seul flux d'argent de la mécanique.
- **Le joueur ne peut jamais parier.** Aucun argent réel, aucun dépôt, aucun retrait, aucun opérateur, aucun lien vers un service extérieur.
- Le résultat ne change que l'ambiance : joie, mauvaise foi, débat.

**Simulation.** Pour chaque partant : `score = speed_base × speed_mult + gauss(0, variance × variance_mult)`. L'ordre des scores donne l'arrivée. `odds_weight` est la fréquence de victoire en pourcentage, mesurée sur 200 000 courses à 12 partants sur piste neutre ; elle sert à l'affichage des pronostics. L'animation est calée sur 35 secondes quelle que soit la distance.

### 4.5 Stock, rayons et péremption

- Le stock a deux emplacements : le **rayon** (vendable) et la **réserve** (160 unités au départ, tous produits confondus). Regarnir est une action du joueur ou de l'employé de réserve.
- Chaque lot reçu a un âge. À la fermeture, il vieillit de 1, ou de `fridge_spoilage_mult` si l'article est réfrigéré. Il est jeté dès que son âge atteint `perishable_days`. Zéro signifie non périssable.
- Exemple : un casse-croûte (2 jours) tient 4 jours avec le frigo professionnel. Un croissant ou L'Écho se vend le jour même ou se perd.
- Les lots les plus anciens partent en premier.

### 4.6 Fournisseurs, et le cas Luc

| Fournisseur | Contact | Frais | Délai | Erreur | Minimum | Caractère |
|---|---|---|---|---|---|---|
| **Torréfaction de la Vallée** | Solange Tibert | 9 € | 75 s | 5 % | 2 cartons | Grains, sirops, limonade et l'apéritif de la maison. Livré à l'heure, emballé au carré, facturé au centime. On s'ennuierait presque. |
| **Messageries de Loirette** | Luc Perrin | 6 € | 150 s | 22 % | 2 cartons | Journaux, bonbons et articles réglementés, livrés par Luc. Toujours en retard, souvent à côté, jamais à court d'excuses. |
| **Fournil Saint-Rémy** | Bastien Meunier | 4 € | 45 s | 3 % | 1 carton | Viennoiseries, casse-croûte et jus du coteau, encore tièdes. Le fournil est à deux rues : l'odeur arrive avant la commande. |

Les commandes se font par cartons. Une commande passée au bilan du soir part au début de la journée suivante ; en journée, elle part immédiatement. Délai réel : `lead_time_sec / delivery_speed_mult`. Les frais s'appliquent une fois par commande.

À la livraison, un tirage selon `error_probability` détermine s'il y a une erreur, puis laquelle :

| Erreur | Part | Effet |
|---|---|---|
| `late` | 35 % | Retard : le délai de livraison est multiplié par 1,6. |
| `missing_crate` | 30 % | Un carton manque. Signalé au bon de livraison, il est remboursé. |
| `wrong_product` | 25 % | Un carton est remplacé par un autre produit du même fournisseur. |
| `surplus_crate` | 10 % | Un carton de trop. À rendre (réputation) ou à garder (discrètement). |

Comparer le bon et les cartons permet de signaler l'erreur dans la minute : remboursement au prix de gros. Une erreur non signalée est perdue, et Luc jure qu'il l'avait vue. Quand la relation avec Luc atteint 75, sa probabilité d'erreur est divisée par deux.

### 4.7 Propreté, pannes et conformité

- **Propreté** (départ 72). Elle perd 0,45 par client et 0,5 par heure de jeu, multipliés par les bonus d'hygiène. Un coup de serpillière rend 6, une poubelle vidée 4. Sous 40, le bar est signalé « sale ».
- **Pannes**, dès la journée 2. Chance quotidienne : `min(0,30, 0,10 + 0,02 × utilisations / 100) × breakdown_chance_mult`. Une panne par jour au plus. Le compteur d'usure repart à zéro après réparation.
- **Réparer** : 45 € pour Patrick (moitié prix à 75 de relation), ou 25 secondes de réparation manuelle gratuite.
- L'événement « La machine fait grève » remplace le tirage de panne du jour ; il ne s'y ajoute pas.
- **Inspection du Maire** : elle solde les infractions d'âge et commente la propreté.

### 4.8 Événements

Au plus deux par jour. Chacun s'ouvre sur un choix, sans mettre le jeu en pause en coopération. Un choix trop cher est grisé ; il en existe toujours au moins un gratuit.

| Événement | Chance / jour | Dès | Choix du joueur |
|---|---|---|---|
| **Le portefeuille oublié** | 18 % | J1 | Courir le rendre à Gérard · Le mettre aux objets trouvés · Garder les 45 € |
| **Le squatteur de table** | 22 % | J1 | Proposer gentiment un second café · Débrancher la multiprise « par erreur » · Le laisser tranquille |
| **La livraison d'un autre village** | 16 % | J2 | Aider Luc à tout recharger · Racheter le lot et le revendre sur place · Appeler les Messageries |
| **La machine fait grève** | 8 % | J2 | Appeler Patrick · Taper dessus comme Marcel · Offrir des menthes à l'eau en attendant |
| **La fanfare débarque** | 8 % | J3 | Offrir une tournée à la fanfare · Improviser un menu fanfare · Fermer la porte et vendre des bouchons d'oreilles |
| **Le grand débat du comptoir** | 22 % | J1 | Donner raison à Gérard · Donner raison à René · Offrir un café et repasser le ralenti |
| **Inspection de Monsieur le Maire** | 10 % | J3 | Ouvrir les registres et la réserve · Offrir un café et une part de tarte · Dire que ce n'est pas le moment |
| **Sauve-qui-peut sous l'averse** | 14 % | J2 | Distribuer des torchons secs · Lancer l'offre « Chocolat de secours » · Exiger qu'on s'essuie les pieds |

### 4.9 Construction et rénovation

Le mode construction (hors rush conseillé) pose les meubles sur une grille de 0,5 m. Il vérifie la zone, les collisions et le passage libre entre porte, comptoir et réserve.

- **Meubles** : 18 objets, revente à 50 % du prix. Les malus et bonus de propreté se multiplient, dans la limite de 0,6 à 1,5.
- **Rénovations** : murs, sol, façade et éclairage. Un seul style actif par type ; ceux de Marcel sont gratuits et actifs au départ.
- **Pièces** : les améliorations *Terrasse sur la Place* et *Arrière-Salle Rouverte* ouvrent les zones. L'aménagement de type `room` est une finition facultative.

### 4.10 Employés et automatisation

| Rôle | Embauche | Salaire / jour | Efficacité | Ce qu'il fait | Ce qui reste au joueur |
|---|---|---|---|---|---|
| Barista | 150 € | 55 € | 70 % | Prépare les boissons et encaisse. | Contrôle d'âge, relations, imprévus. |
| Entretien | 100 € | 40 € | 80 % | Rend jusqu'à 4 points de propreté par heure de jeu. | Pannes, débordements. |
| Réserve | 120 € | 45 € | 75 % | Regarnit les rayons, contrôle les bons de livraison. | Choix des commandes. |

Un employé par rôle. Il faut l'amélioration « Petite Annonce » correspondante, puis payer l'embauche. Un salaire non payé suspend l'employé le lendemain, sans départ définitif.

**Trois paliers d'autonomie :**

1. **Manuel** (journées 1 à 5). Le joueur fait tout. La progression vient du geste et des petites améliorations.
2. **Tactique** (journées 5 à 20). Les employés absorbent la routine. Le joueur place les gens, arbitre et soigne les habitués.
3. **Stratégique** (journée 20 et au-delà). Les commandes et le rangement s'automatisent. Le joueur règle les seuils, les prix et l'aménagement.

L'automatisation libère du **temps**, elle ne crée pas d'argent : les salaires, le plafond de clients et les plafonds de bonus empêchent l'emballement.

### 4.11 Coopération

| Joueurs | Clients | Charges fixes | Plafond de clients / jour |
|---|---|---|---|
| 1 | × 1,00 | × 1,00 | 80 |
| 2 | × 1,35 | × 1,25 | 100 |
| 3 | × 1,60 | × 1,45 | 115 |
| 4 | × 1,80 | × 1,60 | 130 |

La caisse, le stock et la dette sont communs. Les rôles se prennent sans menu : qui est au bar est barista. Les dépenses d'améliorations demandent l'accord de l'hôte.

### 4.12 Filet de sécurité

Si la caisse est négative au bilan, René « retrouve » 150 € dans un vieux manteau, contre 5 points de réputation, trois fois au maximum. Ensuite, les commandes sont limitées au stock que la caisse peut payer et la partie continue. Il n'y a pas de fin de partie forcée.

## 5. Progression et arbre d'améliorations

24 améliorations, 7 branches, 8 850 € au total. Les prix vont de 80 à 1 200 € : l'arbre complet est un objectif long, pas une formalité.

### Service

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Moulin Bien Réglé** | 1 | 80 € | aucun | `coffee_prep_time_mult` : 0,85 |
| **Plateau en Zinc** | 1 | 95 € | aucun | `tray_capacity` : 2 |
| **Machine à Deux Groupes** | 2 | 320 € | Moulin Bien Réglé | `coffee_prep_time_mult` : 0,75<br>`breakdown_chance_mult` : 0,9<br>`visual_tier_coffee` : 2 |
| **Tireuse Grand Service** | 3 | 540 € | Machine à Deux Groupes, Plateau en Zinc | `drink_prep_time_mult` : 0,65<br>`tray_capacity` : 4<br>`visual_tier_coffee` : 3 |

### Logistique

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Étagères de Réserve** | 1 | 110 € | aucun | `reserve_capacity_bonus` : 60 |
| **Frigo Professionnel** | 2 | 290 € | Étagères de Réserve | `fridge_spoilage_mult` : 0,5<br>`visual_tier_fridge` : 2 |
| **Accord avec les Livreurs** | 2 | 240 € | Étagères de Réserve | `delivery_fee_mult` : 0,7<br>`delivery_speed_mult` : 1,4 |

### Commerce

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Présentoirs Malins** | 1 | 90 € | aucun | `shelf_capacity_bonus` : 8 |
| **Caisse Qui Ne Coince Plus** | 1 | 130 € | aucun | `checkout_speed_mult` : 1,25<br>`visual_tier_register` : 2 |
| **Guichet des Courses Fictives** | 2 | 260 € | Caisse Qui Ne Coince Plus | `virtual_race_commission_bonus` : 0,05<br>`customer_spawn_mult` : 1,03 |
| **Caisse Tactile** | 3 | 650 € | Guichet des Courses Fictives, Présentoirs Malins | `checkout_speed_mult` : 1,4<br>`visual_tier_register` : 3 |

### Équipe

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Petite Annonce : Entretien** | 1 | 160 € | aucun | `unlock_employee_cleaner` : oui |
| **Petite Annonce : Barista** | 2 | 300 € | Moulin Bien Réglé | `unlock_employee_barista` : oui |
| **Petite Annonce : Réserve** | 2 | 280 € | Petite Annonce : Entretien, Étagères de Réserve | `unlock_employee_stocker` : oui |

### Rénovation

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Comptoir Ciré** | 1 | 180 € | aucun | `visual_tier_counter` : 2<br>`tip_bonus_mult` : 1,1 |
| **Terrasse sur la Place** | 2 | 460 € | Comptoir Ciré | `unlock_terrace` : oui<br>`customer_spawn_mult` : 1,12 |
| **Arrière-Salle Rouverte** | 2 | 420 € | Comptoir Ciré | `unlock_backroom` : oui<br>`reserve_capacity_bonus` : 40 |
| **Façade Retrouvée** | 3 | 850 € | Terrasse sur la Place, Arrière-Salle Rouverte | `visual_tier_facade` : 2<br>`visual_tier_counter` : 3<br>`customer_spawn_mult` : 1,12<br>`reputation_gain_mult` : 1,1 |

### Rayonnement

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Ardoise du Jour** | 1 | 85 € | aucun | `customer_spawn_mult` : 1,08 |
| **Carte de Fidélité Tamponnée** | 2 | 250 € | Ardoise du Jour | `reputation_gain_mult` : 1,15<br>`tip_bonus_mult` : 1,15 |
| **Partenaire Officiel de la Fanfare** | 3 | 700 € | Carte de Fidélité Tamponnée | `customer_spawn_mult` : 1,15<br>`reputation_gain_mult` : 1,1 |

### Automatisation

| Amélioration | Palier | Prix | Prérequis | Effets |
|---|---|---|---|---|
| **Carnet de Commandes Automatique** | 2 | 380 € | Accord avec les Livreurs | `auto_reorder` : oui |
| **Livraison Rangée** | 3 | 780 € | Carnet de Commandes Automatique, Petite Annonce : Réserve | `auto_delivery` : oui<br>`delivery_speed_mult` : 1,2 |
| **Comptoir Synchronisé** | 3 | 1 200 € | Carnet de Commandes Automatique, Machine à Deux Groupes, Caisse Qui Ne Coince Plus | `coffee_prep_time_mult` : 0,85<br>`checkout_speed_mult` : 1,2<br>`breakdown_chance_mult` : 0,6 |

### Règles de cumul

| Suffixe ou clé | Cumul |
|---|---|
| `*_mult` | Multiplication des valeurs, puis application de `modifier_caps`. |
| `*_bonus` | Addition. `shelf_capacity_bonus` s'ajoute à **chaque** produit en rayon ; `reserve_capacity_bonus` à la réserve ; `virtual_race_commission_bonus` au taux de commission. |
| `tray_capacity`, `visual_tier_*` | Valeur absolue : on garde le **maximum** possédé. Tous les paliers visuels partent de 1. |
| `unlock_*`, `auto_*` | Booléen : acquis dès qu'une amélioration le donne. |

**Sens des multiplicateurs.** `*_time_mult`, `*_fee_mult`, `*_spoilage_mult` et `breakdown_chance_mult` : plus petit, c'est mieux. `checkout_speed_mult` et `delivery_speed_mult` sont des **vitesses** : on **divise** la durée par la valeur.

## 6. Économie et rythme

### 6.1 Départ et charges

- Caisse : 450 €. Dette : 3 000 €. Intérêts : 0 %. La dette ne grossit jamais, c'est un choix cosy.
- Charges fixes : loyer 35 €, électricité 14 €, eau 6 €, assurance 8 €, soit **63 € par jour** en solo.
- Stock de départ : 268 unités, 401 € au prix de gros.

### 6.2 Affluence

`clients = 36 × (0,65 + 0,01 × réputation) × customer_spawn_mult × jour_de_semaine × coopération × événement`

La journée 1 est un lundi. Le samedi est le meilleur jour (× 1,15). À réputation maximale, la base ne fait que × 1,65, et le bonus d'améliorations est plafonné à × 1,6. Chaque villageois a 85 % de chances de passer et compte dans le total.

### 6.3 Trajectoire attendue, journées 1 à 10

Moyennes de 120 parties simulées avec les fichiers JSON livrés (file d'attente, stock réel, pertes, refus de vente, événements).

**Solo, « rembourser d'abord »**, la trajectoire de référence :

| Jour | Clients servis | Ventes | Résultat | Caisse le soir | Dette | Réputation | Améliorations |
|---|---|---|---|---|---|---|---|
| 1 | 32 | 292 € | 152 € | 232 € | 3 000 € | 38 | 5 |
| 2 | 36 | 341 € | 178 € | 278 € | 3 000 € | 41 | 6 |
| 3 | 38 | 351 € | 182 € | 399 € | 3 000 € | 45 | 7 |
| 4 | 39 | 363 € | 189 € | 597 € | 3 000 € | 48 | 7 |
| 5 | 43 | 396 € | 207 € | 793 € | 2 962 € | 51 | 7 |
| 6 | 44 | 404 € | 214 € | 396 € | 2 362 € | 54 | 7 |
| 7 | 40 | 372 € | 195 € | 358 € | 2 250 € | 58 | 7 |
| 8 | 42 | 380 € | 199 € | 564 € | 2 250 € | 60 | 7 |
| 9 | 42 | 385 € | 200 € | 725 € | 2 206 € | 63 | 7 |
| 10 | 44 | 398 € | 212 € | 562 € | 1 831 € | 66 | 7 |

**Solo, « investir d'abord »** (barista dès que possible) :

| Jour | Clients servis | Ventes | Résultat | Caisse le soir | Dette | Réputation | Améliorations |
|---|---|---|---|---|---|---|---|
| 1 | 32 | 292 € | 152 € | 318 € | 3 000 € | 38 | 4 |
| 2 | 36 | 340 € | 178 € | 534 € | 3 000 € | 41 | 4 |
| 3 | 39 | 353 € | 178 € | 341 € | 3 000 € | 45 | 5 |
| 4 | 43 | 396 € | 162 € | 349 € | 3 000 € | 50 | 6 |
| 5 | 50 | 455 € | 208 € | 298 € | 3 000 € | 55 | 7 |
| 6 | 54 | 498 € | 239 € | 341 € | 3 000 € | 61 | 8 |
| 7 | 47 | 436 € | 194 € | 406 € | 3 000 € | 66 | 8 |
| 8 | 49 | 446 € | 208 € | 450 € | 3 000 € | 70 | 8 |
| 9 | 52 | 480 € | 235 € | 428 € | 3 000 € | 75 | 9 |
| 10 | 61 | 556 € | 292 € | 525 € | 3 000 € | 79 | 10 |

**Deux joueurs, « rembourser d'abord »** :

| Jour | Clients servis | Ventes | Résultat | Caisse le soir | Dette | Réputation | Améliorations |
|---|---|---|---|---|---|---|---|
| 1 | 46 | 430 € | 248 € | 260 € | 3 000 € | 40 | 6 |
| 2 | 53 | 489 € | 280 € | 424 € | 3 000 € | 46 | 7 |
| 3 | 59 | 543 € | 314 € | 366 € | 3 000 € | 53 | 8 |
| 4 | 63 | 579 € | 348 € | 738 € | 3 000 € | 60 | 8 |
| 5 | 72 | 668 € | 420 € | 425 € | 2 294 € | 68 | 8 |
| 6 | 79 | 726 € | 460 € | 503 € | 2 250 € | 74 | 9 |
| 7 | 73 | 668 € | 424 € | 420 € | 2 250 € | 79 | 11 |
| 8 | 80 | 733 € | 446 € | 772 € | 2 138 € | 84 | 11 |
| 9 | 82 | 755 € | 463 € | 489 € | 1 500 € | 89 | 11 |
| 10 | 88 | 805 € | 485 € | 432 € | 1 500 € | 92 | 13 |

*Résultat = ventes + pourboires + commissions ± événements − coût des ventes − pertes − livraisons − charges et salaires. La caisse est relevée le soir, après achats, embauches et remboursements ; une partie est immobilisée en stock. Le creux du jour 7 est l'effet du dimanche.*

### 6.4 Remboursement de la dette

| Profil | Tranche 1 | Tranche 2 | Tranche 3 | Dette soldée | Résultat J10 | Résultat J30 |
|---|---|---|---|---|---|---|
| Solo, rembourser d'abord | J6 | J10 | J14 | J18 | 212 € | 336 € |
| Solo, investir d'abord | J13 | J15 | J18 | J19 | 292 € | 358 € |
| Solo, joueur lent | J8 | J13 | J19 | J24 | 133 € | 160 € |
| Deux joueurs, rembourser d'abord | J5 | J9 | J12 | J16 | 485 € | 508 € |

Jours médians. Les échéances indicatives de M. Vasseur tombent aux jours 6, 10, 14 et 18, calées sur la trajectoire de référence ; les manquer ne déclenche qu'une visite. Chaque tranche payée rapporte 2 points de réputation. Les deux stratégies solo se valent : rembourser d'abord finit un jour plus tôt, investir d'abord gagne nettement plus dès la journée 10.

### 6.5 Pas d'emballement

- En solo, le résultat plafonne autour de **370 € par jour** une fois l'arbre complet (vers la journée 43), soit environ 2,4 fois celui du premier jour.
- Les freins : plafond de clients, plafonds de bonus, gain de réputation amorti, salaires, prix juste maximal.
- Un joueur 25 % plus lent reste bénéficiaire chaque jour en moyenne et solde la dette vers la journée 24. Aucune partie simulée n'a fini une journée en caisse négative.

**Limites du modèle.** Déplacements estimés à 6 s par client et entretien à 3 s ; matin livré dès l'ouverture ; propreté tenue vers 68 ; prix conseillés ; premier choix proposé à chaque événement ; places assises, `reputation_weight`, employé de réserve et achats de meubles non modélisés. À recaler avec de vrais tests de jeu.

### 6.6 Valeur de l'établissement

Score de fin de journée et argument face à BétonPlus :

`4 000 + caisse + 0,5 × stock + 0,6 × améliorations + 0,5 × meubles + 45 × réputation + 12 × résultat moyen sur 7 jours − dette restante`

## 7. Schémas JSON

**Conventions.**

- UTF-8, `schema_version` entier à la racine (1). Toute rupture de format l'incrémente.
- Identifiants en `snake_case`, stables : ils servent dans les sauvegardes. `name_key` et `label_key` sont des clés de traduction en majuscules ; les champs `*_fr` sont le texte français de repli.
- Prix en euros, durées en secondes, heures en décimales (`9.5` = 9 h 30), couleurs `#RRGGBB`, probabilités de 0 à 1.
- Godot lit tous les nombres JSON en `float` : convertir avec `int()` les quantités, tailles et paliers.
- Une référence absente vaut `""`, jamais `null`.

### 7.1 `products.json` : clé `products`

| Champ | Type | Sens |
|---|---|---|
| `id`, `name_key`, `display_name_fr` | texte | Identité. |
| `category` | énum | `hot_drink`, `cold_drink`, `snack`, `press`, `confectionery`, `regulated`. |
| `wholesale_price`, `default_retail_price`, `max_fair_price` | nombre | Prix d'achat, conseillé, maximal accepté, par unité. |
| `supplier_id` | réf. | `suppliers[].id`. |
| `perishable_days` | entier | Jours avant péremption ; 0 = jamais. |
| `refrigerated` | booléen | Profite de `fridge_spoilage_mult`. |
| `requires_age_check` | booléen | Vrai pour tout `regulated`. |
| `prep_time_sec` | nombre | Préparation. En libre-service, temps de prise par le client. |
| `station_type` | énum | `coffee_machine`, `tap_dispenser`, `shelf`, `newspaper_stand`, `tobacco_counter`. |
| `shelf_capacity`, `crate_qty` | entier | Maximum en rayon ; unités par carton. |
| `reputation_weight` | nombre | Poids dans l'effet de réputation. |
| `model_hint` | texte | Indice de modèle 3D, pas un chemin. |

### 7.2 `suppliers.json` : clés `suppliers`, `delivery_error_types`

| Champ | Type | Sens |
|---|---|---|
| `id`, `name_key`, `display_name_fr`, `description_fr`, `contact_name` | texte | Identité. |
| `delivery_fee` | nombre | Frais par commande. |
| `lead_time_sec` | nombre | Délai de base. |
| `error_probability` | nombre | Chance d'erreur par commande. |
| `min_order_qty` | entier | Minimum par commande, en **cartons** tous produits confondus. |
| `product_ids` | réf.[] | Catalogue, miroir exact de `products[].supplier_id`. |

`delivery_error_types[]` : `id`, `name_key`, `weight` (tirage pondéré, somme 1), `description_fr`, `effects` parmi `lead_time_mult`, `crate_delta`, `swap_crates`, `return_reputation`, `keep_reputation`. Le type `late` se tire à la commande, les autres se découvrent à la livraison.

### 7.3 `upgrades.json` : clé `upgrades`

| Champ | Type | Sens |
|---|---|---|
| `id`, `name_key`, `display_name_fr`, `description_fr` | texte | Identité. |
| `branch` | énum | `service`, `logistics`, `commerce`, `staff`, `renovation`, `marketing`, `automation`. |
| `tier` | entier | 1 à 3. |
| `cost` | nombre | Prix unique. |
| `prerequisites` | réf.[] | Toutes requises. Graphe sans cycle. |
| `effects` | objet | Clés ci-dessous, cumul au § 5. |
| `visual_change` | texte | Changement visible attendu. |

Clés d'`effects` : `coffee_prep_time_mult`, `drink_prep_time_mult`, `tray_capacity`, `checkout_speed_mult`, `shelf_capacity_bonus`, `reserve_capacity_bonus`, `fridge_spoilage_mult`, `delivery_fee_mult`, `delivery_speed_mult`, `reputation_gain_mult`, `customer_spawn_mult`, `tip_bonus_mult`, `breakdown_chance_mult`, `unlock_employee_barista`, `unlock_employee_cleaner`, `unlock_employee_stocker`, `unlock_terrace`, `unlock_backroom`, `visual_tier_counter`, `visual_tier_coffee`, `visual_tier_register`, `visual_tier_fridge`, `visual_tier_facade`, `auto_reorder`, `auto_delivery`, `virtual_race_commission_bonus`.

### 7.4 `furniture.json` : clés `furniture`, `renovations`

| Champ de `furniture[]` | Type | Sens |
|---|---|---|
| `id`, `name_key`, `display_name_fr` | texte | Identité. |
| `category` | énum | `seating`, `storage`, `cooling`, `retail`, `counter`, `entertainment`, `hygiene`, `decor`. |
| `cost`, `sell_refund_ratio` | nombre | Prix ; part rendue à la revente. |
| `grid_w`, `grid_h` | entier | Emprise en cases de 0,5 m. |
| `rotatable` | booléen | Rotation par quarts de tour. |
| `capacity_bonus`, `capacity_type` | entier, énum | Quantité et nature : `none`, `seats`, `shelf`, `reserve`, `fridge`, `press`, `regulated`, `service_slot`. |
| `appeal_bonus` | nombre | Attrait, plafonné à 40 au total. |
| `cleanliness_decay_mult` | nombre | Multiplie la perte de propreté. |
| `model_path`, `tint` | texte | Modèle `res://assets/models/*.glb` et teinte des variantes. |
| `zone` | énum | `indoor`, `terrace`, `reserve`, `any`. |
| `requires_upgrade` | réf. | `upgrades[].id` ou `""`. |

`shelf`, `fridge`, `press` et `regulated` ajoutent des unités de rayon à répartir entre les produits compatibles ; `reserve` agrandit la réserve ; `service_slot` ajoute une place au comptoir.

`renovations[]` : `id`, `name_key`, `display_name_fr`, `type` (`wall`, `floor`, `facade`, `lighting`, `room`), `cost`, `appeal_bonus`, `cleanliness_decay_mult`, `color`, `material_hint`, `room_id` (`terrace`, `backroom` ou `""`), `requires_upgrade`, `is_default` (style actif au départ).

### 7.5 `customer_profiles.json` : clés `archetypes`, `villagers`

| Champ | Type | Sens |
|---|---|---|
| `id`, `name_key`, `display_name_fr`, `role_fr` | texte | Identité. |
| `age_min`, `age_max` | entier | Bornes de tirage. |
| `age` | entier | Villageois seulement ; égal aux deux bornes. |
| `patience_sec` | nombre | Attente avant départ. |
| `budget_min`, `budget_max` | nombre | Budget par visite. |
| `preferred_categories`, `preferred_product_ids` | [] | Goûts. Un article réglementé présent chez un mineur sert **uniquement** à choisir l'objet de la tentative. |
| `arrival_hour_min`, `arrival_hour_max` | nombre | Fenêtre d'arrivée. |
| `spawn_weight` | nombre | Poids de tirage des archétypes. Ignoré pour les villageois, qui suivent `villager_visit_chance_per_day`. |
| `tip_multiplier` | nombre | Générosité. |
| `shirt_color`, `pants_color`, `skin_color`, `hair_color` | couleur | Apparence de base. |
| `race_interest` | nombre | Chance d'acheter un ticket à une course. Toujours 0 pour un mineur. |
| `minor_regulated_attempt_chance` | nombre | Chance de tentative par visite. |
| `is_villager` | booléen | Vrai pour les sept habitués. |
| `relationship_start`, `catchphrase_fr`, `relationship_perk_fr` | nombre, texte | Villageois seulement. |

### 7.6 `economy_balance.json`

| Clé | Contenu |
|---|---|
| `starting_cash`, `starting_debt`, `daily_interest_rate` | Départ financier. |
| `debt_milestones`, `debt_milestone_target_days`, `debt_milestone_reputation_reward` | Totaux remboursés, jours indicatifs, bonus de réputation. |
| `day_cycle` | `day_duration_sec`, `day_duration_min_sec`, `day_duration_max_sec`, `clock_start_hour`, `doors_open_hour`, `doors_close_hour`, `clock_end_hour`. |
| `daily_fixed_charges` | `rent`, `electricity`, `water`, `insurance`. |
| `initial_reputation`, `initial_cleanliness` | Jauges de départ. |
| `traffic` | `base_customers_per_day`, `reputation_spawn_base`, `reputation_spawn_per_point`, `weekday_spawn_mult` (lundi à dimanche), `villager_visit_chance_per_day`, `max_items_per_customer`, `basket_size_weights`. |
| `coop_scaling` | `spawn_mult_by_player_count`, `fixed_charges_mult_by_player_count`, `max_customers_per_day_by_player_count` ; index 0 = 1 joueur. |
| `satisfaction_weights` | `wait`, `price`, `cleanliness`, `order_accuracy`, `ambiance` ; somme 1. |
| `reputation` | `neutral_satisfaction`, `gain_per_customer`, `loss_per_customer`, `soft_cap`, `abandoned_queue_penalty`, `min`, `max`. |
| `cleanliness` | `decay_per_customer`, `decay_per_game_hour`, `mop_action_gain`, `trash_action_gain`, `cleaner_gain_per_game_hour`, `dirty_threshold`, `min`, `max`. |
| `pricing` | `price_elasticity_slope`, `demand_mult_min`, `demand_mult_max`, `above_max_fair_refusal_chance`, `above_max_fair_reputation_penalty`. |
| `ambiance` | `base_score`, `appeal_to_score`, `appeal_cap`. |
| `tips` | `base_tip_rate`, `min_satisfaction`. |
| `age_check` | `minimum_age`, `minor_sale_reputation_penalty`, `minor_sale_inspection_fine`, `correct_refusal_reputation_bonus`, `wrong_refusal_satisfaction_penalty`, `check_duration_sec`. |
| `breakdown` | `base_chance_per_day`, `first_possible_day`, `wear_per_100_uses`, `max_chance_per_day`, `max_breakdowns_per_day`, `repair_cost`, `self_repair_time_sec`. |
| `virtual_race_commission` | Copie de `horse_races.commission_rate` ; les deux doivent rester égales. |
| `employees` | `daily_wages`, `hire_fees`, `efficiency` (par rôle `barista`, `cleaner`, `stocker`), `max_per_role`. |
| `service` | `checkout_base_time_sec`, `self_service_stations`. |
| `capacity` | `reserve_base_units`, `base_tray_capacity`. |
| `modifier_caps` | Bornes du cumul : `customer_spawn_mult_max`, `reputation_gain_mult_max`, `tip_bonus_mult_max`, `checkout_speed_mult_max`, `coffee_prep_time_mult_min`, `drink_prep_time_mult_min`, `delivery_fee_mult_min`, `delivery_speed_mult_max`, `fridge_spoilage_mult_min`, `breakdown_chance_mult_min`, `cleanliness_decay_mult_min`, `cleanliness_decay_mult_max`. |
| `soft_fail` | `cash_threshold`, `aid_amount`, `reputation_penalty`, `max_uses`. |
| `valuation` | `base_value`, `cash_weight`, `inventory_wholesale_weight`, `upgrades_cost_weight`, `furniture_cost_weight`, `reputation_point_value`, `average_daily_profit_multiplier`, `average_profit_window_days`, `remaining_debt_weight`. |
| `starting_inventory` | `products[].id` → unités, posées en rayon. |
| `starting_furniture` | `furniture[].id` → quantité déjà posée. |

### 7.7 `horse_races.json`

| Clé | Contenu |
|---|---|
| `is_fictional`, `uses_real_money`, `player_can_bet`, `requires_age_check` | Garde-fous : toujours `true`, `false`, `false`, `true`. |
| `horses[]` | `id`, `name`, `odds_weight`, `speed_base` (m/s), `variance`, `silk_color`. |
| `tracks[]` | `id`, `name_key`, `display_name_fr`, `description_fr`, `distance_m` (affichage), `surface`, `speed_mult`, `variance_mult`. |
| `schedule_hours`, `horses_per_race`, `race_duration_sec`, `ticket_sales_close_before_sec` | Déroulement. |
| `virtual_ticket_price`, `commission_rate` | Ticket fictif et commission de service. |
| `commentary_keys`, `commentary_fr` | Clés de commentaire et texte de repli ; `{horse}` est remplacé par le nom. |

### 7.8 `events.json` : clés `max_events_per_day`, `events`

| Champ | Type | Sens |
|---|---|---|
| `id`, `name_key`, `title_fr`, `description_fr` | texte | Identité. |
| `probability_per_day`, `min_day` | nombre, entier | Tirage quotidien ; première journée possible. |
| `duration_sec` | nombre | Durée des effets. |
| `hour_min`, `hour_max` | nombre | Fenêtre de déclenchement. |
| `effects` | objet | Effets pendant la durée : `customer_spawn_mult`, `cleanliness_decay_mult`, `patience_mult`, `seats_blocked`, `blocks_delivery_zone`, `forces_breakdown` (`station_type`), `triggers_inspection`. |
| `choices[]` | objets | `id`, `label_key`, `label_fr`, `result_fr`, `effects`. |

`choices[].effects` : `cash` (€), `reputation` (points), `satisfaction` (points, clients présents), `relationship` (`villagers[].id` → variation). Si personne ne choisit avant la fin, l'événement se termine sans autre effet.

## 8. Règles de contenu

- Lieux, personnes, marques, titres de presse, chevaux et courses sont **inventés**. Aucune marque réelle, aucun opérateur de jeu réel, y compris dans les noms de fichiers et les textures.
- Paquets neutres, sans mise en valeur du tabac ; aucune animation de consommation de tabac.
- Aucun achat intégré, aucune mise, aucune conversion entre argent réel et argent du jeu.
- Les blagues visent les situations. Pas de moquerie fondée sur l'origine, l'âge, le corps ou le métier.

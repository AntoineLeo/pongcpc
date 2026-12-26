# Spec: Double Buffering

## Objectif et architecture

Le Pong utilise un page flipping matériel à deux buffers, sans copie pleine image pendant le jeu. Le gameplay reste celui de `fe5ca08` : raquettes à 2 pixels/frame logique, une seule intégration de la balle par frame, contrôles, services, buts et collisions.

- Buffer physique A : `#4000-#7FFF`.
- Buffer physique B : `#C000-#FFFF`.
- Code et données : `ORG #8000`, dans la banque 2 non remappée par les configurations utilisées. Le binaire final fait 13 202 octets et occupe `#8000-#B391`.
- Pile : `SP=#3F00` au départ, avec marge sous `#4000`.

### ROM basse et pile

`RMR=#8C` est exécuté avant le premier `CALL` : il conserve le Mode 0 et désactive les ROM haute et basse, ce qui rend la zone de pile accessible en RAM. Sans cette commande, `#3F00` peut être couvert par la ROM basse : les écritures de pile vont alors **sous la ROM**, mais les relectures peuvent provenir de la ROM. Les adresses de retour lues ne sont donc pas nécessairement celles écrites, ce qui corrompt la pile. Il ne faut pas se contenter de dire que les écritures sont « perdues ».

## Mapping Gate Array et CRTC

Le CPU écrit toujours dans la fenêtre logique `#4000-#7FFF`. Le MMR du Gate Array choisit la banque physique de cette fenêtre ; le CRTC affiche l'autre banque. Le MMR `#C0/#C3` ne doit pas être confondu avec le RMR `#7F8C` utilisé pour le Mode 0 et les ROM.

| `WriteBuffer` | MMR CPU | Banque physique en écriture | Buffer visible CRTC | R12/R13 du CRTC |
| :--- | :--- | :--- | :--- | :--- |
| 0 (A) | `#C0` | A, `#4000` | B, `#C000` | `#30/#00` |
| 1 (B) | `#C3` | B, `#C000` | A, `#4000` | `#10/#00` |

Les ports CRTC sont `#BCxx` pour la sélection du registre et `#BDxx` pour la donnée. Sur CPC 6128, tous les accès vidéo CPU passent par `#4000`; le code ne suppose pas que `#C000` reste accessible de la même façon sous `#C3`. Le CRTC lit la RAM principale physique linéairement.

### Séquencement R12/R13 et MMR à la VBL

`FLIP_BUFFER` programme d'abord R12/R13 pour afficher le buffer terminé, puis change le MMR pour sélectionner l'autre buffer en écriture. Cet ordre est intentionnel :

1. Le bit 0 du PPI `#F5` indique le début du blanking vertical, pas les pixels actifs.
2. Pendant ce blanking, l'ancienne base peut encore être chargée par le CRTC, mais l'écran est en bordure/blanking ; aucun pixel actif n'est corrompu.
3. Au frame start (`VCC=0`), le CRTC recharge la base du buffer terminé. Le MMR a déjà sélectionné l'autre banque pour les écritures CPU du buffer caché.
4. Sur les CRTC où R12/R13 ne sont rechargés qu'au frame start (`VCC!=0`), les écritures pendant le blanking prennent effet au frame start avec le même résultat. Sur UM6845R, lorsque `VCC=0`, ces registres peuvent être relus en début de ligne ; les lignes de blanking ne sont pas des pixels actifs.

La documentation locale `cours/CRTC_SplitScreen.md` indique que l'offset n'est pris en compte que lorsque C4 boucle à zéro. Les références externes consultées sont [CPCWiki CRTC](https://www.cpcwiki.eu/index.php/CRTC), la [documentation UM6845R](https://cpctech.cpcwiki.de/docs/um6845r/um6845r.htm) et [synchronisation PPI/CRTC](http://cpctech.cpcwiki.de/docs/sync.html) ; elles décrivent le rechargement au frame start et, pour `VCC=0`, en début de ligne, ainsi que la synchronisation PPI VSYNC avec une précision de quelques cycles. Les réglages standards mentionnés sont R7=30, R6=25 et R4=38 ; ils doivent être vérifiés sur le matériel cible.

**Limite matérielle :** l'émulateur CPC 6128 a validé le page flipping dans ces tests, mais il ne prouve pas le latching exact du CRTC ni la précision PPI/VSYNC d'un CPC réel. Si le VSYNC ou les réglages CRTC diffèrent sur une machine réelle, le séquencement doit être revu et testé sur cette machine. Aucun délai MMR d'une frame n'a été ajouté sur la seule hypothèse d'un risque : il pourrait casser le page flipping.

## Ordre de `MAIN_LOOP`

1. Attendre la VBL via le PPI `#F5`.
2. Appeler `FLIP_BUFFER` : afficher le buffer terminé et sélectionner l'autre pour l'écriture.
3. Appeler `UPDATE_AUDIO` une fois pour faire avancer l'enveloppe logicielle.
4. Si `MatchOver` est actif, les raquettes, la balle et la physique sont figées ; seules la gestion d'Espace et le rendu/réconciliation des buffers restent actifs. Sinon, lire les contrôles, déplacer les raquettes, gérer le service et appeler `UPDATE_POSITION` une seule fois lorsque la manche est active.
5. Rendre dans le buffer caché :
   - `ERASE_BALL` avec le tampon de sauvegarde de CE buffer ;
   - `ERASE_RACKET_L/R` avec les anciennes positions de CE buffer ;
   - `SYNC_SCORES` pour réconcilier les valeurs et la visibilité des scores ;
   - `SYNC_MESSAGES` pour réconcilier `YOU WIN`/`YOU LOSE` dans CE buffer ;
   - `RESTORE_RIGHT_UNITS_IF_OVERLAP` avec l'ancienne position droite de CE buffer ;
   - dessin des raquettes actuelles, puis `DRAW_BALL` ;
   - `SAVE_CURRENT_RACKET_POSITIONS` pour le prochain passage de CE buffer.
6. Recommencer à la VBL suivante.

La ligne centrale est initialisée dans les deux buffers et n'est pas redessinée à chaque frame. `CLS` et `LDIR` ne servent qu'à l'initialisation des buffers, jamais à copier 16 Kio entre eux pendant une frame.

## États propres à chaque buffer

`IY` pointe sur une structure de **34 octets** appartenant au buffer en cours d'écriture :

| Offset | Contenu |
| :--- | :--- |
| 0–23 | Zone de sauvegarde de la balle : adresses logiques 2 octets + fond 1 octet |
| 24–25 | Ancienne position `Y` de la raquette gauche |
| 26–27 | Ancienne position `Y` de la raquette droite |
| 28 | Valeur du score gauche réellement rendue |
| 29 | Valeur du score droit réellement rendue |
| 30 | Visibilité des scores dans CE buffer (1 = visibles, 0 = masqués) |
| 31 | Nombre d'entrées de sauvegarde de la balle : 4 si `BallX` est pair, 8 s'il est impair |
| 32 | Message gauche réellement rendu : 0 = absent, 1 = `YOU WIN`, 2 = `YOU LOSE` |
| 33 | Message droit réellement rendu, avec les mêmes codes |

Il existe `BufferStateA` et `BufferStateB`. Pour une balle paire, une entrée de 3 octets est sauvegardée par ligne ; pour une balle impaire, deux entrées sont sauvegardées par ligne. `ERASE_BALL` utilise le nombre stocké dans l'état du buffer, donc les fonds et les adresses restent propres à chaque image.

## Rendu et réconciliation des scores

- Les glyphes sont compilés par **motif de trois lignes identiques** : sept motifs sont appelés pour produire 21 lignes. Les octets internes sont réécrits directement, y compris les zéros, afin de supprimer l'ancien glyphe sans résidu.
- Aux bords d'un glyphe impair, le rendu utilise un read-modify-write : premier octet `AND #AA` puis éventuellement `OR #55`, dernier octet `AND #55` puis éventuellement `OR #AA`. Les octets internes restent des écritures directes.
- La raquette droite est redessinée après les scores, ce qui permet aussi d'écrire directement son octet partagé. Les masques de clearing préservent X=48/49, X=124/131 et les autres pixels voisins.
- `SYNC_SCORES` réécrit les glyphes visibles sans clearing plein système. Il clear uniquement les dizaines lorsqu'on passe de deux chiffres à un chiffre. Le clearing complet des deux zones n'est utilisé que pour masquer des scores encore visibles. Si les scores sont déjà masqués, aucun clearing superflu n'est fait.
- `RESTORE_RIGHT_UNITS_IF_OVERLAP` utilise l'ancienne position droite et la visibilité de CE buffer. `POST_GOAL_RESET` ne fait plus de dessin vidéo direct : la logique met à jour les scores, `RoundActive` et la balle, puis le rendu caché réconcilie le buffer avant son affichage.
- Les raquettes et la balle utilisent `PREPARE_ROW` et les deltas de lignes au lieu de recalculer chaque pixel. La balle pair utilise une écriture pleine octet par ligne ; la balle impaire utilise deux octets avec masques `#55/#AA` et deux sauvegardes par ligne.

## Initialisation

`BLANK_PALETTE` met la bordure et les 16 encres à noir avant la construction vidéo. A reste caché pendant sa construction ; A n'est sélectionné visible qu'après la construction complète de A et B. L'encre blanche du jeu est restaurée ensuite, et le premier flip affiche B, dont l'image est complète.

Test avec les deux buffers remplis de `#FF` : le second `CLS` est noir et l'image finale est correcte. Le premier `CLS` capturé peut encore montrer l'ancienne frame parce que la palette/CRTC se met à jour à un latch vidéo ultérieur ; sur CPC réel, un artefact d'une frame au power-on ne peut pas être exclu. Les commentaires du code ne prétendent donc pas qu'aucune ancienne image ne peut jamais être vue pendant ce latch.

## Validation et limites de performance

- RASM assemble `pong.asm` en `pong.bin` (**13 202 octets**) avec `ORG #8000`; le binaire occupe `#8000-#B391` et a été chargé et exécuté sur CPC 6128 via `CPCSyntaxError`.
- Sentinelles non nulles placées aux lignes réelles des glyphes (37–57) : les chiffres **0–9** sont testés à **X=36, 43, 118 et 125**, sur **A et B**, avec **0 divergence**. Pour les positions impaires, les bits voisins `#A0` et `#05` sont vérifiés ; à X=125, l’octet de raquette est vérifié `#FF` sur les 10 lignes de la raquette.
- Transitions comparées à un rendu propre du score cible sur les **16 Kio de chaque buffer** : **9→10, 10→1, masquage et réaffichage**, avec **0 octet différent** sur A et B sur la base de référence. La fin du match à 11 remplace l'ancien objectif 98→99. Les captures finales des chevauchements balle/raquette (paires et impaires), balle/ligne centrale et score/raquette droite ont aussi été contrôlées.
- Comparaison de gameplay avec `fe5ca08`, avec le même état initial (`RacketLY=109`, `RacketRY=140`, scores 0–0, balle `(80,100)` et vélocités initiales identiques). L’API `press_key` ne maintient pas une touche pendant toute la série ; le test injecte donc la matrice CPC : ligne 8 = `#DF` (Q enfoncée, A relâchée) et lignes 3/5 = `#FF` (droite et Espace relâchées), pendant **40 frames**. Les variables de gameplay comparées sont identiques (**0 divergence**).

  Trace attendue et observée, frames 0–39 :

  | Frame | Attendu L/R | `fe5ca08` observé L/R | Final observé L/R |
  | ---: | :--- | :--- | :--- |
  | 0 | 109/140 | 109/140 | 109/140 |
  | 1 | 111/140 | 111/140 | 111/140 |
  | 2 | 113/140 | 113/140 | 113/140 |
  | 35 | 179/140 | 179/140 | 179/140 |
  | 36 | 180/140 | 180/140 | 180/140 |
  | 39 | 180/140 | 180/140 | 180/140 |

  La trace complète de `RacketLY`, attendue et observée à l’identique sur les deux binaires, est :
  `[109, 111, 113, 115, 117, 119, 121, 123, 125, 127, 129, 131, 133, 135, 137, 139, 141, 143, 145, 147, 149, 151, 153, 155, 157, 159, 161, 163, 165, 167, 169, 171, 173, 175, 177, 179, 180, 180, 180, 180]`.
  `RacketRY` vaut **140 pour chacune des 40 frames** sur les deux versions.
- Enchaînement réel but/reset/service validé sur **148 frames** : but droit → score gauche 1, service vers la gauche, but gauche → score droit 1, second service vers la droite, but droit → score gauche 2. Les resets à `(80,100)` et les directions de service `-1/+1` sont conformes.
- Alternance longue de **1 100 frames** : les deux buffers de **16 384 octets** sont identiques à l’arrêt (**0 octet de différence**), et les captures finales ne montrent pas de sprite fantôme.
- **Maximum non mesuré :** aucun maximum fiable par frame ou par réconciliation n’a été obtenu. L’ancien benchmark `frames × 80 000 / itérations` est retiré ; aucune conclusion de pire cas ou de respect du budget de frame n’est affirmée.
- L'émulateur CPC 6128 a montré les mappings `#C0/#C3` et R12/R13 fonctionnels. Le latching CRTC réel, la VBL sur CPC réel et le comportement avec la RAM d’extension 6128 restent à valider sur matériel réel. Aucun test CPC réel n'a été effectué et aucune absence de tearing n'est garantie sans ce test.

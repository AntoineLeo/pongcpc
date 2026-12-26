# Pong CPC - MVP
Projet de Pong pour Amstrad CPC en Mode 0 couleur (160x200 pixels).

## Definition of done
Un programme pong similaire en tout point à la version originale du jeu sorti dans les années 70.

## Prérequis
- Le MCP `rasm` pour assembler les sources Z80 doit être disponible;
- Le MCP de l'émulateur `CPCSyntaxError` doit être disponible.

## Build
Utilisez le MCP `rasm` avec `assemble_file` pour assembler `pong.asm` et produire `pong.bin` (binaire brut principal de 13 202 octets) et `pong.dsk` (image CPC contenant uniquement `PONG.BIN`).

Le `ORG #8000,#4000` conserve les adresses logiques du jeu à `#8000-#B391` tout en stockant son bloc physique à `#4000-#7391`. Le loader est inclus dans le même fichier à `#7400-#7415`.

Pour tester, tapez une seule commande : `RUN"PONG.BIN`. Le fichier est chargé à `#4000` ; son point d’entrée `#7400` copie le programme vers `#8000-#B391` puis saute à `START=#8000`, sans `MEMORY` ni second fichier.

Le `SAVE` brut explicite de `pong.bin` lit le bloc à son adresse physique `#4000` : avec `SAVE ... DSK`, RASM ne produit pas la sortie binaire automatique attendue par le workflow MCP.

Avant une reconstruction via MCP, supprimez l'ancien `pong.dsk` : RASM ne met pas à jour un fichier déjà présent dans un DSK existant sans option `-eo`. En ligne de commande, vous pouvez aussi utiliser `C:\tools\rasm.exe pong.asm -eo` pour écraser le fichier dans le DSK.

## Emulation
Utiliser le MCP `CPCSyntaxError` pour tester la bonne exécution du code

## État actuel

### Double buffering matériel

- Le jeu utilise deux buffers physiques de 16 Kio : A `#4000-#7FFF` et B `#C000-#FFFF`. Le code et les données sont relocalisés à `ORG #8000`; la pile commence à `#3F00`. Le binaire final fait 13 202 octets et occupe `#8000-#B391`.
- Le CPU dessine toujours dans la fenêtre logique `#4000`. Le MMR `#C0` sélectionne A en écriture et `#C3` sélectionne B. Le CRTC affiche l'autre buffer via R12/R13 (`#10/#00` pour `#4000`, `#30/#00` pour `#C000`). Les ports CRTC sont `#BCxx` pour la sélection et `#BDxx` pour la donnée.
- `RMR=#8C` est exécuté avant le premier `CALL` pour conserver le Mode 0 et désactiver les ROM, rendant la pile `#3F00` accessible en RAM sur CPC 6128. Sans cette commande, les écritures de pile vont sous la ROM basse, mais les relectures peuvent venir de la ROM et corrompre les adresses de retour.
- À chaque VBL, `FLIP_BUFFER` programme R12/R13 pour afficher le buffer terminé, puis change le MMR pour sélectionner l'autre pour l'écriture. Pendant le blanking vertical, l'ancienne base peut rester chargée sans corrompre de pixels actifs ; au frame start, le CRTC charge le buffer terminé et le MMR pointe déjà vers le buffer caché. La logique met à jour les raquettes et appelle la physique de la balle une seule fois, puis rend dans le buffer caché. Le latching exact reste à valider sur CPC réel.
- Chaque buffer possède son propre état de 34 octets : anciennes positions des raquettes, sauvegardes de la balle avec nombre d'entrées selon la parité de `BallX`, valeurs et visibilité des scores. `SYNC_SCORES` réécrit les glyphes visibles et ne clear que les dizaines lors d'une transition 2 chiffres→1 chiffre ; le clearing complet sert au masquage. `POST_GOAL_RESET` ne fait plus de dessin direct.
- Aux bords d'un glyphe impair, le rendu fait un read-modify-write (`AND #AA` puis éventuellement `OR #55` au premier octet, `AND #55` puis éventuellement `OR #AA` au dernier) ; les octets internes restent des écritures directes.
- L'initialisation blanchit la bordure et les 16 encres. A reste caché jusqu'à la construction complète de A et B, puis devient visible avant la restauration de l'encre blanche. Le premier flip affiche B complet. Un latch palette/CRTC peut néanmoins montrer l'ancienne frame au premier `CLS` ; le second `CLS` est noir dans le test avec mémoire remplie de `#FF`.
- Voir `doc/Spec_Double_Buffering.md` pour l'ordre détaillé de la boucle et `doc/Spec_Architecture_Memoire.md` pour la carte mémoire et la distinction RAM principale/extension 6128.

- Mode 0, coordonnées X : 0–159, Y : 0–199.
- Fond noir avec une ligne centrale verticale pointillée, deux raquettes verticales fines de 2 × 10 pixels, des scores bloc 0–0 en haut (glyphe 6 × 21 pixels, côtés de 2 pixels et barres de 3 pixels) et une balle de 2 × 4 pixels CPC, visuellement carrée grâce à la compensation du ratio du Mode 0.
- Après le lancement de la manche, la balle rebondit sur les murs haut et bas et sur les raquettes. La sortie droite à `BallX>=152` donne un point au joueur gauche, sans rebond ni clamp ; la sortie gauche à `BallX<8` donne un point au joueur droit. Pour préserver la limite basse, le clamp de `UPDATE_POSITION` compense `BALL_HEIGHT - 1` : le bord occupé reste au maximum Y=174. La physique et l’attente VBL d’origine sont conservées ; `MAIN_LOOP` ajoute le flip matériel et rend les sprites dans le buffer caché sans double intégration de la balle. Les collisions avec les raquettes gauche et droite sont discrètes et frontales, évaluées après résolution des murs : `UPDATE_POSITION` sauvegarde `PrevBallX` et `PrevVelX`, intègre les positions, puis traite les sorties latérales et les murs haut/bas. Il teste ensuite l’AABB inclusif final 2×4/2×10 avec chaque raquette courante après `MOVE_RACKET_L/R`. Pour la gauche, `PrevBallX>=RACKET_L_X` (=24) et `PrevVelX` négatif sont requis ; pour la droite, `PrevBallX<=RACKET_R_X` (=126), `PrevVelX` strictement positive et un AABB horizontal final X=125–127 sont requis. À l’impact, `BallX=26` à gauche ou `BallX=124` à droite, avec `VelX=-PrevVelX`, sans modifier `BallY` ni `VelY` déjà résolus. Seules les positions finales post-clamps comptent : un contact créé par un clamp est détecté, un contact qui disparaît après clamp ne compte pas. Les vitesses ±1 restantes concernent la balle ; pas de balayé continu ni d’anti-tunneling.
- **Buts :** la sortie gauche à `BallX<8` appelle `SCORE_RIGHT_GOAL` et donne un point au joueur droit ; la sortie droite à `BallX>=152` appelle `SCORE_LEFT_GOAL` et donne un point au joueur gauche, sans rebond ni clamp. `LeftScore` et `RightScore` sont persistants entre les manches ; le match s’arrête dès qu’un score atteint 11. Leur affichage décimal utilise des glyphes 0–9 de 6×21 pixels : à gauche, unités à X=43 et dizaines à X=36 à partir de 10 ; à droite, unités à X=125 et dizaines à X=118. Après chaque but avant la victoire à 11, `POST_GOAL_RESET` termine la manche (`RoundActive=0`), réinitialise la balle à X=80, Y=100 avec `VelY=1`, conserve les raquettes et exige un nouveau cycle Espace. Le service part avec `VelX=1` après un point droit et `VelX=-1` après un point gauche. Le reset met à jour les scores et leur visibilité dans la logique ; le buffer caché les réconcilie avec les masques Mode 0 et restaure la raquette droite en cas de chevauchement avant son affichage. Les deux scores restent masqués pendant toute la manche, réapparaissent immédiatement après chaque but et sont masqués au service suivant sans modifier leurs valeurs. `MAIN_LOOP` dessine ensuite une seule balle réinitialisée.
- **Contrôles de la balle :** appuyer puis relâcher **Espace** une fois pour lancer la manche, comme un service au tennis. Avant le lancement, la balle reste visible mais figée ; un appui maintenu ne la lance pas et un relâchement initial sans appui préalable ne lance rien. Le relâchement après un appui lance le mouvement dès ce front et masque les deux scores. Après le lancement, la balle continue à se déplacer même si Espace est relâchée, et de nouveaux appuis/relaches ne l’arrêtent plus. Après un but, un simple relâchement ne lance pas : il faut un nouveau cycle appui→relâchement. Si Espace est encore enfoncée au moment du but, son relâchement initial est seulement absorbé ; un nouveau cycle complet est ensuite nécessaire.
- **Contrôles des raquettes :** la raquette gauche se déplace verticalement avec **A** (haut) et **Q** (bas), et la raquette droite avec **P** (haut) et **M** (bas), de deux pixels par frame, entre Y=27 et Y=180. Les masques matériels suivent le layout français AZERTY, car la matrice clavier est scannée directement sans la traduction clavier de la ROM ; la touche **?** (ligne 4, bit 6/#40) n’est pas la touche **M**. En butée basse, leurs pixels occupent jusqu’à Y=189. **A+Q** et **P+M** simultanées annulent le déplacement concerné, y compris aux bornes. **O** n’a plus d’effet et **P** ne contrôle plus la raquette gauche. Les deux contrôles restent actifs avant le lancement, pendant l’appui sur Espace et après le lancement. Les positions `RacketLY` et `RacketRY` sont conservées entre les manches et ne sont pas réinitialisées au but ; la relance après victoire les replace à leurs positions initiales. L’effacement et le redessin du buffer caché sont synchronisés avec la VBL et utilisent les anciennes positions propres à CE buffer, préservant les chevauchements avec la balle et le score. Les raquettes sont effacées puis redessinées dans ce buffer à chaque frame ; leurs positions globales ne changent que de deux pixels par frame lorsque les touches le demandent. Leur dessin utilise une écriture Mode 0 par ligne au lieu de deux calculs de pixel, ce qui préserve la visibilité de la balle dans le haut de l’écran, y compris pendant leur déplacement.

### Victoire à 11 et relance

- Le premier joueur à 11 points gagne immédiatement. `MatchOver` fige la balle, les raquettes et toute la physique ; `Winner` vaut 1 pour la gauche et 2 pour la droite. Les scores finaux restent visibles.
- La moitié du gagnant affiche `YOU WIN`, l’autre `YOU LOSE`. La fonte générique 5×7 est stockée en données compactes (21 octets par lettre) ; les messages sont à Y=90, avec X=26 à gauche et X=78 à droite. Les zones de 48×7 pixels (X=26–73 et X=78–125) ne touchent ni la ligne centrale ni les raquettes. Chaque `BufferState` mémorise ses deux messages et `SYNC_MESSAGES` les dessine ou les efface dans les deux buffers.
- Sur l’écran final, un nouveau cycle **Espace appuyé puis relâché** réinitialise scores, balle `(80,100)`, vélocités `(+1,+1)` et raquettes à leurs positions initiales, puis active directement la manche sans second appui. Si Espace était maintenue à la victoire, son relâchement est absorbé et un nouveau cycle complet est obligatoire. Les scores suivent le masquage existant pendant une manche active.
- Voir `doc/Spec_Victoire.md` pour les états et la réconciliation double buffer.

### Son des raquettes

- Un accord de la majeur simultané A4/C#5/E5 est déclenché uniquement après un impact confirmé avec une raquette gauche ou droite. Murs, service, buts et victoire ne déclenchent aucun accord ; les buts et la relance coupent aussi un résidu éventuel.
- PSG à 1 MHz, formule `period = 1 000 000 / (16 × fréquence)` : A4 période 142 (`#008E`), C#5 période 113 (`#0071`), E5 période 95 (`#005F`). Mixer R7=`#38` (tons A/B/C activés, bruits désactivés, bit6=0 pour garder le port AY A du clavier en entrée), volumes R8/R9/R10=6 au déclenchement.
- L’enveloppe logicielle passe de 6 à 0 sur six frames à 50 Hz (environ 120 ms), puis reste silencieuse. L’initialisation et la relance appellent également `SILENCE_AUDIO`.
- Les registres et les séquences PPI ont été validés dans l’émulateur, avec R7=`#38` et bit6=0 après les routines audio. La correction est validée statiquement/par registres ; la direction électrique réelle du port AY et l’écoute restent à tester sur CPC/matériel audio.

## Validation effectuée

- RASM produit `pong.bin` (**13 202 octets**), chargé et exécuté à `#8000` sur CPC 6128 avec `CPCSyntaxError` ; le binaire occupe `#8000-#B391`, dans la zone `#8000-#BFFF`.
- Sentinelles non nulles aux lignes réelles des glyphes (37–57) : les chiffres **0–9** ont été testés à **X=36, 43, 118 et 125**, sur **A et B**, avec **0 divergence**. Les bits voisins doivent être préservés ; à X=125, la raquette est contrôlée sur ses 10 lignes.
- Transitions de scores comparées à un rendu propre sur les **16 Kio de chaque buffer** : **9→10, 10→1, masquage et réaffichage**, avec **0 octet différent** sur A et B sur la base de référence. Les captures de chevauchement balle/raquette (paires et impaires), balle/ligne centrale et score/raquette droite ont également été contrôlées. La saturation 98→99 de l’ancien MVP est remplacée par la fin du match à 11.
- Test gameplay avec le même état initial que `fe5ca08` (`RacketLY=109`, `RacketRY=140`) et **Q maintenue dans la matrice CPC** pendant 40 frames : **0 divergence** sur les variables de gameplay comparées. La trace attendue et observée est détaillée dans `doc/Spec_Double_Buffering.md` : la raquette gauche va de 109 à 180, tandis que la droite reste à 140.
- Enchaînement réel but/reset/service validé sur 148 frames : but droit → score gauche 1, service vers la gauche, but gauche → score droit 1, second service vers la droite, but droit → score gauche 2. Les resets à `(80,100)` et les directions de service `-1/+1` sont conformes.
- Alternance longue de **1 100 frames** : les deux buffers de 16 384 octets sont identiques à l’arrêt (**0 octet de différence**), et les captures finales ne montrent pas de sprite fantôme.
- Victoires gauche et droite à 11, figement, maintien/relâchement d’Espace et relance directe validés. Les **7 lignes** de `YOU WIN` et `YOU LOSE` ont été comparées pixel par pixel aux motifs 5×7 sur A et B (**0 divergence**, W/N inclus), avec sixièmes pixels noirs, ligne centrale et raquettes préservés. Les nouvelles zones 48×7 sont effacées sur A/B après relance. Les fronts clavier ont été forcés au debugger pour éviter l’ambiguïté de `press_key`.
- Accord PSG validé par dump des registres : périodes `8E/00`, `71/00`, `5F/00`, mixer `38`, volumes `06/06/06`, décroissance exacte `6→5→4→3→2→1→0`, retrigger et silence sur mur/service/but/victoire. **L’écoute réelle n’est pas validée.**
- Comparaison avec `8efa881` sur une séquence active de 21 itérations : variables gameplay et buffers identiques (**0 divergence**). Comparaison avec `fe5ca08` sur le même nombre d’itérations : variables gameplay identiques. Alternance longue de **1 100 frames** : A/B identiques (**0 octet**) et captures A/B de même empreinte SHA-256.
- **Performance :** le maximum par frame et par réconciliation n’a pas été mesuré de manière fiable. L’ancien calcul `frames × 80 000 / itérations` est retiré ; aucune affirmation de pire cas ou de respect du budget de frame n’est faite.
- Les mappings et R12/R13 ont fonctionné dans l’émulateur CPC 6128. Le latching CRTC réel, la VBL sur CPC réel et le comportement avec la RAM d’extension restent à valider sur CPC réel ; aucun test matériel réel n’a été effectué et aucune absence de tearing n’est garantie sans ce test.

## Référence visuelle
- Capture de référence : `doc/reference/pong-original.png` (Wikimedia Commons, domaine public).
- Style à reproduire : fond noir, raquettes verticales fines, ligne centrale pointillée, balle carrée et scores bloc en haut de l’écran.
- La capture montre un score 0–1 comme état visuel ; le score initial du jeu restera 0–0 sauf demande contraire.

## Alignement visuel implémenté
- [x] Fond noir en Mode 0, sans cadre rectangulaire à l’écran.
- [x] Ligne centrale verticale pointillée à X=75.
- [x] Deux raquettes verticales blanches fines de 2 × 10 pixels CPC.
- [x] Scores bloc en haut avec des glyphes 0–9 de 6 × 21 pixels ; scores gauche et droit décimaux persistants (0–11, fin du match à 11).
- [x] Balle de 2 × 4 pixels CPC, visuellement carrée grâce à la compensation du ratio Mode 0.
- [x] Dessin et effacement avec sauvegardes VRAM propres à chacun des deux buffers pour préserver les éléments statiques et les chevauchements.
- [x] Limite basse compensant `BALL_HEIGHT - 1` et rebonds haut/bas ; physique et attente VBL d’origine conservées, avec page flipping matériel à la VBL.
- [x] Sortie gauche `BallX<8` transformée en but pour le joueur droit, avec reset de la balle et du service, conservation des raquettes et attente d’un nouveau service.
- [x] Sortie droite `BallX>=152` transformée en but pour le joueur gauche, sans rebond ni clamp, avec reset de la balle et service `VelX=-1`.
- [x] Collisions frontales discrètes avec les raquettes gauche et droite sur position finale post-clamps, avec règles de direction/position précédente, AABB inclusifs et `VelX=-PrevVelX` à l’impact (X=26 à gauche, X=124 à droite).
- [x] Déplacements verticaux des raquettes avec A/Q à gauche et P/M à droite, bornés à Y=27–180 ; en butée basse, le bord bas atteint Y=189, et les positions sont conservées entre les manches.

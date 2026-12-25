# Pong CPC - MVP
Projet de Pong pour Amstrad CPC en Mode 0 couleur (160x200 pixels).

## Definition of done
Un programme pong similaire en tout point à la version originale du jeu sorti dans les années 70.

## Prérequis
- Le MCP `rasm` pour assembler les sources Z80 doit être disponible;
- Le MCP de l'émulateur `CPCSyntaxError` doit être disponible.

## Build
Utilisez le MCP `rasm` avec `assemble_file` pour assembler `pong.asm` et produire `pong.bin`.

## Emulation
Utiliser le MCP `CPCSyntaxError` pour tester la bonne exécution du code

## État actuel
- Mode 0, coordonnées X : 0–159, Y : 0–199.
- Fond noir avec une ligne centrale verticale pointillée, deux raquettes verticales fines de 2 × 10 pixels, des scores bloc 0–0 en haut (glyphe 6 × 21 pixels, côtés de 2 pixels et barres de 3 pixels) et une balle de 2 × 4 pixels CPC, visuellement carrée grâce à la compensation du ratio du Mode 0.
- Après le lancement de la manche, la balle rebondit sur les murs haut et bas et sur les raquettes. La sortie droite à `BallX>=152` donne un point au joueur gauche, sans rebond ni clamp ; la sortie gauche à `BallX<8` donne un point au joueur droit. Pour préserver la limite basse, le clamp de `UPDATE_POSITION` compense `BALL_HEIGHT - 1` : le bord occupé reste au maximum Y=174. Le rebond haut et la seule séquence d’attente VBL sont inchangés ; `MAIN_LOOP` ajoute les appels d’effacement, déplacement et dessin des deux raquettes dans la logique. Les collisions avec les raquettes gauche et droite sont discrètes et frontales, évaluées après résolution des murs : `UPDATE_POSITION` sauvegarde `PrevBallX` et `PrevVelX`, intègre les positions, puis traite les sorties latérales et les murs haut/bas. Il teste ensuite l’AABB inclusif final 2×4/2×10 avec chaque raquette courante après `MOVE_RACKET_L/R`. Pour la gauche, `PrevBallX>=RACKET_L_X` (=24) et `PrevVelX` négatif sont requis ; pour la droite, `PrevBallX<=RACKET_R_X` (=126), `PrevVelX` strictement positive et un AABB horizontal final X=125–127 sont requis. À l’impact, `BallX=26` à gauche ou `BallX=124` à droite, avec `VelX=-PrevVelX`, sans modifier `BallY` ni `VelY` déjà résolus. Seules les positions finales post-clamps comptent : un contact créé par un clamp est détecté, un contact qui disparaît après clamp ne compte pas. Les vitesses ±1 restantes concernent la balle ; pas de balayé continu ni d’anti-tunneling.
- **Buts :** la sortie gauche à `BallX<8` appelle `SCORE_RIGHT_GOAL` et donne un point au joueur droit ; la sortie droite à `BallX>=152` appelle `SCORE_LEFT_GOAL` et donne un point au joueur gauche, sans rebond ni clamp. `LeftScore` et `RightScore` sont persistants entre les manches et saturés à 99. Leur affichage décimal utilise des glyphes 0–9 de 6×21 pixels : à gauche, unités à X=43 et dizaines à X=36 à partir de 10 ; à droite, unités à X=125 et dizaines à X=118. Après chaque but, `POST_GOAL_RESET` termine la manche (`RoundActive=0`), réinitialise la balle à X=80, Y=100 avec `VelY=1`, conserve les raquettes et exige un nouveau cycle Espace. Le service part avec `VelX=1` après un point droit et `VelX=-1` après un point gauche. Le reset efface puis redessine les deux scores avec des masques Mode 0 et restaure la raquette droite en cas de chevauchement. Les deux scores restent masqués pendant toute la manche, réapparaissent immédiatement après chaque but et sont masqués au service suivant sans modifier leurs valeurs. `MAIN_LOOP` dessine ensuite une seule balle réinitialisée.
- **Contrôles de la balle :** appuyer puis relâcher **Espace** une fois pour lancer la manche, comme un service au tennis. Avant le lancement, la balle reste visible mais figée ; un appui maintenu ne la lance pas et un relâchement initial sans appui préalable ne lance rien. Le relâchement après un appui lance le mouvement dès ce front et masque les deux scores. Après le lancement, la balle continue à se déplacer même si Espace est relâchée, et de nouveaux appuis/relaches ne l’arrêtent plus. Après un but, un simple relâchement ne lance pas : il faut un nouveau cycle appui→relâchement. Si Espace est encore enfoncée au moment du but, son relâchement initial est seulement absorbé ; un nouveau cycle complet est ensuite nécessaire.
- **Contrôles des raquettes :** la raquette gauche se déplace verticalement avec **A** (haut) et **Q** (bas), et la raquette droite avec **P** (haut) et **M** (bas), de deux pixels par frame, entre Y=27 et Y=180. Les masques matériels suivent le layout français AZERTY, car la matrice clavier est scannée directement sans la traduction clavier de la ROM ; la touche **?** (ligne 4, bit 6/#40) n’est pas la touche **M**. En butée basse, leurs pixels occupent jusqu’à Y=189. **A+Q** et **P+M** simultanées annulent le déplacement concerné, y compris aux bornes. **O** n’a plus d’effet et **P** ne contrôle plus la raquette gauche. Les deux contrôles restent actifs avant le lancement, pendant l’appui sur Espace et après le lancement. Les positions `RacketLY` et `RacketRY` sont conservées entre les manches et ne sont pas réinitialisées au but. L’effacement et le redessin sont synchronisés avec la VBL et préservent les chevauchements avec la balle et le score. Pour réduire le temps pendant lequel la balle reste effacée, une raquette n’est effacée et redessinée que si sa position change réellement ; l’ancienne position sert à l’effacement et à la restauration du score. Leur dessin utilise une écriture Mode 0 par ligne au lieu de deux calculs de pixel, ce qui préserve la visibilité de la balle dans le haut de l’écran, y compris pendant leur déplacement.

## Référence visuelle
- Capture de référence : `doc/reference/pong-original.png` (Wikimedia Commons, domaine public).
- Style à reproduire : fond noir, raquettes verticales fines, ligne centrale pointillée, balle carrée et scores bloc en haut de l’écran.
- La capture montre un score 0–1 comme état visuel ; le score initial du jeu restera 0–0 sauf demande contraire.

## Alignement visuel implémenté
- [x] Fond noir en Mode 0, sans cadre rectangulaire à l’écran.
- [x] Ligne centrale verticale pointillée à X=75.
- [x] Deux raquettes verticales blanches fines de 2 × 10 pixels CPC.
- [x] Scores bloc en haut avec des glyphes 0–9 de 6 × 21 pixels ; scores gauche et droit décimaux persistants (0–99, saturation à 99).
- [x] Balle de 2 × 4 pixels CPC, visuellement carrée grâce à la compensation du ratio Mode 0.
- [x] Dessin et effacement avec sauvegarde VRAM pour préserver les éléments statiques.
- [x] Limite basse compensant `BALL_HEIGHT - 1` et rebonds haut/bas ; seule la séquence d’attente VBL est inchangée, `MAIN_LOOP` incluant les appels de gestion des deux raquettes.
- [x] Sortie gauche `BallX<8` transformée en but pour le joueur droit, avec reset de la balle et du service, conservation des raquettes et attente d’un nouveau service.
- [x] Sortie droite `BallX>=152` transformée en but pour le joueur gauche, sans rebond ni clamp, avec reset de la balle et service `VelX=-1`.
- [x] Collisions frontales discrètes avec les raquettes gauche et droite sur position finale post-clamps, avec règles de direction/position précédente, AABB inclusifs et `VelX=-PrevVelX` à l’impact (X=26 à gauche, X=124 à droite).
- [x] Déplacements verticaux des raquettes avec A/Q à gauche et P/M à droite, bornés à Y=27–180 ; en butée basse, le bord bas atteint Y=189, et les positions sont conservées entre les manches.

## Objectifs futurs — gameplay original
- Ajouter la victoire à 11 points et l’écran de fin.

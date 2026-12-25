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
- Après le lancement de la manche, la balle rebondit sur les quatre murs. Pour préserver les limites de l’ancienne balle, les tests et clamps droite/bas de `UPDATE_POSITION` compensent `BALL_WIDTH - 1` à droite et `BALL_HEIGHT - 1` en bas : les bords occupés restent au maximum X=152 et Y=174. Le rebond haut et la seule séquence d’attente VBL sont inchangés ; `MAIN_LOOP` ajoute `ERASE_RACKET_L`, `MOVE_RACKET_L` et `DRAW_RACKET_L` dans la logique, tandis que le seuil gauche a été corrigé pour rebondir dès X=7 et clamper à X=8. La collision gauche est discrète et frontale, évaluée après résolution des murs : `UPDATE_POSITION` sauvegarde `PrevBallX` et `PrevVelX`, intègre les positions, puis résout les murs droit/gauche et haut/bas. Il teste ensuite l’AABB inclusif final 2×4/2×10 avec la raquette courante après `MOVE_RACKET_L`. Le centre précédent de la balle doit être au centre ou à droite de celui de la raquette ; pour deux largeurs de 2 pixels, `PrevBallX>=RACKET_L_X` (=24), et `PrevVelX` doit être négatif. À l’impact, `BallX=26` et `VelX=-PrevVelX` (positive), sans modifier `BallY` ni `VelY` déjà résolus. Seules les positions finales post-clamps comptent : un contact créé par un clamp est détecté, un contact qui disparaît après clamp ne compte pas. Les vitesses ±1 du jeu sont le domaine supporté ; pas de balayé continu ni d’anti-tunneling. Si la raquette est manquée, le repli du mur gauche est déjà résolu dans `UPDATE_POSITION`. Il n’y a pas encore de contrôle de la raquette droite.
- **Contrôles de la balle :** appuyer puis relâcher **Espace** une fois pour lancer la manche, comme un service au tennis. Avant le lancement, la balle reste visible mais figée ; un appui maintenu ne la lance pas et un relâchement initial sans appui préalable ne lance rien. Le relâchement après un appui lance le mouvement dès ce front. Après le lancement, la balle continue à se déplacer même si Espace est relâchée, et de nouveaux appuis/relaches ne l’arrêtent plus.
- La raquette gauche se déplace verticalement avec **O** (haut) et **P** (bas), d’un pixel par frame, entre Y=27 et Y=180. En butée basse, ses pixels occupent Y=180 à Y=189, jusqu’au bas de la ligne pointillée. **O+P simultanées** annule le déplacement, y compris aux bornes. **O/P restent actifs avant le lancement, pendant l’appui sur Espace et après le lancement**. Son effacement et son redessin sont synchronisés avec la VBL et préservent les chevauchements avec la balle.

## Référence visuelle
- Capture de référence : `doc/reference/pong-original.png` (Wikimedia Commons, domaine public).
- Style à reproduire : fond noir, raquettes verticales fines, ligne centrale pointillée, balle carrée et scores bloc en haut de l’écran.
- La capture montre un score 0–1 comme état visuel ; le score initial du jeu restera 0–0 sauf demande contraire.

## Alignement visuel implémenté
- [x] Fond noir en Mode 0, sans cadre rectangulaire à l’écran.
- [x] Ligne centrale verticale pointillée à X=75.
- [x] Deux raquettes verticales blanches fines de 2 × 10 pixels CPC.
- [x] Scores bloc 0–0 en haut avec un glyphe 6 × 21 pixels à côtés épais.
- [x] Balle de 2 × 4 pixels CPC, visuellement carrée grâce à la compensation du ratio Mode 0.
- [x] Dessin et effacement avec sauvegarde VRAM pour préserver les éléments statiques.
- [x] Limites droite/bas compensant `BALL_WIDTH - 1` et `BALL_HEIGHT - 1` ; seule la séquence d’attente VBL est inchangée, `MAIN_LOOP` incluant les appels de gestion de la raquette gauche.
- [x] Seuil gauche corrigé pour rebondir dès X=7 et clamp à X=8.
- [x] Collision frontale discrète balle/raquette gauche sur position finale post-clamps, avec règle du centre précédent et `VelX=-PrevVelX` à l’impact.
- [x] Déplacement vertical de la raquette gauche avec O/P, borné à Y=27–180 ; en butée basse, le bord bas atteint Y=189.

## Objectifs futurs — gameplay original
- Remplacer les rebonds sur les murs par des collisions avec la raquette droite et des buts.
- Implémenter le contrôle au clavier de la raquette droite.
- Ajouter le système de score avec victoire à 11 points et écran de fin.

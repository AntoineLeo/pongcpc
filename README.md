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
- La balle rebondit encore sur les quatre murs. Pour préserver les limites de l’ancienne balle, les tests et clamps droite/bas de `UPDATE_POSITION` compensent `BALL_WIDTH - 1` à droite et `BALL_HEIGHT - 1` en bas : les bords occupés restent au maximum X=152 et Y=174. Le rebond haut et `MAIN_LOOP`/VBL sont inchangés, tandis que le seuil gauche a été corrigé pour rebondir dès X=7 et clamper à X=8 ; il n’y a pas de clavier ni de collisions balle/raquette.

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
- [x] Limites droite/bas compensant `BALL_WIDTH - 1` et `BALL_HEIGHT - 1`, sans modifier `MAIN_LOOP` ni la VBL.
- [x] Seuil gauche corrigé pour rebondir dès X=7 et clamp à X=8.

## Objectifs futurs — gameplay original
- Remplacer les rebonds sur les murs par des collisions avec les deux raquettes et des buts.
- Implémenter le contrôle au clavier des raquettes.
- Ajouter le système de score avec victoire à 11 points et écran de fin.

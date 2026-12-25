# Plan de correction — disparition de la balle dans le haut de l’écran

**Date :** 2026-12-25  
**Statut :** implémentée et validée  
**Fichier principal :** `pong.asm`  
**Binaire à régénérer :** `pong.bin`

## Diagnostic retenu

La balle n’est pas supprimée par la physique et sa VRAM finale est correcte. Elle est effacée au début de la boucle, puis redessinée seulement après les routines des raquettes et la mise à jour de sa position (`pong.asm:101-177`). Le balayage CRT peut donc présenter les lignes supérieures pendant que la balle est effacée.

Les captures présentées ont montré une transition entre Y=80 et Y=90 : absence à Y=40/60/80, visibilité à Y=90/100/120. Le phénomène existe aussi à droite ; il ne s’agit pas d’un défaut du score gauche ou d’un but prématuré.

## Objectifs et contraintes

- Conserver les contrôles, la physique, le cycle de visibilité des scores et le fonctionnement à 50 Hz.
- Éliminer la disparition dans les images présentées, avec raquettes immobiles et en mouvement.
- Préserver `SaveBuffer`, les chevauchements balle/raquette/ligne/score et les routines auto-modifiantes.
- Ne pas déplacer simplement `DRAW_BALL` avant `UPDATE_POSITION`.
- Ne pas déplacer `ERASE_BALL` sans revoir la gestion des chevauchements.
- Ne pas utiliser l’attente de fin de VBL comme correctif isolé.
- Ne pas commencer par un double buffer plein écran ; `doc/Spec_Double_Buffering.md` reste une solution de dernier recours.

## Étapes ordonnées

### 1. Figer un test visuel de non-régression

Dans `CPCSyntaxError`, tester la balle immobile à X=60 avec Y=40, 80, 90 et 120, puis X=100/Y=40 comme contrôle droit. Exécuter les cas avec raquettes immobiles et en mouvement.

Le critère est l’image présentée, pas seulement le contenu final de la VRAM. Une instrumentation temporaire de la bordure peut suivre `doc/Spec_Mesure_Performance.md` ; elle devra être retirée du binaire final.

### 2. Conditionner le rendu des raquettes à leur mouvement

Dans `MAIN_LOOP` et les routines `MOVE_RACKET_L/R`, `ERASE_RACKET_L/R`, `DRAW_RACKET_L/R` :

- conserver explicitement l’ancienne position de chaque raquette ;
- n’effacer, restaurer et redessiner une raquette que si sa position change réellement ;
- utiliser l’ancienne position pour l’effacement et la restauration du score ;
- préserver les redessins explicites de `START`, `HIDE_SCORES`, `SCORE_RIGHT_GOAL` et `RESTORE_RIGHT_UNITS_IF_OVERLAP` ;
- conserver un ordre de rendu sûr pour `ERASE_BALL`, les raquettes et `DRAW_BALL`.

### 3. Dessiner les raquettes ligne par ligne

Remplacer le coût pixel par pixel de `DRAW_RACKET_L/R` par un dessin ligne par ligne. X=24/25 et X=126/127 occupent chacun un octet Mode 0 : une adresse et une écriture par ligne suffisent pour les dix lignes.

Cette optimisation doit aussi bénéficier au cas où une raquette se déplace. Vérifier que les écritures restent équivalentes aux masques OR et aux effacements actuels.

### 4. Mesurer avant toute réorganisation supplémentaire

Répéter les captures présentées après les étapes 2 et 3, avec raquettes immobiles puis mobiles.

Si le défaut persiste, sortir les lectures clavier et calculs sans VRAM de la fenêtre critique dans `MAIN_LOOP`. Séparer alors les écritures de `HIDE_SCORES` et `SCORE_RIGHT_GOAL` de la logique pour les regrouper dans une phase de rendu synchronisée. Toute réorganisation doit conserver les anciennes/nouvelles positions et l’ordre sûr de `SaveBuffer`.

### 5. Documenter la solution retenue

Mettre à jour :

- `README.md` avec la stratégie de rendu et les contrôles inchangés ;
- `doc/Spec_Synchronisation_Video.md` si la synchronisation est modifiée ;
- le présent plan avec les mesures et le résultat.

### 6. Compiler et valider

- Assembler `pong.asm` avec MCP `rasm` et régénérer `pong.bin`.
- Charger et exécuter le binaire dans `CPCSyntaxError`.
- Vérifier les images présentées à Y=40/80/90/120, à gauche et à droite, avec raquettes immobiles et mobiles.
- Vérifier les chevauchements balle/raquette/ligne/ancienne zone de score, sans traînées ni corruption.
- Vérifier le cycle service → scores masqués → but → scores réaffichés et la conservation de `RightScore`.
- Vérifier la vitesse sur 50 frames et l’absence de régression des contrôles.
- Relire le diff final et recharger un état de jeu propre dans l’émulateur.

## Résultats de validation

- Les étapes 2 et 3 ont été implémentées dans `pong.asm` ; la réorganisation complète de l’étape 4 n’a pas été nécessaire.
- Compilation RASM réussie avec avertissements traités comme erreurs ; `pong.bin` régénéré (2 450 octets).
- Avec raquettes immobiles, les images présentées montrent la balle à X=60/Y=26, 27, 40, 80, 90 et 120, ainsi qu’à X=100/Y=26 et 40. Les positions Y=40 et Y=80 étaient auparavant absentes.
- Avec les deux raquettes en mouvement, plusieurs captures présentées conservent la balle visible à Y=26 et Y=40. Un déplacement gauche de Y=109 à Y=110 a également été vérifié en VRAM : ancienne ligne effacée, nouvelles dix lignes à `#FF`, sans traînée.
- Après reset complet, les chevauchements avec les raquettes, la ligne centrale et l’ancienne zone de score ne laissent ni traînée ni corruption après éloignement de la balle.
- Un but contrôlé fait passer le score de 9 à 10 et affiche `0–10` ; le service suivant masque les scores tout en conservant `RightScore=10`.
- Trois mesures `run_frames(50)`, sans points d’arrêt, donnent un déplacement de la balle égal au nombre de frames vidéo écoulées : 60/60, 52/52 et 56/56, soit un ratio de 1 pixel par frame.

## Critère d’acceptation

La balle reste visible dans toutes les images présentées de test, y compris dans le haut de l’écran et pendant le mouvement des raquettes, sans traînées, sans corruption des scores et sans ralentissement du jeu.

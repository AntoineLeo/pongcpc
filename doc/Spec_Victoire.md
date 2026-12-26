# Spec: Victoire à 11 et relance

## États globaux

- `RoundActive` conserve son sens existant : 0 = manche inactive/scores visibles, 1 = manche active/scores masqués.
- `MatchOver` est un état distinct : 0 = jeu en cours, 1 = match terminé. Il ne faut pas surcharger `RoundActive` pour représenter l’écran final.
- `Winner` vaut 0 sans gagnant, 1 pour le joueur gauche et 2 pour le joueur droit.
- `SCORE_LEFT_GOAL` et `SCORE_RIGHT_GOAL` incrémentent d’abord le score. À 11, ils appellent `ENTER_MATCH_OVER` au lieu de `POST_GOAL_RESET`.
- `ENTER_MATCH_OVER` met `MatchOver=1`, conserve le score final et passe `RoundActive=0` pour rendre les scores visibles. Il ne réinitialise ni la balle ni les raquettes : leurs positions sont figées.
- `MAIN_LOOP` n’appelle plus `MOVE_RACKET_L/R` ni `UPDATE_POSITION` pendant `MatchOver`. Seule la gestion d’Espace et le rendu/réconciliation des buffers continuent.

## Messages et layout

- La moitié du gagnant affiche `YOU WIN`, l’autre `YOU LOSE`.
- Fonte générique 5×7, A–Z, stockée dans `SMALL_FONT` (21 octets par lettre : 7 lignes × 3 octets Mode 0). Les cellules font 6 pixels de large (5 pixels + 1 pixel d’espacement noir).
- `MESSAGE_Y=90`, `MESSAGE_L_X=26`, `MESSAGE_R_X=78`. Les zones effacées font 48 pixels × 7 lignes (`MESSAGE_CLEAR_BYTES=24`) : gauche X=26–73, droite X=78–125.
- Ces zones évitent la ligne centrale à X=75 ainsi que les raquettes à X=24–25 et X=126–127. `YOU LOSE` occupe huit cellules de 6 pixels, soit exactement 48 pixels.
- `BufferStateA` et `BufferStateB` ont maintenant 34 octets. Les offsets 32 et 33 mémorisent respectivement les messages gauche et droit réellement rendus : 0 = absent, 1 = `YOU WIN`, 2 = `YOU LOSE`.
- `SYNC_MESSAGES` compare ces états locaux aux messages désirés déduits de `MatchOver/Winner`, efface une zone seulement lorsque nécessaire, puis dessine le texte dans le buffer courant. Les deux buffers sont ainsi réconciliés sans copie pleine image.

## Relance Espace

- Sur l’écran final, un cycle **appui → relâchement** neuf appelle `RESTART_MATCH` et active directement `RoundActive=1`, sans second appui.
- `RESTART_MATCH` remet scores à 0–0, `MatchOver/Winner` à 0, balle et positions anciennes à `(80,100)`, `VelX=PrevVelX=VelY=+1`, et raquettes à `RACKET_L_Y=109`, `RACKET_R_Y=140`.
- La frame de relance dessine l’état initial sans intégrer la physique ; la frame suivante avance la balle normalement. Les scores sont masqués pendant cette manche active selon la règle existante.
- Si Espace est encore enfoncée à la victoire, `SpaceWaitRelease=1`. Son relâchement est absorbé sans relance ; il faut ensuite un nouveau cycle complet.
- `SYNC_MESSAGES` efface les messages dans chaque buffer lors de la relance. `SYNC_SCORES` efface les anciens scores et applique la visibilité de la nouvelle manche. Aucun ancien message ou score ne reste visible dans l’autre buffer.

## Validation et limites

- Victoires gauche et droite testées depuis 10→11 : état figé, score 11, textes et positions contrôlés sur les deux buffers. Les sept lignes des messages ont été décodées et comparées pixel par pixel aux motifs 5×7, y compris W et N, sur A et B.
- Les branches Espace ont été testées avec le debugger en forçant la valeur retour de `READ_KEY_LINE` : maintien, relâchement absorbé, nouvel appui, puis relance. Les positions/vélocités initiales et l’effacement des nouvelles zones 48×7 sur A/B ont été vérifiés.
- Le test d’écoute et le latching vidéo sur CPC réel ne sont pas validés par cet émulateur.

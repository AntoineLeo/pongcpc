; Pong CPC MVP - Mode 0 (160x200)
; Assembleur: RASM

    ORG #4000

; --------------------------------------------------
; Constantes de rendu visuel (coordonnées en pixels CPC)
; --------------------------------------------------
RACKET_WIDTH       EQU 2
RACKET_HEIGHT      EQU 10
RACKET_STEP        EQU 2           ; Déplacement vertical en pixels par frame
RACKET_L_X         EQU 24
RACKET_R_X         EQU 126
RACKET_L_Y         EQU 109
RACKET_R_Y         EQU 140

CENTER_X           EQU 75
CENTER_Y_START     EQU 27
CENTER_DOT_COUNT   EQU 33
CENTER_DOT_HEIGHT  EQU 3
CENTER_DOT_PERIOD  EQU 5
CENTER_LAST_Y      EQU CENTER_Y_START + (CENTER_DOT_COUNT - 1) * CENTER_DOT_PERIOD + CENTER_DOT_HEIGHT - 1

; La raquette couvre toute la hauteur matérialisée par la ligne centrale.
RACKET_MIN_Y       EQU CENTER_Y_START
RACKET_MAX_Y       EQU CENTER_LAST_Y - (RACKET_HEIGHT - 1)

SCORE_L_X          EQU 43
SCORE_L_TENS_X     EQU SCORE_L_X - 7       ; 36 : un pixel entre les chiffres
SCORE_R_X          EQU 125
SCORE_R_TENS_X     EQU SCORE_R_X - 7       ; 118 : un pixel entre les chiffres
SCORE_Y            EQU 37
GLYPH_WIDTH        EQU 6
GLYPH_HEIGHT       EQU 21
MAX_LEFT_SCORE     EQU 99
MAX_RIGHT_SCORE    EQU 99

; Sortie gauche : BallX < 8 termine la manche au lieu de rebondir.
BALL_LEFT_GOAL_X   EQU 8

; Balle de 2 × 4 pixels CPC pour un rendu visuellement carré en Mode 0.
BALL_WIDTH         EQU 2
BALL_HEIGHT        EQU 4

; Matrice clavier CPC : Espace = ligne 5, bit 7, actif à 0.
SPACE_LINE         EQU 5
SPACE_MASK         EQU #80       ; 0 = enfoncée, 1 = relâchée

; Limites logiques pour les collisions frontales avec les raquettes.
; Les rectangles sont inclusifs : les contacts sur leurs bords comptent.
RACKET_L_RIGHT        EQU RACKET_L_X + RACKET_WIDTH - 1       ; 25
RACKET_L_FRONT_X      EQU RACKET_L_X + RACKET_WIDTH           ; 26
BALL_LEFT_OVERLAP_MIN EQU RACKET_L_X - (BALL_WIDTH - 1)       ; 23
RACKET_R_PREV_MAX     EQU RACKET_R_X                           ; 126
BALL_RIGHT_OVERLAP_MIN EQU RACKET_R_X - (BALL_WIDTH - 1)      ; 125
BALL_RIGHT_OVERLAP_MAX EQU RACKET_R_X + RACKET_WIDTH          ; 128 (exclusif)
RACKET_R_IMPACT_X     EQU RACKET_R_X - BALL_WIDTH             ; 124
; Centre précédent de la balle au centre ou à droite de celui de la raquette :
; avec deux largeurs de 2 pixels, cela équivaut à PrevBallX >= RACKET_L_X (24).

; Coordonnées maximales du coin supérieur gauche pour conserver les bords
; occupés à X=152 et Y=174 : compenser BALL_WIDTH - 1 à droite et
; BALL_HEIGHT - 1 en bas.
BALL_RIGHT_LIMIT   EQU 152 - (BALL_WIDTH - 1)
BALL_BOTTOM_LIMIT  EQU 174 - (BALL_HEIGHT - 1)

START:
    di
    ; Initialiser explicitement l'attente du service au tennis.
    xor a
    ld (RoundActive), a       ; 0 = manche inactive
    ld (SpaceWasPressed), a   ; 0 = aucun appui mémorisé
    ld (SpaceWaitRelease), a  ; 0 = nouveau cycle de service accepté
    ld (LeftScore), a         ; score gauche persistant initialisé uniquement ici
    ld (RightScore), a        ; score droit persistant initialisé uniquement ici
    ld sp, #C000        
    call INIT_TABLES

    ; Initialiser le Mode 0
    ld bc, #7F8C        ; Gate Array Port + Mode 0 command
    out (c), c

    ; Initialiser les couleurs
    ld bc, #7F10        
    out (c), c
    ld bc, #7F54        ; Noir
    out (c), c
    
    ; Pen 0 (Fond) -> Noir
    ld bc, #7F00        
    out (c), c
    ld bc, #7F54        ; Noir
    out (c), c

    ; Pen 15 (Encre) -> Blanc Brillant
    ld bc, #7F0F        
    out (c), c
    ld bc, #7F4B        ; Blanc
    out (c), c

    ; --- Initialisation Jeu ---
    call CLS            ; Effacer la VRAM (Important !)
    call DRAW_CENTER_LINE
    call DRAW_RACKET_L
    call DRAW_RACKET_R
    call DRAW_SCORES
    call DRAW_BALL      ; Dessine la balle initiale

MAIN_LOOP:
    ; --- VBL ---
    ld b, #F5
.wait_vbl:
    in a, (c)
    rra
    jr nc, .wait_vbl

    ; --- Logique ---
    call ERASE_BALL

    ; Mémoriser l'ancienne position avant le mouvement. Seule une raquette
    ; dont la position change est effacée puis redessinée ; les butées et
    ; les touches simultanées ne provoquent donc aucun rendu superflu.
    ld hl, (RacketLY)
    ld (OldRacketLY), hl
    call MOVE_RACKET_L
    ld hl, (OldRacketLY)
    ld de, (RacketLY)
    or a
    sbc hl, de
    jr z, .left_racket_unchanged
    call ERASE_RACKET_L
    call DRAW_RACKET_L
.left_racket_unchanged:

    ld hl, (RacketRY)
    ld (OldRacketRY), hl
    call MOVE_RACKET_R
    ld hl, (OldRacketRY)
    ld de, (RacketRY)
    or a
    sbc hl, de
    jr z, .right_racket_unchanged
    call ERASE_RACKET_R
    call RESTORE_RIGHT_UNITS_IF_OVERLAP
    call DRAW_RACKET_R
.right_racket_unchanged:

    ; Une fois la manche lancée, la physique ne dépend plus d'Espace.
    ld a, (RoundActive)
    or a
    jr nz, .update_position

    ; Manche inactive : lire Espace après les appels de la raquette.
    ld d, SPACE_LINE
    call READ_KEY_LINE
    and SPACE_MASK
    ; A = #00 si Espace est enfoncée, #80 si elle est relâchée.
    ld e, a                 ; conserver l'état de la touche

    ; Si Espace était maintenue au but, attendre d'abord son relâchement.
    ; Cet état évite de transformer ce maintien en nouveau service.
    ld a, (SpaceWaitRelease)
    or a
    jr z, .space_normal
    ld a, e
    or a
    jr z, .space_wait_pressed
    xor a
    ld (SpaceWaitRelease), a
    ld (SpaceWasPressed), a
    jr .draw_ball           ; relâchement obligatoire, sans lancer

.space_wait_pressed:
    xor a
    ld (SpaceWasPressed), a
    jr .draw_ball           ; maintien après un but : ne pas mémoriser d'appui

.space_normal:
    ld a, e
    or a
    jr z, .space_pressed

    ; Relâchée : ne lancer que si un appui a été mémorisé précédemment.
    ld a, (SpaceWasPressed)
    or a
    jr z, .draw_ball       ; relâchement initial : ne rien lancer

    ; Front enfoncée -> relâchée : lancer dès cette frame.
    ld a, 1
    ld (RoundActive), a
    xor a
    ld (SpaceWasPressed), a
    call HIDE_SCORES
    jr .update_position

.space_pressed:
    ; Appui mémorisé, mais aucune physique tant qu'Espace reste enfoncée.
    ld a, 1
    ld (SpaceWasPressed), a
    jr .draw_ball

.update_position:
    call UPDATE_POSITION
.draw_ball:
    call DRAW_BALL

    jp MAIN_LOOP


; -------------------------------------------
; ROUTINES
; -------------------------------------------

CLS:
    ld hl, #C000
    ld de, #C001
    ld bc, #3FFF    ; Taille VRAM - 1 (16KB)
    ld (hl), 0
    ldir
    ret

DRAW_BOUNDARIES:
    ; Safe Area Mode 0 (6,24) to (154,176)
    
    ; --- Lignes Haut (Double) ---
    ld hl, 6    ; X start
    ld de, 24   ; Y start
    ld b, 19    ; Largeur octets (Approx 150px / 8px/byte ? Non 2px/byte -> 75 octets)
                ; Largeur = (154-6) = 148 pixels. / 2 = 74 octets.
    ld b, 74
.loop_top:
    push bc
    push hl
    push de     ; Save Y original (24)
    
    push hl     ; Save X pour 2eme ligne
    call PLOT_FULL_BYTE
    pop hl      ; Restore X pour 2eme ligne
    
    ; Dessine ligne Y+1
    inc e
    call PLOT_FULL_BYTE
    
    pop de      ; Restore Y original (24)
    pop hl
    ld bc, 2    ; Move X by 2 pixels (1 byte)
    add hl, bc
    pop bc
    djnz .loop_top

    ; --- Lignes Bas (Double) ---
    ld hl, 6
    ld de, 175
    ld b, 74
.loop_bottom:
    push bc
    push hl
    push de     ; Save Y original (175)
    
    push hl     ; Save X pour 2eme ligne
    call PLOT_FULL_BYTE
    pop hl      ; Restore X pour 2eme ligne
    
    ; Dessine ligne Y+1
    inc e
    call PLOT_FULL_BYTE
    
    pop de      ; Restore Y original
    pop hl
    ld bc, 2    ; Move X by 2 pixels (1 byte)
    add hl, bc
    pop bc
    djnz .loop_bottom

    ; --- Ligne Gauche (Double) ---
    ld de, 24    ; Y Start
    ld b, 152    ; Hauteur
.loop_left:
    push bc
    push de
    ld hl, 6
    call PLOT_PIXEL_XOR
    ld hl, 7
    call PLOT_PIXEL_XOR
    pop de
    inc e
    pop bc
    djnz .loop_left

    ; --- Ligne Droite (Double) ---
    ld de, 24
    ld b, 152
.loop_right:
    push bc
    push de
    ld hl, 153
    call PLOT_PIXEL_XOR
    ld hl, 154
    call PLOT_PIXEL_XOR
    pop de
    inc e
    pop bc
    djnz .loop_right
    
    ret

PLOT_FULL_BYTE:
    ; HL = X (divisé par 2), DE = Y
    push hl         ; Save X
    
    ; Calcul adresse Y dans HL
    ld a, e
    ld ix, TABLE_Y_L
    ld c, a
    ld b, 0
    add ix, bc
    ld l, (ix+0)
    ld ix, TABLE_Y_H
    add ix, bc
    ld h, (ix+0)    ; HL = Adresse début de ligne
    
    pop bc          ; Récupère X dans BC car HL est occupé
    
    ; Divise X par 2 pour offset octet (Mode 0)
    srl b
    rr c            ; BC = Offset
    
    add hl, bc      ; HL = Adresse finale
    
    ld (hl), #FF 
    ret

; -------------------------------------------
; Rectangles de pixels Mode 0
; HL = X, DE = Y, B = hauteur, C = largeur
; -------------------------------------------
PLOT_RECT:
    push ix
    push hl
    pop ix                 ; IX = X de départ de chaque ligne
.row_loop:
    push bc                ; Conserver hauteur et largeur
    push ix
    pop hl
.col_loop:
    call PLOT_PIXEL
    inc hl
    dec c
    jr nz, .col_loop
    pop bc
    inc de
    djnz .row_loop
    pop ix
    ret

; Sauvegarde toutes les pixels d'un rectangle avant tout dessin.
; IX pointe sur le tampon ; chaque pixel occupe 3 octets : adresse (2) + données (1).
SAVE_RECT:
    push iy
    push hl
    pop iy                 ; IY = X de départ de chaque ligne
.row_loop:
    push bc
    push iy
    pop hl
.col_loop:
    call SAVE_PIXEL
    inc hl
    dec c
    jr nz, .col_loop
    pop bc
    inc de
    djnz .row_loop
    pop iy
    ret

DRAW_RACKET_L:
    ; X=24/25 occupent un octet Mode 0 complet : #AA OR #55 = #FF.
    ; Une adresse et une écriture pleine octet par ligne suffisent.
    ld de, (RacketLY)
    ld b, RACKET_HEIGHT
.row_loop:
    push bc
    push de
    ld hl, RACKET_L_X
    call CALC_PIXEL_ADDRESS
    ld (hl), #FF
    pop de
    pop bc
    inc e
    djnz .row_loop
    ret

ERASE_RACKET_L:
    ; Effacer à l'ancienne position, avant le dessin à la nouvelle position.
    ; X=24 et X=25 occupent le même octet Mode 0.
    ld de, (OldRacketLY)
    ld b, RACKET_HEIGHT
.row_loop:
    push bc
    push de
    ld hl, RACKET_L_X
    call CALC_PIXEL_ADDRESS
    ld (hl), 0
    pop de
    pop bc
    inc e
    djnz .row_loop
    ret

MOVE_RACKET_L:
    push de                 ; E servira à conserver l’état de A

    ; A et Q sont sur la ligne 8 : une seule lecture pour les deux touches.
    ; A = ligne 8, bit 3 ; Q = ligne 8, bit 5 (0 = touche pressée).
    ld d, 8
    call READ_KEY_LINE
    ld e, a                 ; conserver la ligne brute
    ld b, a
    and #08
    ld e, a                 ; E = #00 si A pressée, #08 sinon
    ld a, b
    and #20
    ld b, a                 ; B = #00 si Q pressée, #20 sinon

    ; A+Q simultanées : aucun déplacement, y compris aux bornes.
    ld a, e
    or b
    jr z, .end

    ; A seule : monter.
    ld a, e
    or a
    jr z, .move_up

    ; Q seule : descendre. Si aucune touche n’est pressée, sortir.
    ld a, b
    or a
    jr z, .move_down
    jr .end

.move_up:
    ld hl, (RacketLY)
    ld bc, RACKET_MIN_Y + RACKET_STEP
    or a
    sbc hl, bc
    jr nc, .up_in_range
    ld hl, RACKET_MIN_Y
    ld (RacketLY), hl
    jr .end
.up_in_range:
    ld hl, (RacketLY)
    ld bc, RACKET_STEP
    or a
    sbc hl, bc
    ld (RacketLY), hl
    jr .end

.move_down:
    ld hl, (RacketLY)
    ld bc, RACKET_MAX_Y - RACKET_STEP
    or a
    sbc hl, bc
    jr c, .down_in_range
    ld hl, RACKET_MAX_Y
    ld (RacketLY), hl
    jr .end
.down_in_range:
    ld hl, (RacketLY)
    ld bc, RACKET_STEP
    add hl, bc
    ld (RacketLY), hl
.end:
    pop de
    ret

MOVE_RACKET_R:
    push de                 ; E servira à conserver l’état de P

    ; P : ligne 3, bit 3 (0 = touche pressée).
    ld d, 3
    call READ_KEY_LINE
    and #08
    ld e, a                 ; E = #00 si P pressée, #08 sinon

    ; M : ligne 3, bit 5 (0 = touche pressée).
    ld d, 3
    call READ_KEY_LINE
    and #20
    ld b, a                 ; B = #00 si M pressée, #20 sinon

    ; P+M simultanées : aucun déplacement, y compris aux bornes.
    ld a, e
    or b
    jr z, .end

    ; P seule : monter.
    ld a, e
    or a
    jr z, .move_up

    ; M seule : descendre. Si aucune touche n’est pressée, sortir.
    ld a, b
    or a
    jr z, .move_down
    jr .end

.move_up:
    ld hl, (RacketRY)
    ld bc, RACKET_MIN_Y + RACKET_STEP
    or a
    sbc hl, bc
    jr nc, .up_in_range
    ld hl, RACKET_MIN_Y
    ld (RacketRY), hl
    jr .end
.up_in_range:
    ld hl, (RacketRY)
    ld bc, RACKET_STEP
    or a
    sbc hl, bc
    ld (RacketRY), hl
    jr .end

.move_down:
    ld hl, (RacketRY)
    ld bc, RACKET_MAX_Y - RACKET_STEP
    or a
    sbc hl, bc
    jr c, .down_in_range
    ld hl, RACKET_MAX_Y
    ld (RacketRY), hl
    jr .end
.down_in_range:
    ld hl, (RacketRY)
    ld bc, RACKET_STEP
    add hl, bc
    ld (RacketRY), hl
.end:
    pop de
    ret

READ_KEY_LINE:
    ; D = ligne de la matrice (0–9), A = état des touches (0 = pressée).
    ld bc, #F40E
    out (c), c
    ld bc, #F6C0
    out (c), c
    ld bc, #F600
    out (c), c
    ld bc, #F792
    out (c), c
    ld a, d
    or #40              ; Mode PSG lecture + numéro de ligne
    ld b, #F6
    out (c), a
    ld b, #F4
    in a, (c)
    ld bc, #F782        ; Restaurer le port A en sortie
    out (c), c
    ld bc, #F600
    out (c), c
    ret

DRAW_RACKET_R:
    ; X=126/127 occupent un octet Mode 0 complet : #AA OR #55 = #FF.
    ; Une adresse et une écriture pleine octet par ligne suffisent.
    ld de, (RacketRY)
    ld b, RACKET_HEIGHT
.row_loop:
    push bc
    push de
    ld hl, RACKET_R_X
    call CALC_PIXEL_ADDRESS
    ld (hl), #FF
    pop de
    pop bc
    inc e
    djnz .row_loop
    ret

ERASE_RACKET_R:
    ; Effacer à l'ancienne position. X=126 et X=127 partagent un octet
    ; Mode 0 avec les unités du score ; celles-ci sont restaurées ci-dessous
    ; si l’ancienne position de la raquette chevauchait leur zone.
    ld de, (OldRacketRY)
    ld b, RACKET_HEIGHT
.row_loop:
    push bc
    push de
    ld hl, RACKET_R_X
    call CALC_PIXEL_ADDRESS
    ld (hl), 0
    pop de
    pop bc
    inc e
    djnz .row_loop
    ret

RESTORE_RIGHT_UNITS_IF_OVERLAP:
    ; Pendant une manche, les scores sont masqués : ne jamais les restaurer.
    ld a, (RoundActive)
    or a
    ret nz

    ; Utiliser l’ancienne position sauvegardée avant MOVE_RACKET_R. Les
    ; rectangles sont inclusifs : le score occupe Y=37..57 et la raquette
    ; 10 pixels.
    ld hl, (OldRacketRY)
    ld de, SCORE_Y + GLYPH_HEIGHT       ; 58 : première ligne sous le score
    or a
    sbc hl, de
    jr nc, .no_restore      ; ancienne position sous le score

    ld hl, (OldRacketRY)
    ld bc, RACKET_HEIGHT - 1
    add hl, bc
    ld de, SCORE_Y
    or a
    sbc hl, de
    jr c, .no_restore       ; bas de la raquette au-dessus du score

    call DRAW_RIGHT_UNITS
.no_restore:
    ret

DRAW_CENTER_LINE:
    ; Points verticaux : 1 pixel de large, 3 pixels de haut, tous les 5 pixels.
    ld de, CENTER_Y_START
    ld b, CENTER_DOT_COUNT
.dot_loop:
    push bc
    push de
    ld hl, CENTER_X
    ld b, CENTER_DOT_HEIGHT
    ld c, 1
    call PLOT_RECT
    pop de
    pop bc
    ld a, e
    add a, CENTER_DOT_PERIOD
    ld e, a
    djnz .dot_loop
    ret

DRAW_SCORES:
    call DRAW_LEFT_SCORE
    jp DRAW_RIGHT_SCORE

; Dessine uniquement le score gauche, sans effacer les anciens pixels.
DRAW_LEFT_SCORE:
    ; LeftScore est borné à 99 : la division par 10 ne peut donc
    ; produire que des chiffres de 0 à 9.
    ld a, (LeftScore)
    ld b, 0                 ; B = dizaines
    cp 10
    jr c, .left_units
.left_tens_loop:
    sub 10
    inc b
    cp 10
    jr nc, .left_tens_loop

    push af                 ; conserver les unités pendant le dessin
    ld a, b
    call SELECT_GLYPH
    ld hl, SCORE_L_TENS_X
    ld de, SCORE_Y
    call DRAW_GLYPH
    pop af

.left_units:
    call SELECT_GLYPH
    ld hl, SCORE_L_X
    ld de, SCORE_Y
    call DRAW_GLYPH
    ret

; Efface la zone gauche complète (X=36..48) sans toucher aux pixels voisins
; X=35 et X=49 qui partagent les octets Mode 0. Aucun sprite ne chevauche cette zone.
CLEAR_LEFT_SCORE:
    ld e, SCORE_Y
    ld b, GLYPH_HEIGHT
.row_loop:
    push bc
    push de
    ld hl, SCORE_L_TENS_X
    call CALC_PIXEL_ADDRESS  ; HL = octet de X=36 (X=36/37)
    ld a, (hl)
    and #00                  ; X=36/37
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=38/39
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=40/41
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=42/43
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=44/45
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=46/47
    ld (hl), a
    inc hl
    ld a, (hl)
    and #55                  ; efface X=48, conserve X=49
    ld (hl), a
    pop de
    pop bc
    inc e
    djnz .row_loop
    ret

; Masque les deux scores au lancement. La raquette droite partage des octets
; avec les unités du score droit : la redessiner après l'effacement.
HIDE_SCORES:
    call CLEAR_LEFT_SCORE
    call CLEAR_RIGHT_SCORE
    call DRAW_RACKET_R
    ret

; Efface les deux zones du score droit ligne par ligne. Les masques
; complémentaires préservent X=124 et X=131, qui partagent des octets
; avec les glyphes. La raquette droite est restaurée après le redraw.
CLEAR_RIGHT_SCORE:
    ld e, SCORE_Y
    ld b, GLYPH_HEIGHT
.row_loop:
    push bc
    push de
    ld hl, SCORE_R_TENS_X
    call CALC_PIXEL_ADDRESS  ; HL = octet de X=118
    ld a, (hl)
    and #00                  ; effacement #FF sur X=118/119
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=120/121
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=122/123
    ld (hl), a
    inc hl
    ld a, (hl)
    and #AA                  ; conserve X=124, efface X=125
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=126/127
    ld (hl), a
    inc hl
    ld a, (hl)
    and #00                  ; X=128/129
    ld (hl), a
    inc hl
    ld a, (hl)
    and #55                  ; efface X=130, conserve X=131
    ld (hl), a
    pop de
    pop bc
    inc e
    djnz .row_loop
    ret

; Dessine uniquement le score droit, sans effacer les anciens pixels.
DRAW_RIGHT_SCORE:
    ; RightScore est borné à 99 : la division par 10 ne peut donc
    ; produire que des chiffres de 0 à 9.
    ld a, (RightScore)
    ld b, 0                 ; B = dizaines
    cp 10
    jr c, .right_units
.right_tens_loop:
    sub 10
    inc b
    cp 10
    jr nc, .right_tens_loop

    push af                 ; conserver les unités pendant le dessin
    ld a, b
    call SELECT_GLYPH
    ld hl, SCORE_R_TENS_X
    ld de, SCORE_Y
    call DRAW_GLYPH
    pop af

.right_units:
    jp DRAW_RIGHT_UNITS

; Dessine uniquement les unités du score droit, sans effacer les autres
; pixels. Utile pour restaurer les octets partagés avec la raquette droite.
DRAW_RIGHT_UNITS:
    ld a, (RightScore)
.units_loop:
    cp 10
    jr c, .units_ready
    sub 10
    jr .units_loop
.units_ready:
    call SELECT_GLYPH
    ld hl, SCORE_R_X
    ld de, SCORE_Y
    call DRAW_GLYPH
    ret

; A = chiffre de 0 à 9 ; sortie IX = glyphe correspondant.
; Le bornage défensif garantit un index dans la table même si une donnée
; est corrompue.
SELECT_GLYPH:
    cp 10
    jr c, .valid_digit
    ld a, 9
.valid_digit:
    ld c, a
    ld b, 0
    ld hl, GLYPH_OFFSETS
    add hl, bc
    ld c, (hl)
    ld b, 0
    ld ix, GLYPH_TABLE
    add ix, bc
    ret

; Dessine un glyphe de GLYPH_WIDTH × GLYPH_HEIGHT pixels.
; HL = X, DE = Y, IX = pointeur sur les lignes du glyphe.
DRAW_GLYPH:
    push ix
    push iy
    push hl
    pop iy                 ; IY = X de départ
    ld b, GLYPH_HEIGHT
.row_loop:
    push bc
    ld a, (ix+0)
    ld (GlyphRow), a
    ld c, GLYPH_WIDTH
    push iy
    pop hl
.col_loop:
    ld a, (GlyphRow)
    and #80                ; Bit de poids fort = colonne courante
    jr z, .skip_pixel
    call PLOT_PIXEL
.skip_pixel:
    ld a, (GlyphRow)
    add a, a               ; Passe à la colonne suivante
    ld (GlyphRow), a
    inc hl
    dec c
    jr nz, .col_loop
    pop bc
    inc de
    inc ix
    djnz .row_loop
    pop iy
    pop ix
    ret

ERASE_BALL:
    ; Restaurer les octets sauvegardés avant le dessin de la balle.
    ; Cela préserve exactement la ligne, les raquettes et les scores,
    ; y compris lorsque la balle les chevauche.
    ld ix, SaveBuffer
    ld b, BALL_WIDTH * BALL_HEIGHT
.restore_pixel:
    ld l, (ix+0)
    ld h, (ix+1)
    ld a, (ix+2)
    ld (hl), a
    inc ix
    inc ix
    inc ix
    djnz .restore_pixel
    ret

DRAW_BALL:
    ld hl, (BallX)
    ld de, (BallY)
    ld (OldX), hl
    ld (OldY), de

    ; Sauvegarder d'abord toute la zone avant le dessin.
    ld b, BALL_HEIGHT
    ld c, BALL_WIDTH
    ld ix, SaveBuffer
    call SAVE_RECT

    ; Puis dessiner la balle blanche avec le masque Mode 0 approprié.
    ld hl, (OldX)
    ld de, (OldY)
    ld b, BALL_HEIGHT
    ld c, BALL_WIDTH
    call PLOT_RECT
    ret

UPDATE_POSITION:
    ; Sauvegarder X et VelX avant intégration et rebonds muraux.
    ld hl, (BallX)
    ld (PrevBallX), hl
    ld hl, (VelX)
    ld (PrevVelX), hl

    ; Intégrer les positions, sans collision ni clamp anticipé.
    ld hl, (BallX)
    ld de, (VelX)
    add hl, de
    ld (BallX), hl
    ld hl, (BallY)
    ld de, (VelY)
    add hl, de
    ld (BallY), hl

    ; Sortie droite : but pour le joueur gauche, sans rebond ni clamp.
    ld hl, (BallX)
    ld bc, BALL_RIGHT_LIMIT + 1
    or a
    sbc hl, bc
    jr c, .test_left_wall
    call SCORE_LEFT_GOAL
    ret                     ; aucune physique après le reset

.test_left_wall:
    ; Sortie gauche : but pour le joueur droit, sans rebond ni clamp.
    ld hl, (BallX)
    ld bc, BALL_LEFT_GOAL_X
    or a
    sbc hl, bc
    jr nc, .update_y
    call SCORE_RIGHT_GOAL
    ret                     ; aucune physique après le reset

.update_y:
    ; Résolution des murs bas puis haut sur la position intégrée.
    ld hl, (BallY)
    ld bc, BALL_BOTTOM_LIMIT + 1
    or a
    sbc hl, bc
    jr c, .test_top
    call NEGATE_VEL_Y
    ld hl, BALL_BOTTOM_LIMIT
    ld (BallY), hl
    jr .collision

.test_top:
    ld hl, (BallY)
    ld bc, 26
    or a
    sbc hl, bc
    jr nc, .collision
    call NEGATE_VEL_Y
    ld hl, 26
    ld (BallY), hl

.collision:
    ; Seule la position finale post-clamps est affichée et testée.
    call CHECK_LEFT_COLLISION
    call CHECK_RIGHT_COLLISION
    ret

SCORE_LEFT_GOAL:
    ; Un seul point par sortie droite, avec saturation à 99.
    ld a, (LeftScore)
    cp MAX_LEFT_SCORE
    jr nc, .left_score_saturated
    inc a
    ld (LeftScore), a
.left_score_saturated:
    ; Le prochain service part vers la gauche.
    ld hl, #FFFF
    ld (VelX), hl
    ld (PrevVelX), hl
    jp POST_GOAL_RESET

SCORE_RIGHT_GOAL:
    ; Un seul point par sortie gauche, avec saturation à 99.
    ld a, (RightScore)
    cp MAX_RIGHT_SCORE
    jr nc, .right_score_saturated
    inc a
    ld (RightScore), a
.right_score_saturated:
    ; Le prochain service part vers la droite.
    ld hl, 1
    ld (VelX), hl
    ld (PrevVelX), hl
    jp POST_GOAL_RESET

POST_GOAL_RESET:
    ; La manche suivante attend un nouveau service.
    xor a
    ld (RoundActive), a
    ld (SpaceWasPressed), a

    ; Si Espace est encore enfoncée, exiger d'abord son relâchement.
    ; Sinon un nouveau cycle appui -> relâchement pourra la lancer.
    ld d, SPACE_LINE
    call READ_KEY_LINE
    and SPACE_MASK
    jr z, .space_held_at_goal
    xor a
    ld (SpaceWaitRelease), a
    jr .reset_positions
.space_held_at_goal:
    ld a, 1
    ld (SpaceWaitRelease), a

.reset_positions:
    ld hl, 80
    ld (BallX), hl
    ld (PrevBallX), hl
    ld (OldX), hl
    ld hl, 100
    ld (BallY), hl
    ld (OldY), hl
    ld hl, 1
    ld (VelY), hl

    ; Les deux scores réapparaissent immédiatement, avec les scores mis à jour.
    ; Effacer d'abord rend ce redraw idempotent ; la raquette droite
    ; est restaurée après les glyphes car elle partage des octets avec eux.
    ; MAIN_LOOP dessinera ensuite la balle réinitialisée une fois.
    call CLEAR_LEFT_SCORE
    call CLEAR_RIGHT_SCORE
    call DRAW_SCORES
    call DRAW_RACKET_R
    ret

CHECK_LEFT_COLLISION:
    ; La direction utilisée est celle d'avant les rebonds muraux.
    ld hl, (PrevVelX)
    ld a, h
    and #80
    jp z, .no_hit

    ; Centre précédent de la balle au centre ou à droite de celui de la
    ; raquette. Pour deux largeurs de 2 pixels : PrevBallX >= RACKET_L_X (24).
    ld hl, (PrevBallX)
    ld bc, RACKET_L_X
    or a
    sbc hl, bc
    jp c, .no_hit

    ; AABB horizontal final inclusif : BallX dans [23..25].
    ld hl, (BallX)
    ld bc, RACKET_L_FRONT_X
    or a
    sbc hl, bc
    jp nc, .no_hit
    ld hl, (BallX)
    ld bc, BALL_LEFT_OVERLAP_MIN
    or a
    sbc hl, bc
    jp c, .no_hit

    ; AABB vertical final inclusif avec la raquette courante.
    ld hl, (RacketLY)
    ld bc, BALL_HEIGHT - 1
    or a
    sbc hl, bc
    ld (RacketTestMin), hl  ; RacketLY - (BALL_HEIGHT - 1)
    ld hl, (RacketLY)
    ld bc, RACKET_HEIGHT - 1
    add hl, bc
    ld (RacketTestMax), hl  ; RacketLY + RACKET_HEIGHT - 1

    ld hl, (BallY)
    ld de, (RacketTestMin)
    or a
    sbc hl, de
    jp c, .no_hit           ; au-dessus
    ld hl, (RacketTestMax)
    ld de, (BallY)
    or a
    sbc hl, de
    jp c, .no_hit           ; au-dessous

    ; Impact : X=26 et VelX positive dérivée de PrevVelX.
    ; BallY et VelY, déjà résolus par les murs, ne sont pas modifiés ici.
    ld hl, (PrevVelX)
    call NEG_HL
    ld (VelX), hl
    ld hl, RACKET_L_FRONT_X
    ld (BallX), hl
    ret

.no_hit:
    ret

CHECK_RIGHT_COLLISION:
    ; PrevVelX doit être strictement positif : rejeter zéro et les négatifs.
    ld hl, (PrevVelX)
    ld a, h
    or l
    jp z, .no_hit           ; PrevVelX = 0
    ld a, h
    and #80
    jp nz, .no_hit          ; PrevVelX négatif

    ; PrevBallX <= RACKET_R_PREV_MAX, comparaison non signée 16 bits.
    ld hl, RACKET_R_PREV_MAX
    ld de, (PrevBallX)
    or a
    sbc hl, de
    jp c, .no_hit           ; PrevBallX > RACKET_R_PREV_MAX

    ; AABB horizontal final : BallX >= 125 et BallX < 128.
    ld hl, (BallX)
    ld bc, BALL_RIGHT_OVERLAP_MAX
    or a
    sbc hl, bc
    jp nc, .no_hit          ; BallX >= borne exclusive
    ld hl, (BallX)
    ld bc, BALL_RIGHT_OVERLAP_MIN
    or a
    sbc hl, bc
    jp c, .no_hit           ; BallX < borne minimale

    ; AABB vertical final inclusif avec la raquette droite courante.
    ld hl, (RacketRY)
    ld bc, BALL_HEIGHT - 1
    or a
    sbc hl, bc
    ld (RacketTestMin), hl  ; RacketRY - (BALL_HEIGHT - 1)
    ld hl, (RacketRY)
    ld bc, RACKET_HEIGHT - 1
    add hl, bc
    ld (RacketTestMax), hl  ; RacketRY + (RACKET_HEIGHT - 1)

    ld hl, (BallY)
    ld de, (RacketTestMin)
    or a
    sbc hl, de
    jp c, .no_hit           ; au-dessus
    ld hl, (RacketTestMax)
    ld de, (BallY)
    or a
    sbc hl, de
    jp c, .no_hit           ; au-dessous

    ; Impact : BallX=124 et VelX négatif dérivé de PrevVelX.
    ; BallY et VelY, déjà résolus par les murs, ne sont pas modifiés ici.
    ld hl, (PrevVelX)
    call NEG_HL
    ld (VelX), hl
    ld hl, RACKET_R_IMPACT_X
    ld (BallX), hl
    ret

.no_hit:
    ret

NEGATE_VEL_X:
    ld hl, (VelX)
    call NEG_HL
    ld (VelX), hl
    ret

NEGATE_VEL_Y:
    ld hl, (VelY)
    call NEG_HL
    ld (VelY), hl
    ret

NEG_HL:
    xor a
    sub l
    ld l, a
    ld a, 0
    sbc a, h
    ld h, a
    ret

; -------------------------------------------
; Calcul d'une adresse pixel Mode 0
; HL = X (0-159), DE = Y (0-199)
; Sortie : HL = adresse VRAM, A = masque #AA/#55
; Les immediats LD H/L sont volontairement auto-modifiés.
; -------------------------------------------
CALC_PIXEL_ADDRESS:
    push hl         ; Save X

    ; Calcul adresse de la ligne Y via les tables entrelacées.
    ld a, e
    ld hl, TABLE_Y_L
    ld c, a
    ld b, 0
    add hl, bc
    ld a, (hl)
    ld (PIXEL_ADR_L+1), a

    ld hl, TABLE_Y_H
    add hl, bc
    ld a, (hl)
    ld (PIXEL_ADR_H+1), a

    ; Calcul de l'offset X / 2.
    pop hl          ; Restore X
    push hl
    ld b, h
    ld c, l
    srl b
    rr c            ; BC = Offset

PIXEL_ADR_H:
    ld h, 0         ; Self-modified
PIXEL_ADR_L:
    ld l, 0         ; Self-modified
    add hl, bc

    ; Sélection du masque du pixel pair/impair dans l'octet Mode 0.
    pop bc
    ld a, c
    and 1
    ld de, TABLE_PIXEL_MASK
    ld c, a
    ld b, 0
    ex de, hl
    add hl, bc
    ld a, (hl)
    ex de, hl       ; HL = adresse VRAM, A = masque
    ret

; Dessine un pixel blanc sans modifier l'autre pixel de l'octet.
; Conserve HL, DE, BC et AF pour les boucles de dessin.
PLOT_PIXEL:
    push af
    push bc
    push de
    push hl
    call CALC_PIXEL_ADDRESS
    or (hl)         ; Encre blanche = tous les bits du pixel à 1
    ld (hl), a
    pop hl
    pop de
    pop bc
    pop af
    ret

; Sauvegarde un pixel : adresse VRAM (2 octets) + octet d'origine (1).
; IX avance de 3 octets ; les registres d'entrée sont conservés.
SAVE_PIXEL:
    push af
    push bc
    push de
    push hl
    call CALC_PIXEL_ADDRESS
    ld (ix+0), l
    ld (ix+1), h
    ld a, (hl)
    ld (ix+2), a
    inc ix
    inc ix
    inc ix
    pop hl
    pop de
    pop bc
    pop af
    ret

; -------------------------------------------
; PLOT_PIXEL_XOR
; HL = X (0-159), DE = Y (0-199)
; -------------------------------------------
PLOT_PIXEL_XOR:
    push hl         ; Save X
    
    ; Calcul adresse Y
    ld a, e
    ld hl, TABLE_Y_L
    ld c, a
    ld b, 0
    add hl, bc
    ld a, (hl)
    ld (CALC_ADR_L+1), a
    
    ld hl, TABLE_Y_H
    add hl, bc
    ld a, (hl)
    ld (CALC_ADR_H+1), a
    
    ; Calcul adresse X
    pop hl          ; Restore X
    push hl         
    ld b, h
    ld c, l         
    
    ; X / 2 pour offset octet (Mode 0)
    srl b
    rr c
    
    CALC_ADR_H:
    ld h, 0         ; Self-modified
    CALC_ADR_L:
    ld l, 0         ; Self-modified
    add hl, bc      
    
    ; Calcul pixel mask
    pop bc          
    ld a, c
    and 1           ; Modulo 2 (Mode 0)
    
    ld de, TABLE_PIXEL_MASK
    ld c, a
    ld b, 0
    ex de, hl       
    add hl, bc
    ld a, (hl)      
    
    ex de, hl       
    
    xor (hl)
    ld (hl), a
    ret

INIT_TABLES:
    ld ix, TABLE_Y_L
    ld iy, TABLE_Y_H
    ld de, #C000
    ld b, 200
    ld c, 0
    
.loop_tables:
    ld a, e
    ld (ix+0), a
    ld a, d
    ld (iy+0), a
    
    inc ix
    inc iy
    
    ; Next Line Calc
    ld a, d
    add a, 8
    ld d, a
    
    inc c
    ld a, c
    and 7
    jr nz, .next_iter
    
    ld a, d
    sub #40
    ld d, a
    
    ld a, e
    add a, #50
    ld e, a
    jr nc, .no_carry
    inc d
.no_carry:
    
.next_iter:
    djnz .loop_tables
    ret

; -------------------------------------------
; DATA
; -------------------------------------------

; Manche inactive au départ. SpaceWasPressed mémorise l'appui jusqu'au
; relâchement qui lance la manche ; il n'est plus lu une fois RoundActive=1.
RoundActive: db 0
SpaceWasPressed: db 0
SpaceWaitRelease: db 0
LeftScore: defs 1              ; initialisé à 0 dans START uniquement
RightScore: defs 1             ; initialisé à 0 dans START uniquement

BallX:  dw 80
BallY:  dw 100
OldX:   dw 80
OldY:   dw 100
; Position X et vélocité X précédentes pour le test frontal post-clamps.
PrevBallX: dw 80
PrevVelX:  dw 1
VelX:   dw 1
VelY:   dw 1
RacketLY:   dw RACKET_L_Y  ; position courante de la raquette gauche
RacketRY:   dw RACKET_R_Y  ; position courante de la raquette droite
OldRacketLY: dw RACKET_L_Y ; ancienne position utilisée pour l'effacement
OldRacketRY: dw RACKET_R_Y ; ancienne position et restauration du score droit
RacketTestMin: dw 0
RacketTestMax: dw 0

; Balle 2 × 4 pixels CPC, 3 octets sauvegardés par pixel.
SaveBuffer: defs BALL_WIDTH * BALL_HEIGHT * 3
GlyphRow:   defs 1

; Glyphes bloc de 6 × 21 pixels, bits alignés à gauche.
; Chaque bande de 3 lignes est répétée trois fois. Les offsets sont en octets.
GLYPH_TABLE:
ZERO_GLYPH:
    db #FC, #FC, #FC       ; 0 : barre haute
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #FC, #FC, #FC       ; barre basse

ONE_GLYPH:
    db #30, #30, #30       ; 1
    db #30, #30, #30
    db #30, #30, #30
    db #30, #30, #30
    db #30, #30, #30
    db #30, #30, #30
    db #FC, #FC, #FC

TWO_GLYPH:
    db #FC, #FC, #FC       ; 2
    db #0C, #0C, #0C
    db #FC, #FC, #FC
    db #C0, #C0, #C0
    db #C0, #C0, #C0
    db #C0, #C0, #C0
    db #FC, #FC, #FC

THREE_GLYPH:
    db #FC, #FC, #FC       ; 3
    db #0C, #0C, #0C
    db #FC, #FC, #FC
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #FC, #FC, #FC

FOUR_GLYPH:
    db #C0, #C0, #C0       ; 4
    db #CC, #CC, #CC
    db #FC, #FC, #FC
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C

FIVE_GLYPH:
    db #FC, #FC, #FC       ; 5
    db #C0, #C0, #C0
    db #FC, #FC, #FC
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #FC, #FC, #FC

SIX_GLYPH:
    db #FC, #FC, #FC       ; 6
    db #C0, #C0, #C0
    db #FC, #FC, #FC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #FC, #FC, #FC

SEVEN_GLYPH:
    db #FC, #FC, #FC       ; 7
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C

EIGHT_GLYPH:
    db #FC, #FC, #FC       ; 8
    db #CC, #CC, #CC
    db #FC, #FC, #FC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #CC, #CC, #CC
    db #FC, #FC, #FC

NINE_GLYPH:
    db #FC, #FC, #FC       ; 9
    db #CC, #CC, #CC
    db #FC, #FC, #FC
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #0C, #0C, #0C
    db #FC, #FC, #FC

GLYPH_OFFSETS:
    db 0, 21, 42, 63, 84, 105, 126, 147, 168, 189

    ALIGN 256
TABLE_Y_L:  defs 200
TABLE_Y_H:  defs 200

TABLE_PIXEL_MASK:
    db #AA, #55

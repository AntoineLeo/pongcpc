; Pong CPC MVP - Mode 0 (160x200)
; Assembleur: RASM

    ORG #4000

; --------------------------------------------------
; Constantes de rendu visuel (coordonnées en pixels CPC)
; --------------------------------------------------
RACKET_WIDTH       EQU 2
RACKET_HEIGHT      EQU 10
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
SCORE_R_X          EQU 125
SCORE_Y            EQU 37
GLYPH_WIDTH        EQU 6
GLYPH_HEIGHT       EQU 21

; Balle de 2 × 4 pixels CPC pour un rendu visuellement carré en Mode 0.
BALL_WIDTH         EQU 2
BALL_HEIGHT        EQU 4

; Matrice clavier CPC : Espace = ligne 5, bit 7, actif à 0.
SPACE_LINE         EQU 5
SPACE_MASK         EQU #80       ; 0 = enfoncée, 1 = relâchée

; Limites logiques pour la collision frontale avec la raquette gauche.
; Les rectangles sont inclusifs : les contacts sur leurs bords comptent.
RACKET_L_RIGHT        EQU RACKET_L_X + RACKET_WIDTH - 1       ; 25
RACKET_L_FRONT_X      EQU RACKET_L_X + RACKET_WIDTH           ; 26
BALL_LEFT_OVERLAP_MIN EQU RACKET_L_X - (BALL_WIDTH - 1)       ; 23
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
    call ERASE_RACKET_L
    call MOVE_RACKET_L
    call DRAW_RACKET_L
    ; Une fois la manche lancée, la physique ne dépend plus d'Espace.
    ld a, (RoundActive)
    or a
    jr nz, .update_position

    ; Manche inactive : lire Espace après les appels de la raquette.
    ld d, SPACE_LINE
    call READ_KEY_LINE
    and SPACE_MASK
    ; A = #00 si Espace est enfoncée, #80 si elle est relâchée.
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
    ld hl, RACKET_L_X
    ld de, (RacketLY)
    ld b, RACKET_HEIGHT
    ld c, RACKET_WIDTH
    call PLOT_RECT
    ret

ERASE_RACKET_L:
    ; X=24 et X=25 occupent le même octet Mode 0. La balle ayant déjà
    ; été restaurée, effacer cet octet ne peut pas effacer la balle.
    ld de, (RacketLY)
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
    push de                 ; E servira à conserver l’état de O

    ; O : ligne 4, bit 2 (0 = touche pressée).
    ld d, 4
    call READ_KEY_LINE
    and #04
    ld e, a                 ; E = #00 si O pressée, #04 sinon

    ; P : ligne 3, bit 3 (0 = touche pressée).
    ld d, 3
    call READ_KEY_LINE
    and #08
    ld b, a                 ; B = #00 si P pressée, #08 sinon

    ; O+P simultanées : aucun déplacement, y compris aux bornes.
    ld a, e
    or b
    jr z, .end

    ; O seule : monter.
    ld a, e
    or a
    jr z, .move_up

    ; P seule : descendre. Si aucune touche n’est pressée, sortir.
    ld a, b
    or a
    jr z, .move_down
    jr .end

.move_up:
    ld hl, (RacketLY)
    ld bc, RACKET_MIN_Y
    or a
    sbc hl, bc
    jr nc, .up_in_range
    ld hl, RACKET_MIN_Y
    ld (RacketLY), hl
    jr .end
.up_in_range:
    ld a, h
    or l
    jr z, .end
    ld hl, (RacketLY)
    dec hl
    ld (RacketLY), hl
    jr .end

.move_down:
    ld hl, (RacketLY)
    ld bc, RACKET_MAX_Y
    or a
    sbc hl, bc
    jr c, .down_in_range
    ld hl, RACKET_MAX_Y
    ld (RacketLY), hl
    jr .end
.down_in_range:
    ld hl, (RacketLY)
    inc hl
    ld (RacketLY), hl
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
    ld hl, RACKET_R_X
    ld de, RACKET_R_Y
    ld b, RACKET_HEIGHT
    ld c, RACKET_WIDTH
    call PLOT_RECT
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
    ; Score initial 0–0 ; la capture 0–1 est seulement une référence visuelle.
    ld hl, SCORE_L_X
    ld de, SCORE_Y
    ld ix, ZERO_GLYPH
    call DRAW_GLYPH
    ld hl, SCORE_R_X
    ld de, SCORE_Y
    ld ix, ZERO_GLYPH
    call DRAW_GLYPH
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

    ; Résolution d'abord du mur droit.
    ld hl, (BallX)
    ld bc, BALL_RIGHT_LIMIT + 1
    or a
    sbc hl, bc
    jr c, .test_left_wall
    call NEGATE_VEL_X
    ld hl, BALL_RIGHT_LIMIT
    ld (BallX), hl
    jr .update_y

.test_left_wall:
    ; Puis du mur gauche / repli si la raquette sera manquée.
    ld hl, (BallX)
    ld bc, 8
    or a
    sbc hl, bc
    jr nc, .update_y
    call NEGATE_VEL_X
    ld hl, 8
    ld (BallX), hl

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

BallX:  dw 80
BallY:  dw 100
OldX:   dw 80
OldY:   dw 100
; Position X et vélocité X précédentes pour le test frontal post-clamps.
PrevBallX: dw 80
PrevVelX:  dw 1
VelX:   dw 1
VelY:   dw 1
RacketLY:   dw RACKET_L_Y
RacketRY:   dw 100
RacketTestMin: dw 0
RacketTestMax: dw 0

; Balle 2 × 4 pixels CPC, 3 octets sauvegardés par pixel.
SaveBuffer: defs BALL_WIDTH * BALL_HEIGHT * 3
GlyphRow:   defs 1

; Glyphe bloc « 0 » de 6 × 21 pixels, bits alignés à gauche.
; Côtés de 2 pixels (#CC = 110011) et barres haut/bas de 3 pixels (#FC).
ZERO_GLYPH:
    db #FC, #FC, #FC       ; 3 lignes de barre haute
    db #CC, #CC, #CC, #CC, #CC
    db #CC, #CC, #CC, #CC, #CC
    db #CC, #CC, #CC, #CC, #CC
    db #FC, #FC, #FC       ; 3 lignes de barre basse

    ALIGN 256
TABLE_Y_L:  defs 200
TABLE_Y_H:  defs 200

TABLE_PIXEL_MASK:
    db #AA, #55

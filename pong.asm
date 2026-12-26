; Pong CPC MVP - Mode 0 (160x200)
; Assembleur: RASM

    ORG #8000,#4000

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
WINNING_SCORE      EQU 11

; État de fin de match : 0 = jeu en cours, 1 = match terminé.
; Winner vaut 1 pour le joueur gauche et 2 pour le joueur droit.
MATCH_OVER         EQU 1
WINNER_LEFT        EQU 1
WINNER_RIGHT       EQU 2

; Fonte de messages 5 × 7. Chaque caractère occupe une cellule de 6 pixels
; (5 pixels + 1 pixel d'espacement) ; les zones effacées font 48 pixels.
MESSAGE_L_X        EQU 26
MESSAGE_R_X        EQU 78
MESSAGE_Y          EQU 90
MESSAGE_HEIGHT     EQU 7
MESSAGE_CLEAR_BYTES EQU 24

; Accord de la majeur sur les trois voies du PSG à 1 MHz.
; period = 1 000 000 / (16 × fréquence), arrondie à l'entier le plus proche.
CHORD_PERIOD_A       EQU 142       ; A4 ≈ 440 Hz
CHORD_PERIOD_CSHARP  EQU 113       ; C#5 ≈ 554 Hz
CHORD_PERIOD_E       EQU 95        ; E5 ≈ 659 Hz
CHORD_MIXER          EQU #38       ; tons A/B/C activés, bruits désactivés, port AY A en entrée
CHORD_VOLUME         EQU 6         ; volume modéré, sans enveloppe matérielle
CHORD_FRAMES         EQU 6         ; 6 frames à 50 Hz, puis volume 0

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

; État privé d'un buffer. IY pointe sur le début de cette structure ;
; le tampon de sauvegarde de la balle est donc directement accessible en IX.
STATE_SAVE         EQU 0
STATE_OLD_L        EQU BALL_WIDTH * BALL_HEIGHT * 3
STATE_OLD_R        EQU STATE_OLD_L + 2
STATE_SCORE_L      EQU STATE_OLD_R + 2
STATE_SCORE_R      EQU STATE_SCORE_L + 1
STATE_VISIBLE      EQU STATE_SCORE_R + 1
STATE_SAVE_COUNT   EQU STATE_VISIBLE + 1
STATE_MSG_L        EQU STATE_SAVE_COUNT + 1
STATE_MSG_R        EQU STATE_MSG_L + 1
STATE_SIZE         EQU STATE_MSG_R + 1

START:
    di
    ; RMR=#8C : Mode 0, ROM haute et ROM basse désactivées. Cette commande
    ; doit précéder le premier CALL, car la pile #3F00 doit être en RAM.
    ld bc, #7F8C
    out (c), c
    ld sp, #3F00

    ; Blanchit la bordure et les 16 encres avant toute construction vidéo.
    ; Cela réduit l'artefact de démarrage, mais la prise en compte palette
    ; peut survenir au prochain latch vidéo : une ancienne frame peut encore
    ; être visible au premier CLS sur matériel réel.
    call BLANK_PALETTE

    ; Initialiser explicitement l'attente du service au tennis.
    xor a
    ld (RoundActive), a       ; 0 = manche inactive
    ld (MatchOver), a         ; 0 = match en cours
    ld (Winner), a            ; 0 = aucun gagnant
    ld (SpaceWasPressed), a   ; 0 = aucun appui mémorisé
    ld (SpaceWaitRelease), a  ; 0 = nouveau cycle de service accepté
    ld (LeftScore), a         ; score gauche persistant initialisé uniquement ici
    ld (RightScore), a        ; score droit persistant initialisé uniquement ici
    call INIT_TABLES
    xor a
    ld (AudioFrames), a
    call SILENCE_AUDIO        ; silence PSG dès l'initialisation

    ; BLANK_PALETTE a déjà posé le fond et la bordure noirs. L'encre blanche
    ; du jeu sera restaurée après la construction des deux buffers.

    ; --- Initialisation des DEUX buffers ---
    ; Buffer A : physiquement #4000, reste caché pendant sa construction.
    call SELECT_WRITE_A
    call INIT_BUFFER_STATE
    call CLS            ; Effacer la fenêtre vidéo logique #4000
    call DRAW_CENTER_LINE
    call DRAW_RACKET_L
    call DRAW_SCORES
    call DRAW_RACKET_R
    call DRAW_BALL

    ; Buffer B : physiquement #C000, écrit via #4000 avec le mapping #C3.
    ; A reste caché ; la palette blanchie réduit l'artefact de démarrage de B,
    ; sans garantir l'absence d'une ancienne frame au premier latch vidéo.
    call SELECT_WRITE_B
    call INIT_BUFFER_STATE
    call CLS
    call DRAW_CENTER_LINE
    call DRAW_RACKET_L
    call DRAW_SCORES
    call DRAW_RACKET_R
    call DRAW_BALL

    ; A et B sont maintenant complets : A peut devenir visible avant de
    ; restaurer l'encre blanche du jeu.
    call SELECT_VISIBLE_A

    ; Restaurer l'encre blanche du jeu après le blanchiment initial.
    ld bc, #7F0F
    out (c), c
    ld bc, #7F4B
    out (c), c

    ; État de départ : A visible, B prêt à être écrit. Le premier flip
    ; affichera B, dont l'image complète vient d'être inicialisée.
    call SELECT_WRITE_B

MAIN_LOOP:
    ; --- VBL ---
    ld b, #F5
.wait_vbl:
    in a, (c)
    rra
    jr nc, .wait_vbl

    ; Afficher le buffer dont le rendu est terminé et sélectionner l'autre
    ; pour l'écriture. IY pointe alors sur son état privé.
    call FLIP_BUFFER
    call UPDATE_AUDIO         ; une seule décroissance logicielle par frame

    ; --- Logique : les positions globales avancent une seule fois ---
    ; MatchOver fige les raquettes, la balle et toute la physique. Seule
    ; la gestion du cycle Espace reste active sur l'écran final.
    ld a, (MatchOver)
    or a
    jr nz, .match_over

    call MOVE_RACKET_L
    call MOVE_RACKET_R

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

    ; Front enfoncée -> relâchée : lancer dès cette frame. La visibilité
    ; des scores est déduite de RoundActive lors du rendu du buffer caché.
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

.match_over:
    ; Une relance ne se fait que sur un nouveau cycle appui -> relâchement.
    ; RESTART_MATCH active immédiatement la manche, mais ne l'intègre pas
    ; pendant cette frame : l'état initial reste visible une frame.
    call HANDLE_MATCH_OVER_SPACE
    jr .draw_ball

.update_position:
    call UPDATE_POSITION

.draw_ball:
    ; Le buffer caché contient une image ancienne. Restaurer d'abord la
    ; balle et les raquettes avec les états propres à CE buffer, puis
    ; réconcilier les scores avec l'état global avant de redessiner.
    call ERASE_BALL
    call ERASE_RACKET_L
    call ERASE_RACKET_R
    call SYNC_SCORES
    call SYNC_MESSAGES
    call RESTORE_RIGHT_UNITS_IF_OVERLAP
    call DRAW_RACKET_L
    call DRAW_RACKET_R
    call DRAW_BALL
    call SAVE_CURRENT_RACKET_POSITIONS

    jp MAIN_LOOP


; -------------------------------------------
; ROUTINES
; -------------------------------------------

CLS:
    ld hl, #4000
    ld de, #4001
    ld bc, #3FFF    ; Taille VRAM - 1 (16KB)
    ld (hl), 0
    ldir
    ret

; -------------------------------------------
; Sélection matérielle des buffers
; -------------------------------------------
; Le CPU utilise toujours la fenêtre logique #4000-#7FFF. #C0 la relie
; à la banque physique #4000 ; #C3 la relie à la banque physique #C000.
SELECT_WRITE_A:
    ld bc, #7FC0
    out (c), c
    xor a
    ld (WriteBuffer), a
    ld hl, BufferStateA
    ld (CurrentState), hl
    push hl
    pop iy                 ; IY = état du buffer en cours d'écriture
    ret

SELECT_WRITE_B:
    ld bc, #7FC3
    out (c), c
    ld a, 1
    ld (WriteBuffer), a
    ld hl, BufferStateB
    ld (CurrentState), hl
    push hl
    pop iy
    ret

; Le CRTC lit la RAM principale linéairement, indépendamment du MMR.
; R12/R13 = #10/#00 pour #4000 et #30/#00 pour #C000.
SELECT_VISIBLE_A:
    ld bc, #BC0C
    out (c), c
    ld bc, #BD10
    out (c), c
    ld bc, #BC0D
    out (c), c
    ld bc, #BD00
    out (c), c
    ret

SELECT_VISIBLE_B:
    ld bc, #BC0C
    out (c), c
    ld bc, #BD30
    out (c), c
    ld bc, #BC0D
    out (c), c
    ld bc, #BD00
    out (c), c
    ret

; Blanchit la bordure et les 16 encres sans toucher au Mode 0 ni au MMR.
; Utilisé uniquement pendant l'initialisation ; D sert d'index d'encre.
BLANK_PALETTE:
    ld bc, #7F10
    out (c), c
    ld bc, #7F54
    out (c), c
    ld d, 0
.ink_loop:
    ld c, d
    ld b, #7F
    out (c), c             ; sélectionne l'encre D
    ld bc, #7F54
    out (c), c             ; écrit le noir dans cette encre
    inc d
    ld a, d
    cp 16
    jr nz, .ink_loop
    ret

; À la VBL, l'ancien buffer de travail devient visible et l'ancien buffer
; visible devient le buffer caché. Les branches rendent le commutation
; explicite ; aucune valeur n'est inversée par XOR.
FLIP_BUFFER:
    ld a, (WriteBuffer)
    or a
    jr nz, .write_was_b
    call SELECT_VISIBLE_A
    call SELECT_WRITE_B
    ret
.write_was_b:
    call SELECT_VISIBLE_B
    call SELECT_WRITE_A
    ret

; Initialise les anciennes positions et l'état des scores du buffer désigné
; par IY. Les octets de sauvegarde de la balle sont remplis par DRAW_BALL.
INIT_BUFFER_STATE:
    ld hl, (RacketLY)
    ld (iy+STATE_OLD_L), l
    ld (iy+STATE_OLD_L+1), h
    ld hl, (RacketRY)
    ld (iy+STATE_OLD_R), l
    ld (iy+STATE_OLD_R+1), h
    ld a, (LeftScore)
    ld (iy+STATE_SCORE_L), a
    ld a, (RightScore)
    ld (iy+STATE_SCORE_R), a
    ld a, (RoundActive)
    or a
    jr z, .scores_visible
    xor a
    jr .store_visible
.scores_visible:
    ld a, 1
.store_visible:
    ld (iy+STATE_VISIBLE), a
    ld a, (BallX)
    and 1
    jr z, .even_save_count
    ld a, 8
    jr .store_save_count
.even_save_count:
    ld a, 4
.store_save_count:
    ld (iy+STATE_SAVE_COUNT), a
    xor a
    ld (iy+STATE_MSG_L), a
    ld (iy+STATE_MSG_R), a
    ret

; Mémorise les positions réellement dessinées dans le buffer courant. Ces
; valeurs seront utilisées au prochain passage de CE buffer en écriture.
SAVE_CURRENT_RACKET_POSITIONS:
    ld hl, (RacketLY)
    ld (iy+STATE_OLD_L), l
    ld (iy+STATE_OLD_L+1), h
    ld hl, (RacketRY)
    ld (iy+STATE_OLD_R), l
    ld (iy+STATE_OLD_R+1), h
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
    call PREPARE_ROW
    ld b, RACKET_HEIGHT
.row_loop:
    ld (hl), #FF
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    ret

ERASE_RACKET_L:
    ld e, (iy+STATE_OLD_L)
    ld d, (iy+STATE_OLD_L+1)
    ld hl, RACKET_L_X
    call PREPARE_ROW
    ld b, RACKET_HEIGHT
.row_loop:
    ld (hl), 0
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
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

; Écriture générique AY-3-8912 via le PPI 8255.
; Entrée : C = registre, A = donnée. Les registres AF/BC/DE sont préservés ;
; HL, IX et IY ne sont pas utilisés. À la sortie, le port A du PPI est en
; sortie et le PSG est inactif. Appeler PSG_RESTORE_KEYBOARD avant le clavier.
PSG_WRITE:
    push af
    push bc
    push de
    ld d, c                 ; D = registre
    ld e, a                 ; E = donnée

    ld bc, #F782            ; PPI port A en sortie
    out (c), c
    ld c, d
    ld b, #F4               ; numéro de registre sur le port A
    out (c), c
    ld bc, #F6C0            ; sélection du registre PSG
    out (c), c
    ld bc, #F600            ; PSG inactif
    out (c), c

    ld a, e                 ; donnée sur le port A
    ld b, #F4
    out (c), a
    ld bc, #F680            ; écriture dans le registre sélectionné
    out (c), c
    ld bc, #F600            ; PSG inactif
    out (c), c

    pop de
    pop bc
    pop af
    ret

; Force R7=#38 : tons A/B/C activés, bruits désactivés et port AY A en
; entrée pour le clavier. Restaure ensuite l'état attendu par READ_KEY_LINE :
; registre 14 sélectionné, port A du PPI en sortie et PSG inactif.
; AF et BC sont préservés ; HL, IX et IY ne sont pas utilisés.
PSG_RESTORE_KEYBOARD:
    push af
    push bc
    ld c, 7
    ld a, CHORD_MIXER
    call PSG_WRITE
    ld bc, #F782
    out (c), c
    ld bc, #F40E
    out (c), c
    ld bc, #F6C0
    out (c), c
    ld bc, #F600
    out (c), c
    pop bc
    pop af
    ret

; Accord de la majeur A4/C#5/E5, simultané sur les voies A/B/C.
PLAY_CHORD:
    ld c, 0
    ld a, CHORD_PERIOD_A
    call PSG_WRITE
    ld c, 1
    xor a
    call PSG_WRITE
    ld c, 2
    ld a, CHORD_PERIOD_CSHARP
    call PSG_WRITE
    ld c, 3
    xor a
    call PSG_WRITE
    ld c, 4
    ld a, CHORD_PERIOD_E
    call PSG_WRITE
    ld c, 5
    xor a
    call PSG_WRITE
    ld c, 7
    ld a, CHORD_MIXER
    call PSG_WRITE
    ld c, 8
    ld a, CHORD_VOLUME
    call PSG_WRITE
    ld c, 9
    ld a, CHORD_VOLUME
    call PSG_WRITE
    ld c, 10
    ld a, CHORD_VOLUME
    call PSG_WRITE
    call PSG_RESTORE_KEYBOARD
    ld a, CHORD_FRAMES
    ld (AudioFrames), a
    ret

; Coupe les trois volumes et annule l'enveloppe. Utilisé à l'initialisation,
; sur les buts/la victoire et lors d'une relance.
SILENCE_AUDIO:
    xor a
    ld (AudioFrames), a
    ld c, 8
    call PSG_WRITE
    ld c, 9
    call PSG_WRITE
    ld c, 10
    call PSG_WRITE
    jp PSG_RESTORE_KEYBOARD

; Une appel par frame : 6→5→4→3→2→1→0, soit environ 120 ms à 50 Hz.
UPDATE_AUDIO:
    ld a, (AudioFrames)
    or a
    ret z
    dec a
    ld (AudioFrames), a
    ld c, 8                 ; A contient le nouveau volume pour R8/R9/R10
    call PSG_WRITE
    ld c, 9
    call PSG_WRITE
    ld c, 10
    call PSG_WRITE
    jp PSG_RESTORE_KEYBOARD

DRAW_RACKET_R:
    ld hl, RACKET_R_X
    ld de, (RacketRY)
    call PREPARE_ROW
    ld b, RACKET_HEIGHT
.row_loop:
    ld (hl), #FF
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    ret

ERASE_RACKET_R:
    ld e, (iy+STATE_OLD_R)
    ld d, (iy+STATE_OLD_R+1)
    ld hl, RACKET_R_X
    call PREPARE_ROW
    ld b, RACKET_HEIGHT
.row_loop:
    ld (hl), 0
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    ret

RESTORE_RIGHT_UNITS_IF_OVERLAP:
    ; La visibilité est celle du buffer en cours de rendu, réconciliée par
    ; SYNC_SCORES. Ne jamais restaurer un score masqué pendant une manche.
    ld a, (iy+STATE_VISIBLE)
    or a
    ret z

    ; Utiliser l'ancienne position DE CET buffer. Les rectangles sont
    ; inclusifs : le score occupe Y=37..57 et la raquette 10 pixels.
    ld l, (iy+STATE_OLD_R)
    ld h, (iy+STATE_OLD_R+1)
    ld de, SCORE_Y + GLYPH_HEIGHT       ; 58 : première ligne sous le score
    or a
    sbc hl, de
    jr nc, .no_restore      ; ancienne position sous le score

    ld l, (iy+STATE_OLD_R)
    ld h, (iy+STATE_OLD_R+1)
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
    push ix
    ld hl, SCORE_L_TENS_X
    ld de, SCORE_Y
    call PREPARE_ROW
    ld b, GLYPH_HEIGHT
.row_loop:
    push hl                 ; conserve le début de la ligne courante
    ld (hl), 0             ; X=36/37
    inc hl
    ld (hl), 0             ; X=38/39
    inc hl
    ld (hl), 0             ; X=40/41
    inc hl
    ld (hl), 0             ; X=42/43
    inc hl
    ld (hl), 0             ; X=44/45
    inc hl
    ld (hl), 0             ; X=46/47
    inc hl
    ld a, (hl)
    and #55                ; efface X=48, conserve X=49
    ld (hl), a

    pop hl                  ; restaure le début de la ligne
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    pop ix
    ret

; Efface uniquement les dizaines gauche/droite (3 octets par ligne).
CLEAR_LEFT_TENS:
    ld hl, SCORE_L_TENS_X
    ld de, SCORE_Y
    call PREPARE_ROW
    ld b, GLYPH_HEIGHT
.row_loop:
    push hl
    ld (hl), 0
    inc hl
    ld (hl), 0
    inc hl
    ld (hl), 0
    pop hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    ret

CLEAR_RIGHT_TENS:
    ld hl, SCORE_R_TENS_X
    ld de, SCORE_Y
    call PREPARE_ROW
    ld b, GLYPH_HEIGHT
.row_loop:
    push hl
    ld (hl), 0
    inc hl
    ld (hl), 0
    inc hl
    ld (hl), 0
    pop hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    ret

; Réconcilie les scores DU buffer caché avec l'état global. Chaque buffer
; mémorise ses propres valeurs et sa visibilité : un buffer vieux de deux
; frames ne peut donc pas conserver un ancien score ou une ancienne masque.
SYNC_SCORES:
    ld a, (LeftScore)
    cp (iy+STATE_SCORE_L)
    jr nz, .redraw
    ld a, (RightScore)
    cp (iy+STATE_SCORE_R)
    jr nz, .redraw

    ; RoundActive=0 signifie scores visibles ; RoundActive=1 les masque.
    ld a, (RoundActive)
    or a
    jr z, .global_scores_visible
    xor a
    jr .compare_visibility
.global_scores_visible:
    ld a, 1
.compare_visibility:
    ld b, a
    ld a, (iy+STATE_VISIBLE)
    cp b
    jr z, .done

.redraw:
    ld a, (RoundActive)
    or a
    jr nz, .hide_requested

    ; Scores visibles : les glyphes réécrivent tous leurs octets. Ne clear
    ; que les dizaines lorsqu'on passe de deux chiffres à un chiffre.
    ld a, (iy+STATE_VISIBLE)
    or a
    jr z, .draw_visible          ; ancienne image masquée : zone déjà noire
    ld a, (LeftScore)
    cp 10
    jr nc, .left_tens_done
    ld a, (iy+STATE_SCORE_L)
    cp 10
    jr c, .left_tens_done
    call CLEAR_LEFT_TENS
.left_tens_done:
    ld a, (RightScore)
    cp 10
    jr nc, .right_tens_done
    ld a, (iy+STATE_SCORE_R)
    cp 10
    jr c, .right_tens_done
    call CLEAR_RIGHT_TENS
.right_tens_done:
.draw_visible:
    call DRAW_SCORES
    jr .scores_hidden

.hide_requested:
    ld a, (iy+STATE_VISIBLE)
    or a
    jr z, .scores_hidden         ; scores déjà masqués dans CE buffer
    call CLEAR_LEFT_SCORE
    call CLEAR_RIGHT_SCORE
.scores_hidden:
    ; Mémoriser l'état réellement rendu dans CE buffer.
    ld a, (LeftScore)
    ld (iy+STATE_SCORE_L), a
    ld a, (RightScore)
    ld (iy+STATE_SCORE_R), a
    ld a, (RoundActive)
    or a
    jr z, .visible_state
    xor a
    jr .store_state_visible
.visible_state:
    ld a, 1
.store_state_visible:
    ld (iy+STATE_VISIBLE), a
.done:
    ret

; Réconcilie les deux messages avec l'état global et avec CE buffer.
; MessageWantL/R : 0 = absent, 1 = YOU WIN, 2 = YOU LOSE.
SYNC_MESSAGES:
    xor a
    ld (MessageWantL), a
    ld (MessageWantR), a
    ld hl, MESSAGE_Y
    ld (MessageY), hl

    ld a, (MatchOver)
    or a
    jr z, .compare
    ld a, (Winner)
    cp WINNER_LEFT
    jr z, .left_wins
    ld a, 2
    ld (MessageWantL), a
    ld a, 1
    ld (MessageWantR), a
    jr .compare
.left_wins:
    ld a, 1
    ld (MessageWantL), a
    ld a, 2
    ld (MessageWantR), a

.compare:
    ld a, (MessageWantL)
    cp (iy+STATE_MSG_L)
    jr z, .compare_right
    ld hl, MESSAGE_L_X
    ld de, MESSAGE_Y
    call CLEAR_MESSAGE_AREA
    ld a, (MessageWantL)
    or a
    jr z, .left_state
    call DRAW_LEFT_MESSAGE
.left_state:
    ld a, (MessageWantL)
    ld (iy+STATE_MSG_L), a

.compare_right:
    ld a, (MessageWantR)
    cp (iy+STATE_MSG_R)
    jr z, .done
    ld hl, MESSAGE_R_X
    ld de, MESSAGE_Y
    call CLEAR_MESSAGE_AREA
    ld a, (MessageWantR)
    or a
    jr z, .right_state
    call DRAW_RIGHT_MESSAGE
.right_state:
    ld a, (MessageWantR)
    ld (iy+STATE_MSG_R), a
.done:
    ret

DRAW_LEFT_MESSAGE:
    ld a, (MessageWantL)
    cp 1
    jr z, .win
    ld hl, YOU_LOSE_TEXT
    jr .ready
.win:
    ld hl, YOU_WIN_TEXT
.ready:
    ld de, MESSAGE_L_X
    jp DRAW_TEXT

DRAW_RIGHT_MESSAGE:
    ld a, (MessageWantR)
    cp 1
    jr z, .win
    ld hl, YOU_LOSE_TEXT
    jr .ready
.win:
    ld hl, YOU_WIN_TEXT
.ready:
    ld de, MESSAGE_R_X
    jp DRAW_TEXT

; Efface une zone de 48 pixels × 7 lignes sans toucher aux octets voisins.
; Entrée : HL=X pair, DE=Y.
CLEAR_MESSAGE_AREA:
    call PREPARE_ROW
    ld b, MESSAGE_HEIGHT
.row_loop:
    push bc
    push hl
    ld b, MESSAGE_CLEAR_BYTES
.clear_loop:
    ld (hl), 0
    inc hl
    djnz .clear_loop
    pop hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    pop bc
    djnz .row_loop
    ret

; Texte null-terminated en HL, X pair en DE ; MessageY contient Y.
; Fonte 5 × 7, cellule de 6 pixels. IX est préservé, IY ne change pas.
DRAW_TEXT:
    push ix
    ld (MessageTextPtr), hl
    ld (MessageX), de
.char_loop:
    ld hl, (MessageTextPtr)
    ld a, (hl)
    or a
    jr z, .done
    cp ' '
    jr z, .advance_char
    sub 'A'

    ; Index de lettre × 21 octets (7 lignes × 3 octets Mode 0).
    ld l, a
    ld h, 0
    push hl                 ; i
    add hl, hl              ; 2i
    add hl, hl              ; 4i
    push hl                 ; 4i
    add hl, hl              ; 8i
    add hl, hl              ; 16i
    pop bc                  ; 4i
    add hl, bc              ; 20i
    pop bc                  ; i
    add hl, bc              ; 21i
    ld de, SMALL_FONT
    add hl, de
    ld (MessageFontPtr), hl

    ld hl, (MessageX)
    ld de, (MessageY)
    call PREPARE_ROW
    ld a, MESSAGE_HEIGHT
    ld (MessageRow), a
.row_loop:
    ; IX contient l'adresse vidéo courante ; HL charge la fonte.
    ; L'IX appelant est sauvegardé une fois à l'entrée de DRAW_TEXT.
    push hl
    pop ix
    ld hl, (MessageFontPtr)
    ld a, (hl)
    ld (ix+0), a
    inc hl
    ld a, (hl)
    ld (ix+1), a
    inc hl
    ld a, (hl)
    ld (ix+2), a
    inc hl
    ld (MessageFontPtr), hl
    push ix
    pop hl
    ; Avance à la ligne CPC suivante via les deltas existants.
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    ld a, (MessageRow)
    dec a
    ld (MessageRow), a
    jr nz, .row_loop
.advance_char:
    ld hl, (MessageTextPtr)
    inc hl
    ld (MessageTextPtr), hl
    ld hl, (MessageX)
    ld bc, 6
    add hl, bc
    ld (MessageX), hl
    jr .char_loop
.done:
    pop ix
    ret

; Efface les deux zones du score droit ligne par ligne. Les masques
; complémentaires préservent X=124 et X=131, qui partagent des octets
; avec les glyphes. La raquette droite est restaurée après le redraw.
CLEAR_RIGHT_SCORE:
    push ix
    ld hl, SCORE_R_TENS_X
    ld de, SCORE_Y
    call PREPARE_ROW
    ld b, GLYPH_HEIGHT
.row_loop:
    push hl                 ; conserve le début de la ligne courante
    ld (hl), 0             ; X=118/119
    inc hl
    ld (hl), 0             ; X=120/121
    inc hl
    ld (hl), 0             ; X=122/123
    inc hl
    ld a, (hl)
    and #AA                ; conserve X=124, efface X=125
    ld (hl), a
    inc hl
    ld (hl), 0             ; X=126/127
    inc hl
    ld (hl), 0             ; X=128/129
    inc hl
    ld a, (hl)
    and #55                ; efface X=130, conserve X=131
    ld (hl), a

    pop hl                  ; restaure le début de la ligne
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
    pop ix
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

; A = chiffre de 0 à 9. Mémorise l'index utilisé par le rendu préexpandé.
SELECT_GLYPH:
    cp 10
    jr c, .valid_digit
    ld a, 9
.valid_digit:
    ld (GlyphIndex), a
    ret

; Prépare une ligne de glyphe ou de score.
; Entrée : HL=X, DE=Y.
; Sortie : HL=adresse vidéo de la première ligne + X/2,
;          DE=pointeur sur ROW_DELTAS+2*Y.
; É aussi GlyphParity et GlyphByteOffset pour le rendu Mode 0.
PREPARE_ROW:
    ld a, l
    and 1
    ld (GlyphParity), a
    ld b, h
    ld c, l
    srl b
    rr c
    ld a, c
    ld (GlyphByteOffset), a

    ; Calcule d'abord la pointeuse de deltas, sans perdre Y.
    push de
    ld h, d
    ld l, e
    add hl, hl
    ld bc, ROW_DELTAS
    add hl, bc
    push hl
    pop bc
    pop de

    ; Calcule la base de ligne dans VIDEO_ROW_ADDR.
    ld h, d
    ld l, e
    add hl, hl
    ld de, VIDEO_ROW_ADDR
    add hl, de
    ld a, (hl)
    inc hl
    ld h, (hl)
    ld l, a

    ; Ajoute X/2 sans perdre la pointeuse de deltas en BC.
    ld a, (GlyphByteOffset)
    push bc             ; sauvegarde le pointeur de delta avant de changer C
    ld c, a
    ld b, 0
    add hl, bc
    pop bc
    push bc
    pop de
    ret

; Dispatcher des routines de glyphes compilées.
; HL=X, DE=Y ; GlyphIndex est posé par SELECT_GLYPH.
DRAW_GLYPH:
    push ix
    ld a, l
    and 1
    jr z, .kind_even
    ld a, l
    cp SCORE_R_X
    jr z, .kind_right
    ld a, 1
    jr .kind_ready
.kind_even:
    xor a
    jr .kind_ready
.kind_right:
    ld a, 2
.kind_ready:
    ld (GlyphKind), a
    call PREPARE_ROW
    push hl

    ld a, (GlyphKind)
    or a
    jr z, .base_even
    cp 1
    jr z, .base_odd_left
    ld hl, COMPILED_ODD_R_BASE
    jr .base_ready
.base_odd_left:
    ld hl, COMPILED_ODD_L_BASE
    jr .base_ready
.base_even:
    ld hl, COMPILED_EVEN_BASE
.base_ready:
    ld a, (GlyphIndex)
    ld c, a
    ld b, 0
    add hl, bc
    add hl, bc
    ld a, (hl)
    inc hl
    ld h, (hl)
    ld l, a
    push hl
    pop ix
    pop hl
    ld b, GLYPH_HEIGHT
    jp (ix)

ERASE_BALL:
    ; Restaure les octets sauvegardés du buffer courant. Le nombre d'entrées
    ; est 4 si BallX est pair, 8 s'il est impair.
    push iy
    pop ix                 ; IX = tampon de sauvegarde de ce buffer
    ld a, (iy+STATE_SAVE_COUNT)
    ld b, a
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
    push iy
    pop ix                 ; IX = tampon de sauvegarde de ce buffer
    call PREPARE_ROW

    ; Mémorise le nombre d'entrées de sauvegarde pour ERASE_BALL.
    ld a, (GlyphParity)
    or a
    jr z, .ball_even_count
    ld a, 8
    jr .ball_count_ready
.ball_even_count:
    ld a, 4
.ball_count_ready:
    ld (iy+STATE_SAVE_COUNT), a
    ld b, BALL_HEIGHT
.row_loop:
    push hl                ; conserve le début de ligne pour le delta
    ld a, (GlyphParity)
    or a
    jr z, .even_row

    ; BallX impair : deux octets, deux entrées de sauvegarde.
    ld (ix+0), l
    ld (ix+1), h
    ld a, (hl)
    ld (ix+2), a
    inc hl
    ld (ix+3), l
    ld (ix+4), h
    ld a, (hl)
    ld (ix+5), a
    dec hl
    ld a, (hl)
    or #55
    ld (hl), a
    inc hl
    ld a, (hl)
    or #AA
    ld (hl), a
    inc ix
    inc ix
    inc ix
    inc ix
    inc ix
    inc ix
    jr .row_done
.even_row:
    ; BallX pair : un octet plein, une entrée de sauvegarde.
    ld (ix+0), l
    ld (ix+1), h
    ld a, (hl)
    ld (ix+2), a
    ld (hl), #FF
    inc ix
    inc ix
    inc ix
.row_done:
    pop hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    djnz .row_loop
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
    ; Un seul point par sortie droite ; la sécurité 99 reste, mais 11 termine le match.
    ld a, (LeftScore)
    cp MAX_LEFT_SCORE
    jr nc, .left_score_saturated
    inc a
    ld (LeftScore), a
    cp WINNING_SCORE
    jr nz, .left_not_winner
    ld a, WINNER_LEFT
    call ENTER_MATCH_OVER
    ret
.left_not_winner:
    ; Le prochain service part vers la gauche.
    ld hl, #FFFF
    ld (VelX), hl
    ld (PrevVelX), hl
    jp POST_GOAL_RESET
.left_score_saturated:
    ld hl, #FFFF
    ld (VelX), hl
    ld (PrevVelX), hl
    jp POST_GOAL_RESET

SCORE_RIGHT_GOAL:
    ; Un seul point par sortie gauche ; la sécurité 99 reste, mais 11 termine le match.
    ld a, (RightScore)
    cp MAX_RIGHT_SCORE
    jr nc, .right_score_saturated
    inc a
    ld (RightScore), a
    cp WINNING_SCORE
    jr nz, .right_not_winner
    ld a, WINNER_RIGHT
    call ENTER_MATCH_OVER
    ret
.right_not_winner:
    ; Le prochain service part vers la droite.
    ld hl, 1
    ld (VelX), hl
    ld (PrevVelX), hl
    jp POST_GOAL_RESET
.right_score_saturated:
    ld hl, 1
    ld (VelX), hl
    ld (PrevVelX), hl
    jp POST_GOAL_RESET

ENTER_MATCH_OVER:
    ; A = Winner. Le score vient d'être incrémenté à 11 ; on ne fait pas
    ; POST_GOAL_RESET afin de figer la balle et les raquettes à leur place.
    ld (Winner), a
    call SILENCE_AUDIO        ; aucun résidu sonore sur la victoire
    ld a, MATCH_OVER
    ld (MatchOver), a
    xor a
    ld (RoundActive), a       ; scores visibles sur l'écran final
    ld (SpaceWasPressed), a

    ; Si Espace est maintenue au moment de la victoire, son relâchement
    ; sera absorbé et un nouveau cycle complet sera exigé.
    ld d, SPACE_LINE
    call READ_KEY_LINE
    and SPACE_MASK
    jr z, .space_held_at_win
    xor a
    ld (SpaceWaitRelease), a
    ret
.space_held_at_win:
    ld a, 1
    ld (SpaceWaitRelease), a
    ret

POST_GOAL_RESET:
    ; La manche suivante attend un nouveau service.
    call SILENCE_AUDIO        ; pas de résidu sonore sur un but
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

    ; Ne pas dessiner ici : la logique vient de changer RoundActive et les
    ; scores. SYNC_SCORES réconciliera le buffer caché avant son prochain
    ; affichage, puis la balle réinitialisée sera dessinée une seule fois.
    ret

HANDLE_MATCH_OVER_SPACE:
    ; Sur l'écran final, un front appui -> relâchement réinitialise et
    ; lance directement la manche. Un Espace maintenu à la victoire doit
    ; d'abord être relâché sans déclencher de relance.
    ld d, SPACE_LINE
    call READ_KEY_LINE
    and SPACE_MASK
    ld e, a                 ; 0 = enfoncée, #80 = relâchée

    ld a, (SpaceWaitRelease)
    or a
    jr z, .space_normal
    ld a, e
    or a
    jr z, .space_still_held
    xor a
    ld (SpaceWaitRelease), a
    ld (SpaceWasPressed), a
    ret
.space_still_held:
    xor a
    ld (SpaceWasPressed), a
    ret

.space_normal:
    ld a, e
    or a
    jr z, .space_pressed
    ld a, (SpaceWasPressed)
    or a
    ret z                   ; relâchement sans nouvel appui
    call RESTART_MATCH
    ret
.space_pressed:
    ld a, 1
    ld (SpaceWasPressed), a
    ret

RESTART_MATCH:
    ; État initial complet, puis manche active sans second appui. Le rendu
    ; réconciliera les messages et les scores dans les deux buffers.
    xor a
    ld (MatchOver), a
    ld (Winner), a
    ld (SpaceWasPressed), a
    ld (SpaceWaitRelease), a
    ld (LeftScore), a
    ld (RightScore), a

    ld hl, 80
    ld (BallX), hl
    ld (PrevBallX), hl
    ld (OldX), hl
    ld hl, 100
    ld (BallY), hl
    ld (OldY), hl
    ld hl, 1
    ld (VelX), hl
    ld (PrevVelX), hl
    ld (VelY), hl
    ld hl, RACKET_L_Y
    ld (RacketLY), hl
    ld hl, RACKET_R_Y
    ld (RacketRY), hl

    call SILENCE_AUDIO        ; efface aussi une enveloppe en cours
    ld a, 1
    ld (RoundActive), a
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
    call PLAY_CHORD           ; impact gauche confirmé uniquement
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
    call PLAY_CHORD           ; impact droit confirmé uniquement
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
    ld de, #4000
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
MatchOver: db 0
Winner: db 0
SpaceWasPressed: db 0
SpaceWaitRelease: db 0
LeftScore: defs 1              ; initialisé à 0 dans START uniquement
RightScore: defs 1             ; initialisé à 0 dans START uniquement

; État temporaire du renderer de messages (jamais un état de buffer).
MessageWantL: defs 1
MessageWantR: defs 1
MessageY: dw MESSAGE_Y
MessageTextPtr: dw 0
MessageFontPtr: dw 0
MessageX: dw 0
MessageRow: defs 1

; État audio global, indépendant des deux BufferState.
AudioFrames: defs 1          ; 0 = silencieux, sinon volume/enveloppe courant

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
RacketTestMin: dw 0
RacketTestMax: dw 0

; Deux états de rendu indépendants. Chaque structure commence par les
; 24 octets (adresse logique + fond) de la balle 2 × 4, puis les anciennes
; positions des raquettes, les scores, leur visibilité et les deux messages.
; Chaque structure fait 34 octets.
BufferStateA:
    defs BALL_WIDTH * BALL_HEIGHT * 3
    dw RACKET_L_Y
    dw RACKET_R_Y
    db 0, 0, 1              ; LeftScore, RightScore, scores visibles
    db 4, 0, 0              ; sauvegarde, message gauche, message droit
BufferStateB:
    defs BALL_WIDTH * BALL_HEIGHT * 3
    dw RACKET_L_Y
    dw RACKET_R_Y
    db 0, 0, 1
    db 4, 0, 0

; 0 = écriture A/#C0, 1 = écriture B/#C3. CurrentState est aussi chargé
; dans IY par SELECT_WRITE_A/B ; il est utile pour l'inspection et le debug.
WriteBuffer: db 0
CurrentState: dw BufferStateA
GlyphRow:   defs 1              ; conservé pour compatibilité avec l'ancien code
GlyphIndex: defs 1              ; chiffre 0–9 sélectionné par SELECT_GLYPH
GlyphKind: defs 1               ; 0=pair, 1=impair gauche, 2=unités droites
GlyphParity: defs 1             ; X modulo 2 pour les masques Mode 0
GlyphByteOffset: defs 1         ; X / 2, offset d'octet dans la ligne

YOU_WIN_TEXT:
    db "YOU WIN", 0
YOU_LOSE_TEXT:
    db "YOU LOSE", 0

; Fonte générique 5 × 7, A–Z. Chaque lettre occupe 21 octets :
; 7 lignes × 3 octets Mode 0. Le sixième pixel de chaque cellule reste noir.
SMALL_FONT:
    ; A
    db #55, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    ; B
    db #FF, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #00
    ; C
    db #55, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #AA
    db #55, #FF, #00
    ; D
    db #FF, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #00
    ; E
    db #FF, #FF, #AA
    db #AA, #00, #00
    db #AA, #00, #00
    db #FF, #FF, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #FF, #FF, #AA
    ; F
    db #FF, #FF, #AA
    db #AA, #00, #00
    db #AA, #00, #00
    db #FF, #FF, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    ; G
    db #55, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #00
    db #AA, #FF, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #55, #FF, #00
    ; H
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    ; I
    db #FF, #FF, #AA
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #FF, #FF, #AA
    ; J
    db #00, #FF, #AA
    db #00, #55, #00
    db #00, #55, #00
    db #00, #55, #00
    db #00, #55, #00
    db #AA, #55, #00
    db #55, #AA, #00
    ; K
    db #AA, #00, #AA
    db #AA, #55, #00
    db #AA, #AA, #00
    db #FF, #00, #00
    db #AA, #AA, #00
    db #AA, #55, #00
    db #AA, #00, #AA
    ; L
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #FF, #FF, #AA
    ; M
    db #AA, #00, #AA
    db #FF, #55, #AA
    db #AA, #AA, #AA
    db #AA, #AA, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    ; N
    db #AA, #00, #AA
    db #FF, #00, #AA
    db #AA, #AA, #AA
    db #AA, #55, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    ; O
    db #55, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #55, #FF, #00
    ; P
    db #FF, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #00
    db #AA, #00, #00
    db #AA, #00, #00
    db #AA, #00, #00
    ; Q
    db #55, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #AA, #AA
    db #AA, #55, #00
    db #55, #AA, #AA
    ; R
    db #FF, #FF, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #FF, #FF, #00
    db #AA, #AA, #00
    db #AA, #55, #00
    db #AA, #00, #AA
    ; S
    db #55, #FF, #AA
    db #AA, #00, #00
    db #AA, #00, #00
    db #55, #FF, #00
    db #00, #00, #AA
    db #00, #00, #AA
    db #FF, #FF, #00
    ; T
    db #FF, #FF, #AA
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    ; U
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #55, #FF, #00
    ; V
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #55, #55, #00
    db #00, #AA, #00
    ; W
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #AA, #AA, #AA
    db #AA, #AA, #AA
    db #AA, #AA, #AA
    db #55, #55, #00
    ; X
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #55, #55, #00
    db #00, #AA, #00
    db #55, #55, #00
    db #AA, #00, #AA
    db #AA, #00, #AA
    ; Y
    db #AA, #00, #AA
    db #AA, #00, #AA
    db #55, #55, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    db #00, #AA, #00
    ; Z
    db #FF, #FF, #AA
    db #00, #00, #AA
    db #00, #55, #00
    db #00, #AA, #00
    db #55, #00, #00
    db #AA, #00, #00
    db #FF, #FF, #AA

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

    ; Tables de rendu préexpandées : 6 bits de glyphe -> masques Mode 0.
    ; Organisation : glyphe, parité X, 21 lignes, 4 masques par ligne.
    ; Glyphes compilés par motif de 3 lignes identiques, bords impairs protégés.
    COMPILED_EVEN_BASE:
    dw COMPILED_EVEN_0
    dw COMPILED_EVEN_1
    dw COMPILED_EVEN_2
    dw COMPILED_EVEN_3
    dw COMPILED_EVEN_4
    dw COMPILED_EVEN_5
    dw COMPILED_EVEN_6
    dw COMPILED_EVEN_7
    dw COMPILED_EVEN_8
    dw COMPILED_EVEN_9

    COMPILED_ODD_L_BASE:
    dw COMPILED_ODD_L_0
    dw COMPILED_ODD_L_1
    dw COMPILED_ODD_L_2
    dw COMPILED_ODD_L_3
    dw COMPILED_ODD_L_4
    dw COMPILED_ODD_L_5
    dw COMPILED_ODD_L_6
    dw COMPILED_ODD_L_7
    dw COMPILED_ODD_L_8
    dw COMPILED_ODD_L_9

    COMPILED_ODD_R_BASE:
    dw COMPILED_ODD_R_0
    dw COMPILED_ODD_R_1
    dw COMPILED_ODD_R_2
    dw COMPILED_ODD_R_3
    dw COMPILED_ODD_R_4
    dw COMPILED_ODD_R_5
    dw COMPILED_ODD_R_6
    dw COMPILED_ODD_R_7
    dw COMPILED_ODD_R_8
    dw COMPILED_ODD_R_9

COMPILED_EVEN_0:
    call COMPILED_EVEN_0_0
    call COMPILED_EVEN_0_1
    call COMPILED_EVEN_0_2
    call COMPILED_EVEN_0_3
    call COMPILED_EVEN_0_4
    call COMPILED_EVEN_0_5
    call COMPILED_EVEN_0_6
    pop ix
    ret

COMPILED_EVEN_0_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_0_1:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_0_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_0_3:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_0_4:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_0_5:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_0_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1:
    call COMPILED_EVEN_1_0
    call COMPILED_EVEN_1_1
    call COMPILED_EVEN_1_2
    call COMPILED_EVEN_1_3
    call COMPILED_EVEN_1_4
    call COMPILED_EVEN_1_5
    call COMPILED_EVEN_1_6
    pop ix
    ret

COMPILED_EVEN_1_0:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1_1:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1_2:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1_3:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1_4:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1_5:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_1_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2:
    call COMPILED_EVEN_2_0
    call COMPILED_EVEN_2_1
    call COMPILED_EVEN_2_2
    call COMPILED_EVEN_2_3
    call COMPILED_EVEN_2_4
    call COMPILED_EVEN_2_5
    call COMPILED_EVEN_2_6
    pop ix
    ret

COMPILED_EVEN_2_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2_1:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2_3:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2_4:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2_5:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_2_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3:
    call COMPILED_EVEN_3_0
    call COMPILED_EVEN_3_1
    call COMPILED_EVEN_3_2
    call COMPILED_EVEN_3_3
    call COMPILED_EVEN_3_4
    call COMPILED_EVEN_3_5
    call COMPILED_EVEN_3_6
    pop ix
    ret

COMPILED_EVEN_3_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3_1:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3_3:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3_4:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3_5:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_3_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4:
    call COMPILED_EVEN_4_0
    call COMPILED_EVEN_4_1
    call COMPILED_EVEN_4_2
    call COMPILED_EVEN_4_3
    call COMPILED_EVEN_4_4
    call COMPILED_EVEN_4_5
    call COMPILED_EVEN_4_6
    pop ix
    ret

COMPILED_EVEN_4_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4_1:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4_3:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4_4:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4_5:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_4_6:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5:
    call COMPILED_EVEN_5_0
    call COMPILED_EVEN_5_1
    call COMPILED_EVEN_5_2
    call COMPILED_EVEN_5_3
    call COMPILED_EVEN_5_4
    call COMPILED_EVEN_5_5
    call COMPILED_EVEN_5_6
    pop ix
    ret

COMPILED_EVEN_5_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5_1:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5_3:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5_4:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5_5:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_5_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6:
    call COMPILED_EVEN_6_0
    call COMPILED_EVEN_6_1
    call COMPILED_EVEN_6_2
    call COMPILED_EVEN_6_3
    call COMPILED_EVEN_6_4
    call COMPILED_EVEN_6_5
    call COMPILED_EVEN_6_6
    pop ix
    ret

COMPILED_EVEN_6_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6_1:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6_3:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6_4:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6_5:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_6_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7:
    call COMPILED_EVEN_7_0
    call COMPILED_EVEN_7_1
    call COMPILED_EVEN_7_2
    call COMPILED_EVEN_7_3
    call COMPILED_EVEN_7_4
    call COMPILED_EVEN_7_5
    call COMPILED_EVEN_7_6
    pop ix
    ret

COMPILED_EVEN_7_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7_1:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7_2:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7_3:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7_4:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7_5:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_7_6:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8:
    call COMPILED_EVEN_8_0
    call COMPILED_EVEN_8_1
    call COMPILED_EVEN_8_2
    call COMPILED_EVEN_8_3
    call COMPILED_EVEN_8_4
    call COMPILED_EVEN_8_5
    call COMPILED_EVEN_8_6
    pop ix
    ret

COMPILED_EVEN_8_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8_1:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8_3:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8_4:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8_5:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_8_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9:
    call COMPILED_EVEN_9_0
    call COMPILED_EVEN_9_1
    call COMPILED_EVEN_9_2
    call COMPILED_EVEN_9_3
    call COMPILED_EVEN_9_4
    call COMPILED_EVEN_9_5
    call COMPILED_EVEN_9_6
    pop ix
    ret

COMPILED_EVEN_9_0:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9_1:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9_2:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9_3:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9_4:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9_5:
    ld c, 3
 .repeat:
    ld (hl), #00
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_EVEN_9_6:
    ld c, 3
 .repeat:
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0:
    call COMPILED_ODD_L_0_0
    call COMPILED_ODD_L_0_1
    call COMPILED_ODD_L_0_2
    call COMPILED_ODD_L_0_3
    call COMPILED_ODD_L_0_4
    call COMPILED_ODD_L_0_5
    call COMPILED_ODD_L_0_6
    pop ix
    ret

COMPILED_ODD_L_0_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_0_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1:
    call COMPILED_ODD_L_1_0
    call COMPILED_ODD_L_1_1
    call COMPILED_ODD_L_1_2
    call COMPILED_ODD_L_1_3
    call COMPILED_ODD_L_1_4
    call COMPILED_ODD_L_1_5
    call COMPILED_ODD_L_1_6
    pop ix
    ret

COMPILED_ODD_L_1_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_1_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2:
    call COMPILED_ODD_L_2_0
    call COMPILED_ODD_L_2_1
    call COMPILED_ODD_L_2_2
    call COMPILED_ODD_L_2_3
    call COMPILED_ODD_L_2_4
    call COMPILED_ODD_L_2_5
    call COMPILED_ODD_L_2_6
    pop ix
    ret

COMPILED_ODD_L_2_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_2_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3:
    call COMPILED_ODD_L_3_0
    call COMPILED_ODD_L_3_1
    call COMPILED_ODD_L_3_2
    call COMPILED_ODD_L_3_3
    call COMPILED_ODD_L_3_4
    call COMPILED_ODD_L_3_5
    call COMPILED_ODD_L_3_6
    pop ix
    ret

COMPILED_ODD_L_3_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_3_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4:
    call COMPILED_ODD_L_4_0
    call COMPILED_ODD_L_4_1
    call COMPILED_ODD_L_4_2
    call COMPILED_ODD_L_4_3
    call COMPILED_ODD_L_4_4
    call COMPILED_ODD_L_4_5
    call COMPILED_ODD_L_4_6
    pop ix
    ret

COMPILED_ODD_L_4_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_4_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5:
    call COMPILED_ODD_L_5_0
    call COMPILED_ODD_L_5_1
    call COMPILED_ODD_L_5_2
    call COMPILED_ODD_L_5_3
    call COMPILED_ODD_L_5_4
    call COMPILED_ODD_L_5_5
    call COMPILED_ODD_L_5_6
    pop ix
    ret

COMPILED_ODD_L_5_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_5_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6:
    call COMPILED_ODD_L_6_0
    call COMPILED_ODD_L_6_1
    call COMPILED_ODD_L_6_2
    call COMPILED_ODD_L_6_3
    call COMPILED_ODD_L_6_4
    call COMPILED_ODD_L_6_5
    call COMPILED_ODD_L_6_6
    pop ix
    ret

COMPILED_ODD_L_6_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_6_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7:
    call COMPILED_ODD_L_7_0
    call COMPILED_ODD_L_7_1
    call COMPILED_ODD_L_7_2
    call COMPILED_ODD_L_7_3
    call COMPILED_ODD_L_7_4
    call COMPILED_ODD_L_7_5
    call COMPILED_ODD_L_7_6
    pop ix
    ret

COMPILED_ODD_L_7_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_7_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8:
    call COMPILED_ODD_L_8_0
    call COMPILED_ODD_L_8_1
    call COMPILED_ODD_L_8_2
    call COMPILED_ODD_L_8_3
    call COMPILED_ODD_L_8_4
    call COMPILED_ODD_L_8_5
    call COMPILED_ODD_L_8_6
    pop ix
    ret

COMPILED_ODD_L_8_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_8_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9:
    call COMPILED_ODD_L_9_0
    call COMPILED_ODD_L_9_1
    call COMPILED_ODD_L_9_2
    call COMPILED_ODD_L_9_3
    call COMPILED_ODD_L_9_4
    call COMPILED_ODD_L_9_5
    call COMPILED_ODD_L_9_6
    pop ix
    ret

COMPILED_ODD_L_9_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_L_9_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0:
    call COMPILED_ODD_R_0_0
    call COMPILED_ODD_R_0_1
    call COMPILED_ODD_R_0_2
    call COMPILED_ODD_R_0_3
    call COMPILED_ODD_R_0_4
    call COMPILED_ODD_R_0_5
    call COMPILED_ODD_R_0_6
    pop ix
    ret

COMPILED_ODD_R_0_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_0_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1:
    call COMPILED_ODD_R_1_0
    call COMPILED_ODD_R_1_1
    call COMPILED_ODD_R_1_2
    call COMPILED_ODD_R_1_3
    call COMPILED_ODD_R_1_4
    call COMPILED_ODD_R_1_5
    call COMPILED_ODD_R_1_6
    pop ix
    ret

COMPILED_ODD_R_1_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #55
    inc hl
    ld (hl), #AA
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_1_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2:
    call COMPILED_ODD_R_2_0
    call COMPILED_ODD_R_2_1
    call COMPILED_ODD_R_2_2
    call COMPILED_ODD_R_2_3
    call COMPILED_ODD_R_2_4
    call COMPILED_ODD_R_2_5
    call COMPILED_ODD_R_2_6
    pop ix
    ret

COMPILED_ODD_R_2_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_2_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3:
    call COMPILED_ODD_R_3_0
    call COMPILED_ODD_R_3_1
    call COMPILED_ODD_R_3_2
    call COMPILED_ODD_R_3_3
    call COMPILED_ODD_R_3_4
    call COMPILED_ODD_R_3_5
    call COMPILED_ODD_R_3_6
    pop ix
    ret

COMPILED_ODD_R_3_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_3_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4:
    call COMPILED_ODD_R_4_0
    call COMPILED_ODD_R_4_1
    call COMPILED_ODD_R_4_2
    call COMPILED_ODD_R_4_3
    call COMPILED_ODD_R_4_4
    call COMPILED_ODD_R_4_5
    call COMPILED_ODD_R_4_6
    pop ix
    ret

COMPILED_ODD_R_4_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_4_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5:
    call COMPILED_ODD_R_5_0
    call COMPILED_ODD_R_5_1
    call COMPILED_ODD_R_5_2
    call COMPILED_ODD_R_5_3
    call COMPILED_ODD_R_5_4
    call COMPILED_ODD_R_5_5
    call COMPILED_ODD_R_5_6
    pop ix
    ret

COMPILED_ODD_R_5_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_5_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6:
    call COMPILED_ODD_R_6_0
    call COMPILED_ODD_R_6_1
    call COMPILED_ODD_R_6_2
    call COMPILED_ODD_R_6_3
    call COMPILED_ODD_R_6_4
    call COMPILED_ODD_R_6_5
    call COMPILED_ODD_R_6_6
    pop ix
    ret

COMPILED_ODD_R_6_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #00
    inc hl
    ld a, (hl)
    and #55
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_6_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7:
    call COMPILED_ODD_R_7_0
    call COMPILED_ODD_R_7_1
    call COMPILED_ODD_R_7_2
    call COMPILED_ODD_R_7_3
    call COMPILED_ODD_R_7_4
    call COMPILED_ODD_R_7_5
    call COMPILED_ODD_R_7_6
    pop ix
    ret

COMPILED_ODD_R_7_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_7_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8:
    call COMPILED_ODD_R_8_0
    call COMPILED_ODD_R_8_1
    call COMPILED_ODD_R_8_2
    call COMPILED_ODD_R_8_3
    call COMPILED_ODD_R_8_4
    call COMPILED_ODD_R_8_5
    call COMPILED_ODD_R_8_6
    pop ix
    ret

COMPILED_ODD_R_8_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_8_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9:
    call COMPILED_ODD_R_9_0
    call COMPILED_ODD_R_9_1
    call COMPILED_ODD_R_9_2
    call COMPILED_ODD_R_9_3
    call COMPILED_ODD_R_9_4
    call COMPILED_ODD_R_9_5
    call COMPILED_ODD_R_9_6
    pop ix
    ret

COMPILED_ODD_R_9_0:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9_1:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #AA
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9_2:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9_3:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9_4:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9_5:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    ld (hl), a
    inc hl
    ld (hl), #00
    inc hl
    ld (hl), #55
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

COMPILED_ODD_R_9_6:
    ld c, 3
 .repeat:
    ld a, (hl)
    and #AA
    or #55
    ld (hl), a
    inc hl
    ld (hl), #FF
    inc hl
    ld (hl), #FF
    inc hl
    ld a, (hl)
    and #55
    or #AA
    ld (hl), a
    inc hl
    dec hl
    dec hl
    dec hl
    dec hl
    ld a, (de)
    add a, l
    ld l, a
    inc de
    ld a, (de)
    adc a, h
    ld h, a
    inc de
    dec c
    jr nz, .repeat
    ret

    ; Deltas 16 bits entre les adresses de lignes CPC consecutives.
    ROW_DELTAS:
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048, 51280
    dw 2048, 2048, 2048, 2048, 2048, 2048, 2048

    VIDEO_ROW_ADDR:
    dw 16384, 18432, 20480, 22528, 24576, 26624, 28672, 30720
    dw 16464, 18512, 20560, 22608, 24656, 26704, 28752, 30800
    dw 16544, 18592, 20640, 22688, 24736, 26784, 28832, 30880
    dw 16624, 18672, 20720, 22768, 24816, 26864, 28912, 30960
    dw 16704, 18752, 20800, 22848, 24896, 26944, 28992, 31040
    dw 16784, 18832, 20880, 22928, 24976, 27024, 29072, 31120
    dw 16864, 18912, 20960, 23008, 25056, 27104, 29152, 31200
    dw 16944, 18992, 21040, 23088, 25136, 27184, 29232, 31280
    dw 17024, 19072, 21120, 23168, 25216, 27264, 29312, 31360
    dw 17104, 19152, 21200, 23248, 25296, 27344, 29392, 31440
    dw 17184, 19232, 21280, 23328, 25376, 27424, 29472, 31520
    dw 17264, 19312, 21360, 23408, 25456, 27504, 29552, 31600
    dw 17344, 19392, 21440, 23488, 25536, 27584, 29632, 31680
    dw 17424, 19472, 21520, 23568, 25616, 27664, 29712, 31760
    dw 17504, 19552, 21600, 23648, 25696, 27744, 29792, 31840
    dw 17584, 19632, 21680, 23728, 25776, 27824, 29872, 31920
    dw 17664, 19712, 21760, 23808, 25856, 27904, 29952, 32000
    dw 17744, 19792, 21840, 23888, 25936, 27984, 30032, 32080
    dw 17824, 19872, 21920, 23968, 26016, 28064, 30112, 32160
    dw 17904, 19952, 22000, 24048, 26096, 28144, 30192, 32240
    dw 17984, 20032, 22080, 24128, 26176, 28224, 30272, 32320
    dw 18064, 20112, 22160, 24208, 26256, 28304, 30352, 32400
    dw 18144, 20192, 22240, 24288, 26336, 28384, 30432, 32480
    dw 18224, 20272, 22320, 24368, 26416, 28464, 30512, 32560
    dw 18304, 20352, 22400, 24448, 26496, 28544, 30592, 32640

    ALIGN 256
TABLE_Y_L:  defs 200
TABLE_Y_H:  defs 200

TABLE_PIXEL_MASK:
    db #AA, #55

; Fin du programme principal logique (#8000-#B391), stocké physiquement à #4000.
MAIN_END:

; Loader inclus dans le fichier unique, à #7400-#7415.
; Il copie le programme de #4000 vers #8000 puis saute à START.
    ORG #7400
LOADER_START:
    di
    ld hl,#4000
    ld de,#8000
    ld bc,MAIN_END-START
.copy:
    ld a,(hl)
    ld (de),a
    inc hl
    inc de
    dec bc
    ld a,b
    or c
    jr nz,.copy
    jp #8000
LOADER_END:

; Export brut principal lu à son adresse physique #4000.
; Le DSK unique contient le programme à #4000 et le loader à #7400.
    RUN LOADER_START
    SAVE 'pong.bin',#4000,MAIN_END-START
    SAVE 'PONG.BIN',#4000,LOADER_END-#4000,DSK,'pong.dsk'

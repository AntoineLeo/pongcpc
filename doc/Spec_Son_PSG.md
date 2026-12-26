# Spec: Accord PSG sur les raquettes

## Déclenchement

`PLAY_CHORD` n’est appelé que dans les branches d’impact confirmé de `CHECK_LEFT_COLLISION` et `CHECK_RIGHT_COLLISION`, après les écritures de `VelX` et `BallX`. Aucun appel n’est fait pour un mur, un service, un but ou une victoire. `SILENCE_AUDIO` est appelé à l’initialisation, sur les buts/la victoire et lors d’une relance pour éviter tout résidu.

L’état d’enveloppe `AudioFrames` est global et n’appartient à aucun `BufferState`.

## Accord et registres AY-3-8912

- Horloge PSG : 1 MHz ; trois tones A/B/C, sans bruit.
- Formule : `period = 1 000 000 / (16 × frequency)`, arrondie à l’entier le plus proche.
- A4 ≈ 440 Hz : période 142 = `#008E` (R0=`#8E`, R1=`#00`).
- C#5 ≈ 554 Hz : période 113 = `#0071` (R2=`#71`, R3=`#00`).
- E5 ≈ 659 Hz : période 95 = `#005F` (R4=`#5F`, R5=`#00`).
- R7 mixer = `#38` : tons A/B/C activés (bits 0–2 à 0), bruits désactivés (bits 3–5 à 1), **bit6=0 pour maintenir le port AY A du clavier en INPUT**, bit7=0. `#F8` est incorrect car son bit6=1 configure ce port en OUTPUT.
- R8/R9/R10 = 6 au déclenchement : volume modéré, bit d’enveloppe matérielle à 0.

## Écriture PPI et clavier

`PSG_WRITE` accepte C=registre et A=donnée. Il préserve AF/BC/DE et n’utilise ni HL, ni IX, ni IY. La séquence utilise le port A du PPI `#F4xx` et le port C `#F6xx` :

1. `#F782` : port A du PPI en sortie ;
2. numéro de registre sur `#F4xx`, puis `#F6C0` (sélection) et `#F600` (inactif) ;
3. donnée sur `#F4xx`, puis `#F680` (écriture) et `#F600` (inactif).

`PSG_RESTORE_KEYBOARD` réapplique d’abord R7=`#38` via `PSG_WRITE`, puis restaure le registre 14 avec `#F40E`, `#F6C0`, `#F600`, et laisse le port A du PPI en sortie. Ainsi, l’initialisation, `SILENCE_AUDIO`, `UPDATE_AUDIO`, le retrigger et cet appel de restauration laissent tous R7 à `#38` et bit6 à 0. `READ_KEY_LINE` peut donc sélectionner explicitement sa ligne clavier. Les écritures ne touchent pas à IY, qui pointe sur l’état du buffer.

## Enveloppe logicielle

`UPDATE_AUDIO` est appelé une fois par frame après `FLIP_BUFFER`. À partir de 6, il écrit les volumes R8/R9/R10 avec les valeurs 5, 4, 3, 2, 1, 0 sur six frames à 50 Hz, soit environ 120 ms. À zéro, les volumes restent à 0 et la routine ne refait aucune écriture. Un nouvel impact retrigger `PLAY_CHORD` et remet l’enveloppe à 6.

## Validation et limites

- Dump des registres AY par une routine de diagnostic : périodes `8E/00`, `71/00`, `5F/00`, mixer `38`, volumes `06/06/06` au déclenchement, puis `00/00/00` après l’enveloppe. R7=`#38` et bit6=0 sont vérifiés après `PLAY_CHORD`, `UPDATE_AUDIO`, `SILENCE_AUDIO` et `PSG_RESTORE_KEYBOARD`.
- Impacts gauche et droit, retrigger, absence de déclenchement sur mur/service/but/victoire et fonctionnement du clavier après les écritures ont été testés dans CPCSyntaxError.
- **La correction est validée statiquement et par les registres R7 dans l’émulateur.** Si CPCSyntaxError ne modélise pas la direction électrique du port AY, le comportement électrique réel du clavier reste à tester sur CPC. **L’écoute réelle n’est pas validée** non plus ; les tests sonores sur CPC/matériel restent à faire par l’utilisateur.
- Aucun pire cas de cycles par frame n’a été mesuré de manière fiable ; aucune garantie de tearing ou de budget de frame n’est affirmée.

# Spec: Architecture Mémoire & RAM (CPC 6128)

## RAM principale et RAM d'extension

Le CPC 6128 possède 64 Kio de RAM principale, divisés en quatre banks de 16 Kio, et 64 Kio supplémentaires d'extension (128 Kio au total). Le Pong n'utilise que la RAM principale :

- bank 0 : `#0000-#3FFF` ;
- bank 1 : `#4000-#7FFF` (buffer physique A) ;
- bank 2 : `#8000-#BFFF` (code et données) ;
- bank 3 : `#C000-#FFFF` (buffer physique B).

Les banks d'extension ne sont pas utilisées. Les configurations MMR `#C0` et `#C3` utilisées ici remappent la fenêtre CPU `#4000-#7FFF` ; elles ne déplacent pas le code en `#8000-#BFFF`. Le CRTC continue à lire la RAM principale physique linéairement, indépendamment du mapping CPU.

## Carte mémoire du jeu

| Plage | Usage |
| :--- | :--- |
| `#0000-#3DFF` | Non utilisé par le jeu. La ROM basse peut y être mappée avant l'initialisation du programme. |
| `#3E00-#3FFF` | Marge de pile réservée. `SP` initial vaut `#3F00` et la pile croît vers les adresses basses. |
| `#4000-#7FFF` | Buffer physique A et fenêtre logique CPU commune aux deux buffers. |
| `#8000-#B391` | Code, données, fonte 5×7, glyphes compilés, audio et tables du programme (`ORG #8000`). |
| `#B392-#BFFF` | Zone libre dans la banque 2. |
| `#C000-#FFFF` | Buffer physique B. Ne contient ni code ni pile. |

Le binaire final fait 13 202 octets, occupe `#8000-#B391` et est chargé à `#8000`.

### ROM basse et pile

La pile est initialisée après `RMR=#8C`, avant le premier `CALL`. Cette commande conserve le Mode 0 et désactive les ROM haute et basse, ce qui rend la zone `#3F00` accessible en RAM. Sans elle, la ROM basse peut couvrir cette zone : les écritures de pile vont sous la ROM, mais les relectures peuvent venir de la ROM. Les adresses de retour lues peuvent donc différer de celles écrites et corrompre la pile. Il est inexact de résumer cela à des « écritures perdues ».

## Fenêtre vidéo logique

Tous les dessins CPU utilisent la base logique `#4000` :

- `INIT_TABLES`, `CLS`, `CALC_PIXEL_ADDRESS`, `PLOT_PIXEL`, `SAVE_PIXEL`, `PLOT_FULL_BYTE`, `PLOT_PIXEL_XOR`, `SAVE_RECT`, `PLOT_RECT`, les scores, les sprites et `DRAW_BOUNDARIES` utilisent cette base ou les tables dérivées ;
- les adresses conservées dans les tampons de la balle sont donc aussi logiques ;
- `#C0` dirige la fenêtre vers la banque physique A `#4000` ;
- `#C3` la dirige vers la banque physique B `#C000`.

Le Mode 0 utilise 80 octets par ligne, 160 pixels et 200 lignes. Les tables `TABLE_Y_L/TABLE_Y_H` décrivent l'entrelacement CPC dans la fenêtre `#4000-#7FFF`. Les accès directs à `#C000` sont interdits pour le CPU du jeu, y compris sur 6128.

## CRTC

R12/R13 sélectionnent l'adresse de départ affichée :

- `#10/#00` pour `#4000` (buffer A) ;
- `#30/#00` pour `#C000` (buffer B).

Les registres sont sélectionnés via `#BCxx` et leurs valeurs sont écrites via `#BDxx`. Le double buffering ne copie pas les 16 Kio entre les buffers pendant le jeu ; il change seulement le MMR CPU et l'offset CRTC à la VBL. Le séquencement exact R12/R13/MMR et ses limites de validation sont documentés dans `Spec_Double_Buffering.md`.

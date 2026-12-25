# Pong CPC - MVP

Projet de Pong pour Amstrad CPC en Mode 0 couleur (160x200 pixels).

## Prérequis

- RASM assembler (à obtenir séparément, `rasm_x64.exe` à la racine du projet n'est pas suivi par Git)
- Un émulateur Amstrad CPC

## Build

Depuis le répertoire racine :

```bat
.\build.bat    # Compile pong.asm → pong.dsk
.\build_poc.bat    # Compile poc_char.asm → poc_char.dsk
```

Le flag `-eo` écrase l'image disque existante. **Fermez le DSK dans l'émulateur avant de reconstruire**.

## État actuel

- Une seule balle rebondit dans un rectangle de bordures
- Coordonnées X : 0–159, Y : 0–199 (Mode 0)
- Balle avec rebonds sur les quatre murs ; pas de raquettes, clavier, collisions balle/raquette, buts, score ou écran de fin

## Objectifs futurs

- Implémenter deux raquettes contrôlées par le clavier
- Ajouter le système de score (victoire à 11 points)
- Gérer les collisions et les buts

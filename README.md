# Pong CPC - MVP
Projet de Pong pour Amstrad CPC en Mode 0 couleur (160x200 pixels).

## Prérequis
- Le MCP `rasm` pour assembler les sources Z80 ;
- Un émulateur Amstrad CPC.

## Build
Utilisez le MCP `rasm` avec `assemble_file` pour assembler `pong.asm` et produire `pong.bin`.

## Emulation
Utiliser le MCP `CPCSyntaxError` pour tester la bonne exécution du code

## État actuel
- Une seule balle rebondit dans un rectangle de bordures
- Coordonnées X : 0–159, Y : 0–199 (Mode 0)
- Balle avec rebonds sur les quatre murs ; pas de raquettes, clavier, collisions balle/raquette, buts, score ou écran de fin

## Objectifs futurs
- Implémenter deux raquettes contrôlées par le clavier
- Ajouter le système de score (victoire à 11 points)
- Gérer les collisions et les buts

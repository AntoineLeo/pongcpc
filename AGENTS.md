# Repository guide

## Build and verify

- From the repository root on Windows, run `.\build.bat` for `pong.asm` or `.\build_poc.bat` for `poc_char.asm`. Both call `.\rasm_x64.exe <source> -eo`; `-eo` overwrites an existing disk image, so close that image in the emulator before rebuilding.
- The assembly files generate `pong.dsk` and `poc_char.dsk` through their final `SAVE ..., DSK, ...` directives. Reload the disk in the emulator after a successful build; there is no automated test or CI suite.
- `rasm_x64.exe` and `*.dsk` are gitignored. A fresh checkout needs a local RASM binary (the included one reports v3.0.3) and generated disk images.

## Entry points and source of truth

- `pong.asm` is the main game (`ORG #4000`). It uses **Mode 0** with `#7F8C`, resolution 160x200 pixels. X coordinates range from 0–159, Y from 0–199. The code uses pixel coordinates divided by 2 for byte offsets and `#AA`/`#55` pixel masks for the interleaved pixel bits in Mode 0.
- `poc_char.asm` is a separate **Mode 2** character-display proof, also at `ORG #4000`; do not apply its graphics assumptions to Pong.
- Follow the assembly and build scripts when Markdown notes conflict with them. In particular, `manage_sprite.md` says XOR was rejected, but Pong currently draws and erases the ball with `PLOT_PIXEL_XOR`.

## CPC-specific gotchas

- Video RAM is `#C000–#FFFF` and is scanline-interleaved, not linear. Use `INIT_TABLES`, `TABLE_Y_L`, and `TABLE_Y_H` for Y addresses: adjacent scanlines within a character row differ by `#0800`, with a correction at row boundaries.
- `PLOT_PIXEL_XOR` patches its own `LD H`/`LD L` immediates. Preserve that self-modifying behavior deliberately, and account for color inversion when sprites overlap.
- The main loop waits on PPI `#F5` bit 0, then erases the ball, updates position, and draws it. Keep video updates in this VBL-synchronized section unless deliberately changing the timing strategy.

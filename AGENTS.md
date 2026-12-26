# Repository guide

## Build and verify

- From the repository root on Windows, call MCP `rasm`.
- The assembly files generate `pong.bin` (raw main binary) and `pong.dsk` containing only `PONG.BIN`.
- `ORG #8000,#4000` keeps logical game addresses at `#8000-#B391` while storing the block physically at `#4000-#7391`; the loader is included at `#7400-#7415`.
- The only user command is `RUN"PONG.BIN`: the file loads at `#4000`, and its `#7400` entry copies the program to `#8000-#B391` before jumping to `START=#8000`.
- Before rebuilding through MCP, remove the old `pong.dsk`; alternatively, use `C:\tools\rasm.exe pong.asm -eo` to overwrite the file in an existing DSK.
-  Verify the generated file by loading and running it with the MCP `CPCSyntaxError` emulator after a successful build;


## Entry points and source of truth

- `pong.asm` is the main game (`ORG #8000`). It uses **Mode 0** with `#7F8C`, resolution 160x200 pixels. X coordinates range from 0–159, Y from 0–199. The code uses pixel coordinates divided by 2 for byte offsets and `#AA`/`#55` pixel masks for the interleaved pixel bits in Mode 0.
- Follow the assembly and build scripts when Markdown notes conflict with them. In particular, `manage_sprite.md` says XOR was rejected; current ball rendering uses direct byte writes and row deltas rather than `PLOT_PIXEL_XOR`.

## CPC-specific gotchas

- Video RAM is `#C000–#FFFF` and is scanline-interleaved, not linear. Use `INIT_TABLES`, `TABLE_Y_L`, and `TABLE_Y_H` for Y addresses: adjacent scanlines within a character row differ by `#0800`, with a correction at row boundaries.
- `PLOT_PIXEL_XOR` patches its own `LD H`/`LD L` immediates. Preserve that self-modifying behavior deliberately, and account for color inversion when sprites overlap.
- The main loop waits on PPI `#F5` bit 0, then erases the ball, updates position, and draws it. Keep video updates in this VBL-synchronized section unless deliberately changing the timing strategy.

## CPC Reference documentation
- Technical documentation about the Amstrad CPC is available in the `doc`subdirectory.

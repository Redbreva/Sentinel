# Acornsoft THE SENTINEL (1986 BBC Model B Edition) — Native macOS Python Port

A standalone, native macOS implementation of **Geoff Crammond's groundbreaking 1986 3D strategy title *The Sentinel*** for the BBC Micro Model B, built directly from **Mark Moxon's fully documented 6502 source code breakdown and disassembly** ([thesentinel.bbcelite.com](https://thesentinel.bbcelite.com/)) and [`CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md`](CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md).

---

## Key Features

- **Dual Graphics & Sound Modes (`F12` Toggle)**:
  - **Authentic 1986 BBC Model B Mode 5 Display (256×248 Scaled 4× to 1024×992)**:
    - **8 Dynamic 4-Colour Palettes**: Automatically selected per landscape by `(enemy_count - 1) & 7`, matching the BBC Micro hardware palette tables in Classic colours with CRT scanlines.
    - **Filled-Polygon Painter's Algorithm**: Real-time back-to-front 3D perspective projection of the 31×31 checkerboard/sloped terrain grid and 3D polar-coordinate objects, complete with stippled dither materialization/absorption effects.
    - **Top HUD Energy Icons & Exposure Scanner Box**: Displays your energy pool using authentic miniature icons (**Golden Robot** = 15, **Robot** = 3, **Boulder** = 2, **Tree** = 1) alongside the top-right **Exposure Static Scanner Box** (clear when hidden, half-density static when your head is spotted, intense full-density static when an enemy locks onto your tile).
    - **1986 BBC Micro SN76489 Sound Chip**: Authentic 4-channel square-wave & LFSR noise synthesis in BBC 86 mode.
  - **Native Hi-Res Vector/Polygon Mode (1024×992) + Modern Ambient Synth Audio**:
    - Crisp high-resolution filled polygons with wireframe edge definition, altitude-graded plateau shading, and Menlo Bold HUD telemetry.
    - **Modern Non-Irritating Sound System**: Automatically engages warm, polyphonic sine/triangle synth chords, soft sub-bass heartbeats, and gentle pentatonic chimes when in `HI-RES` mode (`F12`).
- **DualShock / DualSense & Xbox Controller Support + Adjustable Aiming Sensitivity**:
  - Full USB/Bluetooth gamepad support (`pygame._sdl2.controller`) where movement speed is **smoothly proportional to stick travel** (plus `L2`/`LT` fine-aim damper and `R2`/`RT` fast-pan boost).
  - Adjustable **Aiming Sensitivity** (`25% FINE` to `200% FAST` via `-`/`=` or `[`/`]`), automatic keyboard tap ramp-in, and `SHIFT` fine-aim precision clutch.
  - Custom macOS **Finder & Dock App Icon** (`AppIcon.icns` + runtime window icon) depicting The Sentinel atop its Pedestal.
- **Authentic 40-Bit LFSR & 11-Step Procedural Landscape Generator (`GenerateLandscape`)**:
  - Generates all **10,000 deterministic landscapes (`0000` to `9999`)** from their 16-bit BCD seed:
    1. Seeds `seedNumberLFSR[0..4]` in BCD with bit 16 set.
    2. Flushes 81 initial LFSR bytes.
    3. Computes `tileDataMultiplier` (`14..36`) via `GetNextSeed0To22() + 14`.
    4. Populates the 32×32 corner grid with 1,024 LFSR seed values.
    5. Runs two 4-corner moving-average smoothing passes (`SmoothTileData`).
    6. Scales elevations into `[1..11]` (`ScaleTileData`).
    7. Runs two corner despiking passes (`SmoothTileCorners`) and enforces unit-slope tile geometry (`GetTileShape` `0..15`).
    8. Spawns **The Pedestal** (`6`) and **The Sentinel** (`5`) on the highest peak, up to 7 **Sentries** (`4`) on commanding ridges (for landscapes `>= 0010`), the **Player Robot** (`2`) in a valley, and **Trees** (`0`) across remaining flat tiles.
    9. Computes deterministic 8-digit BCD **Secret Codes** (with Landscape `0000` using its iconic manual code **`06045387`**).
- **3D Ray-Casting Visibility (`FollowGazeVector` & `CheckEnemyGaze`)**:
  - Enforces the strict elevation invariant of *The Sentinel*: to absorb (`A`) an object or create a Tree (`T`), Boulder (`B`), or Robot (`R`), your eye level must be strictly above the target's supporting surface (`player_eye_altitude > target_surface_altitude`) with an unobstructed line of sight.
  - **Consciousness Transfer (`Q`)** works across any unobstructed sightline to a targeted Robot — allowing you to stack Boulders (`+1` altitude unit each), place a Robot atop the stack, and transfer upward to climb toward the Sentinel's peak.
- **Enemy Gaze AI & Meanies**:
  - The Sentinel and Sentries rotate in `±28.125°` (`±20` binary angle) increments, scanning a `±22.5°` gaze sector.
  - **Full Tile Visibility**: If an enemy sees the surface beneath your feet, it locks on and drains 1 energy unit per cycle (sprouting a replacement Tree elsewhere on the map).
  - **Partial Head Visibility**: If an enemy can see your Robot's head but not the tile beneath your feet, it mutates a nearby Tree into a spinning **Meanie** (`3`) to flush you into **Hyperspace** (`H`).
- **Interactive 6502 Algorithm Experiment Lab (`F3`)**:
  - Inspect the live 31×31 elevation/flatness heatmap, 40-bit LFSR state bytes, tile data multiplier, and all 7 polar-coordinate 3D object blueprints (`0: TREE` through `6: PEDESTAL`).

---

## Launching on macOS

1. **From Finder:** Open the [`PYTHON/`](PYTHON/) folder and double-click **`Acornsoft SENTINEL.app`** or **`Launch Acornsoft SENTINEL.command`**.
2. **From Terminal:**
   ```bash
   cd "PYTHON"
   ../.venv/bin/python main.py
   ```

### Command-Line Flags
```bash
../.venv/bin/python main.py --help
  --landscape N     Start with 4-digit landscape number N (0000..9999) selected
  --hires           Launch in Native 1024x992 Hi-Res Vector/Polygon Mode
  --headless-smoke  Run a 10-frame headless verification pass and exit
```

### Running the Verification Test Suite
```bash
./.venv/bin/python PYTHON/test_sentinel.py
```

---

## How to Conquer a Landscape

1. **Survey the Terrain (`S` / `D` / `L` / `,`)**:
   - After viewing the isometric Sky-View Preview (`SPACE` to enter), pan around (`S` left, `D` right, `L` up, `,` down) to locate **The Sentinel** on its high peak and any **Sentries** on intermediate ridges.
   - Flat buildable plateau tiles (`shape == 0`) are rendered in alternating checkerboard colours; sloped hillsides are shaded smoothly.
2. **Gather Energy (`SPACE` then `A`)**:
   - Press **`SPACE`** to bring up the crosshair sights.
   - Aim at a **Tree** (`+1` energy) on a lower or equal-altitude flat tile whose base surface is visible, and press **`A`** to absorb it.
3. **Climb via Boulder Stacks & Robot Transfers (`B`, `R`, `Q`)**:
   - Aim at an empty flat tile at your current altitude (or 1 unit higher if visible) and press **`B`** (`-2` energy) to place a **Boulder**.
   - You can stack multiple Boulders on top of each other as long as the top of the stack remains below your eye level.
   - Place a **Robot** (`R`, `-3` energy) on top of the Boulder stack, aim at the new Robot, and press **`Q`** to transfer your consciousness into it.
   - **Tip**: Once you transfer to the higher Robot, turn around (`U` for instant 180° U-turn), aim back down at your old Robot shell and the Boulders beneath it, and press **`A`** repeatedly to reclaim all their energy!
4. **Absorb The Sentinel & Ascend the Pedestal**:
   - Climb to a vantage point whose eye level is strictly higher than the top of **The Pedestal** beneath The Sentinel.
   - Aim at **The Sentinel** and press **`A`** to absorb it for **`+4` energy**.
   - With the Pedestal now vacant, aim at the Pedestal (or place a Robot on it) and press **`Q`** to transfer onto the Pedestal and conquer the landscape!
   - Your remaining energy skips you forward by `+energy` landscapes in BCD and reveals the new **8-digit Secret Code** (also saved automatically in [`SAVES/sentinel_records.json`](SAVES/sentinel_records.json)).

---

## Project Structure

- [`PYTHON/`](PYTHON/): Native macOS Python (`pygame-ce` / SDL2) implementation
  - [`PYTHON/main.py`](PYTHON/main.py): CLI & application launcher
  - [`PYTHON/test_sentinel.py`](PYTHON/test_sentinel.py): 6-point verification & unit test suite
  - [`PYTHON/sentinel/cpu6502_math.py`](PYTHON/sentinel/cpu6502_math.py): 6502 8/16-bit math, BCD arithmetic, 256-angle trig, and 40-bit `SeedLFSR`
  - [`PYTHON/sentinel/landscape.py`](PYTHON/sentinel/landscape.py): 11-step `GenerateLandscape` pipeline, `GetTileShape`, enemy/tree spawning, and `CheckSecretCode`
  - [`PYTHON/sentinel/objects3d.py`](PYTHON/sentinel/objects3d.py): 3D polar-coordinate blueprints for all 7 object types (`TREE`, `BOULDER`, `ROBOT`, `MEANIE`, `SENTRY`, `SENTINEL`, `PEDESTAL`)
  - [`PYTHON/sentinel/gameplay.py`](PYTHON/sentinel/gameplay.py): Ray-casting (`FollowGazeVector`), elevation rules, energy economy, enemy gaze AI, and Meanies
  - [`PYTHON/sentinel/renderer.py`](PYTHON/sentinel/renderer.py): Dual-mode 1986 BBC Mode 5 & 1024×992 Hi-Res filled-polygon renderer + Experiment Lab
  - [`PYTHON/sentinel/font.py`](PYTHON/sentinel/font.py): Authentic BBC OS 1.20 8×8 bitmap font (`char_advance=6`) + Menlo Bold Hi-Res font
  - [`PYTHON/sentinel/sound.py`](PYTHON/sentinel/sound.py): Procedural BBC SN76489 sound synthesiser
  - [`PYTHON/sentinel/controller.py`](PYTHON/sentinel/controller.py): BBC keyboard & Xbox/PS5 DualSense controller manager
  - [`PYTHON/sentinel/key_strip.py`](PYTHON/sentinel/key_strip.py): Interactive 12-button BBC red function key strip (`F1`–`F12`)
  - [`PYTHON/sentinel/game.py`](PYTHON/sentinel/game.py): Top-level state machine & persistent records manager
- [`SAVES/sentinel_records.json`](SAVES/sentinel_records.json): Persistent unlocked landscape Secret Codes & progression records
- [`USER_GUIDE.md`](USER_GUIDE.md): Beginner-friendly getting-started guide and Landscape `0000` walkthrough
- [`CONTROLS.md`](CONTROLS.md): Complete keyboard, function key strip, and gamepad control reference
- [`CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md`](CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md): Architectural dissection and mapping of original 6502 assembly to Python
- [`PYTHON_TO_RUST_CONVERSION_GUIDE.md`](PYTHON_TO_RUST_CONVERSION_GUIDE.md): Reference guide for porting architecture and logic to Rust

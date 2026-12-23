# Sentinel (macOS Native Edition) — v2.2

A Mac version of **Geoff Crammond's *The Sentinel***, the 1986 Firebird game for the BBC Micro Model B, built in Swift with **AppKit**, **AVFoundation**, **GameController** and **CoreHaptics**. It uses no third-party code and downloads nothing.

You stand on a chequered landscape with a little energy and no weapons. High above you the Sentinel turns slowly, draining anything it sees. Climb above it unseen by building boulders and robots and transferring between them, absorb it, and take its place on its pedestal. Then move on to the next of 10,000 landscapes, using the secret code you have just won.

Play with the BBC Mode 5 picture and its beeps, or switch at any time to a **Hi-Res picture** with softer, modern sounds (`F12`).

The landscapes and their secret codes are made the way the original made them, using Mark Moxon's documented disassembly of the original ([thesentinel.bbcelite.com](https://thesentinel.bbcelite.com/)). The rest of the game is a remake, not a copy of the original's code.

## Gallery

| Title Screen (BBC) | Title Screen (Hi-Res) | Secret Code Entry |
|---|---|---|
| ![BBC title](docs/00_bbc_title.png) | ![Hi-Res title](docs/01_hires_title.png) | ![Secret code](docs/02_secret_code.png) |

| Landscape Preview (BBC) | Landscape Preview (Hi-Res) | Landscape 0000 (BBC) |
|---|---|---|
| ![BBC preview](docs/03_bbc_preview.png) | ![Hi-Res preview](docs/04_hires_preview.png) | ![BBC landscape](docs/05_bbc_landscape.png) |

| Sights Up (Hi-Res) | Experiment Lab (Hi-Res) | Experiment Lab (BBC) |
|---|---|---|
| ![Hi-Res sights](docs/06_hires_sights.png) | ![Hi-Res lab](docs/07_hires_lab.png) | ![BBC lab](docs/08_bbc_lab.png) |

| Landscape Conquered |
|---|
| ![Victory](docs/09_hires_victory.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v2.2** | Remembered display (this code) | `Sentinel-v2.2-macOS-arm64.dmg` / `.zip` |
| **v2.1** | Controller pause and a new icon | `Sentinel-v2.1-macOS-arm64.dmg` / `.zip` |
| **v2.0** | Native Swift app | `Sentinel-v2.0-macOS-arm64.dmg` / `.zip` |
| **v1.0** | The earlier Python and Rust versions, for Mac | `Sentinel-v1.0-Python.zip`, `Sentinel-v1.0-Rust-macOS-arm64.zip` |
| v0.3, v0.4 | Earlier Python and Rust versions, including Windows | see the release pages |

All are on the [Releases](../../releases) page. The app needs a Mac with Apple silicon and macOS 14 or later. It is ad hoc signed, not notarised: the first time, right-click **Sentinel.app** and choose **Open** (or allow it in **System Settings › Privacy & Security**).

## What's New in v2.2

- **The game remembers your display**: it starts in the BBC picture the first time, then in whichever you last chose with `F12`.

The game is unchanged.

## What Was New in v2.1

- **Losing the controller pauses the game**, and a message says when it has reconnected; `P` or `Space` carries on.
- **Low-battery warning** for the controller.
- **A Game menu** with Pause / Resume (`Cmd+P`), Return to Title and Show Records in Finder.
- **New app icon**.
- **User guide in the downloads**: `Sentinel_UserGuide.pdf`, an illustrated A4 guide, is now beside the app in the .dmg and .zip.

## What Was New in v2.0

- **Native Swift app**: one small app with no Python or Rust runtime. It keeps its shape as the window is resized (`F10` or `Ctrl+Cmd+F` for full screen).
- **Proven against v1.0**: the Swift and Rust versions give byte-for-byte identical logs for all 10,000 landscapes, scripted game-logic scenarios, and 7,410 scripted frames covering play, the lab, a controller, the key strip, a win and a game over: every drawing call, the BBC picture, every sound and controller rumble.
- **Records** now live in `~/Library/Application Support/Sentinel/` (**View › Show Records in Finder**), so the app can be kept anywhere.

## Key Features

- **Two pictures and two sound sets (`F12`)**: the BBC Mode 5 screen (256×248, shown 4× with scan lines) with square-wave and noise beeps, or a Hi-Res picture with soft chords.
- **10,000 landscapes** made by the original's 40-bit generator, each with its own 8-digit secret code. Codes you win are remembered; `Tab` on the secret code screen fills in any code.
- **The scanner box** shows when an enemy can see your robot (meanies may follow) or your square (it is draining you).
- **Training mode (`F11`)**: 25 energy instead of 10, a tenth of the drain, slower meanies, and nothing added to your records.
- **Experiment lab (`F3`)**: each landscape's height map, its generator's numbers, and all seven objects on a turntable.
- **Aiming**: seven aiming speeds (`-` / `=`), `Shift` for slow, careful movement, and keys that start slowly when tapped.
- **Timing**: smooth 60 fps or the BBC's own 12.5 Hz (`F5`).
- **Controllers**: Xbox and PlayStation (DualShock 4 / DualSense), with speed proportional to stick travel, trigger fine and fast aim, and rumble.

## Controls

Every key and controller button is listed in [`CONTROLS.md`](CONTROLS.md).

- **Look and aim**: `S` `D` or `←` `→` turn, `L` `,` or `↑` `↓` look up and down (they move the sights when the sights are up) · hold `Shift` for careful movement · `U` U-turn
- **Act**: `Space` sights up / down · `A` absorb · `T` / `B` / `R` create a tree / boulder / robot · `Q` transfer · `H` hyperspace · `P` pause · `Esc` back to the title screen
- **Function keys** (`F1`–`F12`, or click the red strip under the picture): land 0000 · secret code · experiment lab · sound · frame rate · sights · absorb · transfer · hyperspace · full screen · training · BBC / Hi-Res
- **Controllers**: sticks aim · `A`/`Cross` sights · `X`/`Square` absorb · `B`/`Circle` boulder · `Y`/`Triangle` robot · `View`/`Create` tree · `LB`/`L1` transfer · `RB`/`R1` hyperspace · `Menu`/`Options` pause · stick clicks, touchpad, `Share` or the `Xbox`/`PS` button U-turn

## How to Conquer a Landscape

1. Look around (`S` `D` `L` `,`) and find the Sentinel on the highest point, and any sentries.
2. Raise the sights (`Space`) and absorb trees (`A`) on squares you can see.
3. To climb, put a boulder (`B`) on a flat square you can see, a robot (`R`) on top, and transfer into it (`Q`). Turn round (`U`) and absorb the robot and boulder you left behind.
4. Stay out of the enemies' sight: if one can see your square, it drains you a unit at a time. Hyperspace (`H`, 3 energy) if you are trapped.
5. Once you can see the Sentinel's square, absorb it, then transfer onto its empty pedestal. The next landscape is this one's number plus the energy you have left, and its code is shown and remembered.

## User Guide

The illustrated user guide, `Sentinel_UserGuide.pdf`, is packed beside the app in the release downloads.

It is built from `docs/guide/Sentinel_UserGuide.md` by `python3 docs/guide/build_guide.py` (it needs `wordcraft-cli`, and Swift to check the page layout). Edit the Markdown, not the PDF: the PDF is not kept in the repository, and `./package_release.sh` rebuilds it.

## Building & Testing

```bash
./run_tests.sh          # the proof tests (about 30 seconds)
./bundle_app.sh         # ~/Developer/Builds/Sentinel/Sentinel.app
./package_release.sh 2.2
```

Everything builds outside iCloud Drive, in `~/Developer/Builds/Sentinel` (`SENTINEL_BUILD_DIR` to change it). `Sentinel.app/Contents/MacOS/SentinelApp --snapshot <dir>` renders the gallery pictures.

## Project Structure

- [`Sources/SentinelCore/`](Sources/SentinelCore/): the game, with no Mac frameworks
  - `Landscape.swift`, `Math6502.swift`: the landscape generator, the 40-bit seed generator and secret codes
  - `Gameplay.swift`: sight lines, absorbing, creating, transferring, hyperspace, the enemies and meanies
  - `Objects3D.swift`, `Renderer.swift`, `PixelBuffer.swift`, `Font.swift`: the BBC and Hi-Res pictures and the lab
  - `Sound.swift`: both sound sets, synthesised at start-up
  - `Controller.swift`, `KeyStrip.swift`, `Game.swift`: input, the function-key strip, the screens and records
  - `Trace.swift`: the proof log
- [`Sources/SentinelApp/`](Sources/SentinelApp/): the Mac app (window, Core Graphics drawing, sound, controllers, snapshots)
- [`Sources/SentinelTrace/`](Sources/SentinelTrace/): `sentinel-trace`, which prints the proof log
- [`Tests/`](Tests/): the proof tests and their scripts, with the v1.0 Rust results pinned
- [`docs/`](docs/): the gallery; [`docs/guide/`](docs/guide/): the guide's source (see User Guide).

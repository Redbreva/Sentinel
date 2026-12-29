# Sentinel (for macOS and the web) — v2.5

A new version of **Geoff Crammond's *The Sentinel***, the 1986 Firebird game for the BBC Micro Model B, written in Swift. There are two versions, made from the same source:

- **macOS:** a native Mac app, ready to [download](https://github.com/Redbreva/Sentinel/releases/latest). It is built with **AppKit**, **Metal**, **AVFoundation**, **GameController** and **CoreHaptics**, uses no third-party code and downloads nothing.
- **Web:** the same game in a browser, on a Mac, Windows or Linux computer. You build it yourself: see [Web/README.md](Web/README.md).

You stand on a chequered landscape with a little energy and no weapons. High above you the Sentinel turns slowly, draining anything it sees. Climb above it unseen by building boulders and robots and transferring between them, absorb it, and take its place on its tower. Then move on to the next of 10,000 landscapes, using the secret code you have just won.

Play with the BBC Mode 5 picture and its beeps, or switch at any time to a **Hi-Res picture**: live 3D with sunlight, shadows and a different sky for each kind of landscape, and softer, modern sounds (`F12`).

The landscapes and their secret codes are made the way the original made them, using Mark Moxon's documented disassembly of the original ([thesentinel.bbcelite.com](https://thesentinel.bbcelite.com/)). The rest of the game is a remake, not a copy of the original's code.

## Gallery

| Title Screen (BBC) | Title Screen (Hi-Res) | Secret Code Entry (Hi-Res) |
|---|---|---|
| ![BBC title](docs/00_bbc_title.png) | ![Hi-Res title](docs/01_hires_title.png) | ![Secret code](docs/02_secret_code.png) |

| Landscape Preview (BBC) | Landscape Preview (Hi-Res) |
|---|---|
| ![BBC preview](docs/03_bbc_preview.png) | ![Hi-Res preview](docs/04_hires_preview.png) |

| Landscape 0000 (BBC) | The Same View (Hi-Res) |
|---|---|
| ![BBC landscape](docs/05_bbc_landscape.png) | ![Hi-Res landscape](docs/06_hires_sights.png) |

| Landscape 6500 (BBC) | The Same View (Hi-Res) |
|---|---|
| ![BBC landscape 6500](docs/10_bbc_vista.png) | ![Hi-Res landscape 6500](docs/11_hires_vista.png) |

| Experiment Lab: the Robot | Experiment Lab: the Sentinel |
|---|---|
| ![Lab, robot](docs/07_hires_lab.png) | ![Lab, Sentinel](docs/08_bbc_lab.png) |

| Landscape Conquered | Absorbed | Controls (`F6` on the title screen) |
|---|---|---|
| ![Victory](docs/09_hires_victory.png) | ![Game over](docs/12_hires_game_over.png) | ![Controls page](docs/13_controls.png) |

## Downloads

| Release | What | Files |
|---|---|---|
| **v2.5** | Steadier sights, a quicker stick and a rumble when scanned (this code) | `Sentinel-v2.5-macOS-arm64.dmg` / `.zip` |
| **v2.4** | New title page | `Sentinel-v2.4-macOS-arm64.dmg` / `.zip` |
| **v2.3** | Hi-Res in live 3D, and the BBC's own landscapes and rules | `Sentinel-v2.3-macOS-arm64.dmg` / `.zip` |
| **v2.2** | Remembered display | `Sentinel-v2.2-macOS-arm64.dmg` / `.zip` |
| **v2.1** | Controller pause and a new icon | `Sentinel-v2.1-macOS-arm64.dmg` / `.zip` |
| **v2.0** | Native Swift app | `Sentinel-v2.0-macOS-arm64.dmg` / `.zip` |
| **v1.0** | The earlier Python and Rust versions, for Mac | `Sentinel-v1.0-Python.zip`, `Sentinel-v1.0-Rust-macOS-arm64.zip` |
| v0.3, v0.4 | Earlier Python and Rust versions, including Windows | see the release pages |

All are on the [Releases](../../releases) page. The app needs a Mac with Apple silicon and macOS 14 or later. It is ad hoc signed, not notarised: the first time, right-click **Sentinel.app** and choose **Open** (or allow it in **System Settings › Privacy & Security**).

## What's New in v2.5

- **The sights stay up** when you transfer or go through hyperspace, until you lower them. Each landscape still starts with them down.
- **Quicker turning on a controller**: with the stick right over you turn all the way round in 4 seconds instead of nearly 11, or in about 5 instead of 17 with the sights up. Small pushes are nearly as fine as before, and the keys are unchanged.
- **A rumble while an enemy is scanning you**: gentle when it first sees you, then harder until the draining starts.
- **The scanner clears at once** when you escape to another robot.

## What Was New in v2.4

- **A new title page**, like the other games in the series: the Sentinel on its tower, the landscape you are about to play with its secret code, and your records.
- **Controls and briefing pages**: `F6` and `F7` on the title page. In a landscape they still work the sights and absorb.

## What Was New in v2.3

- **A new Hi-Res display in live 3D**: new figures made in Blender for everything on the landscape, on ground lit by a low sun, with shadows, haze and cloud. The robots are in the manner of a certain paranoid android.
- **Eight kinds of landscape**, one for each number of enemies as on the BBC: Dawn green, Red desert, Blue morning, Ember night, Winter dusk, Violet evening, Storm and Inferno. Their tiles follow the BBC's own colour pairs.
- **The right picture shape**: the view is the original's wide letterbox, showing the same 28 degrees across, in the same window as the other games in this series.
- **The BBC's own landscapes and secret codes**. Codes from earlier versions of this app no longer work, except 0000's.
- **The BBC's own heights and enemies**: boulders, towers and eye level are the original's, and so are the enemies' tactics and timing. They wait for your first move.
- **New app icon**.

## What Was New in v2.2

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

- **Two pictures and two sound sets (`F12`)**: the BBC Mode 5 screen (160×200 in the original's colours, with scan lines) with square-wave and noise beeps, or a live 3D Hi-Res picture with soft chords.
- **10,000 landscapes** made by the original's generator, each with its own 8-digit secret code. Codes you win are remembered; `Tab` on the secret code screen fills in any code.
- **The scanner box** shows when an enemy can see your robot (meanies may follow) or your square (it is about to drain you, or is doing so). A controller rumbles with it, harder as the draining gets nearer.
- **Training mode (`F11`)**: 25 energy instead of 10, a tenth of the drain, slower meanies, and nothing added to your records.
- **Experiment lab (`F3`)**: each landscape's height map, its generator's numbers, and all seven objects on a turntable.
- **Aiming**: seven aiming speeds (`-` / `=`), `Shift` for slow, careful movement, and keys that start slowly when tapped.
- **Timing**: smooth 60 fps or the BBC's own 12.5 Hz (`F5`).
- **Controllers**: Xbox and PlayStation (DualShock 4 / DualSense), with fine aim for a small push of the stick and a quick turn for a full one, trigger fine and fast aim, and rumble.

## Controls

Every key and controller button is listed in [`CONTROLS.md`](CONTROLS.md).

- **Look and aim**: `S` `D` or `←` `→` turn, `L` `,` or `↑` `↓` look up and down (they move the sights when the sights are up) · hold `Shift` for careful movement · `U` U-turn
- **Act**: `Space` sights up / down · `A` absorb · `T` / `B` / `R` create a tree / boulder / robot · `Q` transfer · `H` hyperspace · `P` pause · `Esc` back to the title screen
- **Function keys** (`F1`–`F12`, or click the red strip under the picture): land 0000 · secret code · experiment lab · sound · frame rate · sights · absorb · transfer · hyperspace · full screen · training · BBC / Hi-Res
- **On the title screen**: `F6` opens the controls and `F7` a briefing
- **Controllers**: sticks aim · `A`/`Cross` sights · `X`/`Square` absorb · `B`/`Circle` boulder · `Y`/`Triangle` robot · `View`/`Create` tree · `LB`/`L1` transfer · `RB`/`R1` hyperspace · `Menu`/`Options` pause · stick clicks, touchpad, `Share` or the `Xbox`/`PS` button U-turn

## How to Conquer a Landscape

1. Look around (`S` `D` `L` `,`) and find the Sentinel on the highest point, and any sentries.
2. Raise the sights (`Space`) and absorb trees (`A`) on squares you can see.
3. To climb, put a boulder (`B`) on a flat square you can see, a robot (`R`) on top, and transfer into it (`Q`). Turn round (`U`) and absorb the robot and boulder you left behind.
4. Stay out of the enemies' sight: if one can see your square, it drains you a unit at a time. Hyperspace (`H`, 3 energy) if you are trapped.
5. Once you can see the Sentinel's square, absorb it, put a robot on its empty tower, and transfer into it. The next landscape is this one's number plus the energy you have left, and its code is shown and remembered.

## User Guide

The illustrated user guide, `Sentinel_UserGuide.pdf`, is packed beside the app in the release downloads.

It is built from `docs/guide/Sentinel_UserGuide.md` by `python3 docs/guide/build_guide.py` (it needs `wordcraft-cli`, and Swift to check the page layout). Edit the Markdown, not the PDF: the PDF is not kept in the repository, and `./package_release.sh` rebuilds it.

## Building & Testing

```bash
./run_tests.sh          # the tests (about 30 seconds)
./bundle_app.sh         # ~/Developer/Builds/Sentinel/Sentinel.app
./package_release.sh 2.5
```

Everything builds outside iCloud Drive, in `~/Developer/Builds/Sentinel` (`SENTINEL_BUILD_DIR` to change it). `Sentinel.app/Contents/MacOS/SentinelApp --snapshot <dir>` renders the gallery pictures.

## Project Structure

- [`Sources/SentinelCore/`](Sources/SentinelCore/): the game, with no Mac frameworks
  - `Landscape.swift`, `Math6502.swift`: the landscape generator, the seed generator and secret codes
  - `Gameplay.swift`: sight lines, absorbing, creating, transferring, hyperspace, the enemies and meanies
  - `Objects3D.swift`, `Renderer.swift`, `PixelBuffer.swift`, `Font.swift`: the BBC picture, the lettering and the lab
  - `Scene3D.swift`: what a Hi-Res view shows, and the eight colour schemes
  - `Sound.swift`: both sound sets, synthesised at start-up
  - `Controller.swift`, `KeyStrip.swift`, `Game.swift`: input, the function-key strip, the screens and records
  - `Trace.swift`: the proof log
- [`Sources/SentinelApp/`](Sources/SentinelApp/): the Mac app (window, Core Graphics drawing, sound, controllers, snapshots)
  - `SceneRenderer.swift`, `SceneShaders.swift`: the Hi-Res 3D display, in Metal
  - `Resources/Figures.mesh`: the figures, exported from Blender
- [`Blender/`](Blender/): the figures' Blender file and the scripts that make, light and export them (see its [README](Blender/README.md))
- [`Web/`](Web/): the web version (see its [README](Web/README.md))
- [`Sources/SentinelTrace/`](Sources/SentinelTrace/): `sentinel-trace`, which prints the proof log
- [`Tests/`](Tests/): the tests: play checked against the original's rules, twelve landscapes played and won, and scripted games whose logs are pinned
- [`docs/`](docs/): the gallery; [`docs/guide/`](docs/guide/): the guide's source (see User Guide).

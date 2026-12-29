---
title: Sentinel
subtitle: macOS Native Edition — Version 2.4
cover: ../11_hires_vista.png
cover_alt: The Sentinel on its tower on landscape 6500, in Hi-Res
palette: 006A80 0091AD DDF3F7
---

A native macOS recreation of Geoff Crammond’s 1986 BBC Micro classic **The Sentinel** (Firebird), built in Swift with AppKit, AVFoundation, GameController, and CoreHaptics — zero external dependencies, and nothing is downloaded.

You stand on a chequered landscape with a little energy and no weapons, while high on the tallest peak the Sentinel slowly turns, draining anything it sees. Climb above it unseen, absorb it, and take its place — then jump ahead across **10,000 landscapes**. Switch at any time (**F12**) between the modern **Hi-Res** picture, in live 3D with sunlight and shadows, and softer sounds, or the authentic **1986 BBC Model B Mode 5** view and beeps.

# Background

## The Original Game

*The Sentinel* was written by **Geoff Crammond** and published by **Firebird** in 1986, first for the BBC Micro and then across almost every home computer of its day. Its 10,000 landscapes are not stored anywhere — each is grown deterministically from its number by the same compact generator. Crammond went on to create *Stunt Car Racer* and the *Grand Prix* series.

## This Edition

This remake reproduces the BBC version’s landscapes, secret codes, heights, wide picture and enemy tactics, as documented in Mark Moxon’s disassembly (`thesentinel.bbcelite.com`). Alongside the faithful BBC Micro **12.5 fps** experience, it adds a **Hi-Res 3D display** with softer modern sounds, **60 fps** mode, a **Training mode** (**F11**), adjustable aiming speed, DualSense / Xbox controller support with rumble, and an interactive **Experiment Lab** (**F3**).

\pagebreak

# Gallery

| ![The title screen, BBC picture](../00_bbc_title.png) | ![The title screen in Hi-Res](../01_hires_title.png) | ![Entering a secret code](../02_secret_code.png) |
|---|---|---|
| ![The preview, BBC picture](../03_bbc_preview.png) | ![The preview in Hi-Res](../04_hires_preview.png) | ![The experiment lab](../07_hires_lab.png) |
| ![Landscape 0000, BBC picture](../05_bbc_landscape.png) | ![The same view in Hi-Res](../06_hires_sights.png) | ![A landscape conquered](../09_hires_victory.png) |

\pagebreak

# Playing Sentinel

## Title Screen, Secret Codes & Preview

The title screen shows the Sentinel on its tower, your upcoming landscape and its secret code, and your best record. **F6** lists the controls and **F7** is a short briefing. Press **Space** or **Return** to start, or **C** (**F2**) to choose another landscape (type its 4-digit number and 8-digit code, or press **Tab** to autofill the code). Before entering a landscape, an overhead **Preview** shows the terrain and sentry count — study it carefully, then press **Space** or **Return**. The colours tell you how many enemies there are: each number from one to eight has its own, and in Hi-Res its own sky.

## Looking Around & Energy

Hold **S** / **D** (or **←** / **→**) to turn and **L** / **,** (or **↑** / **↓**) to look up or down. Hold **Shift** for fine movement, or press **U** for a U-turn. Press **Space** to raise the **sights**; pushing the cross to the screen edge turns the view. They stay up, even when you transfer, until you press **Space** again or the landscape ends.

Everything on the landscape is made of energy (you begin with **10**):

| Object | Energy |
|---|---|
| Tree | 1 |
| Boulder | 2 |
| Robot | 3 |
| Sentry or the Sentinel | 4 |
| Meanie | 1 |

## Absorbing, Creating & Moving

- **Absorb (A):** Place the sights on an object whose base square you can see (you must be higher than its base, with nothing blocking your view) and press **A** to take its energy.
- **Create (T / B / R):** Aim at an empty, flat, visible square and press **T** (tree, 1), **B** (boulder, 2), or **R** (robot, 3). Boulders stack, and robots or trees can stand on top.
- **Transfer (Q):** You cannot walk — create a new robot on a visible square, aim at it, and press **Q** to transfer in. Press **U** to turn round and absorb your old robot to reclaim its energy.

## Enemies, Hyperspace & Victory

- **Sentinel & Sentries:** They turn slowly on high points. If one sees the square you stand on, it drains your energy unit by unit (reappearing elsewhere as trees) until you are absorbed. If it sees only your robot’s head, it eventually turns a nearby tree into a **Meanie**, which forces you to hyperspace if it spots you while you have 3+ energy.
- **Hyperspace (H):** Costs **3 energy** and teleports you to a random empty, flat square no higher than your current perch.
- **Conquering a Landscape:** Climb until you can see the Sentinel’s square, **absorb** it, then put a robot on its empty tower and **transfer** into it. Your remaining energy determines how far ahead you jump (up to 99 landscapes).
- **Pause:** Press **P** (and **P** or **Space** to resume), or **Esc** to return to the title screen.

## The Experiment Lab & Training Mode

- **Experiment Lab (F3):** Inspect how the current landscape was generated — height map with flat squares in green, generator seeds, and all seven 3D objects turning (**1**–**7** choose object, **N** / **P** change landscape, **Esc** / **F3** close).
- **Training Mode (F11):** Start with **25 energy**, 10× slower enemy drain, and slower meanies (training victories do not count toward saved records).

## Quick Tips

- Survey the whole landscape before moving and note which way every sentry rotates.
- Gain height with every transfer: boulder, robot on top, transfer, then absorb what you left behind.
- Grab every reachable tree — leftover energy skips more landscapes.
- If drained with no quick cover, hyperspace while you still have 3 energy.

# The Screen & Function Keys

Along the top sit your energy icons (gold robot = 15, robot = 3, boulder = 2, tree = 1), landscape number, energy, altitude, and the **scanner box** (empty = **SAFE**, half static = **EXPOSED**, full static = **DRAIN!**). Underneath is the **12-key red function-key strip**; click any button or press its key.

## Function Keys

| Key | Button | Does |
|---|---|---|
| F1 | LAND 0000 | Start landscape 0000 |
| F2 | SECRET CODE | Choose a landscape by its code |
| F3 | EXP LAB | Open or close the experiment lab |
| F4 | SOUND | Sound on / off |
| F5 | FRAME RATE | 60 fps or BBC’s 12.5 fps |
| F6 | SIGHTS | Raise or lower sights (title screen: CONTROLS page) |
| F7 | ABSORB (A) | Absorb targeted object (title screen: BRIEFING page) |
| F8 | TRANSFER (Q) | Transfer into targeted robot |
| F9 | HYPERSP (H) | Hyperspace (costs 3 energy) |
| F10 | FULLSCREEN | Toggle full screen |
| F11 | TRAINING | Toggle training mode |
| F12 | RENDERER | Switch BBC / Hi-Res display and sounds |

# Controls & Game Controllers

## Keyboard

| Action | Keys |
|---|---|
| Turn / move sights | **S** / **D**, or **←** / **→** |
| Look up / down / move sights | **L** / **,**, or **↑** / **↓** |
| Slow, careful movement | Hold **Shift** |
| Sights up / down | **Space** |
| U-turn | **U** |
| Absorb | **A** |
| Create tree / boulder / robot | **T** / **B** / **R** |
| Transfer | **Q** |
| Hyperspace | **H** |
| Pause | **P** |
| Aiming speed down / up | **-** / **=** (or **[** / **]**) |
| Back to title screen | **Escape** |

Aiming speed adjusts across seven steps (**25%–200%**) and is remembered between launches.

## Xbox and PlayStation Controllers

Connect by USB or Bluetooth before or during play; the controller name appears on the title screen. If a controller disconnects mid-game, the game pauses; press **P** or **Space** to carry on with the keyboard, or reconnect the controller first.

| Control | Does |
|---|---|
| Left / Right stick | Turn & look, or move sights (right stick is slightly slower) |
| D-pad | Small, slow moves |
| LT / L2 · RT / R2 (hold) | Slower / faster aiming |
| A / Cross | Sights up / down; start, enter, continue |
| X / Square | Absorb |
| B / Circle | Create a boulder |
| Y / Triangle | Create a robot |
| View / Create | Create a tree |
| LB / L1 | Transfer |
| RB / R1 | Hyperspace |
| Menu / Options | Pause |
| Stick click / Touchpad / Share | U-turn |

The further you push a stick, the faster you turn. Supported controllers rumble while an enemy is scanning you, gently at first and harder as the draining gets nearer, and once more when you are absorbed.

# Display, Audio & Saves

- **BBC vs. Hi-Res (F12):** Switch between the authentic 160 × 200 BBC Mode 5 picture with scanlines and beeps, and the full-resolution Hi-Res 3D display with softer sounds. The first time you play, the game starts in the BBC picture; after that it starts in whichever you used last.
- **Frame Rate (F5):** Toggle smooth **60 fps** or the BBC Micro’s authentic **12.5 fps**.
- **Window & Full Screen:** Aspect-locked resizing; press **F10**, **⌃⌘F**, or the green window button for full screen.
- **Saved Records:** Highest landscape reached, total conquered, discovered secret codes, and aiming speed are saved in your Library (**View › Show Records in Finder**).

# Credits

- **Original game:** *The Sentinel* (1986) by **Geoff Crammond**, published by **Firebird**.
- **Reference / Disassembly:** Mark Moxon’s documented disassembly (`thesentinel.bbcelite.com`).
- **macOS Edition:** Native Swift, AppKit, AVFoundation, GameController, and CoreHaptics build with zero external dependencies.

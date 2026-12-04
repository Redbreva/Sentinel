---
title: Sentinel
subtitle: "macOS Native Edition, version 2.0: User Guide"
---

A Mac version of Geoff Crammond's **The Sentinel**, the 1986 Firebird game for the BBC Micro Model B.

It is built in Swift with Apple's own AppKit, AVFoundation and GameController. No third-party code was used, and nothing is downloaded.

You stand on a strange, chequered landscape with a little energy and no weapons. High on the tallest point stands the Sentinel, slowly turning, and anything it sees, it drains. The idea is to climb above it without being seen, absorb it, and take its place. Then you move on to the next landscape. There are 10,000 of them.

If you want a healthy dose of nostalgia, you can play with the BBC Model B Mode 5 picture and its beeps. However if your taste is for something a little more contemporary, you can switch at any time to a Hi-Res picture with softer, modern sounds.

NOTE: This is a remake built from the original's documented design, not a copy of its code. The landscapes and their secret codes are made the way the original made them, but the way the game plays is this edition's own.

\blank

# Background

## The Original Game

The Sentinel was written by Geoff Crammond and published by Firebird in 1986, first for the BBC Micro and then for most of the home computers of the day. Its 10,000 landscapes are not stored anywhere: each is grown from its number by the same small generator.

Geoff Crammond went on to write Stunt Car Racer and the Grand Prix series.

## This Edition

This version was first written in Python, using Mark Moxon's excellent documented disassembly of the original (thesentinel.bbcelite.com) to reproduce the landscape generator and the secret codes, then converted to Rust. Those versions are on the GitHub page as release 1.0.

Version 2.0 is a native Mac app in Swift. It was checked against the 1.0 Rust version by running both from the same scripts and comparing logs of every landscape, the game's moves, every drawing call, the BBC picture and every sound: they are identical.

Some features were added that were not in the original: the Hi-Res picture and sounds, a training mode, adjustable aiming, controller support and the experiment lab.

\pagebreak

# Gallery

| ![The title screen, BBC picture](../00_bbc_title.png) | ![The title screen in Hi-Res](../01_hires_title.png) | ![Entering a secret code](../02_secret_code.png) |
|---|---|---|
| ![The preview, BBC picture](../03_bbc_preview.png) | ![The preview in Hi-Res](../04_hires_preview.png) | ![Landscape 0000, BBC picture](../05_bbc_landscape.png) |
| ![Sights up, in Hi-Res](../06_hires_sights.png) | ![The experiment lab](../07_hires_lab.png) | ![A landscape conquered](../09_hires_victory.png) |

# Getting Started

## Installing

1. Download **Sentinel-v2.0-macOS-arm64.dmg** (or the .zip) from the GitHub Releases page. The app needs a Mac with Apple silicon and macOS 14 or later.
2. Open the .dmg and drag **Sentinel** onto Applications.
3. The app is signed but not notarised by Apple. The first time, right-click **Sentinel** and choose **Open**, then confirm. If macOS still refuses, open **System Settings › Privacy & Security** and click **Open Anyway**.

## Your Records

The app remembers the highest landscape you have reached, how many you have conquered, the secret code of every landscape you have reached, and your aiming speed. They are kept in your Library (**View › Show Records in Finder**). Landscapes played in training mode are not added to your records.

## The Title Screen

The title screen shows the Sentinel turning on its pedestal, the landscape you are about to play and its secret code, and your best so far. Press **Space** or **Return** to start, or **C** (or **F2**) to choose another landscape. **Escape** quits.

## Choosing a Landscape

Every landscape except 0000 needs its eight-digit secret code, which you are given when you conquer the landscape before it. On the secret code screen, type the four-digit landscape number and then its code, and press **Return**. If you have already reached that landscape, the app fills in its code for you. **Up** and **Down** move between the two boxes, **Backspace** rubs out, and **Escape** goes back.

**Tab** fills in the right code for whatever landscape you have typed, so you can try any of the 10,000 straight away if you prefer.

## The Preview

Before each landscape you see it from above, with how many sentries guard it alongside the Sentinel. Have a good look: it is the only time you see the whole of it. Press **Space** or **Return** to go in.

\pagebreak

# Playing

## The Screen

Along the top are your energy, shown as icons, then the landscape number, your energy and your altitude, and on the right the scanner box.

The icons add up to your energy: a gold robot is 15, a robot 3, a boulder 2 and a tree 1.

The scanner box shows whether you are being watched. It is empty when you are safe, half full of static when an enemy can see your robot but not the square it stands on, and full of static when an enemy can see your square and is draining you. The Hi-Res picture also labels it SAFE, EXPOSED or DRAIN!.

Under the picture is a strip of twelve red function keys. Each shows what it does and its current setting, and clicking it does the same as pressing its key.

## Looking Around

Hold **S** or **D** (or **←** **→**) to turn left or right, and **L** or **,** (or **↑** **↓**) to look up or down. Hold **Shift** for slow, careful movement. **U** turns you round in one go.

Press **Space** to raise the sights, a small cross in the middle of the screen. With the sights up, the same keys move the cross instead; push it to the edge of the screen and the view turns with it. Press **Space** again to lower them.

## Energy

Everything on the landscape is made of energy:

| Object | Energy |
|---|---|
| Tree | 1 |
| Boulder | 2 |
| Robot | 3 |
| Sentry or the Sentinel | 4 |
| Meanie | 1 |

You start each landscape with 10. Trees are free energy lying around: take them whenever you can.

## Absorbing

Put the sights on an object and press **A** to take its energy. You can only absorb something if you can see the square it stands on: you need to be higher than its base and nothing may be in the way. If you can't, the message bar tells you why.

## Creating

Put the sights on an empty, flat square that you can see and press **T** for a tree (1 energy), **B** for a boulder (2) or **R** for a robot (3). Boulders stack, and a robot or a tree can stand on top of a boulder.

## Moving

You can't walk. Instead you make a new robot somewhere you can see, put the sights on it, and press **Q** to transfer into it. Your old robot stays behind, so turn round (**U**) and absorb it to get its energy back.

To climb, build a boulder (or several), put a robot on top, and transfer into it. From higher up you can see more squares, and more trees to absorb.

## The Enemies

The Sentinel stands on a pedestal at the highest point. On harder landscapes sentries stand on other high points. They turn slowly, a step at a time.

If one of them faces you and can see the square you stand on, it drains your energy one unit at a time, and each unit it takes reappears as a tree somewhere else on the landscape. When your energy runs out, you are absorbed and the game is over.

If an enemy can see your robot but not your square, it can't drain you directly. Instead, after a while it turns a nearby tree into a **Meanie**. A meanie turns to look for you, and if it faces you while you have 3 or more energy, it forces you to hyperspace. It turns back into a tree when you hyperspace.

## Hyperspace

Press **H** to jump to a random empty, flat square, normally no higher than where you are now. It costs 3 energy, the price of the new robot. It gets you out of a tight spot, but you may land somewhere worse. You can't hyperspace with less than 3.

## Conquering a Landscape

Climb until you can see the square the Sentinel stands on, then absorb it. Its pedestal is now empty: put the sights on the pedestal and press **Q** to transfer onto it. The landscape is yours.

The energy you have left decides how far you jump: the next landscape is this one's number plus your remaining energy (up to 99). The victory screen shows its number and secret code, and the app remembers them. Press **Space** or **Return** to go on.

## Pause

Press **P** to pause and **P** or **Space** to carry on. **Escape** leaves the landscape and goes back to the title screen.

\pagebreak

# Controls

## The Keyboard

| Action | Keys |
|---|---|
| Turn, or move the sights | **S** / **D**, or **←** / **→** |
| Look up / down, or move the sights | **L** / **,**, or **↑** / **↓** |
| Slow, careful movement | hold **Shift** |
| Sights up / down | **Space** |
| U-turn | **U** |
| Absorb | **A** |
| Create a tree / boulder / robot | **T** / **B** / **R** |
| Transfer | **Q** |
| Hyperspace | **H** |
| Pause | **P** |
| Aiming speed down / up | **-** / **=** (or **[** / **]**) |
| Back to the title screen | **Escape** |

Aiming speed goes from 25% to 200% in seven steps, and the app remembers it. A short tap on a turning key starts slowly, for small adjustments, and speeds up if you hold it.

## The Function Keys

Press the key or click its button on the strip under the picture.

| Key | Button | Does |
|---|---|---|
| **F1** | LAND 0000 | Start landscape 0000 |
| **F2** | SECRET CODE | Choose a landscape by its code |
| **F3** | EXP LAB | Open or close the experiment lab |
| **F4** | SOUND | Sound on or off |
| **F5** | FRAME RATE | 60 frames a second, or the BBC's 12.5 |
| **F6** | SIGHTS | Sights up or down |
| **F7** | ABSORB (A) | Absorb |
| **F8** | TRANSFER(Q) | Transfer |
| **F9** | HYPERSP (H) | Hyperspace |
| **F10** | FULLSCREEN | Full screen on or off |
| **F11** | TRAINING | Training mode on or off |
| **F12** | RENDERER | BBC or Hi-Res picture and sounds |

## Xbox and PlayStation Controllers

Connect the controller by USB or Bluetooth before or while the game is running. Its name appears on the title screen.

| Control | Does |
|---|---|
| Left stick | Turn and look, or move the sights; how far you push sets the speed |
| Right stick | The same, a little slower |
| D-pad | Small, slow moves |
| **LT** / **L2** (hold) | Slower aiming |
| **RT** / **R2** (hold) | Faster aiming |
| **A** / **Cross** | Sights up / down; start, go in, carry on |
| **X** / **Square** | Absorb |
| **B** / **Circle** | Create a boulder |
| **Y** / **Triangle** | Create a robot |
| **View** / **Create** | Create a tree |
| **LB** / **L1** | Transfer |
| **RB** / **R1** | Hyperspace |
| **Menu** / **Options** | Pause |
| Either stick click, the touchpad, **Share**, or the **Xbox** / **PS** button | U-turn |

If the controller can rumble, it does when you are absorbed.

## The Window

The window keeps its shape when you resize it. **F10**, the green button or **⌃⌘F** gives full screen. **⌘Q** quits.

\pagebreak

# Extras

## Training Mode

Press **F11** to practise. You start with 25 energy instead of 10, enemies drain you at a tenth of the normal speed, and meanies are slower. A landscape conquered in training does not count towards your records.

## BBC or Hi-Res

**F12** switches between the BBC picture (256 by 248 pixels, four times larger, with scan lines) and its beeps, and a Hi-Res picture drawn at the window's full size, with softer sounds. The game is the same in both.

## Frame Rate

**F5** switches between smooth 60 frames a second and the BBC's own 12.5, which looks and feels much more like 1986.

## The Experiment Lab

**F3** opens a lab that shows how the current landscape was made: a map of its heights, with the flat squares in green, the numbers its generator started from, and each of the seven objects turning on a stand. Press **1** to **7** to choose the object, **N** and **P** for the next and previous landscape, and **Escape** or **F3** to go back.

# Tips

- Look around before you do anything, and find the Sentinel and any sentries.
- Watch which way the Sentinel turns, so you know when it will face you.
- Every move should gain height: boulder, robot on top, transfer, then absorb what you left behind.
- Take every tree you can reach. Energy is height, and energy left at the end takes you further.
- Trees and hills block an enemy's view. Standing behind one is often the safest place.
- If you are being drained and can't get out of sight quickly, hyperspace while you still have 3 energy.

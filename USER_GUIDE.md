# THE SENTINEL — Official Player's Guide (Mac Hi-Res & BBC Edition)

*Adapted from the original 1986 Acornsoft / Firebird Instruction Manual by Geoff Crammond, illustrated with screenshots from the enhanced macOS Hi-Res 3D Edition.*

---

## THE SENTINEL

In a strange universe of 10,000 worlds, where the only force is pure energy, a lone Synthoid (Robot) does battle against the **Sentinel** and her agents, the **Sentries**.

You control the Synthoid in his attempt to dethrone the **Sentinel** as ruler of each of the 10,000 worlds.

![LANDSCAPE — Sky-View Overview of Landscape 0000](docs/images/01_sky_view_landscape.png)
*LANDSCAPE — Sky-View Overview of Landscape 0000*

As you move about the individual landscapes, avoiding the withering stare of the **Sentinel** and the **Sentries**, you must gain a position from where you can destroy the **Sentinel**; her energy becomes yours and the landscape is complete.

Drawing on your remaining energy, you must now Hyperspace to a new world where a fresh challenge awaits — only 9,999 worlds to go and victory will be yours.

---

## GETTING STARTED

To launch **The Sentinel** on macOS, either double-click **`Acornsoft SENTINEL.app`** inside the `PYTHON/` folder or run:

```bash
./.venv/bin/python PYTHON/main.py
```

Press **`F12`** (or click the red **`F12 RENDERER`** key on the bottom function strip) at any time to switch between classic **BBC Micro 1986 Mode 5** and the enhanced **Mac Hi-Res 3D Mode** (with multi-panel shaded 3D models and polyphonic synth audio).

Upon launching, the **Title / Landscape Selection Screen** is displayed, featuring the rotating **Sentinel** atop her **Pedestal**. Pressing **`SPACE`** or **`RETURN`** (or **`Cross / A`** on a controller) accesses the **Sky-View Landscape Preview**, and pressing **`SPACE`** or **`RETURN`** again transports you directly into the landscape, as shown below:

| SELECTION SCREEN | LANDSCAPE |
| :---: | :---: |
| ![SELECTION SCREEN](docs/images/02_selection_screen.png) | ![LANDSCAPE](docs/images/03_landscape_first_person.png) |

Each landscape, except the first (`0000`, whose secret code `06045387` is pre-filled), is reached via an 8-digit **Secret Code**. We will deal with how the codes work later in the manual. For now, just press the **`RETURN`** or **`SPACE`** key and a bird's-eye representation of the first landscape (`LANDSCAPE 0000`) will appear before you. This representation gives you your first information about the landscape that awaits. You will be able to get an idea of the terrain involved in the landscape — hills, valleys, plains, chasms, and so on. It will also show you how many **Sentinels** and **Sentries** there are. Have a good look, as this is your aerial reconnaissance before descending to ground level.

The screen will prompt you to press **`SPACE`** or **`RETURN`** to enter the landscape.

You are now in the landscape.

---

## SIGHTS & VIEWPOINT CONTROLS

Pressing the **`SPACE`** bar (or **`F6`**, or **`Square / X`** on a controller) causes the yellow **Crosshair Sights (`+`)** to appear on the screen. This cursor is your means of targeting, control, and movement. We will now get used to its functions and their implementation.

![LANDSCAPE WITH CURSOR AT R.H.S.](docs/images/04_cursor_at_rhs.png)
*LANDSCAPE WITH CURSOR AT R.H.S.*

Move the sights to the right (`D` or `Right Arrow`, or the **Left Stick** on a controller) and the yellow cursor will cross the screen in that direction. When the cursor approaches the edge of the screen, your Synthoid will turn (pan) in that direction. Now move the cursor to the left of the screen (`S` or `Left Arrow`) and let the Synthoid turn to the left and you will have returned to the view that you began with.

Now move the cursor to the right of the screen and leave it there. The view will now pan round and will keep on doing so until you release the key or recenter the stick (`360°` full rotation).

Now start moving the cursor to the top (`L` or `Up Arrow`) and bottom (`,` or `Down Arrow`) of the screen, so that your view pans upwards and downwards. If you leave the view panning either upwards or downwards, you will eventually reach the vertical pitch limit (`+38°` up or `-40°` down) beyond which you can look no further.

By holding both a horizontal key (`S`/`D`) and a vertical key (`L`/`,`) — or moving your controller's analog stick diagonally — you will achieve a smooth diagonal pan.

> **Aiming Sensitivity & Fine-Aim Clutch:**
> - Press **`-`** / **`=`** (or **`[`** / **`]`**) at any time to adjust aiming sensitivity between **`25%`** and **`200%`** (shown in the top status bar as `AIM 100%`).
> - Hold **`SHIFT`** on the keyboard for a **35% Fine-Aim Clutch** when lining up distant targets.
> - On a **PS5 DualSense**, **PS4 DualShock**, or **Xbox Controller**, movement speed is smoothly proportional to how far you deflect the stick.

So now that you have discovered the principles of viewing the landscape, spend some time getting used to panning and aiming your Synthoid's sights, as speed and accuracy are an integral part of the gameplay.

| Action | Keyboard | PS5 DualSense / DualShock 4 | Xbox Controller |
| :--- | :--- | :--- | :--- |
| **Pan View / Aim Sights** | `S` / `D` (Left/Right), `L` / `,` (Up/Down) or **Arrow Keys** | **Left Stick** (Aim/Pan) & **Right Stick** (Camera Pan) | **Left Stick** (Aim/Pan) & **Right Stick** (Camera Pan) |
| **Toggle Sights (`+`)** | **`SPACE`** (or **`F6`**) | **Square** | **X** |
| **Absorb Object / Stack** | **`A`** (or **`F7`**) | **Cross (X)** or **L1** | **A** or **LB** |
| **Create Tree** (`-1` Energy) | **`T`** | **Triangle** or **D-Pad Left** | **Y** or **D-Pad Left** |
| **Create Boulder** (`-2` Energy) | **`B`** | **Circle** or **D-Pad Up** | **B** or **D-Pad Up** |
| **Create Synthoid / Robot** (`-3` Energy) | **`R`** | **R1** or **D-Pad Right** | **RB** or **D-Pad Right** |
| **Transfer to Synthoid** | **`Q`** (or **`F8`**) | **R2** or **L2** | **RT** or **LT** |
| **Hyperspace Jump** (`-3` Energy) | **`H`** (or **`F9`**) | **Share / Create** or **D-Pad Down** | **Back / View** or **D-Pad Down** |
| **180° U-Turn** | **`U`** | **Touchpad Click**, **Mic/Mute**, **R3**, or **L3** | **R3** or **L3** (Stick Click) |
| **Aim Sensitivity (`25%..200%`)** | **`-`** / **`=`** (or **`[`** / **`]`**), hold **`SHIFT`** for fine aim | Proportional to stick deflection | Proportional to stick deflection |
| **Training Mode Toggle** | **`F11`** | Click **`F11 TRAINING`** on strip | Click **`F11 TRAINING`** on strip |
| **Renderer & Audio Mode** | **`F12`** (`BBC 86` / `HI-RES`) | Click **`F12 RENDERER`** on strip | Click **`F12 RENDERER`** on strip |

---

## THE FUN STARTS HERE

Now that you have become used to looking around you, we will start to discover how to move within the landscape, how to create, and how to absorb.

**The Sentinel** is a game of energy, and the units of energy that exist within the landscape have a variety of forms.

One unit is represented by a **Tree** and this is the building block upon which the rest of the game takes place. While you were looking around, you will have seen that there are many trees within the landscape. These are for you to take to build up your supply of energy. We shall start by absorbing a tree.

Ensure that the yellow crosshair (`+`) is over the flat square on which a tree stands (the square's outline will highlight in bright yellow to confirm that its top surface is visible) and press **`A`** (or **`Cross / A`** on your controller). You will see the tree dissolve and disappear before your eyes.

The tree, or at least its energy, still exists. If you look at the small figures at the top-left of the HUD bar, you will notice your starting energy (`10` units = three silver **Synthoids** worth `3` each plus one green **Tree** worth `1`) has increased by `1` unit (`11` units = three **Synthoids** and one brown **Boulder**). This is because every object within the landscape has an energy value. These values are as follows:

- **1 Unit** = a **Tree** and a **Meanie**
- **2 Units** = a **Boulder**
- **3 Units** = a **Synthoid (Robot)**
- **4 Units** = a **Sentry** and a **Sentinel**
- *(In the top-left HUD bar, a **Golden Synthoid** icon represents a block of **15 Units** of energy)*

![VIEW OF FIVE BEINGS — From left to right: Tree, Boulder, Synthoid (Robot), Meanie, and Sentry, with The Sentinel on her Pedestal behind them](docs/images/05_view_of_five_beings.png)
*VIEW OF FIVE BEINGS — Left to right: Tree (1), Boulder (2), Synthoid/Robot (3), Meanie (1), and Sentry (4), with The Sentinel (4) atop her Pedestal behind them*

*(By now you may have heard a rhythmic scanning pulse, and possibly seen the Scanner Box at the top-right corner of the screen fill with static. This means that the **Sentinel** is scanning you and absorbing your energy. This is because the action of absorbing or creating anything will alert the **Sentinel** to start turning toward you. If you want extra time to practice without pressure, press **`F11`** to enable **TRAINING MODE**, which gives you **25 starting energy** and reduces enemy drain speed to **10%**!)*

Now that you have absorbed an object, it is time to create an object. Find a flat checkerboard square whose top surface you can see (highlighted in yellow when targeted) that doesn't have anything on it. Then, with the cursor on the target square, press the **`T`** key on your keyboard (or **`Triangle / Y`** on your controller) and a **Tree** will materialize. You will notice that your energy indicator has dropped by 1 unit (i.e. a tree). Now absorb the tree by pressing **`A`**. Having done that, press the **`B`** key on the keyboard. This time a **Boulder** will appear (`-2` energy). You can either absorb the boulder (`A`) and press **`R`** to place a **Synthoid (Robot)** directly on the ground, or press **`R`** while aiming at the boulder to place a **Synthoid** right on top of the boulder!

![VIEW OF A BOULDER WITH A SYNTH](docs/images/06_boulder_with_synth.png)
*VIEW OF A BOULDER WITH A SYNTH*

With your yellow crosshair (`+`) aimed at the newly created Synthoid (or the square/boulder stack on which it stands), press the **`Q`** key (or **`R2 / RT`** on your controller) to **Transfer**. In an instant, you will notice that things look a bit different — the reason is that you have transferred your consciousness into the second Synthoid!

![VIEW FROM SYNTHOID IN NEW POS.](docs/images/07_view_from_new_pos.png)
*VIEW FROM SYNTHOID IN NEW POS.*

When the transfer is complete, press **`U`** (a 180° U-turn) and you will be looking back at your old Synthoid shell. Aim your sights at the square your old Synthoid stands on and absorb it (`A`) just as you would a tree — your energy level will be restored!

Now to put the technique to real use:

From your current position, find a visible flat square and create a **Boulder** (`B`). Then, with the cursor still on that square/boulder, press **`R`**. You will see that a **Synthoid** has now been created on top of the boulder. Press **`Q`** (`Transfer`) and you will have transferred into the second Synthoid — and because you are standing on top of a boulder, your position in the landscape is **one altitude unit higher** (`ALT` in the top HUD bar increases by `+1`).

Because of this higher position you will now be able to see much more of the landscape: more trees to absorb, and higher squares to move to. You have now embarked on a unique gaming experience.

---

## MAKING IT WORK

**The Sentinel** is a complex, yet simple game. By now you should be able to absorb and create objects, and transfer between Synthoids. Now to deal with staying alive.

As was mentioned earlier, when you make any kind of move other than panning, the **Sentinel**, and **Sentries** if they are there (on Landscapes `0010` and above), will start turning to look at you. Their movement is akin to that of a lighthouse beam, turning steadily in one direction (`28.125°` steps either clockwise or anti-clockwise). Should their view look upon **ANYTHING** that has an energy value that is greater than one (i.e. a Boulder or a Synthoid), and they can see the square on which it stands, then through the same process of absorption that you used, they will break down the object into single energy units (a **Sentinel** cannot store energy as you can — instead, every unit drained is immediately scattered back across the landscape as a new Tree).

![VIEW OF SENTINEL & SENTRY LOOKING ON](docs/images/08_sentinel_and_sentry.png)
*VIEW OF SENTINEL & SENTRY LOOKING ON*

So, to stay alive, your first aim is to avoid the **Sentinel's** gaze. There is no substitute for experience, but follow these guidelines and you should get to grips with things pretty quickly:

- **`i)`** Always make sure you know in which direction the **Sentinel** is turning, so that without looking at it you can anticipate when the withering stare will reach you, and react accordingly.
- **`ii)`** Keep on the move, as it doesn't take the **Sentinel** long to turn full circle (12 steps of `28.125°`).
- **`iii)`** When you move, always try to create a **Boulder** (`B`) and a **Synthoid** (`R`) on top, so that every time you move you will gain height and therefore your options will increase.
- **`iv)`** **The Strict Elevation Rule:** To absorb the **Sentinel**, as with any other object, you **MUST** be high enough to see and place your cursor on the square (or pedestal/boulder surface) on which she stands. You can never target the top surface of a tile or boulder stack that is at or above your current eye level — so gaining height is of prime importance to completion of a landscape.
- **`v)`** If you find yourself being scanned by the **Sentinel** (the top-right Scanner Box fills completely with red/yellow static and displays **`DRAIN!`**), **DON'T PANIC!** Energy will be taken from you a unit at a time, and you may find that you have just enough time to create another Synthoid and move (`Q`) to a position of safety. If you feel that you don't have enough time to move, then there is one last way — **HYPERSPACE**. By pressing the key **`H`** (or **`F9`**) you will be transported to another, random flat point in the landscape to try again, at an energy loss of **3 units** (this is because of the loss of your previous Synthoid shell, which is left behind). If you have less than 3 units left then Hyperspacing is fatal.
  The random nature of the Hyperspace move means the new position that you are moved to will only be on the same level of terrain or below. Beware: you may end up in a low valley from which you must climb back out.
- **`vi)`** Absorb as many trees as you can, and always re-absorb your old boulders and Synthoids (`A`). Gain as much energy as possible.
- **`vii)`** Rather than panning all the time, you can turn through **180 degrees** instantly by pressing the key **`U`** (a U-turn) — essential for quickly looking behind you to absorb the Synthoid and boulder stack you just left!
- **`viii)`** You can hide from the gaze of the **Sentinel**, either behind ridges of the landscape, or behind trees. If the **Sentinel** can't see you, she will just keep turning.

![VIEW OF MEANIE](docs/images/09_view_of_meanie.png)
*VIEW OF MEANIE*

This raises another aspect of the game — the **Meanies**.

**Meanies** are created by the **Sentinel** or **Sentries** when they have spotted your Synthoid's head (`EXPOSED`), but cannot see the square on which you are standing to absorb you directly. The **Sentinel** or **Sentry** will look for a nearby tree and will transform that tree into a **Meanie**. The **Meanie** will then swiftly rotate until it can see your Synthoid and the square on which you are standing. If this happens, the **Meanie** will force you to **Hyperspace** automatically! There is nothing you can do other than absorb the **Meanie** (`A`, worth `+1` energy) before it looks at you, or move (`Q` / `H`) out of the way.

![VIEW OF SYNTHOID IN HALF SCAN POS.](docs/images/10_half_scan_pos.png)
*VIEW OF SYNTHOID IN HALF SCAN POS. — Notice the Scanner Box at the top-right is half-full of static (`EXPOSED`)*

You will know if the **Sentinel** or a **Sentry** can see you in this way when the **Scanner Box** (top right) is only **half-full of static** (`EXPOSED`); consequently this is known as a **half scan**:
- **Empty Box (`SAFE`)**: No enemy can see your Synthoid.
- **Bottom-Half Static (`EXPOSED` / Half Scan)**: An enemy can see your Synthoid's head, but cannot see the surface of the tile you stand on. It cannot drain your energy yet, but it will attempt to mutate a nearby Tree into a **Meanie**!
- **Full Box Static (`DRAIN!`)**: An enemy has full line-of-sight to your tile and is actively draining your energy!

- **`ix)`** **Conservation of Energy:** Energy in the landscape is constant and, though it can be absorbed and distributed, cannot be either created or destroyed. If a **Sentinel** breaks down a boulder (`2`) and a Synthoid (`3`) for example, the energy will not disappear; rather it will be redistributed as five trees (`5 × 1`) elsewhere in the landscape.
- **`x)`** **Tower Stacking:** As long as you have enough energy, you can place as many boulders as you like on top of each other (`B`, `B`, `B`...), with a Synthoid (`R`) on top. You can use this technique to dominate the landscape quickly, but beware: if you are scanned whilst on top of such an exposed stack you will almost certainly lose a lot of energy unless you transfer away quickly!
- **`xi)`** **Pause, Sky-View & Training Aids:**
  - Press **`P`** at any time during play to **Pause** the game and take stock of your surroundings.
  - Press **`F11`** to toggle **Training Mode** (`25` starting energy = `+5` extra Synthoid lives, `10%` enemy drain speed, `[TRAINING MODE]` indicator on the HUD; high scores are paused while Training Mode is active).
  - Press **`F3`** to open the **Experimental 3D Object Lab** to inspect all 7 3D models (`THE SENTINEL`, `SENTRY`, `MEANIE`, `ROBOT`, `BOULDER`, `TREE`, `PEDESTAL`) up close.

These are the basic techniques to playing **The Sentinel**; you'll discover your own tactical refinements as your experience of the game develops.

---

## ONE POINT IS LEFT — HOW TO WIN!

Your object is to absorb the **Sentinel** (and any **Sentries** that you wish to harvest for extra energy).

Having absorbed the **Sentinel** (`+4` energy) so that her **Pedestal** stands vacant at the highest peak of the landscape:
1. Aim your sights at the top of the **Sentinel's Pedestal** and either:
   - Press **`R`** to create a Synthoid on the Pedestal and press **`Q`** to transfer onto it, then press **`H`** to Hyperspace; **or**
   - Press **`Q`** while targeting the vacant **Pedestal** directly to transfer onto the tower and trigger the Hyperspace victory sequence!
2. After a moment, you will be given the **4-digit Landscape Number** and **8-digit Secret Code** for your next landscape. **WRITE IT DOWN** (it is also automatically saved for you in `SAVES/sentinel_records.json`!).

| LANDSCAPE CODE BOX (`F2` / `C`) | VICTORY SECRET CODE SCREEN |
| :---: | :---: |
| ![LANDSCAPE CODE BOX](docs/images/11_landscape_code_box.png) | ![VICTORY SECRET CODE SCREEN](docs/images/12_victory_secret_code.png) |

This 8-digit Secret Code is your means of accessing any landscape other than `#0000`, and acts as a game save. Press **`F2`** (or **`C`** on the Title Screen) to open the **Landscape Access & Secret Code Box**, type the 4-digit Landscape Number and 8-digit Secret Code (or press **`TAB`** to auto-fill any code you have unlocked), and press **`RETURN`**.

### How the Next Landscape Number is Calculated

When you stand atop the **Sentinel's** tower and **Hyperspace**, the programme calculates how much energy you have left (3 units are taken away for the Hyperspace jump) and gives you the code for the landscape that corresponds to your remaining energy:

$$\text{Next Landscape} = \text{Current Landscape} + (\text{Remaining Energy} - 3)$$

So, if you have just finished Landscape `#0025` with `15` units of energy remaining (after the Hyperspace cost), you will leap forward by `+15` worlds (`0025 + 15 = 0040`, or if `15` was your energy *before* the `-3` Hyperspace cost, `25 + 15 - 3 = 37`). Keep going like this, recording all your codes, all the way to `#9999`!

It is worth remembering that once the final **Sentinel** is absorbed, nothing else within the landscape can threaten you. However, you can still expend energy by creating Trees (`-1`), Boulders (`-2`), or Synthoids (`-3`) before you Hyperspace, so **you can choose the exact next landscape that you go to**! Say you are about to finish a landscape and want to land on one specific world number lower: creating one Tree (`T`) will reduce your remaining energy by `1` unit, stepping your destination landscape number down by `1`. Supposing that a particular landscape is very difficult (no landscape is impossible!), you can return to a previous landscape using its Secret Code, complete it again with a different amount of remaining energy, and leap right past the difficult world.

---

## LANDSCAPE LOGBOOK

Use this table to record your conquered landscapes, their 8-digit BCD Secret Codes, and the number of Sentries patrolling each world (a selection of reference worlds is pre-filled below):

| LANDSCAPE No. | LANDSCAPE CODE | NUMBER OF SENTRIES | NOTES |
| :---: | :---: | :---: | :--- |
| **`0000`** | **`06045387`** | **0** *(The Sentinel only)* | Classic training valley from the 1986 manual |
| **`0001`** | **`89450317`** | **0** *(The Sentinel only)* | Gentle rolling hills; great second world |
| **`0010`** | **`11898723`** | **1 Sentry** | First landscape where a Sentry joins The Sentinel |
| **`0025`** | **`52857463`** | **1 Sentry** | Mid-tier mountain ridges |
| **`0037`** | **`06142792`** | **2 Sentries** | Example destination from the Firebird manual |
| **`0100`** | **`17226455`** | **2 Sentries** | Steep terraced peaks |
| **`0500`** | **`94954032`** | **3 Sentries** | High-altitude crags & crossfire |
| **`1000`** | **`09519795`** | **5 Sentries** | Intense multi-Sentry surveillance |
| **`9999`** | **`59718026`** | **7 Sentries** | The final world of the 10,000-world universe |
| `____` | `________` | `___` | |
| `____` | `________` | `___` | |
| `____` | `________` | `___` | |
| `____` | `________` | `___` | |
| `____` | `________` | `___` | |

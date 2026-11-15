# Beginner's User Guide — How to Play *The Sentinel*
### Acornsoft THE SENTINEL (1986 BBC Micro Model B Edition)

*The Sentinel* (created by Geoff Crammond in 1986) is one of the most original 3D strategy games ever made. Because it plays unlike any conventional action game, the first 5 minutes can feel mysterious until two core rules click. Once they do, the entire game opens up!

---

## 1. The Big Idea in 60 Seconds

### Your Goal
High atop the tallest peak of every landscape stands **The Sentinel** on a flat octagonal **Pedestal**, slowly rotating like a lighthouse.
To beat a landscape, you must:
1. Climb high enough that your eyes are **above the Pedestal** The Sentinel is standing on.
2. **Absorb The Sentinel** (`A`) so the Pedestal is empty.
3. **Transfer your mind onto the Pedestal** (`Q`) to conquer the landscape!

### How You "Move" (You Don't Walk!)
You are a disembodied mind inhabiting a blue/red **Robot shell**. Your Robot cannot walk. Instead, to move from Square A to Square B:
1. Aim your crosshair sights (`SPACE`) at an empty flat square across the valley.
2. Spend **3 Energy** to materialize a new **Robot** (`R`) on that square.
3. Press **`Q` (Transfer)** to project your mind into that new Robot!
4. Press **`U` (U-Turn)** to spin 180° around, aim back at your **old Robot shell**, and press **`A` (Absorb)** to reclaim all **3 Energy**!

> **Key Takeaway**: Moving across the map costs **0 net energy** as long as you remember to turn around (`U`) and absorb (`A`) the old Robot shell you just left behind!

---

## 2. The One Golden Rule: "You Must See the Floor"

Why can't you just aim up at The Sentinel from the bottom of the valley and absorb him immediately?

Because of **The Golden Rule of Elevation**:
> **To Absorb (`A`) an object or Create (`T` / `B` / `R`) an object on a square, you must be able to see the flat top surface (the floor) of that square.**

- If a square is **higher than your eyes**, you can only see the side of the cliff — you **cannot** see its flat top floor, so you cannot build on it or absorb objects standing on it.
- Also, objects can **only** stand on **flat squares** (drawn in alternating **checkerboard colours**). Sloped hillsides cannot hold objects.

### Wait — Then How Do I Climb Higher?
This is where **Boulders (`B`)** come in!
1. Your Robot stands **1 level tall** (so if your feet are at Altitude 4, your **eyes** are above Altitude 5).
2. Aim at a flat checkerboard square at your own level (Altitude 4) and press **`B` (Create Boulder, costs 2 Energy)**.
3. That Boulder is a flat-topped stone block that raises the floor of that square from **Altitude 4 to Altitude 5**!
4. Because your eyes are at **5.25**, you can **still see the flat top of that 1-Boulder stack (Altitude 5.0)**!
5. Now aim at the top of that Boulder and press **`R` (Create Robot, costs 3 Energy)** to place a new Robot on top of the Boulder.
6. Finally, aim at your new Robot and press **`Q` (Transfer)**!
   *(Special Rule: **Transferring (`Q`)** into a Robot does **NOT** require seeing the floor under the Robot — you only need to see the Robot's body!)*
7. Now you are standing on top of the Boulder at **Altitude 5** (with your eyes at **6.25**), which lets you see higher plateaus and stack even higher Boulders!

---

## 3. Reading the Screen (Top HUD Bar)

Along the top of the 3D view is your status bar:

```
+--------------------------------------------------------------------------+
| [Robot][Robot][Robot][Tree]     L:0000 E:10 A:3          [ STATIC BOX ]  |
+--------------------------------------------------------------------------+
```

### Top-Left: Your Energy Bar
Everything in *The Sentinel* is made of **Energy**. You start every landscape with **10 Energy**:

| Object / Icon | Key to Create | Energy Cost / Value | Role |
| :--- | :---: | :---: | :--- |
| **Tree** | **`T`** | **1 Energy** | Scattered across the landscape — absorb (`A`) Trees to harvest free energy! |
| **Boulder** | **`B`** | **2 Energy** | Stackable stone block (`+1` altitude level). Build staircases to climb mountains! |
| **Robot** | **`R`** | **3 Energy** | A new body you can transfer into (`Q`) to move or climb. |
| **Sentry / Sentinel** | *(Enemy)* | **4 Energy** | Absorbing a Sentry or The Sentinel gives you a huge `+4` Energy boost! |
| **Golden Robot Icon** | *(HUD Only)* | **15 Energy** | Whenever your energy reaches 15+, the HUD compacts 15 units into a Golden Robot icon. |

### Top-Right: The Exposure Static Scanner Box
The small rectangle in the top-right corner is your **early-warning radar**:
- **Blank / Dark**: You are completely hidden. No enemy can see you. Take your time!
- **Light Speckled Static (Half-Full)**: Danger! The Sentinel (or a Sentry) can see the **head of your Robot**, even though the floor under your feet is hidden. If you stay exposed, it will mutate a nearby Tree into a spinning **Meanie**!
- **Heavy Flashing Static + Alarm Sound**: **CRITICAL!** The Sentinel (or a Sentry) is looking directly down at the **floor under your feet** and has locked on! Every ~1.5 seconds it will drain **1 Energy** from you (turning it into a Tree elsewhere). If your energy hits 0 and is drained again, you are absorbed (**Game Over**).

---

## 4. Your First 5 Minutes: Step-by-Step Walkthrough of Landscape `0000`

Landscape `0000` (Secret Code: `06045387`) is the ideal training ground because it has **only The Sentinel** (no secondary Sentries!).

### Step 1: Launch & Inspect the Sky-View Map
1. Launch the app and press **`SPACE`** (or **`RETURN`**) on the Title Screen.
2. You will see the **Sky-View Preview Map** of Landscape `0000`. Notice the high peak near the back/center marked with a dot — that is where **The Sentinel** stands.
3. Press **`SPACE`** again to drop into your starting Robot in the valley.

### Step 2: Look Around & Harvest Trees
1. Use **`S` / `D`** (or **Left / Right Arrow Keys**) to rotate left and right, and **`L` / `,`** (or **Up / Down Arrow Keys**) to tilt your view up and down.
2. Look down at the flat checkerboard squares around you and find several **Trees**.
3. Press **`SPACE`** to turn on your **Crosshair Sights** (`+`).
   - *Note*: When your sights are **ON**, `S`/`D`/`L`/`,` move the crosshair across the screen (and nudge your camera when pushed to the edge). When your sights are **OFF**, `S`/`D`/`L`/`,` rotate your head faster.
4. Place the crosshair on a nearby **Tree** (or the flat square directly under it) — the square outline will highlight in yellow when its floor is visible — and press **`A` (Absorb)**.
5. You'll hear an ascending sweep and your **Energy** will increase by **`+1`**! Absorb 3 or 4 nearby Trees until you have around **13–15 Energy**.

### Step 3: Climb Toward the Middle Ridges
1. Look for a flat checkerboard square on a ridge that is **at your current altitude (or 1 level higher)** so its outline highlights yellow in your sights.
2. Want to reach an even higher cliff next to it?
   - Aim at that flat square and press **`B`** to place a **Boulder** (`-2` Energy).
   - Keep the crosshair on top of that Boulder and press **`R`** to place a **Robot** (`-3` Energy) on top of the Boulder.
   - Press **`Q` (Transfer)**! You are now standing on top of the Boulder!
3. Immediately press **`U` (U-Turn)** to spin 180° around.
4. Press **`SPACE`** to bring up your sights, aim down at your **old Robot shell** in the valley, and press **`A` (Absorb)** (`+3` Energy!).

### Step 4: Reclaim Your Boulders as You Climb!
1. From your new higher perch, transfer (`R` then `Q`) onto a natural flat rock plateau nearby that is at the same height as your Boulder stack.
2. Once you are standing on the natural plateau, turn back (`U`) toward the **old Robot + Boulder stack** you just used:
   - Press **`A`** to absorb the old Robot (`+3` Energy).
   - Press **`A`** again to absorb the Boulder underneath it (`+2` Energy)!
   - You just climbed a mountain for **zero net energy cost**!

### Step 5: Defeat The Sentinel & Win!
1. Repeat this leapfrog process (harvesting any Trees you pass along the way) until your altitude (`A:` in the top bar) is **at least as high as The Sentinel's Pedestal** (usually Altitude `8` to `10`).
2. Wait until The Sentinel's beak/visor is rotated away from you (or act quickly between its rotation clicks).
3. Press **`SPACE`** to bring up your sights, aim at **The Sentinel**, and press **`A` (Absorb)**!
   - The Sentinel dissolves into **`+4` Energy**, leaving its **Pedestal** empty!
   - *(Tip: Any extra Energy you have when you step onto the Pedestal will skip you ahead by that many landscapes, so feel free to absorb nearby Trees, Boulders, or Sentries before claiming the Pedestal!)*
4. Aim your sights at the flat top of the **Pedestal** (or place a Robot `R` on the Pedestal) and press **`Q` (Transfer)**!
5. **Victory!** You have conquered Landscape `0000`!
   - The victory screen will show how many landscapes your remaining energy skips you forward (e.g., if you finish with `14` Energy, you jump straight to **Landscape `0014`**!) and gives you that landscape's **8-digit Secret Code**.

---

## 5. Survival Tips: Sentries, Meanies & Hyperspace (`H`)

- **Sentries (Landscapes `0010` and above)**:
  - Starting at Landscape `0010`, between 1 and 7 **Sentries** guard the hills alongside The Sentinel.
  - You do **not** have to absorb every Sentry to win — only **The Sentinel** on the Pedestal! However, absorbing a Sentry from above is a great way to earn **`+4` Energy** and remove a dangerous pair of eyes.
- **Meanies**:
  - If an enemy spots your Robot's head while your feet are hidden, it turns a nearby Tree into a low, finned **Meanie** that spins rapidly and warbles.
  - As soon as the Meanie faces you, it forces you into an automatic **Hyperspace** jump! To avoid this, quickly transfer (`Q`) to another Robot or absorb (`A`) the Meanie before it finishes spinning.
- **Emergency Hyperspace (`H` Key or `F9`)**:
  - If the Scanner Box flashes heavy static and an enemy is draining your energy, press **`H`** immediately!
  - Hyperspace costs **3 Energy** to materialize a new Robot on a random lower flat square and warp you there instantly (leaving your old Robot behind).

---

## 6. Essential Keyboard Shortcuts at a Glance

| Key | What It Does |
| :---: | :--- |
| **`S` / `D`** *(or Left / Right)* | Look Left / Right *(or move sights Left / Right)* |
| **`L` / `,`** *(or Up / Down)* | Look Up / Down *(or move sights Up / Down)* |
| **`-` / `+`** *(or `[` / `]`)* | Decrease / Increase **Aiming Sensitivity** (`25% FINE` up to `200% FAST`) |
| **Hold `SHIFT`** | **Fine-Aim Precision Clutch** (slows keyboard aiming to `32%` for single-tile precision) |
| **`SPACE`** | Toggle Crosshair Sights **ON / OFF** |
| **`A`** | **Absorb** targeted object (`+1` Tree, `+2` Boulder, `+3` Robot, `+4` Sentry/Sentinel) |
| **`T`** | Create **Tree** (`-1` Energy) |
| **`B`** | Create **Boulder** (`-2` Energy, raises square floor by `+1` level) |
| **`R`** | Create **Robot** (`-3` Energy) |
| **`Q`** | **Transfer** mind into targeted Robot *(or onto the empty Pedestal to win!)* |
| **`U`** | **U-Turn** (instant 180° turn — great for absorbing your old Robot after transferring!) |
| **`H`** | **Hyperspace** (`-3` Energy emergency teleport to a random lower square) |
| **`P`** | **Pause / Resume** game |
| **`F2`** | Enter any **Landscape (`0000`–`9999`) & Secret Code** *(press `TAB` to auto-fill the valid code!)* |
| **`F3`** | Open the **6502 Algorithm Experiment Lab** (shows a live 2D overhead map of all flat squares!) |
| **`F11`** | Toggle **Training Mode** (`25` starting Energy / `+5` extra Robot lives, **10% enemy drain speed**, and a clear `TRAINING MODE` status label; high scores do not count) |
| **`F12`** | Switch between **1986 BBC Mode 5** (classic SN76489 sound) and **1024×992 Hi-Res Mode** (warm modern ambient synth sound) |

---

## 7. Playing with a DualShock / DualSense or Xbox Controller

Plug in or pair a **Sony DualShock 4**, **PS5 DualSense**, or **Xbox Wireless Controller** via USB or Bluetooth:
- **Proportional Stick Travel**: Both the **Left Stick** and **Right Stick** move your camera and sights at a speed **proportional to how far you push the stick** — nudge the stick slightly for slow, pinpoint single-tile aiming, or push it all the way to the rim for fast panning.
- **Analog Precision Triggers**: Pull **`L2` / `LT`** to dampen aiming speed down to `30%` for ultra-fine targeting, or pull **`R2` / `RT`** to boost panning speed.
- **Action Buttons**:
  - **`Cross` (PS) / `A` (Xbox)**: Toggle Sights (`SPACE`)
  - **`Square` (PS) / `X` (Xbox)**: Absorb (`A`)
  - **`Circle` (PS) / `B` (Xbox)**: Create Boulder (`B`)
  - **`Triangle` (PS) / `Y` (Xbox)**: Create Robot (`R`)
  - **`Share` (PS) / `View` (Xbox)**: Create Tree (`T`)
  - **`L1` / `LB`**: Transfer Consciousness (`Q`)
  - **`R1` / `RB`**: Hyperspace (`H`)
  - **Touchpad Click/Tap, `R3` / `L3` (Press Thumbstick Straight Down), or Mute Button**: 180° U-Turn (`U`)

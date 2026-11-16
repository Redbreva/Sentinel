# Acornsoft THE SENTINEL (1986 BBC Model B Edition) — Complete Control Reference

---

## 1. Authentic BBC Micro Model B Keyboard Controls & Aiming Sensitivity

| Key | Action | Description |
| :--- | :--- | :--- |
| **`S`** / **`Left Arrow`** | Pan Left / Move Sights Left | Rotates the camera left when sights are off; moves the crosshair left when sights are on |
| **`D`** / **`Right Arrow`** | Pan Right / Move Sights Right | Rotates the camera right when sights are off; moves the crosshair right when sights are on |
| **`L`** / **`Up Arrow`** | Pitch Up / Move Sights Up | Tilts the camera upward when sights are off; moves the crosshair up when sights are on |
| **`,`** / **`Down Arrow`** | Pitch Down / Move Sights Down | Tilts the camera downward when sights are off; moves the crosshair down when sights are on |
| **`-`** / **`[`** | Decrease Aiming Sensitivity | Steps aiming speed down (`200%` → `150%` → `125%` → `100%` → `75%` → `50%` → `25% FINE`) |
| **`=`** / **`+`** / **`]`** | Increase Aiming Sensitivity | Steps aiming speed up (`25%` → `50%` → `75%` → `100% NORM` → `125%` → `150%` → `200% FAST`) |
| **Hold `SHIFT`** | Fine-Aim Precision Clutch | Temporarily slows keyboard aiming to `32%` speed for single-tile precision targeting |
| **`SPACE`** | Toggle Crosshair Sights | Raises or lowers the 12-step targeting sights required for `A`, `T`, `B`, `R`, and `Q` |
| **`A`** | Absorb Object | Absorbs the top object on the targeted tile (`+1` Tree, `+2` Boulder, `+3` Robot, `+4` Sentry/Sentinel, `+1` Meanie). Requires seeing the supporting surface beneath the object |
| **`T`** | Create Tree (`-1` Energy) | Materializes a Tree on the targeted flat tile or atop a Boulder stack |
| **`B`** | Create Boulder (`-2` Energy) | Materializes a stackable Boulder (`+1` altitude unit) on the targeted flat tile or atop an existing Boulder stack |
| **`R`** | Create Robot (`-3` Energy) | Materializes a Robot shell on the targeted flat tile, atop a Boulder stack, or on the vacant Pedestal |
| **`Q`** | Transfer Consciousness | Transfers your consciousness into the targeted Robot (leaving your previous Robot shell behind), or directly onto the vacant Pedestal after absorbing The Sentinel |
| **`H`** | Hyperspace (`-3` Energy) | Emergency warp: creates a new Robot on a random flat tile at or below your current altitude and transfers there immediately |
| **`U`** | U-Turn (180° Flip) | Instantly rotates your view by 180 degrees (`+128` binary angle units) |
| **`P`** | Pause / Resume | Freezes or resumes the simulation |
| **`ESC`** | Return to Title | Exits the current landscape or sub-screen back to the Title Screen |

> **Keyboard Tap Ramp-In**: Brief taps of `S`/`D`/`L`/`,` or Arrow keys automatically start at `35%` speed and ramp smoothly over `0.24s` to full speed when held, making fine single-tile adjustments effortless.

---

## 2. Interactive 12-Button BBC Red Function Key Strip (`F1`–`F12`)

Click any red function key at the bottom of the window or press `F1`–`F12`:

| Function Key | Button Label | Action |
| :--- | :--- | :--- |
| **`F1`** | `LAND 0000` | Launch or reset directly to Landscape `0000` (Secret Code `06045387`) |
| **`F2`** | `SECRET CODE` | Open the 4-digit Landscape (`0000`–`9999`) & 8-digit BCD Secret Code entry screen (`TAB` auto-fills valid code) |
| **`F3`** | `EXP LAB` | Toggle the interactive **6502 Algorithm Experiment Lab** (31×31 elevation/flatness heatmap, 40-bit LFSR inspector, and 3D polar object turntable) |
| **`F4`** | `SOUND` | Toggle sound synthesis (`ON` / `OFF`) |
| **`F5`** | `FRAME RATE` | Toggle between smooth `60 FPS` and authentic `12.5 Hz` BBC Micro pacing |
| **`F6`** | `SIGHTS` | Toggle the targeting crosshair sights (`SPACE`) |
| **`F7`** | `ABSORB (A)` | Absorb the object currently targeted by the sights (`A`) |
| **`F8`** | `TRANSFER (Q)` | Transfer consciousness into the targeted Robot or vacant Pedestal (`Q`) |
| **`F9`** | `HYPERSP (H)` | Trigger an immediate Hyperspace jump (`H`, costs 3 energy) |
| **`F10`** | `FULLSCREEN` | Toggle between **Full Screen** (`ON`) and aspect-ratio-locked **Resizable Windowed** mode (`WINDOW`) |
| **`F11`** | `TRAINING` | Toggle **Training Mode** (`ON` / `OFF`): grants +5 extra Robot lives (`25` Energy), reduces enemy gaze drain to **10%** of standard speed, displays a persistent `TRAINING MODE` status banner, and disables high score recording |
| **`F12`** | `RENDERER` | Toggle between **Authentic 1986 BBC Mode 5** (with classic SN76489 sound) and **Native 1024×992 Hi-Res Mode** (with warm modern ambient synth audio) |

---

## 3. Gamepad Controls (Sony DualShock 4 / PS5 DualSense & Xbox Wireless Controller)

Full USB and Bluetooth support via SDL2 GameController (`pygame._sdl2.controller`). Movement speed is **smoothly proportional to stick travel**: slight stick deflection creeps the sights slowly for pinpoint targeting, while full stick deflection pans rapidly.

| Gamepad Input | Action |
| :--- | :--- |
| **Left Stick / Right Stick** | Proportional Pan & Aim (speed proportional to stick travel; Right Stick has a `0.75×` precision ratio) |
| **D-Pad** | Gentle `0.40×` precision nudge for fine single-tile targeting |
| **`L2` / `LT` Trigger (Analog)** | Proportional Fine-Aim Precision Damper (slows stick movement down to `30%`) |
| **`R2` / `RT` Trigger (Analog)** | Proportional Fast-Pan Boost (accelerates stick panning up to `150%`) |
| **`Cross` (PS) / `A` (Xbox)** | Toggle Crosshair Sights (`SPACE`) / Confirm Menu |
| **`Square` (PS) / `X` (Xbox)** | Absorb Targeted Object (`A`) |
| **`Circle` (PS) / `B` (Xbox)** | Create Boulder (`B`, `-2` Energy) |
| **`Triangle` (PS) / `Y` (Xbox)** | Create Robot (`R`, `-3` Energy) |
| **`Create/Share` (PS) / `View` (Xbox)** | Create Tree (`T`, `-1` Energy) |
| **`L1` (PS) / `LB` (Xbox)** | Transfer Consciousness (`Q`) |
| **`R1` (PS) / `RB` (Xbox)** | Hyperspace (`H`, `-3` Energy) |
| **Touchpad Click/Tap, `R3` / `L3` (Push Stick Down), or Mute Button** | 180° U-Turn (`U`) |
| **`Options` (PS) / `Menu` (Xbox)** | Pause / Resume (`P`) |

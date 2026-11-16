# Acornsoft THE SENTINEL (1986 BBC Micro Model B) — Native Rust Edition

A 1:1 native Rust port of Geoff Crammond's **The Sentinel** (`PYTHON/sentinel/`), compiled with `eframe 0.36` / `egui` and native macOS (`AVFAudio` + `GameController` + `CoreHaptics` + Cocoa sRGB/aspect-ratio lock) and Windows (`winmm` + DPI awareness) support.

## Building & Running

### macOS
- **Double-click** `Acornsoft SENTINEL (Rust).app` or `Launch Acornsoft SENTINEL (Rust).command`
- Or build from source:
  ```bash
  cd RUST
  cargo test --offline
  cargo build --release --offline
  ./target/release/bbc_sentinel
  ```

### Windows 10/11
- Build natively on Windows with `cargo build --release` (produces `target\release\bbc_sentinel.exe`), or double-click `Launch_Sentinel_Rust.bat`.

## Features Matching the Python Edition
- **Dual-Mode Renderer (`F12`)**: Authentic 1986 BBC Mode 5 (`256×248` software framebuffer with CRT scanlines) and Native Hi-Res Vector/Polygon Mode (`1024×992` with 60–128 panel 3D models & directional sunlight shading).
- **Dual Procedural Sound Engine (`F4`)**: Classic 1986 BBC SN76489 square-wave + LFSR noise bank and warm polyphonic synth bank in Hi-Res mode.
- **Full Screen (`F10`) & Aspect-Ratio-Locked Live Drag Resize**: Preserves the exact `1024:1056` aspect ratio while dragging any window edge or corner.
- **Training Mode (`F11`)**: Grants +5 extra Robot lives (`25` Energy), reduces enemy gaze drain to `10%`, and disables high-score saving.
- **6502 Algorithm Experiment Lab (`F3`)**: Live 31×31 terrain heatmap, 40-bit LFSR inspector, and 3D polar object turntable.
- **Shared Save Compatibility**: Reads and writes `../SAVES/sentinel_records.json`.

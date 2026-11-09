# Acornsoft THE SENTINEL (1986 BBC Model B Edition) — Native macOS Python & Rust Ports

> [!NOTE]
> **This is a placeholder repository**: Implementation has not yet started.

A planned standalone, zero-knowledge native macOS implementation of **Geoff Crammond's groundbreaking 1986 3D strategy title *The Sentinel*** for the BBC Micro Model B, to be built from **Mark Moxon's fully documented 6502 source code breakdown and disassembly** ([thesentinel.bbcelite.com](https://thesentinel.bbcelite.com/)).

This repository will provide complete, standalone ports in both **Python** ([`PYTHON/`](PYTHON/)) and **Rust** ([`RUST/`](RUST/)) with 100% feature parity.

---

## Planned Structure
- `PYTHON/`: Modern Python (`pygame-ce` / SDL2) implementation
- `RUST/`: High-performance native Rust (`eframe` / `egui`) implementation
- `CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md`: Deep architectural dissection and mapping of original 6502 assembly to Python
- `PYTHON_TO_RUST_CONVERSION_GUIDE.md`: Comprehensive reference guide for porting architecture and logic to Rust

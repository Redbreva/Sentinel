#!/usr/bin/env python3
"""
Entrypoint for Acornsoft THE SENTINEL (BBC Micro Model B, 1986) — Python Edition.

Usage:
  python3 main.py                  # Launch interactive window on Landscape 0000
  python3 main.py --landscape 1234 # Start with Landscape 1234 selected
  python3 main.py --hires          # Start in Native 1024x992 Hi-Res Vector/Polygon Mode
"""

from __future__ import annotations
import argparse
import sys
from pathlib import Path

# Ensure package root is on sys.path when launched from any working directory
sys.path.insert(0, str(Path(__file__).resolve().parent))

if sys.platform == "win32":
    try:
        import ctypes
        ctypes.windll.user32.SetProcessDPIAware()
    except Exception:
        pass

from sentinel.game import SentinelGame


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Acornsoft THE SENTINEL (1986 BBC Micro Model B) — Native macOS Python Edition"
    )
    parser.add_argument(
        "--landscape",
        type=int,
        default=0,
        help="Initial 4-digit landscape number (0000..9999)",
    )
    parser.add_argument(
        "--hires",
        action="store_true",
        help="Launch in Native 1024x992 Hi-Res Vector/Polygon Mode (toggle with F12)",
    )
    parser.add_argument(
        "--headless-smoke",
        action="store_true",
        help="Run a quick headless 10-frame smoke test and exit",
    )
    args = parser.parse_args()

    game = SentinelGame(headless=args.headless_smoke)
    if args.hires:
        game.set_hires_mode(True)
    if args.landscape != 0:
        game.selected_landscape = args.landscape % 10000

    if args.headless_smoke:
        game.start_landscape(args.landscape)
        game.state = "PLAYING"
        for _ in range(10):
            game.step_frame(1.0 / 60.0)
            game.render_frame()
        return 0

    game.run()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

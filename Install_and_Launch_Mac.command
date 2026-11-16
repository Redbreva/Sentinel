#!/bin/zsh
# ============================================================================
# Acornsoft THE SENTINEL (1986 BBC Micro Model B) — macOS Installer & Launcher
# Double-click in Finder to set up the virtual environment and launch the game
# ============================================================================
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# Clear macOS download quarantine attribute if present
xattr -dr com.apple.quarantine "$SCRIPT_DIR" 2>/dev/null || true

if [[ ! -f "$SCRIPT_DIR/.venv/bin/python" ]]; then
    echo "Setting up Python virtual environment (.venv) and installing pygame-ce..."
    python3 -m venv "$SCRIPT_DIR/.venv"
    "$SCRIPT_DIR/.venv/bin/python" -m pip install --upgrade pip
    "$SCRIPT_DIR/.venv/bin/python" -m pip install -r "$SCRIPT_DIR/PYTHON/requirements.txt"
fi

echo "Launching Acornsoft THE SENTINEL..."
exec "$SCRIPT_DIR/.venv/bin/python" "$SCRIPT_DIR/PYTHON/main.py"

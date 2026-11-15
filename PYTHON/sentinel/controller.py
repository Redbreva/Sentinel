"""
BBC Model B Keyboard & Gamepad (Xbox / PS5 DualSense) Controller Manager.

Supports:
  - Authentic BBC Micro keys (`S`/`D`/`L`/`,`, `SPACE`, `A`, `T`, `B`, `R`, `Q`, `H`, `U`, `P`)
  - Modern Arrow Keys / WASD convenience aliases
  - Hot-pluggable SDL2 Gamepads with radial deadzone and normalized HUD names
    (following Pitfall 9 of `CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md`).
"""

from __future__ import annotations
from typing import Optional, Tuple
import pygame


def short_controller_name(raw_name: Optional[str]) -> str:
    """
    Normalize verbose SDL2 Bluetooth/USB controller strings into concise HUD labels
    so title/footer lines never overflow the 256-pixel BBC Mode 5 viewport (Pitfall 9).
    """
    if not raw_name:
        return "NONE"
    up = raw_name.upper()
    if "DUALSENSE" in up or "PS5" in up:
        return "PS5 DUALSENSE"
    if "DUALSHOCK" in up or "PS4" in up:
        return "PS4 DUALSHOCK"
    if "XBOX" in up:
        return "XBOX CONTROLLER"
    if "NINTENDO" in up or "PRO CONTROLLER" in up:
        return "SWITCH PRO"
    return raw_name[:16].upper()


class SentinelController:
    """Polls BBC keyboard and optional SDL2 gamepad for continuous and discrete actions."""

    def __init__(self, deadzone: float = 0.16) -> None:
        self.deadzone: float = deadzone
        self.joystick: Optional[pygame.joystick.JoystickType] = None
        self.controller_name: str = "NONE"
        self.refresh_joysticks()

    def refresh_joysticks(self) -> None:
        try:
            if not pygame.joystick.get_init():
                pygame.joystick.init()
            if pygame.joystick.get_count() > 0:
                js = pygame.joystick.Joystick(0)
                js.init()
                self.joystick = js
                self.controller_name = short_controller_name(js.get_name())
            else:
                self.joystick = None
                self.controller_name = "NONE"
        except Exception:
            self.joystick = None
            self.controller_name = "NONE"

    def _apply_deadzone(self, val: float) -> float:
        if abs(val) < self.deadzone:
            return 0.0
        sign = 1.0 if val > 0.0 else -1.0
        return sign * (abs(val) - self.deadzone) / (1.0 - self.deadzone)

    def get_pan_axes(self) -> Tuple[float, float]:
        """
        Return continuous `(yaw_input, pitch_input)` in `[-1.0, +1.0]`:
          - `yaw_input`:   -1.0 = Left (`S` / Left), +1.0 = Right (`D` / Right)
          - `pitch_input`: +1.0 = Up (`L` / Up),     -1.0 = Down (`,` / Down)
        """
        keys = pygame.key.get_pressed()
        yaw = 0.0
        pitch = 0.0

        # Authentic BBC Micro S (left) / D (right) + Arrow keys
        if keys[pygame.K_s] or keys[pygame.K_LEFT]:
            yaw -= 1.0
        if keys[pygame.K_d] or keys[pygame.K_RIGHT]:
            yaw += 1.0

        # Authentic BBC Micro L (up) / , (down) + Arrow keys
        if keys[pygame.K_l] or keys[pygame.K_UP]:
            pitch += 1.0
        if keys[pygame.K_COMMA] or keys[pygame.K_DOWN]:
            pitch -= 1.0

        if self.joystick is not None:
            try:
                if self.joystick.get_numaxes() >= 2:
                    gx = self._apply_deadzone(self.joystick.get_axis(0))
                    gy = -self._apply_deadzone(self.joystick.get_axis(1))
                    if abs(gx) > abs(yaw):
                        yaw = gx
                    if abs(gy) > abs(pitch):
                        pitch = gy
                if self.joystick.get_numhats() >= 1:
                    hx, hy = self.joystick.get_hat(0)
                    if hx != 0:
                        yaw = float(hx)
                    if hy != 0:
                        pitch = float(hy)
            except Exception:
                pass

        return max(-1.0, min(1.0, yaw)), max(-1.0, min(1.0, pitch))

    def rumble(self, low_freq: float = 0.4, high_freq: float = 0.6, duration_ms: int = 120) -> None:
        if self.joystick is not None:
            try:
                if hasattr(self.joystick, "rumble"):
                    self.joystick.rumble(low_freq, high_freq, duration_ms)
            except Exception:
                pass

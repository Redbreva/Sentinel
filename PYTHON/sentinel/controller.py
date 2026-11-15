"""
BBC Model B Keyboard & Gamepad (Sony DualShock 4 / DualSense & Xbox) Controller Manager.

Supports:
  - Authentic BBC Micro keys (`S`/`D`/`L`/`,`, `SPACE`, `A`, `T`, `B`, `R`, `Q`, `H`, `U`, `P`)
  - Modern Arrow Keys / WASD convenience aliases
  - Adjustable Aiming Sensitivity (`25%` .. `200%` via `-`/`=` or `[`/`]`), keyboard
    precision tap ramp-in, and `SHIFT` fine-aim clutch
  - Hot-pluggable SDL2 GameController (`pygame._sdl2.controller`) + `pygame.joystick`
    with proportional stick travel on both Left and Right sticks, `L2`/`LT` fine-aim
    damper, `R2`/`RT` fast-pan boost, D-Pad precision nudge, and normalized HUD names
    (following Pitfall 9 of `CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md`).
"""

from __future__ import annotations
import math
from typing import Dict, List, Optional, Tuple
import pygame

try:
    from pygame._sdl2 import controller as sdl2_controller
    HAS_SDL2_CONTROLLER = True
except Exception:
    HAS_SDL2_CONTROLLER = False


AIM_SENSITIVITY_STEPS: Tuple[float, ...] = (0.25, 0.50, 0.75, 1.00, 1.25, 1.50, 2.00)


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
    """
    Polls BBC keyboard and optional DualShock / DualSense / Xbox controller
    with proportional stick travel and adjustable aiming sensitivity.
    """

    def __init__(self, deadzone: float = 0.10) -> None:
        self.deadzone: float = deadzone
        self.joystick: Optional[pygame.joystick.JoystickType] = None
        self.sdl_ctrl: Optional[ object ] = None
        self.controller_name: str = "NONE"

        # Adjustable aiming sensitivity (default 1.00 = 100%)
        self._sens_index: int = AIM_SENSITIVITY_STEPS.index(1.00)
        self.aim_sensitivity: float = AIM_SENSITIVITY_STEPS[self._sens_index]

        # Keyboard hold-duration tracking (seconds) for smooth tap precision ramp
        self._key_hold_yaw: float = 0.0
        self._key_hold_pitch: float = 0.0

        # Edge-triggered button state dictionary for SDL2 GameController / Joystick
        self._prev_buttons: Dict[str, bool] = {}

        if HAS_SDL2_CONTROLLER:
            try:
                if not sdl2_controller.get_init():
                    sdl2_controller.init()
            except Exception:
                pass

        self.refresh_joysticks()

    # ------------------------------------------------------------------------
    # Aiming Sensitivity Control (`-` / `=` and `[` / `]`)
    # ------------------------------------------------------------------------

    @property
    def sensitivity_percent(self) -> int:
        return int(round(self.aim_sensitivity * 100))

    @property
    def sensitivity_label(self) -> str:
        pct = self.sensitivity_percent
        if pct <= 25:
            tag = "FINE"
        elif pct <= 50:
            tag = "LOW"
        elif pct <= 75:
            tag = "MED"
        elif pct == 100:
            tag = "NORM"
        else:
            tag = "FAST"
        return f"{pct}% ({tag})"

    def adjust_sensitivity(self, delta_steps: int) -> float:
        """Step aiming sensitivity up (`+1`) or down (`-1`) through `AIM_SENSITIVITY_STEPS`."""
        self._sens_index = max(0, min(len(AIM_SENSITIVITY_STEPS) - 1, self._sens_index + delta_steps))
        self.aim_sensitivity = AIM_SENSITIVITY_STEPS[self._sens_index]
        return self.aim_sensitivity

    def set_sensitivity(self, value: float) -> float:
        """Set explicit aiming sensitivity multiplier in `[0.15, 2.50]`."""
        self.aim_sensitivity = max(0.15, min(2.50, float(value)))
        # Snap index to nearest step
        best_i = 0
        best_d = 999.0
        for i, s in enumerate(AIM_SENSITIVITY_STEPS):
            if abs(s - self.aim_sensitivity) < best_d:
                best_d = abs(s - self.aim_sensitivity)
                best_i = i
        self._sens_index = best_i
        return self.aim_sensitivity

    # ------------------------------------------------------------------------
    # Device Discovery & Hot-Plug
    # ------------------------------------------------------------------------

    def refresh_joysticks(self) -> None:
        self.sdl_ctrl = None
        self.joystick = None
        self.controller_name = "NONE"
        try:
            if not pygame.joystick.get_init():
                pygame.joystick.init()
            if HAS_SDL2_CONTROLLER and not sdl2_controller.get_init():
                sdl2_controller.init()

            if pygame.joystick.get_count() > 0:
                js = pygame.joystick.Joystick(0)
                js.init()
                self.joystick = js
                raw_name = js.get_name()

                if HAS_SDL2_CONTROLLER:
                    try:
                        if sdl2_controller.is_controller(0):
                            self.sdl_ctrl = sdl2_controller.Controller(0)
                            self.sdl_ctrl.init()
                    except Exception:
                        self.sdl_ctrl = None

                self.controller_name = short_controller_name(raw_name)
        except Exception:
            self.sdl_ctrl = None
            self.joystick = None
            self.controller_name = "NONE"

    # ------------------------------------------------------------------------
    # Proportional Stick Travel & Keyboard Aiming Math
    # ------------------------------------------------------------------------

    def apply_proportional_stick_curve(self, x: float, y: float) -> Tuple[float, float]:
        """
        Apply a radial deadzone followed by a smooth proportional travel response curve
        so movement speed is directly proportional to stick travel across the entire
        deflection range (gentle precision near center, full rate at rim).
        """
        mag = math.hypot(x, y)
        if mag < self.deadzone:
            return 0.0, 0.0
        norm = min(1.0, (mag - self.deadzone) / max(1e-6, 1.0 - self.deadzone))
        # Blend 45% linear + 55% quadratic so speed scales smoothly and proportionally with travel
        shaped = 0.45 * norm + 0.55 * (norm * norm)
        scale = shaped / mag
        return x * scale, y * scale

    def _read_sdl_stick_and_triggers(self) -> Tuple[float, float, float, float, float, float]:
        """
        Return `(lx, ly, rx, ry, l2_trig, r2_trig)` normalized to `[-1..1]` / `[0..1]`.
        """
        lx = ly = rx = ry = l2 = r2 = 0.0
        if self.sdl_ctrl is not None:
            try:
                lx = self.sdl_ctrl.get_axis(0) / 32767.0
                ly = self.sdl_ctrl.get_axis(1) / 32767.0
                rx = self.sdl_ctrl.get_axis(2) / 32767.0
                ry = self.sdl_ctrl.get_axis(3) / 32767.0
                l2 = max(0.0, self.sdl_ctrl.get_axis(4) / 32767.0)
                r2 = max(0.0, self.sdl_ctrl.get_axis(5) / 32767.0)
                return lx, ly, rx, ry, l2, r2
            except Exception:
                pass

        if self.joystick is not None:
            try:
                n_axes = self.joystick.get_numaxes()
                if n_axes >= 2:
                    lx = float(self.joystick.get_axis(0))
                    ly = float(self.joystick.get_axis(1))
                if n_axes >= 4:
                    rx = float(self.joystick.get_axis(2))
                    ry = float(self.joystick.get_axis(3))
                if n_axes >= 6:
                    l2 = max(0.0, (float(self.joystick.get_axis(4)) + 1.0) * 0.5)
                    r2 = max(0.0, (float(self.joystick.get_axis(5)) + 1.0) * 0.5)
            except Exception:
                pass
        return lx, ly, rx, ry, l2, r2

    def _read_dpad(self) -> Tuple[float, float]:
        """Return D-Pad `(dx, dy)` in `{-1, 0, +1}`."""
        dx = dy = 0.0
        if self.sdl_ctrl is not None:
            try:
                if self.sdl_ctrl.get_button(11):  # DPAD_UP
                    dy += 1.0
                if self.sdl_ctrl.get_button(12):  # DPAD_DOWN
                    dy -= 1.0
                if self.sdl_ctrl.get_button(13):  # DPAD_LEFT
                    dx -= 1.0
                if self.sdl_ctrl.get_button(14):  # DPAD_RIGHT
                    dx += 1.0
                if dx != 0.0 or dy != 0.0:
                    return dx, dy
            except Exception:
                pass

        if self.joystick is not None:
            try:
                if self.joystick.get_numhats() >= 1:
                    hx, hy = self.joystick.get_hat(0)
                    return float(hx), float(hy)
            except Exception:
                pass
        return 0.0, 0.0

    def get_pan_axes(self, dt: float = 1.0 / 60.0) -> Tuple[float, float]:
        """
        Return continuous `(yaw_input, pitch_input)` scaled by sensitivity & stick travel:
          - `yaw_input`:   negative = Left (`S` / Left), positive = Right (`D` / Right)
          - `pitch_input`: positive = Up (`L` / Up),     negative = Down (`,` / Down)
        """
        keys = pygame.key.get_pressed()
        kb_yaw = 0.0
        kb_pitch = 0.0

        # Authentic BBC Micro S (left) / D (right) + Arrow keys
        if keys[pygame.K_s] or keys[pygame.K_LEFT]:
            kb_yaw -= 1.0
        if keys[pygame.K_d] or keys[pygame.K_RIGHT]:
            kb_yaw += 1.0

        # Authentic BBC Micro L (up) / , (down) + Arrow keys
        if keys[pygame.K_l] or keys[pygame.K_UP]:
            kb_pitch += 1.0
        if keys[pygame.K_COMMA] or keys[pygame.K_DOWN]:
            kb_pitch -= 1.0

        # Smooth keyboard hold-duration ramp: short taps move at 35% speed for fine tile aiming,
        # ramping smoothly to 100% over 0.24 seconds when held down.
        if kb_yaw != 0.0:
            self._key_hold_yaw = min(0.24, self._key_hold_yaw + dt)
            ramp_yaw = 0.35 + 0.65 * (self._key_hold_yaw / 0.24)
        else:
            self._key_hold_yaw = 0.0
            ramp_yaw = 0.0

        if kb_pitch != 0.0:
            self._key_hold_pitch = min(0.24, self._key_hold_pitch + dt)
            ramp_pitch = 0.35 + 0.65 * (self._key_hold_pitch / 0.24)
        else:
            self._key_hold_pitch = 0.0
            ramp_pitch = 0.0

        # Holding SHIFT engages a 0.32x fine-aim precision clutch on keyboard
        shift_held = bool(keys[pygame.K_LSHIFT] or keys[pygame.K_RSHIFT])
        kb_clutch = 0.32 if shift_held else 1.0

        yaw = kb_yaw * ramp_yaw * kb_clutch * self.aim_sensitivity
        pitch = kb_pitch * ramp_pitch * kb_clutch * self.aim_sensitivity

        # Analog Gamepad Left & Right Sticks (speed proportional to stick travel)
        if self.joystick is not None or self.sdl_ctrl is not None:
            lx_raw, ly_raw, rx_raw, ry_raw, l2_trig, r2_trig = self._read_sdl_stick_and_triggers()
            lx, ly = self.apply_proportional_stick_curve(lx_raw, -ly_raw)
            rx, ry = self.apply_proportional_stick_curve(rx_raw, -ry_raw)

            # Combine Left Stick and Right Stick (Right Stick defaults to slightly finer 0.75x precision)
            stick_x = lx if abs(lx) >= abs(rx * 0.75) else (rx * 0.75)
            stick_y = ly if abs(ly) >= abs(ry * 0.75) else (ry * 0.75)

            # L2 / LT trigger acts as proportional fine-aim damper (down to 0.30x);
            # R2 / RT trigger acts as proportional fast-pan boost (up to 1.50x).
            trig_scale = (1.0 - 0.70 * l2_trig) * (1.0 + 0.50 * r2_trig)
            stick_yaw = stick_x * trig_scale * self.aim_sensitivity
            stick_pitch = stick_y * trig_scale * self.aim_sensitivity

            if abs(stick_yaw) > abs(yaw):
                yaw = stick_yaw
            if abs(stick_pitch) > abs(pitch):
                pitch = stick_pitch

            # D-Pad provides gentle 0.40x precision nudge
            dpad_x, dpad_y = self._read_dpad()
            if dpad_x != 0.0:
                yaw = dpad_x * 0.40 * self.aim_sensitivity
            if dpad_y != 0.0:
                pitch = dpad_y * 0.40 * self.aim_sensitivity

        return max(-2.0, min(2.0, yaw)), max(-2.0, min(2.0, pitch))

    # ------------------------------------------------------------------------
    # Discrete Gamepad Action Polling (DualShock / DualSense / Xbox)
    # ------------------------------------------------------------------------

    def _sdl_btn(self, idx: int) -> bool:
        if self.sdl_ctrl is None:
            return False
        try:
            return bool(self.sdl_ctrl.get_button(idx))
        except Exception:
            return False

    def _joy_btn(self, idx: int) -> bool:
        if self.joystick is None:
            return False
        try:
            if idx < self.joystick.get_numbuttons():
                return bool(self.joystick.get_button(idx))
        except Exception:
            pass
        return False

    def poll_gamepad_actions(self) -> List[str]:
        """
        Poll SDL2 GameController / Joystick buttons and return a list of edge-triggered
        semantic actions pressed on this frame:
          - `"sights"`     : Cross (PS) / A (Xbox)
          - `"boulder"`    : Circle (PS) / B (Xbox)
          - `"absorb"`     : Square (PS) / X (Xbox)
          - `"robot"`      : Triangle (PS) / Y (Xbox)
          - `"tree"`       : Create/Share (PS) / View/Back (Xbox)
          - `"transfer"`   : L1 (PS) / LB (Xbox)
          - `"hyperspace"` : R1 (PS) / RB (Xbox)
          - `"uturn"`      : Touchpad Click, R3 (Right Stick Click), L3 (Left Stick Click), or Mute/PS Button
          - `"pause"`      : Options (PS) / Menu/Start (Xbox)
        """
        pressed_actions: List[str] = []
        current: Dict[str, bool] = {}

        if self.sdl_ctrl is not None:
            # Standard SDL_GameControllerButton indices:
            # 0:A/Cross, 1:B/Circle, 2:X/Square, 3:Y/Triangle,
            # 4:Back/Create/Share, 5:Guide/PS, 6:Start/Options,
            # 7:LeftStick(L3), 8:RightStick(R3),
            # 9:LeftShoulder(L1/LB), 10:RightShoulder(R1/RB),
            # 15:Misc1(DualSense Mute), 20:Touchpad Click
            current["sights"] = self._sdl_btn(0)
            current["boulder"] = self._sdl_btn(1)
            current["absorb"] = self._sdl_btn(2)
            current["robot"] = self._sdl_btn(3)
            current["tree"] = self._sdl_btn(4)
            current["pause"] = self._sdl_btn(6)
            current["uturn"] = (
                self._sdl_btn(7)
                or self._sdl_btn(8)
                or self._sdl_btn(5)
                or self._sdl_btn(15)
                or self._sdl_btn(20)
                or self._joy_btn(7)
                or self._joy_btn(8)
                or self._joy_btn(13)
                or self._joy_btn(15)
                or self._joy_btn(20)
            )
            current["transfer"] = self._sdl_btn(9)
            current["hyperspace"] = self._sdl_btn(10)
        elif self.joystick is not None:
            current["sights"] = self._joy_btn(0)
            current["boulder"] = self._joy_btn(1)
            current["absorb"] = self._joy_btn(2)
            current["robot"] = self._joy_btn(3)
            current["tree"] = self._joy_btn(4) or self._joy_btn(8)
            current["transfer"] = self._joy_btn(9) or self._joy_btn(4)
            current["hyperspace"] = self._joy_btn(10) or self._joy_btn(5)
            current["uturn"] = (
                self._joy_btn(7)
                or self._joy_btn(8)
                or self._joy_btn(11)
                or self._joy_btn(13)
                or self._joy_btn(15)
                or self._joy_btn(20)
            )
            current["pause"] = self._joy_btn(6)

        for act, is_down in current.items():
            was_down = self._prev_buttons.get(act, False)
            if is_down and not was_down:
                pressed_actions.append(act)
        self._prev_buttons = current
        return pressed_actions

    def rumble(self, low_freq: float = 0.4, high_freq: float = 0.6, duration_ms: int = 120) -> None:
        if self.joystick is not None:
            try:
                if hasattr(self.joystick, "rumble"):
                    self.joystick.rumble(low_freq, high_freq, duration_ms)
            except Exception:
                pass

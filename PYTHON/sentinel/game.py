"""
Top-Level Game Controller & State Machine for Acornsoft THE SENTINEL (1986).

Manages:
  - State machine: TITLE -> SECRET_CODE -> PREVIEW -> PLAYING -> OUTCOME -> LAB
  - Persistent records in `../SAVES/sentinel_records.json` (unlocked secret codes,
    highest landscape reached, total landscapes conquered, preferred aim sensitivity)
  - BBC Model B Keyboard, 12-Button Function Key Strip (`F1`..`F12`), and
    DualShock / DualSense / Xbox Controller events with proportional stick travel
  - Dual Sound Engine switching (`BBC 86` SN76489 vs. `HI-RES` modern ambient synth)
"""

from __future__ import annotations
import json
from pathlib import Path
from typing import Any, Dict, Optional
import pygame

from .controller import SentinelController
from .font import BBCFont
from .gameplay import SentinelGameplay
from .icon import create_app_icon_surface
from .key_strip import BBCKeyStrip
from .landscape import (
    LANDSCAPE_0000_SECRET_CODE,
    ObjectType,
    get_landscape_secret_code,
    verify_secret_code,
)
from .renderer import VIEWPORT_H, WINDOW_H, WINDOW_W, SentinelRenderer
from .sound import SentinelSound


class GameState:
    TITLE = "TITLE"
    SECRET_CODE = "SECRET_CODE"
    PREVIEW = "PREVIEW"
    PLAYING = "PLAYING"
    OUTCOME = "OUTCOME"
    LAB = "LAB"


class SentinelGame:
    """Top-level application coordinator for The Sentinel."""

    def __init__(self, headless: bool = False) -> None:
        self.headless = headless
        if headless:
            import os
            os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
            os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
        if not pygame.get_init():
            pygame.init()

        # Set macOS Dock / Taskbar icon before and after window creation
        try:
            icon_surf = create_app_icon_surface(256)
            pygame.display.set_icon(icon_surf)
        except Exception:
            icon_surf = None

        flags = pygame.SHOWN if not headless else 0
        self.screen = pygame.display.set_mode((WINDOW_W, WINDOW_H), flags)
        pygame.display.set_caption("Acornsoft THE SENTINEL (1986 BBC Micro Model B)")
        if icon_surf is not None:
            try:
                pygame.display.set_icon(icon_surf)
            except Exception:
                pass

        self.clock = pygame.time.Clock()
        self.font = BBCFont()
        self.renderer = SentinelRenderer(self.font)
        self.sound = SentinelSound(enabled=not headless, modern_mode=self.renderer.hires_mode)
        self.controller = SentinelController()
        self.key_strip = BBCKeyStrip(WINDOW_W, VIEWPORT_H)

        # Persistent records in shared SAVES/sentinel_records.json
        self.saves_dir = Path(__file__).resolve().parent.parent.parent / "SAVES"
        self.records_path = self.saves_dir / "sentinel_records.json"
        self.highest_landscape: int = 0
        self.conquered_count: int = 0
        self.unlocked_codes: Dict[str, str] = {"0000": LANDSCAPE_0000_SECRET_CODE}
        self._load_records()
        self.renderer.aim_sensitivity_pct = self.controller.sensitivity_percent

        # State & active landscape simulation
        self.state: str = GameState.TITLE
        self.return_state_from_lab: str = GameState.TITLE
        self.authentic_fps: bool = False
        self.training_mode: bool = False
        self.paused: bool = False
        self.running: bool = True

        self.selected_landscape: int = 0
        self.sim: SentinelGameplay = SentinelGameplay(
            0, authentic_fps=self.authentic_fps, training_mode=self.training_mode
        )

        # Secret code entry buffer
        self.landscape_input: str = "0000"
        self.code_input: str = LANDSCAPE_0000_SECRET_CODE
        self.editing_field: int = 0  # 0 = 4-digit landscape, 1 = 8-digit code
        self.code_error_msg: str = ""

        # Turntable animation angles
        self.turntable_yaw: float = 0.0
        self.lab_obj_type: ObjectType = ObjectType.SENTINEL

    # ------------------------------------------------------------------------
    # Persistent Save Records (`SAVES/sentinel_records.json`)
    # ------------------------------------------------------------------------

    def _load_records(self) -> None:
        try:
            if self.records_path.exists():
                data = json.loads(self.records_path.read_text(encoding="utf-8"))
                self.highest_landscape = int(data.get("highest_landscape", 0))
                self.conquered_count = int(data.get("conquered_count", 0))
                codes = data.get("unlocked_codes", {})
                if isinstance(codes, dict):
                    self.unlocked_codes.update({str(k): str(v) for k, v in codes.items()})
                if "aim_sensitivity" in data:
                    self.controller.set_sensitivity(float(data["aim_sensitivity"]))
        except Exception:
            pass

    def _save_records(self) -> None:
        try:
            self.saves_dir.mkdir(parents=True, exist_ok=True)
            payload: Dict[str, Any] = {
                "highest_landscape": self.highest_landscape,
                "conquered_count": self.conquered_count,
                "unlocked_codes": self.unlocked_codes,
                "aim_sensitivity": self.controller.aim_sensitivity,
            }
            self.records_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        except Exception:
            pass

    # ------------------------------------------------------------------------
    # Aiming Sensitivity & Renderer Mode Helpers
    # ------------------------------------------------------------------------

    def change_aim_sensitivity(self, delta_steps: int) -> None:
        self.controller.adjust_sensitivity(delta_steps)
        self.renderer.aim_sensitivity_pct = self.controller.sensitivity_percent
        self.sim.set_status(f"AIM SENSITIVITY: {self.controller.sensitivity_label}", 2.2)
        self._save_records()
        self.sound.play("sights")

    def set_hires_mode(self, hires: bool) -> None:
        self.renderer.hires_mode = hires
        self.sound.modern_mode = hires

    def toggle_training_mode(self) -> bool:
        self.training_mode = not self.training_mode
        self.renderer.training_mode = self.training_mode
        self.sim.set_training_mode(self.training_mode)
        self.sound.play("sights")
        return self.training_mode

    # ------------------------------------------------------------------------
    # Function Key & Action Dispatch
    # ------------------------------------------------------------------------

    def trigger_function_key(self, f_num: int) -> None:
        """Execute BBC red function key `F1`..`F12` (`F10` cleared, `F11` Training Mode)."""
        if f_num == 1:
            # Start / Reset Landscape 0000
            self.start_landscape(0)
        elif f_num == 2:
            # Open Secret Code Entry screen
            self.open_secret_code_screen()
        elif f_num == 3:
            # Toggle 6502 Algorithm Experiment Lab
            if self.state == GameState.LAB:
                self.state = self.return_state_from_lab
            else:
                self.return_state_from_lab = self.state
                self.state = GameState.LAB
        elif f_num == 4:
            self.sound.toggle()
        elif f_num == 5:
            self.authentic_fps = not self.authentic_fps
            self.sim.authentic_fps = self.authentic_fps
        elif f_num == 6:
            if self.state == GameState.PLAYING:
                self.sim.toggle_sights()
        elif f_num == 7:
            if self.state == GameState.PLAYING:
                self.sim.action_absorb()
        elif f_num == 8:
            if self.state == GameState.PLAYING:
                self.sim.action_transfer()
        elif f_num == 9:
            if self.state == GameState.PLAYING:
                self.sim.action_hyperspace()
        elif f_num == 10:
            # F10 is cleared on the function key strip
            pass
        elif f_num == 11:
            self.toggle_training_mode()
        elif f_num == 12:
            new_mode = self.renderer.toggle_renderer_mode()
            self.sound.modern_mode = new_mode

    def start_landscape(self, landscape_num: int) -> None:
        self.selected_landscape = int(landscape_num) % 10000
        self.sim.training_mode = self.training_mode
        self.sim.load_landscape(self.selected_landscape)
        if not self.training_mode:
            self.unlocked_codes[f"{self.selected_landscape:04d}"] = self.sim.landscape.secret_code
            if self.selected_landscape > self.highest_landscape:
                self.highest_landscape = self.selected_landscape
            self._save_records()
        self.paused = False
        self.state = GameState.PREVIEW

    def open_secret_code_screen(self) -> None:
        self.landscape_input = f"{self.selected_landscape:04d}"
        self.code_input = get_landscape_secret_code(self.selected_landscape)
        self.editing_field = 0
        self.code_error_msg = ""
        self.state = GameState.SECRET_CODE

    # ------------------------------------------------------------------------
    # Event Handling
    # ------------------------------------------------------------------------

    def handle_event(self, event: pygame.event.Event) -> None:
        if event.type == pygame.QUIT:
            self.running = False
            return

        if event.type in (pygame.JOYDEVICEADDED, pygame.JOYDEVICEREMOVED):
            self.controller.refresh_joysticks()
            return

        if hasattr(pygame, "CONTROLLERTOUCHPADDOWN") and event.type == pygame.CONTROLLERTOUCHPADDOWN:
            self._dispatch_gamepad_action("uturn")
            return

        if event.type == pygame.MOUSEBUTTONDOWN and event.button == 1:
            f_hit = self.key_strip.hit_test(event.pos)
            if f_hit is not None:
                self.trigger_function_key(f_hit)
                return

        if event.type == pygame.KEYDOWN:
            # Function keys F1..F12
            f_key_map = {
                pygame.K_F1: 1,
                pygame.K_F2: 2,
                pygame.K_F3: 3,
                pygame.K_F4: 4,
                pygame.K_F5: 5,
                pygame.K_F6: 6,
                pygame.K_F7: 7,
                pygame.K_F8: 8,
                pygame.K_F9: 9,
                pygame.K_F10: 10,
                pygame.K_F11: 11,
                pygame.K_F12: 12,
            }
            if event.key in f_key_map:
                self.trigger_function_key(f_key_map[event.key])
                return

            # Aiming Sensitivity keys: - / = and [ / ] (available in all non-typing states)
            if self.state != GameState.SECRET_CODE:
                if event.key in (pygame.K_MINUS, pygame.K_LEFTBRACKET, pygame.K_KP_MINUS):
                    self.change_aim_sensitivity(-1)
                    return
                if event.key in (pygame.K_EQUALS, pygame.K_PLUS, pygame.K_RIGHTBRACKET, pygame.K_KP_PLUS):
                    self.change_aim_sensitivity(+1)
                    return

            if self.state == GameState.TITLE:
                self._handle_title_keydown(event)
            elif self.state == GameState.SECRET_CODE:
                self._handle_secret_code_keydown(event)
            elif self.state == GameState.PREVIEW:
                if event.key in (pygame.K_SPACE, pygame.K_RETURN):
                    self.state = GameState.PLAYING
                    self.sound.play("transfer")
                elif event.key == pygame.K_ESCAPE:
                    self.state = GameState.TITLE
            elif self.state == GameState.PLAYING:
                self._handle_playing_keydown(event)
            elif self.state == GameState.OUTCOME:
                self._handle_outcome_keydown(event)
            elif self.state == GameState.LAB:
                self._handle_lab_keydown(event)

    def _handle_title_keydown(self, event: pygame.event.Event) -> None:
        if event.key in (pygame.K_SPACE, pygame.K_RETURN):
            self.start_landscape(self.selected_landscape)
        elif event.key == pygame.K_c:
            self.open_secret_code_screen()
        elif event.key == pygame.K_ESCAPE:
            self.running = False

    def _handle_secret_code_keydown(self, event: pygame.event.Event) -> None:
        if event.key == pygame.K_ESCAPE:
            self.state = GameState.TITLE
            return
        if event.key == pygame.K_TAB:
            # Auto-fill valid secret code for currently typed landscape number
            num = int(self.landscape_input) if self.landscape_input.isdigit() else 0
            self.landscape_input = f"{num:04d}"
            self.code_input = get_landscape_secret_code(num)
            self.editing_field = 1
            self.code_error_msg = ""
            return
        if event.key in (pygame.K_UP, pygame.K_DOWN):
            self.editing_field = 1 - self.editing_field
            return
        if event.key == pygame.K_BACKSPACE:
            if self.editing_field == 0:
                self.landscape_input = self.landscape_input[:-1]
            else:
                self.code_input = self.code_input[:-1]
            return
        if event.key == pygame.K_RETURN:
            if self.editing_field == 0 and len(self.landscape_input) > 0:
                num = int(self.landscape_input) if self.landscape_input.isdigit() else 0
                self.landscape_input = f"{num:04d}"
                if len(self.code_input) == 8 and verify_secret_code(num, self.code_input):
                    self.start_landscape(num)
                else:
                    self.editing_field = 1
                return
            num = int(self.landscape_input) if self.landscape_input.isdigit() else 0
            if verify_secret_code(num, self.code_input):
                self.start_landscape(num)
            else:
                self.code_error_msg = "INVALID SECRET CODE FOR LANDSCAPE!"
                self.sound.play("error")
            return

        if event.unicode and event.unicode.isdigit():
            if self.editing_field == 0:
                if len(self.landscape_input) >= 4:
                    self.landscape_input = ""
                self.landscape_input += event.unicode
                if len(self.landscape_input) == 4:
                    num = int(self.landscape_input)
                    # Auto-populate known code if already unlocked
                    if f"{num:04d}" in self.unlocked_codes:
                        self.code_input = self.unlocked_codes[f"{num:04d}"]
                    self.editing_field = 1
            else:
                if len(self.code_input) >= 8:
                    self.code_input = ""
                self.code_input += event.unicode

    def _handle_playing_keydown(self, event: pygame.event.Event) -> None:
        if event.key == pygame.K_ESCAPE:
            self.state = GameState.TITLE
            return
        if event.key == pygame.K_p:
            self.paused = not self.paused
            return
        if self.paused:
            if event.key == pygame.K_SPACE:
                self.paused = False
            return

        if event.key == pygame.K_SPACE:
            self.sim.toggle_sights()
        elif event.key == pygame.K_u:
            self.sim.u_turn()
        elif event.key == pygame.K_a:
            self.sim.action_absorb()
        elif event.key == pygame.K_t:
            self.sim.action_create(ObjectType.TREE)
        elif event.key == pygame.K_b:
            self.sim.action_create(ObjectType.BOULDER)
        elif event.key == pygame.K_r:
            self.sim.action_create(ObjectType.ROBOT)
        elif event.key == pygame.K_q:
            self.sim.action_transfer()
        elif event.key == pygame.K_h:
            self.sim.action_hyperspace()

    def _handle_outcome_keydown(self, event: pygame.event.Event) -> None:
        if event.key in (pygame.K_SPACE, pygame.K_RETURN):
            if self.sim.level_won:
                self.start_landscape(self.sim.next_landscape_num)
            else:
                self.start_landscape(self.sim.landscape.landscape_num)
        elif event.key == pygame.K_ESCAPE:
            self.state = GameState.TITLE

    def _handle_lab_keydown(self, event: pygame.event.Event) -> None:
        if event.key == pygame.K_ESCAPE:
            self.state = self.return_state_from_lab
        elif pygame.K_1 <= event.key <= pygame.K_7:
            idx = event.key - pygame.K_1
            self.lab_obj_type = ObjectType(idx)
        elif event.key == pygame.K_n:
            nxt = (self.sim.landscape.landscape_num + 1) % 10000
            self.sim.load_landscape(nxt)
        elif event.key == pygame.K_p:
            prv = (self.sim.landscape.landscape_num - 1) % 10000
            self.sim.load_landscape(prv)

    def _dispatch_gamepad_action(self, action: str) -> None:
        """Dispatch semantic gamepad action from DualShock / DualSense / Xbox controller."""
        if self.state in (GameState.TITLE, GameState.PREVIEW, GameState.OUTCOME):
            if action in ("sights", "pause"):
                if self.state == GameState.TITLE:
                    self.start_landscape(self.selected_landscape)
                elif self.state == GameState.PREVIEW:
                    self.state = GameState.PLAYING
                    self.sound.play("transfer")
                elif self.state == GameState.OUTCOME:
                    if self.sim.level_won:
                        self.start_landscape(self.sim.next_landscape_num)
                    else:
                        self.start_landscape(self.sim.landscape.landscape_num)
            return

        if self.state == GameState.PLAYING:
            if action == "pause":
                self.paused = not self.paused
                return
            if self.paused:
                if action == "sights":
                    self.paused = False
                return

            if action == "sights":
                self.sim.toggle_sights()
            elif action == "boulder":
                self.sim.action_create(ObjectType.BOULDER)
            elif action == "absorb":
                self.sim.action_absorb()
            elif action == "robot":
                self.sim.action_create(ObjectType.ROBOT)
            elif action == "tree":
                self.sim.action_create(ObjectType.TREE)
            elif action == "transfer":
                self.sim.action_transfer()
            elif action == "hyperspace":
                self.sim.action_hyperspace()
            elif action == "uturn":
                self.sim.u_turn()

    # ------------------------------------------------------------------------
    # Frame Step & Render Loop
    # ------------------------------------------------------------------------

    def step_frame(self, dt: float) -> None:
        """Advance one simulation & animation frame by `dt` seconds."""
        self.turntable_yaw = (self.turntable_yaw + 26.0 * dt) % 256.0
        self.sound.modern_mode = self.renderer.hires_mode

        for gp_act in self.controller.poll_gamepad_actions():
            self._dispatch_gamepad_action(gp_act)

        if self.state == GameState.PLAYING and not self.paused:
            yaw_in, pitch_in = self.controller.get_pan_axes(dt)
            self.sim.pan_or_move_sights(yaw_in, pitch_in, dt)
            self.sim.update(dt)
            self.sound.flush_events(self.sim.sound_events)

            if self.sim.level_won:
                self.selected_landscape = self.sim.next_landscape_num
                if not self.training_mode and not self.sim.used_training_on_level:
                    self.conquered_count += 1
                    next_str = f"{self.sim.next_landscape_num:04d}"
                    self.unlocked_codes[next_str] = self.sim.next_secret_code
                    if self.sim.next_landscape_num > self.highest_landscape:
                        self.highest_landscape = self.sim.next_landscape_num
                    self._save_records()
                self.state = GameState.OUTCOME
            elif self.sim.game_over:
                self.controller.rumble(0.8, 0.9, 300)
                self.state = GameState.OUTCOME

    def render_frame(self) -> None:
        """Render the active state + bottom 12-button BBC function key strip."""
        if self.state == GameState.TITLE:
            code = get_landscape_secret_code(self.selected_landscape)
            self.renderer.render_title_screen(
                self.screen,
                self.selected_landscape,
                code,
                self.turntable_yaw,
                self.highest_landscape,
                self.conquered_count,
                self.controller.controller_name,
            )
        elif self.state == GameState.SECRET_CODE:
            num = int(self.landscape_input) if self.landscape_input.isdigit() else 0
            hint = get_landscape_secret_code(num)
            self.renderer.render_secret_code_screen(
                self.screen,
                self.landscape_input,
                self.code_input,
                self.editing_field,
                self.code_error_msg,
                hint,
            )
        elif self.state == GameState.PREVIEW:
            self.renderer.render_preview_screen(self.screen, self.sim)
        elif self.state == GameState.PLAYING:
            self.renderer.render_gameplay(self.screen, self.sim, paused=self.paused)
        elif self.state == GameState.OUTCOME:
            self.renderer.render_victory_or_gameover(self.screen, self.sim)
        elif self.state == GameState.LAB:
            self.renderer.render_lab_screen(self.screen, self.sim, self.lab_obj_type, self.turntable_yaw)

        status_map = {
            "f1": "RESET",
            "f2": f"L:{self.selected_landscape:04d}",
            "f3": "ACTIVE" if self.state == GameState.LAB else "OPEN",
            "sound": "ON" if self.sound.enabled else "OFF",
            "fps": "12.5Hz" if self.authentic_fps else "60 FPS",
            "sights": "ON" if self.sim.sights_visible else "OFF",
            "absorb": f"E:{self.sim.player_energy:02d}",
            "transfer": f"A:{int(self.sim.player_standing_altitude)}",
            "hyperspace": "-3 E",
            "training": "ON" if self.training_mode else "OFF",
            "renderer": "HI-RES" if self.renderer.hires_mode else "BBC 86",
        }
        mouse_pos: Optional[tuple] = pygame.mouse.get_pos() if not self.headless else None
        self.key_strip.draw(self.screen, self.font, status_map, mouse_pos=mouse_pos)
        pygame.display.flip()

    def run(self) -> None:
        """Main loop."""
        while self.running:
            target_fps = 12.5 if self.authentic_fps else 60.0
            dt = self.clock.tick(target_fps) / 1000.0
            dt = min(dt, 0.12)

            for event in pygame.event.get():
                self.handle_event(event)

            self.step_frame(dt)
            self.render_frame()

        pygame.quit()

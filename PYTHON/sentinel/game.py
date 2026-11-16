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
import ctypes
import json
from pathlib import Path
import sys
import time
from typing import Any, Dict, Optional, Tuple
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


class _SDL_WindowEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_uint32),
        ("timestamp", ctypes.c_uint32),
        ("windowID", ctypes.c_uint32),
        ("event", ctypes.c_uint8),
        ("padding1", ctypes.c_uint8),
        ("padding2", ctypes.c_uint8),
        ("padding3", ctypes.c_uint8),
        ("data1", ctypes.c_int32),
        ("data2", ctypes.c_int32),
    ]


class _CGSize(ctypes.Structure):
    _fields_ = [("width", ctypes.c_double), ("height", ctypes.c_double)]


class _WinRECT(ctypes.Structure):
    _fields_ = [
        ("left", ctypes.c_long),
        ("top", ctypes.c_long),
        ("right", ctypes.c_long),
        ("bottom", ctypes.c_long),
    ]


class GameState:
    TITLE = "TITLE"
    SECRET_CODE = "SECRET_CODE"
    PREVIEW = "PREVIEW"
    PLAYING = "PLAYING"
    OUTCOME = "OUTCOME"
    LAB = "LAB"


class SentinelGame:
    """Top-level application coordinator for The Sentinel."""

    ASPECT_RATIO: float = WINDOW_W / float(WINDOW_H)
    MIN_WINDOW_W: int = 512
    MIN_WINDOW_H: int = 528

    def __init__(self, headless: bool = False) -> None:
        self.headless = headless
        if headless:
            import os
            os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
            os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
        elif sys.platform == "win32":
            try:
                ctypes.windll.user32.SetProcessDPIAware()
            except Exception:
                pass

        if not pygame.get_init():
            pygame.init()

        # Set macOS Dock / Windows Taskbar icon before and after window creation
        try:
            self._icon_surf: Optional[pygame.Surface] = create_app_icon_surface(256)
            pygame.display.set_icon(self._icon_surf)
        except Exception:
            self._icon_surf = None

        self.fullscreen: bool = False
        self._windowed_size: Tuple[int, int] = (WINDOW_W, WINDOW_H)
        self._display_rect: pygame.Rect = pygame.Rect(0, 0, WINDOW_W, WINDOW_H)
        self._in_live_resize: bool = False
        self._last_live_render_time: float = 0.0
        self._sdl_watch_cb: Any = None
        self._win32_wndproc_cb: Any = None
        self._win32_prev_wndproc: Optional[int] = None

        flags = (pygame.SHOWN | pygame.RESIZABLE) if not headless else 0
        self.screen = pygame.display.set_mode((WINDOW_W, WINDOW_H), flags)
        self.canvas = pygame.Surface((WINDOW_W, WINDOW_H), depth=32)
        pygame.display.set_caption("Acornsoft THE SENTINEL (1986 BBC Micro Model B)")
        if self._icon_surf is not None:
            try:
                pygame.display.set_icon(self._icon_surf)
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

        if not headless:
            self._apply_native_aspect_ratio_lock()
            self._install_live_resize_event_watch()

    # ------------------------------------------------------------------------
    # Window Aspect-Ratio Locking, Live Drag Resize & Full Screen (`F10`)
    # ------------------------------------------------------------------------

    @classmethod
    def compute_aspect_locked_size(
        cls,
        width: int,
        height: int,
        prev_size: Optional[Tuple[int, int]] = None,
    ) -> Tuple[int, int]:
        """
        Compute `(locked_w, locked_h)` that preserves the exact `WINDOW_W : WINDOW_H`
        aspect ratio (`1024 : 1056`) and respects `(MIN_WINDOW_W, MIN_WINDOW_H)`.
        """
        w = max(cls.MIN_WINDOW_W, int(width))
        h = max(cls.MIN_WINDOW_H, int(height))
        if prev_size is not None:
            dw = abs(w - prev_size[0])
            dh = abs(h - prev_size[1])
            if dw >= dh:
                h = max(cls.MIN_WINDOW_H, int(round(w / cls.ASPECT_RATIO)))
                w = max(cls.MIN_WINDOW_W, int(round(h * cls.ASPECT_RATIO)))
            else:
                w = max(cls.MIN_WINDOW_W, int(round(h * cls.ASPECT_RATIO)))
                h = max(cls.MIN_WINDOW_H, int(round(w / cls.ASPECT_RATIO)))
        else:
            h = max(cls.MIN_WINDOW_H, int(round(w / cls.ASPECT_RATIO)))
            w = max(cls.MIN_WINDOW_W, int(round(h * cls.ASPECT_RATIO)))
        return (w, h)

    def _apply_native_aspect_ratio_lock(self) -> None:
        """
        Lock the OS window frame to the exact `WINDOW_W : WINDOW_H` aspect ratio
        during live border/corner dragging on both macOS (Cocoa `NSWindow`) and
        Windows (Win32 `WM_SIZING` + SDL2 minimum size).
        """
        if self.headless or self.fullscreen:
            return

        # 1. Set cross-platform minimum window size via pygame._sdl2.video.Window
        try:
            from pygame._sdl2 import video as sdl_video
            sdl_win = sdl_video.Window.from_display_module()
            sdl_win.minimum_size = (self.MIN_WINDOW_W, self.MIN_WINDOW_H)
        except Exception:
            pass

        # 2. On macOS, set `[nsWindow setContentAspectRatio:CGSize(1024, 1056)]`
        #    so macOS WindowServer constrains the window frame in real time while dragging
        if sys.platform == "darwin":
            try:
                objc = ctypes.cdll.LoadLibrary("/usr/lib/libobjc.A.dylib")
                objc.objc_getClass.restype = ctypes.c_void_p
                objc.objc_getClass.argtypes = [ctypes.c_char_p]
                objc.sel_registerName.restype = ctypes.c_void_p
                objc.sel_registerName.argtypes = [ctypes.c_char_p]

                msg_id = ctypes.CFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p)(
                    ("objc_msgSend", objc)
                )
                msg_uint = ctypes.CFUNCTYPE(ctypes.c_ulong, ctypes.c_void_p, ctypes.c_void_p)(
                    ("objc_msgSend", objc)
                )
                msg_idx = ctypes.CFUNCTYPE(
                    ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong
                )(("objc_msgSend", objc))
                msg_size = ctypes.CFUNCTYPE(None, ctypes.c_void_p, ctypes.c_void_p, _CGSize)(
                    ("objc_msgSend", objc)
                )

                ns_app = msg_id(
                    objc.objc_getClass(b"NSApplication"),
                    objc.sel_registerName(b"sharedApplication"),
                )
                if ns_app:
                    windows = msg_id(ns_app, objc.sel_registerName(b"windows"))
                    if windows:
                        count = msg_uint(windows, objc.sel_registerName(b"count"))
                        sel_aspect = objc.sel_registerName(b"setContentAspectRatio:")
                        sel_min = objc.sel_registerName(b"setContentMinSize:")
                        aspect_sz = _CGSize(float(WINDOW_W), float(WINDOW_H))
                        min_sz = _CGSize(float(self.MIN_WINDOW_W), float(self.MIN_WINDOW_H))
                        for idx in range(count):
                            ns_win = msg_idx(windows, objc.sel_registerName(b"objectAtIndex:"), idx)
                            if ns_win:
                                msg_size(ns_win, sel_min, min_sz)
                                msg_size(ns_win, sel_aspect, aspect_sz)
            except Exception:
                pass

        # 3. On Windows, subclass `WM_SIZING` (0x0214) so the drag rectangle stays locked to aspect ratio
        elif sys.platform == "win32" and self._win32_wndproc_cb is None:
            try:
                wm_info = pygame.display.get_wm_info()
                hwnd = wm_info.get("window")
                if hwnd:
                    user32 = ctypes.windll.user32
                    GWL_WNDPROC = -4
                    WM_SIZING = 0x0214
                    WNDPROC_TYPE = ctypes.WINFUNCTYPE(
                        ctypes.c_ssize_t,
                        ctypes.c_void_p,
                        ctypes.c_uint,
                        ctypes.c_size_t,
                        ctypes.c_ssize_t,
                    )
                    set_wndproc = getattr(user32, "SetWindowLongPtrW", user32.SetWindowLongW)
                    call_wndproc = user32.CallWindowProcW
                    call_wndproc.restype = ctypes.c_ssize_t
                    call_wndproc.argtypes = [
                        ctypes.c_void_p,
                        ctypes.c_void_p,
                        ctypes.c_uint,
                        ctypes.c_size_t,
                        ctypes.c_ssize_t,
                    ]

                    def _wndproc(h_wnd: int, msg: int, wparam: int, lparam: int) -> int:
                        if msg == WM_SIZING and not self.fullscreen and lparam:
                            rect = _WinRECT.from_address(lparam)
                            rw = max(self.MIN_WINDOW_W, rect.right - rect.left)
                            rh = max(self.MIN_WINDOW_H, rect.bottom - rect.top)
                            # wparam: 1=Left, 2=Right, 3=Top, 6=Bottom, others=Corners
                            if wparam in (3, 6):
                                rw = int(round(rh * self.ASPECT_RATIO))
                            else:
                                rh = int(round(rw / self.ASPECT_RATIO))
                            if wparam in (1, 4, 7):
                                rect.left = rect.right - rw
                            else:
                                rect.right = rect.left + rw
                            if wparam in (3, 4, 5):
                                rect.top = rect.bottom - rh
                            else:
                                rect.bottom = rect.top + rh
                        return int(call_wndproc(self._win32_prev_wndproc, h_wnd, msg, wparam, lparam))

                    self._win32_wndproc_cb = WNDPROC_TYPE(_wndproc)
                    self._win32_prev_wndproc = set_wndproc(hwnd, GWL_WNDPROC, self._win32_wndproc_cb)
            except Exception:
                pass

    def _install_live_resize_event_watch(self) -> None:
        """
        Register an `SDL_AddEventWatch` callback so that while the user is actively
        dragging the window border (inside the OS modal resize loop), the window
        aspect ratio and 3D scene redraw continuously in real time rather than
        waiting for mouse button release.
        """
        if self.headless or self._sdl_watch_cb is not None:
            return
        try:
            pygame_dir = Path(pygame.__file__).resolve().parent
            sdl_path: Optional[Path] = None
            for pattern in (".dylibs/libSDL2*.dylib", "SDL2.dll", "libSDL2*.so*"):
                matches = list(pygame_dir.glob(pattern))
                if matches:
                    sdl_path = matches[0]
                    break
            if sdl_path is None:
                return

            sdl2 = ctypes.CDLL(str(sdl_path))
            WATCH_FUNC = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.POINTER(_SDL_WindowEvent))

            def _watch_cb(_userdata: ctypes.c_void_p, ev_ptr: Any) -> int:
                if self._in_live_resize or not self.running:
                    return 1
                try:
                    ev = ev_ptr.contents
                    # 0x200 == SDL_WINDOWEVENT; events 3=EXPOSED, 5=RESIZED, 6=SIZE_CHANGED
                    if ev.type == 0x200 and ev.event in (3, 5, 6):
                        now = time.monotonic()
                        if ev.event in (5, 6) and ev.data1 > 0 and ev.data2 > 0:
                            if not self.fullscreen:
                                locked = self.compute_aspect_locked_size(
                                    int(ev.data1), int(ev.data2), self._windowed_size
                                )
                                self._windowed_size = locked
                                if sys.platform != "darwin" and (int(ev.data1), int(ev.data2)) != locked:
                                    try:
                                        from pygame._sdl2 import video as sdl_video
                                        sdl_video.Window.from_display_module().size = locked
                                    except Exception:
                                        pass
                        if now - self._last_live_render_time >= (1.0 / 60.0):
                            self._in_live_resize = True
                            self._last_live_render_time = now
                            surf = pygame.display.get_surface()
                            if surf is not None:
                                self.screen = surf
                            self.render_frame()
                except Exception:
                    pass
                finally:
                    self._in_live_resize = False
                return 1

            self._sdl_watch_cb = WATCH_FUNC(_watch_cb)
            sdl2.SDL_AddEventWatch.argtypes = [WATCH_FUNC, ctypes.c_void_p]
            sdl2.SDL_AddEventWatch.restype = None
            sdl2.SDL_AddEventWatch(self._sdl_watch_cb, None)
        except Exception:
            pass

    def toggle_fullscreen(self) -> bool:
        """Toggle between Full Screen mode and aspect-locked Resizable Windowed mode (`F10`)."""
        self.fullscreen = not self.fullscreen
        if not self.headless:
            try:
                if self.fullscreen:
                    curr = self.screen.get_size()
                    if curr[0] >= self.MIN_WINDOW_W and curr[1] >= self.MIN_WINDOW_H:
                        self._windowed_size = self.compute_aspect_locked_size(curr[0], curr[1])
                    self.screen = pygame.display.set_mode((0, 0), pygame.FULLSCREEN)
                else:
                    self.screen = pygame.display.set_mode(
                        self._windowed_size, pygame.SHOWN | pygame.RESIZABLE
                    )
                    self._apply_native_aspect_ratio_lock()
            except Exception:
                self.fullscreen = False
        label = "FULL SCREEN ON (F10 TO EXIT)" if self.fullscreen else "WINDOWED MODE"
        self.sim.set_status(f"DISPLAY: {label}", 2.2)
        self.sound.play("sights")
        return self.fullscreen

    def window_to_logical_pos(self, pos: Tuple[int, int]) -> Tuple[int, int]:
        """Map a window/fullscreen mouse coordinate `(mx, my)` into `(1024, 1056)` canvas space."""
        rect = self._display_rect
        if rect.width <= 0 or rect.height <= 0:
            return pos
        lx = int((pos[0] - rect.x) * WINDOW_W / float(rect.width))
        ly = int((pos[1] - rect.y) * WINDOW_H / float(rect.height))
        return (lx, ly)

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
        """Execute BBC red function key `F1`..`F12` (`F10` Fullscreen, `F11` Training Mode)."""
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
            self.toggle_fullscreen()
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

        if event.type in (pygame.VIDEORESIZE, getattr(pygame, "WINDOWSIZECHANGED", -1)):
            if not self.headless and not self.fullscreen:
                w = getattr(event, "w", getattr(event, "x", WINDOW_W))
                h = getattr(event, "h", getattr(event, "y", WINDOW_H))
                locked = self.compute_aspect_locked_size(w, h, self._windowed_size)
                self._windowed_size = locked
                surf = pygame.display.get_surface()
                if surf is not None:
                    self.screen = surf
            return

        if event.type in (pygame.JOYDEVICEADDED, pygame.JOYDEVICEREMOVED):
            self.controller.refresh_joysticks()
            return

        if hasattr(pygame, "CONTROLLERTOUCHPADDOWN") and event.type == pygame.CONTROLLERTOUCHPADDOWN:
            self._dispatch_gamepad_action("uturn")
            return

        if event.type == pygame.MOUSEBUTTONDOWN and event.button == 1:
            logical_pos = self.window_to_logical_pos(event.pos)
            f_hit = self.key_strip.hit_test(logical_pos)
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
                self.canvas,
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
                self.canvas,
                self.landscape_input,
                self.code_input,
                self.editing_field,
                self.code_error_msg,
                hint,
            )
        elif self.state == GameState.PREVIEW:
            self.renderer.render_preview_screen(self.canvas, self.sim)
        elif self.state == GameState.PLAYING:
            self.renderer.render_gameplay(self.canvas, self.sim, paused=self.paused)
        elif self.state == GameState.OUTCOME:
            self.renderer.render_victory_or_gameover(self.canvas, self.sim)
        elif self.state == GameState.LAB:
            self.renderer.render_lab_screen(self.canvas, self.sim, self.lab_obj_type, self.turntable_yaw)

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
            "fullscreen": "ON" if self.fullscreen else "WINDOW",
            "training": "ON" if self.training_mode else "OFF",
            "renderer": "HI-RES" if self.renderer.hires_mode else "BBC 86",
        }
        raw_mouse = pygame.mouse.get_pos() if not self.headless else None
        mouse_pos = self.window_to_logical_pos(raw_mouse) if raw_mouse is not None else None
        self.key_strip.draw(self.canvas, self.font, status_map, mouse_pos=mouse_pos)
        self._present_canvas()
        pygame.display.flip()

    def _present_canvas(self) -> None:
        """Scale `self.canvas` (`1024x1056`) cleanly into `self.screen` preserving aspect ratio."""
        surf = pygame.display.get_surface()
        if surf is not None:
            self.screen = surf
        sw, sh = self.screen.get_size()
        if sw == WINDOW_W and sh == WINDOW_H:
            self._display_rect = pygame.Rect(0, 0, WINDOW_W, WINDOW_H)
            self.screen.blit(self.canvas, (0, 0))
            return

        scale = min(sw / float(WINDOW_W), sh / float(WINDOW_H))
        target_w = max(1, int(round(WINDOW_W * scale)))
        target_h = max(1, int(round(WINDOW_H * scale)))
        ox = (sw - target_w) // 2
        oy = (sh - target_h) // 2
        self._display_rect = pygame.Rect(ox, oy, target_w, target_h)

        if ox > 0 or oy > 0:
            self.screen.fill((0, 0, 0))
        scaled = pygame.transform.smoothscale(self.canvas, (target_w, target_h))
        self.screen.blit(scaled, (ox, oy))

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

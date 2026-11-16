"""
Interactive 12-Button BBC Micro Red Function Key Strip (`F1` - `F12`).

Renders the iconic red function keys along the bottom of the 1024x1056 window
(`y = 992..1056`, height = 64px), supporting mouse hover, click activation,
and live status badges for Sound, FPS, Sights, Absorb, Transfer, Hyperspace,
and 1986 BBC Mode 5 vs. Hi-Res Vector/Polygon mode (`F10` and `F11` cleared).
"""

from __future__ import annotations
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple
import pygame

from .font import BBCFont


STRIP_HEIGHT: int = 64


@dataclass
class KeyButton:
    f_index: int        # 1..12
    f_label: str        # "F1".."F12"
    title: str          # Primary action label (empty for cleared keys F10 & F11)
    status_key: str     # Dynamic status lookup key
    rect: pygame.Rect


class BBCKeyStrip:
    """Renders and hit-tests the 12-button BBC Micro red function key strip."""

    BUTTON_SPECS = [
        (1,  "F1",  "LAND 0000",   "f1"),
        (2,  "F2",  "SECRET CODE", "f2"),
        (3,  "F3",  "EXP LAB",     "f3"),
        (4,  "F4",  "SOUND",       "sound"),
        (5,  "F5",  "FRAME RATE",  "fps"),
        (6,  "F6",  "SIGHTS",      "sights"),
        (7,  "F7",  "ABSORB (A)",  "absorb"),
        (8,  "F8",  "TRANSFER(Q)", "transfer"),
        (9,  "F9",  "HYPERSP (H)", "hyperspace"),
        (10, "F10", "FULLSCREEN",  "fullscreen"),
        (11, "F11", "TRAINING",    "training"),
        (12, "F12", "RENDERER",    "renderer"),
    ]

    def __init__(self, window_width: int = 1024, strip_y: int = 992) -> None:
        self.window_width = window_width
        self.strip_y = strip_y
        self.buttons: List[KeyButton] = []
        self._build_layout()

    def _build_layout(self) -> None:
        self.buttons.clear()
        margin_x = 8
        gap = 4
        total_w = self.window_width - 2 * margin_x
        btn_w = (total_w - gap * 11) // 12
        btn_h = STRIP_HEIGHT - 12

        for idx, (f_num, f_lbl, title, s_key) in enumerate(self.BUTTON_SPECS):
            bx = margin_x + idx * (btn_w + gap)
            by = self.strip_y + 6
            self.buttons.append(
                KeyButton(
                    f_index=f_num,
                    f_label=f_lbl,
                    title=title,
                    status_key=s_key,
                    rect=pygame.Rect(bx, by, btn_w, btn_h),
                )
            )

    def hit_test(self, pos: Tuple[int, int]) -> Optional[int]:
        """Return F-key number (`1..12`) if `pos` is inside a key button, else `None`."""
        for btn in self.buttons:
            if btn.rect.collidepoint(pos):
                return btn.f_index
        return None

    def draw(
        self,
        surface: pygame.Surface,
        font: BBCFont,
        status_map: Dict[str, str],
        mouse_pos: Optional[Tuple[int, int]] = None,
    ) -> None:
        """Render the BBC Micro cream/beige keyboard bezel and 12 red function keys."""
        strip_rect = pygame.Rect(0, self.strip_y, self.window_width, STRIP_HEIGHT)
        pygame.draw.rect(surface, (28, 26, 24), strip_rect)
        pygame.draw.line(surface, (110, 98, 82), (0, self.strip_y), (self.window_width, self.strip_y), 2)

        for btn in self.buttons:
            is_active_btn = bool(btn.title)
            hovered = is_active_btn and (mouse_pos is not None and btn.rect.collidepoint(mouse_pos))
            base_col = (218, 52, 34) if hovered else (186, 36, 22)
            top_bevel = (248, 108, 86) if hovered else (225, 76, 56)
            bot_bevel = (112, 16, 10)

            # Outer keycap shadow
            pygame.draw.rect(surface, (12, 10, 10), btn.rect.inflate(2, 2), border_radius=4)
            pygame.draw.rect(surface, base_col, btn.rect, border_radius=4)
            pygame.draw.line(
                surface,
                top_bevel,
                (btn.rect.left + 2, btn.rect.top + 1),
                (btn.rect.right - 2, btn.rect.top + 1),
                2,
            )
            pygame.draw.line(
                surface,
                bot_bevel,
                (btn.rect.left + 2, btn.rect.bottom - 2),
                (btn.rect.right - 2, btn.rect.bottom - 2),
                2,
            )

            cx = btn.rect.centerx
            font.draw_hires_text(
                surface,
                btn.f_label,
                cx,
                btn.rect.top + 4,
                color=(255, 240, 185),
                size=11,
                center=True,
            )
            if btn.title:
                font.draw_hires_text(
                    surface,
                    btn.title,
                    cx,
                    btn.rect.top + 19,
                    color=(255, 255, 255),
                    size=10,
                    center=True,
                )
            if btn.status_key:
                sub_val = status_map.get(btn.status_key, "")
                if sub_val:
                    font.draw_hires_text(
                        surface,
                        sub_val,
                        cx,
                        btn.rect.top + 33,
                        color=(255, 228, 110),
                        size=10,
                        center=True,
                    )

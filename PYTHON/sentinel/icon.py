"""
Procedural App Icon Generator for Acornsoft THE SENTINEL (macOS Dock & Finder .icns).

Renders a crisp 3D Sentinel monolith standing atop its golden Pedestal on a
checkerboard plateau inside a rounded macOS squircle badge.
"""

from __future__ import annotations
from pathlib import Path
from typing import Optional
import pygame


def create_app_icon_surface(size: int = 512) -> pygame.Surface:
    """
    Render a `size x size` RGBA `pygame.Surface` featuring The Sentinel atop its
    Pedestal on a retro-futuristic BBC Micro squircle badge.
    """
    surf = pygame.Surface((size, size), pygame.SRCALPHA, 32)
    surf.fill((0, 0, 0, 0))

    s = size / 512.0
    pad = int(28 * s)
    badge_rect = pygame.Rect(pad, pad, size - 2 * pad, size - 2 * pad)
    radius = int(96 * s)

    # 1. Outer drop shadow & dark midnight-indigo squircle base
    shadow_rect = badge_rect.move(0, int(8 * s))
    pygame.draw.rect(surf, (0, 0, 0, 160), shadow_rect, border_radius=radius)
    pygame.draw.rect(surf, (8, 12, 42, 255), badge_rect, border_radius=radius)

    # 2. Inner horizon glow bands
    inner_rect = badge_rect.inflate(-int(16 * s), -int(16 * s))
    pygame.draw.rect(surf, (14, 22, 68, 255), inner_rect, border_radius=int(84 * s))

    # 3. Perspective checkerboard plateau at the base of the badge
    cx = size // 2
    base_y = int(406 * s)
    plateau_pts = [
        (cx - int(176 * s), base_y),
        (cx - int(96 * s), int(336 * s)),
        (cx + int(96 * s), int(336 * s)),
        (cx + int(176 * s), base_y),
    ]
    pygame.draw.polygon(surf, (0, 165, 185, 255), plateau_pts)
    pygame.draw.polygon(surf, (0, 240, 255, 255), plateau_pts, max(2, int(3 * s)))

    # Checkerboard tiles on the plateau
    tile_left = [
        (cx - int(176 * s), base_y),
        (cx - int(96 * s), int(336 * s)),
        (cx, int(336 * s)),
        (cx, base_y),
    ]
    pygame.draw.polygon(surf, (215, 42, 42, 255), tile_left)
    pygame.draw.line(surf, (8, 12, 42, 255), (cx, int(336 * s)), (cx, base_y), max(2, int(3 * s)))

    # 4. Golden Octagonal Pedestal (Dais)
    ped_bot = int(376 * s)
    ped_top = int(306 * s)
    # Left pedestal facet (Yellow)
    pygame.draw.polygon(
        surf,
        (255, 230, 20, 255),
        [
            (cx - int(112 * s), ped_bot),
            (cx - int(92 * s), ped_top),
            (cx - int(28 * s), ped_top + int(8 * s)),
            (cx - int(34 * s), ped_bot + int(10 * s)),
        ],
    )
    # Center pedestal facet (Red)
    pygame.draw.polygon(
        surf,
        (235, 52, 42, 255),
        [
            (cx - int(34 * s), ped_bot + int(10 * s)),
            (cx - int(28 * s), ped_top + int(8 * s)),
            (cx + int(28 * s), ped_top + int(8 * s)),
            (cx + int(34 * s), ped_bot + int(10 * s)),
        ],
    )
    # Right pedestal facet (Yellow)
    pygame.draw.polygon(
        surf,
        (240, 205, 10, 255),
        [
            (cx + int(34 * s), ped_bot + int(10 * s)),
            (cx + int(28 * s), ped_top + int(8 * s)),
            (cx + int(92 * s), ped_top),
            (cx + int(112 * s), ped_bot),
        ],
    )
    # Pedestal top dais surface (Cyan)
    dais_pts = [
        (cx - int(92 * s), ped_top),
        (cx - int(48 * s), ped_top - int(18 * s)),
        (cx + int(48 * s), ped_top - int(18 * s)),
        (cx + int(92 * s), ped_top),
        (cx + int(28 * s), ped_top + int(8 * s)),
        (cx - int(28 * s), ped_top + int(8 * s)),
    ]
    pygame.draw.polygon(surf, (0, 225, 235, 255), dais_pts)

    # 5. The Sentinel Monolith (Lower Pillar, Swept Shoulder Wings, Directional Gaze Beak & Crown)
    waist_y = int(218 * s)
    shoulder_y = int(146 * s)
    temple_y = int(106 * s)
    beak_y = int(124 * s)
    apex_y = int(64 * s)

    # Lower monolith pillar (Left Cyan, Right Red)
    pygame.draw.polygon(
        surf,
        (0, 215, 225, 255),
        [
            (cx - int(46 * s), ped_top - int(4 * s)),
            (cx - int(28 * s), waist_y),
            (cx, waist_y + int(6 * s)),
            (cx, ped_top + int(2 * s)),
        ],
    )
    pygame.draw.polygon(
        surf,
        (230, 50, 42, 255),
        [
            (cx, ped_top + int(2 * s)),
            (cx, waist_y + int(6 * s)),
            (cx + int(28 * s), waist_y),
            (cx + int(46 * s), ped_top - int(4 * s)),
        ],
    )

    # Upper torso & swept imperial shoulder wings (Left Red, Right Cyan)
    pygame.draw.polygon(
        surf,
        (235, 55, 45, 255),
        [
            (cx - int(28 * s), waist_y),
            (cx - int(74 * s), shoulder_y),
            (cx, shoulder_y + int(10 * s)),
            (cx, waist_y + int(6 * s)),
        ],
    )
    pygame.draw.polygon(
        surf,
        (0, 230, 240, 255),
        [
            (cx, waist_y + int(6 * s)),
            (cx, shoulder_y + int(10 * s)),
            (cx + int(74 * s), shoulder_y),
            (cx + int(28 * s), waist_y),
        ],
    )

    # Directional Gaze Visor & Beak (Bright Golden Yellow + Cyan/Red temples)
    pygame.draw.polygon(
        surf,
        (255, 245, 30, 255),
        [
            (cx - int(74 * s), shoulder_y),
            (cx - int(42 * s), temple_y),
            (cx, beak_y),
        ],
    )
    pygame.draw.polygon(
        surf,
        (255, 215, 0, 255),
        [
            (cx + int(74 * s), shoulder_y),
            (cx + int(42 * s), temple_y),
            (cx, beak_y),
        ],
    )
    pygame.draw.polygon(
        surf,
        (255, 255, 120, 255),
        [
            (cx - int(74 * s), shoulder_y),
            (cx, beak_y),
            (cx, shoulder_y + int(10 * s)),
        ],
    )
    pygame.draw.polygon(
        surf,
        (245, 190, 0, 255),
        [
            (cx + int(74 * s), shoulder_y),
            (cx, beak_y),
            (cx, shoulder_y + int(10 * s)),
        ],
    )

    # High Imperial Crown Spire
    pygame.draw.polygon(
        surf,
        (0, 235, 245, 255),
        [
            (cx - int(42 * s), temple_y),
            (cx, apex_y),
            (cx, beak_y),
        ],
    )
    pygame.draw.polygon(
        surf,
        (235, 52, 42, 255),
        [
            (cx + int(42 * s), temple_y),
            (cx, apex_y),
            (cx, beak_y),
        ],
    )

    # Crisp dark wireframe outlines around Sentinel facets
    outline_w = max(2, int(3.5 * s))
    outline_col = (8, 12, 42, 255)
    for poly in (
        [(cx - int(46 * s), ped_top - int(4 * s)), (cx - int(28 * s), waist_y), (cx + int(28 * s), waist_y), (cx + int(46 * s), ped_top - int(4 * s))],
        [(cx - int(28 * s), waist_y), (cx - int(74 * s), shoulder_y), (cx + int(74 * s), shoulder_y), (cx + int(28 * s), waist_y)],
        [(cx - int(74 * s), shoulder_y), (cx - int(42 * s), temple_y), (cx, apex_y), (cx + int(42 * s), temple_y), (cx + int(74 * s), shoulder_y), (cx, beak_y)],
    ):
        pygame.draw.polygon(surf, outline_col, poly, outline_w)

    # 6. Outer Golden-Yellow & Cyan Bezel Rings
    pygame.draw.rect(surf, (0, 225, 235, 255), inner_rect, max(2, int(4 * s)), border_radius=int(84 * s))
    pygame.draw.rect(surf, (255, 230, 30, 255), badge_rect, max(3, int(6 * s)), border_radius=radius)

    return surf


def ensure_icon_png(dest_path: Optional[Path] = None) -> Path:
    """Save a 512x512 icon PNG for runtime and bundle icon creation."""
    if dest_path is None:
        dest_path = Path(__file__).resolve().parent / "icon.png"
    surf = create_app_icon_surface(512)
    pygame.image.save(surf, str(dest_path))
    return dest_path


def write_macos_icns(icns_path: Path) -> Path:
    """
    Build a standard multi-resolution macOS `.icns` icon container (`icns` magic
    with embedded PNG chunks for 16, 32, 64, 128, 256, 512, and 1024px) directly
    in pure Python.
    """
    import io
    import struct

    chunk_specs = [
        (b"icp4", 16),
        (b"icp5", 32),
        (b"icp6", 64),
        (b"ic07", 128),
        (b"ic08", 256),
        (b"ic09", 512),
        (b"ic10", 1024),
    ]
    chunks = bytearray()
    for tag, sz in chunk_specs:
        surf = create_app_icon_surface(sz)
        buf = io.BytesIO()
        pygame.image.save(surf, buf, "icon.png")
        png_bytes = buf.getvalue()
        chunks += struct.pack(">4sI", tag, 8 + len(png_bytes)) + png_bytes

    icns_path.parent.mkdir(parents=True, exist_ok=True)
    header = struct.pack(">4sI", b"icns", 8 + len(chunks))
    icns_path.write_bytes(header + chunks)
    return icns_path


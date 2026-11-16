"""
Procedural App Icon Generator for Acornsoft THE SENTINEL (macOS Dock & Finder .icns).

Renders the Hi-Res multi-panel 3D Sentinel (`OBJECT_BLUEPRINTS_HIRES[ObjectType.SENTINEL]`,
128 panels) standing atop its sculpted Pedestal (`OBJECT_BLUEPRINTS_HIRES[ObjectType.PEDESTAL]`,
96 panels) with 3D surface-normal directional sunlight shading on a perspective
checkerboard plateau inside a rounded macOS squircle badge.
"""

from __future__ import annotations
import math
from pathlib import Path
from typing import List, Optional, Tuple
import pygame

from .landscape import ObjectType
from .objects3d import OBJECT_BLUEPRINTS_HIRES, ObjectBlueprint


def _project_icon_point(
    wx: float,
    wy: float,
    wz: float,
    cam_x: float,
    cam_y: float,
    cam_z: float,
    sin_pitch: float,
    cos_pitch: float,
    cx: float,
    cy: float,
    fov_scale: float,
) -> Optional[Tuple[int, int, float]]:
    """Project a 3D point `(wx, wy, wz)` onto the icon canvas."""
    dx = wx - cam_x
    dy = wy - cam_y
    dz = wz - cam_z

    ry = dy * cos_pitch - dz * sin_pitch
    cz = dy * sin_pitch + dz * cos_pitch
    if cz < 0.25:
        return None

    inv_z = fov_scale / cz
    sx = int(round(cx + dx * inv_z))
    sy = int(round(cy - ry * inv_z))
    return (sx, sy, cz)


def _render_hires_blueprint_on_icon(
    surf: pygame.Surface,
    blueprint: ObjectBlueprint,
    cx_obj: float,
    base_y: float,
    cz_obj: float,
    obj_yaw: float,
    cam_x: float,
    cam_y: float,
    cam_z: float,
    sin_pitch: float,
    cos_pitch: float,
    screen_cx: float,
    screen_cy: float,
    fov_scale: float,
    target_locked: bool = False,
) -> None:
    """
    Project and render a Hi-Res 3D `ObjectBlueprint` with 3D surface-normal
    directional sunlight and sky-hemisphere gradient shading onto `surf`.
    """
    w_verts = blueprint.world_vertices(cx_obj, base_y, cz_obj, obj_yaw)
    proj_verts = [
        _project_icon_point(
            vx, vy, vz,
            cam_x, cam_y, cam_z,
            sin_pitch, cos_pitch,
            screen_cx, screen_cy, fov_scale,
        )
        for (vx, vy, vz) in w_verts
    ]

    poly_list: List[Tuple[float, List[Tuple[int, int]], Tuple[int, int, int, int], Tuple[int, int, int, int]]] = []
    for poly in blueprint.polygons:
        pts_2d: List[Tuple[int, int]] = []
        depth_sum = 0.0
        valid = True
        for v_idx in poly.vertex_indices:
            pv = proj_verts[v_idx]
            if pv is None:
                valid = False
                break
            pts_2d.append((pv[0], pv[1]))
            depth_sum += pv[2]
        if not valid or len(pts_2d) < 3:
            continue

        avg_depth = depth_sum / float(len(pts_2d))

        v0 = w_verts[poly.vertex_indices[0]]
        v1 = w_verts[poly.vertex_indices[1]]
        v2 = w_verts[poly.vertex_indices[2]]
        e1x, e1y, e1z = v1[0] - v0[0], v1[1] - v0[1], v1[2] - v0[2]
        e2x, e2y, e2z = v2[0] - v0[0], v2[1] - v0[1], v2[2] - v0[2]
        nx = e1y * e2z - e1z * e2y
        ny = e1z * e2x - e1x * e2z
        nz = e1x * e2y - e1y * e2x
        n_len = math.sqrt(nx * nx + ny * ny + nz * nz)
        if n_len > 1e-6:
            nx /= n_len
            ny /= n_len
            nz /= n_len
            mx = (v0[0] + v1[0] + v2[0]) / 3.0 - cx_obj
            my = (v0[1] + v1[1] + v2[1]) / 3.0 - base_y
            mz = (v0[2] + v1[2] + v2[2]) / 3.0 - cz_obj
            if mx * nx + my * ny + mz * nz < 0.0:
                nx, ny, nz = -nx, -ny, -nz
        else:
            nx, ny, nz = 0.0, 1.0, 0.0

        # Warm dramatic key light from upper-left front + subtle rim lift
        sun_dot = -nx * 0.58 + ny * 0.54 - nz * 0.61
        shade = max(0.45, min(1.30, 0.78 + 0.40 * sun_dot + 0.08 * ny))

        base_rgb = poly.hires_rgb or (220, 180, 70)
        if poly.is_front_face and target_locked:
            base_rgb = (255, 236, 75)

        r = max(0, min(255, int(base_rgb[0] * shade)))
        g = max(0, min(255, int(base_rgb[1] * shade)))
        b = max(0, min(255, int(base_rgb[2] * shade)))
        fill_col = (r, g, b, 255)
        edge_col = (int(r * 0.78), int(g * 0.78), int(b * 0.78), 255)
        poly_list.append((avg_depth, pts_2d, fill_col, edge_col))

    poly_list.sort(key=lambda item: item[0], reverse=True)
    for _, pts_2d, fill_col, edge_col in poly_list:
        pygame.draw.polygon(surf, fill_col, pts_2d)
        pygame.draw.polygon(surf, edge_col, pts_2d, 1)


def create_app_icon_surface(size: int = 512) -> pygame.Surface:
    """
    Render a `size x size` RGBA `pygame.Surface` featuring the Hi-Res multi-panel
    3D Sentinel atop its sculpted Pedestal on a checkerboard plateau inside a
    rounded macOS squircle badge.
    """
    # Render at 2x supersampled resolution (minimum 512) and smoothscale down for crisp anti-aliased edges
    work_size = max(512, size * 2) if size <= 512 else size
    surf = pygame.Surface((work_size, work_size), pygame.SRCALPHA, 32)
    surf.fill((0, 0, 0, 0))

    s = work_size / 512.0
    pad = int(28 * s)
    badge_rect = pygame.Rect(pad, pad, work_size - 2 * pad, work_size - 2 * pad)
    radius = int(96 * s)

    # 1. Outer drop shadow & deep midnight-indigo squircle base
    shadow_rect = badge_rect.move(0, int(8 * s))
    pygame.draw.rect(surf, (0, 0, 0, 165), shadow_rect, border_radius=radius)
    pygame.draw.rect(surf, (6, 10, 34, 255), badge_rect, border_radius=radius)

    # 2. Inner deep-space horizon panel with subtle atmospheric glow (clipped to squircle)
    inner_rect = badge_rect.inflate(-int(16 * s), -int(16 * s))
    inner_radius = int(84 * s)

    scene_surf = pygame.Surface((work_size, work_size), pygame.SRCALPHA, 32)
    scene_surf.fill((10, 18, 52, 255))

    # Subtle radial golden-cyan aura behind The Sentinel's crown
    cx = work_size // 2
    for r_step, col in (
        (int(170 * s), (14, 34, 82, 255)),
        (int(130 * s), (18, 52, 108, 255)),
        (int(92 * s), (28, 74, 128, 255)),
        (int(58 * s), (52, 92, 124, 255)),
    ):
        pygame.draw.circle(scene_surf, col, (cx, int(206 * s)), r_step)

    # 3. 3D Camera & Perspective Checkerboard Summit Plateau
    cam_x = 0.5
    cam_y = 1.18
    cam_z = -2.18
    pitch_rad = math.radians(-7.5)
    sin_pitch = math.sin(pitch_rad)
    cos_pitch = math.cos(pitch_rad)
    screen_cx = work_size * 0.5
    screen_cy = work_size * 0.49
    fov_scale = work_size * 0.78

    # Render a 2x2 elevated summit plateau beneath the Pedestal at y = 0.0
    plateau_tiles = [
        (-0.30, 0.5, -0.10, 0.50, (0, 138, 164, 255)),
        (0.5, 1.30, -0.10, 0.50, (28, 192, 210, 255)),
        (-0.30, 0.5, 0.50, 1.10, (32, 200, 218, 255)),
        (0.5, 1.30, 0.50, 1.10, (0, 132, 158, 255)),
    ]
    # Back-to-front order (further z first)
    for x0, x1, z0, z1, t_col in sorted(plateau_tiles, key=lambda t: t[2], reverse=True):
        corners_3d = [(x0, 0.0, z0), (x1, 0.0, z0), (x1, 0.0, z1), (x0, 0.0, z1)]
        pts = [
            _project_icon_point(
                px, py, pz, cam_x, cam_y, cam_z, sin_pitch, cos_pitch, screen_cx, screen_cy, fov_scale
            )
            for (px, py, pz) in corners_3d
        ]
        if all(p is not None for p in pts):
            poly_2d = [(p[0], p[1]) for p in pts if p is not None]
            pygame.draw.polygon(scene_surf, t_col, poly_2d)
            pygame.draw.polygon(scene_surf, (8, 28, 52, 255), poly_2d, max(1, int(2 * s)))

    # Draw front cliff bevel of the summit plateau so it reads as a solid 3D peak
    cliff_quads = [
        ((-0.30, 0.0, -0.10), (0.5, 0.0, -0.10), (0.5, -0.22, -0.10), (-0.30, -0.22, -0.10), (14, 92, 122, 255)),
        ((0.5, 0.0, -0.10), (1.30, 0.0, -0.10), (1.30, -0.22, -0.10), (0.5, -0.22, -0.10), (10, 70, 98, 255)),
    ]
    for c0, c1, c2, c3, c_col in cliff_quads:
        pts = [
            _project_icon_point(
                px, py, pz, cam_x, cam_y, cam_z, sin_pitch, cos_pitch, screen_cx, screen_cy, fov_scale
            )
            for (px, py, pz) in (c0, c1, c2, c3)
        ]
        if all(p is not None for p in pts):
            poly_2d = [(p[0], p[1]) for p in pts if p is not None]
            pygame.draw.polygon(scene_surf, c_col, poly_2d)
            pygame.draw.polygon(scene_surf, (6, 18, 38, 255), poly_2d, max(1, int(2 * s)))

    # 4. Render Hi-Res 3D Pedestal (`OBJECT_BLUEPRINTS_HIRES[ObjectType.PEDESTAL]`)
    #    and Hi-Res 3D Sentinel (`OBJECT_BLUEPRINTS_HIRES[ObjectType.SENTINEL]`)
    #    at a heroic 3/4 gaze angle (`yaw = 118.0` facing toward the viewer)
    pedestal_bp = OBJECT_BLUEPRINTS_HIRES[ObjectType.PEDESTAL]
    sentinel_bp = OBJECT_BLUEPRINTS_HIRES[ObjectType.SENTINEL]

    _render_hires_blueprint_on_icon(
        scene_surf,
        pedestal_bp,
        cx_obj=0.5,
        base_y=0.0,
        cz_obj=0.5,
        obj_yaw=118.0,
        cam_x=cam_x,
        cam_y=cam_y,
        cam_z=cam_z,
        sin_pitch=sin_pitch,
        cos_pitch=cos_pitch,
        screen_cx=screen_cx,
        screen_cy=screen_cy,
        fov_scale=fov_scale,
    )
    _render_hires_blueprint_on_icon(
        scene_surf,
        sentinel_bp,
        cx_obj=0.5,
        base_y=0.50,
        cz_obj=0.5,
        obj_yaw=118.0,
        cam_x=cam_x,
        cam_y=cam_y,
        cam_z=cam_z,
        sin_pitch=sin_pitch,
        cos_pitch=cos_pitch,
        screen_cx=screen_cx,
        screen_cy=screen_cy,
        fov_scale=fov_scale,
    )

    # Mask `scene_surf` strictly to `inner_rect` squircle so nothing bleeds outside the bezel
    mask_surf = pygame.Surface((work_size, work_size), pygame.SRCALPHA, 32)
    mask_surf.fill((0, 0, 0, 0))
    pygame.draw.rect(mask_surf, (255, 255, 255, 255), inner_rect, border_radius=inner_radius)
    scene_surf.blit(mask_surf, (0, 0), special_flags=pygame.BLEND_RGBA_MIN)
    surf.blit(scene_surf, (0, 0))

    # 5. Outer Golden-Yellow & Cyan Bezel Rings
    pygame.draw.rect(surf, (0, 215, 235, 255), inner_rect, max(2, int(4 * s)), border_radius=inner_radius)
    pygame.draw.rect(surf, (248, 212, 54, 255), badge_rect, max(3, int(6 * s)), border_radius=radius)

    if work_size != size:
        return pygame.transform.smoothscale(surf, (size, size))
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


def write_windows_ico(ico_path: Optional[Path] = None) -> Path:
    """
    Build a standard multi-resolution Windows `.ico` icon container (`16`, `32`,
    `48`, `64`, `128`, and `256` px PNG frames) directly in pure Python.
    """
    import io
    import struct

    if ico_path is None:
        ico_path = Path(__file__).resolve().parent / "AppIcon.ico"

    sizes = [16, 32, 48, 64, 128, 256]
    png_blobs: List[bytes] = []
    for sz in sizes:
        surf = create_app_icon_surface(sz)
        buf = io.BytesIO()
        pygame.image.save(surf, buf, "icon.png")
        png_blobs.append(buf.getvalue())

    # ICONDIR header: Reserved=0 (2B), Type=1 (2B), Count=len(sizes) (2B)
    header = struct.pack("<HHH", 0, 1, len(sizes))
    offset = 6 + 16 * len(sizes)
    dir_entries = bytearray()
    payload = bytearray()

    for sz, blob in zip(sizes, png_blobs):
        w_byte = 0 if sz >= 256 else sz
        h_byte = 0 if sz >= 256 else sz
        # ICONDIRENTRY: bWidth, bHeight, bColorCount=0, bReserved=0, wPlanes=1, wBitCount=32, dwBytesInRes, dwImageOffset
        dir_entries += struct.pack("<BBBBHHII", w_byte, h_byte, 0, 0, 1, 32, len(blob), offset)
        payload += blob
        offset += len(blob)

    ico_path.parent.mkdir(parents=True, exist_ok=True)
    ico_path.write_bytes(header + dir_entries + payload)
    return ico_path



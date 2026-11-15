"""
Dual-Mode 3D Filled-Polygon Renderer for Acornsoft THE SENTINEL (1986).

Supports instant switching (`F12`) between:
  1. Authentic 1986 BBC Mode 5 Renderer (256x248 logical canvas scaled 4x to 1024x992):
     - Dynamic 4-colour palettes indexed by `(enemy_count - 1) & 7`
     - Back-to-front Painter's Algorithm filled-polygon terrain & 3D polar objects
     - Compact 6px BBC OS 1.20 bitmap font (`char_advance=6`)
     - Top HUD bar with Golden Robot (15), Robot (3), Boulder (2), Tree (1) icons
       and the Exposure Static Scanner Box
     - Optional CRT scanlines (`F10`) and Phosphor tints (`F11`: CLASSIC, GREEN, AMBER)
  2. Native 1024x992 Hi-Res Vector/Polygon Renderer:
     - Crisp high-resolution filled polygons with anti-aliased wireframe edges
     - Altitude-graded shading, tactical compass & elevation HUD, and Menlo Bold text
"""

from __future__ import annotations
import math
import random
from typing import Dict, List, Optional, Tuple
import pygame

from .cpu6502_math import cos_angle, sin_angle
from .font import BBCFont
from .gameplay import GazeHit, SentinelGameplay
from .landscape import GRID_TILES, ObjectType, TileInfo, WorldObject
from .objects3d import OBJECT_BLUEPRINTS, OBJECT_BLUEPRINTS_HIRES


LOGICAL_W: int = 256
LOGICAL_H: int = 248
VIEWPORT_W: int = 1024
VIEWPORT_H: int = 992
WINDOW_W: int = 1024
WINDOW_H: int = 1056  # 992 viewport + 64px BBC Function Key Strip


# ============================================================================
# Authentic 1986 BBC Micro 4-Colour Palettes (Indexed by (enemy_count - 1) & 7)
# ============================================================================
# Each palette has 4 RGB entries:
#   0: Sky / Background
#   1: Primary Accent / Highlight / Directional Visors
#   2: Even Checkerboard Flat Tiles / Shaded Slopes
#   3: Odd Checkerboard Flat Tiles / Lit Slopes & Object Faces

BBC_PALETTES: List[Tuple[Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int]]] = [
    # 0 (1 Enemy - Landscape 0000 classic): Deep Blue sky, Yellow accent, Cyan & Red/Orange tiles
    ((0, 0, 56),    (255, 255, 0),   (0, 210, 220),   (230, 55, 45)),
    # 1 (2 Enemies): Black sky, Green accent, Yellow & Blue tiles
    ((8, 8, 16),    (40, 245, 60),   (240, 220, 30),  (45, 110, 250)),
    # 2 (3 Enemies): Deep Blue sky, White accent, Magenta & Cyan tiles
    ((0, 0, 64),    (255, 255, 255), (225, 50, 215),  (0, 215, 220)),
    # 3 (4 Enemies): Black sky, Yellow accent, Green & Red tiles
    ((10, 6, 12),   (255, 245, 40),  (30, 210, 65),   (235, 50, 50)),
    # 4 (5 Enemies): Dark Cyan/Black sky, Red accent, White & Blue tiles
    ((0, 28, 42),   (255, 65, 55),   (235, 240, 255), (45, 115, 245)),
    # 5 (6 Enemies): Deep Indigo sky, Cyan accent, Yellow & Magenta tiles
    ((18, 0, 48),   (0, 245, 245),   (245, 230, 40),  (215, 45, 200)),
    # 6 (7 Enemies): Black sky, Magenta accent, Cyan & Green tiles
    ((6, 12, 10),   (250, 65, 240),  (0, 215, 215),   (40, 215, 70)),
    # 7 (8 Enemies - Maximum danger): Deep Crimson/Black sky, White accent, Yellow & Red tiles
    ((28, 0, 8),    (255, 255, 255), (250, 220, 35),  (225, 40, 40)),
]

PHOSPHOR_MODES = ["CLASSIC", "GREEN", "AMBER"]


class SentinelRenderer:
    """Renders all game states in either Authentic 1986 BBC Mode 5 or Native Hi-Res Mode."""

    def __init__(self, font: BBCFont) -> None:
        self.font = font
        self.hires_mode: bool = False
        self.scanlines_enabled: bool = True
        self.phosphor_index: int = 0
        self.aim_sensitivity_pct: int = 100
        self.training_mode: bool = False
        self.bbc_canvas = pygame.Surface((LOGICAL_W, LOGICAL_H), depth=32)
        self._scanline_overlay: Optional[pygame.Surface] = None
        self._rng = random.Random(1986)

    @property
    def phosphor_mode(self) -> str:
        return "CLASSIC"

    def toggle_renderer_mode(self) -> bool:
        self.hires_mode = not self.hires_mode
        return self.hires_mode

    # ------------------------------------------------------------------------
    # Colour & Palette Helpers
    # ------------------------------------------------------------------------

    def apply_phosphor(self, rgb: Tuple[int, int, int]) -> Tuple[int, int, int]:
        """Filter an RGB tuple through the active phosphor monitor setting."""
        mode = self.phosphor_mode
        if mode == "CLASSIC":
            return rgb
        r, g, b = rgb
        lum = int(0.299 * r + 0.587 * g + 0.114 * b)
        lum = max(0, min(255, lum))
        if mode == "GREEN":
            return (int(lum * 0.14), max(18, int(lum * 0.98)), int(lum * 0.20))
        if mode == "AMBER":
            return (max(22, int(lum * 1.0)), int(lum * 0.68), int(lum * 0.08))
        return rgb

    def get_palette(
        self, palette_index: int
    ) -> Tuple[Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int]]:
        raw = BBC_PALETTES[palette_index & 7]
        return (
            self.apply_phosphor(raw[0]),
            self.apply_phosphor(raw[1]),
            self.apply_phosphor(raw[2]),
            self.apply_phosphor(raw[3]),
        )

    # ------------------------------------------------------------------------
    # 3D Camera Projection Math
    # ------------------------------------------------------------------------

    def _project_point(
        self,
        wx: float,
        wy: float,
        wz: float,
        cam_x: float,
        cam_y: float,
        cam_z: float,
        sin_yaw: float,
        cos_yaw: float,
        sin_pitch: float,
        cos_pitch: float,
        canvas_w: int,
        canvas_h: int,
        horizon_center_y: int,
        fov_scale: float,
    ) -> Optional[Tuple[int, int, float]]:
        """
        Transform world point `(wx, wy, wz)` into camera space and project onto 2D screen.
        Returns `(screen_x, screen_y, cam_z_depth)` or `None` if behind the near plane.
        """
        dx = wx - cam_x
        dy = wy - cam_y
        dz = wz - cam_z

        # Rotate around Y by -camera_yaw
        rx = dx * cos_yaw - dz * sin_yaw
        rz = dx * sin_yaw + dz * cos_yaw

        # Rotate around X by -camera_pitch
        ry = dy * cos_pitch - rz * sin_pitch
        cz = dy * sin_pitch + rz * cos_pitch

        if cz < 0.28:
            return None

        inv_z = fov_scale / cz
        sx = int(canvas_w * 0.5 + rx * inv_z)
        sy = int(horizon_center_y - ry * inv_z)
        return (sx, sy, cz)

    # ------------------------------------------------------------------------
    # Main Gameplay 3D Scene + HUD Rendering
    # ------------------------------------------------------------------------

    def render_gameplay(
        self,
        screen: pygame.Surface,
        sim: SentinelGameplay,
        paused: bool = False,
    ) -> None:
        if self.hires_mode:
            viewport = screen.subsurface(pygame.Rect(0, 0, VIEWPORT_W, VIEWPORT_H))
            self._render_3d_scene(viewport, sim, hires=True)
            self._render_hud(viewport, sim, hires=True, paused=paused)
        else:
            self._render_3d_scene(self.bbc_canvas, sim, hires=False)
            self._render_hud(self.bbc_canvas, sim, hires=False, paused=paused)
            scaled = pygame.transform.scale(self.bbc_canvas, (VIEWPORT_W, VIEWPORT_H))
            screen.blit(scaled, (0, 0))
            if self.scanlines_enabled:
                self._draw_scanlines(screen)

    def _render_3d_scene(
        self,
        canvas: pygame.Surface,
        sim: SentinelGameplay,
        hires: bool,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        hud_h = 44 if hires else 18
        center_y = hud_h + (ch - hud_h) // 2
        fov_scale = cw * 0.92

        pal = self.get_palette(sim.landscape.palette_index)
        sky_col, col1, col2, col3 = pal
        canvas.fill(sky_col)

        # Camera origin and rotation matrices
        cam_x = sim.player_tx + 0.5
        cam_y = sim.player_eye_altitude
        cam_z = sim.player_tz + 0.5

        sin_yaw = sin_angle(sim.camera_yaw)
        cos_yaw = cos_angle(sim.camera_yaw)
        pitch_rad = math.radians(sim.camera_pitch)
        sin_pitch = math.sin(pitch_rad)
        cos_pitch = math.cos(pitch_rad)

        # Collect visible tiles & objects within draw distance (Painter's Algorithm)
        # Each item is (depth_sq, kind, payload)
        render_queue: List[Tuple[float, str, object]] = []

        max_dist_sq = 24.0 * 24.0
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                dx = (tx + 0.5) - cam_x
                dz = (tz + 0.5) - cam_z
                # Quick forward frustum cull
                fwd_z = dx * sin_yaw + dz * cos_yaw
                if fwd_z < -1.0:
                    continue
                lat_x = abs(dx * cos_yaw - dz * sin_yaw)
                if lat_x > fwd_z * 1.35 + 2.0:
                    continue
                dist_sq = dx * dx + dz * dz
                if dist_sq > max_dist_sq:
                    continue

                tile = sim.landscape.tiles[tz][tx]
                render_queue.append((dist_sq, "tile", tile))

        # Index objects by tile so we draw each tile's object stack right after the tile
        objs_by_tile: Dict[Tuple[int, int], List[WorldObject]] = {}
        for obj in sim.objects:
            if obj.obj_id == sim.player_robot_id:
                continue
            objs_by_tile.setdefault((obj.tx, obj.tz), []).append(obj)
        for t_list in objs_by_tile.values():
            t_list.sort(key=lambda o: o.base_altitude)

        # Sort tiles strictly back-to-front (largest dist_sq first)
        render_queue.sort(key=lambda item: item[0], reverse=True)

        hit = sim.last_gaze_hit

        for _, _, tile_obj in render_queue:
            tile: TileInfo = tile_obj  # type: ignore[assignment]
            tx, tz = tile.tx, tile.tz

            # Project the 4 corners of the tile
            p00 = self._project_point(
                tx, tile.c00, tz,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, ch, center_y, fov_scale,
            )
            p10 = self._project_point(
                tx + 1, tile.c10, tz,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, ch, center_y, fov_scale,
            )
            p11 = self._project_point(
                tx + 1, tile.c11, tz + 1,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, ch, center_y, fov_scale,
            )
            p01 = self._project_point(
                tx, tile.c01, tz + 1,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, ch, center_y, fov_scale,
            )

            if p00 and p10 and p11 and p01:
                pts = [(p00[0], p00[1]), (p10[0], p10[1]), (p11[0], p11[1]), (p01[0], p01[1])]
                # Determine tile fill colour:
                # Flat tiles (`tile.is_flat`) use alternating checkerboard colours (`col2` / `col3`)
                # Sloped tiles use shaded slope tones so flat plateaus stand out immediately!
                if tile.is_flat:
                    checker = (tx + tz) & 1
                    if hires:
                        alt_boost = min(45, tile.base_altitude * 4)
                        base_c = col3 if checker == 0 else col2
                        fill_col = (
                            min(255, base_c[0] + alt_boost),
                            min(255, base_c[1] + alt_boost),
                            min(255, base_c[2] + alt_boost),
                        )
                    else:
                        fill_col = col3 if checker == 0 else col2
                    edge_col = sky_col
                else:
                    # Sloped hillside: split along diagonal and shade by slope orientation
                    slope_dx = (tile.c10 + tile.c11) - (tile.c00 + tile.c01)
                    slope_dz = (tile.c01 + tile.c11) - (tile.c00 + tile.c10)
                    if hires:
                        shade = max(0.42, min(0.88, 0.62 + 0.08 * slope_dx - 0.06 * slope_dz))
                        fill_col = (
                            int(col2[0] * shade),
                            int(col2[1] * shade),
                            int(col2[2] * shade),
                        )
                    else:
                        fill_col = col1 if (slope_dx + slope_dz > 0) else col2
                    edge_col = sky_col

                pygame.draw.polygon(canvas, fill_col, pts)
                pygame.draw.polygon(canvas, edge_col, pts, 1)

                # Highlight tile if targeted by crosshairs
                if (
                    sim.sights_visible
                    and hit is not None
                    and hit.hit_valid
                    and hit.tx == tx
                    and hit.tz == tz
                ):
                    hi_col = col1 if hit.surface_visible else (255, 80, 80)
                    pygame.draw.polygon(canvas, self.apply_phosphor(hi_col), pts, 2 if hires else 1)

            # Draw any 3D objects stacked on this tile from bottom to top
            tile_objects = objs_by_tile.get((tx, tz))
            if tile_objects:
                for obj in tile_objects:
                    self._draw_world_object(
                        canvas,
                        obj,
                        cam_x,
                        cam_y,
                        cam_z,
                        sin_yaw,
                        cos_yaw,
                        sin_pitch,
                        cos_pitch,
                        cw,
                        ch,
                        center_y,
                        fov_scale,
                        pal,
                        hires,
                    )

        # Draw Crosshair Sights if active (`SPACE`)
        if sim.sights_visible:
            self._draw_sights(canvas, sim, cw, ch, center_y, pal, hires)

    def _draw_world_object(
        self,
        canvas: pygame.Surface,
        obj: WorldObject,
        cam_x: float,
        cam_y: float,
        cam_z: float,
        sin_yaw: float,
        cos_yaw: float,
        sin_pitch: float,
        cos_pitch: float,
        cw: int,
        ch: int,
        center_y: int,
        fov_scale: float,
        pal: Tuple[Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int]],
        hires: bool,
    ) -> None:
        blueprint = (OBJECT_BLUEPRINTS_HIRES if hires else OBJECT_BLUEPRINTS).get(obj.obj_type)
        if blueprint is None:
            return

        cx_obj = obj.tx + 0.5
        cz_obj = obj.tz + 0.5
        w_verts = blueprint.world_vertices(cx_obj, obj.base_altitude, cz_obj, obj.yaw)
        proj_verts: List[Optional[Tuple[int, int, float]]] = [
            self._project_point(
                vx, vy, vz,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, ch, center_y, fov_scale,
            )
            for (vx, vy, vz) in w_verts
        ]

        sky_col, col1, col2, col3 = pal
        role_map = {0: sky_col, 1: col1, 2: col2, 3: col3}

        # Sort object polygons back-to-front by average projected depth
        poly_list: List[Tuple[float, List[Tuple[int, int]], Tuple[int, int, int], Tuple[int, int, int]]] = []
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

            if hires and poly.hires_rgb is not None:
                # Compute 3D surface normal of this panel in world space for smooth gradient shading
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
                    # Ensure normal points outward from object center axis
                    mx = (v0[0] + v1[0] + v2[0]) / 3.0 - cx_obj
                    my = (v0[1] + v1[1] + v2[1]) / 3.0 - obj.base_altitude
                    mz = (v0[2] + v1[2] + v2[2]) / 3.0 - cz_obj
                    if mx * nx + my * ny + mz * nz < 0.0:
                        nx, ny, nz = -nx, -ny, -nz
                else:
                    nx, ny, nz = 0.0, 1.0, 0.0

                # Directional sunlight + vertical sky hemisphere gradient
                sun_dot = nx * 0.56 + ny * 0.66 - nz * 0.50
                shade = max(0.46, min(1.24, 0.76 + 0.36 * sun_dot + 0.08 * ny))

                base_rgb = poly.hires_rgb
                if poly.is_front_face and obj.target_locked:
                    base_rgb = (255, 240, 90)

                r = max(0, min(255, int(base_rgb[0] * shade)))
                g = max(0, min(255, int(base_rgb[1] * shade)))
                b = max(0, min(255, int(base_rgb[2] * shade)))
                fill_col = (r, g, b)
                edge_col = (int(r * 0.80), int(g * 0.80), int(b * 0.80))
            else:
                fill_col = role_map.get(poly.colour_role, col3)
                if poly.is_front_face and obj.target_locked:
                    fill_col = col1
                edge_col = sky_col

            poly_list.append((avg_depth, pts_2d, fill_col, edge_col))

        poly_list.sort(key=lambda item: item[0], reverse=True)

        for _, pts_2d, fill_col, edge_col in poly_list:
            # Dither dissolve effect when creating/absorbing an object
            if obj.dither_progress > 0.0:
                if self._rng.random() < obj.dither_progress * 0.55:
                    continue

            pygame.draw.polygon(canvas, fill_col, pts_2d)
            pygame.draw.polygon(canvas, edge_col, pts_2d, 1)

    def _draw_sights(
        self,
        canvas: pygame.Surface,
        sim: SentinelGameplay,
        cw: int,
        ch: int,
        center_y: int,
        pal: Tuple[Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int]],
        hires: bool,
    ) -> None:
        """Render the 12-step crosshair sights at `(sights_x, sights_y)`."""
        sx = int(cw * 0.5 + sim.sights_x * (cw * 0.36))
        sy = int(center_y - sim.sights_y * (ch * 0.34))
        col = pal[1]
        arm = 16 if hires else 5
        gap = 5 if hires else 2
        thick = 2 if hires else 1

        pygame.draw.line(canvas, col, (sx - arm, sy), (sx - gap, sy), thick)
        pygame.draw.line(canvas, col, (sx + gap, sy), (sx + arm, sy), thick)
        pygame.draw.line(canvas, col, (sx, sy - arm), (sx, sy - gap), thick)
        pygame.draw.line(canvas, col, (sx, sy + gap), (sx, sy + arm), thick)

    # ------------------------------------------------------------------------
    # Top HUD Bar: Energy Icons + Exposure Scanner Box + Status Telemetry
    # ------------------------------------------------------------------------

    def _render_hud(
        self,
        canvas: pygame.Surface,
        sim: SentinelGameplay,
        hires: bool,
        paused: bool = False,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        pal = self.get_palette(sim.landscape.palette_index)
        sky_col, col1, col2, col3 = pal

        hud_h = 44 if hires else 16
        pygame.draw.rect(canvas, (0, 0, 0), (0, 0, cw, hud_h))
        pygame.draw.line(canvas, col1, (0, hud_h), (cw, hud_h), 2 if hires else 1)

        # 1. Draw Energy Icons on Top-Left:
        #    Golden Robot (15), Robot (3), Boulder (2), Tree (1)
        golden, robots, boulders, trees = sim.get_energy_icons()
        ix = 10 if hires else 3
        iy = 8 if hires else 2
        step_x = 24 if hires else 9

        for _ in range(golden):
            self._draw_energy_icon(canvas, "golden_robot", ix, iy, pal, hires)
            ix += step_x
        for _ in range(robots):
            self._draw_energy_icon(canvas, "robot", ix, iy, pal, hires)
            ix += step_x
        for _ in range(boulders):
            self._draw_energy_icon(canvas, "boulder", ix, iy, pal, hires)
            ix += step_x
        for _ in range(trees):
            self._draw_energy_icon(canvas, "tree", ix, iy, pal, hires)
            ix += step_x

        # 2. Draw Exposure / Scanner Static Box on Top-Right (`UpdateScannerBox` in 6502):
        #    - exposure_level == 0 (SAFE): Clear dark box
        #    - exposure_level == 1 (PARTIAL / HEAD SEEN): Bottom-half static speckles
        #    - exposure_level == 2 (LOCKED ON / DRAINING): Full-box static speckles
        scan_w = 64 if hires else 22
        scan_h = 28 if hires else 11
        scan_x = cw - scan_w - (10 if hires else 3)
        scan_y = 8 if hires else 2
        scan_rect = pygame.Rect(scan_x, scan_y, scan_w, scan_h)
        border_col = col1 if sim.exposure_level < 2 else (255, 65, 55) if hires else col3
        pygame.draw.rect(canvas, (10, 10, 16), scan_rect)
        pygame.draw.rect(canvas, border_col, scan_rect, 2 if hires else 1)

        if sim.exposure_level > 0:
            density = 0.38 if sim.exposure_level == 1 else 0.65
            dot_size = 2 if hires else 1
            # In authentic 1986 Sentinel, partial exposure (level 1) fills only the bottom half!
            start_y = (scan_rect.centery) if sim.exposure_level == 1 else (scan_rect.top + 2)
            for py in range(start_y, scan_rect.bottom - 2, dot_size):
                for px in range(scan_rect.left + 2, scan_rect.right - 2, dot_size):
                    if self._rng.random() < density:
                        c = col1 if self._rng.random() < 0.6 else col3
                        canvas.fill(c, (px, py, dot_size, dot_size))

        if hires:
            exp_lbl = "SAFE" if sim.exposure_level == 0 else ("EXPOSED" if sim.exposure_level == 1 else "DRAIN!")
            exp_col = (140, 210, 155) if sim.exposure_level == 0 else ((255, 215, 70) if sim.exposure_level == 1 else (255, 85, 75))
            self.font.draw_hires_text(canvas, exp_lbl, scan_x - 8, 15, color=exp_col, size=12, right_align=True)

        # 3. Center HUD Telemetry (Landscape #, Energy Total, Altitude, Aim Sensitivity, Training Mode)
        if hires:
            train_tag = "   [TRAINING MODE]" if sim.training_mode else ""
            self.font.draw_hires_text(
                canvas,
                f"LANDSCAPE {sim.landscape.landscape_str}   ENERGY {sim.player_energy:02d}   ALT {int(sim.player_standing_altitude)}   AIM {self.aim_sensitivity_pct}%{train_tag}",
                cw // 2,
                13,
                color=col1,
                size=15,
                center=True,
            )
        else:
            info_str = (
                f"L:{sim.landscape.landscape_str} E:{sim.player_energy:02d} A:{int(sim.player_standing_altitude)} TRAIN"
                if sim.training_mode
                else f"L:{sim.landscape.landscape_str} E:{sim.player_energy:02d} A:{int(sim.player_standing_altitude)}"
            )
            self.font.draw_text(
                canvas,
                info_str,
                cw // 2,
                4,
                color=col1,
                scale=1,
                center=True,
            )

        # 4. Status Banner at bottom of viewport (always shown in TRAINING MODE, or when status_message active)
        banner_msg = sim.status_message
        if sim.training_mode:
            if not banner_msg:
                banner_msg = (
                    "TRAINING MODE — +5 LIVES & 10% DRAIN (HIGH SCORES DO NOT COUNT)"
                    if hires
                    else "TRAINING MODE (10% DRAIN / NO SAVE)"
                )
            elif "TRAINING MODE" not in banner_msg.upper():
                banner_msg = f"TRAINING MODE: {banner_msg}"

        if banner_msg:
            if hires:
                banner_rect = pygame.Rect(cw // 2 - 350, ch - 38, 700, 28)
                pygame.draw.rect(canvas, (0, 0, 0), banner_rect, border_radius=4)
                pygame.draw.rect(canvas, col1, banner_rect, 1, border_radius=4)
                self.font.draw_hires_text(
                    canvas,
                    banner_msg[:64],
                    cw // 2,
                    ch - 33,
                    color=col1,
                    size=14,
                    center=True,
                )
            else:
                pygame.draw.rect(canvas, (0, 0, 0), (0, ch - 12, cw, 12))
                self.font.draw_text(
                    canvas,
                    banner_msg[:35],
                    cw // 2,
                    ch - 10,
                    color=col1,
                    scale=1,
                    center=True,
                )

        if paused:
            self._draw_pause_overlay(canvas, pal, hires)

    def _draw_energy_icon(
        self,
        canvas: pygame.Surface,
        kind: str,
        x: int,
        y: int,
        pal: Tuple[Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int]],
        hires: bool,
    ) -> None:
        """Draw miniature HUD icon for Golden Robot (15), Robot (3), Boulder (2), or Tree (1)."""
        _, col1, col2, col3 = pal
        s = 3 if hires else 1
        if kind == "golden_robot":
            body_c = (250, 208, 68) if hires else col1
            visor_c = (255, 80, 60) if hires else col3
            pygame.draw.polygon(
                canvas,
                body_c,
                [(x + 3 * s, y), (x + 6 * s, y + 3 * s), (x + 4 * s, y + 10 * s), (x + 2 * s, y + 10 * s), (x, y + 3 * s)],
            )
            pygame.draw.rect(canvas, visor_c, (x + 2 * s, y + 2 * s, 2 * s, 2 * s))
        elif kind == "robot":
            body_c = (192, 206, 224) if hires else col3
            visor_c = (40, 225, 255) if hires else col1
            pygame.draw.polygon(
                canvas,
                body_c,
                [(x + 3 * s, y + 1 * s), (x + 6 * s, y + 4 * s), (x + 4 * s, y + 10 * s), (x + 2 * s, y + 10 * s), (x, y + 4 * s)],
            )
            if hires:
                pygame.draw.rect(canvas, visor_c, (x + 2 * s, y + 3 * s, 2 * s, 2 * s))
        elif kind == "boulder":
            rock_c = (166, 128, 90) if hires else col2
            top_c = (208, 172, 130) if hires else col1
            pygame.draw.rect(canvas, rock_c, (x, y + 4 * s, 6 * s, 6 * s))
            pygame.draw.line(canvas, top_c, (x, y + 4 * s), (x + 6 * s, y + 4 * s), s)
        elif kind == "tree":
            leaf_c = (56, 178, 68) if hires else col2
            trunk_c = (124, 78, 40) if hires else col3
            pygame.draw.polygon(canvas, leaf_c, [(x + 3 * s, y + 1 * s), (x + 6 * s, y + 7 * s), (x, y + 7 * s)])
            pygame.draw.rect(canvas, trunk_c, (x + 2 * s, y + 7 * s, 2 * s, 3 * s))

    def _draw_pause_overlay(
        self,
        canvas: pygame.Surface,
        pal: Tuple[Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int], Tuple[int, int, int]],
        hires: bool,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        _, col1, _, col3 = pal
        w = 340 if hires else 136
        h = 90 if hires else 36
        rect = pygame.Rect((cw - w) // 2, (ch - h) // 2, w, h)
        pygame.draw.rect(canvas, (0, 0, 0), rect)
        pygame.draw.rect(canvas, col1, rect, 2 if hires else 1)
        if hires:
            self.font.draw_hires_text(canvas, "GAME PAUSED", cw // 2, rect.top + 20, color=col1, size=20, center=True)
            self.font.draw_hires_text(canvas, "PRESS P OR SPACE TO RESUME", cw // 2, rect.top + 52, color=col3, size=14, center=True)
        else:
            self.font.draw_text(canvas, "GAME PAUSED", cw // 2, rect.top + 8, color=col1, center=True)
            self.font.draw_text(canvas, "PRESS P TO RESUME", cw // 2, rect.top + 22, color=col3, center=True)

    # ------------------------------------------------------------------------
    # Title Screen, Sky-View Landscape Preview, Secret Code, Victory & Lab
    # ------------------------------------------------------------------------

    def render_title_screen(
        self,
        screen: pygame.Surface,
        selected_landscape: int,
        secret_code: str,
        turntable_yaw: float,
        high_landscape: int,
        conquered_count: int,
        controller_name: str,
    ) -> None:
        if self.hires_mode:
            vp = screen.subsurface(pygame.Rect(0, 0, VIEWPORT_W, VIEWPORT_H))
            self._draw_title_content(
                vp, selected_landscape, secret_code, turntable_yaw, high_landscape, conquered_count, controller_name, hires=True
            )
        else:
            self._draw_title_content(
                self.bbc_canvas, selected_landscape, secret_code, turntable_yaw, high_landscape, conquered_count, controller_name, hires=False
            )
            scaled = pygame.transform.scale(self.bbc_canvas, (VIEWPORT_W, VIEWPORT_H))
            screen.blit(scaled, (0, 0))
            if self.scanlines_enabled:
                self._draw_scanlines(screen)

    def _draw_title_content(
        self,
        canvas: pygame.Surface,
        selected_landscape: int,
        secret_code: str,
        turntable_yaw: float,
        high_landscape: int,
        conquered_count: int,
        controller_name: str,
        hires: bool,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        pal = self.get_palette(0)
        sky_col, col1, col2, col3 = pal
        canvas.fill((0, 0, 0))

        # Draw rotating 3D Sentinel + Pedestal centerpiece framed cleanly between header & footer
        pedestal_obj = WorldObject(1, ObjectType.PEDESTAL, 0, 0, 0.0, yaw=turntable_yaw)
        sentinel_obj = WorldObject(2, ObjectType.SENTINEL, 0, 0, 0.50, yaw=turntable_yaw)
        center_y = int(ch * 0.40)
        fov = cw * 0.64
        self._draw_world_object(
            canvas, pedestal_obj, 0.5, 1.00, -4.15, 0.0, 1.0, -0.05, 0.9987, cw, ch, center_y, fov, pal, hires
        )
        self._draw_world_object(
            canvas, sentinel_obj, 0.5, 1.00, -4.15, 0.0, 1.0, -0.05, 0.9987, cw, ch, center_y, fov, pal, hires
        )

        land_str = f"{selected_landscape:04d}"
        if hires:
            self.font.draw_hires_text(canvas, "ACORNSOFT / FIREBIRD (1986)", cw // 2, 22, color=col2, size=16, center=True)
            self.font.draw_hires_text(canvas, "T H E   S E N T I N E L", cw // 2, 50, color=col1, size=36, center=True)
            self.font.draw_hires_text(canvas, "BY GEOFF CRAMMOND — BBC MICRO MODEL B EDITION", cw // 2, 98, color=col3, size=15, center=True)

            mode_tag = "   |   TRAINING MODE ON (F11)" if self.training_mode else ""
            self.font.draw_hires_text(
                canvas,
                f"CURRENT LANDSCAPE: {land_str}   SECRET CODE: {secret_code}{mode_tag}",
                cw // 2,
                ch - 210,
                color=col1,
                size=18,
                center=True,
            )
            self.font.draw_hires_text(
                canvas,
                f"HIGHEST LANDSCAPE: {high_landscape:04d}   CONQUERED: {conquered_count}   AIM SENSITIVITY: {self.aim_sensitivity_pct}% (-/+)",
                cw // 2,
                ch - 176,
                color=col2,
                size=15,
                center=True,
            )
            lines = [
                "SPACE / RETURN : LAUNCH LANDSCAPE      F2 / C : ENTER LANDSCAPE & SECRET CODE",
                "S/D/L/, : PAN & AIM   -/+ : AIM SENS   SHIFT : FINE AIM   A : ABSORB   T/B/R : CREATE",
                f"Q : TRANSFER   H : HYPERSPACE   U : U-TURN   F3 : EXP LAB   PAD: {controller_name}",
            ]
            for i, line in enumerate(lines):
                self.font.draw_hires_text(
                    canvas, line, cw // 2, ch - 126 + i * 28, color=(235, 235, 235), size=14, center=True
                )
        else:
            # Strict <= 35 chars per line at 7px pitch on 256px BBC Mode 5 canvas (Pitfall 9)
            self.font.draw_text(canvas, "ACORNSOFT / FIREBIRD 1986", cw // 2, 6, color=col2, center=True)
            self.font.draw_text(canvas, "THE SENTINEL", cw // 2, 18, color=col1, scale=2, center=True)
            self.font.draw_text(canvas, "BY GEOFF CRAMMOND", cw // 2, 38, color=col3, center=True)

            self.font.draw_text(
                canvas,
                f"TRAINING MODE  L:{land_str}  {secret_code}" if self.training_mode else f"LANDSCAPE {land_str}  CODE {secret_code}",
                cw // 2,
                ch - 72,
                color=col1,
                center=True,
            )
            self.font.draw_text(
                canvas, f"BEST:{high_landscape:04d} AIM:{self.aim_sensitivity_pct}% PAD:{controller_name[:7]}", cw // 2, ch - 58, color=col2, center=True
            )
            self.font.draw_text(
                canvas, "SPACE:START  F2/C:CODE  -/+:SENS", cw // 2, ch - 40, color=col3, center=True
            )
            self.font.draw_text(
                canvas, "S/D/L/,:PAN  A:ABSORB  T/B/R:MAKE", cw // 2, ch - 27, color=col1, center=True
            )
            self.font.draw_text(
                canvas, "Q:TRANSFER  H:HYPERSPACE  U:TURN", cw // 2, ch - 14, color=col2, center=True
            )

    def render_preview_screen(
        self,
        screen: pygame.Surface,
        sim: SentinelGameplay,
    ) -> None:
        """
        Render the iconic pre-level Sky-View Landscape Preview (elevated isometric
        camera overlooking the 31x31 terrain and the Sentinel's peak).
        """
        if self.hires_mode:
            vp = screen.subsurface(pygame.Rect(0, 0, VIEWPORT_W, VIEWPORT_H))
            self._draw_preview_content(vp, sim, hires=True)
        else:
            self._draw_preview_content(self.bbc_canvas, sim, hires=False)
            scaled = pygame.transform.scale(self.bbc_canvas, (VIEWPORT_W, VIEWPORT_H))
            screen.blit(scaled, (0, 0))
            if self.scanlines_enabled:
                self._draw_scanlines(screen)

    def _draw_preview_content(
        self,
        canvas: pygame.Surface,
        sim: SentinelGameplay,
        hires: bool,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        pal = self.get_palette(sim.landscape.palette_index)
        sky_col, col1, col2, col3 = pal
        canvas.fill((0, 0, 0))

        # Isometric projection of the 32x32 corner grid
        corners = sim.landscape.corners
        scale_x = (cw * 0.0138)
        scale_z = (ch * 0.0072)
        alt_scale = (ch * 0.020)
        origin_x = cw * 0.5
        origin_y = ch * 0.25

        def iso_pt(gx: int, gz: int, alt: float) -> Tuple[int, int]:
            ix = int(origin_x + (gx - gz) * scale_x)
            iy = int(origin_y + (gx + gz) * scale_z - (alt - 1.0) * alt_scale)
            return (ix, iy)

        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                tile = sim.landscape.tiles[tz][tx]
                p00 = iso_pt(tx, tz, tile.c00)
                p10 = iso_pt(tx + 1, tz, tile.c10)
                p11 = iso_pt(tx + 1, tz + 1, tile.c11)
                p01 = iso_pt(tx, tz + 1, tile.c01)
                pts = [p00, p10, p11, p01]
                if tile.is_flat:
                    fill_col = col3 if ((tx + tz) & 1) == 0 else col2
                else:
                    fill_col = col1 if (tile.c10 + tile.c11 > tile.c00 + tile.c01) else col2
                pygame.draw.polygon(canvas, fill_col, pts)
                pygame.draw.polygon(canvas, (0, 0, 0), pts, 1)

        # Mark Sentinel peak and Sentries on the preview map
        stx, stz = sim.landscape.sentinel_tile
        s_alt = sim.landscape.tiles[stz][stx].base_altitude
        sp = iso_pt(stx, stz, s_alt + 2.0)
        pygame.draw.circle(canvas, col1, sp, 6 if hires else 2)

        enemies_str = f"THE SENTINEL + {sim.landscape.enemy_count - 1} SENTRIES" if sim.landscape.enemy_count > 1 else "THE SENTINEL ONLY (NO SENTRIES)"
        if hires:
            self.font.draw_hires_text(
                canvas, f"LANDSCAPE {sim.landscape.landscape_str}", cw // 2, 28, color=col1, size=28, center=True
            )
            self.font.draw_hires_text(
                canvas, f"SECRET CODE: {sim.landscape.secret_code}   |   {enemies_str}", cw // 2, 68, color=col2, size=16, center=True
            )
            self.font.draw_hires_text(
                canvas, "PRESS SPACE OR RETURN TO ENTER LANDSCAPE", cw // 2, ch - 46, color=col1, size=18, center=True
            )
        else:
            self.font.draw_text(
                canvas, f"LANDSCAPE {sim.landscape.landscape_str}", cw // 2, 8, color=col1, scale=2, center=True
            )
            self.font.draw_text(
                canvas, f"SECRET CODE {sim.landscape.secret_code}", cw // 2, 28, color=col2, center=True
            )
            self.font.draw_text(
                canvas, enemies_str[:35], cw // 2, 40, color=col3, center=True
            )
            self.font.draw_text(
                canvas, "PRESS SPACE TO ENTER LANDSCAPE", cw // 2, ch - 16, color=col1, center=True
            )

    def render_secret_code_screen(
        self,
        screen: pygame.Surface,
        landscape_input: str,
        code_input: str,
        editing_field: int,  # 0 = landscape (4 digits), 1 = secret code (8 digits)
        error_msg: str,
        hint_code: str,
    ) -> None:
        if self.hires_mode:
            vp = screen.subsurface(pygame.Rect(0, 0, VIEWPORT_W, VIEWPORT_H))
            self._draw_secret_code_content(vp, landscape_input, code_input, editing_field, error_msg, hint_code, hires=True)
        else:
            self._draw_secret_code_content(self.bbc_canvas, landscape_input, code_input, editing_field, error_msg, hint_code, hires=False)
            scaled = pygame.transform.scale(self.bbc_canvas, (VIEWPORT_W, VIEWPORT_H))
            screen.blit(scaled, (0, 0))
            if self.scanlines_enabled:
                self._draw_scanlines(screen)

    def _draw_secret_code_content(
        self,
        canvas: pygame.Surface,
        landscape_input: str,
        code_input: str,
        editing_field: int,
        error_msg: str,
        hint_code: str,
        hires: bool,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        pal = self.get_palette(2)
        _, col1, col2, col3 = pal
        canvas.fill((0, 0, 0))

        land_padded = landscape_input.ljust(4, "_")
        code_padded = code_input.ljust(8, "_")
        c_land = col1 if editing_field == 0 else col2
        c_code = col1 if editing_field == 1 else col2

        if hires:
            self.font.draw_hires_text(canvas, "LANDSCAPE ACCESS & SECRET CODE", cw // 2, 70, color=col1, size=28, center=True)
            self.font.draw_hires_text(canvas, f"LANDSCAPE NUMBER (0000-9999):   [ {land_padded} ]", cw // 2, 180, color=c_land, size=22, center=True)
            self.font.draw_hires_text(canvas, f"8-DIGIT BCD SECRET CODE:        [ {code_padded} ]", cw // 2, 240, color=c_code, size=22, center=True)
            self.font.draw_hires_text(canvas, f"VALID CODE FOR LANDSCAPE {landscape_input.zfill(4)}: {hint_code}  (PRESS TAB TO AUTO-FILL)", cw // 2, 330, color=col3, size=15, center=True)
            if error_msg:
                self.font.draw_hires_text(canvas, error_msg, cw // 2, 390, color=(255, 80, 80), size=18, center=True)
            self.font.draw_hires_text(canvas, "TYPE DIGITS 0-9   |   RETURN : CONFIRM   |   ESC : BACK TO TITLE", cw // 2, ch - 80, color=col2, size=15, center=True)
        else:
            self.font.draw_text(canvas, "SECRET CODE ENTRY", cw // 2, 24, color=col1, scale=2, center=True)
            self.font.draw_text(canvas, f"LANDSCAPE (0000-9999): [{land_padded}]", cw // 2, 72, color=c_land, center=True)
            self.font.draw_text(canvas, f"SECRET CODE (8 DIGITS): [{code_padded}]", cw // 2, 96, color=c_code, center=True)
            self.font.draw_text(canvas, f"CODE FOR {landscape_input.zfill(4)}: {hint_code}", cw // 2, 132, color=col3, center=True)
            self.font.draw_text(canvas, "PRESS TAB TO AUTO-FILL CODE", cw // 2, 146, color=col2, center=True)
            if error_msg:
                self.font.draw_text(canvas, error_msg[:35], cw // 2, 174, color=col3, center=True)
            self.font.draw_text(canvas, "0-9:TYPE  RET:ACCEPT  ESC:BACK", cw // 2, ch - 20, color=col1, center=True)

    def render_victory_or_gameover(
        self,
        screen: pygame.Surface,
        sim: SentinelGameplay,
    ) -> None:
        if self.hires_mode:
            vp = screen.subsurface(pygame.Rect(0, 0, VIEWPORT_W, VIEWPORT_H))
            self._draw_outcome_content(vp, sim, hires=True)
        else:
            self._draw_outcome_content(self.bbc_canvas, sim, hires=False)
            scaled = pygame.transform.scale(self.bbc_canvas, (VIEWPORT_W, VIEWPORT_H))
            screen.blit(scaled, (0, 0))
            if self.scanlines_enabled:
                self._draw_scanlines(screen)

    def _draw_outcome_content(
        self,
        canvas: pygame.Surface,
        sim: SentinelGameplay,
        hires: bool,
    ) -> None:
        cw, ch = canvas.get_width(), canvas.get_height()
        pal = self.get_palette(sim.landscape.palette_index)
        _, col1, col2, col3 = pal
        canvas.fill((0, 0, 0))

        if sim.level_won:
            next_str = f"{sim.next_landscape_num:04d}"
            if hires:
                self.font.draw_hires_text(canvas, f"LANDSCAPE {sim.landscape.landscape_str} CONQUERED!", cw // 2, 110, color=col1, size=32, center=True)
                self.font.draw_hires_text(canvas, f"REMAINING ENERGY BONUS: +{sim.player_energy} LANDSCAPES", cw // 2, 180, color=col2, size=20, center=True)
                self.font.draw_hires_text(canvas, f"NEXT LANDSCAPE: {next_str}", cw // 2, 260, color=col3, size=26, center=True)
                self.font.draw_hires_text(canvas, f"SECRET CODE: {sim.next_secret_code}", cw // 2, 320, color=col1, size=30, center=True)
                if sim.used_training_on_level or sim.training_mode:
                    self.font.draw_hires_text(canvas, "TRAINING MODE — HIGH SCORE NOT RECORDED", cw // 2, 385, color=col3, size=18, center=True)
                self.font.draw_hires_text(canvas, "PRESS SPACE OR RETURN TO ADVANCE TO NEXT LANDSCAPE", cw // 2, ch - 90, color=col2, size=16, center=True)
            else:
                self.font.draw_text(canvas, f"LANDSCAPE {sim.landscape.landscape_str} WON!", cw // 2, 36, color=col1, scale=2, center=True)
                self.font.draw_text(canvas, f"ENERGY SKIP: +{sim.player_energy} LEVELS", cw // 2, 78, color=col2, center=True)
                self.font.draw_text(canvas, f"NEXT: {next_str}", cw // 2, 108, color=col3, scale=2, center=True)
                self.font.draw_text(canvas, "SECRET CODE:", cw // 2, 144, color=col2, center=True)
                self.font.draw_text(canvas, sim.next_secret_code, cw // 2, 162, color=col1, scale=2, center=True)
                if sim.used_training_on_level or sim.training_mode:
                    self.font.draw_text(canvas, "TRAINING MODE - NO HIGH SCORE", cw // 2, 196, color=col3, center=True)
                self.font.draw_text(canvas, "PRESS SPACE FOR NEXT LEVEL", cw // 2, ch - 22, color=col1, center=True)
        else:
            if hires:
                self.font.draw_hires_text(canvas, "Y O U   H A V E   B E E N   A B S O R B E D", cw // 2, 140, color=col3, size=28, center=True)
                self.font.draw_hires_text(canvas, sim.game_over_reason, cw // 2, 220, color=col1, size=18, center=True)
                self.font.draw_hires_text(canvas, f"LANDSCAPE {sim.landscape.landscape_str} SECRET CODE: {sim.landscape.secret_code}", cw // 2, 280, color=col2, size=18, center=True)
                self.font.draw_hires_text(canvas, "PRESS SPACE TO RETRY LANDSCAPE   |   ESC FOR TITLE", cw // 2, ch - 90, color=col1, size=16, center=True)
            else:
                self.font.draw_text(canvas, "ABSORBED!", cw // 2, 46, color=col3, scale=2, center=True)
                self.font.draw_text(canvas, sim.game_over_reason[:35], cw // 2, 92, color=col1, center=True)
                self.font.draw_text(canvas, f"CODE FOR {sim.landscape.landscape_str}: {sim.landscape.secret_code}", cw // 2, 124, color=col2, center=True)
                self.font.draw_text(canvas, "SPACE:RETRY   ESC:TITLE", cw // 2, ch - 22, color=col1, center=True)

    # ------------------------------------------------------------------------
    # 6502 Algorithm Experiment Lab (`F3`)
    # ------------------------------------------------------------------------

    def render_lab_screen(
        self,
        screen: pygame.Surface,
        sim: SentinelGameplay,
        lab_obj_type: ObjectType,
        lab_yaw: float,
    ) -> None:
        """
        Render the interactive 6502 Algorithm Experiment Lab (`F3`), showcasing:
          - Live 40-bit LFSR seed state & 11-step `GenerateLandscape` elevation heatmap
          - Tile shape histogram (`GetTileShape` flat vs sloped counts)
          - Interactive 3D Polar-Vertex Object Inspector (`ObjectType 0..6`)
        """
        vp = screen.subsurface(pygame.Rect(0, 0, VIEWPORT_W, VIEWPORT_H))
        vp.fill((10, 14, 22))
        pal = self.get_palette(sim.landscape.palette_index)
        _, col1, col2, col3 = pal

        self.font.draw_hires_text(
            vp,
            "6502 ALGORITHM EXPERIMENT LAB — CRAMMOND'S SENTINEL ENGINE",
            VIEWPORT_W // 2,
            20,
            color=col1,
            size=22,
            center=True,
        )

        # Left Panel: 31x31 Tile Elevation & Shape Heatmap
        map_x, map_y = 48, 86
        cell = 13
        flat_count = 0
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                t = sim.landscape.tiles[tz][tx]
                if t.is_flat:
                    flat_count += 1
                    v = min(255, 65 + t.base_altitude * 16)
                    c = (40, v, 110)
                else:
                    v = min(255, 40 + t.base_altitude * 14)
                    c = (v, int(v * 0.65), 40)
                rect = pygame.Rect(map_x + tx * (cell + 1), map_y + tz * (cell + 1), cell, cell)
                pygame.draw.rect(vp, self.apply_phosphor(c), rect)

        # Highlight Sentinel and Player tiles on heatmap
        stx, stz = sim.landscape.sentinel_tile
        pygame.draw.rect(
            vp, (255, 60, 60), (map_x + stx * (cell + 1), map_y + stz * (cell + 1), cell, cell), 2
        )
        pygame.draw.rect(
            vp, (255, 255, 255), (map_x + sim.player_tx * (cell + 1), map_y + sim.player_tz * (cell + 1), cell, cell), 2
        )

        self.font.draw_hires_text(
            vp,
            f"31x31 TILE GRID — FLAT PLATEAU TILES (GREEN): {flat_count} / {GRID_TILES * GRID_TILES}",
            map_x,
            map_y + GRID_TILES * (cell + 1) + 12,
            color=col2,
            size=14,
        )

        # Right Panel: 40-bit LFSR Telemetry + 3D Polar Blueprint Turntable
        rx = 520
        info_lines = [
            f"LANDSCAPE NUMBER (BCD):  {sim.landscape.landscape_str} (0x{sim.landscape.landscape_num:04d})",
            f"8-DIGIT SECRET CODE:     {sim.landscape.secret_code}",
            f"TILE DATA MULTIPLIER:    {sim.landscape.tile_data_multiplier} (RANGE 14..36)",
            f"ENEMY COUNT:             {sim.landscape.enemy_count} (PALETTE #{sim.landscape.palette_index})",
            f"40-BIT LFSR BYTES:       {[f'0x{b:02X}' for b in sim.lfsr.bytes]}",
            f"INSPECTING OBJECT (1-7): {lab_obj_type.value} = {lab_obj_type.name} (ENERGY: {OBJECT_BLUEPRINTS[lab_obj_type].bounding_height:.2f}H)",
        ]
        for i, line in enumerate(info_lines):
            self.font.draw_hires_text(vp, line, rx, 90 + i * 28, color=(230, 235, 245), size=14)

        # Render 3D Polar Object Blueprint preview box
        preview_rect = pygame.Rect(rx, 280, 440, 380)
        pygame.draw.rect(vp, (4, 6, 12), preview_rect, border_radius=6)
        pygame.draw.rect(vp, col1, preview_rect, 2, border_radius=6)
        sub = vp.subsurface(preview_rect)
        demo_obj = WorldObject(999, lab_obj_type, 0, 0, 0.0, yaw=lab_yaw)
        self._draw_world_object(
            sub, demo_obj, 0.5, 0.75, -1.95, 0.0, 1.0, -0.08, 0.996, 440, 380, 220, 380.0, pal, True
        )

        self.font.draw_hires_text(
            vp,
            "KEYS 1-7 : SELECT 3D OBJECT BLUEPRINT   |   N / P : NEXT / PREV LANDSCAPE   |   ESC / F3 : RETURN",
            VIEWPORT_W // 2,
            VIEWPORT_H - 42,
            color=col1,
            size=15,
            center=True,
        )

    # ------------------------------------------------------------------------
    # CRT Scanlines Post-Processor
    # ------------------------------------------------------------------------

    def _draw_scanlines(self, screen: pygame.Surface) -> None:
        if self._scanline_overlay is None:
            overlay = pygame.Surface((VIEWPORT_W, VIEWPORT_H), pygame.SRCALPHA)
            for y in range(0, VIEWPORT_H, 4):
                pygame.draw.line(overlay, (0, 0, 0, 58), (0, y + 3), (VIEWPORT_W, y + 3), 1)
            self._scanline_overlay = overlay
        screen.blit(self._scanline_overlay, (0, 0))

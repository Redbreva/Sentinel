"""
3D Polar-Coordinate Object Blueprints for The Sentinel (1986).

Provides two complete blueprint banks:
  1. `OBJECT_BLUEPRINTS` (Authentic 1986 BBC Mode 5):
     Low-polygon 4-to-8-sided polar meshes mapped to the 4-colour BBC palette (`1, 2, 3`).
  2. `OBJECT_BLUEPRINTS_HIRES` (Native macOS Hi-Res Mode):
     High-resolution multi-panel 3D meshes (60 to 128 panels per object) with natural
     material colour gradients (forest/emerald greens + wood-brown bark for Trees,
     earthy sandstone/ochre browns for Boulders, brushed silver/titanium steel for
     Robots, burnished bronze/copper for Sentries, imperial gold/indigo for The Sentinel,
     and stepped marble/slate for The Pedestal), shaded in 3D by panel surface normals.
"""

from __future__ import annotations
from dataclasses import dataclass
import math
from typing import Dict, List, Optional, Tuple

from .cpu6502_math import cos_angle, sin_angle
from .landscape import ObjectType


RGB = Tuple[int, int, int]


@dataclass(frozen=True)
class PolarVertex:
    """Cylindrical vertex (yaw_offset in 0..255, radius in tile units, height in altitude units)."""
    yaw_offset: float
    radius: float
    height: float


@dataclass(frozen=True)
class ObjectPolygon:
    """
    A 3D polygon face belonging to an ObjectBlueprint.
    - `vertex_indices`: Counter-clockwise vertex indices when viewed from outside
    - `colour_role`: Logical BBC Mode 5 colour index (1, 2, or 3)
    - `is_front_face`: True for visor/beak/eyes on the front of Robots, Sentries, Sentinel, Meanies
    - `hires_rgb`: Natural RGB base colour for Hi-Res multi-panel gradient rendering
    """
    vertex_indices: Tuple[int, ...]
    colour_role: int  # 1, 2, or 3 in the 4-colour BBC Mode 5 palette
    is_front_face: bool = False
    hires_rgb: Optional[RGB] = None


@dataclass(frozen=True)
class ObjectBlueprint:
    """Complete polar-coordinate 3D mesh for one of the 7 Sentinel object types."""
    obj_type: ObjectType
    name: str
    vertices: Tuple[PolarVertex, ...]
    polygons: Tuple[ObjectPolygon, ...]
    bounding_height: float

    def world_vertices(
        self,
        center_x: float,
        base_y: float,
        center_z: float,
        yaw_256: float,
    ) -> List[Tuple[float, float, float]]:
        """
        Transform polar vertices into 3D world coordinates `(wx, wy, wz)`
        using Crammond's polar rotation trick (`angle = yaw + yaw_offset`).
        """
        out: List[Tuple[float, float, float]] = []
        for pv in self.vertices:
            if pv.radius == 0.0:
                out.append((center_x, base_y + pv.height, center_z))
            else:
                ang = (yaw_256 + pv.yaw_offset) % 256.0
                wx = center_x + pv.radius * sin_angle(ang)
                wz = center_z + pv.radius * cos_angle(ang)
                wy = base_y + pv.height
                out.append((wx, wy, wz))
        return out


def _lerp_rgb(c0: RGB, c1: RGB, t: float) -> RGB:
    t = max(0.0, min(1.0, t))
    return (
        int(round(c0[0] + (c1[0] - c0[0]) * t)),
        int(round(c0[1] + (c1[1] - c0[1]) * t)),
        int(round(c0[2] + (c1[2] - c0[2]) * t)),
    )


# ============================================================================
# 1. Authentic 1986 BBC Mode 5 Blueprints (`OBJECT_BLUEPRINTS`)
# ============================================================================

def _build_tree_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(32.0,  0.09, 0.00),
        PolarVertex(96.0,  0.09, 0.00),
        PolarVertex(160.0, 0.09, 0.00),
        PolarVertex(224.0, 0.09, 0.00),
        PolarVertex(32.0,  0.07, 0.32),
        PolarVertex(96.0,  0.07, 0.32),
        PolarVertex(160.0, 0.07, 0.32),
        PolarVertex(224.0, 0.07, 0.32),
        PolarVertex(32.0,  0.34, 0.28),
        PolarVertex(96.0,  0.34, 0.28),
        PolarVertex(160.0, 0.34, 0.28),
        PolarVertex(224.0, 0.34, 0.28),
        PolarVertex(32.0,  0.24, 0.62),
        PolarVertex(96.0,  0.24, 0.62),
        PolarVertex(160.0, 0.24, 0.62),
        PolarVertex(224.0, 0.24, 0.62),
        PolarVertex(0.0,   0.00, 0.98),
    )
    polys = (
        ObjectPolygon((0, 1, 5, 4), 2),
        ObjectPolygon((1, 2, 6, 5), 1),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 1),
        ObjectPolygon((8, 9, 13, 12), 3),
        ObjectPolygon((9, 10, 14, 13), 2),
        ObjectPolygon((10, 11, 15, 14), 3),
        ObjectPolygon((11, 8, 12, 15), 2),
        ObjectPolygon((12, 13, 16), 2),
        ObjectPolygon((13, 14, 16), 3),
        ObjectPolygon((14, 15, 16), 2),
        ObjectPolygon((15, 12, 16), 3),
    )
    return ObjectBlueprint(ObjectType.TREE, "TREE", verts, polys, 1.0)


def _build_boulder_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(16.0,  0.42, 0.00),
        PolarVertex(48.0,  0.42, 0.00),
        PolarVertex(80.0,  0.42, 0.00),
        PolarVertex(112.0, 0.42, 0.00),
        PolarVertex(144.0, 0.42, 0.00),
        PolarVertex(176.0, 0.42, 0.00),
        PolarVertex(208.0, 0.42, 0.00),
        PolarVertex(240.0, 0.42, 0.00),
        PolarVertex(16.0,  0.45, 0.55),
        PolarVertex(48.0,  0.45, 0.55),
        PolarVertex(80.0,  0.45, 0.55),
        PolarVertex(112.0, 0.45, 0.55),
        PolarVertex(144.0, 0.45, 0.55),
        PolarVertex(176.0, 0.45, 0.55),
        PolarVertex(208.0, 0.45, 0.55),
        PolarVertex(240.0, 0.45, 0.55),
        PolarVertex(16.0,  0.38, 1.00),
        PolarVertex(48.0,  0.38, 1.00),
        PolarVertex(80.0,  0.38, 1.00),
        PolarVertex(112.0, 0.38, 1.00),
        PolarVertex(144.0, 0.38, 1.00),
        PolarVertex(176.0, 0.38, 1.00),
        PolarVertex(208.0, 0.38, 1.00),
        PolarVertex(240.0, 0.38, 1.00),
    )
    polys_list: List[ObjectPolygon] = []
    for i in range(8):
        ni = (i + 1) & 7
        col_low = 2 if (i % 2 == 0) else 1
        col_hi = 3 if (i % 2 == 0) else 2
        polys_list.append(ObjectPolygon((i, ni, 8 + ni, 8 + i), col_low))
        polys_list.append(ObjectPolygon((8 + i, 8 + ni, 16 + ni, 16 + i), col_hi))
    polys_list.append(ObjectPolygon((16, 17, 18, 19, 20, 21, 22, 23), 3))
    return ObjectBlueprint(ObjectType.BOULDER, "BOULDER", verts, tuple(polys_list), 1.0)


def _build_robot_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(32.0,  0.22, 0.00),
        PolarVertex(96.0,  0.22, 0.00),
        PolarVertex(160.0, 0.22, 0.00),
        PolarVertex(224.0, 0.22, 0.00),
        PolarVertex(32.0,  0.15, 0.36),
        PolarVertex(96.0,  0.15, 0.36),
        PolarVertex(160.0, 0.15, 0.36),
        PolarVertex(224.0, 0.15, 0.36),
        PolarVertex(32.0,  0.30, 0.72),
        PolarVertex(96.0,  0.30, 0.72),
        PolarVertex(160.0, 0.30, 0.72),
        PolarVertex(224.0, 0.30, 0.72),
        PolarVertex(32.0,  0.18, 0.90),
        PolarVertex(96.0,  0.18, 0.90),
        PolarVertex(160.0, 0.18, 0.90),
        PolarVertex(224.0, 0.18, 0.90),
        PolarVertex(0.0,   0.30, 0.82),
        PolarVertex(0.0,   0.00, 1.05),
    )
    polys = (
        ObjectPolygon((0, 1, 5, 4), 2),
        ObjectPolygon((1, 2, 6, 5), 1),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 3, is_front_face=True),
        ObjectPolygon((4, 5, 9, 8), 3),
        ObjectPolygon((5, 6, 10, 9), 2),
        ObjectPolygon((6, 7, 11, 10), 3),
        ObjectPolygon((7, 4, 8, 11), 2, is_front_face=True),
        ObjectPolygon((8, 9, 13, 12), 2),
        ObjectPolygon((9, 10, 14, 13), 3),
        ObjectPolygon((10, 11, 15, 14), 2),
        ObjectPolygon((11, 8, 16), 1, is_front_face=True),
        ObjectPolygon((8, 12, 16), 3, is_front_face=True),
        ObjectPolygon((15, 11, 16), 3, is_front_face=True),
        ObjectPolygon((12, 15, 16), 1, is_front_face=True),
        ObjectPolygon((12, 13, 17), 3),
        ObjectPolygon((13, 14, 17), 2),
        ObjectPolygon((14, 15, 17), 3),
        ObjectPolygon((15, 12, 17), 1, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.ROBOT, "ROBOT", verts, polys, 1.05)


def _build_meanie_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(0.0,   0.24, 0.05),
        PolarVertex(64.0,  0.24, 0.05),
        PolarVertex(128.0, 0.24, 0.05),
        PolarVertex(192.0, 0.24, 0.05),
        PolarVertex(0.0,   0.44, 0.48),
        PolarVertex(64.0,  0.40, 0.48),
        PolarVertex(128.0, 0.28, 0.48),
        PolarVertex(192.0, 0.40, 0.48),
        PolarVertex(0.0,   0.00, 0.92),
    )
    polys = (
        ObjectPolygon((0, 1, 5, 4), 3, is_front_face=True),
        ObjectPolygon((1, 2, 6, 5), 2),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 1, is_front_face=True),
        ObjectPolygon((4, 5, 8), 1, is_front_face=True),
        ObjectPolygon((5, 6, 8), 3),
        ObjectPolygon((6, 7, 8), 2),
        ObjectPolygon((7, 4, 8), 3, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.MEANIE, "MEANIE", verts, polys, 0.92)


def _build_sentry_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(32.0,  0.26, 0.00),
        PolarVertex(96.0,  0.26, 0.00),
        PolarVertex(160.0, 0.26, 0.00),
        PolarVertex(224.0, 0.26, 0.00),
        PolarVertex(32.0,  0.18, 0.52),
        PolarVertex(96.0,  0.18, 0.52),
        PolarVertex(160.0, 0.18, 0.52),
        PolarVertex(224.0, 0.18, 0.52),
        PolarVertex(32.0,  0.34, 0.85),
        PolarVertex(96.0,  0.34, 0.85),
        PolarVertex(160.0, 0.34, 0.85),
        PolarVertex(224.0, 0.34, 0.85),
        PolarVertex(32.0,  0.20, 1.06),
        PolarVertex(96.0,  0.20, 1.06),
        PolarVertex(160.0, 0.20, 1.06),
        PolarVertex(224.0, 0.20, 1.06),
        PolarVertex(0.0,   0.38, 0.96),
        PolarVertex(0.0,   0.00, 1.24),
    )
    polys = (
        ObjectPolygon((0, 1, 5, 4), 2),
        ObjectPolygon((1, 2, 6, 5), 1),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 3, is_front_face=True),
        ObjectPolygon((4, 5, 9, 8), 3),
        ObjectPolygon((5, 6, 10, 9), 2),
        ObjectPolygon((6, 7, 11, 10), 3),
        ObjectPolygon((7, 4, 8, 11), 1, is_front_face=True),
        ObjectPolygon((8, 9, 13, 12), 2),
        ObjectPolygon((9, 10, 14, 13), 3),
        ObjectPolygon((10, 11, 15, 14), 2),
        ObjectPolygon((11, 8, 16), 1, is_front_face=True),
        ObjectPolygon((8, 12, 16), 3, is_front_face=True),
        ObjectPolygon((15, 11, 16), 3, is_front_face=True),
        ObjectPolygon((12, 15, 16), 1, is_front_face=True),
        ObjectPolygon((12, 13, 17), 3),
        ObjectPolygon((13, 14, 17), 2),
        ObjectPolygon((14, 15, 17), 3),
        ObjectPolygon((15, 12, 17), 1, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.SENTRY, "SENTRY", verts, polys, 1.24)


def _build_sentinel_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(32.0,  0.28, 0.00),
        PolarVertex(96.0,  0.28, 0.00),
        PolarVertex(160.0, 0.28, 0.00),
        PolarVertex(224.0, 0.28, 0.00),
        PolarVertex(32.0,  0.17, 0.56),
        PolarVertex(96.0,  0.17, 0.56),
        PolarVertex(160.0, 0.17, 0.56),
        PolarVertex(224.0, 0.17, 0.56),
        PolarVertex(32.0,  0.40, 0.96),
        PolarVertex(96.0,  0.40, 0.96),
        PolarVertex(160.0, 0.40, 0.96),
        PolarVertex(224.0, 0.40, 0.96),
        PolarVertex(32.0,  0.22, 1.18),
        PolarVertex(96.0,  0.22, 1.18),
        PolarVertex(160.0, 0.22, 1.18),
        PolarVertex(224.0, 0.22, 1.18),
        PolarVertex(0.0,   0.42, 1.08),
        PolarVertex(0.0,   0.00, 1.42),
    )
    polys = (
        ObjectPolygon((0, 1, 5, 4), 3),
        ObjectPolygon((1, 2, 6, 5), 2),
        ObjectPolygon((2, 3, 7, 6), 3),
        ObjectPolygon((3, 0, 4, 7), 1, is_front_face=True),
        ObjectPolygon((4, 5, 9, 8), 2),
        ObjectPolygon((5, 6, 10, 9), 3),
        ObjectPolygon((6, 7, 11, 10), 2),
        ObjectPolygon((7, 4, 8, 11), 3, is_front_face=True),
        ObjectPolygon((8, 9, 13, 12), 3),
        ObjectPolygon((9, 10, 14, 13), 2),
        ObjectPolygon((10, 11, 15, 14), 3),
        ObjectPolygon((11, 8, 16), 1, is_front_face=True),
        ObjectPolygon((8, 12, 16), 3, is_front_face=True),
        ObjectPolygon((15, 11, 16), 3, is_front_face=True),
        ObjectPolygon((12, 15, 16), 1, is_front_face=True),
        ObjectPolygon((12, 13, 17), 2),
        ObjectPolygon((13, 14, 17), 3),
        ObjectPolygon((14, 15, 17), 2),
        ObjectPolygon((15, 12, 17), 1, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.SENTINEL, "THE SENTINEL", verts, polys, 1.42)


def _build_pedestal_blueprint_bbc() -> ObjectBlueprint:
    verts = (
        PolarVertex(16.0,  0.48, 0.00),
        PolarVertex(48.0,  0.48, 0.00),
        PolarVertex(80.0,  0.48, 0.00),
        PolarVertex(112.0, 0.48, 0.00),
        PolarVertex(144.0, 0.48, 0.00),
        PolarVertex(176.0, 0.48, 0.00),
        PolarVertex(208.0, 0.48, 0.00),
        PolarVertex(240.0, 0.48, 0.00),
        PolarVertex(16.0,  0.38, 0.50),
        PolarVertex(48.0,  0.38, 0.50),
        PolarVertex(80.0,  0.38, 0.50),
        PolarVertex(112.0, 0.38, 0.50),
        PolarVertex(144.0, 0.38, 0.50),
        PolarVertex(176.0, 0.38, 0.50),
        PolarVertex(208.0, 0.38, 0.50),
        PolarVertex(240.0, 0.38, 0.50),
    )
    polys_list: List[ObjectPolygon] = []
    for i in range(8):
        ni = (i + 1) & 7
        col = 3 if (i % 2 == 0) else 1
        polys_list.append(ObjectPolygon((i, ni, 8 + ni, 8 + i), col))
    polys_list.append(ObjectPolygon((8, 9, 10, 11, 12, 13, 14, 15), 2))
    return ObjectBlueprint(ObjectType.PEDESTAL, "PEDESTAL", verts, tuple(polys_list), 0.50)


# ============================================================================
# 2. Multi-Panel Gradient Hi-Res Blueprints (`OBJECT_BLUEPRINTS_HIRES`)
# ============================================================================

def _build_lathe_blueprint(
    obj_type: ObjectType,
    name: str,
    bounding_height: float,
    n_seg: int,
    rings: List[Tuple[float, float, RGB, Optional[RGB]]],
    cap_top: bool = True,
    Apex_height_and_rgb: Optional[Tuple[float, RGB, Optional[RGB]]] = None,
    front_sector_half_width: int = 1,
    radial_modulation: float = 0.0,
) -> ObjectBlueprint:
    """
    Construct a multi-panel polar 3D mesh with `n_seg` radial panels around the
    circumference and `len(rings)` vertical elevation tiers.
    Each ring is `(radius, height, body_rgb, front_visor_rgb)`:
      - Adjacent rings form `n_seg` quad panels with interpolated vertical gradient RGBs.
      - If `front_visor_rgb` is set on a tier, the front-facing panels around `yaw=0`
        use `front_visor_rgb` and `is_front_face=True`.
    """
    verts: List[PolarVertex] = []
    polys: List[ObjectPolygon] = []

    step_yaw = 256.0 / float(n_seg)

    for r_idx, (rad, h, _, _) in enumerate(rings):
        for s_idx in range(n_seg):
            yaw = (s_idx * step_yaw) % 256.0
            # Optional organic rock/foliage radial fluting
            mod = 1.0
            if radial_modulation != 0.0 and 0 < r_idx < len(rings) - 1:
                mod = 1.0 + radial_modulation * math.sin(s_idx * 2.0 * math.pi / (n_seg / 3.0) + r_idx * 1.1)
            verts.append(PolarVertex(yaw, rad * mod, h))

    # Connect adjacent vertical rings into multi-panel strips
    for r_idx in range(len(rings) - 1):
        _, _, c0, f0 = rings[r_idx]
        _, _, c1, f1 = rings[r_idx + 1]
        band_rgb = _lerp_rgb(c0, c1, 0.55)
        front_rgb = _lerp_rgb(f0, f1, 0.55) if (f0 is not None and f1 is not None) else (f1 or f0)

        base0 = r_idx * n_seg
        base1 = (r_idx + 1) * n_seg

        for s_idx in range(n_seg):
            ns_idx = (s_idx + 1) % n_seg
            v00 = base0 + s_idx
            v01 = base0 + ns_idx
            v11 = base1 + ns_idx
            v10 = base1 + s_idx

            # Check if this panel is within the forward visor sector around yaw=0
            dist_from_front = min(s_idx, n_seg - s_idx)
            is_front = (front_rgb is not None) and (dist_from_front <= front_sector_half_width)
            panel_rgb = front_rgb if (is_front and front_rgb is not None) else band_rgb
            role = 1 if is_front else (3 if ((r_idx + s_idx) % 2 == 0) else 2)

            polys.append(
                ObjectPolygon(
                    vertex_indices=(v00, v01, v11, v10),
                    colour_role=role,
                    is_front_face=is_front,
                    hires_rgb=panel_rgb,
                )
            )

    if Apex_height_and_rgb is not None:
        apex_h, apex_rgb, apex_front_rgb = Apex_height_and_rgb
        apex_idx = len(verts)
        verts.append(PolarVertex(0.0, 0.0, apex_h))
        top_ring_base = (len(rings) - 1) * n_seg
        for s_idx in range(n_seg):
            ns_idx = (s_idx + 1) % n_seg
            dist_from_front = min(s_idx, n_seg - s_idx)
            is_front = (apex_front_rgb is not None) and (dist_from_front <= front_sector_half_width)
            panel_rgb = apex_front_rgb if (is_front and apex_front_rgb is not None) else apex_rgb
            polys.append(
                ObjectPolygon(
                    vertex_indices=(top_ring_base + s_idx, top_ring_base + ns_idx, apex_idx),
                    colour_role=1 if is_front else 3,
                    is_front_face=is_front,
                    hires_rgb=panel_rgb,
                )
            )
    elif cap_top and len(rings) >= 1:
        # Subdivide flat top table into `n_seg` pie triangles around a center vertex for smooth gradient
        _, top_h, top_rgb, _ = rings[-1]
        center_idx = len(verts)
        verts.append(PolarVertex(0.0, 0.0, top_h))
        top_ring_base = (len(rings) - 1) * n_seg
        for s_idx in range(n_seg):
            ns_idx = (s_idx + 1) % n_seg
            # Subtle radial facet tone variation on flat top table
            shade_t = 0.04 * math.cos(s_idx * 2.0 * math.pi / n_seg)
            tri_rgb = (
                max(0, min(255, int(top_rgb[0] * (1.0 + shade_t)))),
                max(0, min(255, int(top_rgb[1] * (1.0 + shade_t)))),
                max(0, min(255, int(top_rgb[2] * (1.0 + shade_t)))),
            )
            polys.append(
                ObjectPolygon(
                    vertex_indices=(top_ring_base + s_idx, top_ring_base + ns_idx, center_idx),
                    colour_role=3,
                    is_front_face=False,
                    hires_rgb=tri_rgb,
                )
            )

    return ObjectBlueprint(obj_type, name, tuple(verts), tuple(polys), bounding_height)


def _build_tree_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res TREE (84 panels):
      - Warm wood-brown flared trunk (3 tiers)
      - 3-tier layered conifer canopy graduating from deep forest green to sunlit emerald apex
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.11, 0.00, (92,  56,  28), None),   # Flared root base (dark bark brown)
        (0.07, 0.16, (118, 74,  38), None),   # Mid trunk (warm wood brown)
        (0.06, 0.28, (134, 86,  46), None),   # Upper trunk collar
        (0.36, 0.26, (26,  98,  38), None),   # Lower canopy skirt (deep forest shadow green)
        (0.22, 0.50, (44,  142, 54), None),   # Lower canopy taper (pine green)
        (0.30, 0.48, (36,  128, 48), None),   # Mid canopy flare (rich conifer green)
        (0.16, 0.74, (68,  182, 74), None),   # Upper canopy waist (vibrant leaf green)
        (0.22, 0.72, (58,  166, 66), None),   # Crown flare
    ]
    return _build_lathe_blueprint(
        ObjectType.TREE,
        "TREE",
        1.0,
        n_seg=12,
        rings=rings,
        Apex_height_and_rgb=(1.00, (112, 224, 96), None),
        radial_modulation=0.05,
    )


def _build_boulder_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res BOULDER (80 panels):
      - 16-around chiseled sandstone/granite boulder in warm earthy browns & ochre
      - Flat 16-triangle top plateau at height=1.00 for stacking
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.41, 0.00, (98,  72,  48),  None),  # Deep umber rock base
        (0.46, 0.28, (132, 98,  68),  None),  # Lower granite belly
        (0.45, 0.62, (162, 124, 88),  None),  # Mid warm sandstone bevel
        (0.41, 0.88, (186, 148, 108), None),  # Upper ochre shoulder
        (0.37, 1.00, (206, 170, 128), None),  # Sunlit flat plateau rim
    ]
    return _build_lathe_blueprint(
        ObjectType.BOULDER,
        "BOULDER",
        1.0,
        n_seg=16,
        rings=rings,
        cap_top=True,
        Apex_height_and_rgb=None,
        radial_modulation=0.035,
    )


def _build_robot_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res ROBOT (84 panels):
      - Sculpted 12-around metallic synthoid in brushed silver, steel grey, and chrome
      - Glowing electric-cyan directional visor across the front panels
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.23, 0.00, (96,  106, 122), None),              # Dark steel pedestal foot
        (0.18, 0.20, (124, 136, 154), None),              # Lower leg column
        (0.14, 0.42, (148, 160, 178), (70, 150, 195)),    # Tapered metallic waist
        (0.31, 0.72, (186, 198, 216), (40, 210, 250)),    # Broad titanium shoulders
        (0.28, 0.84, (204, 216, 232), (25, 240, 255)),    # Glowing cyan visor band
        (0.20, 0.94, (218, 228, 242), (90, 225, 255)),    # Upper chrome temple
    ]
    return _build_lathe_blueprint(
        ObjectType.ROBOT,
        "ROBOT",
        1.05,
        n_seg=12,
        rings=rings,
        Apex_height_and_rgb=(1.05, (236, 242, 252), (160, 240, 255)),
        front_sector_half_width=1,
    )


def _build_meanie_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res MEANIE (60 panels):
      - Low-slung spinning predator in dark obsidian, crimson, and fiery amber
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.20, 0.02, (74,  16,  20),  None),              # Obsidian base
        (0.32, 0.20, (138, 24,  28),  (215, 75,  22)),    # Lower crimson collar
        (0.40, 0.36, (186, 38,  32),  (245, 145, 30)),    # Crimson lower jaw
        (0.45, 0.52, (224, 56,  34),  (255, 215, 45)),    # Wide aggressive fin ring + glowing maw
        (0.26, 0.74, (182, 38,  30),  (255, 145, 30)),    # Upper fin ridge
    ]
    return _build_lathe_blueprint(
        ObjectType.MEANIE,
        "MEANIE",
        0.92,
        n_seg=12,
        rings=rings,
        Apex_height_and_rgb=(0.92, (245, 90, 35), (255, 220, 60)),
        front_sector_half_width=1,
        radial_modulation=0.12,
    )


def _build_sentry_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res SENTRY (98 panels):
      - 14-around sculpted guardian in burnished bronze, copper, and antique gold
      - Glowing ruby-amber scanning visor on the front gaze sector
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.27, 0.00, (88,  54,  32),  None),              # Dark bronze plinth
        (0.21, 0.26, (124, 76,  42),  None),              # Lower bronze column
        (0.17, 0.54, (158, 98,  52),  (195, 75,  38)),    # Narrowed copper waist
        (0.35, 0.84, (198, 132, 68),  (245, 70,  40)),    # Broad guardian shoulder armor
        (0.32, 0.96, (218, 154, 82),  (255, 50,  35)),    # Ruby-fire gaze visor band
        (0.21, 1.10, (232, 174, 96),  (255, 130, 50)),    # Polished bronze brow
    ]
    return _build_lathe_blueprint(
        ObjectType.SENTRY,
        "SENTRY",
        1.24,
        n_seg=14,
        rings=rings,
        Apex_height_and_rgb=(1.24, (248, 204, 118), (255, 175, 75)),
        front_sector_half_width=1,
    )


def _build_sentinel_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res THE SENTINEL (128 panels):
      - 16-around towering overlord in royal indigo-slate, burnished gold, and radiant crown gold
      - Blazing crimson-gold hawk visor on the front gaze sector
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.29, 0.00, (74,  58,  112), None),              # Royal indigo-slate robe base
        (0.23, 0.28, (112, 84,  92),  None),              # Lower monolith column
        (0.17, 0.56, (156, 118, 52),  (210, 75,  45)),    # Burnished gold waist
        (0.30, 0.78, (192, 148, 58),  (240, 85,  45)),    # Chest plate flare
        (0.41, 0.96, (222, 178, 66),  (255, 55,  40)),    # Swept imperial shoulder wings
        (0.36, 1.08, (238, 196, 78),  (255, 230, 65)),    # Blazing golden-crimson hawk visor
        (0.22, 1.22, (246, 212, 92),  (255, 160, 55)),    # High temple collar
    ]
    return _build_lathe_blueprint(
        ObjectType.SENTINEL,
        "THE SENTINEL",
        1.42,
        n_seg=16,
        rings=rings,
        Apex_height_and_rgb=(1.42, (255, 234, 128), (255, 200, 80)),
        front_sector_half_width=1,
    )


def _build_pedestal_blueprint_hires() -> ObjectBlueprint:
    """
    Hi-Res PEDESTAL (80 panels):
      - 16-around stepped obsidian/marble dais with warm gold-trimmed top table
    """
    rings: List[Tuple[float, float, RGB, Optional[RGB]]] = [
        (0.48, 0.00, (68,  74,  90),  None),              # Wide obsidian-slate base
        (0.46, 0.18, (104, 112, 132), None),              # Lower fluted marble step
        (0.42, 0.36, (148, 158, 178), None),              # Upper marble bevel
        (0.38, 0.50, (218, 204, 162), None),              # Gold-trimmed marble platform top
    ]
    return _build_lathe_blueprint(
        ObjectType.PEDESTAL,
        "PEDESTAL",
        0.50,
        n_seg=16,
        rings=rings,
        cap_top=True,
        Apex_height_and_rgb=None,
    )


OBJECT_BLUEPRINTS: Dict[ObjectType, ObjectBlueprint] = {
    ObjectType.TREE: _build_tree_blueprint_bbc(),
    ObjectType.BOULDER: _build_boulder_blueprint_bbc(),
    ObjectType.ROBOT: _build_robot_blueprint_bbc(),
    ObjectType.MEANIE: _build_meanie_blueprint_bbc(),
    ObjectType.SENTRY: _build_sentry_blueprint_bbc(),
    ObjectType.SENTINEL: _build_sentinel_blueprint_bbc(),
    ObjectType.PEDESTAL: _build_pedestal_blueprint_bbc(),
}

OBJECT_BLUEPRINTS_HIRES: Dict[ObjectType, ObjectBlueprint] = {
    ObjectType.TREE: _build_tree_blueprint_hires(),
    ObjectType.BOULDER: _build_boulder_blueprint_hires(),
    ObjectType.ROBOT: _build_robot_blueprint_hires(),
    ObjectType.MEANIE: _build_meanie_blueprint_hires(),
    ObjectType.SENTRY: _build_sentry_blueprint_hires(),
    ObjectType.SENTINEL: _build_sentinel_blueprint_hires(),
    ObjectType.PEDESTAL: _build_pedestal_blueprint_hires(),
}

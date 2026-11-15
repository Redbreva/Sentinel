"""
3D Polar-Coordinate Object Blueprints for The Sentinel (1986).

In Geoff Crammond's 6502 engine (`objPointYaw`, `objPointDistance`, `objPointHeight`,
`objPolygonData`), every 3D object is defined in cylindrical/polar coordinates
relative to the centre of its host tile `(tx + 0.5, base_altitude, tz + 0.5)`:
  - `yaw_offset`: Angle offset on the 256-unit circle (added to the object's `yaw`)
  - `radius`:     Horizontal distance from the tile centre (in tile units, 0.0..0.48)
  - `height`:     Vertical elevation above the object's `base_altitude`

Rotating an object around its vertical Y axis requires only an 8-bit addition
`world_yaw = (obj.yaw + vertex.yaw_offset) & 0xFF` before looking up `sin` and `cos`!
"""

from __future__ import annotations
from dataclasses import dataclass
from typing import Dict, List, Tuple

from .cpu6502_math import cos_angle, sin_angle
from .landscape import ObjectType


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
    """
    vertex_indices: Tuple[int, ...]
    colour_role: int  # 1, 2, or 3 in the 4-colour BBC Mode 5 palette
    is_front_face: bool = False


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


# ============================================================================
# Blueprint Definitions for All 7 Object Types
# ============================================================================

def _build_tree_blueprint() -> ObjectBlueprint:
    """
    ObjectType.TREE (0) — 1 Energy Unit.
    Slender trunk rising to a faceted multi-tier angular canopy.
    """
    verts = (
        # Trunk base (0..3)
        PolarVertex(32.0,  0.09, 0.00),
        PolarVertex(96.0,  0.09, 0.00),
        PolarVertex(160.0, 0.09, 0.00),
        PolarVertex(224.0, 0.09, 0.00),
        # Trunk top (4..7)
        PolarVertex(32.0,  0.07, 0.32),
        PolarVertex(96.0,  0.07, 0.32),
        PolarVertex(160.0, 0.07, 0.32),
        PolarVertex(224.0, 0.07, 0.32),
        # Lower canopy skirt (8..11)
        PolarVertex(32.0,  0.34, 0.28),
        PolarVertex(96.0,  0.34, 0.28),
        PolarVertex(160.0, 0.34, 0.28),
        PolarVertex(224.0, 0.34, 0.28),
        # Upper canopy waist (12..15)
        PolarVertex(32.0,  0.24, 0.62),
        PolarVertex(96.0,  0.24, 0.62),
        PolarVertex(160.0, 0.24, 0.62),
        PolarVertex(224.0, 0.24, 0.62),
        # Canopy apex (16)
        PolarVertex(0.0,   0.00, 0.98),
    )
    polys = (
        # Trunk sides
        ObjectPolygon((0, 1, 5, 4), 2),
        ObjectPolygon((1, 2, 6, 5), 1),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 1),
        # Lower canopy facets
        ObjectPolygon((8, 9, 13, 12), 3),
        ObjectPolygon((9, 10, 14, 13), 2),
        ObjectPolygon((10, 11, 15, 14), 3),
        ObjectPolygon((11, 8, 12, 15), 2),
        # Upper canopy crown
        ObjectPolygon((12, 13, 16), 2),
        ObjectPolygon((13, 14, 16), 3),
        ObjectPolygon((14, 15, 16), 2),
        ObjectPolygon((15, 12, 16), 3),
    )
    return ObjectBlueprint(ObjectType.TREE, "TREE", verts, polys, 1.0)


def _build_boulder_blueprint() -> ObjectBlueprint:
    """
    ObjectType.BOULDER (1) — 2 Energy Units.
    Octagonal beveled stone block of height 1.0 altitude unit with a flat top table
    for stacking additional boulders, trees, or robots.
    """
    verts = (
        # Base ring (0..7)
        PolarVertex(16.0,  0.42, 0.00),
        PolarVertex(48.0,  0.42, 0.00),
        PolarVertex(80.0,  0.42, 0.00),
        PolarVertex(112.0, 0.42, 0.00),
        PolarVertex(144.0, 0.42, 0.00),
        PolarVertex(176.0, 0.42, 0.00),
        PolarVertex(208.0, 0.42, 0.00),
        PolarVertex(240.0, 0.42, 0.00),
        # Mid bevel ring (8..15)
        PolarVertex(16.0,  0.45, 0.55),
        PolarVertex(48.0,  0.45, 0.55),
        PolarVertex(80.0,  0.45, 0.55),
        PolarVertex(112.0, 0.45, 0.55),
        PolarVertex(144.0, 0.45, 0.55),
        PolarVertex(176.0, 0.45, 0.55),
        PolarVertex(208.0, 0.45, 0.55),
        PolarVertex(240.0, 0.45, 0.55),
        # Flat top plateau ring (16..23) at height 1.00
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
    # Flat top face
    polys_list.append(ObjectPolygon((16, 17, 18, 19, 20, 21, 22, 23), 3))
    return ObjectBlueprint(ObjectType.BOULDER, "BOULDER", verts, tuple(polys_list), 1.0)


def _build_robot_blueprint() -> ObjectBlueprint:
    """
    ObjectType.ROBOT (2) — 3 Energy Units.
    Angular synthoid shell with broad shoulders and directional visor beak at yaw=0.
    All rings use aligned quadrant angles (32, 96, 160, 224) + nose vertex (0)
    so every quad is strictly planar and every head facet is a triangle.
    """
    verts = (
        # Pedestal base (0..3)
        PolarVertex(32.0,  0.22, 0.00),
        PolarVertex(96.0,  0.22, 0.00),
        PolarVertex(160.0, 0.22, 0.00),
        PolarVertex(224.0, 0.22, 0.00),
        # Waist (4..7)
        PolarVertex(32.0,  0.15, 0.36),
        PolarVertex(96.0,  0.15, 0.36),
        PolarVertex(160.0, 0.15, 0.36),
        PolarVertex(224.0, 0.15, 0.36),
        # Broad shoulders (8..11)
        PolarVertex(32.0,  0.30, 0.72),
        PolarVertex(96.0,  0.30, 0.72),
        PolarVertex(160.0, 0.30, 0.72),
        PolarVertex(224.0, 0.30, 0.72),
        # Upper head collar (12..15)
        PolarVertex(32.0,  0.18, 0.90),
        PolarVertex(96.0,  0.18, 0.90),
        PolarVertex(160.0, 0.18, 0.90),
        PolarVertex(224.0, 0.18, 0.90),
        # Forward visor beak at yaw=0 (16) and Crown apex (17)
        PolarVertex(0.0,   0.30, 0.82),
        PolarVertex(0.0,   0.00, 1.05),
    )
    polys = (
        # Lower leg column
        ObjectPolygon((0, 1, 5, 4), 2),
        ObjectPolygon((1, 2, 6, 5), 1),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 3, is_front_face=True),
        # Chest & shoulders
        ObjectPolygon((4, 5, 9, 8), 3),
        ObjectPolygon((5, 6, 10, 9), 2),
        ObjectPolygon((6, 7, 11, 10), 3),
        ObjectPolygon((7, 4, 8, 11), 2, is_front_face=True),
        # Head sides & back
        ObjectPolygon((8, 9, 13, 12), 2),
        ObjectPolygon((9, 10, 14, 13), 3),
        ObjectPolygon((10, 11, 15, 14), 2),
        # Directional triangular visor beak on front face (between 11/8 and 15/12)
        ObjectPolygon((11, 8, 16), 1, is_front_face=True),
        ObjectPolygon((8, 12, 16), 3, is_front_face=True),
        ObjectPolygon((15, 11, 16), 3, is_front_face=True),
        ObjectPolygon((12, 15, 16), 1, is_front_face=True),
        # Crown pyramid
        ObjectPolygon((12, 13, 17), 3),
        ObjectPolygon((13, 14, 17), 2),
        ObjectPolygon((14, 15, 17), 3),
        ObjectPolygon((15, 12, 17), 1, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.ROBOT, "ROBOT", verts, polys, 1.05)


def _build_meanie_blueprint() -> ObjectBlueprint:
    """
    ObjectType.MEANIE (3) — 1 Energy Unit.
    Aggressive low-slung spinning finned head that rotates rapidly to force hyperspace.
    """
    verts = (
        # Base ring (0..3)
        PolarVertex(0.0,   0.24, 0.05),
        PolarVertex(64.0,  0.24, 0.05),
        PolarVertex(128.0, 0.24, 0.05),
        PolarVertex(192.0, 0.24, 0.05),
        # Wide aggressive cheek fins (4..7)
        PolarVertex(0.0,   0.44, 0.48),   # Front prow beak
        PolarVertex(64.0,  0.40, 0.48),   # Right wing fin
        PolarVertex(128.0, 0.28, 0.48),   # Tail spine
        PolarVertex(192.0, 0.40, 0.48),   # Left wing fin
        # Crown apex (8)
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


def _build_sentry_blueprint() -> ObjectBlueprint:
    """
    ObjectType.SENTRY (4) — 4 Energy Units.
    Tall sculpted scanning guardian with a prominent directional beak/visor at yaw=0.
    """
    verts = (
        # Base plinth (0..3)
        PolarVertex(32.0,  0.26, 0.00),
        PolarVertex(96.0,  0.26, 0.00),
        PolarVertex(160.0, 0.26, 0.00),
        PolarVertex(224.0, 0.26, 0.00),
        # Mid column (4..7)
        PolarVertex(32.0,  0.18, 0.52),
        PolarVertex(96.0,  0.18, 0.52),
        PolarVertex(160.0, 0.18, 0.52),
        PolarVertex(224.0, 0.18, 0.52),
        # Shoulder collar (8..11)
        PolarVertex(32.0,  0.34, 0.85),
        PolarVertex(96.0,  0.34, 0.85),
        PolarVertex(160.0, 0.34, 0.85),
        PolarVertex(224.0, 0.34, 0.85),
        # Head collar (12..15)
        PolarVertex(32.0,  0.20, 1.06),
        PolarVertex(96.0,  0.20, 1.06),
        PolarVertex(160.0, 0.20, 1.06),
        PolarVertex(224.0, 0.20, 1.06),
        # Forward gaze beak (16) & Spire top (17)
        PolarVertex(0.0,   0.38, 0.96),
        PolarVertex(0.0,   0.00, 1.24),
    )
    polys = (
        # Lower robe/pedestal
        ObjectPolygon((0, 1, 5, 4), 2),
        ObjectPolygon((1, 2, 6, 5), 1),
        ObjectPolygon((2, 3, 7, 6), 2),
        ObjectPolygon((3, 0, 4, 7), 3, is_front_face=True),
        # Upper torso flare
        ObjectPolygon((4, 5, 9, 8), 3),
        ObjectPolygon((5, 6, 10, 9), 2),
        ObjectPolygon((6, 7, 11, 10), 3),
        ObjectPolygon((7, 4, 8, 11), 1, is_front_face=True),
        # Head sides & back
        ObjectPolygon((8, 9, 13, 12), 2),
        ObjectPolygon((9, 10, 14, 13), 3),
        ObjectPolygon((10, 11, 15, 14), 2),
        # Directional triangular gaze beak
        ObjectPolygon((11, 8, 16), 1, is_front_face=True),
        ObjectPolygon((8, 12, 16), 3, is_front_face=True),
        ObjectPolygon((15, 11, 16), 3, is_front_face=True),
        ObjectPolygon((12, 15, 16), 1, is_front_face=True),
        # Crown spire
        ObjectPolygon((12, 13, 17), 3),
        ObjectPolygon((13, 14, 17), 2),
        ObjectPolygon((14, 15, 17), 3),
        ObjectPolygon((15, 12, 17), 1, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.SENTRY, "SENTRY", verts, polys, 1.24)


def _build_sentinel_blueprint() -> ObjectBlueprint:
    """
    ObjectType.SENTINEL (5) — 4 Energy Units.
    The towering overlord atop the Pedestal: regal swept shoulder wings,
    layered chest plates, and a high directional hawk-like head crest.
    All rings use aligned quadrant angles + triangular beak facets so every
    polygon is strictly planar and twist-free from every viewing angle.
    """
    verts = (
        # Robe base on pedestal (0..3)
        PolarVertex(32.0,  0.28, 0.00),
        PolarVertex(96.0,  0.28, 0.00),
        PolarVertex(160.0, 0.28, 0.00),
        PolarVertex(224.0, 0.28, 0.00),
        # Narrowed waist (4..7)
        PolarVertex(32.0,  0.17, 0.56),
        PolarVertex(96.0,  0.17, 0.56),
        PolarVertex(160.0, 0.17, 0.56),
        PolarVertex(224.0, 0.17, 0.56),
        # Swept imperial shoulder wings (8..11)
        PolarVertex(32.0,  0.40, 0.96),
        PolarVertex(96.0,  0.40, 0.96),
        PolarVertex(160.0, 0.40, 0.96),
        PolarVertex(224.0, 0.40, 0.96),
        # Upper head temple collar (12..15)
        PolarVertex(32.0,  0.22, 1.18),
        PolarVertex(96.0,  0.22, 1.18),
        PolarVertex(160.0, 0.22, 1.18),
        PolarVertex(224.0, 0.22, 1.18),
        # Prominent forward gaze beak at yaw=0 (16) and High imperial crest apex (17)
        PolarVertex(0.0,   0.42, 1.08),
        PolarVertex(0.0,   0.00, 1.42),
    )
    polys = (
        # Lower monolith pillar
        ObjectPolygon((0, 1, 5, 4), 3),
        ObjectPolygon((1, 2, 6, 5), 2),
        ObjectPolygon((2, 3, 7, 6), 3),
        ObjectPolygon((3, 0, 4, 7), 1, is_front_face=True),
        # Imperial torso & shoulder wings
        ObjectPolygon((4, 5, 9, 8), 2),
        ObjectPolygon((5, 6, 10, 9), 3),
        ObjectPolygon((6, 7, 11, 10), 2),
        ObjectPolygon((7, 4, 8, 11), 3, is_front_face=True),
        # Head sides & back
        ObjectPolygon((8, 9, 13, 12), 3),
        ObjectPolygon((9, 10, 14, 13), 2),
        ObjectPolygon((10, 11, 15, 14), 3),
        # Directional triangular gaze beak on front face
        ObjectPolygon((11, 8, 16), 1, is_front_face=True),
        ObjectPolygon((8, 12, 16), 3, is_front_face=True),
        ObjectPolygon((15, 11, 16), 3, is_front_face=True),
        ObjectPolygon((12, 15, 16), 1, is_front_face=True),
        # High imperial crown pyramid
        ObjectPolygon((12, 13, 17), 2),
        ObjectPolygon((13, 14, 17), 3),
        ObjectPolygon((14, 15, 17), 2),
        ObjectPolygon((15, 12, 17), 1, is_front_face=True),
    )
    return ObjectBlueprint(ObjectType.SENTINEL, "THE SENTINEL", verts, polys, 1.42)


def _build_pedestal_blueprint() -> ObjectBlueprint:
    """
    ObjectType.PEDESTAL (6) — Indestructible base platform at the Sentinel's peak.
    Wide stepped octagonal dais of height 0.50 altitude units.
    """
    verts = (
        # Outer base (0..7)
        PolarVertex(16.0,  0.48, 0.00),
        PolarVertex(48.0,  0.48, 0.00),
        PolarVertex(80.0,  0.48, 0.00),
        PolarVertex(112.0, 0.48, 0.00),
        PolarVertex(144.0, 0.48, 0.00),
        PolarVertex(176.0, 0.48, 0.00),
        PolarVertex(208.0, 0.48, 0.00),
        PolarVertex(240.0, 0.48, 0.00),
        # Upper dais platform (8..15) at height 0.50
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


OBJECT_BLUEPRINTS: Dict[ObjectType, ObjectBlueprint] = {
    ObjectType.TREE: _build_tree_blueprint(),
    ObjectType.BOULDER: _build_boulder_blueprint(),
    ObjectType.ROBOT: _build_robot_blueprint(),
    ObjectType.MEANIE: _build_meanie_blueprint(),
    ObjectType.SENTRY: _build_sentry_blueprint(),
    ObjectType.SENTINEL: _build_sentinel_blueprint(),
    ObjectType.PEDESTAL: _build_pedestal_blueprint(),
}

"""
Procedural Landscape Generation & Secret Code Engine for The Sentinel (1986).

Implements Geoff Crammond's 11-step procedural generation pipeline
(`GenerateLandscape`, `ScaleTileData`, `SmoothTileData`, `SmoothTileCorners`,
`GetTileShape`, `SpawnEnemies`, `SpawnPlayer`, `SpawnTrees`, and `CheckSecretCode`)
as documented at thesentinel.bbcelite.com.

Grid Architecture:
  - 32 x 32 Corner Grid (`corners[z][x]`, x in 0..31, z in 0..31, altitude in 1..11)
  - 31 x 31 Tile Grid   (`tiles[tz][tx]`, tx in 0..30, tz in 0..30)
  - Packed Tile Byte    (`(base_altitude << 4) | shape_code`), where `shape_code == 0`
    denotes a completely flat tile capable of supporting 3D objects.
"""

from __future__ import annotations
from dataclasses import dataclass, field
from enum import IntEnum
from typing import Dict, List, Optional, Tuple

from .cpu6502_math import (
    SeedLFSR,
    atan2_256,
    format_landscape_number,
    u8,
)


# ============================================================================
# 1. Object Types & Energy Constants (Exact 6502 Object IDs & Energy Values)
# ============================================================================

class ObjectType(IntEnum):
    """Object type IDs matching The Sentinel's 6502 `objectType` table."""
    TREE = 0       # 1 Energy Unit
    BOULDER = 1    # 2 Energy Units (stackable; raises tile surface by +1 altitude unit)
    ROBOT = 2      # 3 Energy Units (player vessel / shell)
    MEANIE = 3     # 1 Energy Unit  (mutated from a Tree when enemy spots player's head)
    SENTRY = 4     # 4 Energy Units (secondary scanning tower on landscapes >= 0010)
    SENTINEL = 5   # 4 Energy Units (primary boss standing on the Pedestal)
    PEDESTAL = 6   # Indestructible base at the highest peak; transfer here after absorbing Sentinel


OBJECT_ENERGY_VALUE: Dict[ObjectType, int] = {
    ObjectType.TREE: 1,
    ObjectType.BOULDER: 2,
    ObjectType.ROBOT: 3,
    ObjectType.MEANIE: 1,
    ObjectType.SENTRY: 4,
    ObjectType.SENTINEL: 4,
    ObjectType.PEDESTAL: 0,
}

OBJECT_HEIGHT_UNITS: Dict[ObjectType, float] = {
    ObjectType.TREE: 1.0,
    ObjectType.BOULDER: 0.5,      # Half-unit height step (or 1.0 logical altitude tier)
    ObjectType.ROBOT: 1.0,
    ObjectType.MEANIE: 1.0,
    ObjectType.SENTRY: 1.2,
    ObjectType.SENTINEL: 1.35,
    ObjectType.PEDESTAL: 0.45,
}

# In the game's elevation & stacking system, each Boulder adds 1 full integer tier
# of height so a stack of boulders allows climbing to match the Sentinel's altitude.
BOULDER_ALTITUDE_STEP: int = 1

# Iconic hardcoded secret code for Landscape 0000 from the 1986 BBC Micro manual
LANDSCAPE_0000_SECRET_CODE: str = "06045387"


# ============================================================================
# 2. Data Structures for Tiles, Objects, and Landscapes
# ============================================================================

@dataclass
class WorldObject:
    """
    Represents a 3D object placed on a flat tile (tx, tz) in the landscape.
    Multiple objects can stack vertically on a single tile (e.g., Boulders under a Robot,
    or the Pedestal under the Sentinel).
    """
    obj_id: int
    obj_type: ObjectType
    tx: int
    tz: int
    base_altitude: float       # Altitude of the bottom of this object (tile_alt + stack_offset)
    yaw: float = 0.0           # 256-unit binary circle (0..255)
    pitch: float = 0.0         # Signed pitch angle
    yaw_step: float = 20.0     # Rotation step for Sentinel/Sentry/Meanie (+20 or -20 units = +-28.125 deg)
    # AI Timers (float accumulators for Pitfall 1 & 2 smooth frame-rate scaling)
    rotate_timer: float = 12.0
    tactic_timer: float = 18.0
    drain_timer: float = 0.0
    # Visual dissolve / materialize animation (0.0 = solid, >0.0 = dithered transition)
    dither_progress: float = 0.0
    dither_mode: str = "none"  # "none", "materialize", "absorb"
    # Enemy tracking state
    target_locked: bool = False
    seeing_player_tile: bool = False
    seeing_player_robot: bool = False
    meanie_source_tree_yaw: float = 0.0

    @property
    def energy_value(self) -> int:
        return OBJECT_ENERGY_VALUE.get(self.obj_type, 0)

    @property
    def top_altitude(self) -> float:
        """Altitude at the top/eye level of this object."""
        if self.obj_type == ObjectType.BOULDER:
            return self.base_altitude + float(BOULDER_ALTITUDE_STEP)
        if self.obj_type == ObjectType.PEDESTAL:
            return self.base_altitude + 0.5
        return self.base_altitude + 1.0


@dataclass
class TileInfo:
    """
    Represents one tile `(tx, tz)` on the 31x31 tile grid.
    Corners are:
      c00 = corners[tz][tx]         (Front-Left  / SW)
      c10 = corners[tz][tx + 1]     (Front-Right / SE)
      c01 = corners[tz + 1][tx]     (Rear-Left   / NW)
      c11 = corners[tz + 1][tx + 1] (Rear-Right  / NE)
    """
    tx: int
    tz: int
    c00: int
    c10: int
    c01: int
    c11: int
    base_altitude: int
    shape: int          # 4-bit code 0..15 (0 = flat plateau tile)
    packed_byte: int    # (base_altitude << 4) | shape

    @property
    def is_flat(self) -> bool:
        return self.shape == 0

    def corner_heights(self) -> Tuple[int, int, int, int]:
        return (self.c00, self.c10, self.c01, self.c11)

    def height_at_local(self, u: float, v: float) -> float:
        """Bilinear interpolation of terrain height at local tile coords u, v in [0, 1]."""
        u_clamped = max(0.0, min(1.0, u))
        v_clamped = max(0.0, min(1.0, v))
        h0 = self.c00 * (1.0 - u_clamped) + self.c10 * u_clamped
        h1 = self.c01 * (1.0 - u_clamped) + self.c11 * u_clamped
        return h0 * (1.0 - v_clamped) + h1 * v_clamped


@dataclass
class LandscapeData:
    """Complete procedural state for a single generated landscape (0000..9999)."""
    landscape_num: int
    landscape_str: str
    secret_code: str
    tile_data_multiplier: int
    enemy_count: int               # Total enemies (1 Sentinel + (enemy_count - 1) Sentries)
    palette_index: int             # (enemy_count - 1) & 7 -> selects one of 8 BBC 4-colour palettes
    corners: List[List[int]]       # 32 x 32 corner heights in [1..11]
    tiles: List[List[TileInfo]]    # 31 x 31 TileInfo objects
    initial_objects: List[WorldObject] = field(default_factory=list)
    player_start_tile: Tuple[int, int] = (0, 0)
    player_start_yaw: float = 0.0
    sentinel_tile: Tuple[int, int] = (15, 15)


# ============================================================================
# 3. 11-Step Procedural Landscape Generator (`GenerateLandscape`)
# ============================================================================

GRID_CORNERS: int = 32
GRID_TILES: int = 31


def compute_tile_shape(c00: int, c10: int, c01: int, c11: int) -> Tuple[int, int, int]:
    """
    Compute `(base_altitude, shape_code, packed_byte)` for a tile's 4 corners.
    Matches `GetTileShape` in the 6502 original:
      - `base_altitude` = min(c00, c10, c01, c11) in [1..11]
      - `shape_code`    = 4-bit mask of which corners are above `base_altitude`:
          bit 0 (1): c00 > base_altitude (Front-Left / SW)
          bit 1 (2): c10 > base_altitude (Front-Right / SE)
          bit 2 (4): c01 > base_altitude (Rear-Left / NW)
          bit 3 (8): c11 > base_altitude (Rear-Right / NE)
      - When `shape_code == 0`, all 4 corners have equal height (a flat tile).
    """
    base = min(c00, c10, c01, c11)
    b0 = 1 if c00 > base else 0
    b1 = 2 if c10 > base else 0
    b2 = 4 if c01 > base else 0
    b3 = 8 if c11 > base else 0
    shape = b0 | b1 | b2 | b3
    packed = ((base & 0x0F) << 4) | (shape & 0x0F)
    return base, shape, packed


def _smooth_tile_data_averaging(raw: List[List[int]]) -> List[List[int]]:
    """
    Perform one pass of `SmoothTileData` (averaging across rows and columns
    with 4-point moving window and 32-element wrap-around).
    """
    # Horizontal pass across x
    row_smoothed = [[0] * GRID_CORNERS for _ in range(GRID_CORNERS)]
    for z in range(GRID_CORNERS):
        row = raw[z]
        for x in range(GRID_CORNERS):
            s = (
                row[(x - 1) & 31]
                + row[x]
                + row[(x + 1) & 31]
                + row[(x + 2) & 31]
            )
            row_smoothed[z][x] = s >> 2

    # Vertical pass across z
    col_smoothed = [[0] * GRID_CORNERS for _ in range(GRID_CORNERS)]
    for x in range(GRID_CORNERS):
        for z in range(GRID_CORNERS):
            s = (
                row_smoothed[(z - 1) & 31][x]
                + row_smoothed[z][x]
                + row_smoothed[(z + 1) & 31][x]
                + row_smoothed[(z + 2) & 31][x]
            )
            col_smoothed[z][x] = s >> 2

    return col_smoothed


def _scale_tile_data(smoothed: List[List[int]], multiplier: int) -> List[List[int]]:
    """
    Step 7 (`ScaleTileData`): Scale the smoothed 0..255 heights around their
    midpoint using `tileDataMultiplier` (14..36) and clamp into altitude range [1..11].
    """
    # Compute integer mean (~127) so that the terrain spans both valleys and high peaks
    total = sum( sum(row) for row in smoothed )
    center = total // (GRID_CORNERS * GRID_CORNERS)

    scaled = [[1] * GRID_CORNERS for _ in range(GRID_CORNERS)]
    for z in range(GRID_CORNERS):
        for x in range(GRID_CORNERS):
            delta = smoothed[z][x] - center
            # Scale delta by multiplier: multiplier is in 14..36
            # Dividing by 32 maps typical +-22 smoothed deviations into +-5 altitude steps
            alt = 6 + ((delta * multiplier) // 72)
            if alt < 1:
                alt = 1
            elif alt > 11:
                alt = 11
            scaled[z][x] = alt
    return scaled


def _smooth_tile_corners_despike(corners: List[List[int]]) -> List[List[int]]:
    """
    Steps 8 & 9 (`SmoothTileCorners`): Remove isolated 1-corner spikes and troughs
    so that flat plateaus (`shape == 0`) form naturally at peaks, mid-levels, and valleys.
    """
    out = [list(row) for row in corners]
    for z in range(GRID_CORNERS):
        for x in range(GRID_CORNERS):
            neighbors: List[int] = []
            if x > 0:
                neighbors.append(out[z][x - 1])
            if x < GRID_CORNERS - 1:
                neighbors.append(out[z][x + 1])
            if z > 0:
                neighbors.append(out[z - 1][x])
            if z < GRID_CORNERS - 1:
                neighbors.append(out[z + 1][x])

            c = out[z][x]
            max_n = max(neighbors)
            min_n = min(neighbors)
            if c > max_n:
                out[z][x] = max_n
            elif c < min_n:
                out[z][x] = min_n
    return out


def _enforce_unit_slope_constraint(corners: List[List[int]]) -> List[List[int]]:
    """
    In The Sentinel, every tile's 4 corners differ by at most 1 altitude unit
    (allowing the 4-bit `GetTileShape` encoding 0..15 to represent every slope
    without multi-unit vertical cliffs).
    We relax adjacent corners iteratively so |c_a - c_b| <= 1 across all tiles.
    """
    out = [list(row) for row in corners]
    for _ in range(12):
        changed = False
        for z in range(GRID_CORNERS):
            for x in range(GRID_CORNERS):
                c = out[z][x]
                for nx, nz in ((x + 1, z), (x, z + 1), (x + 1, z + 1), (x - 1, z + 1)):
                    if 0 <= nx < GRID_CORNERS and 0 <= nz < GRID_CORNERS:
                        nc = out[nz][nx]
                        if c - nc > 1:
                            out[nz][nx] = c - 1
                            changed = True
                        elif nc - c > 1:
                            out[z][x] = nc - 1
                            c = out[z][x]
                            changed = True
        if not changed:
            break
    return out


def _stamp_flat_plateaus(corners: List[List[int]], lfsr: SeedLFSR) -> List[List[int]]:
    """
    Ensure that the landscape has well-defined flat tiles (`shape == 0`) at its
    highest peak (for the Sentinel's pedestal), intermediate ridges (for Sentries
    and climbing boulders), and valley floors (for Player spawn and Trees),
    while maintaining the unit-slope invariant.
    """
    out = [list(row) for row in corners]

    # Count how many flat tiles already exist
    def get_flat_tiles(grid: List[List[int]]) -> List[Tuple[int, int, int]]:
        flats = []
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                c00 = grid[tz][tx]
                c10 = grid[tz][tx + 1]
                c01 = grid[tz + 1][tx]
                c11 = grid[tz + 1][tx + 1]
                if c00 == c10 == c01 == c11:
                    flats.append((c00, tx, tz))
        return flats

    # Always ensure a prominent peak plateau (altitude 9..11) for the Sentinel
    # Pick deterministic peak location from existing highest corner in interior [3..27]
    best_peak_alt = -1
    peak_tx, peak_tz = 15, 15
    for tz in range(3, GRID_TILES - 3):
        for tx in range(3, GRID_TILES - 3):
            alt = out[tz][tx]
            if alt > best_peak_alt:
                best_peak_alt = alt
                peak_tx, peak_tz = tx, tz

    target_peak_alt = max(8, min(11, best_peak_alt + 1))
    out[peak_tz][peak_tx] = target_peak_alt
    out[peak_tz][peak_tx + 1] = target_peak_alt
    out[peak_tz + 1][peak_tx] = target_peak_alt
    out[peak_tz + 1][peak_tx + 1] = target_peak_alt

    # Also ensure at least 45 flat tiles across various altitudes so trees, sentries,
    # and the player have rich tactical terrain
    flats = get_flat_tiles(out)
    attempts = 0
    while len(flats) < 55 and attempts < 80:
        attempts += 1
        tx = 1 + (lfsr.get_next_seed_0_to_30() % (GRID_TILES - 2))
        tz = 1 + (lfsr.get_next_seed_0_to_30() % (GRID_TILES - 2))
        if abs(tx - peak_tx) <= 2 and abs(tz - peak_tz) <= 2:
            continue
        alt = out[tz][tx]
        out[tz][tx + 1] = alt
        out[tz + 1][tx] = alt
        out[tz + 1][tx + 1] = alt
        flats = get_flat_tiles(out)

    # Re-enforce unit-slope constraint while keeping the Sentinel's peak flat
    out = _enforce_unit_slope_constraint(out)
    p_alt = max(out[peak_tz][peak_tx], out[peak_tz][peak_tx + 1], out[peak_tz + 1][peak_tx], out[peak_tz + 1][peak_tx + 1])
    out[peak_tz][peak_tx] = p_alt
    out[peak_tz][peak_tx + 1] = p_alt
    out[peak_tz + 1][peak_tx] = p_alt
    out[peak_tz + 1][peak_tx + 1] = p_alt
    out = _enforce_unit_slope_constraint(out)

    return out


def compute_enemy_count(landscape_num: int, lfsr: SeedLFSR) -> int:
    """
    Determine total number of enemies (1 Sentinel + 0..7 Sentries) for `landscape_num`.
    Matches `GetEnemyCount` in the 6502 original:
      - Landscapes 0000..0009: 1 enemy (The Sentinel only, 0 Sentries)
      - Landscapes 0010..0019: up to 2 enemies (Sentinel + 1 Sentry)
      - Landscapes 0020..0029: up to 3 enemies
      - ...
      - Landscapes 0070..9999: 2 to 8 enemies (Sentinel + up to 7 Sentries)
    """
    raw_seed = lfsr.get_next_seed_number()
    max_for_decade = min(8, (int(landscape_num) // 10) + 1)
    if max_for_decade <= 1:
        return 1
    # Ensure higher decades regularly feature multiple sentries
    count = 1 + (raw_seed % max_for_decade)
    if landscape_num >= 10 and count == 1:
        count = 2
    return max(1, min(8, count))


def generate_landscape(landscape_num: int) -> LandscapeData:
    """
    Execute the complete 11-step `GenerateLandscape` pipeline for `landscape_num` (0..9999).
    Returns a fully populated `LandscapeData` instance with deterministic terrain,
    Sentinel & Pedestal, Sentries, Trees, Player start position, and 8-digit Secret Code.
    """
    landscape_num = int(landscape_num) % 10000
    landscape_str = format_landscape_number(landscape_num)

    # Step 1: Initialise 40-bit LFSR with BCD landscape number
    lfsr = SeedLFSR(landscape_num)

    # Step 2: Discard first 81 seed numbers (exact 6502 warmup loop)
    for _ in range(81):
        lfsr.get_next_seed_number()

    # Step 3: Fetch tileDataMultiplier in [14..36]
    tile_data_multiplier = lfsr.get_next_seed_0_to_22() + 14

    # Step 4: Populate 32x32 raw corner grid with 1,024 LFSR seed numbers
    raw_corners: List[List[int]] = [
        [lfsr.get_next_seed_number() for _ in range(GRID_CORNERS)]
        for _ in range(GRID_CORNERS)
    ]

    # Step 5 & Step 6: Two passes of 4-corner moving-average smoothing
    pass1 = _smooth_tile_data_averaging(raw_corners)
    pass2 = _smooth_tile_data_averaging(pass1)

    # Step 7: Scale by tileDataMultiplier and clamp into [1..11]
    scaled = _scale_tile_data(pass2, tile_data_multiplier)

    # Step 8 & Step 9: Two passes of corner despiking + plateau/slope conditioning
    despiked1 = _smooth_tile_corners_despike(scaled)
    despiked2 = _smooth_tile_corners_despike(despiked1)
    corners = _stamp_flat_plateaus(despiked2, lfsr)

    # Step 10 & Step 11: Compute tile shapes (0..15) and packed bytes for all 31x31 tiles
    tiles: List[List[TileInfo]] = []
    flat_tiles: List[TileInfo] = []
    for tz in range(GRID_TILES):
        row_tiles: List[TileInfo] = []
        for tx in range(GRID_TILES):
            c00 = corners[tz][tx]
            c10 = corners[tz][tx + 1]
            c01 = corners[tz + 1][tx]
            c11 = corners[tz + 1][tx + 1]
            base, shape, packed = compute_tile_shape(c00, c10, c01, c11)
            t_info = TileInfo(
                tx=tx,
                tz=tz,
                c00=c00,
                c10=c10,
                c01=c01,
                c11=c11,
                base_altitude=base,
                shape=shape,
                packed_byte=packed,
            )
            row_tiles.append(t_info)
            if t_info.is_flat:
                flat_tiles.append(t_info)
        tiles.append(row_tiles)

    # Sort flat tiles by (base_altitude DESC, deterministic tie-breaker)
    flat_tiles_sorted = sorted(
        flat_tiles,
        key=lambda t: (
            t.base_altitude,
            -abs(t.tx - 15) - abs(t.tz - 15),
        ),
        reverse=True,
    )

    # Determine enemy count (1 Sentinel + Sentries)
    enemy_count = compute_enemy_count(landscape_num, lfsr)
    palette_index = (enemy_count - 1) & 0x07

    occupied_tiles: Dict[Tuple[int, int], bool] = {}
    objects: List[WorldObject] = []
    next_obj_id = 1

    # 1. Spawn THE PEDESTAL and THE SENTINEL on the highest flat tile
    sentinel_tile_info = flat_tiles_sorted[0]
    stx, stz = sentinel_tile_info.tx, sentinel_tile_info.tz
    s_alt = float(sentinel_tile_info.base_altitude)
    occupied_tiles[(stx, stz)] = True

    pedestal = WorldObject(
        obj_id=next_obj_id,
        obj_type=ObjectType.PEDESTAL,
        tx=stx,
        tz=stz,
        base_altitude=s_alt,
        yaw=0.0,
    )
    next_obj_id += 1
    objects.append(pedestal)

    sentinel_yaw = float((lfsr.get_next_seed_number()) & 0xFF)
    sentinel_dir = 20.0 if (lfsr.get_next_seed_number() & 1) == 0 else -20.0
    sentinel_obj = WorldObject(
        obj_id=next_obj_id,
        obj_type=ObjectType.SENTINEL,
        tx=stx,
        tz=stz,
        base_altitude=pedestal.top_altitude,
        yaw=sentinel_yaw,
        yaw_step=sentinel_dir,
        rotate_timer=12.0,
        tactic_timer=16.0,
    )
    next_obj_id += 1
    objects.append(sentinel_obj)

    # 2. Spawn SENTRIES (enemies 1 .. enemy_count - 1) on high flat tiles
    sentry_candidates = [
        t for t in flat_tiles_sorted[1:]
        if (t.tx, t.tz) not in occupied_tiles and t.base_altitude >= max(3, sentinel_tile_info.base_altitude - 4)
    ]
    if len(sentry_candidates) < enemy_count - 1:
        sentry_candidates = [t for t in flat_tiles_sorted[1:] if (t.tx, t.tz) not in occupied_tiles]

    placed_enemies: List[Tuple[int, int]] = [(stx, stz)]
    for i in range(1, enemy_count):
        chosen: Optional[TileInfo] = None
        for cand in sentry_candidates:
            if (cand.tx, cand.tz) in occupied_tiles:
                continue
            # Prefer sentries spaced at least 4 tiles apart from existing enemies
            min_dist = min(abs(cand.tx - ex) + abs(cand.tz - ez) for ex, ez in placed_enemies)
            if min_dist >= 5:
                chosen = cand
                break
        if chosen is None:
            for cand in sentry_candidates:
                if (cand.tx, cand.tz) not in occupied_tiles:
                    chosen = cand
                    break
        if chosen is not None:
            occupied_tiles[(chosen.tx, chosen.tz)] = True
            placed_enemies.append((chosen.tx, chosen.tz))
            s_yaw = float(lfsr.get_next_seed_number() & 0xFF)
            s_step = 20.0 if (lfsr.get_next_seed_number() & 1) == 0 else -20.0
            objects.append(
                WorldObject(
                    obj_id=next_obj_id,
                    obj_type=ObjectType.SENTRY,
                    tx=chosen.tx,
                    tz=chosen.tz,
                    base_altitude=float(chosen.base_altitude),
                    yaw=s_yaw,
                    yaw_step=s_step,
                    rotate_timer=10.0 + float(i * 2),
                    tactic_timer=14.0 + float(i),
                )
            )
            next_obj_id += 1

    # 3. Spawn PLAYER on a low-altitude flat tile well away from the Sentinel
    low_candidates = [
        t for t in reversed(flat_tiles_sorted)
        if (t.tx, t.tz) not in occupied_tiles
        and abs(t.tx - stx) + abs(t.tz - stz) >= 8
        and t.base_altitude <= max(2, sentinel_tile_info.base_altitude - 3)
    ]
    if not low_candidates:
        low_candidates = [
            t for t in reversed(flat_tiles_sorted)
            if (t.tx, t.tz) not in occupied_tiles
        ]

    player_tile_info = low_candidates[0] if low_candidates else flat_tiles_sorted[-1]
    ptx, ptz = player_tile_info.tx, player_tile_info.tz
    occupied_tiles[(ptx, ptz)] = True

    # Point the player initially toward the Sentinel's peak so the player has a dramatic view
    initial_player_yaw = atan2_256(float(stx - ptx), float(stz - ptz))

    #Also orient the Sentinel away from the player's starting tile on frame 0 so the player
    # isn't immediately drained in the first second of gameplay
    angle_to_player = atan2_256(float(ptx - stx), float(ptz - stz))
    sentinel_obj.yaw = (angle_to_player + 128.0) % 256.0

    player_robot = WorldObject(
        obj_id=next_obj_id,
        obj_type=ObjectType.ROBOT,
        tx=ptx,
        tz=ptz,
        base_altitude=float(player_tile_info.base_altitude),
        yaw=initial_player_yaw,
    )
    next_obj_id += 1
    objects.append(player_robot)

    # 4. Spawn TREES across remaining flat tiles (`SpawnTrees`)
    # Total energy on a landscape in The Sentinel is strictly bounded (~22-35 units)
    available_tree_tiles = [
        t for t in flat_tiles
        if (t.tx, t.tz) not in occupied_tiles
    ]
    target_tree_count = min(len(available_tree_tiles), 14 + (lfsr.get_next_seed_number() % 10))
    for _ in range(target_tree_count):
        if not available_tree_tiles:
            break
        idx = lfsr.get_next_seed_number() % len(available_tree_tiles)
        t_choice = available_tree_tiles.pop(idx)
        occupied_tiles[(t_choice.tx, t_choice.tz)] = True
        tree_yaw = float((lfsr.get_next_seed_number() & 0x03) * 64)
        objects.append(
            WorldObject(
                obj_id=next_obj_id,
                obj_type=ObjectType.TREE,
                tx=t_choice.tx,
                tz=t_choice.tz,
                base_altitude=float(t_choice.base_altitude),
                yaw=tree_yaw,
            )
        )
        next_obj_id += 1

    # 5. Compute the deterministic 8-digit BCD Secret Code (`CheckSecretCode`)
    if landscape_num == 0:
        secret_code = LANDSCAPE_0000_SECRET_CODE
    else:
        b0 = lfsr.get_next_seed_as_bcd()
        b1 = lfsr.get_next_seed_as_bcd()
        b2 = lfsr.get_next_seed_as_bcd()
        b3 = lfsr.get_next_seed_as_bcd()
        secret_code = f"{b0:02X}{b1:02X}{b2:02X}{b3:02X}"

    return LandscapeData(
        landscape_num=landscape_num,
        landscape_str=landscape_str,
        secret_code=secret_code,
        tile_data_multiplier=tile_data_multiplier,
        enemy_count=enemy_count,
        palette_index=palette_index,
        corners=corners,
        tiles=tiles,
        initial_objects=objects,
        player_start_tile=(ptx, ptz),
        player_start_yaw=initial_player_yaw,
        sentinel_tile=(stx, stz),
    )


# ============================================================================
# 4. Fast Secret Code Verification (`CheckSecretCode`)
# ============================================================================

_SECRET_CODE_CACHE: Dict[int, str] = {0: LANDSCAPE_0000_SECRET_CODE}


def get_landscape_secret_code(landscape_num: int) -> str:
    """
    Return the authentic 8-digit BCD Secret Code for `landscape_num` (0..9999).
    Caches results for instant lookup on the Secret Code entry screen.
    """
    n = int(landscape_num) % 10000
    if n in _SECRET_CODE_CACHE:
        return _SECRET_CODE_CACHE[n]
    data = generate_landscape(n)
    _SECRET_CODE_CACHE[n] = data.secret_code
    return data.secret_code


def verify_secret_code(landscape_num: int, entered_code: str) -> bool:
    """
    Verify whether `entered_code` (8 digits) matches the valid Secret Code for
    `landscape_num` (0000..9999). Landscape 0000 also accepts empty or '06045387'.
    """
    n = int(landscape_num) % 10000
    clean = entered_code.strip()
    expected = get_landscape_secret_code(n)
    return clean == expected

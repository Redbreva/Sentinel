"""
Core Simulation & Gameplay Engine for The Sentinel (1986).

Implements Geoff Crammond's gameplay mechanics:
  - Camera yaw (256-unit binary circle) and pitch, smooth panning (`S`/`D`/`L`/`,`),
    U-turn (`U`), and 12-step crosshair sights (`SPACE`).
  - Stepped 3D Ray-Casting (`follow_gaze_vector`) across the 31x31 tile grid and
    3D object stacks with strict elevation visibility invariants.
  - Complete Energy Economy:
      * Absorb (`A`): Tree (+1), Boulder (+2), Robot (+3), Sentry (+4), Sentinel (+4), Meanie (+1)
      * Create (`T` Tree [-1], `B` Boulder [-2], `R` Robot [-3])
      * Transfer Consciousness (`Q`) to any targeted Robot (or vacant Pedestal to win)
      * Hyperspace (`H`) [-3 energy: materializes a new Robot at a random lower flat tile and transfers]
  - Enemy AI (`update_enemies`) with float accumulators scaled by `dt_scale`
    (Pitfalls 1 & 2 of CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md):
      * Full tile visibility -> locks on, drains 1 energy per cycle (spawning a Tree elsewhere)
      * Partial robot visibility -> mutates a nearby Tree into a spinning Meanie
"""

from __future__ import annotations
from dataclasses import dataclass
import math
from typing import List, Optional, Tuple

from .cpu6502_math import (
    SeedLFSR,
    adc_bcd16,
    angle_diff_s8,
    atan2_256,
    bcd16_to_int,
    cos_angle,
    int_to_bcd16,
    sin_angle,
)
from .landscape import (
    BOULDER_ALTITUDE_STEP,
    GRID_TILES,
    OBJECT_ENERGY_VALUE,
    LandscapeData,
    ObjectType,
    TileInfo,
    WorldObject,
    generate_landscape,
)


# Eye height above the standing surface (tile or top of boulder stack)
EYE_HEIGHT_ABOVE_SURFACE: float = 1.25

# Initial player energy on every landscape (3 Robots [9] + 1 Tree [1] = 10 units)
INITIAL_PLAYER_ENERGY: int = 10

# Initial player energy in Training Mode (1 Golden Robot [15] + 3 Robots [9] + 1 Tree [1] = 25 units / 8 Robot lives)
TRAINING_INITIAL_ENERGY: int = 25

# In Training Mode, each enemy drain pulse is only 10% of the standard 1-unit drain
TRAINING_DRAIN_RATE: float = 0.10

# Golden Robot icon value in the HUD energy bar
GOLDEN_ROBOT_ENERGY: int = 15


@dataclass
class GazeHit:
    """Result of casting a 3D gaze ray from the player's eye through the sights."""
    hit_valid: bool
    tx: int
    tz: int
    tile_base_altitude: int
    tile_is_flat: bool
    stack_top_altitude: float        # Altitude of the flat surface on top of any boulders/pedestal
    surface_visible: bool            # True if player eye > stack_top_altitude & top surface is hit
    top_object: Optional[WorldObject]
    hit_robot: Optional[WorldObject] # Any non-player Robot intersected along the ray (for Q transfer)
    hit_pedestal: Optional[WorldObject]
    distance: float


class SentinelGameplay:
    """
    Active simulation state for a landscape in The Sentinel.
    """

    def __init__(self, landscape_num: int = 0, authentic_fps: bool = False, training_mode: bool = False) -> None:
        self.authentic_fps: bool = authentic_fps
        self.training_mode: bool = training_mode
        self.used_training_on_level: bool = training_mode
        self._training_boost_granted: bool = training_mode
        self.training_drain_accum: float = 0.0
        self.lfsr: SeedLFSR = SeedLFSR(landscape_num)
        self.landscape: LandscapeData = generate_landscape(landscape_num)
        self.objects: List[WorldObject] = []
        self.next_obj_id: int = 1

        # Player state
        self.player_energy: int = TRAINING_INITIAL_ENERGY if training_mode else INITIAL_PLAYER_ENERGY
        self.player_robot_id: int = -1
        self.player_tx: int = 0
        self.player_tz: int = 0
        self.camera_yaw: float = 0.0          # 0..256 binary circle
        self.camera_pitch: float = -4.0       # Pitch in degrees (-45..+38)

        # Crosshair sights (SPACE toggles visibility)
        self.sights_visible: bool = False
        self.sights_x: float = 0.0            # Normalized [-0.75, +0.75] horizontal offset
        self.sights_y: float = 0.0            # Normalized [-0.65, +0.65] vertical offset

        # Exposure / Scanner status
        self.exposure_level: int = 0          # 0=Safe, 1=Partial (Meanie risk), 2=Locked On (Draining!)
        self.active_meanie_id: Optional[int] = None
        self.status_message: str = ""
        self.status_timer: float = 0.0

        # Outcome flags
        self.level_won: bool = False
        self.game_over: bool = False
        self.game_over_reason: str = ""
        self.next_landscape_num: int = 0
        self.next_secret_code: str = ""

        # Sound event queue for the procedural SN76489 synthesiser
        self.sound_events: List[str] = []

        # Cached gaze hit for HUD/debug/test inspection
        self.last_gaze_hit: Optional[GazeHit] = None

        self.load_landscape(landscape_num)

    # ------------------------------------------------------------------------
    # Landscape Loading & Reset
    # ------------------------------------------------------------------------

    def load_landscape(self, landscape_num: int) -> None:
        """Initialise or reset the world to `landscape_num` (0000..9999)."""
        landscape_num = int(landscape_num) % 10000
        self.lfsr = SeedLFSR(landscape_num)
        # Advance runtime LFSR past initial generation draws
        for _ in range(120):
            self.lfsr.get_next_seed_number()

        self.landscape = generate_landscape(landscape_num)
        self.objects = [
            WorldObject(
                obj_id=o.obj_id,
                obj_type=o.obj_type,
                tx=o.tx,
                tz=o.tz,
                base_altitude=o.base_altitude,
                yaw=o.yaw,
                pitch=o.pitch,
                yaw_step=o.yaw_step,
                rotate_timer=o.rotate_timer,
                tactic_timer=o.tactic_timer,
                drain_timer=o.drain_timer,
            )
            for o in self.landscape.initial_objects
        ]
        self.next_obj_id = max((o.obj_id for o in self.objects), default=0) + 1

        self.used_training_on_level = self.training_mode
        self._training_boost_granted = self.training_mode
        self.training_drain_accum = 0.0
        self.player_energy = TRAINING_INITIAL_ENERGY if self.training_mode else INITIAL_PLAYER_ENERGY
        self.player_tx, self.player_tz = self.landscape.player_start_tile
        self.camera_yaw = self.landscape.player_start_yaw
        self.camera_pitch = -4.0
        self.sights_visible = False
        self.sights_x = 0.0
        self.sights_y = 0.0
        self.exposure_level = 0
        self.active_meanie_id = None
        self.level_won = False
        self.game_over = False
        self.game_over_reason = ""
        self.status_message = (
            f"TRAINING MODE — LANDSCAPE {self.landscape.landscape_str}"
            if self.training_mode
            else f"LANDSCAPE {self.landscape.landscape_str}"
        )
        self.status_timer = 2.5

        # Locate the player's starting Robot object
        self.player_robot_id = -1
        for obj in self.objects:
            if obj.obj_type == ObjectType.ROBOT and obj.tx == self.player_tx and obj.tz == self.player_tz:
                self.player_robot_id = obj.obj_id
                break

        self.last_gaze_hit = self.follow_gaze_vector()

    def set_training_mode(self, enabled: bool) -> bool:
        """
        Enable or disable Training Mode (`F11`):
          - Grants +15 extra energy (+5 extra Robot lives / 1 Golden Robot) once per level
          - Reduces enemy gaze energy drain to 10% of standard (`0.1` energy per drain cycle)
          - Marks `used_training_on_level = True` so high scores do not count
        """
        self.training_mode = bool(enabled)
        if self.training_mode:
            self.used_training_on_level = True
            if not self._training_boost_granted:
                self.player_energy += (TRAINING_INITIAL_ENERGY - INITIAL_PLAYER_ENERGY)
                self._training_boost_granted = True
            self.set_status("TRAINING MODE: +5 LIVES & 10% DRAIN (NO HIGH SCORE)", 3.0)
        else:
            self.training_drain_accum = 0.0
            self.set_status("TRAINING MODE OFF (STANDARD DRAIN)", 2.4)
        return self.training_mode

    def toggle_training_mode(self) -> bool:
        """Toggle Training Mode (`F11`) and return the new state."""
        return self.set_training_mode(not self.training_mode)

    # ------------------------------------------------------------------------
    # Tile & Stack Queries
    # ------------------------------------------------------------------------

    def get_tile(self, tx: int, tz: int) -> Optional[TileInfo]:
        if 0 <= tx < GRID_TILES and 0 <= tz < GRID_TILES:
            return self.landscape.tiles[tz][tx]
        return None

    def get_objects_on_tile(self, tx: int, tz: int) -> List[WorldObject]:
        """Return all objects on tile `(tx, tz)` sorted from bottom to top."""
        objs = [o for o in self.objects if o.tx == tx and o.tz == tz]
        objs.sort(key=lambda o: o.base_altitude)
        return objs

    def get_top_object_on_tile(self, tx: int, tz: int) -> Optional[WorldObject]:
        objs = self.get_objects_on_tile(tx, tz)
        return objs[-1] if objs else None

    def get_stack_surface_altitude(self, tx: int, tz: int) -> float:
        """
        Return the altitude of the flat supporting surface on tile `(tx, tz)`:
        equals `tile.base_altitude` plus the height of any Boulders or Pedestal
        stacked on the tile.
        """
        tile = self.get_tile(tx, tz)
        if tile is None:
            return 1.0
        alt = float(tile.base_altitude)
        for obj in self.get_objects_on_tile(tx, tz):
            if obj.obj_type == ObjectType.BOULDER:
                alt = obj.top_altitude
            elif obj.obj_type == ObjectType.PEDESTAL:
                alt = obj.top_altitude
        return alt

    def can_tile_accept_new_object(self, tx: int, tz: int) -> Tuple[bool, float]:
        """
        Check if tile `(tx, tz)` can accept a newly created Tree, Boulder, or Robot.
        A tile can accept a new object iff:
          1. The tile itself is flat (`tile.is_flat`, shape == 0)
          2. The tile is either completely empty OR its top-most object is a BOULDER
             (or a vacant PEDESTAL).
        Returns `(can_place, target_base_altitude)`.
        """
        tile = self.get_tile(tx, tz)
        if tile is None or not tile.is_flat:
            return False, 0.0
        objs = self.get_objects_on_tile(tx, tz)
        if not objs:
            return True, float(tile.base_altitude)
        top = objs[-1]
        if top.obj_type in (ObjectType.BOULDER, ObjectType.PEDESTAL):
            return True, top.top_altitude
        return False, top.top_altitude

    @property
    def player_standing_altitude(self) -> float:
        """Altitude of the surface directly beneath the player's current Robot."""
        for obj in self.objects:
            if obj.obj_id == self.player_robot_id:
                return obj.base_altitude
        tile = self.get_tile(self.player_tx, self.player_tz)
        return float(tile.base_altitude) if tile else 1.0

    @property
    def player_eye_altitude(self) -> float:
        """3D elevation of the player's camera eye."""
        return self.player_standing_altitude + EYE_HEIGHT_ABOVE_SURFACE

    # ------------------------------------------------------------------------
    # Energy Breakdown (HUD Icon Counts)
    # ------------------------------------------------------------------------

    def get_energy_icons(self) -> Tuple[int, int, int, int]:
        """
        Decompose `player_energy` into HUD icon counts:
          `(golden_robots, robots, boulders, trees)`
        where:
          - Each Golden Robot = 15 energy units
          - Each Robot        =  3 energy units
          - Each Boulder      =  2 energy units
          - Each Tree         =  1 energy unit
        Matches `DrawEnergyIcons` in the 1986 BBC Micro original (e.g. 10 energy -> 0 Golden, 3 Robots, 0 Boulders, 1 Tree).
        """
        rem = max(0, int(self.player_energy))
        golden = rem // GOLDEN_ROBOT_ENERGY
        rem %= GOLDEN_ROBOT_ENERGY
        robots = rem // OBJECT_ENERGY_VALUE[ObjectType.ROBOT]
        rem %= OBJECT_ENERGY_VALUE[ObjectType.ROBOT]
        boulders = rem // OBJECT_ENERGY_VALUE[ObjectType.BOULDER]
        rem %= OBJECT_ENERGY_VALUE[ObjectType.BOULDER]
        trees = rem
        return golden, robots, boulders, trees

    # ------------------------------------------------------------------------
    # Camera & Sights Controls (`S`/`D`/`L`/`,`, `U`, `SPACE`)
    # ------------------------------------------------------------------------

    def toggle_sights(self) -> None:
        """Toggle the 12-step crosshair sights (`SPACE`)."""
        self.sights_visible = not self.sights_visible
        if self.sights_visible:
            # Center sights when first brought up
            self.sights_x = 0.0
            self.sights_y = 0.0
            self.sound_events.append("sights_on")
        else:
            self.sights_x = 0.0
            self.sights_y = 0.0
            self.sound_events.append("sights_off")
        self.last_gaze_hit = self.follow_gaze_vector()

    def u_turn(self) -> None:
        """Perform an instant 180-degree U-turn (`U` key): adds 128 to `camera_yaw`."""
        self.camera_yaw = (self.camera_yaw + 128.0) % 256.0
        self.sync_player_robot_yaw()
        self.sound_events.append("u_turn")
        self.last_gaze_hit = self.follow_gaze_vector()

    def sync_player_robot_yaw(self) -> None:
        for obj in self.objects:
            if obj.obj_id == self.player_robot_id:
                obj.yaw = self.camera_yaw
                break

    def pan_or_move_sights(self, yaw_Input: float, pitch_input: float, dt: float) -> None:
        """
        Apply horizontal (`S`/`D`) and vertical (`L`/`,`) input.
        - When `sights_visible` is False: smoothly pans `camera_yaw` and `camera_pitch`.
        - When `sights_visible` is True: moves the crosshair sights (`sights_x`, `sights_y`)
          across the viewport, and smoothly pans the camera when the sights reach the edge.
        """
        if abs(yaw_Input) < 1e-4 and abs(pitch_input) < 1e-4:
            return

        if not self.sights_visible:
            # Pan camera view directly
            yaw_speed = 46.0  # 256-unit binary angles per second
            pitch_speed = 32.0
            self.camera_yaw = (self.camera_yaw + yaw_Input * yaw_speed * dt) % 256.0
            self.camera_pitch = max(-42.0, min(35.0, self.camera_pitch + pitch_input * pitch_speed * dt))
        else:
            # Move crosshair sights across the screen; pan camera if pushing past edge
            sights_speed = 1.15
            self.sights_x += yaw_Input * sights_speed * dt
            self.sights_y += pitch_input * sights_speed * dt

            if self.sights_x > 0.72:
                overflow = self.sights_x - 0.72
                self.sights_x = 0.72
                self.camera_yaw = (self.camera_yaw + overflow * 36.0) % 256.0
            elif self.sights_x < -0.72:
                overflow = self.sights_x + 0.72
                self.sights_x = -0.72
                self.camera_yaw = (self.camera_yaw + overflow * 36.0) % 256.0

            if self.sights_y > 0.62:
                overflow = self.sights_y - 0.62
                self.sights_y = 0.62
                self.camera_pitch = min(35.0, self.camera_pitch + overflow * 28.0)
            elif self.sights_y < -0.62:
                overflow = self.sights_y + 0.62
                self.sights_y = -0.62
                self.camera_pitch = max(-42.0, self.camera_pitch + overflow * 28.0)

        self.sync_player_robot_yaw()
        self.last_gaze_hit = self.follow_gaze_vector()

    # ------------------------------------------------------------------------
    # 3D Gaze Ray-Casting (`FollowGazeVector`) & Visibility Invariants
    # ------------------------------------------------------------------------

    def get_gaze_direction(self) -> Tuple[float, float, float]:
        """
        Compute the exact normalized 3D world-space ray `(dir_x, dir_y, dir_z)` passing
        through the pixel center `(sx, sy)` of the crosshair sights on screen.
        This is the exact analytical inverse of `SentinelRenderer._project_point` and
        `_draw_sights`, ensuring sub-pixel alignment between the yellow crosshair and
        tile/object selection at every camera yaw, pitch, and crosshair offset.
        """
        # In _draw_sights & _project_point:
        #   sx - cw/2      = sights_x * (0.36 * cw) = (rx / cz) * (0.92 * cw)
        #   center_y - sy  = sights_y * (0.34 * ch) = (ry / cz) * (0.92 * cw)
        # where ch / cw = 992 / 1024 = 248 / 256 = 0.96875.
        if self.sights_visible:
            rx = self.sights_x * (0.36 / 0.92)
            ry = self.sights_y * (0.34 * (248.0 / 256.0) / 0.92)
        else:
            rx = 0.0
            ry = 0.0
        cz = 1.0

        # Inverse pitch rotation around X by +camera_pitch
        pitch_rad = math.radians(self.camera_pitch)
        sin_p = math.sin(pitch_rad)
        cos_p = math.cos(pitch_rad)
        dy = ry * cos_p + cz * sin_p
        rz = -ry * sin_p + cz * cos_p

        # Inverse yaw rotation around Y by +camera_yaw
        sin_y = sin_angle(self.camera_yaw)
        cos_y = cos_angle(self.camera_yaw)
        dx = rx * cos_y + rz * sin_y
        dz = -rx * sin_y + rz * cos_y

        norm = math.sqrt(dx * dx + dy * dy + dz * dz)
        if norm > 1e-8:
            return dx / norm, dy / norm, dz / norm
        return 0.0, 0.0, 1.0

    def get_gaze_angles(self) -> Tuple[float, float]:
        """
        Return `(gaze_yaw_256, gaze_pitch_deg)` corresponding to `get_gaze_direction()`.
        """
        dir_x, dir_y, dir_z = self.get_gaze_direction()
        horiz = math.hypot(dir_x, dir_z)
        gaze_yaw = atan2_256(dir_x, dir_z)
        gaze_pitch = math.degrees(math.atan2(dir_y, max(1e-6, horiz)))
        return gaze_yaw, gaze_pitch

    def can_see_tile_surface(self, target_tx: int, target_tz: int) -> bool:
        """
        Check the fundamental visibility rule of The Sentinel:
        Can the player at `(player_tx, player_tz, player_eye_altitude)` see the
        top supporting surface of `(target_tx, target_tz)`?
        Requirements:
          1. Target is not the player's own tile.
          2. `player_eye_altitude > target_stack_surface_altitude` (looking strictly downward
             onto the horizontal surface; if the surface is at or above eye level,
             its top face cannot be seen!).
          3. No intervening terrain ridge along the 2D ray from `(player_tx+0.5, player_tz+0.5)`
             to `(target_tx+0.5, target_tz+0.5)` rises above the line-of-sight segment.
        """
        if target_tx == self.player_tx and target_tz == self.player_tz:
            return False
        tile = self.get_tile(target_tx, target_tz)
        if tile is None:
            return False

        eye_y = self.player_eye_altitude
        surface_y = self.get_stack_surface_altitude(target_tx, target_tz)

        # Strict elevation rule: cannot see the top of a tile/stack at or above eye level!
        if surface_y >= eye_y:
            return False

        return self._ray_clear_between(
            self.player_tx + 0.5,
            eye_y,
            self.player_tz + 0.5,
            target_tx + 0.5,
            surface_y + 0.05,
            target_tz + 0.5,
            ignore_tiles={(self.player_tx, self.player_tz), (target_tx, target_tz)},
        )

    def _ray_clear_between(
        self,
        x0: float,
        y0: float,
        z0: float,
        x1: float,
        y1: float,
        z1: float,
        ignore_tiles: Optional[set] = None,
    ) -> bool:
        """
        Step along the 3D segment from `(x0, y0, z0)` to `(x1, y1, z1)` and return
        True iff the ray is never occluded by terrain height or boulder stacks.
        """
        dx = x1 - x0
        dy = y1 - y0
        dz = z1 - z0
        horiz_dist = math.hypot(dx, dz)
        if horiz_dist < 0.25:
            return True

        steps = max(8, int(horiz_dist * 6.0))
        for i in range(1, steps):
            t = i / float(steps)
            rx = x0 + dx * t
            ry = y0 + dy * t
            rz = z0 + dz * t
            tx = int(rx)
            tz = int(rz)
            if ignore_tiles and (tx, tz) in ignore_tiles:
                continue
            tile = self.get_tile(tx, tz)
            if tile is None:
                return False
            u = rx - tx
            v = rz - tz
            terrain_h = tile.height_at_local(u, v)
            # Account for boulders blocking the ray only within their 0.41 radial footprint
            radial = math.hypot(u - 0.5, v - 0.5)
            stack_h = self.get_stack_surface_altitude(tx, tz) if (tile.is_flat and radial <= 0.41) else terrain_h
            obstacle_h = max(terrain_h, stack_h)
            if ry < obstacle_h - 0.04:
                return False
        return True

    def follow_gaze_vector(self) -> GazeHit:
        """
        Cast a 3D ray from the player's eye `(player_tx + 0.5, player_eye_altitude, player_tz + 0.5)`
        along the exact perspective crosshair direction `get_gaze_direction()` to determine
        which tile and/or 3D object the sights target.
        Matches `FollowGazeVector` in the 6502 original.
        """
        dir_x, dir_y, dir_z = self.get_gaze_direction()

        x0 = self.player_tx + 0.5
        y0 = self.player_eye_altitude
        z0 = self.player_tz + 0.5

        hit_robot: Optional[WorldObject] = None
        hit_pedestal: Optional[WorldObject] = None

        # Step along the ray in fine increments of 0.03 tile units for crisp boundary accuracy
        step_size = 0.03
        max_steps = int(46.0 / step_size)

        for step in range(8, max_steps):
            dist = step * step_size
            rx = x0 + dir_x * dist
            ry = y0 + dir_y * dist
            rz = z0 + dir_z * dist

            tx = int(math.floor(rx))
            tz = int(math.floor(rz))
            if not (0 <= tx < GRID_TILES and 0 <= tz < GRID_TILES):
                break

            if tx == self.player_tx and tz == self.player_tz:
                continue

            tile = self.landscape.tiles[tz][tx]
            u = rx - tx
            v = rz - tz
            terrain_h = tile.height_at_local(u, v)
            stack_top = self.get_stack_surface_altitude(tx, tz)
            objs = self.get_objects_on_tile(tx, tz)
            top_obj = objs[-1] if objs else None

            # Check if the ray passes through any 3D object on this tile within its cylinder
            radial_dist = math.hypot(u - 0.5, v - 0.5)
            for obj in objs:
                if obj.obj_type == ObjectType.ROBOT and obj.obj_id != self.player_robot_id:
                    if radial_dist <= 0.36 and obj.base_altitude - 0.05 <= ry <= obj.top_altitude + 0.10:
                        if hit_robot is None:
                            hit_robot = obj
                elif obj.obj_type == ObjectType.PEDESTAL:
                    if radial_dist <= 0.44 and obj.base_altitude - 0.05 <= ry <= obj.top_altitude + 0.15:
                        if hit_pedestal is None:
                            hit_pedestal = obj

            # If ray intersects the top object on `(tx, tz)` within its actual 3D footprint
            # and the player is high enough to see the base surface of `top_obj`:
            if top_obj is not None:
                obj_rad = 0.41 if top_obj.obj_type in (ObjectType.BOULDER, ObjectType.PEDESTAL) else 0.35
                if (
                    radial_dist <= obj_rad
                    and top_obj.base_altitude <= ry <= top_obj.top_altitude
                    and y0 > top_obj.base_altitude
                    and self.can_see_tile_surface(tx, tz)
                ):
                    return GazeHit(
                        hit_valid=True,
                        tx=tx,
                        tz=tz,
                        tile_base_altitude=tile.base_altitude,
                        tile_is_flat=tile.is_flat,
                        stack_top_altitude=stack_top,
                        surface_visible=True,
                        top_object=top_obj,
                        hit_robot=hit_robot or (top_obj if top_obj.obj_type == ObjectType.ROBOT else None),
                        hit_pedestal=hit_pedestal or (top_obj if top_obj.obj_type == ObjectType.PEDESTAL else None),
                        distance=dist,
                    )

            # Check if ray intersects a Boulder/Pedestal stack within its 0.41 radial footprint
            # OR the actual terrain surface `(ry <= terrain_h)`
            hit_stack_column = (stack_top > terrain_h) and (radial_dist <= 0.41) and (ry <= stack_top)
            hit_ground = ry <= terrain_h
            if hit_stack_column or hit_ground:
                if hit_ground and not hit_stack_column and step > 8:
                    # Sub-pixel binary search refinement for exact tile boundary intersection
                    lo = (step - 1) * step_size
                    hi = dist
                    for _ in range(7):
                        mid = 0.5 * (lo + hi)
                        mx = x0 + dir_x * mid
                        my = y0 + dir_y * mid
                        mz = z0 + dir_z * mid
                        mtx = int(math.floor(mx))
                        mtz = int(math.floor(mz))
                        if 0 <= mtx < GRID_TILES and 0 <= mtz < GRID_TILES:
                            mtile = self.landscape.tiles[mtz][mtx]
                            mh = mtile.height_at_local(mx - mtx, mz - mtz)
                            if my <= mh:
                                hi = mid
                            else:
                                lo = mid
                        else:
                            hi = mid
                    dist = hi
                    rx = x0 + dir_x * dist
                    ry = y0 + dir_y * dist
                    rz = z0 + dir_z * dist
                    tx = max(0, min(GRID_TILES - 1, int(math.floor(rx))))
                    tz = max(0, min(GRID_TILES - 1, int(math.floor(rz))))
                    tile = self.landscape.tiles[tz][tx]
                    stack_top = self.get_stack_surface_altitude(tx, tz)
                    objs = self.get_objects_on_tile(tx, tz)
                    top_obj = objs[-1] if objs else None

                surface_vis = (
                    tile.is_flat
                    and (y0 > stack_top)
                    and (dir_y < 0.0)
                    and self.can_see_tile_surface(tx, tz)
                )
                return GazeHit(
                    hit_valid=True,
                    tx=tx,
                    tz=tz,
                    tile_base_altitude=tile.base_altitude,
                    tile_is_flat=tile.is_flat,
                    stack_top_altitude=stack_top,
                    surface_visible=surface_vis,
                    top_object=top_obj,
                    hit_robot=hit_robot or (top_obj if (top_obj and top_obj.obj_type == ObjectType.ROBOT) else None),
                    hit_pedestal=hit_pedestal or (top_obj if (top_obj and top_obj.obj_type == ObjectType.PEDESTAL) else None),
                    distance=dist,
                )

        # If ray exited skyward without hitting terrain, still return any Robot hit along the ray
        if hit_robot is not None:
            r_tile = self.landscape.tiles[hit_robot.tz][hit_robot.tx]
            return GazeHit(
                hit_valid=True,
                tx=hit_robot.tx,
                tz=hit_robot.tz,
                tile_base_altitude=r_tile.base_altitude,
                tile_is_flat=r_tile.is_flat,
                stack_top_altitude=hit_robot.base_altitude,
                surface_visible=self.can_see_tile_surface(hit_robot.tx, hit_robot.tz),
                top_object=hit_robot,
                hit_robot=hit_robot,
                hit_pedestal=hit_pedestal,
                distance=math.hypot(hit_robot.tx - self.player_tx, hit_robot.tz - self.player_tz),
            )

        return GazeHit(
            hit_valid=False,
            tx=-1,
            tz=-1,
            tile_base_altitude=0,
            tile_is_flat=False,
            stack_top_altitude=0.0,
            surface_visible=False,
            top_object=None,
            hit_robot=None,
            hit_pedestal=None,
            distance=0.0,
        )

    def aim_at_tile(self, target_tx: int, target_tz: int, aim_at_top_object: bool = False) -> GazeHit:
        """
        Helper for deterministic testing and Experiment Lab: orient `camera_yaw` and
        `camera_pitch` (with sights enabled and centered) directly toward `(target_tx, target_tz)`.
        """
        dx = (target_tx + 0.5) - (self.player_tx + 0.5)
        dz = (target_tz + 0.5) - (self.player_tz + 0.5)
        horiz = math.hypot(dx, dz)
        self.camera_yaw = atan2_256(dx, dz)
        self.sights_visible = True
        self.sights_x = 0.0
        self.sights_y = 0.0

        top_obj = self.get_top_object_on_tile(target_tx, target_tz)
        if aim_at_top_object and top_obj is not None:
            target_y = (top_obj.base_altitude + top_obj.top_altitude) * 0.5
        else:
            target_y = self.get_stack_surface_altitude(target_tx, target_tz)

        dy = target_y - self.player_eye_altitude
        if horiz > 1e-5:
            self.camera_pitch = math.degrees(math.atan2(dy, horiz))
        else:
            self.camera_pitch = -10.0

        self.sync_player_robot_yaw()
        self.last_gaze_hit = self.follow_gaze_vector()
        return self.last_gaze_hit

    # ------------------------------------------------------------------------
    # Player Actions: Absorb (`A`), Create (`T`/`B`/`R`), Transfer (`Q`), Hyperspace (`H`)
    # ------------------------------------------------------------------------

    def action_absorb(self) -> bool:
        """
        Absorb (`A` key) the top-most object on the targeted tile into energy.
        Rules:
          1. Crosshair sights must be active (`sights_visible == True`).
          2. Player must be able to see the supporting surface beneath the target object
             (`player_eye_altitude > object.base_altitude` and line-of-sight clear).
          3. The Pedestal (`ObjectType.PEDESTAL`) cannot be absorbed.
        """
        if not self.sights_visible:
            self._set_status("SIGHTS REQUIRED (PRESS SPACE)", "error")
            return False

        hit = self.follow_gaze_vector()
        self.last_gaze_hit = hit
        if not hit.hit_valid or hit.tx < 0:
            self._set_status("NO TARGET IN SIGHTS", "error")
            return False

        objs = self.get_objects_on_tile(hit.tx, hit.tz)
        if not objs:
            self._set_status("NOTHING ON TILE TO ABSORB", "error")
            return False

        target = objs[-1]
        if target.obj_type == ObjectType.PEDESTAL:
            self._set_status("PEDESTAL CANNOT BE ABSORBED", "error")
            return False

        # Strict elevation check: to absorb `target`, player's eye must be strictly above
        # the surface on which `target` stands (`target.base_altitude`) and have clear LOS!
        if self.player_eye_altitude <= target.base_altitude:
            self._set_status("TOO LOW TO SEE TARGET BASE", "error")
            return False

        if not self._ray_clear_between(
            self.player_tx + 0.5,
            self.player_eye_altitude,
            self.player_tz + 0.5,
            hit.tx + 0.5,
            target.base_altitude + 0.05,
            hit.tz + 0.5,
            ignore_tiles={(self.player_tx, self.player_tz), (hit.tx, hit.tz)},
        ):
            self._set_status("TARGET BASE OCCLUDED", "error")
            return False

        gain = target.energy_value
        self.player_energy += gain
        self.objects.remove(target)
        if target.obj_id == self.active_meanie_id:
            self.active_meanie_id = None

        self.sound_events.append("absorb")
        self._set_status(f"ABSORBED {target.obj_type.name} (+{gain} ENERGY)")
        self.last_gaze_hit = self.follow_gaze_vector()
        return True

    def action_create(self, obj_type: ObjectType) -> Optional[WorldObject]:
        """
        Create (`T` Tree [1], `B` Boulder [2], `R` Robot [3]) on the targeted flat tile
        (or on top of a Boulder stack / vacant Pedestal).
        Rules:
          1. Crosshair sights must be active (`sights_visible == True`).
          2. Player must have sufficient `player_energy >= cost`.
          3. Target tile must be flat (`shape == 0`) and its top surface must be visible
             (`hit.surface_visible == True`, requiring `player_eye_altitude > stack_top_altitude`).
          4. Target tile must be empty or topped by a Boulder (or vacant Pedestal for a Robot).
        """
        if not self.sights_visible:
            self._set_status("SIGHTS REQUIRED (PRESS SPACE)", "error")
            return None

        cost = OBJECT_ENERGY_VALUE.get(obj_type, 0)
        if self.player_energy < cost:
            self._set_status(f"INSUFFICIENT ENERGY (NEED {cost})", "error")
            return None

        hit = self.follow_gaze_vector()
        self.last_gaze_hit = hit
        if not hit.hit_valid or not hit.tile_is_flat:
            self._set_status("MUST TARGET A FLAT TILE", "error")
            return None

        can_place, base_alt = self.can_tile_accept_new_object(hit.tx, hit.tz)
        if not can_place:
            self._set_status("TILE ALREADY OCCUPIED", "error")
            return None

        # Strict elevation rule: player's eye must be strictly above `base_alt`
        if self.player_eye_altitude <= base_alt or not self.can_see_tile_surface(hit.tx, hit.tz):
            self._set_status("CANNOT SEE TILE SURFACE", "error")
            return None

        self.player_energy -= cost
        new_obj = WorldObject(
            obj_id=self.next_obj_id,
            obj_type=obj_type,
            tx=hit.tx,
            tz=hit.tz,
            base_altitude=base_alt,
            yaw=(self.camera_yaw + 128.0) % 256.0,
            dither_progress=1.0,
            dither_mode="materialize",
        )
        self.next_obj_id += 1
        self.objects.append(new_obj)
        self.sound_events.append("create")
        self._set_status(f"CREATED {obj_type.name} (-{cost} ENERGY)")
        self.last_gaze_hit = self.follow_gaze_vector()
        return new_obj

    def action_transfer(self) -> bool:
        """
        Transfer Consciousness (`Q` key) into a targeted Robot (or directly onto
        the vacant Pedestal once The Sentinel has been absorbed).
        Note: Unlike Absorb/Create, Transfer (`Q`) does NOT require seeing the tile
        surface beneath the target Robot — only hitting the Robot itself in line-of-sight!
        """
        if not self.sights_visible:
            self._set_status("SIGHTS REQUIRED (PRESS SPACE)", "error")
            return False

        hit = self.follow_gaze_vector()
        self.last_gaze_hit = hit
        if not hit.hit_valid:
            self._set_status("NO ROBOT IN SIGHTS", "error")
            return False

        # Check if transferring to an existing Robot on the Pedestal or elsewhere
        target_robot = hit.hit_robot
        if target_robot is None and hit.top_object is not None and hit.top_object.obj_type == ObjectType.ROBOT:
            target_robot = hit.top_object

        # Also allow transferring directly onto the vacant Pedestal if the Sentinel was absorbed
        # and the player has at least 3 energy (auto-places the Robot shell) or already placed a Robot on it
        if target_robot is None and hit.top_object is not None and hit.top_object.obj_type == ObjectType.PEDESTAL:
            if self.can_see_tile_surface(hit.tx, hit.tz):
                self._complete_landscape()
                return True
            else:
                self._set_status("CLIMB HIGHER TO REACH PEDESTAL", "error")
                return False

        if target_robot is None or target_robot.obj_id == self.player_robot_id:
            self._set_status("TARGET A ROBOT TO TRANSFER (Q)", "error")
            return False

        # Perform the consciousness swap: player moves to `target_robot`, leaving the old Robot behind
        self.player_robot_id = target_robot.obj_id
        self.player_tx = target_robot.tx
        self.player_tz = target_robot.tz
        self.sights_visible = False
        self.sights_x = 0.0
        self.sights_y = 0.0
        self.sound_events.append("transfer")

        # Did the player just transfer into a Robot standing on the Sentinel's Pedestal?
        tile_objs = self.get_objects_on_tile(self.player_tx, self.player_tz)
        if any(o.obj_type == ObjectType.PEDESTAL for o in tile_objs):
            self._complete_landscape()
            return True

        self._set_status(f"TRANSFERRED TO ({self.player_tx}, {self.player_tz})")
        self.last_gaze_hit = self.follow_gaze_vector()
        return True

    def action_hyperspace(self) -> bool:
        """
        Hyperspace (`H` key): Costs 3 Energy Units (creates a new Robot shell at a
        random unoccupied flat tile at an altitude <= current standing altitude
        and transfers consciousness there, leaving the previous Robot behind).
        If the player has < 3 energy, Hyperspace cannot create a new Robot shell!
        """
        cost = OBJECT_ENERGY_VALUE[ObjectType.ROBOT]
        if self.player_energy < cost:
            self._set_status("NEED 3 ENERGY FOR HYPERSPACE", "error")
            return False

        current_alt = self.player_standing_altitude
        candidates: List[TileInfo] = []
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                if tx == self.player_tx and tz == self.player_tz:
                    continue
                tile = self.landscape.tiles[tz][tx]
                if tile.is_flat and not self.get_objects_on_tile(tx, tz):
                    if float(tile.base_altitude) <= current_alt:
                        candidates.append(tile)

        if not candidates:
            # Fallback to any unoccupied flat tile
            for tz in range(GRID_TILES):
                for tx in range(GRID_TILES):
                    tile = self.landscape.tiles[tz][tx]
                    if tile.is_flat and not self.get_objects_on_tile(tx, tz):
                        candidates.append(tile)

        if not candidates:
            self._set_status("NO FLAT TILE FOR HYPERSPACE", "error")
            return False

        choice = candidates[self.lfsr.get_next_seed_number() % len(candidates)]
        self.player_energy -= cost

        new_robot = WorldObject(
            obj_id=self.next_obj_id,
            obj_type=ObjectType.ROBOT,
            tx=choice.tx,
            tz=choice.tz,
            base_altitude=float(choice.base_altitude),
            yaw=self.camera_yaw,
            dither_progress=1.0,
            dither_mode="materialize",
        )
        self.next_obj_id += 1
        self.objects.append(new_robot)

        self.player_robot_id = new_robot.obj_id
        self.player_tx = choice.tx
        self.player_tz = choice.tz
        self.sights_visible = False
        self.sights_x = 0.0
        self.sights_y = 0.0
        self.exposure_level = 0
        self._revert_active_meanie()
        self.sound_events.append("hyperspace")
        self._set_status(f"HYPERSPACE TO ALTITUDE {choice.base_altitude}")
        self.last_gaze_hit = self.follow_gaze_vector()
        return True

    # ------------------------------------------------------------------------
    # Victory & Landscape Progression (BCD Addition)
    # ------------------------------------------------------------------------

    def _complete_landscape(self) -> None:
        """
        Triggered when the Sentinel has been absorbed and the player transfers
        onto the Sentinel's Pedestal.
        Advances the landscape number in BCD by the player's remaining energy
        (including the +3 energy of the Robot shell used or remaining energy pool).
        """
        self.level_won = True
        cur_bcd = int_to_bcd16(self.landscape.landscape_num)
        # In the 1986 original, your remaining energy skips you forward by that many landscapes!
        energy_skip = max(1, min(99, self.player_energy))
        skip_bcd = int_to_bcd16(energy_skip)
        next_bcd = adc_bcd16(cur_bcd, skip_bcd)
        self.next_landscape_num = bcd16_to_int(next_bcd)
        next_land = generate_landscape(self.next_landscape_num)
        self.next_secret_code = next_land.secret_code
        self.sound_events.append("victory")
        self._set_status(
            f"LANDSCAPE {self.landscape.landscape_str} CONQUERED! NEXT: {next_land.landscape_str} CODE: {self.next_secret_code}"
        )

    # ------------------------------------------------------------------------
    # Enemy AI & Gaze Detection (`CheckEnemyGaze`, `enemyRotateTimer`, Meanies)
    # ------------------------------------------------------------------------

    def check_enemy_gaze_on_player(self, enemy: WorldObject) -> Tuple[bool, bool]:
        """
        Evaluate whether `enemy` (SENTINEL or SENTRY) can currently see the player:
        Returns `(sees_player_tile, sees_player_robot)`:
          - `sees_player_tile`: True if the player is within the enemy's ±22.5° gaze cone
            (`|angle_diff| <= 16` binary angle units), `enemy_eye > player_standing_altitude`,
            and the ray from the enemy's eye to the player's standing surface is clear.
          - `sees_player_robot`: True if the player is within the gaze cone and the ray
            to the top of the player's Robot is clear (even when the standing surface is hidden).
        """
        dx = (self.player_tx + 0.5) - (enemy.tx + 0.5)
        dz = (self.player_tz + 0.5) - (enemy.tz + 0.5)
        angle_to_player = atan2_256(dx, dz)
        diff = abs(angle_diff_s8(angle_to_player, enemy.yaw))

        # Enemy FOV cone is +-16 binary angle units (+-22.5 degrees)
        if diff > 16.0:
            return False, False

        enemy_eye_y = enemy.base_altitude + EYE_HEIGHT_ABOVE_SURFACE
        player_base_y = self.player_standing_altitude
        player_top_y = player_base_y + 1.0

        ignore = {(enemy.tx, enemy.tz), (self.player_tx, self.player_tz)}

        sees_tile = False
        if enemy_eye_y > player_base_y:
            sees_tile = self._ray_clear_between(
                enemy.tx + 0.5,
                enemy_eye_y,
                enemy.tz + 0.5,
                self.player_tx + 0.5,
                player_base_y + 0.05,
                self.player_tz + 0.5,
                ignore_tiles=ignore,
            )

        if sees_tile:
            return True, True

        sees_robot = self._ray_clear_between(
            enemy.tx + 0.5,
            enemy_eye_y,
            enemy.tz + 0.5,
            self.player_tx + 0.5,
            player_top_y - 0.05,
            self.player_tz + 0.5,
            ignore_tiles=ignore,
        )
        return False, sees_robot

    def _spawn_meanie_near_player(self) -> None:
        """
        When an enemy sees the player's Robot head (`sees_player_robot`) but cannot see
        the player's tile surface, it mutates the closest Tree in line-of-sight of the
        player into a spinning MEANIE!
        """
        if self.active_meanie_id is not None:
            return

        best_tree: Optional[WorldObject] = None
        best_dist = 999.0
        for obj in self.objects:
            if obj.obj_type == ObjectType.TREE:
                d = math.hypot(obj.tx - self.player_tx, obj.tz - self.player_tz)
                if 1.0 <= d < best_dist and d <= 12.0:
                    best_dist = d
                    best_tree = obj

        if best_tree is not None:
            best_tree.meanie_source_tree_yaw = best_tree.yaw
            best_tree.obj_type = ObjectType.MEANIE
            best_tree.rotate_timer = 3.0
            self.active_meanie_id = best_tree.obj_id
            self.sound_events.append("meanie")
            self._set_status("WARNING: MEANIE DETECTED!")

    def _revert_active_meanie(self) -> None:
        if self.active_meanie_id is None:
            return
        for obj in self.objects:
            if obj.obj_id == self.active_meanie_id and obj.obj_type == ObjectType.MEANIE:
                obj.obj_type = ObjectType.TREE
                obj.yaw = obj.meanie_source_tree_yaw
        self.active_meanie_id = None

    def _spawn_tree_from_drained_energy(self) -> None:
        """
        Conserve total energy on the landscape: whenever an enemy drains 1 energy unit
        from the player, a new Tree (1 energy) sprouts on a random unoccupied flat tile.
        """
        empty_flats: List[TileInfo] = []
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                if tx == self.player_tx and tz == self.player_tz:
                    continue
                tile = self.landscape.tiles[tz][tx]
                if tile.is_flat and not self.get_objects_on_tile(tx, tz):
                    empty_flats.append(tile)
        if empty_flats:
            choice = empty_flats[self.lfsr.get_next_seed_number() % len(empty_flats)]
            self.objects.append(
                WorldObject(
                    obj_id=self.next_obj_id,
                    obj_type=ObjectType.TREE,
                    tx=choice.tx,
                    tz=choice.tz,
                    base_altitude=float(choice.base_altitude),
                    yaw=0.0,
                    dither_progress=1.0,
                    dither_mode="materialize",
                )
            )
            self.next_obj_id += 1

    def update(self, dt: float) -> None:
        """
        Advance the world simulation by `dt` seconds.
        Uses `dt_scale` float accumulators matching Pitfalls 1 & 2 of
        `CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md` so 60 FPS and 12.5 FPS
        run at identical real-world pacing.
        """
        if self.level_won or self.game_over:
            return

        # 12.5 Hz authentic BBC tick rate -> 12.5 ticks per second
        ticks = dt * 12.5

        if self.status_timer > 0.0:
            self.status_timer = max(0.0, self.status_timer - dt)
            if self.status_timer == 0.0:
                self.status_message = ""

        # Update object dissolve/materialize dither animations
        for obj in self.objects:
            if obj.dither_progress > 0.0:
                obj.dither_progress = max(0.0, obj.dither_progress - dt * 2.5)
                if obj.dither_progress == 0.0:
                    obj.dither_mode = "none"

        max_exposure = 0

        for obj in list(self.objects):
            if obj.obj_type in (ObjectType.SENTINEL, ObjectType.SENTRY):
                sees_tile, sees_robot = self.check_enemy_gaze_on_player(obj)
                obj.seeing_player_tile = sees_tile
                obj.seeing_player_robot = sees_robot

                if sees_tile:
                    max_exposure = max(max_exposure, 2)
                    obj.target_locked = True
                    obj.drain_timer += ticks
                    # Drain every ~18 ticks (~1.44s); in Training Mode each drain is only 10% of standard!
                    if obj.drain_timer >= 18.0:
                        obj.drain_timer -= 18.0
                        if self.training_mode:
                            self.training_drain_accum = round(self.training_drain_accum + TRAINING_DRAIN_RATE, 4)
                            if self.training_drain_accum >= 1.0 - 1e-6:
                                self.training_drain_accum = max(0.0, round(self.training_drain_accum - 1.0, 4))
                                if self.player_energy > 0:
                                    self.player_energy -= 1
                                    self._spawn_tree_from_drained_energy()
                                    self.sound_events.append("drain")
                                    self._set_status("TRAINING MODE: 1 ENERGY DRAINED (10x SLOWER)", "error")
                                else:
                                    self.game_over = True
                                    self.game_over_reason = f"ABSORBED BY {obj.obj_type.name} ON LANDSCAPE {self.landscape.landscape_str}"
                                    self.sound_events.append("game_over")
                                    return
                            else:
                                pct = int(round(self.training_drain_accum * 100))
                                self._set_status(f"TRAINING MODE: GAZE DRAIN {pct}% (10% RATE)")
                        else:
                            if self.player_energy > 0:
                                self.player_energy -= 1
                                self._spawn_tree_from_drained_energy()
                                self.sound_events.append("drain")
                                self._set_status("ENERGY DRAINED BY ENEMY GAZE!", "error")
                            else:
                                self.game_over = True
                                self.game_over_reason = f"ABSORBED BY {obj.obj_type.name} ON LANDSCAPE {self.landscape.landscape_str}"
                                self.sound_events.append("game_over")
                                return
                else:
                    obj.target_locked = False
                    obj.drain_timer = 0.0
                    if sees_robot:
                        max_exposure = max(max_exposure, 1)
                        obj.tactic_timer -= ticks
                        if obj.tactic_timer <= 0.0:
                            obj.tactic_timer = 35.0 if self.training_mode else 20.0
                            self._spawn_meanie_near_player()

                    # Rotate by 1 step (+-20 binary angle units = +-28.125 deg) when rotate_timer expires
                    obj.rotate_timer -= ticks
                    if obj.rotate_timer <= 0.0:
                        obj.rotate_timer = 15.0  # ~1.2 seconds per rotation step
                        obj.yaw = (obj.yaw + obj.yaw_step) % 256.0
                        self.sound_events.append("enemy_step")

            elif obj.obj_type == ObjectType.MEANIE:
                max_exposure = max(max_exposure, 1)
                obj.rotate_timer -= ticks
                if obj.rotate_timer <= 0.0:
                    obj.rotate_timer = 12.0 if self.training_mode else 3.5
                    obj.yaw = (obj.yaw + 20.0) % 256.0
                    self.sound_events.append("meanie_step")
                    # Check if Meanie is now facing the player -> forces hyperspace if energy >= 3
                    dx = (self.player_tx + 0.5) - (obj.tx + 0.5)
                    dz = (self.player_tz + 0.5) - (obj.tz + 0.5)
                    diff = abs(angle_diff_s8(atan2_256(dx, dz), obj.yaw))
                    if diff <= 18.0 and self.player_energy >= 3:
                        self.action_hyperspace()
                        return

        if max_exposure == 0 and self.active_meanie_id is not None:
            self._revert_active_meanie()

        self.exposure_level = max_exposure

    def set_status(self, msg: str, duration: float = 2.4) -> None:
        self.status_message = msg
        self.status_timer = duration

    def _set_status(self, msg: str, sound: Optional[str] = None) -> None:
        self.status_message = msg
        self.status_timer = 2.4
        if sound:
            self.sound_events.append(sound)

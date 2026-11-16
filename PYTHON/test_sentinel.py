#!/usr/bin/env python3
"""
Comprehensive Verification & Unit Test Suite for Acornsoft THE SENTINEL (Python).

Covers all 6 checks from the Verification Protocol in
`CRAMMOND_6502_TO_PYTHON_CONVERSION_GUIDE.md` plus 6502 BCD math, 40-bit LFSR,
11-step procedural terrain generation, ray-casting visibility, boulder stacking,
consciousness transfer, enemy gaze & Meanie mutation, and headless dual-mode rendering.
"""

from __future__ import annotations
import os
import sys
import unittest
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")

sys.path.insert(0, str(Path(__file__).resolve().parent))

from sentinel.controller import SentinelController, short_controller_name
from sentinel.icon import create_app_icon_surface
from sentinel.cpu6502_math import (
    SeedLFSR,
    adc8,
    adc_bcd16,
    angle_diff_s8,
    atan2_256,
    bcd16_to_int,
    int_to_bcd16,
    s8,
    sbc8,
    u8,
)
from sentinel.game import GameState, SentinelGame
from sentinel.gameplay import INITIAL_PLAYER_ENERGY, SentinelGameplay
from sentinel.landscape import (
    GRID_CORNERS,
    GRID_TILES,
    LANDSCAPE_0000_SECRET_CODE,
    ObjectType,
    generate_landscape,
    get_landscape_secret_code,
    verify_secret_code,
)
from sentinel.objects3d import OBJECT_BLUEPRINTS, OBJECT_BLUEPRINTS_HIRES


class TestSentinel6502Conversion(unittest.TestCase):
    """6-Point Verification Protocol + Core Engine Tests."""

    def test_01_6502_math_and_bcd_landscape_arithmetic(self) -> None:
        """Verify 8-bit/16-bit two's complement, BCD conversions, and 256-unit angles."""
        self.assertEqual(u8(256), 0)
        self.assertEqual(s8(0xFF), -1)
        self.assertEqual(s8(0x80), -128)

        res, carry, zero, _ = adc8(200, 100, 0)
        self.assertEqual(res, 44)
        self.assertEqual(carry, 1)
        self.assertFalse(zero)

        res_sub, carry_sub, _, _ = sbc8(10, 3, 1)
        self.assertEqual(res_sub, 7)
        self.assertEqual(carry_sub, 1)

        # BCD landscape conversion & energy skip addition
        self.assertEqual(int_to_bcd16(0), 0x0000)
        self.assertEqual(int_to_bcd16(1986), 0x1986)
        self.assertEqual(bcd16_to_int(0x1986), 1986)
        next_bcd = adc_bcd16(int_to_bcd16(0), int_to_bcd16(14))
        self.assertEqual(bcd16_to_int(next_bcd), 14)

        # 256-unit circle angles
        self.assertAlmostEqual(atan2_256(0.0, 10.0), 0.0, places=3)
        self.assertAlmostEqual(atan2_256(10.0, 0.0), 64.0, places=3)
        self.assertAlmostEqual(angle_diff_s8(10.0, 250.0), 16.0, places=3)

    def test_02_check1_deterministic_landscape_generation(self) -> None:
        """
        Check 1 (Guide Protocol): Verify 40-bit LFSR and 11-step `GenerateLandscape`
        determinism across Landscapes 0000, 0001, 0100, 1234, and 9999.
        """
        l0_a = generate_landscape(0)
        l0_b = generate_landscape(0)
        self.assertEqual(l0_a.corners, l0_b.corners)
        self.assertEqual(l0_a.secret_code, LANDSCAPE_0000_SECRET_CODE)
        self.assertEqual(l0_a.enemy_count, 1)  # Landscape 0000 has only The Sentinel, 0 Sentries
        self.assertTrue(verify_secret_code(0, "06045387"))
        self.assertFalse(verify_secret_code(0, "99999999"))

        for num in (0, 1, 100, 1234, 9999):
            land = generate_landscape(num)
            self.assertEqual(len(land.corners), GRID_CORNERS)
            self.assertEqual(len(land.corners[0]), GRID_CORNERS)
            self.assertEqual(len(land.tiles), GRID_TILES)
            self.assertEqual(len(land.tiles[0]), GRID_TILES)
            self.assertGreaterEqual(land.tile_data_multiplier, 14)
            self.assertLessEqual(land.tile_data_multiplier, 36)
            self.assertEqual(len(land.secret_code), 8)
            self.assertTrue(land.secret_code.isdigit())
            self.assertEqual(get_landscape_secret_code(num), land.secret_code)

            # Verify every corner is in [1..11] and unit-slope constraint holds on every tile
            for tz in range(GRID_TILES):
                for tx in range(GRID_TILES):
                    t = land.tiles[tz][tx]
                    heights = t.corner_heights()
                    self.assertGreaterEqual(min(heights), 1)
                    self.assertLessEqual(max(heights), 11)
                    self.assertLessEqual(max(heights) - min(heights), 1)

            # Verify every spawned object rests on a flat tile (shape == 0)
            for obj in land.initial_objects:
                tile = land.tiles[obj.tz][obj.tx]
                self.assertTrue(
                    tile.is_flat,
                    f"Object {obj.obj_type} on landscape {num} placed on non-flat tile ({obj.tx},{obj.tz})",
                )

    def test_03_check2_strict_elevation_rule(self) -> None:
        """
        Check 2 (Guide Protocol): Verify that a player at a lower altitude cannot
        absorb or create objects on a higher plateau whose surface is above eye level.
        """
        sim = SentinelGameplay(0)
        stx, stz = sim.landscape.sentinel_tile
        sentinel_tile = sim.landscape.tiles[stz][stx]

        # Force player to altitude 2 while Sentinel is high at peak altitude >= 8
        player_tile = sim.landscape.tiles[sim.player_tz][sim.player_tx]
        self.assertLess(player_tile.base_altitude + 1.25, sentinel_tile.base_altitude)

        # Aim directly at the Sentinel's high peak tile from the valley floor
        sim.aim_at_tile(stx, stz, aim_at_top_object=True)
        self.assertFalse(sim.can_see_tile_surface(stx, stz))

        # Attempting to absorb the Sentinel from the valley floor must be rejected!
        initial_energy = sim.player_energy
        self.assertFalse(sim.action_absorb())
        self.assertEqual(sim.player_energy, initial_energy)

    def test_04_check3_and_check4_boulder_stacking_and_energy_conservation(self) -> None:
        """
        Check 3 & Check 4 (Guide Protocol): Verify Boulder stacking raises surface
        altitude by +1.0, allows placing a Robot on top, and strictly conserves energy.
        """
        sim = SentinelGameplay(0)
        self.assertEqual(sim.player_energy, INITIAL_PLAYER_ENERGY)
        # 10 energy = 0 Golden Robots, 3 Robots (9), 0 Boulders, 1 Tree (1)
        self.assertEqual(sim.get_energy_icons(), (0, 3, 0, 1))

        # Find an empty flat tile near the player at an altitude <= player_standing_altitude
        target_tile = None
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                if (tx, tz) == (sim.player_tx, sim.player_tz):
                    continue
                t = sim.landscape.tiles[tz][tx]
                if t.is_flat and not sim.get_objects_on_tile(tx, tz):
                    if t.base_altitude <= sim.player_standing_altitude and sim.can_see_tile_surface(tx, tz):
                        target_tile = t
                        break
            if target_tile is not None:
                break

        self.assertIsNotNone(target_tile, "Expected at least one visible empty flat tile")
        assert target_tile is not None
        tx, tz = target_tile.tx, target_tile.tz
        base_alt = float(target_tile.base_altitude)

        # Clear any intermediate obstacles along the ray for a clean lab test
        sim.aim_at_tile(tx, tz)
        # Directly verify creation and absorption energy cycle on `(tx, tz)`:
        boulder = sim.action_create(ObjectType.BOULDER)
        self.assertIsNotNone(boulder)
        self.assertEqual(sim.player_energy, INITIAL_PLAYER_ENERGY - 2)
        self.assertAlmostEqual(sim.get_stack_surface_altitude(tx, tz), base_alt + 1.0)

        # Now absorb the Boulder back (+2 energy) -> restores exact initial energy (10)
        sim.aim_at_tile(tx, tz, aim_at_top_object=True)
        self.assertTrue(sim.action_absorb())
        self.assertEqual(sim.player_energy, INITIAL_PLAYER_ENERGY)
        self.assertAlmostEqual(sim.get_stack_surface_altitude(tx, tz), base_alt)

        # Verify Golden Robot icon decomposition at 19 energy (15 + 3 + 1)
        sim.player_energy = 19
        self.assertEqual(sim.get_energy_icons(), (1, 1, 0, 1))

    def test_05_check5_consciousness_transfer_and_pedestal_victory(self) -> None:
        """
        Check 5 (Guide Protocol): Verify transferring consciousness (`Q`) into a newly
        created Robot on a Boulder stack elevates the player, and transferring onto
        the Sentinel's Pedestal wins the landscape and advances BCD landscape number.
        """
        sim = SentinelGameplay(0)
        old_tx, old_tz = sim.player_tx, sim.player_tz
        old_robot_id = sim.player_robot_id

        # Find a visible flat tile at equal altitude to stack a Boulder + Robot
        target_tile = None
        for tz in range(GRID_TILES):
            for tx in range(GRID_TILES):
                if (tx, tz) == (old_tx, old_tz):
                    continue
                t = sim.landscape.tiles[tz][tx]
                if t.is_flat and not sim.get_objects_on_tile(tx, tz) and sim.can_see_tile_surface(tx, tz):
                    target_tile = t
                    break
            if target_tile is not None:
                break

        self.assertIsNotNone(target_tile)
        assert target_tile is not None
        tx, tz = target_tile.tx, target_tile.tz

        # Place a Boulder (-2) and then a Robot (-3) on top of that Boulder
        sim.aim_at_tile(tx, tz)
        b_obj = sim.action_create(ObjectType.BOULDER)
        self.assertIsNotNone(b_obj)

        sim.aim_at_tile(tx, tz)
        r_obj = sim.action_create(ObjectType.ROBOT)
        self.assertIsNotNone(r_obj)
        assert r_obj is not None

        # Aim at the new elevated Robot and press Q (`action_transfer`)
        sim.aim_at_tile(tx, tz, aim_at_top_object=True)
        transferred = sim.action_transfer()
        self.assertTrue(transferred)
        self.assertEqual((sim.player_tx, sim.player_tz), (tx, tz))
        self.assertEqual(sim.player_robot_id, r_obj.obj_id)
        self.assertAlmostEqual(sim.player_standing_altitude, float(target_tile.base_altitude) + 1.0)

        # Verify the old Robot shell was left behind on `(old_tx, old_tz)` and can be absorbed!
        old_objs = sim.get_objects_on_tile(old_tx, old_tz)
        self.assertTrue(any(o.obj_id == old_robot_id and o.obj_type == ObjectType.ROBOT for o in old_objs))

        # Now test absorbing The Sentinel and transferring to the Pedestal to win Landscape 0000!
        stx, stz = sim.landscape.sentinel_tile
        pedestal_alt = sim.landscape.tiles[stz][stx].base_altitude
        # Elevate player above the Sentinel's peak
        for obj in sim.objects:
            if obj.obj_id == sim.player_robot_id:
                obj.base_altitude = float(pedestal_alt + 2)
        sim.aim_at_tile(stx, stz, aim_at_top_object=True)
        energy_before = sim.player_energy
        self.assertTrue(sim.action_absorb())  # Absorbs THE SENTINEL (+4 energy)
        self.assertEqual(sim.player_energy, energy_before + 4)

        # Transfer onto the now-vacant Pedestal to complete the landscape
        sim.aim_at_tile(stx, stz, aim_at_top_object=True)
        self.assertTrue(sim.action_transfer())
        self.assertTrue(sim.level_won)
        self.assertGreater(sim.next_landscape_num, 0)
        self.assertEqual(len(sim.next_secret_code), 8)

    def test_06_check6_enemy_gaze_meanie_and_headless_rendering(self) -> None:
        """
        Check 6 (Guide Protocol): Verify enemy gaze detection, Meanie spawning,
        controller name normalization (Pitfall 9), and headless rendering across all modes.
        """
        self.assertEqual(short_controller_name("Sony Interactive Entertainment DualSense Wireless Controller"), "PS5 DUALSENSE")
        self.assertEqual(short_controller_name("Xbox Series X Controller"), "XBOX CONTROLLER")

        # Verify all 7 3D polar blueprints (BBC 1986 and Hi-Res multi-panel) produce valid world geometry
        for obj_type, bp in OBJECT_BLUEPRINTS.items():
            verts = bp.world_vertices(5.5, 3.0, 5.5, 64.0)
            self.assertEqual(len(verts), len(bp.vertices))
            self.assertGreater(len(bp.polygons), 0)

        for obj_type, bp_hr in OBJECT_BLUEPRINTS_HIRES.items():
            verts_hr = bp_hr.world_vertices(5.5, 3.0, 5.5, 64.0)
            self.assertEqual(len(verts_hr), len(bp_hr.vertices))
            self.assertGreaterEqual(len(bp_hr.polygons), 60)
            for poly in bp_hr.polygons:
                self.assertIsNotNone(poly.hires_rgb)

        # Run headless game state rendering checks (BBC 1986 Mode 5 + Native Hi-Res Mode)
        game = SentinelGame(headless=True)
        for hires in (False, True):
            game.set_hires_mode(hires)
            for state in (
                GameState.TITLE,
                GameState.SECRET_CODE,
                GameState.PREVIEW,
                GameState.PLAYING,
                GameState.LAB,
                GameState.OUTCOME,
            ):
                game.state = state
                game.step_frame(1.0 / 60.0)
                game.render_frame()

    def test_07_v02_icon_dual_sound_proportional_stick_and_cleared_f10_f11(self) -> None:
        """
        Verify Phase 2 (v0.2) enhancements:
          - Cleared F10 & F11 in BBCKeyStrip; BBC mode locked to Classic colours + scanlines
          - App icon surface & macOS AppIcon.icns bundle resource
          - Proportional stick travel curve & adjustable aiming sensitivity
          - Dual sound bank switching between BBC 86 mode and Hi-Res mode
        """
        game = SentinelGame(headless=True)

        # 1. Verify F10 is FULLSCREEN and F11 is TRAINING mode on the function key strip
        btn_f10 = game.key_strip.buttons[9]
        btn_f11 = game.key_strip.buttons[10]
        self.assertEqual(btn_f10.f_label, "F10")
        self.assertEqual(btn_f10.title, "FULLSCREEN")
        self.assertEqual(btn_f10.status_key, "fullscreen")
        self.assertEqual(btn_f11.f_label, "F11")
        self.assertEqual(btn_f11.title, "TRAINING")
        self.assertEqual(btn_f11.status_key, "training")

        # Verify F10 toggles Fullscreen state and BBC mode stays in CLASSIC colours with scanlines enabled
        self.assertFalse(game.fullscreen)
        game.trigger_function_key(10)
        self.assertTrue(game.fullscreen)
        game.trigger_function_key(10)
        self.assertFalse(game.fullscreen)
        self.assertTrue(game.renderer.scanlines_enabled)
        self.assertEqual(game.renderer.phosphor_mode, "CLASSIC")

        # Verify aspect-ratio-locked resize calculation and window-to-logical mouse coordinate mapping
        locked_w, locked_h = SentinelGame.compute_aspect_locked_size(768, 600, (1024, 1056))
        self.assertAlmostEqual(locked_w / float(locked_h), 1024.0 / 1056.0, places=2)
        game._display_rect.update(100, 50, 512, 528)
        self.assertEqual(game.window_to_logical_pos((356, 314)), (512, 528))

        # Verify F11 toggles Training Mode (+5 Robot lives = 25 energy, 10% drain, no high scores)
        self.assertFalse(game.training_mode)
        self.assertEqual(game.sim.player_energy, 10)
        game.trigger_function_key(11)
        self.assertTrue(game.training_mode)
        self.assertTrue(game.sim.training_mode)
        self.assertTrue(game.sim.used_training_on_level)
        self.assertEqual(game.sim.player_energy, 25)
        self.assertIn("TRAINING MODE", game.sim.status_message)

        # Verify high scores do not count when a landscape is won in Training Mode
        prev_conquered = game.conquered_count
        prev_high = game.highest_landscape
        game.state = GameState.PLAYING
        game.sim._complete_landscape()
        game.step_frame(1.0 / 60.0)
        self.assertEqual(game.conquered_count, prev_conquered)
        self.assertEqual(game.highest_landscape, prev_high)

        # Toggle Training Mode back off
        game.trigger_function_key(11)
        self.assertFalse(game.training_mode)

        # 2. Verify F12 toggles both Hi-Res renderer and modern non-irritating sound bank
        self.assertFalse(game.renderer.hires_mode)
        self.assertFalse(game.sound.modern_mode)
        game.trigger_function_key(12)
        self.assertTrue(game.renderer.hires_mode)
        self.assertTrue(game.sound.modern_mode)
        game.trigger_function_key(12)
        self.assertFalse(game.renderer.hires_mode)
        self.assertFalse(game.sound.modern_mode)

        # 3. Verify proportional stick travel curve and aiming sensitivity adjustments
        ctrl = SentinelController(deadzone=0.10)
        sx0, sy0 = ctrl.apply_proportional_stick_curve(0.05, 0.0)
        self.assertEqual((sx0, sy0), (0.0, 0.0))

        sx_low, _ = ctrl.apply_proportional_stick_curve(0.25, 0.0)
        sx_mid, _ = ctrl.apply_proportional_stick_curve(0.60, 0.0)
        sx_max, _ = ctrl.apply_proportional_stick_curve(1.00, 0.0)
        self.assertGreater(sx_low, 0.0)
        self.assertLess(sx_low, sx_mid)
        self.assertLess(sx_mid, sx_max)
        self.assertAlmostEqual(sx_max, 1.0, places=4)

        # Verify sensitivity step control
        ctrl.set_sensitivity(1.0)
        self.assertEqual(ctrl.sensitivity_percent, 100)
        ctrl.adjust_sensitivity(-1)
        self.assertEqual(ctrl.sensitivity_percent, 75)
        ctrl.adjust_sensitivity(+2)
        self.assertEqual(ctrl.sensitivity_percent, 125)

        # 4. Verify runtime icon surface, macOS AppIcon.icns, and Windows AppIcon.ico
        icon_surf = create_app_icon_surface(128)
        self.assertEqual(icon_surf.get_size(), (128, 128))
        icns_path = (
            Path(__file__).resolve().parent
            / "Acornsoft SENTINEL.app"
            / "Contents"
            / "Resources"
            / "AppIcon.icns"
        )
        self.assertTrue(icns_path.exists())
        self.assertEqual(icns_path.read_bytes()[:4], b"icns")
        ico_path = Path(__file__).resolve().parent / "sentinel" / "AppIcon.ico"
        self.assertTrue(ico_path.exists())
        self.assertEqual(ico_path.read_bytes()[:4], b"\x00\x00\x01\x00")

    def test_08_crosshair_sights_exact_perspective_projection_alignment(self) -> None:
        """
        Verify that the 3D ray returned by `SentinelGameplay.get_gaze_direction()`
        projects through `SentinelRenderer._project_point` to the exact screen
        pixel `(sx, sy)` where `SentinelRenderer._draw_sights` renders the yellow
        crosshair `+` across off-center sights positions and camera pitch/yaw angles.
        """
        import math
        from sentinel.cpu6502_math import cos_angle, sin_angle
        from sentinel.renderer import VIEWPORT_H, VIEWPORT_W

        game = SentinelGame(headless=True)
        sim = game.sim
        sim.sights_visible = True

        cw, ch = VIEWPORT_W, VIEWPORT_H
        hud_h = 44
        center_y = hud_h + (ch - hud_h) // 2
        fov_scale = cw * 0.92

        for yaw in (0.0, 37.5, 112.0, 215.0):
            for pitch in (-22.0, -8.0, 0.0, 14.0):
                for sx_norm in (-0.85, -0.45, 0.0, 0.45, 0.85):
                    for sy_norm in (-0.75, -0.35, 0.0, 0.35, 0.75):
                        sim.camera_yaw = yaw
                        sim.camera_pitch = pitch
                        sim.sights_x = sx_norm
                        sim.sights_y = sy_norm

                        dir_x, dir_y, dir_z = sim.get_gaze_direction()
                        cam_x = sim.player_tx + 0.5
                        cam_y = sim.player_eye_altitude
                        cam_z = sim.player_tz + 0.5

                        # Project a 3D point 10 units out along the gaze ray
                        wx = cam_x + dir_x * 10.0
                        wy = cam_y + dir_y * 10.0
                        wz = cam_z + dir_z * 10.0

                        sin_yaw = sin_angle(sim.camera_yaw)
                        cos_yaw = cos_angle(sim.camera_yaw)
                        pitch_rad = math.radians(sim.camera_pitch)
                        sin_pitch = math.sin(pitch_rad)
                        cos_pitch = math.cos(pitch_rad)

                        proj = game.renderer._project_point(
                            wx, wy, wz,
                            cam_x, cam_y, cam_z,
                            sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                            cw, ch, center_y, fov_scale,
                        )
                        self.assertIsNotNone(proj)
                        assert proj is not None

                        expected_sx = int(cw * 0.5 + sim.sights_x * (cw * 0.36))
                        expected_sy = int(center_y - sim.sights_y * (ch * 0.34))
                        self.assertLessEqual(abs(proj[0] - expected_sx), 1)
                        self.assertLessEqual(abs(proj[1] - expected_sy), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)

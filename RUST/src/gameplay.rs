//! Core Simulation & Gameplay Engine for The Sentinel (1986).
//!
//! Mirrors `PYTHON/sentinel/gameplay.py` 1-to-1.

use std::collections::HashSet;

use crate::cpu6502_math::{
    adc_bcd16, angle_diff_s8, atan2_256, bcd16_to_int, cos_angle, int_to_bcd16, sin_angle, SeedLFSR,
};
use crate::landscape::{
    generate_landscape, DitherMode, LandscapeData, ObjectType, TileInfo, WorldObject, GRID_TILES,
};

pub const EYE_HEIGHT_ABOVE_SURFACE: f64 = 1.25;
pub const INITIAL_PLAYER_ENERGY: i32 = 10;
pub const TRAINING_INITIAL_ENERGY: i32 = 25;
pub const TRAINING_DRAIN_RATE: f64 = 0.10;
pub const GOLDEN_ROBOT_ENERGY: i32 = 15;

#[derive(Clone, Debug)]
pub struct GazeHit {
    pub hit_valid: bool,
    pub tx: i32,
    pub tz: i32,
    pub tile_base_altitude: i32,
    pub tile_is_flat: bool,
    pub stack_top_altitude: f64,
    pub surface_visible: bool,
    pub top_object: Option<WorldObject>,
    pub hit_robot: Option<WorldObject>,
    pub hit_pedestal: Option<WorldObject>,
    pub distance: f64,
}

impl Default for GazeHit {
    fn default() -> Self {
        Self {
            hit_valid: false,
            tx: -1,
            tz: -1,
            tile_base_altitude: 0,
            tile_is_flat: false,
            stack_top_altitude: 0.0,
            surface_visible: false,
            top_object: None,
            hit_robot: None,
            hit_pedestal: None,
            distance: 0.0,
        }
    }
}

pub struct SentinelGameplay {
    pub authentic_fps: bool,
    pub training_mode: bool,
    pub used_training_on_level: bool,
    training_boost_granted: bool,
    pub training_drain_accum: f64,
    pub lfsr: SeedLFSR,
    pub landscape: LandscapeData,
    pub objects: Vec<WorldObject>,
    pub next_obj_id: i32,

    pub player_energy: i32,
    pub player_robot_id: i32,
    pub player_tx: i32,
    pub player_tz: i32,
    pub camera_yaw: f64,
    pub camera_pitch: f64,

    pub sights_visible: bool,
    pub sights_x: f64,
    pub sights_y: f64,

    pub exposure_level: i32,
    pub active_meanie_id: Option<i32>,
    pub status_message: String,
    pub status_timer: f64,

    pub level_won: bool,
    pub game_over: bool,
    pub game_over_reason: String,
    pub next_landscape_num: i32,
    pub next_secret_code: String,

    pub sound_events: Vec<String>,
    pub last_gaze_hit: Option<GazeHit>,
}

impl SentinelGameplay {
    pub fn new(landscape_num: i32, authentic_fps: bool, training_mode: bool) -> Self {
        let mut sim = Self {
            authentic_fps,
            training_mode,
            used_training_on_level: training_mode,
            training_boost_granted: training_mode,
            training_drain_accum: 0.0,
            lfsr: SeedLFSR::new(landscape_num),
            landscape: generate_landscape(landscape_num),
            objects: Vec::new(),
            next_obj_id: 1,
            player_energy: if training_mode {
                TRAINING_INITIAL_ENERGY
            } else {
                INITIAL_PLAYER_ENERGY
            },
            player_robot_id: -1,
            player_tx: 0,
            player_tz: 0,
            camera_yaw: 0.0,
            camera_pitch: -4.0,
            sights_visible: false,
            sights_x: 0.0,
            sights_y: 0.0,
            exposure_level: 0,
            active_meanie_id: None,
            status_message: String::new(),
            status_timer: 0.0,
            level_won: false,
            game_over: false,
            game_over_reason: String::new(),
            next_landscape_num: 0,
            next_secret_code: String::new(),
            sound_events: Vec::new(),
            last_gaze_hit: None,
        };
        sim.load_landscape(landscape_num);
        sim
    }

    pub fn load_landscape(&mut self, landscape_num_raw: i32) {
        let landscape_num = landscape_num_raw.rem_euclid(10000);
        self.lfsr = SeedLFSR::new(landscape_num);
        for _ in 0..120 {
            self.lfsr.get_next_seed_number();
        }

        self.landscape = generate_landscape(landscape_num);
        self.objects = self.landscape.initial_objects.clone();
        self.next_obj_id = self.objects.iter().map(|o| o.obj_id).max().unwrap_or(0) + 1;

        self.used_training_on_level = self.training_mode;
        self.training_boost_granted = self.training_mode;
        self.training_drain_accum = 0.0;
        self.player_energy = if self.training_mode {
            TRAINING_INITIAL_ENERGY
        } else {
            INITIAL_PLAYER_ENERGY
        };
        self.player_tx = self.landscape.player_start_tile.0;
        self.player_tz = self.landscape.player_start_tile.1;
        self.camera_yaw = self.landscape.player_start_yaw;
        self.camera_pitch = -4.0;
        self.sights_visible = false;
        self.sights_x = 0.0;
        self.sights_y = 0.0;
        self.exposure_level = 0;
        self.active_meanie_id = None;
        self.level_won = false;
        self.game_over = false;
        self.game_over_reason.clear();
        self.status_message = if self.training_mode {
            format!("TRAINING MODE — LANDSCAPE {}", self.landscape.landscape_str)
        } else {
            format!("LANDSCAPE {}", self.landscape.landscape_str)
        };
        self.status_timer = 2.5;

        self.player_robot_id = -1;
        for obj in &self.objects {
            if obj.obj_type == ObjectType::Robot && obj.tx == self.player_tx && obj.tz == self.player_tz {
                self.player_robot_id = obj.obj_id;
                break;
            }
        }

        self.last_gaze_hit = Some(self.follow_gaze_vector());
    }

    pub fn set_training_mode(&mut self, enabled: bool) -> bool {
        self.training_mode = enabled;
        if self.training_mode {
            self.used_training_on_level = true;
            if !self.training_boost_granted {
                self.player_energy += TRAINING_INITIAL_ENERGY - INITIAL_PLAYER_ENERGY;
                self.training_boost_granted = true;
            }
            self.set_status("TRAINING MODE: +5 LIVES & 10% DRAIN (NO HIGH SCORE)", 3.0);
        } else {
            self.training_drain_accum = 0.0;
            self.set_status("TRAINING MODE OFF (STANDARD DRAIN)", 2.4);
        }
        self.training_mode
    }

    pub fn get_tile(&self, tx: i32, tz: i32) -> Option<&TileInfo> {
        if tx >= 0 && tx < GRID_TILES as i32 && tz >= 0 && tz < GRID_TILES as i32 {
            Some(&self.landscape.tiles[tz as usize][tx as usize])
        } else {
            None
        }
    }

    pub fn get_objects_on_tile(&self, tx: i32, tz: i32) -> Vec<WorldObject> {
        let mut objs: Vec<WorldObject> = self
            .objects
            .iter()
            .filter(|o| o.tx == tx && o.tz == tz)
            .cloned()
            .collect();
        objs.sort_by(|a, b| a.base_altitude.total_cmp(&b.base_altitude));
        objs
    }

    pub fn get_top_object_on_tile(&self, tx: i32, tz: i32) -> Option<WorldObject> {
        self.get_objects_on_tile(tx, tz).pop()
    }

    pub fn get_stack_surface_altitude(&self, tx: i32, tz: i32) -> f64 {
        let Some(tile) = self.get_tile(tx, tz) else {
            return 1.0;
        };
        let mut alt = tile.base_altitude as f64;
        for obj in self.get_objects_on_tile(tx, tz) {
            if obj.obj_type == ObjectType::Boulder || obj.obj_type == ObjectType::Pedestal {
                alt = obj.top_altitude();
            }
        }
        alt
    }

    pub fn can_tile_accept_new_object(&self, tx: i32, tz: i32) -> (bool, f64) {
        let Some(tile) = self.get_tile(tx, tz) else {
            return (false, 0.0);
        };
        if !tile.is_flat() {
            return (false, 0.0);
        }
        let objs = self.get_objects_on_tile(tx, tz);
        if objs.is_empty() {
            return (true, tile.base_altitude as f64);
        }
        let top = &objs[objs.len() - 1];
        if top.obj_type == ObjectType::Boulder || top.obj_type == ObjectType::Pedestal {
            (true, top.top_altitude())
        } else {
            (false, top.top_altitude())
        }
    }

    #[inline]
    pub fn player_standing_altitude(&self) -> f64 {
        for obj in &self.objects {
            if obj.obj_id == self.player_robot_id {
                return obj.base_altitude;
            }
        }
        self.get_tile(self.player_tx, self.player_tz)
            .map(|t| t.base_altitude as f64)
            .unwrap_or(1.0)
    }

    #[inline]
    pub fn player_eye_altitude(&self) -> f64 {
        self.player_standing_altitude() + EYE_HEIGHT_ABOVE_SURFACE
    }

    pub fn get_energy_icons(&self) -> (i32, i32, i32, i32) {
        let mut rem = self.player_energy.max(0);
        let golden = rem / GOLDEN_ROBOT_ENERGY;
        rem %= GOLDEN_ROBOT_ENERGY;
        let robots = rem / ObjectType::Robot.energy_value();
        rem %= ObjectType::Robot.energy_value();
        let boulders = rem / ObjectType::Boulder.energy_value();
        rem %= ObjectType::Boulder.energy_value();
        let trees = rem;
        (golden, robots, boulders, trees)
    }

    pub fn toggle_sights(&mut self) {
        self.sights_visible = !self.sights_visible;
        self.sights_x = 0.0;
        self.sights_y = 0.0;
        if self.sights_visible {
            self.sound_events.push("sights_on".to_string());
        } else {
            self.sound_events.push("sights_off".to_string());
        }
        self.last_gaze_hit = Some(self.follow_gaze_vector());
    }

    pub fn u_turn(&mut self) {
        self.camera_yaw = (self.camera_yaw + 128.0).rem_euclid(256.0);
        self.sync_player_robot_yaw();
        self.sound_events.push("u_turn".to_string());
        self.last_gaze_hit = Some(self.follow_gaze_vector());
    }

    pub fn sync_player_robot_yaw(&mut self) {
        for obj in &mut self.objects {
            if obj.obj_id == self.player_robot_id {
                obj.yaw = self.camera_yaw;
                break;
            }
        }
    }

    pub fn pan_or_move_sights(&mut self, yaw_input: f64, pitch_input: f64, dt: f64) {
        if yaw_input.abs() < 1e-4 && pitch_input.abs() < 1e-4 {
            return;
        }
        if !self.sights_visible {
            let yaw_speed = 46.0;
            let pitch_speed = 32.0;
            self.camera_yaw = (self.camera_yaw + yaw_input * yaw_speed * dt).rem_euclid(256.0);
            self.camera_pitch = (self.camera_pitch + pitch_input * pitch_speed * dt).clamp(-42.0, 35.0);
        } else {
            let sights_speed = 1.15;
            self.sights_x += yaw_input * sights_speed * dt;
            self.sights_y += pitch_input * sights_speed * dt;

            if self.sights_x > 0.72 {
                let overflow = self.sights_x - 0.72;
                self.sights_x = 0.72;
                self.camera_yaw = (self.camera_yaw + overflow * 36.0).rem_euclid(256.0);
            } else if self.sights_x < -0.72 {
                let overflow = self.sights_x + 0.72;
                self.sights_x = -0.72;
                self.camera_yaw = (self.camera_yaw + overflow * 36.0).rem_euclid(256.0);
            }

            if self.sights_y > 0.62 {
                let overflow = self.sights_y - 0.62;
                self.sights_y = 0.62;
                self.camera_pitch = (self.camera_pitch + overflow * 28.0).min(35.0);
            } else if self.sights_y < -0.62 {
                let overflow = self.sights_y + 0.62;
                self.sights_y = -0.62;
                self.camera_pitch = (self.camera_pitch + overflow * 28.0).max(-42.0);
            }
        }

        self.sync_player_robot_yaw();
        self.last_gaze_hit = Some(self.follow_gaze_vector());
    }

    pub fn get_gaze_direction(&self) -> (f64, f64, f64) {
        let (rx, ry) = if self.sights_visible {
            (
                self.sights_x * (0.36 / 0.92),
                self.sights_y * (0.34 * (248.0 / 256.0) / 0.92),
            )
        } else {
            (0.0, 0.0)
        };
        let cz = 1.0;

        let pitch_rad = self.camera_pitch.to_radians();
        let sin_p = pitch_rad.sin();
        let cos_p = pitch_rad.cos();
        let dy = ry * cos_p + cz * sin_p;
        let rz = -ry * sin_p + cz * cos_p;

        let sin_y = sin_angle(self.camera_yaw);
        let cos_y = cos_angle(self.camera_yaw);
        let dx = rx * cos_y + rz * sin_y;
        let dz = -rx * sin_y + rz * cos_y;

        let norm = (dx * dx + dy * dy + dz * dz).sqrt();
        if norm > 1e-8 {
            (dx / norm, dy / norm, dz / norm)
        } else {
            (0.0, 0.0, 1.0)
        }
    }

    pub fn can_see_tile_surface(&self, target_tx: i32, target_tz: i32) -> bool {
        if target_tx == self.player_tx && target_tz == self.player_tz {
            return false;
        }
        if self.get_tile(target_tx, target_tz).is_none() {
            return false;
        }

        let eye_y = self.player_eye_altitude();
        let surface_y = self.get_stack_surface_altitude(target_tx, target_tz);
        if surface_y >= eye_y {
            return false;
        }

        let mut ignore = HashSet::new();
        ignore.insert((self.player_tx, self.player_tz));
        ignore.insert((target_tx, target_tz));

        self.ray_clear_between(
            self.player_tx as f64 + 0.5,
            eye_y,
            self.player_tz as f64 + 0.5,
            target_tx as f64 + 0.5,
            surface_y + 0.05,
            target_tz as f64 + 0.5,
            Some(&ignore),
        )
    }

    fn ray_clear_between(
        &self,
        x0: f64,
        y0: f64,
        z0: f64,
        x1: f64,
        y1: f64,
        z1: f64,
        ignore_tiles: Option<&HashSet<(i32, i32)>>,
    ) -> bool {
        let dx = x1 - x0;
        let dy = y1 - y0;
        let dz = z1 - z0;
        let horiz_dist = dx.hypot(dz);
        if horiz_dist < 0.25 {
            return true;
        }

        let steps = ((horiz_dist * 6.0) as i32).max(8);
        for i in 1..steps {
            let t = (i as f64) / (steps as f64);
            let rx = x0 + dx * t;
            let ry = y0 + dy * t;
            let rz = z0 + dz * t;
            let tx = rx.floor() as i32;
            let tz = rz.floor() as i32;
            if let Some(ig) = ignore_tiles {
                if ig.contains(&(tx, tz)) {
                    continue;
                }
            }
            let Some(tile) = self.get_tile(tx, tz) else {
                return false;
            };
            let u = rx - (tx as f64);
            let v = rz - (tz as f64);
            let terrain_h = tile.height_at_local(u, v);
            let radial = (u - 0.5).hypot(v - 0.5);
            let stack_h = if tile.is_flat() && radial <= 0.41 {
                self.get_stack_surface_altitude(tx, tz)
            } else {
                terrain_h
            };
            let obstacle_h = terrain_h.max(stack_h);
            if ry < obstacle_h - 0.04 {
                return false;
            }
        }
        true
    }

    pub fn follow_gaze_vector(&self) -> GazeHit {
        let (dir_x, dir_y, dir_z) = self.get_gaze_direction();

        let x0 = self.player_tx as f64 + 0.5;
        let y0 = self.player_eye_altitude();
        let z0 = self.player_tz as f64 + 0.5;

        let mut hit_robot: Option<WorldObject> = None;
        let mut hit_pedestal: Option<WorldObject> = None;

        let step_size = 0.03;
        let max_steps = (46.0 / step_size) as i32;

        for step in 8..max_steps {
            let mut dist = (step as f64) * step_size;
            let mut rx = x0 + dir_x * dist;
            let mut ry = y0 + dir_y * dist;
            let mut rz = z0 + dir_z * dist;

            let mut tx = rx.floor() as i32;
            let mut tz = rz.floor() as i32;
            if tx < 0 || tx >= GRID_TILES as i32 || tz < 0 || tz >= GRID_TILES as i32 {
                break;
            }
            if tx == self.player_tx && tz == self.player_tz {
                continue;
            }

            let mut tile = &self.landscape.tiles[tz as usize][tx as usize];
            let u = rx - (tx as f64);
            let v = rz - (tz as f64);
            let terrain_h = tile.height_at_local(u, v);
            let mut stack_top = self.get_stack_surface_altitude(tx, tz);
            let mut objs = self.get_objects_on_tile(tx, tz);
            let mut top_obj = objs.last().cloned();

            let radial_dist = (u - 0.5).hypot(v - 0.5);
            for obj in &objs {
                if obj.obj_type == ObjectType::Robot && obj.obj_id != self.player_robot_id {
                    if radial_dist <= 0.36
                        && obj.base_altitude - 0.05 <= ry
                        && ry <= obj.top_altitude() + 0.10
                        && hit_robot.is_none()
                    {
                        hit_robot = Some(obj.clone());
                    }
                } else if obj.obj_type == ObjectType::Pedestal
                    && radial_dist <= 0.44
                    && obj.base_altitude - 0.05 <= ry
                    && ry <= obj.top_altitude() + 0.15
                    && hit_pedestal.is_none()
                {
                    hit_pedestal = Some(obj.clone());
                }
            }

            if let Some(ref top) = top_obj {
                let obj_rad = if top.obj_type == ObjectType::Boulder || top.obj_type == ObjectType::Pedestal {
                    0.41
                } else {
                    0.35
                };
                if radial_dist <= obj_rad
                    && top.base_altitude <= ry
                    && ry <= top.top_altitude()
                    && y0 > top.base_altitude
                    && self.can_see_tile_surface(tx, tz)
                {
                    return GazeHit {
                        hit_valid: true,
                        tx,
                        tz,
                        tile_base_altitude: tile.base_altitude,
                        tile_is_flat: tile.is_flat(),
                        stack_top_altitude: stack_top,
                        surface_visible: true,
                        top_object: Some(top.clone()),
                        hit_robot: hit_robot.or_else(|| {
                            if top.obj_type == ObjectType::Robot {
                                Some(top.clone())
                            } else {
                                None
                            }
                        }),
                        hit_pedestal: hit_pedestal.or_else(|| {
                            if top.obj_type == ObjectType::Pedestal {
                                Some(top.clone())
                            } else {
                                None
                            }
                        }),
                        distance: dist,
                    };
                }
            }

            let hit_stack_column = (stack_top > terrain_h) && (radial_dist <= 0.41) && (ry <= stack_top);
            let hit_ground = ry <= terrain_h;
            if hit_stack_column || hit_ground {
                if hit_ground && !hit_stack_column && step > 8 {
                    let mut lo = ((step - 1) as f64) * step_size;
                    let mut hi = dist;
                    for _ in 0..7 {
                        let mid = 0.5 * (lo + hi);
                        let mx = x0 + dir_x * mid;
                        let my = y0 + dir_y * mid;
                        let mz = z0 + dir_z * mid;
                        let mtx = mx.floor() as i32;
                        let mtz = mz.floor() as i32;
                        if mtx >= 0 && mtx < GRID_TILES as i32 && mtz >= 0 && mtz < GRID_TILES as i32 {
                            let mtile = &self.landscape.tiles[mtz as usize][mtx as usize];
                            let mh = mtile.height_at_local(mx - (mtx as f64), mz - (mtz as f64));
                            if my <= mh {
                                hi = mid;
                            } else {
                                lo = mid;
                            }
                        } else {
                            hi = mid;
                        }
                    }
                    dist = hi;
                    rx = x0 + dir_x * dist;
                    ry = y0 + dir_y * dist;
                    rz = z0 + dir_z * dist;
                    let _ = ry;
                    tx = (rx.floor() as i32).clamp(0, GRID_TILES as i32 - 1);
                    tz = (rz.floor() as i32).clamp(0, GRID_TILES as i32 - 1);
                    tile = &self.landscape.tiles[tz as usize][tx as usize];
                    stack_top = self.get_stack_surface_altitude(tx, tz);
                    objs = self.get_objects_on_tile(tx, tz);
                    top_obj = objs.last().cloned();
                }

                let surface_vis = tile.is_flat()
                    && (y0 > stack_top)
                    && (dir_y < 0.0)
                    && self.can_see_tile_surface(tx, tz);
                return GazeHit {
                    hit_valid: true,
                    tx,
                    tz,
                    tile_base_altitude: tile.base_altitude,
                    tile_is_flat: tile.is_flat(),
                    stack_top_altitude: stack_top,
                    surface_visible: surface_vis,
                    hit_robot: hit_robot.or_else(|| {
                        top_obj
                            .as_ref()
                            .filter(|o| o.obj_type == ObjectType::Robot)
                            .cloned()
                    }),
                    hit_pedestal: hit_pedestal.or_else(|| {
                        top_obj
                            .as_ref()
                            .filter(|o| o.obj_type == ObjectType::Pedestal)
                            .cloned()
                    }),
                    top_object: top_obj,
                    distance: dist,
                };
            }
        }

        if let Some(robot) = hit_robot {
            let r_tile = &self.landscape.tiles[robot.tz as usize][robot.tx as usize];
            return GazeHit {
                hit_valid: true,
                tx: robot.tx,
                tz: robot.tz,
                tile_base_altitude: r_tile.base_altitude,
                tile_is_flat: r_tile.is_flat(),
                stack_top_altitude: robot.base_altitude,
                surface_visible: self.can_see_tile_surface(robot.tx, robot.tz),
                top_object: Some(robot.clone()),
                hit_robot: Some(robot.clone()),
                hit_pedestal,
                distance: ((robot.tx - self.player_tx) as f64).hypot((robot.tz - self.player_tz) as f64),
            };
        }

        GazeHit::default()
    }

    pub fn aim_at_tile(&mut self, target_tx: i32, target_tz: i32, aim_at_top_object: bool) -> GazeHit {
        let dx = (target_tx as f64 + 0.5) - (self.player_tx as f64 + 0.5);
        let dz = (target_tz as f64 + 0.5) - (self.player_tz as f64 + 0.5);
        let horiz = dx.hypot(dz);
        self.camera_yaw = atan2_256(dx, dz);
        self.sights_visible = true;
        self.sights_x = 0.0;
        self.sights_y = 0.0;

        let top_obj = self.get_top_object_on_tile(target_tx, target_tz);
        let target_y = if aim_at_top_object {
            if let Some(top) = top_obj {
                (top.base_altitude + top.top_altitude()) * 0.5
            } else {
                self.get_stack_surface_altitude(target_tx, target_tz)
            }
        } else {
            self.get_stack_surface_altitude(target_tx, target_tz)
        };

        let dy = target_y - self.player_eye_altitude();
        if horiz > 1e-5 {
            self.camera_pitch = dy.atan2(horiz).to_degrees();
        } else {
            self.camera_pitch = -10.0;
        }
        self.sync_player_robot_yaw();
        let hit = self.follow_gaze_vector();
        self.last_gaze_hit = Some(hit.clone());
        hit
    }

    pub fn action_absorb(&mut self) -> bool {
        if !self.sights_visible {
            self.set_status_snd("SIGHTS REQUIRED (PRESS SPACE)", Some("error"));
            return false;
        }

        let hit = self.follow_gaze_vector();
        self.last_gaze_hit = Some(hit.clone());
        if !hit.hit_valid || hit.tx < 0 {
            self.set_status_snd("NO TARGET IN SIGHTS", Some("error"));
            return false;
        }

        let objs = self.get_objects_on_tile(hit.tx, hit.tz);
        if objs.is_empty() {
            self.set_status_snd("NOTHING ON TILE TO ABSORB", Some("error"));
            return false;
        }

        let target = objs[objs.len() - 1].clone();
        if target.obj_type == ObjectType::Pedestal {
            self.set_status_snd("PEDESTAL CANNOT BE ABSORBED", Some("error"));
            return false;
        }

        if self.player_eye_altitude() <= target.base_altitude {
            self.set_status_snd("TOO LOW TO SEE TARGET BASE", Some("error"));
            return false;
        }

        let mut ignore = HashSet::new();
        ignore.insert((self.player_tx, self.player_tz));
        ignore.insert((hit.tx, hit.tz));
        if !self.ray_clear_between(
            self.player_tx as f64 + 0.5,
            self.player_eye_altitude(),
            self.player_tz as f64 + 0.5,
            hit.tx as f64 + 0.5,
            target.base_altitude + 0.05,
            hit.tz as f64 + 0.5,
            Some(&ignore),
        ) {
            self.set_status_snd("TARGET BASE OCCLUDED", Some("error"));
            return false;
        }

        let gain = target.energy_value();
        self.player_energy += gain;
        self.objects.retain(|o| o.obj_id != target.obj_id);
        if self.active_meanie_id == Some(target.obj_id) {
            self.active_meanie_id = None;
        }

        self.sound_events.push("absorb".to_string());
        self.set_status_snd(&format!("ABSORBED {} (+{} ENERGY)", target.obj_type.name(), gain), None);
        self.last_gaze_hit = Some(self.follow_gaze_vector());
        true
    }

    pub fn action_create(&mut self, obj_type: ObjectType) -> Option<WorldObject> {
        if !self.sights_visible {
            self.set_status_snd("SIGHTS REQUIRED (PRESS SPACE)", Some("error"));
            return None;
        }

        let cost = obj_type.energy_value();
        if self.player_energy < cost {
            self.set_status_snd(&format!("INSUFFICIENT ENERGY (NEED {})", cost), Some("error"));
            return None;
        }

        let hit = self.follow_gaze_vector();
        self.last_gaze_hit = Some(hit.clone());
        if !hit.hit_valid || !hit.tile_is_flat {
            self.set_status_snd("MUST TARGET A FLAT TILE", Some("error"));
            return None;
        }

        let (can_place, base_alt) = self.can_tile_accept_new_object(hit.tx, hit.tz);
        if !can_place {
            self.set_status_snd("TILE ALREADY OCCUPIED", Some("error"));
            return None;
        }

        if self.player_eye_altitude() <= base_alt || !self.can_see_tile_surface(hit.tx, hit.tz) {
            self.set_status_snd("CANNOT SEE TILE SURFACE", Some("error"));
            return None;
        }

        self.player_energy -= cost;
        let mut new_obj = WorldObject::new(
            self.next_obj_id,
            obj_type,
            hit.tx,
            hit.tz,
            base_alt,
            (self.camera_yaw + 128.0).rem_euclid(256.0),
        );
        new_obj.dither_progress = 1.0;
        new_obj.dither_mode = DitherMode::Materialize;
        self.next_obj_id += 1;
        self.objects.push(new_obj.clone());
        self.sound_events.push("create".to_string());
        self.set_status_snd(&format!("CREATED {} (-{} ENERGY)", obj_type.name(), cost), None);
        self.last_gaze_hit = Some(self.follow_gaze_vector());
        Some(new_obj)
    }

    pub fn action_transfer(&mut self) -> bool {
        if !self.sights_visible {
            self.set_status_snd("SIGHTS REQUIRED (PRESS SPACE)", Some("error"));
            return false;
        }

        let hit = self.follow_gaze_vector();
        self.last_gaze_hit = Some(hit.clone());
        if !hit.hit_valid {
            self.set_status_snd("NO ROBOT IN SIGHTS", Some("error"));
            return false;
        }

        let mut target_robot = hit.hit_robot.clone();
        if target_robot.is_none() {
            if let Some(ref top) = hit.top_object {
                if top.obj_type == ObjectType::Robot {
                    target_robot = Some(top.clone());
                }
            }
        }

        if target_robot.is_none() {
            if let Some(ref top) = hit.top_object {
                if top.obj_type == ObjectType::Pedestal {
                    if self.can_see_tile_surface(hit.tx, hit.tz) {
                        self.complete_landscape();
                        return true;
                    } else {
                        self.set_status_snd("CLIMB HIGHER TO REACH PEDESTAL", Some("error"));
                        return false;
                    }
                }
            }
        }

        let Some(target) = target_robot else {
            self.set_status_snd("TARGET A ROBOT TO TRANSFER (Q)", Some("error"));
            return false;
        };
        if target.obj_id == self.player_robot_id {
            self.set_status_snd("TARGET A ROBOT TO TRANSFER (Q)", Some("error"));
            return false;
        }

        self.player_robot_id = target.obj_id;
        self.player_tx = target.tx;
        self.player_tz = target.tz;
        self.sights_visible = false;
        self.sights_x = 0.0;
        self.sights_y = 0.0;
        self.sound_events.push("transfer".to_string());

        let tile_objs = self.get_objects_on_tile(self.player_tx, self.player_tz);
        if tile_objs.iter().any(|o| o.obj_type == ObjectType::Pedestal) {
            self.complete_landscape();
            return true;
        }

        self.set_status_snd(&format!("TRANSFERRED TO ({}, {})", self.player_tx, self.player_tz), None);
        self.last_gaze_hit = Some(self.follow_gaze_vector());
        true
    }

    pub fn action_hyperspace(&mut self) -> bool {
        let cost = ObjectType::Robot.energy_value();
        if self.player_energy < cost {
            self.set_status_snd("NEED 3 ENERGY FOR HYPERSPACE", Some("error"));
            return false;
        }

        let current_alt = self.player_standing_altitude();
        let mut candidates: Vec<TileInfo> = Vec::new();
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                if tx as i32 == self.player_tx && tz as i32 == self.player_tz {
                    continue;
                }
                let tile = &self.landscape.tiles[tz][tx];
                if tile.is_flat()
                    && self.get_objects_on_tile(tx as i32, tz as i32).is_empty()
                    && (tile.base_altitude as f64) <= current_alt
                {
                    candidates.push(tile.clone());
                }
            }
        }
        if candidates.is_empty() {
            for tz in 0..GRID_TILES {
                for tx in 0..GRID_TILES {
                    let tile = &self.landscape.tiles[tz][tx];
                    if tile.is_flat() && self.get_objects_on_tile(tx as i32, tz as i32).is_empty() {
                        candidates.push(tile.clone());
                    }
                }
            }
        }
        if candidates.is_empty() {
            self.set_status_snd("NO FLAT TILE FOR HYPERSPACE", Some("error"));
            return false;
        }

        let idx = (self.lfsr.get_next_seed_number() as usize) % candidates.len();
        let choice = &candidates[idx];
        self.player_energy -= cost;

        let mut new_robot = WorldObject::new(
            self.next_obj_id,
            ObjectType::Robot,
            choice.tx,
            choice.tz,
            choice.base_altitude as f64,
            self.camera_yaw,
        );
        new_robot.dither_progress = 1.0;
        new_robot.dither_mode = DitherMode::Materialize;
        self.next_obj_id += 1;
        self.objects.push(new_robot.clone());

        self.player_robot_id = new_robot.obj_id;
        self.player_tx = choice.tx;
        self.player_tz = choice.tz;
        self.sights_visible = false;
        self.sights_x = 0.0;
        self.sights_y = 0.0;
        self.exposure_level = 0;
        self.revert_active_meanie();
        self.sound_events.push("hyperspace".to_string());
        self.set_status_snd(&format!("HYPERSPACE TO ALTITUDE {}", choice.base_altitude), None);
        self.last_gaze_hit = Some(self.follow_gaze_vector());
        true
    }

    pub fn complete_landscape(&mut self) {
        self.level_won = true;
        let cur_bcd = int_to_bcd16(self.landscape.landscape_num);
        let energy_skip = self.player_energy.clamp(1, 99);
        let skip_bcd = int_to_bcd16(energy_skip);
        let next_bcd = adc_bcd16(cur_bcd, skip_bcd);
        self.next_landscape_num = bcd16_to_int(next_bcd);
        let next_land = generate_landscape(self.next_landscape_num);
        self.next_secret_code = next_land.secret_code;
        self.sound_events.push("victory".to_string());
        self.set_status_snd(
            &format!(
                "LANDSCAPE {} CONQUERED! NEXT: {} CODE: {}",
                self.landscape.landscape_str, next_land.landscape_str, self.next_secret_code
            ),
            None,
        );
    }

    pub fn check_enemy_gaze_on_player(&self, enemy: &WorldObject) -> (bool, bool) {
        let dx = (self.player_tx as f64 + 0.5) - (enemy.tx as f64 + 0.5);
        let dz = (self.player_tz as f64 + 0.5) - (enemy.tz as f64 + 0.5);
        let angle_to_player = atan2_256(dx, dz);
        let diff = angle_diff_s8(angle_to_player, enemy.yaw).abs();
        if diff > 16.0 {
            return (false, false);
        }

        let enemy_eye_y = enemy.base_altitude + EYE_HEIGHT_ABOVE_SURFACE;
        let player_base_y = self.player_standing_altitude();
        let player_top_y = player_base_y + 1.0;

        let mut ignore = HashSet::new();
        ignore.insert((enemy.tx, enemy.tz));
        ignore.insert((self.player_tx, self.player_tz));

        let mut sees_tile = false;
        if enemy_eye_y > player_base_y {
            sees_tile = self.ray_clear_between(
                enemy.tx as f64 + 0.5,
                enemy_eye_y,
                enemy.tz as f64 + 0.5,
                self.player_tx as f64 + 0.5,
                player_base_y + 0.05,
                self.player_tz as f64 + 0.5,
                Some(&ignore),
            );
        }
        if sees_tile {
            return (true, true);
        }

        let sees_robot = self.ray_clear_between(
            enemy.tx as f64 + 0.5,
            enemy_eye_y,
            enemy.tz as f64 + 0.5,
            self.player_tx as f64 + 0.5,
            player_top_y - 0.05,
            self.player_tz as f64 + 0.5,
            Some(&ignore),
        );
        (false, sees_robot)
    }

    fn spawn_meanie_near_player(&mut self) {
        if self.active_meanie_id.is_some() {
            return;
        }
        let mut best_id: Option<i32> = None;
        let mut best_dist = 999.0;
        for obj in &self.objects {
            if obj.obj_type == ObjectType::Tree {
                let d = ((obj.tx - self.player_tx) as f64).hypot((obj.tz - self.player_tz) as f64);
                if d >= 1.0 && d < best_dist && d <= 12.0 {
                    best_dist = d;
                    best_id = Some(obj.obj_id);
                }
            }
        }
        if let Some(tid) = best_id {
            for obj in &mut self.objects {
                if obj.obj_id == tid {
                    obj.meanie_source_tree_yaw = obj.yaw;
                    obj.obj_type = ObjectType::Meanie;
                    obj.rotate_timer = 3.0;
                    self.active_meanie_id = Some(tid);
                    self.sound_events.push("meanie".to_string());
                    self.set_status_snd("WARNING: MEANIE DETECTED!", None);
                    break;
                }
            }
        }
    }

    fn revert_active_meanie(&mut self) {
        let Some(mid) = self.active_meanie_id else {
            return;
        };
        for obj in &mut self.objects {
            if obj.obj_id == mid && obj.obj_type == ObjectType::Meanie {
                obj.obj_type = ObjectType::Tree;
                obj.yaw = obj.meanie_source_tree_yaw;
            }
        }
        self.active_meanie_id = None;
    }

    fn spawn_tree_from_drained_energy(&mut self) {
        let mut empty_flats = Vec::new();
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                if tx as i32 == self.player_tx && tz as i32 == self.player_tz {
                    continue;
                }
                let tile = &self.landscape.tiles[tz][tx];
                if tile.is_flat() && self.get_objects_on_tile(tx as i32, tz as i32).is_empty() {
                    empty_flats.push(tile.clone());
                }
            }
        }
        if !empty_flats.is_empty() {
            let idx = (self.lfsr.get_next_seed_number() as usize) % empty_flats.len();
            let choice = &empty_flats[idx];
            let mut tree = WorldObject::new(
                self.next_obj_id,
                ObjectType::Tree,
                choice.tx,
                choice.tz,
                choice.base_altitude as f64,
                0.0,
            );
            tree.dither_progress = 1.0;
            tree.dither_mode = DitherMode::Materialize;
            self.objects.push(tree);
            self.next_obj_id += 1;
        }
    }

    pub fn update(&mut self, dt: f64) {
        if self.level_won || self.game_over {
            return;
        }

        let ticks = dt * 12.5;
        if self.status_timer > 0.0 {
            self.status_timer = (self.status_timer - dt).max(0.0);
            if self.status_timer == 0.0 {
                self.status_message.clear();
            }
        }

        for obj in &mut self.objects {
            if obj.dither_progress > 0.0 {
                obj.dither_progress = (obj.dither_progress - dt * 2.5).max(0.0);
                if obj.dither_progress == 0.0 {
                    obj.dither_mode = DitherMode::None;
                }
            }
        }

        let mut max_exposure = 0;
        let obj_ids: Vec<i32> = self.objects.iter().map(|o| o.obj_id).collect();
        let mut trigger_meanie_spawn = false;
        let mut trigger_hyperspace = false;

        for oid in obj_ids {
            let Some(idx) = self.objects.iter().position(|o| o.obj_id == oid) else {
                continue;
            };
            let otype = self.objects[idx].obj_type;
            if otype == ObjectType::Sentinel || otype == ObjectType::Sentry {
                let (sees_tile, sees_robot) = self.check_enemy_gaze_on_player(&self.objects[idx]);
                self.objects[idx].seeing_player_tile = sees_tile;
                self.objects[idx].seeing_player_robot = sees_robot;

                if sees_tile {
                    max_exposure = max_exposure.max(2);
                    self.objects[idx].target_locked = true;
                    self.objects[idx].drain_timer += ticks;
                    if self.objects[idx].drain_timer >= 18.0 {
                        self.objects[idx].drain_timer -= 18.0;
                        if self.training_mode {
                            self.training_drain_accum =
                                ((self.training_drain_accum + TRAINING_DRAIN_RATE) * 10000.0).round() / 10000.0;
                            if self.training_drain_accum >= 1.0 - 1e-6 {
                                self.training_drain_accum =
                                    (((self.training_drain_accum - 1.0) * 10000.0).round() / 10000.0).max(0.0);
                                if self.player_energy > 0 {
                                    self.player_energy -= 1;
                                    self.spawn_tree_from_drained_energy();
                                    self.sound_events.push("drain".to_string());
                                    self.set_status_snd("TRAINING MODE: 1 ENERGY DRAINED (10x SLOWER)", Some("error"));
                                } else {
                                    self.game_over = true;
                                    self.game_over_reason = format!(
                                        "ABSORBED BY {} ON LANDSCAPE {}",
                                        otype.name(),
                                        self.landscape.landscape_str
                                    );
                                    self.sound_events.push("game_over".to_string());
                                    return;
                                }
                            } else {
                                let pct = (self.training_drain_accum * 100.0).round() as i32;
                                self.set_status_snd(&format!("TRAINING MODE: GAZE DRAIN {}% (10% RATE)", pct), None);
                            }
                        } else if self.player_energy > 0 {
                            self.player_energy -= 1;
                            self.spawn_tree_from_drained_energy();
                            self.sound_events.push("drain".to_string());
                            self.set_status_snd("ENERGY DRAINED BY ENEMY GAZE!", Some("error"));
                        } else {
                            self.game_over = true;
                            self.game_over_reason = format!(
                                "ABSORBED BY {} ON LANDSCAPE {}",
                                otype.name(),
                                self.landscape.landscape_str
                            );
                            self.sound_events.push("game_over".to_string());
                            return;
                        }
                    }
                } else {
                    self.objects[idx].target_locked = false;
                    self.objects[idx].drain_timer = 0.0;
                    if sees_robot {
                        max_exposure = max_exposure.max(1);
                        self.objects[idx].tactic_timer -= ticks;
                        if self.objects[idx].tactic_timer <= 0.0 {
                            self.objects[idx].tactic_timer = if self.training_mode { 35.0 } else { 20.0 };
                            trigger_meanie_spawn = true;
                        }
                    }

                    self.objects[idx].rotate_timer -= ticks;
                    if self.objects[idx].rotate_timer <= 0.0 {
                        self.objects[idx].rotate_timer = 15.0;
                        let step = self.objects[idx].yaw_step;
                        self.objects[idx].yaw = (self.objects[idx].yaw + step).rem_euclid(256.0);
                        self.sound_events.push("enemy_step".to_string());
                    }
                }
            } else if otype == ObjectType::Meanie {
                max_exposure = max_exposure.max(1);
                self.objects[idx].rotate_timer -= ticks;
                if self.objects[idx].rotate_timer <= 0.0 {
                    self.objects[idx].rotate_timer = if self.training_mode { 12.0 } else { 3.5 };
                    self.objects[idx].yaw = (self.objects[idx].yaw + 20.0).rem_euclid(256.0);
                    self.sound_events.push("meanie_step".to_string());
                    let dx = (self.player_tx as f64 + 0.5) - (self.objects[idx].tx as f64 + 0.5);
                    let dz = (self.player_tz as f64 + 0.5) - (self.objects[idx].tz as f64 + 0.5);
                    let diff = angle_diff_s8(atan2_256(dx, dz), self.objects[idx].yaw).abs();
                    if diff <= 18.0 && self.player_energy >= 3 {
                        trigger_hyperspace = true;
                    }
                }
            }
        }

        if trigger_meanie_spawn {
            self.spawn_meanie_near_player();
        }
        if trigger_hyperspace {
            self.action_hyperspace();
            return;
        }

        if max_exposure == 0 && self.active_meanie_id.is_some() {
            self.revert_active_meanie();
        }
        self.exposure_level = max_exposure;
    }

    pub fn set_status(&mut self, msg: &str, duration: f64) {
        self.status_message = msg.to_string();
        self.status_timer = duration;
    }

    fn set_status_snd(&mut self, msg: &str, sound: Option<&str>) {
        self.status_message = msg.to_string();
        self.status_timer = 2.4;
        if let Some(s) = sound {
            self.sound_events.push(s.to_string());
        }
    }
}

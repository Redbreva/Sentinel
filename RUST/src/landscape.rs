//! Procedural Landscape Generation & Secret Code Engine for The Sentinel (1986).
//!
//! Mirrors `PYTHON/sentinel/landscape.py` 1-to-1.

use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, OnceLock};

use crate::cpu6502_math::{atan2_256, format_landscape_number, SeedLFSR};

pub const GRID_CORNERS: usize = 32;
pub const GRID_TILES: usize = 31;
pub const BOULDER_ALTITUDE_STEP: i32 = 1;
pub const LANDSCAPE_0000_SECRET_CODE: &str = "06045387";

#[derive(Copy, Clone, Debug, Eq, PartialEq, Hash, Ord, PartialOrd)]
#[repr(usize)]
pub enum ObjectType {
    Tree = 0,
    Boulder = 1,
    Robot = 2,
    Meanie = 3,
    Sentry = 4,
    Sentinel = 5,
    Pedestal = 6,
}

impl ObjectType {
    pub const ALL: [ObjectType; 7] = [
        ObjectType::Tree,
        ObjectType::Boulder,
        ObjectType::Robot,
        ObjectType::Meanie,
        ObjectType::Sentry,
        ObjectType::Sentinel,
        ObjectType::Pedestal,
    ];

    pub fn from_index(idx: usize) -> Option<ObjectType> {
        match idx {
            0 => Some(ObjectType::Tree),
            1 => Some(ObjectType::Boulder),
            2 => Some(ObjectType::Robot),
            3 => Some(ObjectType::Meanie),
            4 => Some(ObjectType::Sentry),
            5 => Some(ObjectType::Sentinel),
            6 => Some(ObjectType::Pedestal),
            _ => None,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            ObjectType::Tree => "TREE",
            ObjectType::Boulder => "BOULDER",
            ObjectType::Robot => "ROBOT",
            ObjectType::Meanie => "MEANIE",
            ObjectType::Sentry => "SENTRY",
            ObjectType::Sentinel => "SENTINEL",
            ObjectType::Pedestal => "PEDESTAL",
        }
    }

    pub fn energy_value(self) -> i32 {
        match self {
            ObjectType::Tree => 1,
            ObjectType::Boulder => 2,
            ObjectType::Robot => 3,
            ObjectType::Meanie => 1,
            ObjectType::Sentry => 4,
            ObjectType::Sentinel => 4,
            ObjectType::Pedestal => 0,
        }
    }
}

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum DitherMode {
    None,
    Materialize,
    Absorb,
}

#[derive(Clone, Debug)]
pub struct WorldObject {
    pub obj_id: i32,
    pub obj_type: ObjectType,
    pub tx: i32,
    pub tz: i32,
    pub base_altitude: f64,
    pub yaw: f64,
    pub pitch: f64,
    pub yaw_step: f64,
    pub rotate_timer: f64,
    pub tactic_timer: f64,
    pub drain_timer: f64,
    pub dither_progress: f64,
    pub dither_mode: DitherMode,
    pub target_locked: bool,
    pub seeing_player_tile: bool,
    pub seeing_player_robot: bool,
    pub meanie_source_tree_yaw: f64,
}

impl WorldObject {
    pub fn new(obj_id: i32, obj_type: ObjectType, tx: i32, tz: i32, base_altitude: f64, yaw: f64) -> Self {
        Self {
            obj_id,
            obj_type,
            tx,
            tz,
            base_altitude,
            yaw,
            pitch: 0.0,
            yaw_step: 20.0,
            rotate_timer: 12.0,
            tactic_timer: 18.0,
            drain_timer: 0.0,
            dither_progress: 0.0,
            dither_mode: DitherMode::None,
            target_locked: false,
            seeing_player_tile: false,
            seeing_player_robot: false,
            meanie_source_tree_yaw: 0.0,
        }
    }

    #[inline]
    pub fn energy_value(&self) -> i32 {
        self.obj_type.energy_value()
    }

    #[inline]
    pub fn top_altitude(&self) -> f64 {
        match self.obj_type {
            ObjectType::Boulder => self.base_altitude + (BOULDER_ALTITUDE_STEP as f64),
            ObjectType::Pedestal => self.base_altitude + 0.5,
            _ => self.base_altitude + 1.0,
        }
    }
}

#[derive(Clone, Debug)]
pub struct TileInfo {
    pub tx: i32,
    pub tz: i32,
    pub c00: i32,
    pub c10: i32,
    pub c01: i32,
    pub c11: i32,
    pub base_altitude: i32,
    pub shape: u8,
    pub packed_byte: u8,
}

impl TileInfo {
    #[inline]
    pub fn is_flat(&self) -> bool {
        self.shape == 0
    }

    #[inline]
    pub fn height_at_local(&self, u: f64, v: f64) -> f64 {
        let uc = u.clamp(0.0, 1.0);
        let vc = v.clamp(0.0, 1.0);
        let h0 = (self.c00 as f64) * (1.0 - uc) + (self.c10 as f64) * uc;
        let h1 = (self.c01 as f64) * (1.0 - uc) + (self.c11 as f64) * uc;
        h0 * (1.0 - vc) + h1 * vc
    }
}

#[derive(Clone, Debug)]
pub struct LandscapeData {
    pub landscape_num: i32,
    pub landscape_str: String,
    pub secret_code: String,
    pub tile_data_multiplier: i32,
    pub enemy_count: i32,
    pub palette_index: usize,
    pub corners: [[i32; GRID_CORNERS]; GRID_CORNERS],
    pub tiles: Vec<Vec<TileInfo>>,
    pub initial_objects: Vec<WorldObject>,
    pub player_start_tile: (i32, i32),
    pub player_start_yaw: f64,
    pub sentinel_tile: (i32, i32),
}

pub fn compute_tile_shape(c00: i32, c10: i32, c01: i32, c11: i32) -> (i32, u8, u8) {
    let base = c00.min(c10).min(c01).min(c11);
    let b0 = if c00 > base { 1 } else { 0 };
    let b1 = if c10 > base { 2 } else { 0 };
    let b2 = if c01 > base { 4 } else { 0 };
    let b3 = if c11 > base { 8 } else { 0 };
    let shape = (b0 | b1 | b2 | b3) as u8;
    let packed = (((base & 0x0F) as u8) << 4) | (shape & 0x0F);
    (base, shape, packed)
}

fn smooth_tile_data_averaging(raw: &[[i32; GRID_CORNERS]; GRID_CORNERS]) -> [[i32; GRID_CORNERS]; GRID_CORNERS] {
    let mut row_smoothed = [[0i32; GRID_CORNERS]; GRID_CORNERS];
    for z in 0..GRID_CORNERS {
        let row = &raw[z];
        for x in 0..GRID_CORNERS {
            let s = row[(x.wrapping_sub(1)) & 31]
                + row[x]
                + row[(x + 1) & 31]
                + row[(x + 2) & 31];
            row_smoothed[z][x] = s >> 2;
        }
    }

    let mut col_smoothed = [[0i32; GRID_CORNERS]; GRID_CORNERS];
    for x in 0..GRID_CORNERS {
        for z in 0..GRID_CORNERS {
            let s = row_smoothed[(z.wrapping_sub(1)) & 31][x]
                + row_smoothed[z][x]
                + row_smoothed[(z + 1) & 31][x]
                + row_smoothed[(z + 2) & 31][x];
            col_smoothed[z][x] = s >> 2;
        }
    }
    col_smoothed
}

fn scale_tile_data(smoothed: &[[i32; GRID_CORNERS]; GRID_CORNERS], multiplier: i32) -> [[i32; GRID_CORNERS]; GRID_CORNERS] {
    let total: i32 = smoothed.iter().flat_map(|r| r.iter()).sum();
    let center = total.div_euclid((GRID_CORNERS * GRID_CORNERS) as i32);

    let mut scaled = [[1i32; GRID_CORNERS]; GRID_CORNERS];
    for z in 0..GRID_CORNERS {
        for x in 0..GRID_CORNERS {
            let delta = smoothed[z][x] - center;
            let alt = (6 + (delta * multiplier).div_euclid(72)).clamp(1, 11);
            scaled[z][x] = alt;
        }
    }
    scaled
}

fn smooth_tile_corners_despike(corners: &[[i32; GRID_CORNERS]; GRID_CORNERS]) -> [[i32; GRID_CORNERS]; GRID_CORNERS] {
    let mut out = *corners;
    for z in 0..GRID_CORNERS {
        for x in 0..GRID_CORNERS {
            let mut max_n = i32::MIN;
            let mut min_n = i32::MAX;
            if x > 0 {
                let v = out[z][x - 1];
                max_n = max_n.max(v);
                min_n = min_n.min(v);
            }
            if x < GRID_CORNERS - 1 {
                let v = out[z][x + 1];
                max_n = max_n.max(v);
                min_n = min_n.min(v);
            }
            if z > 0 {
                let v = out[z - 1][x];
                max_n = max_n.max(v);
                min_n = min_n.min(v);
            }
            if z < GRID_CORNERS - 1 {
                let v = out[z + 1][x];
                max_n = max_n.max(v);
                min_n = min_n.min(v);
            }
            let c = out[z][x];
            if c > max_n {
                out[z][x] = max_n;
            } else if c < min_n {
                out[z][x] = min_n;
            }
        }
    }
    out
}

fn enforce_unit_slope_constraint(corners: &[[i32; GRID_CORNERS]; GRID_CORNERS]) -> [[i32; GRID_CORNERS]; GRID_CORNERS] {
    let mut out = *corners;
    for _ in 0..12 {
        let mut changed = false;
        for z in 0..GRID_CORNERS {
            for x in 0..GRID_CORNERS {
                let mut c = out[z][x];
                let neighbors = [
                    (x as i32 + 1, z as i32),
                    (x as i32, z as i32 + 1),
                    (x as i32 + 1, z as i32 + 1),
                    (x as i32 - 1, z as i32 + 1),
                ];
                for (nx, nz) in neighbors {
                    if nx >= 0 && (nx as usize) < GRID_CORNERS && nz >= 0 && (nz as usize) < GRID_CORNERS {
                        let ux = nx as usize;
                        let uz = nz as usize;
                        let nc = out[uz][ux];
                        if c - nc > 1 {
                            out[uz][ux] = c - 1;
                            changed = true;
                        } else if nc - c > 1 {
                            out[z][x] = nc - 1;
                            c = out[z][x];
                            changed = true;
                        }
                    }
                }
            }
        }
        if !changed {
            break;
        }
    }
    out
}

fn get_flat_tile_count(grid: &[[i32; GRID_CORNERS]; GRID_CORNERS]) -> usize {
    let mut count = 0;
    for tz in 0..GRID_TILES {
        for tx in 0..GRID_TILES {
            let c00 = grid[tz][tx];
            if c00 == grid[tz][tx + 1] && c00 == grid[tz + 1][tx] && c00 == grid[tz + 1][tx + 1] {
                count += 1;
            }
        }
    }
    count
}

fn stamp_flat_plateaus(corners: &[[i32; GRID_CORNERS]; GRID_CORNERS], lfsr: &mut SeedLFSR) -> [[i32; GRID_CORNERS]; GRID_CORNERS] {
    let mut out = *corners;

    let mut best_peak_alt = -1;
    let mut peak_tx = 15usize;
    let mut peak_tz = 15usize;
    for tz in 3..(GRID_TILES - 3) {
        for tx in 3..(GRID_TILES - 3) {
            let alt = out[tz][tx];
            if alt > best_peak_alt {
                best_peak_alt = alt;
                peak_tx = tx;
                peak_tz = tz;
            }
        }
    }

    let target_peak_alt = (best_peak_alt + 1).clamp(8, 11);
    out[peak_tz][peak_tx] = target_peak_alt;
    out[peak_tz][peak_tx + 1] = target_peak_alt;
    out[peak_tz + 1][peak_tx] = target_peak_alt;
    out[peak_tz + 1][peak_tx + 1] = target_peak_alt;

    let mut flat_count = get_flat_tile_count(&out);
    let mut attempts = 0;
    while flat_count < 55 && attempts < 80 {
        attempts += 1;
        let tx = 1 + ((lfsr.get_next_seed_0_to_30() as usize) % (GRID_TILES - 2));
        let tz = 1 + ((lfsr.get_next_seed_0_to_30() as usize) % (GRID_TILES - 2));
        if (tx as i32 - peak_tx as i32).abs() <= 2 && (tz as i32 - peak_tz as i32).abs() <= 2 {
            continue;
        }
        let alt = out[tz][tx];
        out[tz][tx + 1] = alt;
        out[tz + 1][tx] = alt;
        out[tz + 1][tx + 1] = alt;
        flat_count = get_flat_tile_count(&out);
    }

    out = enforce_unit_slope_constraint(&out);
    let p_alt = out[peak_tz][peak_tx]
        .max(out[peak_tz][peak_tx + 1])
        .max(out[peak_tz + 1][peak_tx])
        .max(out[peak_tz + 1][peak_tx + 1]);
    out[peak_tz][peak_tx] = p_alt;
    out[peak_tz][peak_tx + 1] = p_alt;
    out[peak_tz + 1][peak_tx] = p_alt;
    out[peak_tz + 1][peak_tx + 1] = p_alt;
    enforce_unit_slope_constraint(&out)
}

pub fn compute_enemy_count(landscape_num: i32, lfsr: &mut SeedLFSR) -> i32 {
    let raw_seed = lfsr.get_next_seed_number() as i32;
    let max_for_decade = ((landscape_num / 10) + 1).min(8);
    if max_for_decade <= 1 {
        return 1;
    }
    let mut count = 1 + (raw_seed % max_for_decade);
    if landscape_num >= 10 && count == 1 {
        count = 2;
    }
    count.clamp(1, 8)
}

pub fn generate_landscape(landscape_num_raw: i32) -> LandscapeData {
    let landscape_num = landscape_num_raw.rem_euclid(10000);
    let landscape_str = format_landscape_number(landscape_num);

    // Step 1: Initialise 40-bit LFSR with BCD landscape number
    let mut lfsr = SeedLFSR::new(landscape_num);

    // Step 2: Discard first 81 seed numbers
    for _ in 0..81 {
        lfsr.get_next_seed_number();
    }

    // Step 3: Fetch tileDataMultiplier in [14..36]
    let tile_data_multiplier = lfsr.get_next_seed_0_to_22() + 14;

    // Step 4: Populate 32x32 raw corner grid
    let mut raw_corners = [[0i32; GRID_CORNERS]; GRID_CORNERS];
    for z in 0..GRID_CORNERS {
        for x in 0..GRID_CORNERS {
            raw_corners[z][x] = lfsr.get_next_seed_number() as i32;
        }
    }

    // Step 5 & 6: Two passes of 4-corner moving-average smoothing
    let pass1 = smooth_tile_data_averaging(&raw_corners);
    let pass2 = smooth_tile_data_averaging(&pass1);

    // Step 7: Scale by tileDataMultiplier and clamp into [1..11]
    let scaled = scale_tile_data(&pass2, tile_data_multiplier);

    // Step 8 & 9: Two passes of corner despiking + plateau/slope conditioning
    let despiked1 = smooth_tile_corners_despike(&scaled);
    let despiked2 = smooth_tile_corners_despike(&despiked1);
    let corners = stamp_flat_plateaus(&despiked2, &mut lfsr);

    // Step 10 & 11: Compute tile shapes (0..15) and packed bytes for all 31x31 tiles
    let mut tiles = Vec::with_capacity(GRID_TILES);
    let mut flat_tiles: Vec<TileInfo> = Vec::new();
    for tz in 0..GRID_TILES {
        let mut row_tiles = Vec::with_capacity(GRID_TILES);
        for tx in 0..GRID_TILES {
            let c00 = corners[tz][tx];
            let c10 = corners[tz][tx + 1];
            let c01 = corners[tz + 1][tx];
            let c11 = corners[tz + 1][tx + 1];
            let (base, shape, packed) = compute_tile_shape(c00, c10, c01, c11);
            let t_info = TileInfo {
                tx: tx as i32,
                tz: tz as i32,
                c00,
                c10,
                c01,
                c11,
                base_altitude: base,
                shape,
                packed_byte: packed,
            };
            if t_info.is_flat() {
                flat_tiles.push(t_info.clone());
            }
            row_tiles.push(t_info);
        }
        tiles.push(row_tiles);
    }

    // Sort flat tiles by (base_altitude DESC, distance from center DESC -> tie-break matching Python)
    let mut flat_tiles_sorted = flat_tiles.clone();
    flat_tiles_sorted.sort_by(|a, b| {
        let ka = (a.base_altitude, -(a.tx - 15).abs() - (a.tz - 15).abs());
        let kb = (b.base_altitude, -(b.tx - 15).abs() - (b.tz - 15).abs());
        kb.cmp(&ka)
    });

    let enemy_count = compute_enemy_count(landscape_num, &mut lfsr);
    let palette_index = ((enemy_count - 1) & 0x07) as usize;

    let mut occupied_tiles: HashSet<(i32, i32)> = HashSet::new();
    let mut objects: Vec<WorldObject> = Vec::new();
    let mut next_obj_id = 1i32;

    // 1. Spawn THE PEDESTAL and THE SENTINEL on the highest flat tile
    let sentinel_tile_info = flat_tiles_sorted[0].clone();
    let (stx, stz) = (sentinel_tile_info.tx, sentinel_tile_info.tz);
    let s_alt = sentinel_tile_info.base_altitude as f64;
    occupied_tiles.insert((stx, stz));

    let pedestal = WorldObject::new(next_obj_id, ObjectType::Pedestal, stx, stz, s_alt, 0.0);
    let pedestal_top = pedestal.top_altitude();
    next_obj_id += 1;
    objects.push(pedestal);

    let sentinel_yaw = (lfsr.get_next_seed_number() & 0xFF) as f64;
    let sentinel_dir = if (lfsr.get_next_seed_number() & 1) == 0 { 20.0 } else { -20.0 };
    let mut sentinel_obj = WorldObject::new(next_obj_id, ObjectType::Sentinel, stx, stz, pedestal_top, sentinel_yaw);
    sentinel_obj.yaw_step = sentinel_dir;
    sentinel_obj.rotate_timer = 12.0;
    sentinel_obj.tactic_timer = 16.0;
    next_obj_id += 1;

    // 2. Spawn SENTRIES
    let mut sentry_candidates: Vec<&TileInfo> = flat_tiles_sorted[1..]
        .iter()
        .filter(|t| !occupied_tiles.contains(&(t.tx, t.tz)) && t.base_altitude >= 3.max(sentinel_tile_info.base_altitude - 4))
        .collect();
    if (sentry_candidates.len() as i32) < enemy_count - 1 {
        sentry_candidates = flat_tiles_sorted[1..]
            .iter()
            .filter(|t| !occupied_tiles.contains(&(t.tx, t.tz)))
            .collect();
    }

    let mut placed_enemies = vec![(stx, stz)];
    for i in 1..enemy_count {
        let mut chosen: Option<&TileInfo> = None;
        for &cand in &sentry_candidates {
            if occupied_tiles.contains(&(cand.tx, cand.tz)) {
                continue;
            }
            let min_dist = placed_enemies
                .iter()
                .map(|(ex, ez)| (cand.tx - ex).abs() + (cand.tz - ez).abs())
                .min()
                .unwrap_or(99);
            if min_dist >= 5 {
                chosen = Some(cand);
                break;
            }
        }
        if chosen.is_none() {
            for &cand in &sentry_candidates {
                if !occupied_tiles.contains(&(cand.tx, cand.tz)) {
                    chosen = Some(cand);
                    break;
                }
            }
        }
        if let Some(ch) = chosen {
            occupied_tiles.insert((ch.tx, ch.tz));
            placed_enemies.push((ch.tx, ch.tz));
            let s_yaw = (lfsr.get_next_seed_number() & 0xFF) as f64;
            let s_step = if (lfsr.get_next_seed_number() & 1) == 0 { 20.0 } else { -20.0 };
            let mut s_obj = WorldObject::new(next_obj_id, ObjectType::Sentry, ch.tx, ch.tz, ch.base_altitude as f64, s_yaw);
            s_obj.yaw_step = s_step;
            s_obj.rotate_timer = 10.0 + (i as f64) * 2.0;
            s_obj.tactic_timer = 14.0 + (i as f64);
            objects.push(s_obj);
            next_obj_id += 1;
        }
    }

    // 3. Spawn PLAYER on a low-altitude flat tile well away from the Sentinel
    let mut low_candidates: Vec<&TileInfo> = flat_tiles_sorted
        .iter()
        .rev()
        .filter(|t| {
            !occupied_tiles.contains(&(t.tx, t.tz))
                && (t.tx - stx).abs() + (t.tz - stz).abs() >= 8
                && t.base_altitude <= 2.max(sentinel_tile_info.base_altitude - 3)
        })
        .collect();
    if low_candidates.is_empty() {
        low_candidates = flat_tiles_sorted
            .iter()
            .rev()
            .filter(|t| !occupied_tiles.contains(&(t.tx, t.tz)))
            .collect();
    }
    let player_tile_info = low_candidates.first().copied().unwrap_or(&flat_tiles_sorted[flat_tiles_sorted.len() - 1]);
    let (ptx, ptz) = (player_tile_info.tx, player_tile_info.tz);
    occupied_tiles.insert((ptx, ptz));

    let initial_player_yaw = atan2_256((stx - ptx) as f64, (stz - ptz) as f64);
    let angle_to_player = atan2_256((ptx - stx) as f64, (ptz - stz) as f64);
    sentinel_obj.yaw = (angle_to_player + 128.0).rem_euclid(256.0);
    objects.push(sentinel_obj);

    let player_robot = WorldObject::new(
        next_obj_id,
        ObjectType::Robot,
        ptx,
        ptz,
        player_tile_info.base_altitude as f64,
        initial_player_yaw,
    );
    next_obj_id += 1;
    objects.push(player_robot);

    // 4. Spawn TREES across remaining flat tiles
    let mut available_tree_tiles: Vec<TileInfo> = flat_tiles
        .into_iter()
        .filter(|t| !occupied_tiles.contains(&(t.tx, t.tz)))
        .collect();
    let target_tree_count = available_tree_tiles
        .len()
        .min(14 + ((lfsr.get_next_seed_number() as usize) % 10));
    for _ in 0..target_tree_count {
        if available_tree_tiles.is_empty() {
            break;
        }
        let idx = (lfsr.get_next_seed_number() as usize) % available_tree_tiles.len();
        let t_choice = available_tree_tiles.remove(idx);
        occupied_tiles.insert((t_choice.tx, t_choice.tz));
        let tree_yaw = ((lfsr.get_next_seed_number() & 0x03) * 64) as f64;
        objects.push(WorldObject::new(
            next_obj_id,
            ObjectType::Tree,
            t_choice.tx,
            t_choice.tz,
            t_choice.base_altitude as f64,
            tree_yaw,
        ));
        next_obj_id += 1;
    }

    // 5. Compute deterministic 8-digit BCD Secret Code
    let secret_code = if landscape_num == 0 {
        LANDSCAPE_0000_SECRET_CODE.to_string()
    } else {
        let b0 = lfsr.get_next_seed_as_bcd();
        let b1 = lfsr.get_next_seed_as_bcd();
        let b2 = lfsr.get_next_seed_as_bcd();
        let b3 = lfsr.get_next_seed_as_bcd();
        format!("{:02X}{:02X}{:02X}{:02X}", b0, b1, b2, b3)
    };

    LandscapeData {
        landscape_num,
        landscape_str,
        secret_code,
        tile_data_multiplier,
        enemy_count,
        palette_index,
        corners,
        tiles,
        initial_objects: objects,
        player_start_tile: (ptx, ptz),
        player_start_yaw: initial_player_yaw,
        sentinel_tile: (stx, stz),
    }
}

fn secret_code_cache() -> &'static Mutex<HashMap<i32, String>> {
    static CACHE: OnceLock<Mutex<HashMap<i32, String>>> = OnceLock::new();
    CACHE.get_or_init(|| {
        let mut m = HashMap::new();
        m.insert(0, LANDSCAPE_0000_SECRET_CODE.to_string());
        Mutex::new(m)
    })
}

pub fn get_landscape_secret_code(landscape_num: i32) -> String {
    let n = landscape_num.rem_euclid(10000);
    if let Ok(guard) = secret_code_cache().lock() {
        if let Some(code) = guard.get(&n) {
            return code.clone();
        }
    }
    let data = generate_landscape(n);
    if let Ok(mut guard) = secret_code_cache().lock() {
        guard.insert(n, data.secret_code.clone());
    }
    data.secret_code
}

pub fn verify_secret_code(landscape_num: i32, entered_code: &str) -> bool {
    let n = landscape_num.rem_euclid(10000);
    let clean = entered_code.trim();
    clean == get_landscape_secret_code(n)
}

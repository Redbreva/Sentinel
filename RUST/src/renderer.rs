//! Dual-Mode 3D Filled-Polygon Renderer for Acornsoft THE SENTINEL (1986).
//!
//! Mirrors `PYTHON/sentinel/renderer.py` 1-to-1:
//!   1. Authentic 1986 BBC Mode 5 (`256x248` software `PixelBuffer` scaled 4x to `1024x992` + CRT scanlines)
//!   2. Native Hi-Res Vector/Polygon Mode (`1024x992` `egui::Painter` with multi-panel 3D surface-normal shading)

use eframe::egui::{
    self, Align2, Color32, ColorImage, CornerRadius, FontFamily, FontId, Pos2, Rect, Stroke,
    StrokeKind, TextureHandle, TextureOptions, Vec2,
};
use eframe::epaint::PathShape;

use crate::cpu6502_math::{cos_angle, sin_angle};
use crate::font::bbc_glyph_8x8;
use crate::gameplay::SentinelGameplay;
use crate::landscape::{ObjectType, TileInfo, WorldObject, GRID_TILES};
use crate::objects3d::{get_bbc_blueprint, get_hires_blueprint, Rgb};

pub const LOGICAL_W: usize = 256;
pub const LOGICAL_H: usize = 248;
pub const VIEWPORT_W: f32 = 1024.0;
pub const VIEWPORT_H: f32 = 992.0;
pub const WINDOW_W: f32 = 1024.0;
pub const WINDOW_H: f32 = 1056.0;

pub type BbcPalette = (Rgb, Rgb, Rgb, Rgb);

pub const BBC_PALETTES: [BbcPalette; 8] = [
    ((0, 0, 56), (255, 255, 0), (0, 210, 220), (230, 55, 45)),
    ((8, 8, 16), (40, 245, 60), (240, 220, 30), (45, 110, 250)),
    ((0, 0, 64), (255, 255, 255), (225, 50, 215), (0, 215, 220)),
    ((10, 6, 12), (255, 245, 40), (30, 210, 65), (235, 50, 50)),
    ((0, 28, 42), (255, 65, 55), (235, 240, 255), (45, 115, 245)),
    ((18, 0, 48), (0, 245, 245), (245, 230, 40), (215, 45, 200)),
    ((6, 12, 10), (250, 65, 240), (0, 215, 215), (40, 215, 70)),
    ((28, 0, 8), (255, 255, 255), (250, 220, 35), (225, 40, 40)),
];

pub struct PixelBuffer {
    pub w: usize,
    pub h: usize,
    pub pixels: Vec<Rgb>,
}

impl PixelBuffer {
    pub fn new(w: usize, h: usize) -> Self {
        Self {
            w,
            h,
            pixels: vec![(0, 0, 0); w * h],
        }
    }

    pub fn fill(&mut self, col: Rgb) {
        self.pixels.fill(col);
    }

    #[inline]
    pub fn set_at(&mut self, x: i32, y: i32, col: Rgb) {
        if x >= 0 && x < self.w as i32 && y >= 0 && y < self.h as i32 {
            self.pixels[(y as usize) * self.w + (x as usize)] = col;
        }
    }

    pub fn fill_rect(&mut self, x: i32, y: i32, w: i32, h: i32, col: Rgb) {
        let x0 = x.max(0);
        let y0 = y.max(0);
        let x1 = (x + w).min(self.w as i32);
        let y1 = (y + h).min(self.h as i32);
        for py in y0..y1 {
            let row = (py as usize) * self.w;
            for px in x0..x1 {
                self.pixels[row + (px as usize)] = col;
            }
        }
    }

    pub fn draw_rect_outline(&mut self, x: i32, y: i32, w: i32, h: i32, col: Rgb) {
        if w <= 0 || h <= 0 {
            return;
        }
        self.draw_line(x, y, x + w - 1, y, col);
        self.draw_line(x, y + h - 1, x + w - 1, y + h - 1, col);
        self.draw_line(x, y, x, y + h - 1, col);
        self.draw_line(x + w - 1, y, x + w - 1, y + h - 1, col);
    }

    pub fn draw_line(&mut self, mut x0: i32, mut y0: i32, x1: i32, y1: i32, col: Rgb) {
        let dx = (x1 - x0).abs();
        let sx = if x0 < x1 { 1 } else { -1 };
        let dy = -(y1 - y0).abs();
        let sy = if y0 < y1 { 1 } else { -1 };
        let mut err = dx + dy;
        loop {
            self.set_at(x0, y0, col);
            if x0 == x1 && y0 == y1 {
                break;
            }
            let e2 = 2 * err;
            if e2 >= dy {
                err += dy;
                x0 += sx;
            }
            if e2 <= dx {
                err += dx;
                y0 += sy;
            }
        }
    }

    pub fn draw_polygon_filled(&mut self, pts: &[(i32, i32)], fill: Rgb, outline: Rgb) {
        if pts.len() < 3 {
            return;
        }
        let mut min_y = i32::MAX;
        let mut max_y = i32::MIN;
        for &(_, y) in pts {
            min_y = min_y.min(y);
            max_y = max_y.max(y);
        }
        min_y = min_y.max(0);
        max_y = max_y.min(self.h as i32 - 1);

        let n = pts.len();
        let mut nodes = Vec::with_capacity(n);
        for y in min_y..=max_y {
            nodes.clear();
            let yf = y as f32 + 0.5;
            let mut j = n - 1;
            for i in 0..n {
                let (xi, yi) = (pts[i].0 as f32, pts[i].1 as f32);
                let (xj, yj) = (pts[j].0 as f32, pts[j].1 as f32);
                if (yi < yf && yj >= yf) || (yj < yf && yi >= yf) {
                    let x = xi + (yf - yi) / (yj - yi) * (xj - xi);
                    nodes.push(x.round() as i32);
                }
                j = i;
            }
            nodes.sort_unstable();
            let mut idx = 0;
            while idx + 1 < nodes.len() {
                let x_start = nodes[idx].max(0);
                let x_end = nodes[idx + 1].min(self.w as i32 - 1);
                let row = (y as usize) * self.w;
                for x in x_start..=x_end {
                    self.pixels[row + (x as usize)] = fill;
                }
                idx += 2;
            }
        }
        self.draw_polygon_outline(pts, outline);
    }

    pub fn draw_polygon_outline(&mut self, pts: &[(i32, i32)], col: Rgb) {
        if pts.len() < 2 {
            return;
        }
        for i in 0..pts.len() {
            let p0 = pts[i];
            let p1 = pts[(i + 1) % pts.len()];
            self.draw_line(p0.0, p0.1, p1.0, p1.1, col);
        }
    }

    pub fn draw_circle_filled(&mut self, cx: i32, cy: i32, r: i32, col: Rgb) {
        for dy in -r..=r {
            for dx in -r..=r {
                if dx * dx + dy * dy <= r * r {
                    self.set_at(cx + dx, cy + dy, col);
                }
            }
        }
    }

    pub fn draw_text(&mut self, text: &str, mut x: i32, y: i32, col: Rgb, scale: i32, center_x: bool) {
        if text.is_empty() {
            return;
        }
        let pitch = 7 * scale;
        let char_count = text.chars().count() as i32;
        if center_x {
            x -= (char_count * pitch) / 2;
        }
        let mut cx = x;
        for ch in text.chars() {
            if ch != ' ' {
                let rows = bbc_glyph_8x8(ch);
                for (ry, &row_byte) in rows.iter().enumerate() {
                    if row_byte == 0 {
                        continue;
                    }
                    let shifted = row_byte << 1;
                    for rx in 0..8 {
                        if (shifted & (0x80 >> rx)) != 0 {
                            if scale == 1 {
                                self.set_at(cx + rx, y + ry as i32, col);
                            } else {
                                self.fill_rect(cx + rx * scale, y + (ry as i32) * scale, scale, scale, col);
                            }
                        }
                    }
                }
            }
            cx += pitch;
        }
    }
}

pub struct SentinelRenderer {
    pub hires_mode: bool,
    pub scanlines_enabled: bool,
    pub aim_sensitivity_pct: i32,
    pub training_mode: bool,
    pub fb: PixelBuffer,
    bbc_tex: Option<TextureHandle>,
    rng_state: u32,
}

impl SentinelRenderer {
    pub fn new() -> Self {
        Self {
            hires_mode: false,
            scanlines_enabled: true,
            aim_sensitivity_pct: 100,
            training_mode: false,
            fb: PixelBuffer::new(LOGICAL_W, LOGICAL_H),
            bbc_tex: None,
            rng_state: 1986,
        }
    }

    #[inline]
    fn next_rand(&mut self) -> f32 {
        let mut x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = x;
        (x as f32) / (u32::MAX as f32)
    }

    pub fn toggle_renderer_mode(&mut self) -> bool {
        self.hires_mode = !self.hires_mode;
        self.hires_mode
    }

    #[inline]
    pub fn get_palette(idx: usize) -> BbcPalette {
        BBC_PALETTES[idx % BBC_PALETTES.len()]
    }

    #[inline]
    fn c32(col: Rgb) -> Color32 {
        Color32::from_rgb(col.0, col.1, col.2)
    }

    #[inline]
    fn map_pt(rect: Rect, hx: f32, hy: f32) -> Pos2 {
        let s = rect.width() / VIEWPORT_W;
        Pos2::new(rect.left() + hx * s, rect.top() + hy * s)
    }

    fn draw_hires_text(
        painter: &egui::Painter,
        rect: Rect,
        text: &str,
        x: f32,
        y: f32,
        col: Rgb,
        size: f32,
        align: Align2,
    ) {
        if text.is_empty() {
            return;
        }
        let s = rect.width() / VIEWPORT_W;
        let font = FontId::new(size * s * 1.15, FontFamily::Monospace);
        painter.text(Self::map_pt(rect, x, y), align, text, font, Self::c32(col));
    }

    #[allow(clippy::too_many_arguments)]
    fn project_point(
        wx: f64,
        wy: f64,
        wz: f64,
        cam_x: f64,
        cam_y: f64,
        cam_z: f64,
        sin_yaw: f64,
        cos_yaw: f64,
        sin_pitch: f64,
        cos_pitch: f64,
        cw: f64,
        horizon_center_y: f64,
        fov_scale: f64,
    ) -> Option<(f32, f32, f64)> {
        let dx = wx - cam_x;
        let dy = wy - cam_y;
        let dz = wz - cam_z;

        let rx = dx * cos_yaw - dz * sin_yaw;
        let rz = dx * sin_yaw + dz * cos_yaw;

        let ry = dy * cos_pitch - rz * sin_pitch;
        let cz = dy * sin_pitch + rz * cos_pitch;

        if cz < 0.28 {
            return None;
        }

        let inv_z = fov_scale / cz;
        let sx = (cw * 0.5 + rx * inv_z) as f32;
        let sy = (horizon_center_y - ry * inv_z) as f32;
        Some((sx, sy, cz))
    }

    fn present_bbc_framebuffer(&mut self, ctx: &egui::Context, painter: &egui::Painter, game_rect: Rect) {
        let w = LOGICAL_W * 4;
        let h = LOGICAL_H * 4;
        let mut pixels = vec![Color32::BLACK; w * h];
        let scanlines = self.scanlines_enabled;

        for ly in 0..LOGICAL_H {
            for lx in 0..LOGICAL_W {
                let (r, g, b) = self.fb.pixels[ly * LOGICAL_W + lx];
                let c = Color32::from_rgb(r, g, b);
                let dim = if scanlines {
                    Color32::from_rgb((r as f32 * 0.77) as u8, (g as f32 * 0.77) as u8, (b as f32 * 0.77) as u8)
                } else {
                    c
                };
                for dy in 0..4 {
                    let py = ly * 4 + dy;
                    let row_col = if dy == 3 && scanlines { dim } else { c };
                    let row_off = py * w + lx * 4;
                    pixels[row_off] = row_col;
                    pixels[row_off + 1] = row_col;
                    pixels[row_off + 2] = row_col;
                    pixels[row_off + 3] = row_col;
                }
            }
        }

        let img = ColorImage {
            size: [w, h],
            source_size: egui::vec2(w as f32, h as f32),
            pixels,
        };
        let tex = match &mut self.bbc_tex {
            Some(t) => {
                t.set(img, TextureOptions::NEAREST);
                t.clone()
            }
            None => {
                let t = ctx.load_texture("bbc_sentinel_fb", img, TextureOptions::NEAREST);
                self.bbc_tex = Some(t.clone());
                t
            }
        };
        painter.image(
            tex.id(),
            game_rect,
            Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)),
            Color32::WHITE,
        );
    }

    fn draw_poly(&mut self, painter: &egui::Painter, game_rect: Rect, pts: &[(f32, f32)], fill: Rgb, outline: Rgb, stroke_w: f32) {
        if self.hires_mode {
            let s = game_rect.width() / VIEWPORT_W;
            let mapped: Vec<Pos2> = pts.iter().map(|&(x, y)| Self::map_pt(game_rect, x, y)).collect();
            painter.add(PathShape::convex_polygon(
                mapped,
                Self::c32(fill),
                Stroke::new((stroke_w * s).max(0.8), Self::c32(outline)),
            ));
        } else {
            let ipts: Vec<(i32, i32)> = pts.iter().map(|&(x, y)| (x as i32, y as i32)).collect();
            self.fb.draw_polygon_filled(&ipts, fill, outline);
        }
    }

    fn draw_poly_outline(&mut self, painter: &egui::Painter, game_rect: Rect, pts: &[(f32, f32)], col: Rgb, stroke_w: f32) {
        if self.hires_mode {
            let s = game_rect.width() / VIEWPORT_W;
            let mapped: Vec<Pos2> = pts.iter().map(|&(x, y)| Self::map_pt(game_rect, x, y)).collect();
            painter.add(PathShape::closed_line(
                mapped,
                Stroke::new((stroke_w * s).max(1.0), Self::c32(col)),
            ));
        } else {
            let ipts: Vec<(i32, i32)> = pts.iter().map(|&(x, y)| (x as i32, y as i32)).collect();
            self.fb.draw_polygon_outline(&ipts, col);
        }
    }

    // ------------------------------------------------------------------------
    // 1. Main Gameplay 3D Scene + HUD Rendering
    // ------------------------------------------------------------------------

    pub fn render_gameplay(
        &mut self,
        ctx: &egui::Context,
        painter: &egui::Painter,
        game_rect: Rect,
        sim: &SentinelGameplay,
        paused: bool,
    ) {
        self.render_3d_scene(painter, game_rect, sim);
        self.render_hud(painter, game_rect, sim, paused);
        if !self.hires_mode {
            self.present_bbc_framebuffer(ctx, painter, game_rect);
        }
    }

    fn render_3d_scene(&mut self, painter: &egui::Painter, game_rect: Rect, sim: &SentinelGameplay) {
        let hires = self.hires_mode;
        let (cw, ch) = if hires {
            (VIEWPORT_W as f64, VIEWPORT_H as f64)
        } else {
            (LOGICAL_W as f64, LOGICAL_H as f64)
        };
        let hud_h = if hires { 44.0 } else { 18.0 };
        let center_y = hud_h + (ch - hud_h) * 0.5;
        let fov_scale = cw * 0.92;

        let pal = Self::get_palette(sim.landscape.palette_index);
        let (sky_col, col1, col2, col3) = pal;
        if hires {
            painter.rect_filled(game_rect, CornerRadius::ZERO, Self::c32(sky_col));
        } else {
            self.fb.fill(sky_col);
        }

        let cam_x = sim.player_tx as f64 + 0.5;
        let cam_y = sim.player_eye_altitude();
        let cam_z = sim.player_tz as f64 + 0.5;

        let sin_yaw = sin_angle(sim.camera_yaw);
        let cos_yaw = cos_angle(sim.camera_yaw);
        let pitch_rad = sim.camera_pitch.to_radians();
        let sin_pitch = pitch_rad.sin();
        let cos_pitch = pitch_rad.cos();

        let mut render_queue: Vec<(f64, &TileInfo)> = Vec::new();
        let max_dist_sq = 24.0 * 24.0;
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                let dx = (tx as f64 + 0.5) - cam_x;
                let dz = (tz as f64 + 0.5) - cam_z;
                let fwd_z = dx * sin_yaw + dz * cos_yaw;
                if fwd_z < -1.0 {
                    continue;
                }
                let lat_x = (dx * cos_yaw - dz * sin_yaw).abs();
                if lat_x > fwd_z * 1.35 + 2.0 {
                    continue;
                }
                let dist_sq = dx * dx + dz * dz;
                if dist_sq > max_dist_sq {
                    continue;
                }
                render_queue.push((dist_sq, &sim.landscape.tiles[tz][tx]));
            }
        }
        render_queue.sort_by(|a, b| b.0.total_cmp(&a.0));

        let hit = sim.last_gaze_hit.as_ref();

        for (_, tile) in render_queue {
            let (tx, tz) = (tile.tx, tile.tz);
            let p00 = Self::project_point(
                tx as f64, tile.c00 as f64, tz as f64,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, center_y, fov_scale,
            );
            let p10 = Self::project_point(
                tx as f64 + 1.0, tile.c10 as f64, tz as f64,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, center_y, fov_scale,
            );
            let p11 = Self::project_point(
                tx as f64 + 1.0, tile.c11 as f64, tz as f64 + 1.0,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, center_y, fov_scale,
            );
            let p01 = Self::project_point(
                tx as f64, tile.c01 as f64, tz as f64 + 1.0,
                cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                cw, center_y, fov_scale,
            );

            if let (Some(a), Some(b), Some(c), Some(d)) = (p00, p10, p11, p01) {
                let pts = [(a.0, a.1), (b.0, b.1), (c.0, c.1), (d.0, d.1)];
                let fill_col = if tile.is_flat() {
                    let checker = (tx + tz) & 1;
                    if hires {
                        let alt_boost = (tile.base_altitude * 4).min(45) as u8;
                        let base_c = if checker == 0 { col3 } else { col2 };
                        (
                            base_c.0.saturating_add(alt_boost),
                            base_c.1.saturating_add(alt_boost),
                            base_c.2.saturating_add(alt_boost),
                        )
                    } else if checker == 0 {
                        col3
                    } else {
                        col2
                    }
                } else {
                    let slope_dx = (tile.c10 + tile.c11) - (tile.c00 + tile.c01);
                    let slope_dz = (tile.c01 + tile.c11) - (tile.c00 + tile.c10);
                    if hires {
                        let shade = (0.62 + 0.08 * (slope_dx as f64) - 0.06 * (slope_dz as f64)).clamp(0.42, 0.88);
                        (
                            (col2.0 as f64 * shade) as u8,
                            (col2.1 as f64 * shade) as u8,
                            (col2.2 as f64 * shade) as u8,
                        )
                    } else if slope_dx + slope_dz > 0 {
                        col1
                    } else {
                        col2
                    }
                };

                self.draw_poly(painter, game_rect, &pts, fill_col, sky_col, 1.0);

                if sim.sights_visible {
                    if let Some(h) = hit {
                        if h.hit_valid && h.tx == tx && h.tz == tz {
                            let hi_col = if h.surface_visible { col1 } else { (255, 80, 80) };
                            self.draw_poly_outline(painter, game_rect, &pts, hi_col, if hires { 2.0 } else { 1.0 });
                        }
                    }
                }
            }

            let mut tile_objs: Vec<&WorldObject> = sim
                .objects
                .iter()
                .filter(|o| o.obj_id != sim.player_robot_id && o.tx == tx && o.tz == tz)
                .collect();
            tile_objs.sort_by(|a, b| a.base_altitude.total_cmp(&b.base_altitude));
            for obj in tile_objs {
                self.draw_world_object(
                    painter, game_rect, obj, cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                    cw, center_y, fov_scale, pal,
                );
            }
        }

        if sim.sights_visible {
            self.draw_sights(painter, game_rect, sim, cw as f32, ch as f32, center_y as f32, pal);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn draw_world_object(
        &mut self,
        painter: &egui::Painter,
        rect: Rect,
        obj: &WorldObject,
        cam_x: f64,
        cam_y: f64,
        cam_z: f64,
        sin_yaw: f64,
        cos_yaw: f64,
        sin_pitch: f64,
        cos_pitch: f64,
        cw: f64,
        center_y: f64,
        fov_scale: f64,
        pal: BbcPalette,
    ) {
        let hires = self.hires_mode;
        let blueprint = if hires {
            get_hires_blueprint(obj.obj_type)
        } else {
            get_bbc_blueprint(obj.obj_type)
        };

        let cx_obj = obj.tx as f64 + 0.5;
        let cz_obj = obj.tz as f64 + 0.5;
        let w_verts = blueprint.world_vertices(cx_obj, obj.base_altitude, cz_obj, obj.yaw);
        let proj_verts: Vec<Option<(f32, f32, f64)>> = w_verts
            .iter()
            .map(|&(vx, vy, vz)| {
                Self::project_point(
                    vx, vy, vz, cam_x, cam_y, cam_z, sin_yaw, cos_yaw, sin_pitch, cos_pitch,
                    cw, center_y, fov_scale,
                )
            })
            .collect();

        let (sky_col, col1, col2, col3) = pal;
        let mut poly_list: Vec<(f64, Vec<(f32, f32)>, Rgb, Rgb)> = Vec::new();

        for poly in &blueprint.polygons {
            let mut pts_2d = Vec::with_capacity(poly.vertex_indices.len());
            let mut depth_sum = 0.0;
            let mut valid = true;
            for &v_idx in &poly.vertex_indices {
                match proj_verts[v_idx] {
                    Some((sx, sy, cz)) => {
                        pts_2d.push((sx, sy));
                        depth_sum += cz;
                    }
                    None => {
                        valid = false;
                        break;
                    }
                }
            }
            if !valid || pts_2d.len() < 3 {
                continue;
            }
            let avg_depth = depth_sum / (pts_2d.len() as f64);

            let (fill_col, edge_col) = if hires {
                if let Some(base_rgb_orig) = poly.hires_rgb {
                    let v0 = w_verts[poly.vertex_indices[0]];
                    let v1 = w_verts[poly.vertex_indices[1]];
                    let v2 = w_verts[poly.vertex_indices[2]];
                    let e1 = (v1.0 - v0.0, v1.1 - v0.1, v1.2 - v0.2);
                    let e2 = (v2.0 - v0.0, v2.1 - v0.1, v2.2 - v0.2);
                    let mut nx = e1.1 * e2.2 - e1.2 * e2.1;
                    let mut ny = e1.2 * e2.0 - e1.0 * e2.2;
                    let mut nz = e1.0 * e2.1 - e1.1 * e2.0;
                    let n_len = (nx * nx + ny * ny + nz * nz).sqrt();
                    if n_len > 1e-6 {
                        nx /= n_len;
                        ny /= n_len;
                        nz /= n_len;
                        let mx = (v0.0 + v1.0 + v2.0) / 3.0 - cx_obj;
                        let my = (v0.1 + v1.1 + v2.1) / 3.0 - obj.base_altitude;
                        let mz = (v0.2 + v1.2 + v2.2) / 3.0 - cz_obj;
                        if mx * nx + my * ny + mz * nz < 0.0 {
                            nx = -nx;
                            ny = -ny;
                            nz = -nz;
                        }
                    } else {
                        nx = 0.0;
                        ny = 1.0;
                        nz = 0.0;
                    }

                    let sun_dot = nx * 0.56 + ny * 0.66 - nz * 0.50;
                    let shade = (0.76 + 0.36 * sun_dot + 0.08 * ny).clamp(0.46, 1.24);
                    let base_rgb = if poly.is_front_face && obj.target_locked {
                        (255, 240, 90)
                    } else {
                        base_rgb_orig
                    };
                    let r = ((base_rgb.0 as f64) * shade).clamp(0.0, 255.0) as u8;
                    let g = ((base_rgb.1 as f64) * shade).clamp(0.0, 255.0) as u8;
                    let b = ((base_rgb.2 as f64) * shade).clamp(0.0, 255.0) as u8;
                    ((r, g, b), ((r as f32 * 0.80) as u8, (g as f32 * 0.80) as u8, (b as f32 * 0.80) as u8))
                } else {
                    (col3, sky_col)
                }
            } else {
                let mut fc = match poly.colour_role {
                    1 => col1,
                    2 => col2,
                    _ => col3,
                };
                if poly.is_front_face && obj.target_locked {
                    fc = col1;
                }
                (fc, sky_col)
            };

            poly_list.push((avg_depth, pts_2d, fill_col, edge_col));
        }

        poly_list.sort_by(|a, b| b.0.total_cmp(&a.0));

        for (_, pts_2d, fill_col, edge_col) in poly_list {
            if obj.dither_progress > 0.0 && self.next_rand() < (obj.dither_progress as f32) * 0.55 {
                continue;
            }
            self.draw_poly(painter, rect, &pts_2d, fill_col, edge_col, 1.0);
        }
    }

    fn draw_sights(&mut self, painter: &egui::Painter, rect: Rect, sim: &SentinelGameplay, cw: f32, ch: f32, center_y: f32, pal: BbcPalette) {
        let sx = cw * 0.5 + (sim.sights_x as f32) * (cw * 0.36);
        let sy = center_y - (sim.sights_y as f32) * (ch * 0.34);
        let col = pal.1;
        if self.hires_mode {
            let s = rect.width() / VIEWPORT_W;
            let arm = 16.0;
            let gap = 5.0;
            let st = Stroke::new((2.0 * s).max(1.0), Self::c32(col));
            painter.line_segment([Self::map_pt(rect, sx - arm, sy), Self::map_pt(rect, sx - gap, sy)], st);
            painter.line_segment([Self::map_pt(rect, sx + gap, sy), Self::map_pt(rect, sx + arm, sy)], st);
            painter.line_segment([Self::map_pt(rect, sx, sy - arm), Self::map_pt(rect, sx, sy - gap)], st);
            painter.line_segment([Self::map_pt(rect, sx, sy + gap), Self::map_pt(rect, sx, sy + arm)], st);
        } else {
            let (ix, iy) = (sx as i32, sy as i32);
            self.fb.draw_line(ix - 5, iy, ix - 2, iy, col);
            self.fb.draw_line(ix + 2, iy, ix + 5, iy, col);
            self.fb.draw_line(ix, iy - 5, ix, iy - 2, col);
            self.fb.draw_line(ix, iy + 2, ix, iy + 5, col);
        }
    }

    fn render_hud(&mut self, painter: &egui::Painter, rect: Rect, sim: &SentinelGameplay, paused: bool) {
        let hires = self.hires_mode;
        let pal = Self::get_palette(sim.landscape.palette_index);
        let (_, col1, col2, col3) = pal;
        let cw = if hires { VIEWPORT_W } else { LOGICAL_W as f32 };
        let ch = if hires { VIEWPORT_H } else { LOGICAL_H as f32 };
        let hud_h = if hires { 44.0 } else { 16.0 };

        if hires {
            let s = rect.width() / VIEWPORT_W;
            let hud_r = Rect::from_min_size(rect.min, Vec2::new(rect.width(), hud_h * s));
            painter.rect_filled(hud_r, CornerRadius::ZERO, Color32::BLACK);
            painter.line_segment(
                [Self::map_pt(rect, 0.0, hud_h), Self::map_pt(rect, cw, hud_h)],
                Stroke::new((2.0 * s).max(1.0), Self::c32(col1)),
            );
        } else {
            self.fb.fill_rect(0, 0, LOGICAL_W as i32, hud_h as i32, (0, 0, 0));
            self.fb.draw_line(0, hud_h as i32, LOGICAL_W as i32, hud_h as i32, col1);
        }

        // 1. Energy Icons
        let (golden, robots, boulders, trees) = sim.get_energy_icons();
        let mut ix = if hires { 10.0 } else { 3.0 };
        let iy = if hires { 8.0 } else { 2.0 };
        let step_x = if hires { 24.0 } else { 9.0 };
        for _ in 0..golden {
            self.draw_energy_icon(painter, rect, "golden_robot", ix, iy, pal);
            ix += step_x;
        }
        for _ in 0..robots {
            self.draw_energy_icon(painter, rect, "robot", ix, iy, pal);
            ix += step_x;
        }
        for _ in 0..boulders {
            self.draw_energy_icon(painter, rect, "boulder", ix, iy, pal);
            ix += step_x;
        }
        for _ in 0..trees {
            self.draw_energy_icon(painter, rect, "tree", ix, iy, pal);
            ix += step_x;
        }

        // 2. Exposure Scanner Box
        let scan_w = if hires { 64.0 } else { 22.0 };
        let scan_h = if hires { 28.0 } else { 11.0 };
        let scan_x = cw - scan_w - if hires { 10.0 } else { 3.0 };
        let scan_y = if hires { 8.0 } else { 2.0 };
        let border_col = if sim.exposure_level < 2 {
            col1
        } else if hires {
            (255, 65, 55)
        } else {
            col3
        };

        if hires {
            let s = rect.width() / VIEWPORT_W;
            let sr = Rect::from_min_size(Self::map_pt(rect, scan_x, scan_y), Vec2::new(scan_w * s, scan_h * s));
            painter.rect_filled(sr, CornerRadius::ZERO, Color32::from_rgb(10, 10, 16));
            painter.rect_stroke(sr, CornerRadius::ZERO, Stroke::new((2.0 * s).max(1.0), Self::c32(border_col)), StrokeKind::Inside);

            if sim.exposure_level > 0 {
                let density = if sim.exposure_level == 1 { 0.38 } else { 0.65 };
                let start_y = if sim.exposure_level == 1 { scan_y + scan_h * 0.5 } else { scan_y + 2.0 };
                let mut py = start_y;
                while py < scan_y + scan_h - 2.0 {
                    let mut px = scan_x + 2.0;
                    while px < scan_x + scan_w - 2.0 {
                        if self.next_rand() < density {
                            let c = if self.next_rand() < 0.6 { col1 } else { col3 };
                            let dr = Rect::from_min_size(Self::map_pt(rect, px, py), Vec2::new(2.0 * s, 2.0 * s));
                            painter.rect_filled(dr, CornerRadius::ZERO, Self::c32(c));
                        }
                        px += 2.0;
                    }
                    py += 2.0;
                }
            }

            let (exp_lbl, exp_col) = match sim.exposure_level {
                0 => ("SAFE", (140, 210, 155)),
                1 => ("EXPOSED", (255, 215, 70)),
                _ => ("DRAIN!", (255, 85, 75)),
            };
            Self::draw_hires_text(painter, rect, exp_lbl, scan_x - 8.0, 15.0, exp_col, 12.0, Align2::RIGHT_TOP);
        } else {
            self.fb.fill_rect(scan_x as i32, scan_y as i32, scan_w as i32, scan_h as i32, (10, 10, 16));
            self.fb.draw_rect_outline(scan_x as i32, scan_y as i32, scan_w as i32, scan_h as i32, border_col);
            if sim.exposure_level > 0 {
                let density = if sim.exposure_level == 1 { 0.38 } else { 0.65 };
                let start_y = if sim.exposure_level == 1 {
                    (scan_y + scan_h * 0.5) as i32
                } else {
                    scan_y as i32 + 1
                };
                for py in start_y..((scan_y + scan_h) as i32 - 1) {
                    for px in (scan_x as i32 + 1)..((scan_x + scan_w) as i32 - 1) {
                        if self.next_rand() < density {
                            let c = if self.next_rand() < 0.6 { col1 } else { col3 };
                            self.fb.set_at(px, py, c);
                        }
                    }
                }
            }
        }

        // 3. Center HUD Telemetry
        if hires {
            let train_tag = if sim.training_mode { "   [TRAINING MODE]" } else { "" };
            let txt = format!(
                "LANDSCAPE {}   ENERGY {:02}   ALT {}   AIM {}%{}",
                sim.landscape.landscape_str,
                sim.player_energy,
                sim.player_standing_altitude() as i32,
                self.aim_sensitivity_pct,
                train_tag
            );
            Self::draw_hires_text(painter, rect, &txt, cw * 0.5, 13.0, col1, 15.0, Align2::CENTER_TOP);
        } else {
            let info_str = if sim.training_mode {
                format!("L:{} E:{:02} A:{} TRAIN", sim.landscape.landscape_str, sim.player_energy, sim.player_standing_altitude() as i32)
            } else {
                format!("L:{} E:{:02} A:{}", sim.landscape.landscape_str, sim.player_energy, sim.player_standing_altitude() as i32)
            };
            self.fb.draw_text(&info_str, LOGICAL_W as i32 / 2, 4, col1, 1, true);
        }

        // 4. Status Banner
        let mut banner_msg = sim.status_message.clone();
        if sim.training_mode {
            if banner_msg.is_empty() {
                banner_msg = if hires {
                    "TRAINING MODE — +5 LIVES & 10% DRAIN (HIGH SCORES DO NOT COUNT)".to_string()
                } else {
                    "TRAINING MODE (10% DRAIN / NO SAVE)".to_string()
                };
            } else if !banner_msg.to_uppercase().contains("TRAINING MODE") {
                banner_msg = format!("TRAINING MODE: {}", banner_msg);
            }
        }

        if !banner_msg.is_empty() {
            if hires {
                let s = rect.width() / VIEWPORT_W;
                let br = Rect::from_min_size(Self::map_pt(rect, cw * 0.5 - 350.0, ch - 38.0), Vec2::new(700.0 * s, 28.0 * s));
                painter.rect_filled(br, CornerRadius::same(4), Color32::BLACK);
                painter.rect_stroke(br, CornerRadius::same(4), Stroke::new(1.0 * s, Self::c32(col1)), StrokeKind::Inside);
                let clipped: String = banner_msg.chars().take(64).collect();
                Self::draw_hires_text(painter, rect, &clipped, cw * 0.5, ch - 33.0, col1, 14.0, Align2::CENTER_TOP);
            } else {
                self.fb.fill_rect(0, LOGICAL_H as i32 - 12, LOGICAL_W as i32, 12, (0, 0, 0));
                let clipped: String = banner_msg.chars().take(35).collect();
                self.fb.draw_text(&clipped, LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 10, col1, 1, true);
            }
        }

        if paused {
            self.draw_pause_overlay(painter, rect, pal);
        }
    }

    fn draw_energy_icon(&mut self, painter: &egui::Painter, rect: Rect, kind: &str, x: f32, y: f32, pal: BbcPalette) {
        let hires = self.hires_mode;
        let (_, col1, col2, col3) = pal;
        let s = if hires { 3.0 } else { 1.0 };
        match kind {
            "golden_robot" => {
                let body = if hires { (250, 208, 68) } else { col1 };
                let visor = if hires { (255, 80, 60) } else { col3 };
                let pts = [
                    (x + 3.0 * s, y),
                    (x + 6.0 * s, y + 3.0 * s),
                    (x + 4.0 * s, y + 10.0 * s),
                    (x + 2.0 * s, y + 10.0 * s),
                    (x, y + 3.0 * s),
                ];
                self.draw_poly(painter, rect, &pts, body, body, 0.5);
                if hires {
                    let sc = rect.width() / VIEWPORT_W;
                    let vr = Rect::from_min_size(Self::map_pt(rect, x + 2.0 * s, y + 2.0 * s), Vec2::new(2.0 * s * sc, 2.0 * s * sc));
                    painter.rect_filled(vr, CornerRadius::ZERO, Self::c32(visor));
                } else {
                    self.fb.fill_rect(x as i32 + 2, y as i32 + 2, 2, 2, visor);
                }
            }
            "robot" => {
                let body = if hires { (192, 206, 224) } else { col3 };
                let visor = if hires { (40, 225, 255) } else { col1 };
                let pts = [
                    (x + 3.0 * s, y + 1.0 * s),
                    (x + 6.0 * s, y + 4.0 * s),
                    (x + 4.0 * s, y + 10.0 * s),
                    (x + 2.0 * s, y + 10.0 * s),
                    (x, y + 4.0 * s),
                ];
                self.draw_poly(painter, rect, &pts, body, body, 0.5);
                if hires {
                    let sc = rect.width() / VIEWPORT_W;
                    let vr = Rect::from_min_size(Self::map_pt(rect, x + 2.0 * s, y + 3.0 * s), Vec2::new(2.0 * s * sc, 2.0 * s * sc));
                    painter.rect_filled(vr, CornerRadius::ZERO, Self::c32(visor));
                }
            }
            "boulder" => {
                let rock = if hires { (166, 128, 90) } else { col2 };
                let top = if hires { (208, 172, 130) } else { col1 };
                if hires {
                    let sc = rect.width() / VIEWPORT_W;
                    let rr = Rect::from_min_size(Self::map_pt(rect, x, y + 4.0 * s), Vec2::new(6.0 * s * sc, 6.0 * s * sc));
                    painter.rect_filled(rr, CornerRadius::ZERO, Self::c32(rock));
                    painter.line_segment(
                        [Self::map_pt(rect, x, y + 4.0 * s), Self::map_pt(rect, x + 6.0 * s, y + 4.0 * s)],
                        Stroke::new(s * sc, Self::c32(top)),
                    );
                } else {
                    self.fb.fill_rect(x as i32, y as i32 + 4, 6, 6, rock);
                    self.fb.draw_line(x as i32, y as i32 + 4, x as i32 + 6, y as i32 + 4, top);
                }
            }
            "tree" => {
                let leaf = if hires { (56, 178, 68) } else { col2 };
                let trunk = if hires { (124, 78, 40) } else { col3 };
                let pts = [(x + 3.0 * s, y + 1.0 * s), (x + 6.0 * s, y + 7.0 * s), (x, y + 7.0 * s)];
                self.draw_poly(painter, rect, &pts, leaf, leaf, 0.5);
                if hires {
                    let sc = rect.width() / VIEWPORT_W;
                    let tr = Rect::from_min_size(Self::map_pt(rect, x + 2.0 * s, y + 7.0 * s), Vec2::new(2.0 * s * sc, 3.0 * s * sc));
                    painter.rect_filled(tr, CornerRadius::ZERO, Self::c32(trunk));
                } else {
                    self.fb.fill_rect(x as i32 + 2, y as i32 + 7, 2, 3, trunk);
                }
            }
            _ => {}
        }
    }

    fn draw_pause_overlay(&mut self, painter: &egui::Painter, rect: Rect, pal: BbcPalette) {
        let hires = self.hires_mode;
        let (_, col1, _, col3) = pal;
        if hires {
            let s = rect.width() / VIEWPORT_W;
            let pr = Rect::from_min_size(Self::map_pt(rect, (VIEWPORT_W - 340.0) * 0.5, (VIEWPORT_H - 90.0) * 0.5), Vec2::new(340.0 * s, 90.0 * s));
            painter.rect_filled(pr, CornerRadius::ZERO, Color32::BLACK);
            painter.rect_stroke(pr, CornerRadius::ZERO, Stroke::new(2.0 * s, Self::c32(col1)), StrokeKind::Inside);
            Self::draw_hires_text(painter, rect, "GAME PAUSED", VIEWPORT_W * 0.5, (VIEWPORT_H - 90.0) * 0.5 + 20.0, col1, 20.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, "PRESS P OR SPACE TO RESUME", VIEWPORT_W * 0.5, (VIEWPORT_H - 90.0) * 0.5 + 52.0, col3, 14.0, Align2::CENTER_TOP);
        } else {
            let x = (LOGICAL_W as i32 - 136) / 2;
            let y = (LOGICAL_H as i32 - 36) / 2;
            self.fb.fill_rect(x, y, 136, 36, (0, 0, 0));
            self.fb.draw_rect_outline(x, y, 136, 36, col1);
            self.fb.draw_text("GAME PAUSED", LOGICAL_W as i32 / 2, y + 8, col1, 1, true);
            self.fb.draw_text("PRESS P TO RESUME", LOGICAL_W as i32 / 2, y + 22, col3, 1, true);
        }
    }

    // ------------------------------------------------------------------------
    // 2. Title Screen, Preview, Secret Code, Outcome & Experiment Lab
    // ------------------------------------------------------------------------

    #[allow(clippy::too_many_arguments)]
    pub fn render_title_screen(
        &mut self,
        ctx: &egui::Context,
        painter: &egui::Painter,
        rect: Rect,
        selected_landscape: i32,
        secret_code: &str,
        turntable_yaw: f64,
        high_landscape: i32,
        conquered_count: i32,
        controller_name: &str,
    ) {
        let hires = self.hires_mode;
        let pal = Self::get_palette(0);
        let (_, col1, col2, col3) = pal;
        let (cw, ch) = if hires {
            (VIEWPORT_W as f64, VIEWPORT_H as f64)
        } else {
            (LOGICAL_W as f64, LOGICAL_H as f64)
        };

        if hires {
            painter.rect_filled(rect, CornerRadius::ZERO, Color32::BLACK);
        } else {
            self.fb.fill((0, 0, 0));
        }

        let ped = WorldObject::new(1, ObjectType::Pedestal, 0, 0, 0.0, turntable_yaw);
        let sent = WorldObject::new(2, ObjectType::Sentinel, 0, 0, 0.50, turntable_yaw);
        let center_y = ch * 0.40;
        let fov = cw * 0.64;
        self.draw_world_object(painter, rect, &ped, 0.5, 1.00, -4.15, 0.0, 1.0, -0.05, 0.9987, cw, center_y, fov, pal);
        self.draw_world_object(painter, rect, &sent, 0.5, 1.00, -4.15, 0.0, 1.0, -0.05, 0.9987, cw, center_y, fov, pal);

        let land_str = format!("{:04}", selected_landscape);
        if hires {
            Self::draw_hires_text(painter, rect, "ACORNSOFT / FIREBIRD (1986)", VIEWPORT_W * 0.5, 22.0, col2, 16.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, "T H E   S E N T I N E L", VIEWPORT_W * 0.5, 50.0, col1, 36.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, "BY GEOFF CRAMMOND — BBC MICRO MODEL B EDITION", VIEWPORT_W * 0.5, 98.0, col3, 15.0, Align2::CENTER_TOP);

            let mode_tag = if self.training_mode { "   |   TRAINING MODE ON (F11)" } else { "" };
            Self::draw_hires_text(
                painter,
                rect,
                &format!("CURRENT LANDSCAPE: {}   SECRET CODE: {}{}", land_str, secret_code, mode_tag),
                VIEWPORT_W * 0.5,
                VIEWPORT_H - 210.0,
                col1,
                18.0,
                Align2::CENTER_TOP,
            );
            Self::draw_hires_text(
                painter,
                rect,
                &format!(
                    "HIGHEST LANDSCAPE: {:04}   CONQUERED: {}   AIM SENSITIVITY: {}% (-/+)",
                    high_landscape, conquered_count, self.aim_sensitivity_pct
                ),
                VIEWPORT_W * 0.5,
                VIEWPORT_H - 176.0,
                col2,
                15.0,
                Align2::CENTER_TOP,
            );
            let lines = [
                "SPACE / RETURN : LAUNCH LANDSCAPE      F2 / C : ENTER LANDSCAPE & SECRET CODE".to_string(),
                "S/D/L/, : PAN & AIM   -/+ : AIM SENS   SHIFT : FINE AIM   A : ABSORB   T/B/R : CREATE".to_string(),
                format!("Q : TRANSFER   H : HYPERSPACE   U : U-TURN   F3 : EXP LAB   PAD: {}", controller_name),
            ];
            for (i, line) in lines.iter().enumerate() {
                Self::draw_hires_text(
                    painter,
                    rect,
                    line,
                    VIEWPORT_W * 0.5,
                    VIEWPORT_H - 126.0 + (i as f32) * 28.0,
                    (235, 235, 235),
                    14.0,
                    Align2::CENTER_TOP,
                );
            }
        } else {
            self.fb.draw_text("ACORNSOFT / FIREBIRD 1986", LOGICAL_W as i32 / 2, 6, col2, 1, true);
            self.fb.draw_text("THE SENTINEL", LOGICAL_W as i32 / 2, 18, col1, 2, true);
            self.fb.draw_text("BY GEOFF CRAMMOND", LOGICAL_W as i32 / 2, 38, col3, 1, true);

            let line_top = if self.training_mode {
                format!("TRAINING MODE  L:{}  {}", land_str, secret_code)
            } else {
                format!("LANDSCAPE {}  CODE {}", land_str, secret_code)
            };
            self.fb.draw_text(&line_top, LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 72, col1, 1, true);
            let pad_short: String = controller_name.chars().take(7).collect();
            self.fb.draw_text(
                &format!("BEST:{:04} AIM:{}% PAD:{}", high_landscape, self.aim_sensitivity_pct, pad_short),
                LOGICAL_W as i32 / 2,
                LOGICAL_H as i32 - 58,
                col2,
                1,
                true,
            );
            self.fb.draw_text("SPACE:START  F2/C:CODE  -/+:SENS", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 40, col3, 1, true);
            self.fb.draw_text("S/D/L/,:PAN  A:ABSORB  T/B/R:MAKE", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 27, col1, 1, true);
            self.fb.draw_text("Q:TRANSFER  H:HYPERSPACE  U:TURN", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 14, col2, 1, true);
            self.present_bbc_framebuffer(ctx, painter, rect);
        }
    }

    pub fn render_preview_screen(&mut self, ctx: &egui::Context, painter: &egui::Painter, rect: Rect, sim: &SentinelGameplay) {
        let hires = self.hires_mode;
        let pal = Self::get_palette(sim.landscape.palette_index);
        let (_, col1, col2, col3) = pal;
        let (cw, ch) = if hires { (VIEWPORT_W, VIEWPORT_H) } else { (LOGICAL_W as f32, LOGICAL_H as f32) };

        if hires {
            painter.rect_filled(rect, CornerRadius::ZERO, Color32::BLACK);
        } else {
            self.fb.fill((0, 0, 0));
        }

        let scale_x = cw * 0.0138;
        let scale_z = ch * 0.0072;
        let alt_scale = ch * 0.020;
        let origin_x = cw * 0.5;
        let origin_y = ch * 0.25;

        let iso_pt = |gx: i32, gz: i32, alt: f32| -> (f32, f32) {
            (
                origin_x + ((gx - gz) as f32) * scale_x,
                origin_y + ((gx + gz) as f32) * scale_z - (alt - 1.0) * alt_scale,
            )
        };

        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                let tile = &sim.landscape.tiles[tz][tx];
                let pts = [
                    iso_pt(tx as i32, tz as i32, tile.c00 as f32),
                    iso_pt(tx as i32 + 1, tz as i32, tile.c10 as f32),
                    iso_pt(tx as i32 + 1, tz as i32 + 1, tile.c11 as f32),
                    iso_pt(tx as i32, tz as i32 + 1, tile.c01 as f32),
                ];
                let fill_col = if tile.is_flat() {
                    if ((tx + tz) & 1) == 0 { col3 } else { col2 }
                } else if tile.c10 + tile.c11 > tile.c00 + tile.c01 {
                    col1
                } else {
                    col2
                };
                self.draw_poly(painter, rect, &pts, fill_col, (0, 0, 0), 1.0);
            }
        }

        let (stx, stz) = sim.landscape.sentinel_tile;
        let s_alt = sim.landscape.tiles[stz as usize][stx as usize].base_altitude as f32;
        let sp = iso_pt(stx, stz, s_alt + 2.0);
        if hires {
            let s = rect.width() / VIEWPORT_W;
            painter.circle_filled(Self::map_pt(rect, sp.0, sp.1), 6.0 * s, Self::c32(col1));
        } else {
            self.fb.draw_circle_filled(sp.0 as i32, sp.1 as i32, 2, col1);
        }

        let enemies_str = if sim.landscape.enemy_count > 1 {
            format!("THE SENTINEL + {} SENTRIES", sim.landscape.enemy_count - 1)
        } else {
            "THE SENTINEL ONLY (NO SENTRIES)".to_string()
        };

        if hires {
            Self::draw_hires_text(painter, rect, &format!("LANDSCAPE {}", sim.landscape.landscape_str), cw * 0.5, 28.0, col1, 28.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, &format!("SECRET CODE: {}   |   {}", sim.landscape.secret_code, enemies_str), cw * 0.5, 68.0, col2, 16.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, "PRESS SPACE OR RETURN TO ENTER LANDSCAPE", cw * 0.5, ch - 46.0, col1, 18.0, Align2::CENTER_TOP);
        } else {
            self.fb.draw_text(&format!("LANDSCAPE {}", sim.landscape.landscape_str), LOGICAL_W as i32 / 2, 8, col1, 2, true);
            self.fb.draw_text(&format!("SECRET CODE {}", sim.landscape.secret_code), LOGICAL_W as i32 / 2, 28, col2, 1, true);
            let es: String = enemies_str.chars().take(35).collect();
            self.fb.draw_text(&es, LOGICAL_W as i32 / 2, 40, col3, 1, true);
            self.fb.draw_text("PRESS SPACE TO ENTER LANDSCAPE", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 16, col1, 1, true);
            self.present_bbc_framebuffer(ctx, painter, rect);
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn render_secret_code_screen(
        &mut self,
        ctx: &egui::Context,
        painter: &egui::Painter,
        rect: Rect,
        landscape_input: &str,
        code_input: &str,
        editing_field: usize,
        error_msg: &str,
        hint_code: &str,
    ) {
        let hires = self.hires_mode;
        let pal = Self::get_palette(2);
        let (_, col1, col2, col3) = pal;

        if hires {
            painter.rect_filled(rect, CornerRadius::ZERO, Color32::BLACK);
        } else {
            self.fb.fill((0, 0, 0));
        }

        let land_padded = format!("{:_<4}", landscape_input);
        let code_padded = format!("{:_<8}", code_input);
        let zfill: String = if landscape_input.len() >= 4 {
            landscape_input.to_string()
        } else {
            format!("{:0>4}", landscape_input)
        };
        let c_land = if editing_field == 0 { col1 } else { col2 };
        let c_code = if editing_field == 1 { col1 } else { col2 };

        if hires {
            Self::draw_hires_text(painter, rect, "LANDSCAPE ACCESS & SECRET CODE", VIEWPORT_W * 0.5, 70.0, col1, 28.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, &format!("LANDSCAPE NUMBER (0000-9999):   [ {} ]", land_padded), VIEWPORT_W * 0.5, 180.0, c_land, 22.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, &format!("8-DIGIT BCD SECRET CODE:        [ {} ]", code_padded), VIEWPORT_W * 0.5, 240.0, c_code, 22.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, &format!("VALID CODE FOR LANDSCAPE {}: {}  (PRESS TAB TO AUTO-FILL)", zfill, hint_code), VIEWPORT_W * 0.5, 330.0, col3, 15.0, Align2::CENTER_TOP);
            if !error_msg.is_empty() {
                Self::draw_hires_text(painter, rect, error_msg, VIEWPORT_W * 0.5, 390.0, (255, 80, 80), 18.0, Align2::CENTER_TOP);
            }
            Self::draw_hires_text(painter, rect, "TYPE DIGITS 0-9   |   RETURN : CONFIRM   |   ESC : BACK TO TITLE", VIEWPORT_W * 0.5, VIEWPORT_H - 80.0, col2, 15.0, Align2::CENTER_TOP);
        } else {
            self.fb.draw_text("SECRET CODE ENTRY", LOGICAL_W as i32 / 2, 24, col1, 2, true);
            self.fb.draw_text(&format!("LANDSCAPE (0000-9999): [{}]", land_padded), LOGICAL_W as i32 / 2, 72, c_land, 1, true);
            self.fb.draw_text(&format!("SECRET CODE (8 DIGITS): [{}]", code_padded), LOGICAL_W as i32 / 2, 96, c_code, 1, true);
            self.fb.draw_text(&format!("CODE FOR {}: {}", zfill, hint_code), LOGICAL_W as i32 / 2, 132, col3, 1, true);
            self.fb.draw_text("PRESS TAB TO AUTO-FILL CODE", LOGICAL_W as i32 / 2, 146, col2, 1, true);
            if !error_msg.is_empty() {
                let err_s: String = error_msg.chars().take(35).collect();
                self.fb.draw_text(&err_s, LOGICAL_W as i32 / 2, 174, col3, 1, true);
            }
            self.fb.draw_text("0-9:TYPE  RET:ACCEPT  ESC:BACK", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 20, col1, 1, true);
            self.present_bbc_framebuffer(ctx, painter, rect);
        }
    }

    pub fn render_victory_or_gameover(&mut self, ctx: &egui::Context, painter: &egui::Painter, rect: Rect, sim: &SentinelGameplay) {
        let hires = self.hires_mode;
        let pal = Self::get_palette(sim.landscape.palette_index);
        let (_, col1, col2, col3) = pal;

        if hires {
            painter.rect_filled(rect, CornerRadius::ZERO, Color32::BLACK);
        } else {
            self.fb.fill((0, 0, 0));
        }

        if sim.level_won {
            let next_str = format!("{:04}", sim.next_landscape_num);
            if hires {
                Self::draw_hires_text(painter, rect, &format!("LANDSCAPE {} CONQUERED!", sim.landscape.landscape_str), VIEWPORT_W * 0.5, 110.0, col1, 32.0, Align2::CENTER_TOP);
                Self::draw_hires_text(painter, rect, &format!("REMAINING ENERGY BONUS: +{} LANDSCAPES", sim.player_energy), VIEWPORT_W * 0.5, 180.0, col2, 20.0, Align2::CENTER_TOP);
                Self::draw_hires_text(painter, rect, &format!("NEXT LANDSCAPE: {}", next_str), VIEWPORT_W * 0.5, 260.0, col3, 26.0, Align2::CENTER_TOP);
                Self::draw_hires_text(painter, rect, &format!("SECRET CODE: {}", sim.next_secret_code), VIEWPORT_W * 0.5, 320.0, col1, 30.0, Align2::CENTER_TOP);
                if sim.used_training_on_level || sim.training_mode {
                    Self::draw_hires_text(painter, rect, "TRAINING MODE — HIGH SCORE NOT RECORDED", VIEWPORT_W * 0.5, 385.0, col3, 18.0, Align2::CENTER_TOP);
                }
                Self::draw_hires_text(painter, rect, "PRESS SPACE OR RETURN TO ADVANCE TO NEXT LANDSCAPE", VIEWPORT_W * 0.5, VIEWPORT_H - 90.0, col2, 16.0, Align2::CENTER_TOP);
            } else {
                self.fb.draw_text(&format!("LANDSCAPE {} WON!", sim.landscape.landscape_str), LOGICAL_W as i32 / 2, 36, col1, 2, true);
                self.fb.draw_text(&format!("ENERGY SKIP: +{} LEVELS", sim.player_energy), LOGICAL_W as i32 / 2, 78, col2, 1, true);
                self.fb.draw_text(&format!("NEXT: {}", next_str), LOGICAL_W as i32 / 2, 108, col3, 2, true);
                self.fb.draw_text("SECRET CODE:", LOGICAL_W as i32 / 2, 144, col2, 1, true);
                self.fb.draw_text(&sim.next_secret_code, LOGICAL_W as i32 / 2, 162, col1, 2, true);
                if sim.used_training_on_level || sim.training_mode {
                    self.fb.draw_text("TRAINING MODE - NO HIGH SCORE", LOGICAL_W as i32 / 2, 196, col3, 1, true);
                }
                self.fb.draw_text("PRESS SPACE FOR NEXT LEVEL", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 22, col1, 1, true);
            }
        } else if hires {
            Self::draw_hires_text(painter, rect, "Y O U   H A V E   B E E N   A B S O R B E D", VIEWPORT_W * 0.5, 140.0, col3, 28.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, &sim.game_over_reason, VIEWPORT_W * 0.5, 220.0, col1, 18.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, &format!("LANDSCAPE {} SECRET CODE: {}", sim.landscape.landscape_str, sim.landscape.secret_code), VIEWPORT_W * 0.5, 280.0, col2, 18.0, Align2::CENTER_TOP);
            Self::draw_hires_text(painter, rect, "PRESS SPACE TO RETRY LANDSCAPE   |   ESC FOR TITLE", VIEWPORT_W * 0.5, VIEWPORT_H - 90.0, col1, 16.0, Align2::CENTER_TOP);
        } else {
            self.fb.draw_text("ABSORBED!", LOGICAL_W as i32 / 2, 46, col3, 2, true);
            let r_s: String = sim.game_over_reason.chars().take(35).collect();
            self.fb.draw_text(&r_s, LOGICAL_W as i32 / 2, 92, col1, 1, true);
            self.fb.draw_text(&format!("CODE FOR {}: {}", sim.landscape.landscape_str, sim.landscape.secret_code), LOGICAL_W as i32 / 2, 124, col2, 1, true);
            self.fb.draw_text("SPACE:RETRY   ESC:TITLE", LOGICAL_W as i32 / 2, LOGICAL_H as i32 - 22, col1, 1, true);
        }

        if !hires {
            self.present_bbc_framebuffer(ctx, painter, rect);
        }
    }

    pub fn render_lab_screen(&mut self, painter: &egui::Painter, rect: Rect, sim: &SentinelGameplay, lab_obj_type: ObjectType, lab_yaw: f64) {
        let prev_hires = self.hires_mode;
        self.hires_mode = true;

        painter.rect_filled(rect, CornerRadius::ZERO, Color32::from_rgb(10, 14, 22));
        let pal = Self::get_palette(sim.landscape.palette_index);
        let (_, col1, col2, _) = pal;
        let s = rect.width() / VIEWPORT_W;

        Self::draw_hires_text(
            painter,
            rect,
            "6502 ALGORITHM EXPERIMENT LAB — CRAMMOND'S SENTINEL ENGINE",
            VIEWPORT_W * 0.5,
            20.0,
            col1,
            22.0,
            Align2::CENTER_TOP,
        );

        let map_x = 48.0;
        let map_y = 86.0;
        let cell = 13.0;
        let mut flat_count = 0;
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                let t = &sim.landscape.tiles[tz][tx];
                let c = if t.is_flat() {
                    flat_count += 1;
                    let v = (65 + t.base_altitude * 16).min(255) as u8;
                    (40, v, 110)
                } else {
                    let v = (40 + t.base_altitude * 14).min(255) as u8;
                    (v, (v as f32 * 0.65) as u8, 40)
                };
                let tr = Rect::from_min_size(
                    Self::map_pt(rect, map_x + (tx as f32) * (cell + 1.0), map_y + (tz as f32) * (cell + 1.0)),
                    Vec2::new(cell * s, cell * s),
                );
                painter.rect_filled(tr, CornerRadius::ZERO, Self::c32(c));
            }
        }

        let (stx, stz) = sim.landscape.sentinel_tile;
        let sr = Rect::from_min_size(
            Self::map_pt(rect, map_x + (stx as f32) * (cell + 1.0), map_y + (stz as f32) * (cell + 1.0)),
            Vec2::new(cell * s, cell * s),
        );
        painter.rect_stroke(sr, CornerRadius::ZERO, Stroke::new(2.0 * s, Color32::from_rgb(255, 60, 60)), StrokeKind::Inside);

        let pr = Rect::from_min_size(
            Self::map_pt(rect, map_x + (sim.player_tx as f32) * (cell + 1.0), map_y + (sim.player_tz as f32) * (cell + 1.0)),
            Vec2::new(cell * s, cell * s),
        );
        painter.rect_stroke(pr, CornerRadius::ZERO, Stroke::new(2.0 * s, Color32::WHITE), StrokeKind::Inside);

        Self::draw_hires_text(
            painter,
            rect,
            &format!("31x31 TILE GRID — FLAT PLATEAU TILES (GREEN): {} / {}", flat_count, GRID_TILES * GRID_TILES),
            map_x,
            map_y + (GRID_TILES as f32) * (cell + 1.0) + 12.0,
            col2,
            14.0,
            Align2::LEFT_TOP,
        );

        let rx = 520.0;
        let bp_h = get_hires_blueprint(lab_obj_type).bounding_height;
        let lfsr_hex: Vec<String> = sim.lfsr.bytes.iter().map(|b| format!("0x{:02X}", b)).collect();
        let info_lines = [
            format!("LANDSCAPE NUMBER (BCD):  {} (0x{:04})", sim.landscape.landscape_str, sim.landscape.landscape_num),
            format!("8-DIGIT SECRET CODE:     {}", sim.landscape.secret_code),
            format!("TILE DATA MULTIPLIER:    {} (RANGE 14..36)", sim.landscape.tile_data_multiplier),
            format!("ENEMY COUNT:             {} (PALETTE #{})", sim.landscape.enemy_count, sim.landscape.palette_index),
            format!("40-BIT LFSR BYTES:       [{}]", lfsr_hex.join(", ")),
            format!("INSPECTING OBJECT (1-7): {} = {} (HEIGHT: {:.2}H)", lab_obj_type as usize, lab_obj_type.name(), bp_h),
        ];
        for (i, line) in info_lines.iter().enumerate() {
            Self::draw_hires_text(painter, rect, line, rx, 90.0 + (i as f32) * 28.0, (230, 235, 245), 14.0, Align2::LEFT_TOP);
        }

        let preview_rect = Rect::from_min_size(Self::map_pt(rect, rx, 280.0), Vec2::new(440.0 * s, 380.0 * s));
        painter.rect_filled(preview_rect, CornerRadius::same(6), Color32::from_rgb(4, 6, 12));
        painter.rect_stroke(preview_rect, CornerRadius::same(6), Stroke::new(2.0 * s, Self::c32(col1)), StrokeKind::Inside);

        let demo_obj = WorldObject::new(999, lab_obj_type, 0, 0, 0.0, lab_yaw);
        self.draw_world_object(
            painter,
            preview_rect,
            &demo_obj,
            0.5,
            0.75,
            -1.95,
            0.0,
            1.0,
            -0.08,
            0.996,
            1024.0,
            220.0 * (1024.0 / 440.0),
            380.0 * (1024.0 / 440.0),
            pal,
        );

        Self::draw_hires_text(
            painter,
            rect,
            "KEYS 1-7 : SELECT 3D OBJECT BLUEPRINT   |   N / P : NEXT / PREV LANDSCAPE   |   ESC / F3 : RETURN",
            VIEWPORT_W * 0.5,
            VIEWPORT_H - 42.0,
            col1,
            15.0,
            Align2::CENTER_TOP,
        );

        self.hires_mode = prev_hires;
    }
}

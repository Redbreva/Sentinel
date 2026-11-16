//! 3D Polar-Coordinate Object Blueprints for The Sentinel (1986).
//!
//! Mirrors `PYTHON/sentinel/objects3d.py` 1-to-1 with both:
//!   - `BBC_BLUEPRINTS`: Authentic 1986 BBC Mode 5 low-poly meshes
//!   - `HIRES_BLUEPRINTS`: Multi-panel gradient Hi-Res meshes (60-128 panels)

use std::f64::consts::PI;
use std::sync::OnceLock;

use crate::cpu6502_math::{cos_angle, sin_angle};
use crate::landscape::ObjectType;

pub type Rgb = (u8, u8, u8);

#[derive(Copy, Clone, Debug)]
pub struct PolarVertex {
    pub yaw_offset: f64,
    pub radius: f64,
    pub height: f64,
}

impl PolarVertex {
    const fn new(yaw_offset: f64, radius: f64, height: f64) -> Self {
        Self {
            yaw_offset,
            radius,
            height,
        }
    }
}

#[derive(Clone, Debug)]
pub struct ObjectPolygon {
    pub vertex_indices: Vec<usize>,
    pub colour_role: u8,
    pub is_front_face: bool,
    pub hires_rgb: Option<Rgb>,
}

impl ObjectPolygon {
    fn bbc(indices: &[usize], colour_role: u8, is_front_face: bool) -> Self {
        Self {
            vertex_indices: indices.to_vec(),
            colour_role,
            is_front_face,
            hires_rgb: None,
        }
    }
}

#[derive(Clone, Debug)]
pub struct ObjectBlueprint {
    pub obj_type: ObjectType,
    pub name: &'static str,
    pub vertices: Vec<PolarVertex>,
    pub polygons: Vec<ObjectPolygon>,
    pub bounding_height: f64,
}

impl ObjectBlueprint {
    pub fn world_vertices(&self, center_x: f64, base_y: f64, center_z: f64, yaw_256: f64) -> Vec<(f64, f64, f64)> {
        self.vertices
            .iter()
            .map(|pv| {
                if pv.radius == 0.0 {
                    (center_x, base_y + pv.height, center_z)
                } else {
                    let ang = (yaw_256 + pv.yaw_offset).rem_euclid(256.0);
                    let wx = center_x + pv.radius * sin_angle(ang);
                    let wz = center_z + pv.radius * cos_angle(ang);
                    let wy = base_y + pv.height;
                    (wx, wy, wz)
                }
            })
            .collect()
    }
}

#[inline]
fn lerp_rgb(c0: Rgb, c1: Rgb, t_raw: f64) -> Rgb {
    let t = t_raw.clamp(0.0, 1.0);
    (
        (c0.0 as f64 + (c1.0 as f64 - c0.0 as f64) * t).round() as u8,
        (c0.1 as f64 + (c1.1 as f64 - c0.1 as f64) * t).round() as u8,
        (c0.2 as f64 + (c1.2 as f64 - c0.2 as f64) * t).round() as u8,
    )
}

// ============================================================================
// 1. Authentic 1986 BBC Mode 5 Blueprints
// ============================================================================

fn build_tree_bbc() -> ObjectBlueprint {
    let verts = vec![
        PolarVertex::new(32.0, 0.09, 0.00),
        PolarVertex::new(96.0, 0.09, 0.00),
        PolarVertex::new(160.0, 0.09, 0.00),
        PolarVertex::new(224.0, 0.09, 0.00),
        PolarVertex::new(32.0, 0.07, 0.32),
        PolarVertex::new(96.0, 0.07, 0.32),
        PolarVertex::new(160.0, 0.07, 0.32),
        PolarVertex::new(224.0, 0.07, 0.32),
        PolarVertex::new(32.0, 0.34, 0.28),
        PolarVertex::new(96.0, 0.34, 0.28),
        PolarVertex::new(160.0, 0.34, 0.28),
        PolarVertex::new(224.0, 0.34, 0.28),
        PolarVertex::new(32.0, 0.24, 0.62),
        PolarVertex::new(96.0, 0.24, 0.62),
        PolarVertex::new(160.0, 0.24, 0.62),
        PolarVertex::new(224.0, 0.24, 0.62),
        PolarVertex::new(0.0, 0.00, 0.98),
    ];
    let polys = vec![
        ObjectPolygon::bbc(&[0, 1, 5, 4], 2, false),
        ObjectPolygon::bbc(&[1, 2, 6, 5], 1, false),
        ObjectPolygon::bbc(&[2, 3, 7, 6], 2, false),
        ObjectPolygon::bbc(&[3, 0, 4, 7], 1, false),
        ObjectPolygon::bbc(&[8, 9, 13, 12], 3, false),
        ObjectPolygon::bbc(&[9, 10, 14, 13], 2, false),
        ObjectPolygon::bbc(&[10, 11, 15, 14], 3, false),
        ObjectPolygon::bbc(&[11, 8, 12, 15], 2, false),
        ObjectPolygon::bbc(&[12, 13, 16], 2, false),
        ObjectPolygon::bbc(&[13, 14, 16], 3, false),
        ObjectPolygon::bbc(&[14, 15, 16], 2, false),
        ObjectPolygon::bbc(&[15, 12, 16], 3, false),
    ];
    ObjectBlueprint {
        obj_type: ObjectType::Tree,
        name: "TREE",
        vertices: verts,
        polygons: polys,
        bounding_height: 1.0,
    }
}

fn build_boulder_bbc() -> ObjectBlueprint {
    let mut verts = Vec::with_capacity(24);
    for &(r, h) in &[(0.42, 0.00), (0.45, 0.55), (0.38, 1.00)] {
        for i in 0..8 {
            verts.push(PolarVertex::new(16.0 + (i as f64) * 32.0, r, h));
        }
    }
    let mut polys = Vec::with_capacity(17);
    for i in 0..8 {
        let ni = (i + 1) & 7;
        let col_low = if i % 2 == 0 { 2 } else { 1 };
        let col_hi = if i % 2 == 0 { 3 } else { 2 };
        polys.push(ObjectPolygon::bbc(&[i, ni, 8 + ni, 8 + i], col_low, false));
        polys.push(ObjectPolygon::bbc(&[8 + i, 8 + ni, 16 + ni, 16 + i], col_hi, false));
    }
    polys.push(ObjectPolygon::bbc(&[16, 17, 18, 19, 20, 21, 22, 23], 3, false));
    ObjectBlueprint {
        obj_type: ObjectType::Boulder,
        name: "BOULDER",
        vertices: verts,
        polygons: polys,
        bounding_height: 1.0,
    }
}

fn build_robot_bbc() -> ObjectBlueprint {
    let verts = vec![
        PolarVertex::new(32.0, 0.22, 0.00),
        PolarVertex::new(96.0, 0.22, 0.00),
        PolarVertex::new(160.0, 0.22, 0.00),
        PolarVertex::new(224.0, 0.22, 0.00),
        PolarVertex::new(32.0, 0.15, 0.36),
        PolarVertex::new(96.0, 0.15, 0.36),
        PolarVertex::new(160.0, 0.15, 0.36),
        PolarVertex::new(224.0, 0.15, 0.36),
        PolarVertex::new(32.0, 0.30, 0.72),
        PolarVertex::new(96.0, 0.30, 0.72),
        PolarVertex::new(160.0, 0.30, 0.72),
        PolarVertex::new(224.0, 0.30, 0.72),
        PolarVertex::new(32.0, 0.18, 0.90),
        PolarVertex::new(96.0, 0.18, 0.90),
        PolarVertex::new(160.0, 0.18, 0.90),
        PolarVertex::new(224.0, 0.18, 0.90),
        PolarVertex::new(0.0, 0.30, 0.82),
        PolarVertex::new(0.0, 0.00, 1.05),
    ];
    let polys = vec![
        ObjectPolygon::bbc(&[0, 1, 5, 4], 2, false),
        ObjectPolygon::bbc(&[1, 2, 6, 5], 1, false),
        ObjectPolygon::bbc(&[2, 3, 7, 6], 2, false),
        ObjectPolygon::bbc(&[3, 0, 4, 7], 3, true),
        ObjectPolygon::bbc(&[4, 5, 9, 8], 3, false),
        ObjectPolygon::bbc(&[5, 6, 10, 9], 2, false),
        ObjectPolygon::bbc(&[6, 7, 11, 10], 3, false),
        ObjectPolygon::bbc(&[7, 4, 8, 11], 2, true),
        ObjectPolygon::bbc(&[8, 9, 13, 12], 2, false),
        ObjectPolygon::bbc(&[9, 10, 14, 13], 3, false),
        ObjectPolygon::bbc(&[10, 11, 15, 14], 2, false),
        ObjectPolygon::bbc(&[11, 8, 16], 1, true),
        ObjectPolygon::bbc(&[8, 12, 16], 3, true),
        ObjectPolygon::bbc(&[15, 11, 16], 3, true),
        ObjectPolygon::bbc(&[12, 15, 16], 1, true),
        ObjectPolygon::bbc(&[12, 13, 17], 3, false),
        ObjectPolygon::bbc(&[13, 14, 17], 2, false),
        ObjectPolygon::bbc(&[14, 15, 17], 3, false),
        ObjectPolygon::bbc(&[15, 12, 17], 1, true),
    ];
    ObjectBlueprint {
        obj_type: ObjectType::Robot,
        name: "ROBOT",
        vertices: verts,
        polygons: polys,
        bounding_height: 1.05,
    }
}

fn build_meanie_bbc() -> ObjectBlueprint {
    let verts = vec![
        PolarVertex::new(0.0, 0.24, 0.05),
        PolarVertex::new(64.0, 0.24, 0.05),
        PolarVertex::new(128.0, 0.24, 0.05),
        PolarVertex::new(192.0, 0.24, 0.05),
        PolarVertex::new(0.0, 0.44, 0.48),
        PolarVertex::new(64.0, 0.40, 0.48),
        PolarVertex::new(128.0, 0.28, 0.48),
        PolarVertex::new(192.0, 0.40, 0.48),
        PolarVertex::new(0.0, 0.00, 0.92),
    ];
    let polys = vec![
        ObjectPolygon::bbc(&[0, 1, 5, 4], 3, true),
        ObjectPolygon::bbc(&[1, 2, 6, 5], 2, false),
        ObjectPolygon::bbc(&[2, 3, 7, 6], 2, false),
        ObjectPolygon::bbc(&[3, 0, 4, 7], 1, true),
        ObjectPolygon::bbc(&[4, 5, 8], 1, true),
        ObjectPolygon::bbc(&[5, 6, 8], 3, false),
        ObjectPolygon::bbc(&[6, 7, 8], 2, false),
        ObjectPolygon::bbc(&[7, 4, 8], 3, true),
    ];
    ObjectBlueprint {
        obj_type: ObjectType::Meanie,
        name: "MEANIE",
        vertices: verts,
        polygons: polys,
        bounding_height: 0.92,
    }
}

fn build_sentry_bbc() -> ObjectBlueprint {
    let verts = vec![
        PolarVertex::new(32.0, 0.26, 0.00),
        PolarVertex::new(96.0, 0.26, 0.00),
        PolarVertex::new(160.0, 0.26, 0.00),
        PolarVertex::new(224.0, 0.26, 0.00),
        PolarVertex::new(32.0, 0.18, 0.52),
        PolarVertex::new(96.0, 0.18, 0.52),
        PolarVertex::new(160.0, 0.18, 0.52),
        PolarVertex::new(224.0, 0.18, 0.52),
        PolarVertex::new(32.0, 0.34, 0.85),
        PolarVertex::new(96.0, 0.34, 0.85),
        PolarVertex::new(160.0, 0.34, 0.85),
        PolarVertex::new(224.0, 0.34, 0.85),
        PolarVertex::new(32.0, 0.20, 1.06),
        PolarVertex::new(96.0, 0.20, 1.06),
        PolarVertex::new(160.0, 0.20, 1.06),
        PolarVertex::new(224.0, 0.20, 1.06),
        PolarVertex::new(0.0, 0.38, 0.96),
        PolarVertex::new(0.0, 0.00, 1.24),
    ];
    let polys = vec![
        ObjectPolygon::bbc(&[0, 1, 5, 4], 2, false),
        ObjectPolygon::bbc(&[1, 2, 6, 5], 1, false),
        ObjectPolygon::bbc(&[2, 3, 7, 6], 2, false),
        ObjectPolygon::bbc(&[3, 0, 4, 7], 3, true),
        ObjectPolygon::bbc(&[4, 5, 9, 8], 3, false),
        ObjectPolygon::bbc(&[5, 6, 10, 9], 2, false),
        ObjectPolygon::bbc(&[6, 7, 11, 10], 3, false),
        ObjectPolygon::bbc(&[7, 4, 8, 11], 1, true),
        ObjectPolygon::bbc(&[8, 9, 13, 12], 2, false),
        ObjectPolygon::bbc(&[9, 10, 14, 13], 3, false),
        ObjectPolygon::bbc(&[10, 11, 15, 14], 2, false),
        ObjectPolygon::bbc(&[11, 8, 16], 1, true),
        ObjectPolygon::bbc(&[8, 12, 16], 3, true),
        ObjectPolygon::bbc(&[15, 11, 16], 3, true),
        ObjectPolygon::bbc(&[12, 15, 16], 1, true),
        ObjectPolygon::bbc(&[12, 13, 17], 3, false),
        ObjectPolygon::bbc(&[13, 14, 17], 2, false),
        ObjectPolygon::bbc(&[14, 15, 17], 3, false),
        ObjectPolygon::bbc(&[15, 12, 17], 1, true),
    ];
    ObjectBlueprint {
        obj_type: ObjectType::Sentry,
        name: "SENTRY",
        vertices: verts,
        polygons: polys,
        bounding_height: 1.24,
    }
}

fn build_sentinel_bbc() -> ObjectBlueprint {
    let verts = vec![
        PolarVertex::new(32.0, 0.28, 0.00),
        PolarVertex::new(96.0, 0.28, 0.00),
        PolarVertex::new(160.0, 0.28, 0.00),
        PolarVertex::new(224.0, 0.28, 0.00),
        PolarVertex::new(32.0, 0.17, 0.56),
        PolarVertex::new(96.0, 0.17, 0.56),
        PolarVertex::new(160.0, 0.17, 0.56),
        PolarVertex::new(224.0, 0.17, 0.56),
        PolarVertex::new(32.0, 0.40, 0.96),
        PolarVertex::new(96.0, 0.40, 0.96),
        PolarVertex::new(160.0, 0.40, 0.96),
        PolarVertex::new(224.0, 0.40, 0.96),
        PolarVertex::new(32.0, 0.22, 1.18),
        PolarVertex::new(96.0, 0.22, 1.18),
        PolarVertex::new(160.0, 0.22, 1.18),
        PolarVertex::new(224.0, 0.22, 1.18),
        PolarVertex::new(0.0, 0.42, 1.08),
        PolarVertex::new(0.0, 0.00, 1.42),
    ];
    let polys = vec![
        ObjectPolygon::bbc(&[0, 1, 5, 4], 3, false),
        ObjectPolygon::bbc(&[1, 2, 6, 5], 2, false),
        ObjectPolygon::bbc(&[2, 3, 7, 6], 3, false),
        ObjectPolygon::bbc(&[3, 0, 4, 7], 1, true),
        ObjectPolygon::bbc(&[4, 5, 9, 8], 2, false),
        ObjectPolygon::bbc(&[5, 6, 10, 9], 3, false),
        ObjectPolygon::bbc(&[6, 7, 11, 10], 2, false),
        ObjectPolygon::bbc(&[7, 4, 8, 11], 3, true),
        ObjectPolygon::bbc(&[8, 9, 13, 12], 3, false),
        ObjectPolygon::bbc(&[9, 10, 14, 13], 2, false),
        ObjectPolygon::bbc(&[10, 11, 15, 14], 3, false),
        ObjectPolygon::bbc(&[11, 8, 16], 1, true),
        ObjectPolygon::bbc(&[8, 12, 16], 3, true),
        ObjectPolygon::bbc(&[15, 11, 16], 3, true),
        ObjectPolygon::bbc(&[12, 15, 16], 1, true),
        ObjectPolygon::bbc(&[12, 13, 17], 2, false),
        ObjectPolygon::bbc(&[13, 14, 17], 3, false),
        ObjectPolygon::bbc(&[14, 15, 17], 2, false),
        ObjectPolygon::bbc(&[15, 12, 17], 1, true),
    ];
    ObjectBlueprint {
        obj_type: ObjectType::Sentinel,
        name: "THE SENTINEL",
        vertices: verts,
        polygons: polys,
        bounding_height: 1.42,
    }
}

fn build_pedestal_bbc() -> ObjectBlueprint {
    let mut verts = Vec::with_capacity(16);
    for &(r, h) in &[(0.48, 0.00), (0.38, 0.50)] {
        for i in 0..8 {
            verts.push(PolarVertex::new(16.0 + (i as f64) * 32.0, r, h));
        }
    }
    let mut polys = Vec::with_capacity(9);
    for i in 0..8 {
        let ni = (i + 1) & 7;
        let col = if i % 2 == 0 { 3 } else { 1 };
        polys.push(ObjectPolygon::bbc(&[i, ni, 8 + ni, 8 + i], col, false));
    }
    polys.push(ObjectPolygon::bbc(&[8, 9, 10, 11, 12, 13, 14, 15], 2, false));
    ObjectBlueprint {
        obj_type: ObjectType::Pedestal,
        name: "PEDESTAL",
        vertices: verts,
        polygons: polys,
        bounding_height: 0.50,
    }
}

// ============================================================================
// 2. Multi-Panel Gradient Hi-Res Blueprints
// ============================================================================

fn build_lathe_blueprint(
    obj_type: ObjectType,
    name: &'static str,
    bounding_height: f64,
    n_seg: usize,
    rings: &[(f64, f64, Rgb, Option<Rgb>)],
    cap_top: bool,
    apex: Option<(f64, Rgb, Option<Rgb>)>,
    front_sector_half_width: usize,
    radial_modulation: f64,
) -> ObjectBlueprint {
    let mut verts = Vec::new();
    let mut polys = Vec::new();
    let step_yaw = 256.0 / (n_seg as f64);

    for (r_idx, &(rad, h, _, _)) in rings.iter().enumerate() {
        for s_idx in 0..n_seg {
            let yaw = ((s_idx as f64) * step_yaw).rem_euclid(256.0);
            let mut mod_f = 1.0;
            if radial_modulation != 0.0 && r_idx > 0 && r_idx + 1 < rings.len() {
                mod_f = 1.0 + radial_modulation * ((s_idx as f64) * 2.0 * PI / (n_seg as f64 / 3.0) + (r_idx as f64) * 1.1).sin();
            }
            verts.push(PolarVertex::new(yaw, rad * mod_f, h));
        }
    }

    for r_idx in 0..(rings.len() - 1) {
        let (_, _, c0, f0) = rings[r_idx];
        let (_, _, c1, f1) = rings[r_idx + 1];
        let band_rgb = lerp_rgb(c0, c1, 0.55);
        let front_rgb = match (f0, f1) {
            (Some(a), Some(b)) => Some(lerp_rgb(a, b, 0.55)),
            (Some(a), None) => Some(a),
            (None, Some(b)) => Some(b),
            (None, None) => None,
        };
        let base0 = r_idx * n_seg;
        let base1 = (r_idx + 1) * n_seg;

        for s_idx in 0..n_seg {
            let ns_idx = (s_idx + 1) % n_seg;
            let dist_from_front = s_idx.min(n_seg - s_idx);
            let is_front = front_rgb.is_some() && dist_from_front <= front_sector_half_width;
            let panel_rgb = if is_front { front_rgb.unwrap() } else { band_rgb };
            let role = if is_front {
                1
            } else if (r_idx + s_idx) % 2 == 0 {
                3
            } else {
                2
            };
            polys.push(ObjectPolygon {
                vertex_indices: vec![base0 + s_idx, base0 + ns_idx, base1 + ns_idx, base1 + s_idx],
                colour_role: role,
                is_front_face: is_front,
                hires_rgb: Some(panel_rgb),
            });
        }
    }

    if let Some((apex_h, apex_rgb, apex_front_rgb)) = apex {
        let apex_idx = verts.len();
        verts.push(PolarVertex::new(0.0, 0.0, apex_h));
        let top_ring_base = (rings.len() - 1) * n_seg;
        for s_idx in 0..n_seg {
            let ns_idx = (s_idx + 1) % n_seg;
            let dist_from_front = s_idx.min(n_seg - s_idx);
            let is_front = apex_front_rgb.is_some() && dist_from_front <= front_sector_half_width;
            let panel_rgb = if is_front { apex_front_rgb.unwrap() } else { apex_rgb };
            polys.push(ObjectPolygon {
                vertex_indices: vec![top_ring_base + s_idx, top_ring_base + ns_idx, apex_idx],
                colour_role: if is_front { 1 } else { 3 },
                is_front_face: is_front,
                hires_rgb: Some(panel_rgb),
            });
        }
    } else if cap_top && !rings.is_empty() {
        let (_, top_h, top_rgb, _) = rings[rings.len() - 1];
        let center_idx = verts.len();
        verts.push(PolarVertex::new(0.0, 0.0, top_h));
        let top_ring_base = (rings.len() - 1) * n_seg;
        for s_idx in 0..n_seg {
            let ns_idx = (s_idx + 1) % n_seg;
            let shade_t = 0.04 * ((s_idx as f64) * 2.0 * PI / (n_seg as f64)).cos();
            let tri_rgb = (
                ((top_rgb.0 as f64) * (1.0 + shade_t)).clamp(0.0, 255.0) as u8,
                ((top_rgb.1 as f64) * (1.0 + shade_t)).clamp(0.0, 255.0) as u8,
                ((top_rgb.2 as f64) * (1.0 + shade_t)).clamp(0.0, 255.0) as u8,
            );
            polys.push(ObjectPolygon {
                vertex_indices: vec![top_ring_base + s_idx, top_ring_base + ns_idx, center_idx],
                colour_role: 3,
                is_front_face: false,
                hires_rgb: Some(tri_rgb),
            });
        }
    }

    ObjectBlueprint {
        obj_type,
        name,
        vertices: verts,
        polygons: polys,
        bounding_height,
    }
}

fn build_tree_hires() -> ObjectBlueprint {
    let rings = [
        (0.11, 0.00, (92, 56, 28), None),
        (0.07, 0.16, (118, 74, 38), None),
        (0.06, 0.28, (134, 86, 46), None),
        (0.36, 0.26, (26, 98, 38), None),
        (0.22, 0.50, (44, 142, 54), None),
        (0.30, 0.48, (36, 128, 48), None),
        (0.16, 0.74, (68, 182, 74), None),
        (0.22, 0.72, (58, 166, 66), None),
    ];
    build_lathe_blueprint(
        ObjectType::Tree,
        "TREE",
        1.0,
        12,
        &rings,
        true,
        Some((1.00, (112, 224, 96), None)),
        1,
        0.05,
    )
}

fn build_boulder_hires() -> ObjectBlueprint {
    let rings = [
        (0.41, 0.00, (98, 72, 48), None),
        (0.46, 0.28, (132, 98, 68), None),
        (0.45, 0.62, (162, 124, 88), None),
        (0.41, 0.88, (186, 148, 108), None),
        (0.37, 1.00, (206, 170, 128), None),
    ];
    build_lathe_blueprint(
        ObjectType::Boulder,
        "BOULDER",
        1.0,
        16,
        &rings,
        true,
        None,
        1,
        0.035,
    )
}

fn build_robot_hires() -> ObjectBlueprint {
    let rings = [
        (0.23, 0.00, (96, 106, 122), None),
        (0.18, 0.20, (124, 136, 154), None),
        (0.14, 0.42, (148, 160, 178), Some((70, 150, 195))),
        (0.31, 0.72, (186, 198, 216), Some((40, 210, 250))),
        (0.28, 0.84, (204, 216, 232), Some((25, 240, 255))),
        (0.20, 0.94, (218, 228, 242), Some((90, 225, 255))),
    ];
    build_lathe_blueprint(
        ObjectType::Robot,
        "ROBOT",
        1.05,
        12,
        &rings,
        true,
        Some((1.05, (236, 242, 252), Some((160, 240, 255)))),
        1,
        0.0,
    )
}

fn build_meanie_hires() -> ObjectBlueprint {
    let rings = [
        (0.20, 0.02, (74, 16, 20), None),
        (0.32, 0.20, (138, 24, 28), Some((215, 75, 22))),
        (0.40, 0.36, (186, 38, 32), Some((245, 145, 30))),
        (0.45, 0.52, (224, 56, 34), Some((255, 215, 45))),
        (0.26, 0.74, (182, 38, 30), Some((255, 145, 30))),
    ];
    build_lathe_blueprint(
        ObjectType::Meanie,
        "MEANIE",
        0.92,
        12,
        &rings,
        true,
        Some((0.92, (245, 90, 35), Some((255, 220, 60)))),
        1,
        0.12,
    )
}

fn build_sentry_hires() -> ObjectBlueprint {
    let rings = [
        (0.27, 0.00, (88, 54, 32), None),
        (0.21, 0.26, (124, 76, 42), None),
        (0.17, 0.54, (158, 98, 52), Some((195, 75, 38))),
        (0.35, 0.84, (198, 132, 68), Some((245, 70, 40))),
        (0.32, 0.96, (218, 154, 82), Some((255, 50, 35))),
        (0.21, 1.10, (232, 174, 96), Some((255, 130, 50))),
    ];
    build_lathe_blueprint(
        ObjectType::Sentry,
        "SENTRY",
        1.24,
        14,
        &rings,
        true,
        Some((1.24, (248, 204, 118), Some((255, 175, 75)))),
        1,
        0.0,
    )
}

fn build_sentinel_hires() -> ObjectBlueprint {
    let rings = [
        (0.29, 0.00, (74, 58, 112), None),
        (0.23, 0.28, (112, 84, 92), None),
        (0.17, 0.56, (156, 118, 52), Some((210, 75, 45))),
        (0.30, 0.78, (192, 148, 58), Some((240, 85, 45))),
        (0.41, 0.96, (222, 178, 66), Some((255, 55, 40))),
        (0.36, 1.08, (238, 196, 78), Some((255, 230, 65))),
        (0.22, 1.22, (246, 212, 92), Some((255, 160, 55))),
    ];
    build_lathe_blueprint(
        ObjectType::Sentinel,
        "THE SENTINEL",
        1.42,
        16,
        &rings,
        true,
        Some((1.42, (255, 234, 128), Some((255, 200, 80)))),
        1,
        0.0,
    )
}

fn build_pedestal_hires() -> ObjectBlueprint {
    let rings = [
        (0.48, 0.00, (68, 74, 90), None),
        (0.46, 0.18, (104, 112, 132), None),
        (0.42, 0.36, (148, 158, 178), None),
        (0.38, 0.50, (218, 204, 162), None),
    ];
    build_lathe_blueprint(
        ObjectType::Pedestal,
        "PEDESTAL",
        0.50,
        16,
        &rings,
        true,
        None,
        1,
        0.0,
    )
}

pub fn get_bbc_blueprint(obj_type: ObjectType) -> &'static ObjectBlueprint {
    static BANK: OnceLock<[ObjectBlueprint; 7]> = OnceLock::new();
    let arr = BANK.get_or_init(|| {
        [
            build_tree_bbc(),
            build_boulder_bbc(),
            build_robot_bbc(),
            build_meanie_bbc(),
            build_sentry_bbc(),
            build_sentinel_bbc(),
            build_pedestal_bbc(),
        ]
    });
    &arr[obj_type as usize]
}

pub fn get_hires_blueprint(obj_type: ObjectType) -> &'static ObjectBlueprint {
    static BANK: OnceLock<[ObjectBlueprint; 7]> = OnceLock::new();
    let arr = BANK.get_or_init(|| {
        [
            build_tree_hires(),
            build_boulder_hires(),
            build_robot_hires(),
            build_meanie_hires(),
            build_sentry_hires(),
            build_sentinel_hires(),
            build_pedestal_hires(),
        ]
    });
    &arr[obj_type as usize]
}

#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]

mod controller;
mod cpu6502_math;
mod font;
mod game;
mod gameplay;
mod key_strip;
mod landscape;
mod objects3d;
mod renderer;
mod sound;

use std::path::PathBuf;
use eframe::egui;

use crate::game::SentinelApp;
use crate::renderer::{WINDOW_H, WINDOW_W};

#[cfg(target_os = "macos")]
extern "C" {
    fn bbc_lock_macos_window_aspect(ns_view_ptr: *mut std::ffi::c_void, w: f64, h: f64, min_w: f64, min_h: f64);
}

#[cfg(target_os = "macos")]
fn configure_macos_window(cc: &eframe::CreationContext<'_>) {
    use objc2_app_kit::{NSColorSpace, NSView};
    use raw_window_handle::{HasWindowHandle, RawWindowHandle};

    let Ok(handle) = cc.window_handle() else { return };
    let RawWindowHandle::AppKit(appkit) = handle.as_raw() else { return };
    let view: &NSView = unsafe { appkit.ns_view.cast().as_ref() };
    if let Some(window) = view.window() {
        window.setColorSpace(Some(&NSColorSpace::sRGBColorSpace()));
    }
    unsafe {
        bbc_lock_macos_window_aspect(
            appkit.ns_view.as_ptr(),
            WINDOW_W as f64,
            WINDOW_H as f64,
            512.0,
            528.0,
        );
    }
}

fn setup_custom_fonts(ctx: &egui::Context) {
    let mut fonts = egui::FontDefinitions::default();
    let candidates: &[(&str, u32)] = &[
        ("/System/Library/Fonts/Menlo.ttc", 2),
        ("/System/Library/Fonts/Monaco.ttf", 0),
        ("/System/Library/Fonts/SFNSMono.ttf", 0),
        ("C:\\Windows\\Fonts\\consolab.ttf", 0),
        ("C:\\Windows\\Fonts\\consola.ttf", 0),
        ("C:\\Windows\\Fonts\\courbd.ttf", 0),
    ];
    for (path, font_index) in candidates {
        if let Ok(bytes) = std::fs::read(path) {
            let mut data = egui::FontData::from_owned(bytes);
            data.index = *font_index;
            fonts.font_data.insert("hires_mono".to_owned(), data.into());
            fonts
                .families
                .entry(egui::FontFamily::Monospace)
                .or_default()
                .insert(0, "hires_mono".to_owned());
            break;
        }
    }
    ctx.set_fonts(fonts);
}

fn resolve_base_dir() -> PathBuf {
    if let Ok(exe) = std::env::current_exe() {
        if let Some(macos_dir) = exe.parent() {
            if macos_dir.ends_with("Contents/MacOS") {
                if let Some(app_dir) = macos_dir.parent().and_then(|p| p.parent()) {
                    if let Some(project_dir) = app_dir.parent() {
                        return project_dir.to_path_buf();
                    }
                }
            }
            if let Some(root) = macos_dir.parent().and_then(|p| p.parent()) {
                if root.join("Cargo.toml").exists() {
                    return root.to_path_buf();
                }
            }
        }
    }
    std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."))
}

fn build_app_icon_data() -> egui::IconData {
    // Procedural 64x64 Hi-Res Sentinel badge icon for Window / Taskbar
    let size = 64usize;
    let mut rgba = vec![0u8; size * size * 4];
    let cx = 32.0f32;
    let cy = 32.0f32;
    for y in 0..size {
        for x in 0..size {
            let dx = (x as f32 + 0.5) - cx;
            let dy = (y as f32 + 0.5) - cy;
            let r_box = dx.abs().max(dy.abs());
            let idx = (y * size + x) * 4;
            if r_box > 30.0 {
                continue;
            }
            let (mut r, mut g, mut b) = if r_box > 28.0 {
                (248, 212, 54)
            } else if r_box > 26.5 {
                (0, 215, 235)
            } else {
                (10, 18, 52)
            };
            // Sentinel silhouette in center
            if (10..=52).contains(&y) {
                let ny = (y as f32 - 10.0) / 42.0;
                let half_w = if ny < 0.25 {
                    ny * 36.0
                } else if ny < 0.55 {
                    9.0 - (ny - 0.25) * 16.0
                } else if ny < 0.78 {
                    4.2 + (ny - 0.55) * 14.0
                } else {
                    12.0
                };
                if dx.abs() <= half_w {
                    if ny < 0.30 {
                        r = 250;
                        g = 210;
                        b = 70;
                    } else if ny < 0.55 {
                        r = 210;
                        g = 75;
                        b = 45;
                    } else if ny < 0.78 {
                        r = 95;
                        g = 72;
                        b = 115;
                    } else {
                        r = 148;
                        g = 158;
                        b = 178;
                    }
                }
            }
            rgba[idx] = r;
            rgba[idx + 1] = g;
            rgba[idx + 2] = b;
            rgba[idx + 3] = 255;
        }
    }
    egui::IconData {
        rgba,
        width: size as u32,
        height: size as u32,
    }
}

fn main() -> eframe::Result {
    let mut initial_hires = false;
    let mut initial_landscape = 0i32;

    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--hires" {
            initial_hires = true;
        } else if arg == "--landscape" {
            if let Some(val) = args.next() {
                initial_landscape = val.parse().unwrap_or(0);
            }
        }
    }

    let base_dir = resolve_base_dir();
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("Acornsoft THE SENTINEL (1986 BBC Micro Model B)")
            .with_inner_size([WINDOW_W, WINDOW_H])
            .with_min_inner_size([512.0, 528.0])
            .with_icon(build_app_icon_data()),
        ..Default::default()
    };

    eframe::run_native(
        "Acornsoft THE SENTINEL (1986 BBC Micro Model B)",
        options,
        Box::new(move |cc| {
            #[cfg(target_os = "macos")]
            configure_macos_window(cc);

            setup_custom_fonts(&cc.egui_ctx);
            cc.egui_ctx.all_styles_mut(|style| {
                style.spacing.window_margin = egui::Margin::ZERO;
            });

            Ok(Box::new(SentinelApp::new(base_dir, initial_hires, initial_landscape)))
        }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::controller::{short_controller_name, SentinelController};
    use crate::cpu6502_math::{
        adc_bcd16, angle_diff_s8, atan2_256, bcd16_to_int, cos_angle, int_to_bcd16, sin_angle, wrap_s8, wrap_u8,
    };
    use crate::game::GameState;
    use crate::gameplay::SentinelGameplay;
    use crate::landscape::{
        generate_landscape, get_landscape_secret_code, verify_secret_code, ObjectType, GRID_TILES,
        LANDSCAPE_0000_SECRET_CODE,
    };
    use crate::objects3d::{get_bbc_blueprint, get_hires_blueprint};

    #[test]
    fn test_01_6502_math_and_bcd_landscape_arithmetic() {
        assert_eq!(wrap_u8(256), 0);
        assert_eq!(wrap_u8(-1), 255);
        assert_eq!(wrap_s8(127), 127);
        assert_eq!(wrap_s8(128), -128);
        assert_eq!(wrap_s8(255), -1);

        assert_eq!(int_to_bcd16(1234), 0x1234);
        assert_eq!(bcd16_to_int(0x9999), 9999);
        let next_bcd = adc_bcd16(int_to_bcd16(9995), int_to_bcd16(10));
        assert_eq!(bcd16_to_int(next_bcd), 5);

        assert!((sin_angle(0.0) - 0.0).abs() < 1e-6);
        assert!((cos_angle(0.0) - 1.0).abs() < 1e-6);
        assert!((sin_angle(64.0) - 1.0).abs() < 1e-6);
        assert!((atan2_256(1.0, 0.0) - 64.0).abs() < 1e-4);
        assert!((angle_diff_s8(10.0, 250.0) - 16.0).abs() < 1e-4);
    }

    #[test]
    fn test_02_check1_deterministic_landscape_generation() {
        let land0_a = generate_landscape(0);
        let land0_b = generate_landscape(0);
        assert_eq!(land0_a.secret_code, LANDSCAPE_0000_SECRET_CODE);
        assert_eq!(land0_a.enemy_count, 1);
        assert_eq!(land0_a.corners, land0_b.corners);
        assert!(verify_secret_code(0, LANDSCAPE_0000_SECRET_CODE));

        let land25 = generate_landscape(25);
        assert_eq!(land25.landscape_str, "0025");
        assert_eq!(land25.secret_code.len(), 8);
        assert!(verify_secret_code(25, &land25.secret_code));
        assert_eq!(land25.secret_code, get_landscape_secret_code(25));
    }

    #[test]
    fn test_03_check2_strict_elevation_rule() {
        let mut sim = SentinelGameplay::new(0, false, false);
        let (ptx, ptz) = (sim.player_tx, sim.player_tz);
        let p_alt = sim.player_standing_altitude();

        let (stx, stz) = sim.landscape.sentinel_tile;
        let s_alt = sim.landscape.tiles[stz as usize][stx as usize].base_altitude as f64;
        assert!(s_alt > p_alt);
        assert!(!sim.can_see_tile_surface(stx, stz));

        sim.aim_at_tile(stx, stz, false);
        assert!(!sim.action_absorb());

        let mut high_tile = None;
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                if (tx as i32, tz as i32) == (ptx, ptz) {
                    continue;
                }
                let t = &sim.landscape.tiles[tz][tx];
                if t.is_flat() && (t.base_altitude as f64) > p_alt + 2.0 {
                    high_tile = Some((t.tx, t.tz));
                    break;
                }
            }
            if high_tile.is_some() {
                break;
            }
        }
        if let Some((htx, htz)) = high_tile {
            assert!(!sim.can_see_tile_surface(htx, htz));
        }
    }

    #[test]
    fn test_04_check3_and_check4_boulder_stacking_and_energy_conservation() {
        let mut sim = SentinelGameplay::new(0, false, false);
        let mut target = None;
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                if (tx as i32, tz as i32) == (sim.player_tx, sim.player_tz) {
                    continue;
                }
                let t = &sim.landscape.tiles[tz][tx];
                if t.is_flat() && sim.get_objects_on_tile(t.tx, t.tz).is_empty() && sim.can_see_tile_surface(t.tx, t.tz) {
                    target = Some((t.tx, t.tz, t.base_altitude));
                    break;
                }
            }
            if target.is_some() {
                break;
            }
        }
        let (tx, tz, base_alt) = target.expect("visible flat tile");
        sim.aim_at_tile(tx, tz, false);
        assert!(sim.action_create(ObjectType::Boulder).is_some());
        assert_eq!(sim.player_energy, 8);
        assert!((sim.get_stack_surface_altitude(tx, tz) - (base_alt as f64 + 1.0)).abs() < 1e-6);

        sim.aim_at_tile(tx, tz, false);
        assert!(sim.action_absorb());
        assert_eq!(sim.player_energy, 10);
    }

    #[test]
    fn test_05_check5_consciousness_transfer_and_pedestal_victory() {
        let mut sim = SentinelGameplay::new(0, false, false);
        let (old_tx, old_tz) = (sim.player_tx, sim.player_tz);
        let old_robot_id = sim.player_robot_id;

        let mut target = None;
        for tz in 0..GRID_TILES {
            for tx in 0..GRID_TILES {
                if (tx as i32, tz as i32) == (old_tx, old_tz) {
                    continue;
                }
                let t = &sim.landscape.tiles[tz][tx];
                if t.is_flat() && sim.get_objects_on_tile(t.tx, t.tz).is_empty() && sim.can_see_tile_surface(t.tx, t.tz) {
                    target = Some((t.tx, t.tz, t.base_altitude));
                    break;
                }
            }
            if target.is_some() {
                break;
            }
        }
        let (tx, tz, base_alt) = target.expect("visible flat tile");

        sim.aim_at_tile(tx, tz, false);
        assert!(sim.action_create(ObjectType::Boulder).is_some());
        sim.aim_at_tile(tx, tz, false);
        let r_obj = sim.action_create(ObjectType::Robot).expect("create robot");

        sim.aim_at_tile(tx, tz, true);
        assert!(sim.action_transfer());
        assert_eq!((sim.player_tx, sim.player_tz), (tx, tz));
        assert_eq!(sim.player_robot_id, r_obj.obj_id);
        assert!((sim.player_standing_altitude() - (base_alt as f64 + 1.0)).abs() < 1e-6);
        assert!(sim
            .get_objects_on_tile(old_tx, old_tz)
            .iter()
            .any(|o| o.obj_id == old_robot_id && o.obj_type == ObjectType::Robot));

        let (stx, stz) = sim.landscape.sentinel_tile;
        let ped_alt = sim.landscape.tiles[stz as usize][stx as usize].base_altitude;
        for obj in &mut sim.objects {
            if obj.obj_id == sim.player_robot_id {
                obj.base_altitude = (ped_alt + 2) as f64;
            }
        }
        sim.aim_at_tile(stx, stz, true);
        let energy_before = sim.player_energy;
        assert!(sim.action_absorb());
        assert_eq!(sim.player_energy, energy_before + 4);

        sim.aim_at_tile(stx, stz, true);
        assert!(sim.action_transfer());
        assert!(sim.level_won);
        assert!(sim.next_landscape_num > 0);
        assert_eq!(sim.next_secret_code.len(), 8);
    }

    #[test]
    fn test_06_blueprints_and_controller_names() {
        assert_eq!(
            short_controller_name(Some("Sony Interactive Entertainment DualSense Wireless Controller")),
            "PS5 DUALSENSE"
        );
        assert_eq!(short_controller_name(Some("Xbox Series X Controller")), "XBOX CONTROLLER");

        for &ot in &ObjectType::ALL {
            let bp = get_bbc_blueprint(ot);
            assert_eq!(bp.world_vertices(5.5, 3.0, 5.5, 64.0).len(), bp.vertices.len());
            assert!(!bp.polygons.is_empty());

            let bp_hr = get_hires_blueprint(ot);
            assert_eq!(bp_hr.world_vertices(5.5, 3.0, 5.5, 64.0).len(), bp_hr.vertices.len());
            assert!(bp_hr.polygons.len() >= 60);
            for poly in &bp_hr.polygons {
                assert!(poly.hires_rgb.is_some());
            }
        }
    }

    #[test]
    fn test_07_training_mode_fullscreen_dual_sound_and_stick_curve() {
        let mut app = SentinelApp::new(PathBuf::from("."), false, 0);
        assert!(!app.fullscreen);
        app.trigger_function_key(10, None);
        assert!(app.fullscreen);
        app.trigger_function_key(10, None);
        assert!(!app.fullscreen);

        assert!(!app.training_mode);
        assert_eq!(app.sim.player_energy, 10);
        app.trigger_function_key(11, None);
        assert!(app.training_mode);
        assert_eq!(app.sim.player_energy, 25);

        let prev_conq = app.conquered_count;
        app.state = GameState::Playing;
        app.sim.complete_landscape();
        app.step_frame(None, 1.0 / 60.0);
        assert_eq!(app.conquered_count, prev_conq);

        app.trigger_function_key(11, None);
        assert!(!app.training_mode);

        assert!(!app.renderer.hires_mode);
        app.trigger_function_key(12, None);
        assert!(app.renderer.hires_mode);
        assert!(app.sound.modern_mode);

        let mut ctrl = SentinelController::new(0.10);
        assert_eq!(ctrl.apply_proportional_stick_curve(0.05, 0.0), (0.0, 0.0));
        let (sx_low, _) = ctrl.apply_proportional_stick_curve(0.25, 0.0);
        let (sx_mid, _) = ctrl.apply_proportional_stick_curve(0.60, 0.0);
        let (sx_max, _) = ctrl.apply_proportional_stick_curve(1.00, 0.0);
        assert!(sx_low > 0.0 && sx_low < sx_mid && sx_mid < sx_max);
        assert!((sx_max - 1.0).abs() < 1e-4);

        ctrl.set_sensitivity(1.0);
        assert_eq!(ctrl.sensitivity_percent(), 100);
        ctrl.adjust_sensitivity(-1);
        assert_eq!(ctrl.sensitivity_percent(), 75);
    }

    #[test]
    fn test_08_crosshair_sights_exact_perspective_projection_alignment() {
        let mut sim = SentinelGameplay::new(0, false, false);
        sim.sights_visible = true;
        let cw = 1024.0;
        let ch = 992.0;
        let hud_h = 44.0;
        let center_y = hud_h + (ch - hud_h) * 0.5;
        let fov_scale = cw * 0.92;

        for yaw in [0.0, 37.5, 112.0, 215.0] {
            for pitch in [-22.0, -8.0, 0.0, 14.0] {
                for sx_norm in [-0.85, -0.45, 0.0, 0.45, 0.85] {
                    for sy_norm in [-0.75, -0.35, 0.0, 0.35, 0.75] {
                        sim.camera_yaw = yaw;
                        sim.camera_pitch = pitch;
                        sim.sights_x = sx_norm;
                        sim.sights_y = sy_norm;

                        let (dir_x, dir_y, dir_z) = sim.get_gaze_direction();
                        let cam_x = sim.player_tx as f64 + 0.5;
                        let cam_y = sim.player_eye_altitude();
                        let cam_z = sim.player_tz as f64 + 0.5;

                        let wx = cam_x + dir_x * 10.0;
                        let wy = cam_y + dir_y * 10.0;
                        let wz = cam_z + dir_z * 10.0;

                        let dx = wx - cam_x;
                        let dy = wy - cam_y;
                        let dz = wz - cam_z;
                        let sy = sin_angle(sim.camera_yaw);
                        let cy = cos_angle(sim.camera_yaw);
                        let rx = dx * cy - dz * sy;
                        let rz = dx * sy + dz * cy;
                        let pr = sim.camera_pitch.to_radians();
                        let ry = dy * pr.cos() - rz * pr.sin();
                        let cz = dy * pr.sin() + rz * pr.cos();

                        let sx = (cw * 0.5 + (rx / cz) * fov_scale) as f64;
                        let sy_px = (center_y - (ry / cz) * fov_scale) as f64;
                        let expected_sx = cw * 0.5 + sim.sights_x * (cw * 0.36);
                        let expected_sy = center_y - sim.sights_y * (ch * 0.34);
                        assert!((sx - expected_sx).abs() <= 1.0);
                        assert!((sy_px - expected_sy).abs() <= 1.0);
                    }
                }
            }
        }
    }
}

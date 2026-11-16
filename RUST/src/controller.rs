//! BBC Model B Keyboard & Gamepad (Sony DualShock 4 / DualSense & Xbox) Controller Manager.
//!
//! Mirrors `PYTHON/sentinel/controller.py` 1-to-1.

use eframe::egui;

pub const AIM_SENSITIVITY_STEPS: [f64; 7] = [0.25, 0.50, 0.75, 1.00, 1.25, 1.50, 2.00];

#[repr(C)]
#[derive(Copy, Clone)]
struct BbcGamepadRaw {
    connected: i32,
    name: [u8; 64],
    lx: f32,
    ly: f32,
    rx: f32,
    ry: f32,
    l2: f32,
    r2: f32,
    buttons: u32,
}

impl Default for BbcGamepadRaw {
    fn default() -> Self {
        Self {
            connected: 0,
            name: [0; 64],
            lx: 0.0,
            ly: 0.0,
            rx: 0.0,
            ry: 0.0,
            l2: 0.0,
            r2: 0.0,
            buttons: 0,
        }
    }
}

#[cfg(target_os = "macos")]
extern "C" {
    fn bbc_poll_gamepad(out_state: *mut BbcGamepadRaw);
    fn bbc_rumble(low_freq: f32, high_freq: f32, duration_ms: i32);
}

pub fn short_controller_name(raw_name: Option<&str>) -> String {
    let Some(raw) = raw_name else {
        return "NONE".to_string();
    };
    if raw.trim().is_empty() {
        return "NONE".to_string();
    }
    let up = raw.to_uppercase();
    if up.contains("DUALSENSE") || up.contains("PS5") {
        return "PS5 DUALSENSE".to_string();
    }
    if up.contains("DUALSHOCK") || up.contains("PS4") {
        return "PS4 DUALSHOCK".to_string();
    }
    if up.contains("XBOX") {
        return "XBOX CONTROLLER".to_string();
    }
    if up.contains("NINTENDO") || up.contains("PRO CONTROLLER") {
        return "SWITCH PRO".to_string();
    }
    up.chars().take(16).collect()
}

pub struct SentinelController {
    pub deadzone: f64,
    pub controller_name: String,
    sens_index: usize,
    pub aim_sensitivity: f64,
    key_hold_yaw: f64,
    key_hold_pitch: f64,
    prev_buttons_mask: u32,
    raw_state: BbcGamepadRaw,
}

impl SentinelController {
    pub fn new(deadzone: f64) -> Self {
        Self {
            deadzone,
            controller_name: "NONE".to_string(),
            sens_index: 3, // 1.00
            aim_sensitivity: AIM_SENSITIVITY_STEPS[3],
            key_hold_yaw: 0.0,
            key_hold_pitch: 0.0,
            prev_buttons_mask: 0,
            raw_state: BbcGamepadRaw::default(),
        }
    }

    pub fn sensitivity_percent(&self) -> i32 {
        (self.aim_sensitivity * 100.0).round() as i32
    }

    pub fn sensitivity_label(&self) -> String {
        let pct = self.sensitivity_percent();
        let tag = if pct <= 25 {
            "FINE"
        } else if pct <= 50 {
            "LOW"
        } else if pct <= 75 {
            "MED"
        } else if pct == 100 {
            "NORM"
        } else {
            "FAST"
        };
        format!("{}% ({})", pct, tag)
    }

    pub fn adjust_sensitivity(&mut self, delta_steps: i32) -> f64 {
        let new_idx = (self.sens_index as i32 + delta_steps).clamp(0, AIM_SENSITIVITY_STEPS.len() as i32 - 1) as usize;
        self.sens_index = new_idx;
        self.aim_sensitivity = AIM_SENSITIVITY_STEPS[new_idx];
        self.aim_sensitivity
    }

    pub fn set_sensitivity(&mut self, value: f64) -> f64 {
        self.aim_sensitivity = value.clamp(0.15, 2.50);
        let mut best_i = 0usize;
        let mut best_d = 999.0;
        for (i, &s) in AIM_SENSITIVITY_STEPS.iter().enumerate() {
            let d = (s - self.aim_sensitivity).abs();
            if d < best_d {
                best_d = d;
                best_i = i;
            }
        }
        self.sens_index = best_i;
        self.aim_sensitivity
    }

    pub fn apply_proportional_stick_curve(&self, x: f64, y: f64) -> (f64, f64) {
        let mag = x.hypot(y);
        if mag < self.deadzone {
            return (0.0, 0.0);
        }
        let norm = ((mag - self.deadzone) / (1.0 - self.deadzone).max(1e-6)).min(1.0);
        let shaped = 0.45 * norm + 0.55 * (norm * norm);
        let scale = shaped / mag;
        (x * scale, y * scale)
    }

    pub fn poll_device(&mut self) {
        #[cfg(target_os = "macos")]
        {
            unsafe { bbc_poll_gamepad(&mut self.raw_state) };
            if self.raw_state.connected != 0 {
                let end = self
                    .raw_state
                    .name
                    .iter()
                    .position(|&c| c == 0)
                    .unwrap_or(self.raw_state.name.len());
                let raw_s = String::from_utf8_lossy(&self.raw_state.name[..end]).to_string();
                self.controller_name = short_controller_name(Some(&raw_s));
            } else {
                self.controller_name = "NONE".to_string();
            }
        }
    }

    pub fn get_pan_axes(&mut self, ctx: &egui::Context, dt: f64) -> (f64, f64) {
        let (kb_yaw, kb_pitch, shift_held) = ctx.input(|i| {
            let mut ky = 0.0;
            let mut kp = 0.0;
            if i.key_down(egui::Key::S) || i.key_down(egui::Key::ArrowLeft) {
                ky -= 1.0;
            }
            if i.key_down(egui::Key::D) || i.key_down(egui::Key::ArrowRight) {
                ky += 1.0;
            }
            if i.key_down(egui::Key::L) || i.key_down(egui::Key::ArrowUp) {
                kp += 1.0;
            }
            if i.key_down(egui::Key::Comma) || i.key_down(egui::Key::ArrowDown) {
                kp -= 1.0;
            }
            (ky, kp, i.modifiers.shift)
        });

        let ramp_yaw = if kb_yaw != 0.0 {
            self.key_hold_yaw = (self.key_hold_yaw + dt).min(0.24);
            0.35 + 0.65 * (self.key_hold_yaw / 0.24)
        } else {
            self.key_hold_yaw = 0.0;
            0.0
        };

        let ramp_pitch = if kb_pitch != 0.0 {
            self.key_hold_pitch = (self.key_hold_pitch + dt).min(0.24);
            0.35 + 0.65 * (self.key_hold_pitch / 0.24)
        } else {
            self.key_hold_pitch = 0.0;
            0.0
        };

        let kb_clutch = if shift_held { 0.32 } else { 1.0 };
        let mut yaw = kb_yaw * ramp_yaw * kb_clutch * self.aim_sensitivity;
        let mut pitch = kb_pitch * ramp_pitch * kb_clutch * self.aim_sensitivity;

        if self.raw_state.connected != 0 {
            let (lx, ly) = self.apply_proportional_stick_curve(
                self.raw_state.lx as f64,
                -(self.raw_state.ly as f64),
            );
            let (rx, ry) = self.apply_proportional_stick_curve(
                self.raw_state.rx as f64,
                -(self.raw_state.ry as f64),
            );

            let stick_x = if lx.abs() >= (rx * 0.75).abs() { lx } else { rx * 0.75 };
            let stick_y = if ly.abs() >= (ry * 0.75).abs() { ly } else { ry * 0.75 };

            let l2 = (self.raw_state.l2 as f64).max(0.0);
            let r2 = (self.raw_state.r2 as f64).max(0.0);
            let trig_scale = (1.0 - 0.70 * l2) * (1.0 + 0.50 * r2);

            let stick_yaw = stick_x * trig_scale * self.aim_sensitivity;
            let stick_pitch = stick_y * trig_scale * self.aim_sensitivity;

            if stick_yaw.abs() > yaw.abs() {
                yaw = stick_yaw;
            }
            if stick_pitch.abs() > pitch.abs() {
                pitch = stick_pitch;
            }

            let b = self.raw_state.buttons;
            let mut dx = 0.0;
            let mut dy = 0.0;
            if (b & (1 << 11)) != 0 {
                dy += 1.0;
            }
            if (b & (1 << 12)) != 0 {
                dy -= 1.0;
            }
            if (b & (1 << 13)) != 0 {
                dx -= 1.0;
            }
            if (b & (1 << 14)) != 0 {
                dx += 1.0;
            }
            if dx != 0.0 {
                yaw = dx * 0.40 * self.aim_sensitivity;
            }
            if dy != 0.0 {
                pitch = dy * 0.40 * self.aim_sensitivity;
            }
        }

        (yaw.clamp(-2.0, 2.0), pitch.clamp(-2.0, 2.0))
    }

    pub fn poll_gamepad_actions(&mut self) -> Vec<&'static str> {
        self.poll_device();
        let mut actions = Vec::new();
        if self.raw_state.connected == 0 {
            self.prev_buttons_mask = 0;
            return actions;
        }

        let curr = self.raw_state.buttons;
        let newly_pressed = curr & !self.prev_buttons_mask;

        if (newly_pressed & (1 << 0)) != 0 {
            actions.push("sights");
        }
        if (newly_pressed & (1 << 1)) != 0 {
            actions.push("boulder");
        }
        if (newly_pressed & (1 << 2)) != 0 {
            actions.push("absorb");
        }
        if (newly_pressed & (1 << 3)) != 0 {
            actions.push("robot");
        }
        if (newly_pressed & (1 << 4)) != 0 {
            actions.push("tree");
        }
        if (newly_pressed & (1 << 6)) != 0 {
            actions.push("pause");
        }
        if (newly_pressed & ((1 << 5) | (1 << 7) | (1 << 8) | (1 << 15))) != 0 {
            actions.push("uturn");
        }
        if (newly_pressed & (1 << 9)) != 0 {
            actions.push("transfer");
        }
        if (newly_pressed & (1 << 10)) != 0 {
            actions.push("hyperspace");
        }

        self.prev_buttons_mask = curr;
        actions
    }

    pub fn rumble(&self, low_freq: f32, high_freq: f32, duration_ms: i32) {
        #[cfg(target_os = "macos")]
        unsafe {
            bbc_rumble(low_freq, high_freq, duration_ms);
        }
        #[cfg(not(target_os = "macos"))]
        let _ = (low_freq, high_freq, duration_ms);
    }
}

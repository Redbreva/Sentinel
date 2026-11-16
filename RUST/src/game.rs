//! Top-Level Game Controller & State Machine for Acornsoft THE SENTINEL (1986).
//!
//! Mirrors `PYTHON/sentinel/game.py` 1-to-1 inside `eframe::App`.

use std::collections::HashMap;
use std::path::PathBuf;
use std::time::{Duration, Instant};

use eframe::egui::{self, Color32, CornerRadius, Pos2, Rect, Vec2};
use serde::{Deserialize, Serialize};

use crate::controller::SentinelController;
use crate::gameplay::SentinelGameplay;
use crate::key_strip::{BBCKeyStrip, STRIP_HEIGHT};
use crate::landscape::{get_landscape_secret_code, verify_secret_code, ObjectType, LANDSCAPE_0000_SECRET_CODE};
use crate::renderer::{SentinelRenderer, VIEWPORT_H, VIEWPORT_W, WINDOW_H, WINDOW_W};
use crate::sound::SentinelSound;

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum GameState {
    Title,
    SecretCode,
    Preview,
    Playing,
    Outcome,
    Lab,
}

#[derive(Serialize, Deserialize, Default)]
pub struct SentinelRecords {
    pub highest_landscape: i32,
    pub conquered_count: i32,
    pub unlocked_codes: HashMap<String, String>,
    pub aim_sensitivity: f64,
}

pub struct SentinelApp {
    pub base_dir: PathBuf,
    pub saves_dir: PathBuf,
    pub records_path: PathBuf,

    pub renderer: SentinelRenderer,
    pub sound: SentinelSound,
    pub controller: SentinelController,

    pub highest_landscape: i32,
    pub conquered_count: i32,
    pub unlocked_codes: HashMap<String, String>,

    pub state: GameState,
    pub return_state_from_lab: GameState,
    pub authentic_fps: bool,
    pub training_mode: bool,
    pub fullscreen: bool,
    pub paused: bool,

    pub selected_landscape: i32,
    pub sim: SentinelGameplay,

    pub landscape_input: String,
    pub code_input: String,
    pub editing_field: usize,
    pub code_error_msg: String,

    pub turntable_yaw: f64,
    pub lab_obj_type: ObjectType,
    last_frame_time: Instant,
}

impl SentinelApp {
    pub fn new(base_dir: PathBuf, initial_hires: bool, initial_landscape: i32) -> Self {
        let saves_dir = base_dir
            .parent()
            .map(|p| p.join("SAVES"))
            .unwrap_or_else(|| base_dir.join("SAVES"));
        let records_path = saves_dir.join("sentinel_records.json");

        let mut unlocked_codes = HashMap::new();
        unlocked_codes.insert("0000".to_string(), LANDSCAPE_0000_SECRET_CODE.to_string());

        let mut app = Self {
            base_dir,
            saves_dir,
            records_path,
            renderer: SentinelRenderer::new(),
            sound: SentinelSound::new(true, initial_hires),
            controller: SentinelController::new(0.10),
            highest_landscape: 0,
            conquered_count: 0,
            unlocked_codes,
            state: GameState::Title,
            return_state_from_lab: GameState::Title,
            authentic_fps: false,
            training_mode: false,
            fullscreen: false,
            paused: false,
            selected_landscape: initial_landscape.rem_euclid(10000),
            sim: SentinelGameplay::new(initial_landscape, false, false),
            landscape_input: "0000".to_string(),
            code_input: LANDSCAPE_0000_SECRET_CODE.to_string(),
            editing_field: 0,
            code_error_msg: String::new(),
            turntable_yaw: 0.0,
            lab_obj_type: ObjectType::Sentinel,
            last_frame_time: Instant::now(),
        };
        app.renderer.hires_mode = initial_hires;
        app.load_records();
        app.renderer.aim_sensitivity_pct = app.controller.sensitivity_percent();
        app
    }

    pub fn load_records(&mut self) {
        if let Ok(raw) = std::fs::read_to_string(&self.records_path) {
            if let Ok(data) = serde_json::from_str::<SentinelRecords>(&raw) {
                self.highest_landscape = data.highest_landscape;
                self.conquered_count = data.conquered_count;
                for (k, v) in data.unlocked_codes {
                    self.unlocked_codes.insert(k, v);
                }
                if data.aim_sensitivity > 0.0 {
                    self.controller.set_sensitivity(data.aim_sensitivity);
                }
            }
        }
    }

    pub fn save_records(&self) {
        let _ = std::fs::create_dir_all(&self.saves_dir);
        let payload = SentinelRecords {
            highest_landscape: self.highest_landscape,
            conquered_count: self.conquered_count,
            unlocked_codes: self.unlocked_codes.clone(),
            aim_sensitivity: self.controller.aim_sensitivity,
        };
        if let Ok(txt) = serde_json::to_string_pretty(&payload) {
            let _ = std::fs::write(&self.records_path, txt);
        }
    }

    pub fn change_aim_sensitivity(&mut self, delta_steps: i32) {
        self.controller.adjust_sensitivity(delta_steps);
        self.renderer.aim_sensitivity_pct = self.controller.sensitivity_percent();
        let lbl = self.controller.sensitivity_label();
        self.sim.set_status(&format!("AIM SENSITIVITY: {}", lbl), 2.2);
        self.save_records();
        self.sound.play("sights_on");
    }

    pub fn toggle_training_mode(&mut self) -> bool {
        self.training_mode = !self.training_mode;
        self.renderer.training_mode = self.training_mode;
        self.sim.set_training_mode(self.training_mode);
        self.sound.play("sights_on");
        self.training_mode
    }

    pub fn toggle_fullscreen(&mut self, ctx: Option<&egui::Context>) -> bool {
        self.fullscreen = !self.fullscreen;
        if let Some(c) = ctx {
            c.send_viewport_cmd(egui::ViewportCommand::Fullscreen(self.fullscreen));
        }
        let label = if self.fullscreen {
            "FULL SCREEN ON (F10 TO EXIT)"
        } else {
            "WINDOWED MODE"
        };
        self.sim.set_status(&format!("DISPLAY: {}", label), 2.2);
        self.sound.play("sights_on");
        self.fullscreen
    }

    pub fn start_landscape(&mut self, landscape_num: i32) {
        self.selected_landscape = landscape_num.rem_euclid(10000);
        self.sim.training_mode = self.training_mode;
        self.sim.load_landscape(self.selected_landscape);
        if !self.training_mode {
            let key = format!("{:04}", self.selected_landscape);
            self.unlocked_codes.insert(key, self.sim.landscape.secret_code.clone());
            if self.selected_landscape > self.highest_landscape {
                self.highest_landscape = self.selected_landscape;
            }
            self.save_records();
        }
        self.paused = false;
        self.state = GameState::Preview;
    }

    pub fn open_secret_code_screen(&mut self) {
        self.landscape_input = format!("{:04}", self.selected_landscape);
        self.code_input = get_landscape_secret_code(self.selected_landscape);
        self.editing_field = 0;
        self.code_error_msg.clear();
        self.state = GameState::SecretCode;
    }

    pub fn trigger_function_key(&mut self, f_num: u8, ctx: Option<&egui::Context>) {
        match f_num {
            1 => self.start_landscape(0),
            2 => self.open_secret_code_screen(),
            3 => {
                if self.state == GameState::Lab {
                    self.state = self.return_state_from_lab;
                } else {
                    self.return_state_from_lab = self.state;
                    self.state = GameState::Lab;
                }
            }
            4 => {
                self.sound.toggle();
            }
            5 => {
                self.authentic_fps = !self.authentic_fps;
                self.sim.authentic_fps = self.authentic_fps;
            }
            6 => {
                if self.state == GameState::Playing {
                    self.sim.toggle_sights();
                }
            }
            7 => {
                if self.state == GameState::Playing {
                    self.sim.action_absorb();
                }
            }
            8 => {
                if self.state == GameState::Playing {
                    self.sim.action_transfer();
                }
            }
            9 => {
                if self.state == GameState::Playing {
                    self.sim.action_hyperspace();
                }
            }
            10 => {
                self.toggle_fullscreen(ctx);
            }
            11 => {
                self.toggle_training_mode();
            }
            12 => {
                let new_mode = self.renderer.toggle_renderer_mode();
                self.sound.modern_mode = new_mode;
            }
            _ => {}
        }
    }

    fn dispatch_gamepad_action(&mut self, action: &str) {
        if matches!(self.state, GameState::Title | GameState::Preview | GameState::Outcome) {
            if action == "sights" || action == "pause" {
                match self.state {
                    GameState::Title => self.start_landscape(self.selected_landscape),
                    GameState::Preview => {
                        self.state = GameState::Playing;
                        self.sound.play("transfer");
                    }
                    GameState::Outcome => {
                        let nxt = if self.sim.level_won {
                            self.sim.next_landscape_num
                        } else {
                            self.sim.landscape.landscape_num
                        };
                        self.start_landscape(nxt);
                    }
                    _ => {}
                }
            }
            return;
        }

        if self.state == GameState::Playing {
            if action == "pause" {
                self.paused = !self.paused;
                return;
            }
            if self.paused {
                if action == "sights" {
                    self.paused = false;
                }
                return;
            }
            match action {
                "sights" => self.sim.toggle_sights(),
                "boulder" => {
                    self.sim.action_create(ObjectType::Boulder);
                }
                "absorb" => {
                    self.sim.action_absorb();
                }
                "robot" => {
                    self.sim.action_create(ObjectType::Robot);
                }
                "tree" => {
                    self.sim.action_create(ObjectType::Tree);
                }
                "transfer" => {
                    self.sim.action_transfer();
                }
                "hyperspace" => {
                    self.sim.action_hyperspace();
                }
                "uturn" => self.sim.u_turn(),
                _ => {}
            }
        }
    }

    fn handle_keyboard(&mut self, ctx: &egui::Context) {
        let f_keys = [
            (egui::Key::F1, 1u8),
            (egui::Key::F2, 2),
            (egui::Key::F3, 3),
            (egui::Key::F4, 4),
            (egui::Key::F5, 5),
            (egui::Key::F6, 6),
            (egui::Key::F7, 7),
            (egui::Key::F8, 8),
            (egui::Key::F9, 9),
            (egui::Key::F10, 10),
            (egui::Key::F11, 11),
            (egui::Key::F12, 12),
        ];
        for (key, fnum) in f_keys {
            if ctx.input(|i| i.key_pressed(key)) {
                self.trigger_function_key(fnum, Some(ctx));
                return;
            }
        }

        if self.state != GameState::SecretCode {
            if ctx.input(|i| i.key_pressed(egui::Key::Minus) || i.key_pressed(egui::Key::OpenBracket)) {
                self.change_aim_sensitivity(-1);
                return;
            }
            if ctx.input(|i| {
                i.key_pressed(egui::Key::Equals)
                    || i.key_pressed(egui::Key::Plus)
                    || i.key_pressed(egui::Key::CloseBracket)
            }) {
                self.change_aim_sensitivity(1);
                return;
            }
        }

        match self.state {
            GameState::Title => {
                if ctx.input(|i| i.key_pressed(egui::Key::Space) || i.key_pressed(egui::Key::Enter)) {
                    self.start_landscape(self.selected_landscape);
                } else if ctx.input(|i| i.key_pressed(egui::Key::C)) {
                    self.open_secret_code_screen();
                } else if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
                    ctx.send_viewport_cmd(egui::ViewportCommand::Close);
                }
            }
            GameState::Preview => {
                if ctx.input(|i| i.key_pressed(egui::Key::Space) || i.key_pressed(egui::Key::Enter)) {
                    self.state = GameState::Playing;
                    self.sound.play("transfer");
                } else if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
                    self.state = GameState::Title;
                }
            }
            GameState::SecretCode => {
                self.handle_secret_code_keys(ctx);
            }
            GameState::Playing => {
                if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
                    self.state = GameState::Title;
                    return;
                }
                if ctx.input(|i| i.key_pressed(egui::Key::P)) {
                    self.paused = !self.paused;
                    return;
                }
                if self.paused {
                    if ctx.input(|i| i.key_pressed(egui::Key::Space)) {
                        self.paused = false;
                    }
                    return;
                }
                if ctx.input(|i| i.key_pressed(egui::Key::Space)) {
                    self.sim.toggle_sights();
                } else if ctx.input(|i| i.key_pressed(egui::Key::U)) {
                    self.sim.u_turn();
                } else if ctx.input(|i| i.key_pressed(egui::Key::A)) {
                    self.sim.action_absorb();
                } else if ctx.input(|i| i.key_pressed(egui::Key::T)) {
                    self.sim.action_create(ObjectType::Tree);
                } else if ctx.input(|i| i.key_pressed(egui::Key::B)) {
                    self.sim.action_create(ObjectType::Boulder);
                } else if ctx.input(|i| i.key_pressed(egui::Key::R)) {
                    self.sim.action_create(ObjectType::Robot);
                } else if ctx.input(|i| i.key_pressed(egui::Key::Q)) {
                    self.sim.action_transfer();
                } else if ctx.input(|i| i.key_pressed(egui::Key::H)) {
                    self.sim.action_hyperspace();
                }
            }
            GameState::Outcome => {
                if ctx.input(|i| i.key_pressed(egui::Key::Space) || i.key_pressed(egui::Key::Enter)) {
                    let nxt = if self.sim.level_won {
                        self.sim.next_landscape_num
                    } else {
                        self.sim.landscape.landscape_num
                    };
                    self.start_landscape(nxt);
                } else if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
                    self.state = GameState::Title;
                }
            }
            GameState::Lab => {
                if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
                    self.state = self.return_state_from_lab;
                } else if ctx.input(|i| i.key_pressed(egui::Key::N)) {
                    let nxt = (self.sim.landscape.landscape_num + 1).rem_euclid(10000);
                    self.sim.load_landscape(nxt);
                } else if ctx.input(|i| i.key_pressed(egui::Key::P)) {
                    let prv = (self.sim.landscape.landscape_num - 1).rem_euclid(10000);
                    self.sim.load_landscape(prv);
                } else {
                    let num_keys = [
                        (egui::Key::Num1, 0),
                        (egui::Key::Num2, 1),
                        (egui::Key::Num3, 2),
                        (egui::Key::Num4, 3),
                        (egui::Key::Num5, 4),
                        (egui::Key::Num6, 5),
                        (egui::Key::Num7, 6),
                    ];
                    for (k, idx) in num_keys {
                        if ctx.input(|i| i.key_pressed(k)) {
                            if let Some(ot) = ObjectType::from_index(idx) {
                                self.lab_obj_type = ot;
                            }
                        }
                    }
                }
            }
        }
    }

    fn handle_secret_code_keys(&mut self, ctx: &egui::Context) {
        if ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
            self.state = GameState::Title;
            return;
        }
        if ctx.input(|i| i.key_pressed(egui::Key::Tab)) {
            let num: i32 = self.landscape_input.parse().unwrap_or(0);
            self.landscape_input = format!("{:04}", num.rem_euclid(10000));
            self.code_input = get_landscape_secret_code(num);
            self.editing_field = 1;
            self.code_error_msg.clear();
            return;
        }
        if ctx.input(|i| i.key_pressed(egui::Key::ArrowUp) || i.key_pressed(egui::Key::ArrowDown)) {
            self.editing_field = 1 - self.editing_field;
            return;
        }
        if ctx.input(|i| i.key_pressed(egui::Key::Backspace)) {
            if self.editing_field == 0 {
                self.landscape_input.pop();
            } else {
                self.code_input.pop();
            }
            return;
        }
        if ctx.input(|i| i.key_pressed(egui::Key::Enter)) {
            let num: i32 = self.landscape_input.parse().unwrap_or(0);
            if self.editing_field == 0 && !self.landscape_input.is_empty() {
                self.landscape_input = format!("{:04}", num.rem_euclid(10000));
                if self.code_input.len() == 8 && verify_secret_code(num, &self.code_input) {
                    self.start_landscape(num);
                } else {
                    self.editing_field = 1;
                }
                return;
            }
            if verify_secret_code(num, &self.code_input) {
                self.start_landscape(num);
            } else {
                self.code_error_msg = "INVALID SECRET CODE FOR LANDSCAPE!".to_string();
                self.sound.play("error");
            }
            return;
        }

        let events: Vec<egui::Event> = ctx.input(|i| i.events.clone());
        for ev in events {
            if let egui::Event::Text(txt) = ev {
                for ch in txt.chars() {
                    if ch.is_ascii_digit() {
                        if self.editing_field == 0 {
                            if self.landscape_input.len() >= 4 {
                                self.landscape_input.clear();
                            }
                            self.landscape_input.push(ch);
                            if self.landscape_input.len() == 4 {
                                let num: i32 = self.landscape_input.parse().unwrap_or(0);
                                let k = format!("{:04}", num);
                                if let Some(known) = self.unlocked_codes.get(&k) {
                                    self.code_input = known.clone();
                                }
                                self.editing_field = 1;
                            }
                        } else {
                            if self.code_input.len() >= 8 {
                                self.code_input.clear();
                            }
                            self.code_input.push(ch);
                        }
                    }
                }
            }
        }
    }

    pub fn step_frame(&mut self, ctx: Option<&egui::Context>, dt: f64) {
        self.turntable_yaw = (self.turntable_yaw + 26.0 * dt).rem_euclid(256.0);
        self.sound.modern_mode = self.renderer.hires_mode;

        let gp_actions = self.controller.poll_gamepad_actions();
        for act in gp_actions {
            self.dispatch_gamepad_action(act);
        }

        if self.state == GameState::Playing && !self.paused {
            if let Some(c) = ctx {
                let (yaw_in, pitch_in) = self.controller.get_pan_axes(c, dt);
                self.sim.pan_or_move_sights(yaw_in, pitch_in, dt);
            }
            self.sim.update(dt);
            self.sound.flush_events(&mut self.sim.sound_events);

            if self.sim.level_won {
                self.selected_landscape = self.sim.next_landscape_num;
                if !self.training_mode && !self.sim.used_training_on_level {
                    self.conquered_count += 1;
                    let next_str = format!("{:04}", self.sim.next_landscape_num);
                    self.unlocked_codes.insert(next_str, self.sim.next_secret_code.clone());
                    if self.sim.next_landscape_num > self.highest_landscape {
                        self.highest_landscape = self.sim.next_landscape_num;
                    }
                    self.save_records();
                }
                self.state = GameState::Outcome;
            } else if self.sim.game_over {
                self.controller.rumble(0.8, 0.9, 300);
                self.state = GameState::Outcome;
            }
        }
    }
}

impl eframe::App for SentinelApp {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = ui.ctx().clone();
        let now = Instant::now();
        let dt = now.duration_since(self.last_frame_time).as_secs_f64().clamp(0.001, 0.12);
        self.last_frame_time = now;

        self.handle_keyboard(&ctx);
        self.step_frame(Some(&ctx), dt);

        let win_rect = ui.max_rect();
        let painter = ui.painter();
        painter.rect_filled(win_rect, CornerRadius::ZERO, Color32::BLACK);

        let scale = (win_rect.width() / WINDOW_W)
            .min(win_rect.height() / WINDOW_H)
            .max(0.1);
        let target_w = WINDOW_W * scale;
        let target_h = WINDOW_H * scale;
        let ox = win_rect.left() + (win_rect.width() - target_w) * 0.5;
        let oy = win_rect.top() + (win_rect.height() - target_h) * 0.5;

        let game_rect = Rect::from_min_size(Pos2::new(ox, oy), Vec2::new(VIEWPORT_W * scale, VIEWPORT_H * scale));
        let strip_rect = Rect::from_min_size(
            Pos2::new(ox, oy + VIEWPORT_H * scale),
            Vec2::new(WINDOW_W * scale, STRIP_HEIGHT * scale),
        );

        let (hover_pos, clicked_pos) = ctx.input(|i| {
            let hp = i.pointer.hover_pos();
            let cp = if i.pointer.primary_clicked() {
                i.pointer.interact_pos()
            } else {
                None
            };
            (hp, cp)
        });

        if let Some(pos) = clicked_pos {
            if let Some(f_hit) = BBCKeyStrip::hit_test(strip_rect, pos) {
                self.trigger_function_key(f_hit, Some(&ctx));
            }
        }

        match self.state {
            GameState::Title => {
                let code = get_landscape_secret_code(self.selected_landscape);
                self.renderer.render_title_screen(
                    &ctx,
                    painter,
                    game_rect,
                    self.selected_landscape,
                    &code,
                    self.turntable_yaw,
                    self.highest_landscape,
                    self.conquered_count,
                    &self.controller.controller_name,
                );
            }
            GameState::SecretCode => {
                let num: i32 = self.landscape_input.parse().unwrap_or(0);
                let hint = get_landscape_secret_code(num);
                self.renderer.render_secret_code_screen(
                    &ctx,
                    painter,
                    game_rect,
                    &self.landscape_input,
                    &self.code_input,
                    self.editing_field,
                    &self.code_error_msg,
                    &hint,
                );
            }
            GameState::Preview => {
                self.renderer.render_preview_screen(&ctx, painter, game_rect, &self.sim);
            }
            GameState::Playing => {
                self.renderer.render_gameplay(&ctx, painter, game_rect, &self.sim, self.paused);
            }
            GameState::Outcome => {
                self.renderer.render_victory_or_gameover(&ctx, painter, game_rect, &self.sim);
            }
            GameState::Lab => {
                self.renderer.render_lab_screen(painter, game_rect, &self.sim, self.lab_obj_type, self.turntable_yaw);
            }
        }

        let mut status_map = HashMap::new();
        status_map.insert("f1", "RESET".to_string());
        status_map.insert("f2", format!("L:{:04}", self.selected_landscape));
        status_map.insert("f3", if self.state == GameState::Lab { "ACTIVE" } else { "OPEN" }.to_string());
        status_map.insert("sound", if self.sound.enabled { "ON" } else { "OFF" }.to_string());
        status_map.insert("fps", if self.authentic_fps { "12.5Hz" } else { "60 FPS" }.to_string());
        status_map.insert("sights", if self.sim.sights_visible { "ON" } else { "OFF" }.to_string());
        status_map.insert("absorb", format!("E:{:02}", self.sim.player_energy));
        status_map.insert("transfer", format!("A:{}", self.sim.player_standing_altitude() as i32));
        status_map.insert("hyperspace", "-3 E".to_string());
        status_map.insert("fullscreen", if self.fullscreen { "ON" } else { "WINDOW" }.to_string());
        status_map.insert("training", if self.training_mode { "ON" } else { "OFF" }.to_string());
        status_map.insert("renderer", if self.renderer.hires_mode { "HI-RES" } else { "BBC 86" }.to_string());

        BBCKeyStrip::draw(painter, strip_rect, &status_map, hover_pos);

        let target_fps = if self.authentic_fps { 13 } else { 60 };
        ctx.request_repaint_after(Duration::from_millis(1000 / target_fps));
    }
}

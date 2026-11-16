//! Interactive 12-Button BBC Micro Red Function Key Strip (`F1` - `F12`).
//!
//! Mirrors `PYTHON/sentinel/key_strip.py` 1-to-1.

use std::collections::HashMap;
use eframe::egui::{self, Align2, Color32, CornerRadius, FontFamily, FontId, Pos2, Rect, Stroke, Vec2};

pub const STRIP_HEIGHT: f32 = 64.0;

#[derive(Copy, Clone, Debug)]
pub struct KeyButtonSpec {
    pub f_index: u8,
    pub f_label: &'static str,
    pub title: &'static str,
    pub status_key: &'static str,
}

pub const BUTTON_SPECS: [KeyButtonSpec; 12] = [
    KeyButtonSpec { f_index: 1,  f_label: "F1",  title: "LAND 0000",   status_key: "f1" },
    KeyButtonSpec { f_index: 2,  f_label: "F2",  title: "SECRET CODE", status_key: "f2" },
    KeyButtonSpec { f_index: 3,  f_label: "F3",  title: "EXP LAB",     status_key: "f3" },
    KeyButtonSpec { f_index: 4,  f_label: "F4",  title: "SOUND",       status_key: "sound" },
    KeyButtonSpec { f_index: 5,  f_label: "F5",  title: "FRAME RATE",  status_key: "fps" },
    KeyButtonSpec { f_index: 6,  f_label: "F6",  title: "SIGHTS",      status_key: "sights" },
    KeyButtonSpec { f_index: 7,  f_label: "F7",  title: "ABSORB (A)",  status_key: "absorb" },
    KeyButtonSpec { f_index: 8,  f_label: "F8",  title: "TRANSFER(Q)", status_key: "transfer" },
    KeyButtonSpec { f_index: 9,  f_label: "F9",  title: "HYPERSP (H)", status_key: "hyperspace" },
    KeyButtonSpec { f_index: 10, f_label: "F10", title: "FULLSCREEN",  status_key: "fullscreen" },
    KeyButtonSpec { f_index: 11, f_label: "F11", title: "TRAINING",    status_key: "training" },
    KeyButtonSpec { f_index: 12, f_label: "F12", title: "RENDERER",    status_key: "renderer" },
];

pub struct BBCKeyStrip;

impl BBCKeyStrip {
    pub fn button_rect(strip_rect: Rect, idx: usize) -> Rect {
        let s = strip_rect.width() / 1024.0;
        let margin_x = 8.0 * s;
        let gap = 4.0 * s;
        let total_w = strip_rect.width() - 2.0 * margin_x;
        let btn_w = (total_w - gap * 11.0) / 12.0;
        let btn_h = strip_rect.height() - 12.0 * s;
        let bx = strip_rect.left() + margin_x + (idx as f32) * (btn_w + gap);
        let by = strip_rect.top() + 6.0 * s;
        Rect::from_min_size(Pos2::new(bx, by), Vec2::new(btn_w, btn_h))
    }

    pub fn hit_test(strip_rect: Rect, pos: Pos2) -> Option<u8> {
        if !strip_rect.contains(pos) {
            return None;
        }
        for (idx, spec) in BUTTON_SPECS.iter().enumerate() {
            if Self::button_rect(strip_rect, idx).contains(pos) {
                return Some(spec.f_index);
            }
        }
        None
    }

    pub fn draw(
        painter: &egui::Painter,
        strip_rect: Rect,
        status_map: &HashMap<&'static str, String>,
        hover_pos: Option<Pos2>,
    ) {
        let s = (strip_rect.width() / 1024.0).max(0.25);
        painter.rect_filled(strip_rect, CornerRadius::ZERO, Color32::from_rgb(28, 26, 24));
        painter.line_segment(
            [
                Pos2::new(strip_rect.left(), strip_rect.top()),
                Pos2::new(strip_rect.right(), strip_rect.top()),
            ],
            Stroke::new((2.0 * s).max(1.0), Color32::from_rgb(110, 98, 82)),
        );

        for (idx, spec) in BUTTON_SPECS.iter().enumerate() {
            let rect = Self::button_rect(strip_rect, idx);
            let hovered = hover_pos.map(|p| rect.contains(p)).unwrap_or(false);
            let base_col = if hovered {
                Color32::from_rgb(218, 52, 34)
            } else {
                Color32::from_rgb(186, 36, 22)
            };
            let top_bevel = if hovered {
                Color32::from_rgb(248, 108, 86)
            } else {
                Color32::from_rgb(225, 76, 56)
            };
            let bot_bevel = Color32::from_rgb(112, 16, 10);

            painter.rect_filled(rect.expand(1.0 * s), CornerRadius::same(4), Color32::from_rgb(12, 10, 10));
            painter.rect_filled(rect, CornerRadius::same(4), base_col);
            painter.line_segment(
                [Pos2::new(rect.left() + 2.0 * s, rect.top() + 1.0 * s), Pos2::new(rect.right() - 2.0 * s, rect.top() + 1.0 * s)],
                Stroke::new((2.0 * s).max(1.0), top_bevel),
            );
            painter.line_segment(
                [Pos2::new(rect.left() + 2.0 * s, rect.bottom() - 2.0 * s), Pos2::new(rect.right() - 2.0 * s, rect.bottom() - 2.0 * s)],
                Stroke::new((2.0 * s).max(1.0), bot_bevel),
            );

            let cx = rect.center().x;
            painter.text(
                Pos2::new(cx, rect.top() + 4.0 * s),
                Align2::CENTER_TOP,
                spec.f_label,
                FontId::new(11.0 * s, FontFamily::Monospace),
                Color32::from_rgb(255, 240, 185),
            );
            if !spec.title.is_empty() {
                painter.text(
                    Pos2::new(cx, rect.top() + 19.0 * s),
                    Align2::CENTER_TOP,
                    spec.title,
                    FontId::new(10.0 * s, FontFamily::Monospace),
                    Color32::WHITE,
                );
            }
            if let Some(sub_val) = status_map.get(spec.status_key) {
                if !sub_val.is_empty() {
                    painter.text(
                        Pos2::new(cx, rect.top() + 33.0 * s),
                        Align2::CENTER_TOP,
                        sub_val,
                        FontId::new(10.0 * s, FontFamily::Monospace),
                        Color32::from_rgb(255, 228, 110),
                    );
                }
            }
        }
    }
}

//! 6502 Fixed-Point Arithmetic, BCD Math, 256-Angle Trigonometry, and 40-Bit LFSR.
//!
//! Mirrors `PYTHON/sentinel/cpu6502_math.py` 1-to-1.

use std::f64::consts::PI;

#[inline]
pub fn wrap_u8(val: i32) -> u8 {
    (val & 0xFF) as u8
}

#[inline]
pub fn wrap_s8(val: i32) -> i32 {
    let v = val & 0xFF;
    if v >= 0x80 {
        v - 0x100
    } else {
        v
    }
}

#[inline]
pub fn wrap_u16(val: i32) -> u16 {
    (val & 0xFFFF) as u16
}

#[inline]
pub fn wrap_s16(val: i32) -> i32 {
    let v = val & 0xFFFF;
    if v >= 0x8000 {
        v - 0x10000
    } else {
        v
    }
}

#[inline]
pub fn is_valid_bcd8(byte_val: u8) -> bool {
    (byte_val & 0x0F) <= 9 && ((byte_val >> 4) & 0x0F) <= 9
}

#[inline]
pub fn int_to_bcd8(val: i32) -> u8 {
    let v = val.clamp(0, 99);
    (((v / 10) << 4) | (v % 10)) as u8
}

#[inline]
pub fn bcd8_to_int(bcd: u8) -> i32 {
    (((bcd >> 4) & 0x0F) * 10 + (bcd & 0x0F)) as i32
}

#[inline]
pub fn int_to_bcd16(landscape_num: i32) -> u16 {
    let n = landscape_num.rem_euclid(10000);
    let hi = int_to_bcd8(n / 100) as u16;
    let lo = int_to_bcd8(n % 100) as u16;
    (hi << 8) | lo
}

#[inline]
pub fn bcd16_to_int(bcd16: u16) -> i32 {
    bcd8_to_int(((bcd16 >> 8) & 0xFF) as u8) * 100 + bcd8_to_int((bcd16 & 0xFF) as u8)
}

#[inline]
pub fn format_landscape_number(landscape_num: i32) -> String {
    format!("{:04}", landscape_num.rem_euclid(10000))
}

#[inline]
pub fn adc_bcd16(a_bcd16: u16, b_bcd16: u16) -> u16 {
    let total = bcd16_to_int(a_bcd16) + bcd16_to_int(b_bcd16);
    int_to_bcd16(total % 10000)
}

/// Return sin(angle) for a 256-unit circle angle (supports fractional interpolation).
#[inline]
pub fn sin_angle(angle_256: f64) -> f64 {
    let a = angle_256.rem_euclid(256.0);
    let idx = (a.floor() as usize) & 0xFF;
    let frac = a - (idx as f64);
    let s0 = (idx as f64 * 2.0 * PI / 256.0).sin();
    if frac == 0.0 {
        return s0;
    }
    let nxt = (idx + 1) & 0xFF;
    let s1 = (nxt as f64 * 2.0 * PI / 256.0).sin();
    s0 * (1.0 - frac) + s1 * frac
}

/// Return cos(angle) for a 256-unit circle angle (supports fractional interpolation).
#[inline]
pub fn cos_angle(angle_256: f64) -> f64 {
    let a = angle_256.rem_euclid(256.0);
    let idx = (a.floor() as usize) & 0xFF;
    let frac = a - (idx as f64);
    let c0 = (idx as f64 * 2.0 * PI / 256.0).cos();
    if frac == 0.0 {
        return c0;
    }
    let nxt = (idx + 1) & 0xFF;
    let c1 = (nxt as f64 * 2.0 * PI / 256.0).cos();
    c0 * (1.0 - frac) + c1 * frac
}

/// Shortest signed angular difference `(target - source)` on the 256-unit circle in `[-128.0, +128.0)`.
#[inline]
pub fn angle_diff_s8(target_yaw: f64, source_yaw: f64) -> f64 {
    let mut diff = (target_yaw - source_yaw).rem_euclid(256.0);
    if diff >= 128.0 {
        diff -= 256.0;
    }
    diff
}

/// Convert a world vector `(dx, dz)` into a 256-unit yaw angle in `[0, 256)`.
#[inline]
pub fn atan2_256(dx: f64, dz: f64) -> f64 {
    let rad = dx.atan2(dz);
    (rad * 256.0 / (2.0 * PI)).rem_euclid(256.0)
}

/// Geoff Crammond's 40-bit Linear Feedback Shift Register (`seedNumberLFSR`).
#[derive(Clone, Debug)]
pub struct SeedLFSR {
    pub bytes: [u8; 5],
}

impl SeedLFSR {
    pub fn new(landscape_num: i32) -> Self {
        let mut lfsr = Self {
            bytes: [0, 0, 1, 0, 0],
        };
        lfsr.initialise_seeds(landscape_num);
        lfsr
    }

    pub fn initialise_seeds(&mut self, landscape_num: i32) {
        let bcd16 = int_to_bcd16(landscape_num);
        self.bytes[0] = (bcd16 & 0xFF) as u8;
        self.bytes[1] = ((bcd16 >> 8) & 0xFF) as u8;
        self.bytes[2] = 0x01;
        self.bytes[3] = 0x00;
        self.bytes[4] = 0x00;
    }

    #[inline]
    pub fn step_bit(&mut self) -> u8 {
        let bit20 = (self.bytes[2] >> 4) & 1;
        let bit33 = (self.bytes[4] >> 1) & 1;
        let feedback = bit20 ^ bit33;

        let mut c = feedback;
        for i in 0..5 {
            let nxt_c = (self.bytes[i] >> 7) & 1;
            self.bytes[i] = (self.bytes[i] << 1) | c;
            c = nxt_c;
        }
        feedback
    }

    pub fn get_next_seed_number(&mut self) -> u8 {
        for _ in 0..8 {
            self.step_bit();
        }
        self.bytes[4]
    }

    pub fn get_next_seed_0_to_22(&mut self) -> i32 {
        let s = self.get_next_seed_number();
        ((s & 0x07) + ((s >> 3) & 0x0F)) as i32
    }

    pub fn get_next_seed_0_to_30(&mut self) -> i32 {
        let s = self.get_next_seed_number();
        ((s & 0x0F) + ((s >> 4) & 0x0F)) as i32
    }

    pub fn get_next_seed_as_bcd(&mut self) -> u8 {
        for _ in 0..64 {
            let s = self.get_next_seed_number();
            let lo = s & 0x0F;
            let hi = (s >> 4) & 0x0F;
            if lo <= 9 && hi <= 9 {
                return s;
            }
        }
        let s = self.get_next_seed_number();
        (((s >> 4) % 10) << 4) | ((s & 0x0F) % 10)
    }
}

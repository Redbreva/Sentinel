"""
6502 Fixed-Point Arithmetic, BCD Math, 256-Angle Trigonometry, and 40-Bit LFSR.

Mirrors the core mathematical primitives of Geoff Crammond's 1986 BBC Micro
6502 assembly engine for The Sentinel (documented at thesentinel.bbcelite.com):
  - u8 / s8 / u16 / s16 wrapping and two's-complement conversions
  - 6502 Decimal-mode (BCD) 4-digit landscape numbers (0000 to 9999) and 8-digit Secret Codes
  - 256-unit binary angle circle (0=North/+Z, 64=East/+X, 128=South/-Z, 192=West/-X)
  - SeedLFSR: Authentic 40-bit Linear Feedback Shift Register (seedNumberLFSR[0..4])
"""

from __future__ import annotations
import math
from typing import List, Tuple


# ============================================================================
# 1. 6502 8-Bit & 16-Bit Two's Complement Primitives
# ============================================================================

def u8(val: int) -> int:
    """Wrap integer to unsigned 8-bit [0..255]."""
    return int(val) & 0xFF


def s8(val: int) -> int:
    """Interpret integer as signed 8-bit [-128..127]."""
    v = int(val) & 0xFF
    return v - 0x100 if v >= 0x80 else v


def u16(val: int) -> int:
    """Wrap integer to unsigned 16-bit [0..65535]."""
    return int(val) & 0xFFFF


def s16(val: int) -> int:
    """Interpret integer as signed 16-bit [-32768..32767]."""
    v = int(val) & 0xFFFF
    return v - 0x10000 if v >= 0x8000 else v


def split_u16(val: int) -> Tuple[int, int]:
    """Return (lo_byte, hi_byte) of a 16-bit value."""
    v = u16(val)
    return (v & 0xFF, (v >> 8) & 0xFF)


def make_u16(lo: int, hi: int) -> int:
    """Combine (lo_byte, hi_byte) into an unsigned 16-bit value."""
    return ((hi & 0xFF) << 8) | (lo & 0xFF)


def adc8(a: int, b: int, carry: int = 0) -> Tuple[int, int, bool, bool]:
    """
    6502 8-bit ADC (Add with Carry) in binary mode.
    Returns (result_u8, carry_out, zero_flag, overflow_flag).
    """
    a8 = u8(a)
    b8 = u8(b)
    c = 1 if carry else 0
    total = a8 + b8 + c
    res = total & 0xFF
    carry_out = 1 if total > 0xFF else 0
    overflow = bool((~(a8 ^ b8) & (a8 ^ res)) & 0x80)
    return res, carry_out, (res == 0), overflow


def sbc8(a: int, b: int, carry: int = 1) -> Tuple[int, int, bool, bool]:
    """
    6502 8-bit SBC (Subtract with Carry) in binary mode.
    Returns (result_u8, carry_out, zero_flag, overflow_flag).
    """
    return adc8(a, (~u8(b)) & 0xFF, carry)


def asl8(val: int) -> Tuple[int, int]:
    """6502 ASL: Shift left 1 bit, returning (result_u8, carry_out)."""
    v = u8(val)
    return (v << 1) & 0xFF, (v >> 7) & 1


def lsr8(val: int) -> Tuple[int, int]:
    """6502 LSR: Logical shift right 1 bit, returning (result_u8, carry_out)."""
    v = u8(val)
    return (v >> 1) & 0xFF, v & 1


def rol8(val: int, carry_in: int) -> Tuple[int, int]:
    """6502 ROL: Rotate left 1 bit through carry, returning (result_u8, carry_out)."""
    v = u8(val)
    c_in = 1 if carry_in else 0
    return ((v << 1) | c_in) & 0xFF, (v >> 7) & 1


def ror8(val: int, carry_in: int) -> Tuple[int, int]:
    """6502 ROR: Rotate right 1 bit through carry, returning (result_u8, carry_out)."""
    v = u8(val)
    c_in = 0x80 if carry_in else 0
    return ((v >> 1) | c_in) & 0xFF, v & 1


# ============================================================================
# 2. 6502 Binary-Coded Decimal (BCD) Landscape & Secret Code Helpers
# ============================================================================

def is_valid_bcd8(byte_val: int) -> bool:
    """Return True if an 8-bit byte contains valid BCD digits (0x00..0x99)."""
    b = u8(byte_val)
    return (b & 0x0F) <= 9 and ((b >> 4) & 0x0F) <= 9


def int_to_bcd8(val: int) -> int:
    """Convert integer 0..99 into a packed BCD byte (e.g., 42 -> 0x42)."""
    v = max(0, min(99, int(val)))
    return ((v // 10) << 4) | (v % 10)


def bcd8_to_int(bcd: int) -> int:
    """Convert a packed BCD byte (e.g., 0x42) into integer 0..99."""
    b = u8(bcd)
    return ((b >> 4) & 0x0F) * 10 + (b & 0x0F)


def int_to_bcd16(landscape_num: int) -> int:
    """
    Convert an integer landscape number (0..9999) into 16-bit packed BCD
    (e.g., 1234 -> 0x1234).
    """
    n = int(landscape_num) % 10000
    hi = int_to_bcd8(n // 100)
    lo = int_to_bcd8(n % 100)
    return (hi << 8) | lo


def bcd16_to_int(bcd16: int) -> int:
    """Convert a 16-bit packed BCD landscape number (0x0000..0x9999) to int (0..9999)."""
    v = u16(bcd16)
    return bcd8_to_int((v >> 8) & 0xFF) * 100 + bcd8_to_int(v & 0xFF)


def format_landscape_number(landscape_num: int) -> str:
    """Format an integer landscape number (0..9999) as a 4-digit string '0000'..'9999'."""
    return f"{int(landscape_num) % 10000:04d}"


def adc_bcd8(a_bcd: int, b_bcd: int, carry: int = 0) -> Tuple[int, int]:
    """6502 SED-mode 8-bit BCD addition. Returns (bcd_result_u8, carry_out)."""
    val = bcd8_to_int(a_bcd) + bcd8_to_int(b_bcd) + (1 if carry else 0)
    carry_out = 1 if val >= 100 else 0
    return int_to_bcd8(val % 100), carry_out


def adc_bcd16(a_bcd16: int, b_bcd16: int) -> int:
    """
    6502 SED-mode 16-bit BCD addition for advancing the landscape number
    by the player's remaining energy (wrapping at 9999 -> 0000).
    """
    total = bcd16_to_int(a_bcd16) + bcd16_to_int(b_bcd16)
    return int_to_bcd16(total % 10000)


# ============================================================================
# 3. 256-Unit Binary Angle Trigonometry (sinAngle / cosAngle)
# ============================================================================
# In The Sentinel, a full 360-degree circle is divided into 256 yaw units
# (0..255), where each step is 1.40625 degrees:
#   0   = North (+Z)
#   64  = East  (+X)
#   128 = South (-Z)
#   192 = West  (-X)

SIN_TABLE_256: List[float] = [
    math.sin(i * 2.0 * math.pi / 256.0) for i in range(256)
]
COS_TABLE_256: List[float] = [
    math.cos(i * 2.0 * math.pi / 256.0) for i in range(256)
]


def sin_angle(angle_256: float) -> float:
    """Return sin(angle) for a 256-unit circle angle (supports fractional interpolation)."""
    a = float(angle_256) % 256.0
    idx = int(a) & 0xFF
    frac = a - int(a)
    if frac == 0.0:
        return SIN_TABLE_256[idx]
    nxt = (idx + 1) & 0xFF
    return SIN_TABLE_256[idx] * (1.0 - frac) + SIN_TABLE_256[nxt] * frac


def cos_angle(angle_256: float) -> float:
    """Return cos(angle) for a 256-unit circle angle (supports fractional interpolation)."""
    a = float(angle_256) % 256.0
    idx = int(a) & 0xFF
    frac = a - int(a)
    if frac == 0.0:
        return COS_TABLE_256[idx]
    nxt = (idx + 1) & 0xFF
    return COS_TABLE_256[idx] * (1.0 - frac) + COS_TABLE_256[nxt] * frac


def angle_diff_s8(target_yaw: float, source_yaw: float) -> float:
    """
    Compute the shortest signed angular difference (target - source) on the
    256-unit circle, in the range [-128.0, +128.0).
    """
    diff = (float(target_yaw) - float(source_yaw)) % 256.0
    if diff >= 128.0:
        diff -= 256.0
    return diff


def atan2_256(dx: float, dz: float) -> float:
    """
    Convert a world vector (dx, dz) into a 256-unit yaw angle in [0, 256),
    where (0, +1) -> 0 (North) and (+1, 0) -> 64 (East).
    """
    rad = math.atan2(dx, dz)
    ang = (rad * 256.0 / (2.0 * math.pi)) % 256.0
    return ang


# ============================================================================
# 4. Authentic 40-Bit Linear Feedback Shift Register (seedNumberLFSR)
# ============================================================================

class SeedLFSR:
    """
    Geoff Crammond's 40-bit Linear Feedback Shift Register (`seedNumberLFSR`)
    used in The Sentinel to deterministically generate all 10,000 landscapes,
    enemy placements, tree placements, and 8-digit BCD secret codes.

    Memory layout (5 bytes = 40 bits):
      bytes[0] = bits  0..7   (seeded with low BCD byte of landscape number)
      bytes[1] = bits  8..15  (seeded with high BCD byte of landscape number)
      bytes[2] = bits 16..23  (seeded with 0x01 so landscape 0000 is non-zero)
      bytes[3] = bits 24..31  (seeded with 0x00)
      bytes[4] = bits 32..39  (seeded with 0x00; returned by GetNextSeedNumber)

    Feedback polynomial (GetNextSeedNumber in the 6502 original):
      On each of the 8 bit-shifts per call:
        feedback = bit(33) XOR bit(20)
                 = ((bytes[4] >> 1) & 1) ^ ((bytes[2] >> 4) & 1)
      The 40-bit register shifts left by 1 bit and `feedback` enters bit 0.
      After 8 shifts, `bytes[4]` holds the newly generated 8-bit pseudo-random byte.
    """

    def __init__(self, landscape_num: int = 0) -> None:
        self.bytes: List[int] = [0, 0, 1, 0, 0]
        self.initialise_seeds(landscape_num)

    def initialise_seeds(self, landscape_num: int) -> None:
        """
        Seed the 40-bit LFSR with a 4-digit landscape number (0..9999),
        converting it to 16-bit packed BCD and setting byte 2 to 0x01.
        Matches `InitialiseSeeds` in The Sentinel 6502 disassembly.
        """
        bcd16 = int_to_bcd16(landscape_num)
        self.bytes[0] = bcd16 & 0xFF          # Lower 2 BCD digits (e.g. 0x00..0x99)
        self.bytes[1] = (bcd16 >> 8) & 0xFF   # Upper 2 BCD digits (e.g. 0x00..0x99)
        self.bytes[2] = 0x01                  # Bit 16 forced to 1
        self.bytes[3] = 0x00
        self.bytes[4] = 0x00

    def clone(self) -> "SeedLFSR":
        """Return a deep copy of the current LFSR state."""
        copy_lfsr = SeedLFSR(0)
        copy_lfsr.bytes = list(self.bytes)
        return copy_lfsr

    def step_bit(self) -> int:
        """
        Shift the 40-bit LFSR left by 1 bit, inserting (bit 33 XOR bit 20) at bit 0.
        Returns the feedback bit (0 or 1).
        """
        # In the 6502 code (GetNextSeedNumber):
        #   LDA seedNumberLFSR+2  (bits 16..23)
        #   lsr a; lsr a; lsr a; lsr a  (bit 20 in bit 0)
        #   EOR seedNumberLFSR+4  (actually bit 33 after/before shift: in 6502:
        #     LDA seedNumberLFSR+2; EOR seedNumberLFSR+4; ... )
        # Exact tap positions from Mark Moxon's disassembly of GetNextSeedNumber:
        #   Bit 20 (bit 4 of seedNumberLFSR+2) XOR Bit 33 (bit 1 of seedNumberLFSR+4)
        bit20 = (self.bytes[2] >> 4) & 1
        bit33 = (self.bytes[4] >> 1) & 1
        feedback = bit20 ^ bit33

        # 40-bit ROL across bytes[0..4]
        c = feedback
        for i in range(5):
            nxt_c = (self.bytes[i] >> 7) & 1
            self.bytes[i] = ((self.bytes[i] << 1) | c) & 0xFF
            c = nxt_c
        return feedback

    def get_next_seed_number(self) -> int:
        """
        Shift the 40-bit LFSR 8 times and return `seedNumberLFSR[4]` (0..255).
        Matches `GetNextSeedNumber` in the 6502 assembly.
        """
        for _ in range(8):
            self.step_bit()
        return self.bytes[4]

    def get_next_seed_0_to_22(self) -> int:
        """
        Generate a pseudo-random integer in [0..22] by summing bits 0..2 (0..7)
        and bits 3..6 (0..15) of the next seed number.
        Matches `GetNextSeed0To22` in the 6502 assembly.
        """
        s = self.get_next_seed_number()
        return (s & 0x07) + ((s >> 3) & 0x0F)

    def get_next_seed_0_to_30(self) -> int:
        """
        Generate a pseudo-random integer in [0..30] by summing the low nibble (0..15)
        and high nibble (0..15) of the next seed number: valid tile index on 31x31 grid.
        Matches `GetNextSeed0To30` in the 6502 assembly.
        """
        s = self.get_next_seed_number()
        return (s & 0x0F) + ((s >> 4) & 0x0F)

    def get_next_seed_as_bcd(self) -> int:
        """
        Generate a valid packed BCD byte (0x00..0x99) by pulling seed numbers
        until both nibbles are in 0..9, or reducing nibbles modulo 10.
        Matches `GetNextSeedAsBCD` in the 6502 assembly.
        """
        for _ in range(64):
            s = self.get_next_seed_number()
            lo = s & 0x0F
            hi = (s >> 4) & 0x0F
            if lo <= 9 and hi <= 9:
                return s
        # Fallback if 64 draws all had hex nibbles A..F
        s = self.get_next_seed_number()
        return (((s >> 4) % 10) << 4) | ((s & 0x0F) % 10)

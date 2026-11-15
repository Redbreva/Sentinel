"""
Dual-Mode Procedural Sound System for Acornsoft THE SENTINEL (1986).

Provides two complete, automatically switched sound banks:
  1. Authentic 1986 BBC Micro SN76489 Bank (`modern_mode = False`, BBC 86 mode):
     - Raw 4-channel square waves and 15-bit LFSR shift-register noise matching
       the original BBC Model B hardware.
  2. Modern Hi-Res Ambient & Polyphonic Synth Bank (`modern_mode = True`, Hi-Res mode):
     - Warm sine/triangle harmonics, smooth raised-cosine attack/release envelopes
       (zero clicks or harsh square-wave buzz), subtle sub-bass radar pulses for
       enemy rotation steps, and lush polyphonic chords for transfers and absorption.
"""

from __future__ import annotations
import array
import math
from typing import Dict, List, Optional, Sequence, Tuple
import pygame


SAMPLE_RATE: int = 22050


class SentinelSound:
    """Synthesises and plays both 1986 BBC SN76489 and Modern Hi-Res sound banks."""

    def __init__(self, enabled: bool = True, modern_mode: bool = False) -> None:
        self.enabled: bool = enabled
        self.modern_mode: bool = modern_mode
        self.available: bool = False
        self._sounds_bbc: Dict[str, Optional[pygame.mixer.Sound]] = {}
        self._sounds_modern: Dict[str, Optional[pygame.mixer.Sound]] = {}
        self._init_mixer()

    def _init_mixer(self) -> None:
        try:
            if not pygame.mixer.get_init():
                pygame.mixer.init(frequency=SAMPLE_RATE, size=-16, channels=1, buffer=512)
            self.available = True
            self._build_bbc_sound_bank()
            self._build_modern_sound_bank()
        except Exception:
            self.available = False

    # ------------------------------------------------------------------------
    # 1. Authentic 1986 BBC Micro SN76489 Square-Wave + LFSR Noise Generator
    # ------------------------------------------------------------------------

    def _make_bbc_sequence(
        self,
        notes: List[Tuple[float, float, float]],
        volume: float = 0.26,
    ) -> Optional[pygame.mixer.Sound]:
        if not self.available:
            return None
        samples = array.array("h")
        lfsr = 0x4000
        phase = 0.0

        for freq, dur, noise_mix in notes:
            num_samples = max(1, int(SAMPLE_RATE * dur))
            for i in range(num_samples):
                env = 1.0 - 0.35 * (i / float(num_samples))
                sq = 0.0
                if freq > 0.0:
                    phase = (phase + freq / float(SAMPLE_RATE)) % 1.0
                    sq = 1.0 if phase < 0.5 else -1.0

                if (i & 3) == 0:
                    bit = ((lfsr >> 0) ^ (lfsr >> 1)) & 1
                    lfsr = (lfsr >> 1) | (bit << 14)
                nz = 1.0 if (lfsr & 1) else -1.0

                val = ((1.0 - noise_mix) * sq + noise_mix * nz) * volume * env
                pcm = max(-32000, min(32000, int(val * 32000)))
                samples.append(pcm)

        try:
            return pygame.mixer.Sound(buffer=samples.tobytes())
        except Exception:
            return None

    def _build_bbc_sound_bank(self) -> None:
        self._sounds_bbc["enemy_step"] = self._make_bbc_sequence(
            [(110.0, 0.032, 0.35), (75.0, 0.025, 0.50)], volume=0.16
        )
        self._sounds_bbc["sights_on"] = self._make_bbc_sequence(
            [(880.0, 0.035, 0.0), (1320.0, 0.045, 0.0)], volume=0.20
        )
        self._sounds_bbc["sights_off"] = self._make_bbc_sequence(
            [(1320.0, 0.035, 0.0), (880.0, 0.045, 0.0)], volume=0.18
        )
        self._sounds_bbc["u_turn"] = self._make_bbc_sequence(
            [(440.0, 0.04, 0.1), (660.0, 0.05, 0.1)], volume=0.22
        )
        self._sounds_bbc["absorb"] = self._make_bbc_sequence(
            [(260.0 + i * 55.0, 0.024, 0.25) for i in range(10)], volume=0.25
        )
        self._sounds_bbc["create"] = self._make_bbc_sequence(
            [(780.0 - i * 48.0, 0.024, 0.25) for i in range(10)], volume=0.25
        )
        self._sounds_bbc["transfer"] = self._make_bbc_sequence(
            [(523.25, 0.06, 0.05), (659.25, 0.06, 0.05), (783.99, 0.08, 0.05), (1046.5, 0.12, 0.05)],
            volume=0.26,
        )
        self._sounds_bbc["hyperspace"] = self._make_bbc_sequence(
            [(920.0 - i * 42.0, 0.028, 0.45) for i in range(16)], volume=0.28
        )
        self._sounds_bbc["meanie"] = self._make_bbc_sequence(
            [(980.0, 0.05, 0.15), (620.0, 0.05, 0.15), (980.0, 0.05, 0.15), (620.0, 0.06, 0.15)],
            volume=0.24,
        )
        self._sounds_bbc["meanie_step"] = self._make_bbc_sequence(
            [(740.0, 0.03, 0.20), (540.0, 0.03, 0.20)], volume=0.20
        )
        self._sounds_bbc["drain"] = self._make_bbc_sequence(
            [(310.0, 0.08, 0.40), (195.0, 0.10, 0.45), (310.0, 0.08, 0.40)], volume=0.28
        )
        self._sounds_bbc["error"] = self._make_bbc_sequence(
            [(145.0, 0.09, 0.20), (110.0, 0.11, 0.25)], volume=0.22
        )
        self._sounds_bbc["victory"] = self._make_bbc_sequence(
            [
                (523.25, 0.10, 0.0),
                (659.25, 0.10, 0.0),
                (783.99, 0.10, 0.0),
                (1046.50, 0.16, 0.0),
                (783.99, 0.10, 0.0),
                (1046.50, 0.30, 0.0),
            ],
            volume=0.28,
        )
        self._sounds_bbc["game_over"] = self._make_bbc_sequence(
            [
                (293.66, 0.16, 0.30),
                (246.94, 0.16, 0.35),
                (196.00, 0.18, 0.40),
                (146.83, 0.22, 0.45),
                (98.00, 0.38, 0.55),
            ],
            volume=0.28,
        )

    # ------------------------------------------------------------------------
    # 2. Modern Warm Polyphonic Synth & Ambient Sound Generator (Hi-Res Mode)
    # ------------------------------------------------------------------------

    def _make_modern_chords(
        self,
        segments: Sequence[Tuple[Sequence[float], float, float]],
        volume: float = 0.18,
        warmth: float = 0.25,
    ) -> Optional[pygame.mixer.Sound]:
        """
        Synthesise smooth polyphonic chords with raised-cosine attack/release
        and soft 2nd-harmonic warmth (zero square-wave buzz or clicks).
        Each segment is `(chord_freqs_hz, duration_sec, glide_ratio)`.
        """
        if not self.available:
            return None
        samples = array.array("h")
        two_pi = 2.0 * math.pi

        for freqs, dur, glide in segments:
            num_samples = max(1, int(SAMPLE_RATE * dur))
            attack_samples = max(1, min(num_samples // 3, int(SAMPLE_RATE * 0.018)))
            release_samples = max(1, min(num_samples // 2, int(SAMPLE_RATE * 0.045)))
            n_voices = max(1, len(freqs))

            for i in range(num_samples):
                t = i / float(SAMPLE_RATE)
                frac = i / float(num_samples)

                # Smooth raised-cosine attack + exponential decay + smooth release
                if i < attack_samples:
                    env = 0.5 * (1.0 - math.cos(math.pi * i / float(attack_samples)))
                elif i > num_samples - release_samples:
                    rem = num_samples - i
                    env = 0.5 * (1.0 - math.cos(math.pi * rem / float(release_samples)))
                else:
                    env = 1.0
                env *= math.exp(-1.6 * frac)

                # Sum warm fundamental + soft octave/fifth overtone
                sig = 0.0
                for f0 in freqs:
                    if f0 <= 0.0:
                        continue
                    f_inst = f0 * (1.0 + (glide - 1.0) * frac)
                    ph = two_pi * f_inst * t
                    sig += math.sin(ph) + warmth * math.sin(2.0 * ph) * 0.5
                sig /= float(n_voices * (1.0 + warmth * 0.5))

                pcm = max(-32000, min(32000, int(sig * volume * env * 32000)))
                samples.append(pcm)

        try:
            return pygame.mixer.Sound(buffer=samples.tobytes())
        except Exception:
            return None

    def _build_modern_sound_bank(self) -> None:
        # 1. Enemy rotation step: whisper-quiet, deep warm sub-bass heartbeat pulse
        self._sounds_modern["enemy_step"] = self._make_modern_chords(
            [([62.0, 93.0], 0.085, 0.82)], volume=0.065, warmth=0.15
        )
        # 2. Sights toggle: soft glassy harmonic bell chime
        self._sounds_modern["sights_on"] = self._make_modern_chords(
            [([523.25, 783.99], 0.055, 1.0), ([659.25, 1046.50], 0.085, 1.0)],
            volume=0.13,
            warmth=0.20,
        )
        self._sounds_modern["sights_off"] = self._make_modern_chords(
            [([659.25, 1046.50], 0.055, 1.0), ([523.25, 783.99], 0.085, 1.0)],
            volume=0.12,
            warmth=0.20,
        )
        # 3. U-Turn: smooth warm low-mid fifth swell
        self._sounds_modern["u_turn"] = self._make_modern_chords(
            [([220.0, 330.0], 0.07, 1.15), ([293.66, 440.0], 0.09, 1.0)],
            volume=0.14,
            warmth=0.25,
        )
        # 4. Absorb: warm ascending pentatonic crystal shimmer
        pentatonic_up = [261.63, 293.66, 329.63, 392.00, 440.00, 523.25, 659.25]
        self._sounds_modern["absorb"] = self._make_modern_chords(
            [([f, f * 1.5], 0.042, 1.02) for f in pentatonic_up],
            volume=0.16,
            warmth=0.20,
        )
        # 5. Create: warm descending synth pad materialization
        pentatonic_dn = [523.25, 440.00, 392.00, 329.63, 293.66, 261.63]
        self._sounds_modern["create"] = self._make_modern_chords(
            [([f, f * 1.25], 0.046, 0.98) for f in pentatonic_dn],
            volume=0.16,
            warmth=0.30,
        )
        # 6. Transfer Consciousness (Q): lush polyphonic major-9th pad swell
        self._sounds_modern["transfer"] = self._make_modern_chords(
            [
                ([261.63, 392.00, 493.88], 0.09, 1.0),
                ([293.66, 440.00, 587.33, 659.25], 0.18, 1.01),
            ],
            volume=0.18,
            warmth=0.25,
        )
        # 7. Hyperspace (H): deep cinematic bass glide + harmonic fifth
        self._sounds_modern["hyperspace"] = self._make_modern_chords(
            [
                ([220.0, 330.0, 440.0], 0.14, 0.65),
                ([146.83, 220.0, 293.66], 0.18, 0.60),
                ([98.0, 147.0, 196.0], 0.22, 0.85),
            ],
            volume=0.20,
            warmth=0.30,
        )
        # 8. Meanie alert & spin: subtle, muted sonar ping
        self._sounds_modern["meanie"] = self._make_modern_chords(
            [([329.63, 493.88], 0.08, 0.96), ([293.66, 440.0], 0.10, 0.96)],
            volume=0.13,
            warmth=0.15,
        )
        self._sounds_modern["meanie_step"] = self._make_modern_chords(
            [([293.66, 440.0], 0.055, 0.95)],
            volume=0.09,
            warmth=0.15,
        )
        # 9. Energy drain: deep low-register warm pulse
        self._sounds_modern["drain"] = self._make_modern_chords(
            [([98.0, 146.83, 196.0], 0.14, 0.92), ([87.31, 130.81, 174.61], 0.16, 0.92)],
            volume=0.17,
            warmth=0.25,
        )
        # 10. Error / Invalid target: gentle muted marimba tap
        self._sounds_modern["error"] = self._make_modern_chords(
            [([174.61, 261.63], 0.075, 0.88), ([146.83, 220.0], 0.095, 0.88)],
            volume=0.12,
            warmth=0.15,
        )
        # 11. Victory: rich 4-voice polyphonic warm synth fanfare
        self._sounds_modern["victory"] = self._make_modern_chords(
            [
                ([261.63, 329.63, 392.00], 0.12, 1.0),
                ([329.63, 392.00, 523.25], 0.12, 1.0),
                ([392.00, 493.88, 587.33], 0.14, 1.0),
                ([261.63, 392.00, 523.25, 659.25], 0.36, 1.0),
            ],
            volume=0.20,
            warmth=0.30,
        )
        # 12. Game Over: deep atmospheric minor chord fade
        self._sounds_modern["game_over"] = self._make_modern_chords(
            [
                ([220.00, 261.63, 329.63], 0.20, 0.98),
                ([196.00, 246.94, 293.66], 0.22, 0.98),
                ([146.83, 220.00, 261.63], 0.26, 0.96),
                ([110.00, 164.81, 220.00], 0.45, 0.94),
            ],
            volume=0.19,
            warmth=0.30,
        )

    def toggle(self) -> bool:
        self.enabled = not self.enabled
        return self.enabled

    def play(self, name: str) -> None:
        if not self.enabled or not self.available:
            return
        bank = self._sounds_modern if self.modern_mode else self._sounds_bbc
        snd = bank.get(name)
        if snd is not None:
            try:
                snd.play()
            except Exception:
                pass

    def flush_events(self, events: List[str]) -> None:
        """Play and clear all queued sound event names from `SentinelGameplay`."""
        while events:
            ev = events.pop(0)
            self.play(ev)

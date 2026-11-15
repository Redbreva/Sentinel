"""
Procedural BBC Micro SN76489 4-Channel Sound Synthesiser for The Sentinel (1986).

Generates authentic 16-bit PCM square-wave and shift-register noise buffers
on the fly (with graceful headless fallback when running unit tests without an
audio device).
"""

from __future__ import annotations
import array
import math
from typing import Dict, List, Optional
import pygame


SAMPLE_RATE: int = 22050


class SentinelSound:
    """Synthesises and plays all BBC Micro SN76489 sound effects for The Sentinel."""

    def __init__(self, enabled: bool = True) -> None:
        self.enabled: bool = enabled
        self.available: bool = False
        self._sounds: Dict[str, pygame.mixer.Sound] = {}
        self._init_mixer()

    def _init_mixer(self) -> None:
        try:
            if not pygame.mixer.get_init():
                pygame.mixer.init(frequency=SAMPLE_RATE, size=-16, channels=1, buffer=512)
            self.available = True
            self._build_sound_bank()
        except Exception:
            self.available = False

    def _make_tone_sequence(
        self,
        notes: List[ tuple ],
        volume: float = 0.28,
    ) -> Optional[pygame.mixer.Sound]:
        """
        Build a `pygame.mixer.Sound` from a list of `(freq_hz, duration_sec, noise_mix)` tuples
        using a BBC SN76489 square-wave + LFSR noise generator.
        """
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

                # Step 15-bit SN76489 noise LFSR periodically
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

    def _build_sound_bank(self) -> None:
        # 1. Enemy rotation tick (the iconic atmospheric heartbeat of The Sentinel)
        self._sounds["enemy_step"] = self._make_tone_sequence(
            [(110.0, 0.032, 0.35), (75.0, 0.025, 0.50)], volume=0.18
        )
        # 2. Sights toggle
        self._sounds["sights_on"] = self._make_tone_sequence(
            [(880.0, 0.035, 0.0), (1320.0, 0.045, 0.0)], volume=0.22
        )
        self._sounds["sights_off"] = self._make_tone_sequence(
            [(1320.0, 0.035, 0.0), (880.0, 0.045, 0.0)], volume=0.20
        )
        # 3. U-Turn 180 flip
        self._sounds["u_turn"] = self._make_tone_sequence(
            [(440.0, 0.04, 0.1), (660.0, 0.05, 0.1)], volume=0.24
        )
        # 4. Absorb object (ascending dither energy sweep)
        absorb_notes = [
            (260.0 + i * 55.0, 0.024, 0.25) for i in range(10)
        ]
        self._sounds["absorb"] = self._make_tone_sequence(absorb_notes, volume=0.28)
        # 5. Create object (descending materialisation sweep)
        create_notes = [
            (780.0 - i * 48.0, 0.024, 0.25) for i in range(10)
        ]
        self._sounds["create"] = self._make_tone_sequence(create_notes, volume=0.28)
        # 6. Consciousness transfer (Q)
        self._sounds["transfer"] = self._make_tone_sequence(
            [(523.25, 0.06, 0.05), (659.25, 0.06, 0.05), (783.99, 0.08, 0.05), (1046.5, 0.12, 0.05)],
            volume=0.30,
        )
        # 7. Hyperspace (H)
        hyper_notes = [
            (920.0 - i * 42.0, 0.028, 0.45) for i in range(16)
        ]
        self._sounds["hyperspace"] = self._make_tone_sequence(hyper_notes, volume=0.32)
        # 8. Meanie alert & spin
        self._sounds["meanie"] = self._make_tone_sequence(
            [(980.0, 0.05, 0.15), (620.0, 0.05, 0.15), (980.0, 0.05, 0.15), (620.0, 0.06, 0.15)],
            volume=0.28,
        )
        self._sounds["meanie_step"] = self._make_tone_sequence(
            [(740.0, 0.03, 0.20), (540.0, 0.03, 0.20)],
            volume=0.22,
        )
        # 9. Energy drain klaxon
        self._sounds["drain"] = self._make_tone_sequence(
            [(310.0, 0.08, 0.40), (195.0, 0.10, 0.45), (310.0, 0.08, 0.40)],
            volume=0.34,
        )
        # 10. Error / Invalid target buzz
        self._sounds["error"] = self._make_tone_sequence(
            [(145.0, 0.09, 0.20), (110.0, 0.11, 0.25)],
            volume=0.25,
        )
        # 11. Victory fanfare
        self._sounds["victory"] = self._make_tone_sequence(
            [
                (523.25, 0.10, 0.0),
                (659.25, 0.10, 0.0),
                (783.99, 0.10, 0.0),
                (1046.50, 0.16, 0.0),
                (783.99, 0.10, 0.0),
                (1046.50, 0.30, 0.0),
            ],
            volume=0.32,
        )
        # 12. Game Over absorption drone
        self._sounds["game_over"] = self._make_tone_sequence(
            [
                (293.66, 0.16, 0.30),
                (246.94, 0.16, 0.35),
                (196.00, 0.18, 0.40),
                (146.83, 0.22, 0.45),
                (98.00, 0.38, 0.55),
            ],
            volume=0.34,
        )

    def toggle(self) -> bool:
        self.enabled = not self.enabled
        return self.enabled

    def play(self, name: str) -> None:
        if not self.enabled or not self.available:
            return
        snd = self._sounds.get(name)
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

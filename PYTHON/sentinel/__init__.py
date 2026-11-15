"""
Acornsoft THE SENTINEL (BBC Micro Model B, 1986) — Native macOS Python Conversion.

Faithful recreation of Geoff Crammond's 1986 3D strategy classic, featuring:
- Authentic 40-bit LFSR and 11-step procedural generation of all 10,000 landscapes (0000-9999)
- Ray-casting Line-of-Sight (FollowGazeVector / CheckEnemyGaze) and elevation invariants
- Complete energy economy (Trees=1, Boulders=2, Robots=3, Sentinel/Sentry=4, Golden Robot=15)
- Dual-mode renderer (1986 BBC Mode 5 4-colour dynamic palettes & 1024x768 Hi-Res Vector/Polygon mode)
- Interactive 12-button BBC red function key strip, SN76489 sound synthesis, and Experiment Lab
"""

__version__ = "0.1.0"
__author__ = "Geoff Crammond (1986 Original) / Python Conversion"

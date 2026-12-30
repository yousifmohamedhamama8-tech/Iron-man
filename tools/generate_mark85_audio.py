#!/usr/bin/env python3
"""Procedural audio synthesizer for Iron Man Mark 85 SFX bank.
Pure Python stdlib (wave, struct, math, random). Outputs 19 original 16-bit 44.1 kHz mono .wav files
to assets/audio/sfx/.
"""

from __future__ import annotations

import math
import pathlib
import random
import struct
import wave
from typing import List

OUT_DIR = pathlib.Path(__file__).resolve().parent.parent / "assets" / "audio" / "sfx"
SR = 44100


def _clamp(x: float) -> float:
    return -1.0 if x < -1.0 else (1.0 if x > 1.0 else x)


def _lp(samples: List[float], alpha: float) -> List[float]:
    out = [0.0] * len(samples)
    y = 0.0
    for i, x in enumerate(samples):
        y += alpha * (x - y)
        out[i] = y
    return out


def _hp(samples: List[float], alpha: float) -> List[float]:
    lp = _lp(samples, alpha)
    return [samples[i] - lp[i] for i in range(len(samples))]


def _normalize(samples: List[float], peak: float = 0.88) -> List[float]:
    mx = max((abs(s) for s in samples), default=1e-6)
    if mx < 1e-6:
        return samples
    g = peak / mx
    return [_clamp(s * g) for s in samples]


def _write_wav(name: str, samples: List[float], norm_peak: float = 0.85):
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    data = _normalize(samples, norm_peak)
    path = OUT_DIR / name
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        raw = b"".join(struct.pack("<h", int(_clamp(s) * 32767.0)) for s in data)
        wf.writeframes(raw)
    rms = math.sqrt(sum(s * s for s in data) / max(1, len(data)))
    print(f"  {name:24s} {len(data)/SR:.2f}s  {path.stat().st_size/1024:.1f} KB  rms={rms:.3f}")


def _env_ad(t: float, atk: float, dec: float) -> float:
    if t < atk:
        return t / max(1e-5, atk)
    return math.exp(-(t - atk) / max(1e-5, dec))


def make_sfx():
    rng = random.Random(85)

    # 1. servo_mech.wav (short pneumatic/hydraulic servo whirr)
    n = int(0.38 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 240.0 + 420.0 * math.sin(math.pi * t / 0.38)
        ph += 2 * math.pi * f / SR
        env = math.sin(math.pi * t / 0.38) ** 0.7
        s.append((0.5 * math.sin(ph) + 0.25 * math.sin(ph * 2.02) + 0.15 * (rng.random() * 2 - 1)) * env)
    _write_wav("servo_mech.wav", s, 0.75)

    # 2. helmet_open.wav (mechanical unlatch + rising servo + hiss)
    n = int(0.85 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        clack = _env_ad(t, 0.004, 0.03) * (math.sin(2 * math.pi * 180 * t) + 0.7 * (rng.random() * 2 - 1))
        f = 320.0 + 520.0 * min(1.0, max(0.0, (t - 0.08) / 0.65))
        ph += 2 * math.pi * f / SR
        servo = (0.45 * math.sin(ph) + 0.22 * math.sin(ph * 1.5)) * math.sin(math.pi * min(1.0, max(0.0, (t - 0.06) / 0.72)))
        lock = _env_ad(t - 0.76, 0.003, 0.025) * math.sin(2 * math.pi * 640 * t) if t > 0.76 else 0.0
        s.append(clack * 0.7 + servo * 0.55 + lock * 0.5)
    _write_wav("helmet_open.wav", s, 0.8)

    # 3. helmet_close.wav (descending servo + crisp metallic seal clunk)
    n = int(0.85 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 820.0 - 520.0 * min(1.0, t / 0.68)
        ph += 2 * math.pi * f / SR
        servo = (0.45 * math.sin(ph) + 0.2 * math.sin(ph * 1.98)) * math.sin(math.pi * min(1.0, t / 0.70))
        seal = _env_ad(t - 0.66, 0.002, 0.055) * (math.sin(2 * math.pi * 135 * t) * 1.2 + 0.6 * math.sin(2 * math.pi * 420 * t) + 0.4 * (rng.random() * 2 - 1)) if t > 0.66 else 0.0
        s.append(servo * 0.55 + seal * 0.95)
    _write_wav("helmet_close.wav", s, 0.88)

    # 4. suit_up.wav (staggered metallic plate locks + power surge chime)
    n = int(2.4 * SR)
    s = [0.0] * n
    lock_times = [0.18, 0.45, 0.78, 1.05, 1.32, 1.56, 1.78, 2.02, 2.24]
    for lt in lock_times:
        li = int(lt * SR)
        for j in range(int(0.14 * SR)):
            if li + j >= n:
                break
            dt = j / SR
            cl = _env_ad(dt, 0.002, 0.032) * (math.sin(2 * math.pi * (150 + lt * 60) * dt) + 0.6 * math.sin(2 * math.pi * 680 * dt) + 0.45 * (rng.random() * 2 - 1))
            s[li + j] += cl * 0.55
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 120.0 + 380.0 * (t / 2.4) ** 2.2
        ph += 2 * math.pi * f / SR
        s[i] += 0.35 * math.sin(ph) * (t / 2.4)
        if t > 1.7:
            dt = t - 1.7
            s[i] += 0.42 * math.sin(2 * math.pi * (280 + 520 * dt) * dt) * math.exp(-dt * 2.2)
    _write_wav("suit_up.wav", s, 0.88)

    # 5. suit_remove.wav (power-down sweep + staggered plate releases)
    n = int(2.2 * SR)
    s = [0.0] * n
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 520.0 * math.exp(-t * 1.1) + 60.0
        ph += 2 * math.pi * f / SR
        s[i] += 0.38 * math.sin(ph) * (1.0 - t / 2.2)
    for lt in [0.15, 0.42, 0.72, 1.04, 1.38, 1.72, 1.98]:
        li = int(lt * SR)
        for j in range(int(0.11 * SR)):
            if li + j >= n:
                break
            dt = j / SR
            s[li + j] += _env_ad(dt, 0.004, 0.03) * (0.6 * math.sin(2 * math.pi * 240 * dt) + 0.5 * (rng.random() * 2 - 1))
    _write_wav("suit_remove.wav", s, 0.82)

    # 6. arc_reactor_on.wav (iconic rising resonant crystal hum)
    n = int(1.3 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 110.0 + 480.0 * (1.0 - math.exp(-t * 3.8))
        ph += 2 * math.pi * f / SR
        env = min(1.0, t / 0.12) * math.exp(-max(0.0, t - 0.5) * 1.8)
        s.append((0.6 * math.sin(ph) + 0.28 * math.sin(ph * 2.0) + 0.18 * math.sin(ph * 3.01)) * env)
    _write_wav("arc_reactor_on.wav", s, 0.88)

    # 7. arc_reactor_off.wav (descending shutdown drone)
    n = int(1.1 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 420.0 * math.exp(-t * 2.4) + 52.0
        ph += 2 * math.pi * f / SR
        env = (1.0 - t / 1.1) ** 1.3
        s.append((0.65 * math.sin(ph) + 0.22 * math.sin(ph * 2.0)) * env)
    _write_wav("arc_reactor_off.wav", s, 0.85)

    # 8. footstep_metal.wav (heavy armored boot thud + clang)
    n = int(0.28 * SR)
    s = []
    for i in range(n):
        t = i / SR
        thud = _env_ad(t, 0.002, 0.055) * math.sin(2 * math.pi * (95.0 - 40.0 * t) * t)
        clang = _env_ad(t, 0.001, 0.025) * (0.5 * math.sin(2 * math.pi * 520 * t) + 0.4 * (rng.random() * 2 - 1))
        s.append(thud * 0.9 + clang * 0.45)
    _write_wav("footstep_metal.wav", s, 0.82)

    # 9. jump_launch.wav (spring + quick repulsor pop)
    n = int(0.45 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 180.0 + 380.0 * min(1.0, t / 0.25)
        ph += 2 * math.pi * f / SR
        env = _env_ad(t, 0.005, 0.14)
        noise = rng.random() * 2 - 1
        s.append((0.55 * math.sin(ph) + 0.45 * noise) * env)
    _write_wav("jump_launch.wav", _lp(s, 0.35), 0.84)

    # 10. land_heavy.wav (sub bass slam + armor rattle)
    n = int(0.55 * SR)
    s = []
    for i in range(n):
        t = i / SR
        sub = _env_ad(t, 0.002, 0.14) * math.sin(2 * math.pi * (78.0 * math.exp(-t * 4.0) + 32.0) * t)
        hit = _env_ad(t, 0.001, 0.05) * (rng.random() * 2 - 1)
        s.append(sub * 1.1 + hit * 0.65)
    _write_wav("land_heavy.wav", _lp(s, 0.32), 0.92)

    # 11. thruster_ignite.wav (whoosh + high-energy plasma ignition)
    n = int(0.75 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 160.0 + 280.0 * math.exp(-t * 3.0)
        ph += 2 * math.pi * f / SR
        env = _env_ad(t, 0.02, 0.28)
        s.append((0.45 * math.sin(ph) + 0.8 * (rng.random() * 2 - 1)) * env)
    _write_wav("thruster_ignite.wav", _lp(s, 0.26), 0.88)

    # 12. thruster_loop.wav (seamless crossfaded jet/ion hum loop, 2.0 s)
    n = int(2.0 * SR)
    raw = []
    for i in range(n):
        t = i / SR
        # Use integer cycle frequencies over 2.0 s for perfect phase continuity
        hum = 0.25 * math.sin(2 * math.pi * 64.0 * t) + 0.15 * math.sin(2 * math.pi * 128.0 * t) + 0.08 * math.sin(2 * math.pi * 256.0 * t)
        raw.append(hum + 0.72 * (rng.random() * 2 - 1))
    filt = _lp(raw, 0.18)
    # Equal-power circular crossfade over last 0.15 s
    fade = int(0.15 * SR)
    out = list(filt)
    for i in range(fade):
        a = i / fade
        out[i] = filt[i] * math.sin(a * math.pi * 0.5) + filt[n - fade + i] * math.cos(a * math.pi * 0.5)
    _write_wav("thruster_loop.wav", out[:n - fade], 0.78)

    # 13. repulsor_fire.wav (iconic bright sci-fi blast: high transient + downward plasma sweep + punch)
    n = int(0.55 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 1650.0 * math.exp(-t * 9.5) + 140.0
        ph += 2 * math.pi * f / SR
        blast = _env_ad(t, 0.002, 0.11) * (0.7 * math.sin(ph) + 0.35 * math.sin(ph * 1.5) + 0.45 * (rng.random() * 2 - 1))
        tail = _env_ad(t, 0.01, 0.19) * 0.25 * math.sin(2 * math.pi * 92 * t)
        s.append(blast + tail)
    _write_wav("repulsor_fire.wav", s, 0.90)

    # 14. repulsor_charge.wav (rising high-pitched harmonic whine)
    n = int(1.5 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        p = t / 1.5
        f = 340.0 + 1850.0 * (p ** 1.8)
        ph += 2 * math.pi * f / SR
        env = 0.2 + 0.8 * p
        s.append((0.55 * math.sin(ph) + 0.25 * math.sin(ph * 1.5) + 0.12 * math.sin(ph * 2.01)) * env)
    _write_wav("repulsor_charge.wav", s, 0.84)

    # 15. unibeam_fire.wav (massive heavy charged energy cannon roar)
    n = int(1.1 * SR)
    s = []
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 920.0 * math.exp(-t * 4.2) + 85.0
        ph += 2 * math.pi * f / SR
        env = _env_ad(t, 0.005, 0.34)
        s.append((0.6 * math.sin(ph) + 0.3 * math.sin(ph * 0.5) + 0.65 * (rng.random() * 2 - 1)) * env)
    _write_wav("unibeam_fire.wav", _lp(s, 0.42), 0.94)

    # 16. missile_launch.wav (sharp pop + whoosh rocket roar)
    n = int(0.65 * SR)
    s = []
    for i in range(n):
        t = i / SR
        pop = _env_ad(t, 0.002, 0.025) * math.sin(2 * math.pi * 210 * t)
        whoosh = _env_ad(t, 0.015, 0.24) * (rng.random() * 2 - 1)
        s.append(pop * 0.7 + whoosh * 0.9)
    _write_wav("missile_launch.wav", _hp(_lp(s, 0.38), 0.02), 0.88)

    # 17. impact_explosion.wav (punchy detonation + debris crackle)
    n = int(0.85 * SR)
    s = []
    for i in range(n):
        t = i / SR
        boom = _env_ad(t, 0.003, 0.22) * math.sin(2 * math.pi * (82.0 * math.exp(-t * 3.8) + 28.0) * t)
        noise = _env_ad(t, 0.002, 0.26) * (rng.random() * 2 - 1)
        s.append(boom * 1.0 + noise * 0.95)
    _write_wav("impact_explosion.wav", _lp(s, 0.24), 0.92)

    # 18. target_lock.wav (crisp dual futuristic HUD chime)
    n = int(0.32 * SR)
    s = []
    for i in range(n):
        t = i / SR
        b1 = _env_ad(t, 0.003, 0.045) * math.sin(2 * math.pi * 1320 * t) if t < 0.14 else 0.0
        b2 = _env_ad(t - 0.12, 0.003, 0.06) * math.sin(2 * math.pi * 1760 * t) if t >= 0.12 else 0.0
        s.append(b1 + b2)
    _write_wav("target_lock.wav", s, 0.75)

    # 19. armor_damage.wav (metallic dent + electric spark crackle)
    n = int(0.45 * SR)
    s = []
    for i in range(n):
        t = i / SR
        hit = _env_ad(t, 0.002, 0.08) * (math.sin(2 * math.pi * 210 * t) + 0.5 * math.sin(2 * math.pi * 790 * t))
        spark = (1.0 if rng.random() > 0.92 else 0.1) * _env_ad(t, 0.01, 0.14) * (rng.random() * 2 - 1)
        s.append(hit * 0.8 + spark * 0.9)
    _write_wav("armor_damage.wav", s, 0.86)


if __name__ == "__main__":
    print("Generating Mark 85 SFX bank:")
    make_sfx()
    print("Done.")

"""
Generate lo-fi PSX horror WAV audio effects (22050 Hz, 16-bit mono)
for WINTER FOLD (The Black Bell) using Python stdlib only.
Preserves custom/real-recorded WAVs (e.g., sheep_baa_*, door_slam, horror_sting) if present.
"""
import os
import math
import random
import struct
import wave

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT_DIR, "godot_project", "assets", "audio")
os.makedirs(OUT_DIR, exist_ok=True)

SR = 22050
random.seed(1337)


def save_wav(name, samples):
    path = os.path.join(OUT_DIR, name)
    with wave.open(path, "w") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        data = bytearray()
        for s in samples:
            v = max(-1.0, min(1.0, s))
            data.extend(struct.pack("<h", int(v * 32767)))
        wf.writeframes(bytes(data))
    print(f"Generated audio: {name} ({len(samples)/SR:.2f}s)")


def lowpass(samples, alpha=0.15):
    out = []
    prev = 0.0
    for s in samples:
        prev = prev + alpha * (s - prev)
        out.append(prev)
    return out


def biquad_bandpass(samples, center_hz, q=4.5):
    """Simple 2-pole resonant bandpass filter for vocal formants."""
    w0 = math.tau * center_hz / SR
    alpha = math.sin(w0) / (2.0 * q)
    b0 = alpha
    b2 = -alpha
    a0 = 1.0 + alpha
    a1 = -2.0 * math.cos(w0)
    a2 = 1.0 - alpha

    x1 = x2 = y1 = y2 = 0.0
    out = []
    for x0 in samples:
        y0 = (b0 * x0 + b2 * x2 - a1 * y1 - a2 * y2) / a0
        x2, x1 = x1, x0
        y2, y1 = y1, y0
        out.append(y0)
    return out


def crossfade_loop(samples, fade_sec=0.35):
    """Overlap-add tail onto head using equal-power crossfade so loops never click."""
    fade_n = min(int(SR * fade_sec), len(samples) // 3)
    if fade_n <= 8:
        return samples
    core_len = len(samples) - fade_n
    out = list(samples[:core_len])
    for i in range(fade_n):
        t = i / float(fade_n)
        g_in = math.sin(t * math.pi * 0.5)
        g_out = math.cos(t * math.pi * 0.5)
        out[i] = samples[i] * g_in + samples[core_len + i] * g_out
    return out


def make_wind_loop():
    dur = 4.5
    fade = 0.35
    n = int(SR * (dur + fade))
    raw = [random.uniform(-1.0, 1.0) for _ in range(n)]
    filt = lowpass(lowpass(raw, 0.06), 0.06)
    samples = []
    for i in range(n):
        t = i / SR
        mod = 0.55 + 0.45 * math.sin(math.tau * t / dur)
        whistle = math.sin(math.tau * (185.0 + 35.0 * math.sin(math.tau * t / dur)) * t) * 0.055
        samples.append((filt[i] * 1.8 * mod + whistle) * 0.45)
    save_wav("wind_loop.wav", crossfade_loop(samples, fade))


def make_fire_loop():
    dur = 3.2
    fade = 0.35
    n = int(SR * (dur + fade))
    raw = [random.uniform(-1.0, 1.0) for _ in range(n)]
    rumble = lowpass(raw, 0.04)
    samples = []
    for i in range(n):
        pop = random.uniform(-0.8, 0.8) if random.random() < 0.0025 else 0.0
        samples.append(rumble[i] * 1.4 + pop * 0.45)
    save_wav("fire_loop.wav", crossfade_loop(samples, fade))


def make_barn_roomtone():
    """Oppressive enclosed wooden barn ambience: 45Hz sub-bass, muffled plank wind & timber creaks."""
    dur = 5.0
    fade = 0.40
    n = int(SR * (dur + fade))
    raw = [random.uniform(-1.0, 1.0) for _ in range(n)]
    muffled = lowpass(lowpass(raw, 0.025), 0.035)
    samples = [0.0] * n
    for i in range(n):
        t = i / SR
        sub = math.sin(math.tau * 45.0 * t) * (0.085 + 0.025 * math.sin(math.tau * 0.4 * t))
        moan = math.sin(math.tau * (78.0 + 9.0 * math.sin(math.tau * t / dur)) * t) * 0.028
        samples[i] = muffled[i] * 1.15 + sub + moan

    # Sparse subtle wooden beam groans / settles
    for onset in (0.95, 2.85, 4.10):
        idx0 = int(onset * SR)
        g_len = int(0.45 * SR)
        phase = 0.0
        for k in range(g_len):
            if idx0 + k >= n:
                break
            p = k / float(g_len)
            env = math.sin(math.pi * p) ** 1.6
            freq = 128.0 + 28.0 * math.sin(math.pi * p)
            phase += math.tau * freq / SR
            samples[idx0 + k] += math.sin(phase) * env * 0.065

    save_wav("barn_roomtone.wav", crossfade_loop(samples, fade))


def make_step_snow():
    dur = 0.24
    n = int(SR * dur)
    raw = [random.uniform(-1.0, 1.0) for _ in range(n)]
    filt = lowpass(raw, 0.28)
    samples = []
    for i in range(n):
        t = i / dur / SR
        env = math.sin(math.pi * t) ** 1.4
        thud = math.sin(math.tau * 75.0 * (i / SR)) * math.exp(-t * 10.0) * 0.35
        samples.append((filt[i] * 0.75 * env + thud) * 0.65)
    save_wav("step_snow.wav", samples)


def make_step_wood():
    """Heavy winter boot step + hollow wooden floorboard resonance & tiny plank creak."""
    dur = 0.26
    n = int(SR * dur)
    raw = [random.uniform(-1.0, 1.0) for _ in range(n)]
    knock = lowpass(raw, 0.16)
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        p = t / dur
        heel_thud = math.sin(math.tau * (98.0 * math.exp(-t * 18.0) + 52.0) * t) * math.exp(-t * 22.0) * 0.65
        plank_body = knock[i] * math.exp(-t * 26.0) * 0.45
        phase += math.tau * (260.0 + 45.0 * math.sin(math.pi * p)) / SR
        creak = math.sin(phase) * math.sin(math.pi * p) * 0.09 if p > 0.25 else 0.0
        samples.append((heel_thud + plank_body + creak) * 0.72)
    save_wav("step_wood.wav", samples)


def make_sheep_baa_normal():
    dur = 0.95
    n = int(SR * dur)
    raw = []
    for i in range(n):
        t = i / SR
        p = t / dur
        env = math.sin(math.pi * p) ** 0.7
        vibrato = 1.0 + 0.08 * math.sin(math.tau * 18.0 * t)
        f0 = (235.0 - 35.0 * p) * vibrato
        breath = random.uniform(-1.0, 1.0) * math.exp(-t * 7.0) * 0.28
        s = (
            0.55 * math.sin(math.tau * f0 * t)
            + 0.35 * math.sin(math.tau * f0 * 2.0 * t)
            + 0.22 * math.sin(math.tau * f0 * 3.0 * t)
            + 0.14 * math.sin(math.tau * f0 * 4.0 * t)
            + breath
        )
        raw.append(s * env)
    f1 = biquad_bandpass(raw, 650.0, q=3.8)
    f2 = biquad_bandpass(raw, 1350.0, q=4.5)
    out = [raw[i] * 0.25 + f1[i] * 0.85 + f2[i] * 0.55 for i in range(n)]
    save_wav("sheep_baa_normal.wav", out)


def make_sheep_baa_mimic():
    """Unsettling deep, stuttering human-like mimic bleat with vocal formants & breath rasp."""
    dur = 1.35
    n = int(SR * dur)
    raw = []
    for i in range(n):
        t = i / SR
        p = t / dur
        stutter = 0.12 if (0.18 < p < 0.28) else 1.0
        env = (math.sin(math.pi * p) ** 0.6) * stutter
        wobble = 1.0 + 0.04 * math.sin(math.tau * 9.0 * t)
        f0 = (96.0 - 18.0 * p) * wobble
        breath = random.uniform(-1.0, 1.0) * (0.24 if p < 0.22 else 0.12)
        s = (
            0.55 * math.sin(math.tau * f0 * t)
            + 0.40 * math.sin(math.tau * f0 * 2.0 * t)
            + 0.25 * math.sin(math.tau * f0 * 3.0 * t)
            + 0.12 * math.sin(math.tau * f0 * 5.0 * t)
            + breath
        )
        raw.append(math.tanh(s * 1.35) * env)
    f1 = biquad_bandpass(raw, 640.0, q=4.2)
    f2 = biquad_bandpass(raw, 1320.0, q=4.8)
    out = [math.tanh((raw[i] * 0.30 + f1[i] * 0.90 + f2[i] * 0.55) * 1.15) * 0.65 for i in range(n)]
    save_wav("sheep_baa_mimic.wav", out)


def make_wolf_howl():
    dur = 2.6
    n = int(SR * dur)
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        p = t / dur
        env = math.sin(math.pi * p) ** 1.3
        freq = 280.0 + 190.0 * math.sin(math.pi * p) - 40.0 * p
        phase += math.tau * freq / SR
        s = 0.7 * math.sin(phase) + 0.25 * math.sin(phase * 2.0) + 0.08 * random.uniform(-1, 1)
        samples.append(s * env * 0.42)
    save_wav("wolf_howl.wav", lowpass(samples, 0.22))


def make_bell_toll():
    """Heavy dark inharmonic cast-iron church bell partials (minor-third strike character)."""
    dur = 3.2
    n = int(SR * dur)
    samples = []
    partials = [
        (140.0, 0.55, 0.8),
        (166.0, 0.42, 1.0),
        (210.0, 0.30, 1.4),
        (282.0, 0.22, 1.9),
        (352.0, 0.14, 2.5),
    ]
    for i in range(n):
        t = i / SR
        s = 0.0
        for f, amp, dec in partials:
            s += amp * math.sin(math.tau * f * t) * math.exp(-t * dec)
        strike = random.uniform(-1.0, 1.0) * math.exp(-t * 42.0) * 0.38
        samples.append(math.tanh((s + strike) * 0.85) * 0.80)
    save_wav("bell_toll.wav", samples)


def make_ice_break():
    dur = 0.55
    n = int(SR * dur)
    samples = []
    for i in range(n):
        t = i / SR
        crack = random.uniform(-1, 1) * math.exp(-t * 14.0)
        ping = math.sin(math.tau * (1400.0 + 600.0 * math.exp(-t * 20.0)) * t) * math.exp(-t * 18.0)
        samples.append((crack * 0.65 + ping * 0.35) * 0.75)
    save_wav("ice_break.wav", samples)


def make_hay_rustle():
    dur = 0.48
    n = int(SR * dur)
    raw = [random.uniform(-1, 1) for _ in range(n)]
    samples = []
    for i in range(n):
        p = i / n
        env = math.sin(math.pi * p)
        samples.append(raw[i] * env * 0.35)
    save_wav("hay_rustle.wav", lowpass(samples, 0.45))


def make_chop_wood():
    dur = 0.32
    n = int(SR * dur)
    samples = []
    for i in range(n):
        t = i / SR
        thud = math.sin(math.tau * (120.0 * math.exp(-t * 8.0) + 55.0) * t) * math.exp(-t * 16.0)
        snap = random.uniform(-1, 1) * math.exp(-t * 32.0) * 0.55
        samples.append((thud * 0.8 + snap) * 0.8)
    save_wav("chop_wood.wav", samples)


def make_rifle_shot():
    dur = 1.4
    n = int(SR * dur)
    raw = [random.uniform(-1, 1) for _ in range(n)]
    boom = lowpass(raw, 0.14)
    samples = []
    for i in range(n):
        t = i / SR
        blast = raw[i] * math.exp(-t * 22.0) * 0.9
        echo = boom[i] * math.exp(-t * 2.8) * 1.2
        sub = math.sin(math.tau * 62.0 * t) * math.exp(-t * 10.0) * 0.7
        samples.append(math.tanh((blast + echo + sub) * 1.4) * 0.88)
    save_wav("rifle_shot.wav", samples)


def make_monster_screech():
    dur = 2.0
    n = int(SR * dur)
    samples = []
    phase1, phase2 = 0.0, 0.0
    for i in range(n):
        t = i / SR
        p = t / dur
        env = math.sin(math.pi * p) ** 0.55
        f1 = 520.0 - 240.0 * p + 65.0 * math.sin(math.tau * 26.0 * t)
        f2 = 148.0 + 35.0 * math.sin(math.tau * 17.0 * t)
        phase1 += math.tau * f1 / SR
        phase2 += math.tau * f2 / SR
        s = math.tanh((math.sin(phase1) * 0.6 + math.sin(phase2) * 0.5 + random.uniform(-0.4, 0.4)) * 2.5)
        samples.append(s * env * 0.72)
    save_wav("monster_screech.wav", lowpass(samples, 0.42))


def make_door_creak():
    dur = 1.1
    n = int(SR * dur)
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        p = t / dur
        env = math.sin(math.pi * p) ** 0.8
        freq = 210.0 + 140.0 * math.sin(math.tau * 1.5 * p)
        phase += math.tau * freq / SR
        pulse = 1.0 if math.sin(math.tau * 22.0 * t) > -0.2 else 0.3
        s = (0.6 * math.sin(phase) + 0.3 * math.sin(phase * 2.3)) * pulse
        samples.append(s * env * 0.45)
    save_wav("door_creak.wav", lowpass(samples, 0.32))


def make_door_knock():
    """Three slow, heavy hollow knocks on wooden cabin door."""
    dur = 1.65
    n = int(SR * dur)
    samples = [0.0] * n
    for onset in (0.04, 0.56, 1.10):
        idx0 = int(onset * SR)
        k_len = int(0.24 * SR)
        for k in range(k_len):
            if idx0 + k >= n:
                break
            kt = k / SR
            thump = math.sin(math.tau * (112.0 * math.exp(-kt * 20.0) + 64.0) * kt) * math.exp(-kt * 26.0)
            wood_ring = math.sin(math.tau * 215.0 * kt) * math.exp(-kt * 32.0) * 0.45
            crack = random.uniform(-1.0, 1.0) * math.exp(-kt * 65.0) * 0.45
            samples[idx0 + k] += (thump * 0.8 + wood_ring + crack) * 0.85
    save_wav("door_knock.wav", lowpass(samples, 0.38))


def make_power_down():
    """Sudden eerie blackout drop: heavy surge cut + vacuum wind + low 38Hz dread hum."""
    dur = 2.1
    n = int(SR * dur)
    raw = [random.uniform(-1.0, 1.0) for _ in range(n)]
    boom = lowpass(raw, 0.10)
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / SR
        f_drop = 190.0 * math.exp(-t * 3.4) + 38.0
        phase += math.tau * f_drop / SR
        hum = math.sin(phase) * math.exp(-t * 1.1) * 0.65
        snap = raw[i] * math.exp(-t * 36.0) * 0.85
        whoosh = boom[i] * math.exp(-t * 1.6) * 0.90
        samples.append(math.tanh((hum + snap + whoosh) * 1.2) * 0.85)
    save_wav("power_down.wav", samples)


def _preserve_or_build(filename, builder_fn):
    """Keep user-supplied real recordings on disk instead of overwriting with synth."""
    if os.path.exists(os.path.join(OUT_DIR, filename)):
        print(f"Preserved custom {filename}")
    else:
        builder_fn()


def main():
    make_wind_loop()
    _preserve_or_build("fire_loop.wav", make_fire_loop)
    make_barn_roomtone()
    make_step_snow()
    make_step_wood()
    _preserve_or_build("sheep_baa_normal.wav", make_sheep_baa_normal)
    _preserve_or_build("sheep_baa_mimic.wav", make_sheep_baa_mimic)
    make_wolf_howl()
    make_bell_toll()
    _preserve_or_build("ice_break.wav", make_ice_break)
    _preserve_or_build("hay_rustle.wav", make_hay_rustle)
    _preserve_or_build("chop_wood.wav", make_chop_wood)
    make_rifle_shot()
    _preserve_or_build("monster_screech.wav", make_monster_screech)
    make_door_creak()
    make_door_knock()
    make_power_down()
    print("Audio update complete!")


if __name__ == "__main__":
    main()

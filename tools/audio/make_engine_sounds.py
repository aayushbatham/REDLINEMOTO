"""
Redline Moto - original inline-four 1000cc engine sound set (synthesised, royalty free).

Writes (to assets/export/audio):
  RedlineI4_Loops.wav     idle + 8 rev bands on throttle + 8 off throttle + 2 wind layers, seamless loops
  RedlineI4_OneShots.wav  exhaust pops, crackles, rev-limiter cracks, shift bangs, gear-change clicks
  RedlineI4_Preview.wav   a scripted ride rendered with the same mixing rules the game uses
and src/shared/Config/EngineSoundData.luau (where every clip sits inside those two files).

Model: each cylinder fires an exhaust pressure pulse (inline four: evenly spaced, rpm/30 Hz) with its
own header delay and cycle-to-cycle variation; the pulse train goes through exhaust-pipe resonances and
a reflection comb, soft saturation, plus intake roar, valvetrain and gear noise. Everything is built
periodically (wrapped pulses, FFT filtering), so each loop repeats without a seam.

Run:  python -I tools/audio/make_engine_sounds.py [--data PATH]
--data writes the clip table somewhere else, so the game keeps matching the uploaded files until new
ones are uploaded.
"""
import math
import os
import sys
import wave

import numpy as np

SR = 48000
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "export", "audio")
DATA = os.path.join(ROOT, "src", "shared", "Config", "EngineSoundData.luau")

IDLE_RPM = 1300
BANDS = [1800, 2500, 3400, 4600, 6200, 8200, 10500, 13000]
TOP_RPM = BANDS[-1]
# must match shared/Config/SoundConfig
MIX = {"engine": 0.72, "pops": 1.15, "limiter": 0.75, "shift": 1.0, "click": 0.8, "wind_low": 0.85,
       "wind_high": 0.55}
PAD = 0.25  # s of periodic audio either side of each loop, so loop points survive transcoding
GAP = 0.06


def db(x):
    return 10 ** (x / 20)


def rms(x):
    return float(np.sqrt(np.mean(x * x)) + 1e-12)


def freqs(n):
    return np.fft.rfftfreq(n, 1 / SR)


def circular(x, h):
    """Filter a periodic signal: multiplication in the frequency domain wraps around seamlessly."""
    return np.fft.irfft(np.fft.rfft(x) * h, len(x))


def lowpass(f, fc, order=2):
    return 1 / (1 + 1j * f / fc) ** order


def highpass(f, fc, order=2):
    s = 1j * f / fc
    return (s / (1 + s)) ** order


def resonance(f, f0, q, gain):
    r = f / f0
    return gain * (1j * r / q) / (1 - r * r + 1j * r / q)


def exhaust_response(f, bright):
    modes = [(64, 2.2, 0.7), (96, 2.8, 1.65), (176, 3.8, 1.2), (355, 3.2, 1.0), (690, 3.0, 0.82),
             (1320, 2.4, 0.66), (2550, 2.0, 0.45), (4200, 1.8, 0.22)]
    h = 0.35 * lowpass(f, 900, 1)
    for f0, q, g in modes:
        h = h + resonance(f, f0, q, g)
    h = h / (1 + 0.32 * np.exp(-2j * np.pi * f * 0.0071))  # open-pipe reflection
    return h * highpass(f, 36, 2) * lowpass(f, bright, 2)


def tone_shape(f):
    """Final voicing: more weight below about 200 Hz, a softer top end."""
    low_shelf = 1 + (db(3.0) - 1) * lowpass(f, 190, 2)
    high_shelf = 1 - (1 - db(-1.5)) * highpass(f, 3000, 1)
    return low_shelf * high_shelf


def periodic_noise(n, rng, lo, hi):
    f = freqs(n)
    x = rng.standard_normal(n)
    y = circular(x, highpass(f, lo, 2) * lowpass(f, hi, 2))
    return y / rms(y)


def add_wrapped(buf, start, shape):
    idx = (np.arange(len(shape)) + start) % len(buf)
    np.add.at(buf, idx, shape)


def engine_loop(rpm, mode, seed):
    """mode: 'on' (throttle open), 'off' (closed throttle), 'idle'."""
    rng = np.random.default_rng(seed)
    cycle = 120 / rpm  # s per 720 degrees
    cycles = max(10, round(2.0 / cycle))
    n = int(round(cycles * cycle * SR))
    cycle_n = n / cycles
    actual_rpm = 120 * SR / cycle_n
    on = mode == "on"
    idle = mode == "idle"
    rev = (rpm - IDLE_RPM) / (TOP_RPM - IDLE_RPM)

    # per cylinder: strength and header-length delay (seconds) - the source of the four's growl
    strength = [1.0, 0.84, 0.95, 0.89]
    delay = [0.0, 0.00042, -0.00018, 0.00027]
    amp_jitter = 0.05 if on else (0.2 if idle else 0.15)
    time_jitter = 0.004 if on else (0.025 if idle else 0.015)
    attack, decay = (0.035, 0.22) if on else (0.11, 0.34)

    pulses = np.zeros(n)
    flow = np.zeros(n)
    blow = (200 / 360) * (60 / rpm)  # exhaust valve open time
    length = int(blow * 1.8 * SR) + 8
    for k in range(cycles * 4):
        cyl = k % 4
        t = k * cycle_n / 4 + delay[cyl] * SR + rng.normal(0, time_jitter) * cycle_n / 4
        start = int(math.floor(t))
        x = (np.arange(length) - (t - start)) / (blow * SR)
        x = np.maximum(x, 0)
        p = (1 - np.exp(-x / attack)) * np.exp(-x / decay)
        p -= 0.45 * (1 - np.exp(-x / 0.3)) * np.exp(-x / 0.5)  # rarefaction behind the pulse
        a = strength[cyl] * max(0.2, 1 + rng.normal(0, amp_jitter))
        add_wrapped(pulses, start, a * p)
        add_wrapped(flow, start, a * np.maximum(p, 0))

    f = freqs(n)
    # differentiate gently: radiated tail-pipe pressure follows the change in flow
    tone = circular(pulses, highpass(f, 260, 1) * 0.7 + 0.3)
    tone += (0.16 if on else 0.07) * flow * periodic_noise(n, rng, 700, 5200)
    bright = (5200 + 3800 * rev) if on else (2200 + 2000 * rev)
    sound = circular(tone, exhaust_response(f, bright))
    sound /= rms(sound)

    drive = (1.25 + 0.9 * rev) if on else 0.7
    sound = np.tanh(drive * sound * 0.75)
    sound = circular(sound, highpass(f, 35, 2) * lowpass(f, min(bright * 1.4, 14000), 1))
    sound /= rms(sound)

    # intake roar: air gulps, 4 per cycle, resonating in the airbox
    phase = (np.arange(n) / cycle_n * 4 + 0.5) % 1.0
    gulp = np.clip(np.sin(np.pi * phase), 0, 1) ** 2
    intake = periodic_noise(n, rng, 220, 2600) * gulp
    intake = circular(intake, 1 + resonance(f, 430, 3, 2.5) + resonance(f, 910, 3, 1.2))
    intake /= rms(intake)
    sound += intake * ((0.16 + 0.34 * rev) if on else 0.045)

    # valvetrain ticking and primary-gear whine
    tick_phase = (np.arange(n) / cycle_n * 8) % 1.0
    ticks = periodic_noise(n, rng, 3200, 7800) * np.exp(-tick_phase * 14)
    sound += ticks / rms(ticks) * (0.07 if idle else 0.035)
    crank_cycles = cycles * 2
    teeth = 31
    whine = np.sin(2 * np.pi * crank_cycles * teeth * np.arange(n) / n)
    sound += whine * (0.012 + 0.025 * rev)

    if not on:
        sound = circular(sound, lowpass(f, 3400 + 2600 * rev, 1))

    if idle:
        level = db(-20)
    else:
        level = db(-17.5 + 6.5 * rev) * (1.0 if on else db(-5.5))
    sound = circular(sound, tone_shape(f))
    sound *= level / rms(sound)
    sound = np.tanh(sound / 0.92) * 0.92
    return sound, actual_rpm


# --------------------------------------------------------------------------------------------------
# one shots
# --------------------------------------------------------------------------------------------------
def filtered(x, make_h):
    n = len(x)
    size = 1 << int(math.ceil(math.log2(n * 2)))
    f = freqs(size)
    return np.fft.irfft(np.fft.rfft(x, size) * make_h(f), size)[:n]


def noise_burst(rng, n, tau, lo, hi, attack=0.0006):
    t = np.arange(n) / SR
    env = (1 - np.exp(-t / attack)) * np.exp(-t / tau)
    x = filtered(rng.standard_normal(n), lambda f: highpass(f, lo, 2) * lowpass(f, hi, 2))
    return x / (np.max(np.abs(x)) + 1e-9) * env


def thump(n, f0, tau):
    t = np.arange(n) / SR
    sweep = 2 * np.pi * (f0 * t + f0 * 0.6 * tau * (1 - np.exp(-t / tau)))
    return np.sin(sweep) * np.exp(-t / tau) * (1 - np.exp(-t / 0.001))


def finish(x, peak):
    fade = int(0.012 * SR)
    x[-fade:] *= np.linspace(1, 0, fade)
    return x / (np.max(np.abs(x)) + 1e-9) * peak


def unit(x):
    return x / (np.max(np.abs(x)) + 1e-9)


def explosion(rng, dur, size):
    """Unburnt fuel igniting in a big silencer: a deep boom that drops in pitch, the thud of the gas
    around it and only a short snap on top. Nothing rings in the middle range (that sounds like wood).
    'size' scales its weight and length."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    f0 = rng.uniform(50, 68) / size ** 0.35
    sweep = 2 * np.pi * f0 * (t + 1.3 * 0.016 * (1 - np.exp(-t / 0.016)))
    boom = np.sin(sweep) * np.exp(-t / (0.048 * size)) * (1 - np.exp(-t / 0.0012))
    thud = unit(noise_burst(rng, n, 0.024 * size, 42, 240, attack=0.0009))
    body = unit(noise_burst(rng, n, 0.009 * size, 110, 600, attack=0.0004))
    snap = unit(noise_burst(rng, n, 0.0035, 500, 4200, attack=0.0001))
    bark = unit(noise_burst(rng, n, 0.014 * size, 220, 1500, attack=0.0003))
    # overloading the low end adds the harmonics that let small speakers carry the weight
    low = np.tanh(2.5 * unit(1.0 * boom + 0.85 * thud + 0.4 * body))
    low = filtered(low, lambda f: lowpass(f, 750, 2))
    y = unit(low) + rng.uniform(0.5, 0.65) * snap + 0.22 * bark
    dull = filtered(y, lambda f: lowpass(f, 420, 1))
    for lo, hi, gain in ((0.014, 0.024, 0.2), (0.036, 0.055, 0.12)):
        i = int(rng.uniform(lo, hi) * SR)
        if i < n:
            y[i:] += gain * dull[:n - i]
    return filtered(y, lambda f: highpass(f, 34, 2))


def pop(rng):
    return finish(explosion(rng, rng.uniform(0.32, 0.42), rng.uniform(1.0, 1.35)), 0.97)


def crackle(rng):
    n = int(0.5 * SR)
    out = np.zeros(n)
    t = 0.0
    for k in range(int(rng.integers(4, 9))):
        shot = explosion(rng, 0.13, rng.uniform(0.55, 0.8))
        shot[-int(0.03 * SR):] *= np.linspace(1, 0, int(0.03 * SR))
        i = int(t * SR)
        m = min(len(shot), n - i)
        if m <= 0:
            break
        out[i:i + m] += shot[:m] * (1.0 if k == 0 else rng.uniform(0.25, 0.85))
        t += 0.024 + rng.exponential(0.034)
    return finish(out, 0.92)


def limiter_crack(rng):
    return finish(explosion(rng, 0.13, rng.uniform(0.55, 0.7)), 0.92)


def shift_bang(rng):
    n = int(0.45 * SR)
    a = explosion(rng, 0.45, rng.uniform(1.35, 1.6))
    b = explosion(rng, 0.16, 0.65)
    i = int(rng.uniform(0.032, 0.05) * SR)
    m = min(len(b), n - i)
    a[i:i + m] += 0.45 * b[:m]
    return finish(a, 0.97)


def click(rng):
    """Gear change: the lever's sharp click, then the dogs snapping into the next gear."""
    n = int(0.13 * SR)
    t = np.arange(n) / SR

    def strike(modes, tau, noise_level):
        x = np.zeros(n)
        for f0, gain in modes:
            x += gain * np.sin(2 * np.pi * f0 * rng.uniform(0.94, 1.06) * t) * np.exp(-t / tau)
        x += noise_level * unit(noise_burst(rng, n, 0.0011, 1800, 9000, attack=0.00005))
        return unit(x * (1 - np.exp(-t / 0.00015)))

    first = strike([(2300, 1.0), (3700, 0.8), (5800, 0.45)], 0.0024, 1.2)
    second = strike([(880, 1.0), (1750, 0.8), (3100, 0.55)], 0.0060, 0.9)
    out = 0.85 * first
    i = int(rng.uniform(0.028, 0.040) * SR)
    out[i:] += second[:n - i] + 0.35 * thump(n - i, 135, 0.011)
    return finish(out, 0.95)


def wind_loop(layer, seed):
    """Air around the rider. 'low' is the buffeting you feel, 'high' the rush past helmet and ears."""
    rng = np.random.default_rng(seed)
    n = int(8.0 * SR)
    f = freqs(n)

    def gust(rate, depth):
        g = periodic_noise(n, rng, 0.25, rate)
        return np.clip(1 + depth * g, 0.15, 2.2)

    if layer == "low":
        x = periodic_noise(n, rng, 28, 190) * gust(7, 0.42) + 0.35 * periodic_noise(n, rng, 150, 620) * gust(13, 0.3)
    else:
        raw = rng.standard_normal(n)
        tilt = (np.maximum(f, 20) / 1000) ** -0.45
        x = circular(raw, tilt * highpass(f, 380, 2) * lowpass(f, 5200, 2) * (1 + resonance(f, 1150, 1.4, 0.7)))
        x = x / rms(x) * gust(4, 0.16)
        x += 0.18 * periodic_noise(n, rng, 2500, 7000) * gust(18, 0.4)
    x *= db(-18) / rms(x)
    return np.tanh(x / 0.9) * 0.9


def write_wav(path, data):
    pcm = (np.clip(data, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# --------------------------------------------------------------------------------------------------
# preview: the same mixing rules and levels as client/Audio/EngineAudio.luau + Config/SoundConfig
# --------------------------------------------------------------------------------------------------
def preview(loops, shots, wind):
    dt = 1 / 240
    gears = {1: 1.0, 2: 0.766, 3: 0.615, 4: 0.508}
    rpm, gear, load, throttle = IDLE_RPM, 0, 0.0, 0.0
    script = []  # (time, rpm, load, throttle, events)
    t = 0.0

    speed_t, speed_v = [], []
    gear_now = 0

    def emit(r, ld, th, events=()):
        nonlocal t, gear_now
        for e in events:
            if e == "neutral":
                gear_now = 1
            elif e == "upshift":
                gear_now += 1
            elif e == "downshift":
                gear_now -= 1
        script.append((t, r, ld, th, list(events)))
        previous = speed_v[-1] if speed_v else 0
        target = 0 if gear_now == 0 else r / 11800 * 100 / gears[gear_now]
        speed_t.append(t)
        speed_v.append(previous + max(-60 * dt, min(90 * dt, target - previous)))
        t += dt

    def ramp(dur, r0, r1, th, ld=None, events_at=None):
        steps = int(dur / dt)
        for i in range(steps):
            k = i / max(steps - 1, 1)
            emit(r0 + (r1 - r0) * k, th if ld is None else ld, th, events_at if i == 0 and events_at else ())

    ramp(2.0, IDLE_RPM, IDLE_RPM, 0.0)
    for peak in (6500, 9000):  # blips in neutral
        ramp(0.35, IDLE_RPM, peak, 0.9)
        ramp(0.9, peak, IDLE_RPM, 0.0)
        ramp(0.35, IDLE_RPM, IDLE_RPM, 0.0)
    ramp(0.4, IDLE_RPM, 4800, 0.8, events_at=["neutral"])
    ramp(2.0, 4800, 11800, 1.0)
    for g in (2, 3):
        drop = 11800 * gears[g] / gears[g - 1]
        ramp(0.08, 11800, drop, 1.0, ld=0.0, events_at=["upshift"])
        ramp(1.8 + 0.5 * g, drop, 11800, 1.0)
    # bounce on the limiter
    ramp(0.5, 11800, 12500, 1.0)
    for i in range(int(1.6 / 0.055)):
        ramp(0.028, 12500, 12100, 1.0, ld=0.0, events_at=["limiter"])
        ramp(0.027, 12100, 12500, 1.0)
    ramp(2.2, 12500, 7600, 0.0, events_at=["overrun"])
    r = 7600
    for _ in range(2):
        up = r * 1.25
        ramp(0.2, r, up + 700, 0.0, ld=0.75, events_at=["downshift"])
        ramp(1.1, up, up * 0.72, 0.0)
        r = up * 0.72
    ramp(1.2, r, IDLE_RPM, 0.0)
    ramp(1.5, IDLE_RPM, IDLE_RPM, 0.0)

    total = int(t * SR) + SR
    mix = np.zeros(total)
    n = int(t * SR)
    ts = np.arange(n) / SR
    s_t = np.array([s[0] for s in script])
    r_s = np.interp(ts, s_t, [s[1] for s in script])
    l_s = np.interp(ts, s_t, [s[2] for s in script])
    # smooth load like the game does
    k = 1 - math.exp(-28 / SR)
    smooth = np.empty(n)
    acc = 0.0
    for i in range(n):
        acc += (l_s[i] - acc) * k
        smooth[i] = acc
    rpms = [IDLE_RPM] + BANDS
    weights = np.zeros((len(rpms), n))
    lr = np.log(np.clip(r_s, rpms[0], rpms[-1]))
    for b in range(len(rpms) - 1):
        a0, a1 = math.log(rpms[b]), math.log(rpms[b + 1])
        inside = (lr >= a0) & (lr <= a1)
        u = (lr[inside] - a0) / (a1 - a0)
        weights[b, inside] = np.cos(u * np.pi / 2)
        weights[b + 1, inside] = np.sin(u * np.pi / 2)
    on_g, off_g = np.sin(smooth * np.pi / 2), np.cos(smooth * np.pi / 2)
    master = 0.78 + 0.22 * smooth
    bus = MIX["engine"]
    for (name, mode, signal, native) in loops:
        band = 0 if mode == "idle" else BANDS.index(int(name.split("_")[1])) + 1
        gain = weights[band] * (1 if mode == "idle" else (on_g if mode == "on" else off_g))
        pos = np.cumsum(r_s / native) % len(signal)
        i0 = pos.astype(int)
        frac = pos - i0
        s = signal[i0] * (1 - frac) + signal[(i0 + 1) % len(signal)] * frac
        mix[:n] += s * gain * master * bus

    # wind from the road speed (rough: first gear reaches 100 km/h at 11800 rpm)
    kmh = np.interp(ts, speed_t, speed_v)
    low = np.clip((kmh - 15) / 195, 0, 1) ** 1.25 * MIX["wind_low"]
    high = np.clip((kmh - 55) / 165, 0, 1) ** 1.5 * MIX["wind_high"]
    rate = 0.85 + 0.35 * np.clip(kmh / 220, 0, 1)
    for layer, gain in (("low", low), ("high", high)):
        signal = wind[layer]
        pos = np.cumsum(rate) % len(signal)
        i0 = pos.astype(int)
        frac = pos - i0
        mix[:n] += (signal[i0] * (1 - frac) + signal[(i0 + 1) % len(signal)] * frac) * gain

    rng = np.random.default_rng(7)

    def shot(kind, at, vol, speed=1.0, direct=False):
        clip = shots[kind][rng.integers(len(shots[kind]))]
        if speed != 1.0:
            clip = np.interp(np.arange(0, len(clip) - 1, speed), np.arange(len(clip)), clip)
        i = int(at * SR)
        m = min(len(clip), total - i)
        mix[i:i + m] += clip[:m] * vol * (1 if direct else bus)

    pops, bang_level = MIX["pops"], 0.8  # Sport exhaust
    for (at, r, ld, th, events) in script:
        for e in events:
            if e == "neutral":
                shot("click", at, MIX["click"], 0.9, True)
            elif e == "upshift":
                shot("click", at, MIX["click"], rng.uniform(0.96, 1.05), True)
                shot("shift", at + 0.015, MIX["shift"] * bang_level, rng.uniform(0.94, 1.08))
            elif e == "limiter":
                shot("limiter", at, MIX["limiter"] * bang_level, rng.uniform(0.95, 1.07))
            elif e == "downshift":
                shot("click", at, MIX["click"], rng.uniform(0.96, 1.05), True)
                for j in range(2):
                    shot("pop", at + 0.12 + j * rng.uniform(0.07, 0.16), pops * 0.75 * bang_level,
                         rng.uniform(0.9, 1.12))
            elif e == "overrun":
                u = 0.08
                while u < 1.8:
                    fade = 1 - u / 1.8
                    kind = "pop" if rng.random() < 0.45 else "crackle"
                    shot(kind, at + u, pops * bang_level * (0.55 + 0.45 * fade * rng.random()),
                         rng.uniform(0.82, 1.08))
                    u += rng.uniform(0.05, 0.1) if rng.random() < 0.35 else rng.uniform(0.14, 0.32)
    return mix


def main():
    os.makedirs(OUT, exist_ok=True)
    loops = []
    sig, native = engine_loop(IDLE_RPM, "idle", 11)
    loops.append(("idle", "idle", sig, native))
    for mode, base in (("on", 100), ("off", 200)):
        for i, rpm in enumerate(BANDS):
            sig, native = engine_loop(rpm, mode, base + i)
            loops.append((f"{mode}_{rpm}", mode, sig, native))

    wind = {"low": wind_loop("low", 301), "high": wind_loop("high", 302)}
    chunks, entries, cursor = [], [], 0
    gap = np.zeros(int(GAP * SR))
    pad = int(PAD * SR)
    every = loops + [(f"wind_{layer}", "wind", signal, 0) for layer, signal in wind.items()]
    for name, mode, sig, native in every:
        reps = np.arange(-pad, len(sig) + pad) % len(sig)
        segment = sig[reps]
        start = cursor / SR
        loop_start = (cursor + pad) / SR
        entries.append((name, mode, native, start, (cursor + len(segment)) / SR, loop_start,
                        loop_start + len(sig) / SR))
        chunks += [segment, gap]
        cursor += len(segment) + len(gap)
    loop_file = np.concatenate(chunks)
    write_wav(os.path.join(OUT, "RedlineI4_Loops.wav"), loop_file)

    rng = np.random.default_rng(2026)
    kinds = [("pop", 10, pop), ("crackle", 8, crackle), ("limiter", 5, limiter_crack),
             ("shift", 4, shift_bang), ("click", 6, click)]
    shots, shot_entries, chunks, cursor = {}, {}, [], 0
    lead = np.zeros(int(0.02 * SR))
    gap = np.zeros(int(0.12 * SR))
    for kind, count, make in kinds:
        shots[kind], shot_entries[kind] = [], []
        for _ in range(count):
            clip = make(rng)
            shots[kind].append(clip)
            start = (cursor + len(lead) // 2) / SR
            end = (cursor + len(lead) + len(clip) + len(gap) // 3) / SR
            shot_entries[kind].append((start, end))
            chunks += [lead, clip, gap]
            cursor += len(lead) + len(clip) + len(gap)
    shot_file = np.concatenate(chunks)
    write_wav(os.path.join(OUT, "RedlineI4_OneShots.wav"), shot_file)

    lines = ["--!strict",
             "-- GENERATED by tools/audio/make_engine_sounds.py - do not edit by hand.",
             "-- Where each clip sits (seconds) inside the two uploaded audio files.", "",
             "return table.freeze({", "\tloops = {"]
    winds = []
    for name, mode, native, start, stop, ls, le in entries:
        span = f"start = {start:.7f}, stop = {stop:.7f}, loopStart = {ls:.7f}, loopStop = {le:.7f}"
        if mode == "wind":
            winds.append(f"\t\t{name[5:]} = {{ {span} }},")
        else:
            lines.append(f'\t\t{{ name = "{name}", mode = "{mode}", rpm = {native:.2f}, {span} }},')
    lines.append("\t},")
    lines += ["\twind = {", *winds, "\t},"]
    lines.append("\tshots = {")
    for kind, ranges in shot_entries.items():
        body = ", ".join(f"NumberRange.new({a:.5f}, {b:.5f})" for a, b in ranges)
        lines.append(f"\t\t{kind} = {{ {body} }},")
    lines += ["\t},", "})", ""]
    data_path = sys.argv[sys.argv.index("--data") + 1] if "--data" in sys.argv else DATA
    with open(data_path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))

    ride = preview(loops, shots, wind)
    print(f"preview mix peak {np.max(np.abs(ride)):.2f}, over full scale {np.mean(np.abs(ride) > 1) * 100:.4f} %")
    write_wav(os.path.join(OUT, "RedlineI4_Preview.wav"), np.tanh(ride / 0.97) * 0.97)

    # the new effects on their own, for judging by ear: pops, crackles, shift bangs, clicks, wind rising
    demo, silence = [], np.zeros(int(0.45 * SR))
    for kind, picks in (("pop", 4), ("crackle", 3), ("shift", 2), ("click", 4)):
        for i in range(picks):
            demo += [shots[kind][i], silence]
        demo.append(silence)
    k = np.linspace(0, 1, 7 * SR)
    kmh = 220 * k
    low = np.clip((kmh - 15) / 195, 0, 1) ** 1.25 * MIX["wind_low"]
    high = np.clip((kmh - 55) / 165, 0, 1) ** 1.5 * MIX["wind_high"]
    pos = np.cumsum(0.85 + 0.35 * k).astype(int)
    demo.append(wind["low"][pos % len(wind["low"])] * low + wind["high"][pos % len(wind["high"])] * high)
    write_wav(os.path.join(OUT, "RedlineI4_EffectsDemo.wav"), np.concatenate(demo))

    # report
    print(f"loops file   {len(loop_file) / SR:6.1f} s  {os.path.getsize(os.path.join(OUT, 'RedlineI4_Loops.wav')) / 1e6:.2f} MB")
    print(f"one-shots    {len(shot_file) / SR:6.1f} s  {os.path.getsize(os.path.join(OUT, 'RedlineI4_OneShots.wav')) / 1e6:.2f} MB")
    print("name        rpm   firing(Hz) measured_peak(Hz)  rms(dB)  peak  seam_step/typical_step")
    for kind, clips in shots.items():
        c = clips[0]
        env = np.abs(c)
        rise = np.argmax(env > 0.5 * env.max()) / SR * 1000
        tail = (len(env) - np.argmax(env[::-1] > env.max() * 0.1)) / SR * 1000
        spec = np.abs(np.fft.rfft(c)) ** 2
        f = freqs(len(c))
        print(f"{kind:8s} rise {rise:5.2f} ms  to -20 dB {tail:6.1f} ms  crest {env.max() / rms(c):4.1f}  "
              f"below 300 Hz {spec[f < 300].sum() / spec.sum() * 100:3.0f} %")
    for name, mode, sig, native in loops:
        spec = np.abs(np.fft.rfft(sig))
        f = freqs(len(sig))
        firing = native / 30
        window = (f > firing * 0.25) & (f < firing * 6)
        strongest = f[window][np.argmax(spec[window])]
        at_firing = spec[np.argmin(np.abs(f - firing))]
        step = abs(sig[0] - sig[-1]) / (np.mean(np.abs(np.diff(sig))) + 1e-9)
        print(f"{name:10s} {native:6.0f} {firing:9.1f} {strongest:12.1f} (x{strongest / firing:4.2f}, fire/max "
              f"{at_firing / spec[window].max():.2f}) {20 * math.log10(rms(sig)):7.1f} {np.max(np.abs(sig)):5.2f} {step:6.2f}")


if __name__ == "__main__":
    main()

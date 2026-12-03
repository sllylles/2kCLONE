#!/usr/bin/env python3
"""Generates every sound effect and the music loops for THAW as 16-bit mono WAVs (procedural, no samples)."""
import numpy as np, wave, os, sys

SR = 22050
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(42)

def t(d): return np.arange(int(SR * d)) / SR

def env(n, a=0.005, r=0.1, shape=3.0):
    x = np.arange(n) / SR
    e = np.minimum(1.0, x / max(a, 1e-4))
    dur = n / SR
    e *= np.clip((dur - x) / max(r, 1e-4), 0, 1) ** 1.0
    return e

def lp(x, k):  # one-pole lowpass, k in (0,1]
    y = np.zeros_like(x); s = 0.0
    for i in range(len(x)):
        s += k * (x[i] - s); y[i] = s
    return y

def hp(x, k): return x - lp(x, k)

def bp_noise(n, lo, hi):
    w = rng.standard_normal(n)
    f = np.fft.rfft(w); fr = np.fft.rfftfreq(n, 1 / SR)
    f[(fr < lo) | (fr > hi)] = 0
    y = np.fft.irfft(f, n)
    return y / (np.max(np.abs(y)) + 1e-9)

def tone(f, d, kind="sine"):
    x = t(d); ph = 2 * np.pi * np.cumsum(np.broadcast_to(f, x.shape)) / SR
    if kind == "sine": return np.sin(ph)
    if kind == "tri": return 2 / np.pi * np.arcsin(np.sin(ph))
    if kind == "square": return np.sign(np.sin(ph)) * 0.6
    return np.sin(ph)

def bell(f, d, decay=4.0):
    x = t(d)
    y = np.sin(2 * np.pi * f * x) + 0.4 * np.sin(2 * np.pi * f * 2.76 * x) * np.exp(-x * decay * 2) + 0.25 * np.sin(2 * np.pi * f * 5.4 * x) * np.exp(-x * decay * 3)
    return y * np.exp(-x * decay) * np.minimum(1, x / 0.002)

def mix(*parts):
    n = max(len(p) for p, _ in parts)
    y = np.zeros(n)
    for p, off in parts:
        o = int(off * SR); m = min(len(p), n - o)
        if m > 0: y[o:o + m] += p[:m]
    return y

def pad_to(y, d):
    n = int(d * SR)
    return np.concatenate([y, np.zeros(max(0, n - len(y)))])[:n]

def save(name, y, vol=0.9, loop=False):
    y = np.asarray(y, dtype=np.float64)
    if loop:  # crossfade the tail into the head for a seamless loop
        n = int(0.15 * SR)
        y[:n] = y[:n] * np.linspace(0, 1, n) + y[-n:] * np.linspace(1, 0, n)
        y = y[:-n]
    m = np.max(np.abs(y)) + 1e-9
    y = y / m * vol
    data = (np.clip(y, -1, 1) * 32767).astype(np.int16)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(data.tobytes())

# --- snow crunch (several variations) ---
for k in range(4):
    n = int(SR * (0.11 + 0.03 * k))
    grains = np.zeros(n)
    for _ in range(40 + 10 * k):
        p = rng.integers(0, n - 200); L = rng.integers(30, 160)
        grains[p:p + L] += rng.standard_normal(L) * np.exp(-np.arange(L) / (L / 3)) * rng.uniform(0.3, 1)
    y = lp(hp(grains, 0.08), 0.45 - 0.05 * k) * env(n, 0.002, 0.06)
    save(f"crunch{k}", y, 0.55)

# --- ice crack: sharp transient + ringing ---
for k in range(3):
    d = 0.35
    click = np.zeros(int(SR * d)); click[:60] = rng.standard_normal(60) * np.linspace(1, 0, 60)
    ring = sum(np.sin(2 * np.pi * f * t(d)) * np.exp(-t(d) * (18 + 6 * i)) for i, f in enumerate([1900 + 300 * k, 3100 + 200 * k, 4700]))
    noise = bp_noise(int(SR * d), 1500, 7000) * np.exp(-t(d) * 30)
    save(f"crack{k}", hp(click * 3 + ring * 0.35 + noise * 0.6, 0.05), 0.75)

# --- shatter: falling glassy tinkles ---
for k in range(2):
    d = 0.9
    y = bp_noise(int(SR * 0.2), 2000, 9000) * np.exp(-t(0.2) * 25) * 0.8
    y = pad_to(y, d)
    for i in range(18):
        f = rng.uniform(2500, 6500)
        y = mix((y, 0), (bell(f, 0.25, 22) * rng.uniform(0.15, 0.4), rng.uniform(0.02, 0.5)))
    save(f"shatter{k}", y, 0.7)

# --- melt / steam hiss loop ---
d = 2.0
y = bp_noise(int(SR * d), 2500, 9000) * (0.8 + 0.2 * np.sin(2 * np.pi * 3 * t(d)))
y += bp_noise(int(SR * d), 200, 600) * 0.25
for i in range(25):  # sizzle pops
    y = mix((y, 0), (bp_noise(400, 3000, 8000) * np.exp(-np.arange(400) / 60) * 0.6, rng.uniform(0, d - 0.1)))
save("melt", y, 0.5, loop=True)

# --- drill loop ---
d = 1.5; x = t(d)
y = tone(140 + 6 * np.sin(2 * np.pi * 9 * x), d, "square") * 0.6 + bp_noise(len(x), 800, 4000) * 0.5
y *= 0.85 + 0.15 * np.sin(2 * np.pi * 22 * x)
save("drill", lp(y, 0.35), 0.5, loop=True)

# --- collect: tiny crystal pling ---
for k in range(3):
    save(f"collect{k}", bell([1568, 1760, 2093][k], 0.25, 14), 0.4)

# --- sell: cascading chimes + coin ---
y = np.zeros(1)
for i, f in enumerate([1047, 1319, 1568, 2093, 2637]):
    y = mix((y, 0), (bell(f, 0.6, 6), i * 0.06))
save("sell", y, 0.7)

# --- buy ---
save("buy", mix((bell(1319, 0.4, 9), 0), (bell(1976, 0.5, 7), 0.07)), 0.65)
# --- deny ---
save("deny", tone(180, 0.22, "square") * env(int(SR * 0.22), 0.005, 0.05) + tone(140, 0.22, "square") * 0.5 * env(int(SR * 0.22), 0.005, 0.05), 0.4)
# --- objective ---
save("objective", mix((bell(784, 0.7, 5), 0), (bell(1175, 0.8, 5), 0.12), (bell(1568, 1.0, 4), 0.24)), 0.6)
# --- discovery: bright arpeggio ---
y = np.zeros(1)
for i, f in enumerate([523, 659, 784, 1047, 1319]):
    y = mix((y, 0), (bell(f, 1.0, 3.5), i * 0.09))
save("discovery", y, 0.7)
# --- rare discovery: shimmering + low swell ---
d = 2.2
y = tone(130.8, d) * np.minimum(1, t(d) / 0.6) * np.exp(-t(d) * 1.2) * 0.5
for i, f in enumerate([784, 988, 1175, 1568, 1976, 2349, 3136]):
    y = mix((y, 0), (bell(f, 1.4, 2.5) * 0.8, i * 0.07))
for i in range(30):
    y = mix((y, 0), (bell(rng.uniform(3000, 6000), 0.3, 12) * 0.15, rng.uniform(0.3, 1.6)))
save("rare", y, 0.75)
# --- region complete fanfare ---
d = 4.0
y = np.zeros(int(SR * d))
chords = [[262, 330, 392], [349, 440, 523], [392, 494, 587], [523, 659, 784, 1047]]
for ci, ch in enumerate(chords):
    L = 0.55 if ci < 3 else 2.4
    for f in ch:
        part = (tone(f, L, "tri") * 0.5 + tone(f * 2, L) * 0.2) * env(int(SR * L), 0.02, L * 0.6)
        y = mix((y, 0), (part, ci * 0.5))
    y = mix((y, 0), (bell(ch[-1] * 2, 1.2, 3), ci * 0.5))
save("region", y, 0.8)
# --- house restored: warm two-note ---
save("restore", mix((bell(659, 1.0, 3), 0), (bell(988, 1.2, 3), 0.15), (tone(330, 1.0) * np.exp(-t(1.0) * 3) * 0.4, 0)), 0.6)
# --- gem pop ---
save("gem", mix((bell(2637, 0.4, 8), 0), (bell(3520, 0.4, 9), 0.05)), 0.5)
# --- engine loop (plow) ---
d = 1.2; x = t(d)
f = 55 + 3 * np.sin(2 * np.pi * 2 * x)
y = tone(f, d, "square") * 0.5 + tone(f * 2, d, "tri") * 0.4 + bp_noise(len(x), 100, 900) * 0.4
y *= 0.8 + 0.2 * np.abs(np.sin(2 * np.pi * 13.75 * x))
save("engine", lp(y, 0.12), 0.55, loop=True)
# --- blade scrape loop ---
save("blade", lp(bp_noise(int(SR * 1.3), 300, 3000), 0.3), 0.45, loop=True)
# --- heater hum loop ---
d = 2.0; x = t(d)
y = tone(98, d) * 0.6 + tone(196, d) * 0.25 + bp_noise(len(x), 1500, 5000) * 0.12
save("heater", y, 0.4, loop=True)
# --- door/enter vehicle clunk ---
save("clunk", lp(bp_noise(int(SR * 0.25), 60, 800), 0.2) * np.exp(-t(0.25) * 18), 0.6)
# --- ui click ---
save("click", bell(1800, 0.08, 40), 0.35)
# --- wind ambience loop ---
d = 8.0; x = t(d)
y = lp(rng.standard_normal(len(x)), 0.02) * (0.6 + 0.4 * np.sin(2 * np.pi * x / d) ** 2)
y += bp_noise(len(x), 300, 900) * 0.15 * (0.5 + 0.5 * np.sin(2 * np.pi * 2 * x / d))
save("wind", y, 0.35, loop=True)
# --- birds ---
for k in range(3):
    d = 0.6
    y = np.zeros(int(SR * d))
    for i in range(2 + k):
        L = 0.09
        f0 = rng.uniform(2800, 4200)
        f = f0 + 900 * np.sin(np.linspace(0, np.pi, int(SR * L))) * (1 if i % 2 else -1)
        y = mix((y, 0), (tone(f, L) * env(int(SR * L), 0.01, 0.04), i * 0.13))
    save(f"bird{k}", y, 0.3)

# --- music: gentle loop in C major, pad + bells + soft bass, 32 bars @ 72 bpm ---
def music(seed, chords, out, bpm=72, bars=16):
    r = np.random.default_rng(seed)
    beat = 60 / bpm
    d = bars * 4 * beat
    y = np.zeros(int(SR * (d + 3)))
    for b in range(bars):
        ch = chords[b % len(chords)]
        L = 4 * beat
        start = b * L
        for f in ch:  # warm pad with slow attack
            x = t(L + 1.5)
            p = (np.sin(2 * np.pi * f * x) + 0.3 * np.sin(2 * np.pi * f * 2.003 * x) + 0.2 * np.sin(2 * np.pi * f * 0.5 * x))
            p *= np.minimum(1, x / 1.2) * np.clip((L + 1.5 - x) / 1.5, 0, 1) * 0.16
            y = mix((y, 0), (p, start))
        y = mix((y, 0), (tone(ch[0] / 2, L, "tri") * env(int(SR * L), 0.05, 1.0) * 0.25, start))
        scale = [ch[0] * 2, ch[1] * 2, ch[2] * 2, ch[0] * 4, ch[1] * 4]
        for s in range(8):  # sparse music-box melody
            if r.random() < 0.55:
                y = mix((y, 0), (bell(r.choice(scale), 1.6, 2.2) * 0.22, start + s * beat / 2))
    n = int(SR * d)
    tail = y[n:]
    y = y[:n].copy()
    y[:len(tail)] += tail  # wrap the reverb tail to the start so it loops
    save(out, y, 0.55)

C, Am, F, G, Em, Dm = [262, 330, 392], [220, 262, 330], [175, 220, 262], [196, 247, 294], [165, 196, 247], [147, 175, 220]
music(1, [C, Am, F, G, C, Em, F, G], "music1")
music(2, [Am, F, C, G, Dm, Am, F, G], "music2")
print("audio written to", OUT)

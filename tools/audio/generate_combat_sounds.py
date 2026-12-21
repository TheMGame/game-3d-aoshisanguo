"""Bake short, dry weapon and material effects for Godot using NumPy and SciPy."""

from pathlib import Path
import wave

import numpy as np
from scipy import signal


OUT = Path(__file__).resolve().parents[2] / "client/assets/audio/combat"
RATE = 44100
T = np.arange(int(RATE * 0.65)) / RATE
RNG = np.random.default_rng(5719)


def noise(low, high):
    band = signal.butter(2, (low, high), btype="bandpass", fs=RATE, output="sos")
    x = signal.sosfilt(band, RNG.standard_normal(T.size))
    return x / x.std()


def burst(at, decay, low, high, rise=0.0006):
    t = np.maximum(0, T - at)
    return noise(low, high) * (1 - np.exp(-t / rise)) * np.exp(-t / decay)


def resonate(at, modes, decay):
    # Excite the material with one irregular contact. Different modes of the
    # same object damp at different rates, with high frequencies dying first.
    impulse = burst(at, 0.001, 70, 15000, 0.0001)
    result = np.zeros_like(T)
    for frequency, weight in modes:
        loss = np.exp(-1 / (RATE * decay * RNG.uniform(0.76, 1.19)))
        pole = 2 * loss * np.cos(2 * np.pi * frequency / RATE)
        ring = signal.lfilter([1], [1, -pole, loss * loss], impulse)
        result += weight * ring / max(1e-6, abs(ring).max())
    return result


def sweep(peak, width, scale):
    # The grip passes first, then the fast tip and the lower trailing eddy.
    out = np.zeros_like(T)
    for offset, spread, lo, hi, power in [
        (-0.85, 0.69, 320, 820, 0.16), (-0.34, 0.46, 1200, 3400, 0.31),
        (-0.08, 0.37, 2350, 6900, 0.25), (0.03, 0.42, 610, 1850, 0.56),
        (0.28, 0.55, 290, 690, 0.52), (0.52, 0.72, 105, 420, 0.32),
    ]:
        t = (T - peak - width * offset) / (spread * width)
        out += power * noise(lo * scale, hi * scale) * np.exp(-0.5 * t * t)
    return out


def save(name, x, seconds):
    # A few diffuse early reflections give the short impacts some depth.
    out = x.copy()
    for delay, level in [(0.013, 0.14), (0.023, -0.10), (0.037, 0.065), (0.056, 0.04)]:
        n = round(RATE * delay)
        out[n:] += level * x[:-n]
    out = out[:round(seconds * RATE)]
    out = signal.sosfilt(signal.butter(2, 56, "highpass", fs=RATE, output="sos"), out)
    out = np.tanh(1.55 * out / max(1e-6, abs(out).max()))
    out[:14] *= np.linspace(0, 1, 14)
    out[-512:] *= np.linspace(1, 0, 512)
    with wave.open(str(OUT / (name + ".wav")), "wb") as stream:
        stream.setparams((1, 2, RATE, 0, "NONE", "uncompressed"))
        stream.writeframes(np.rint(out * 28100).astype("<i2").tobytes())


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    steel = [(962, .22), (1772, .45), (2683, .27), (3826, .28), (5172, .16), (6494, .08)]
    shaft = [(215, .46), (507, .51), (1195, .33), (2293, .16)]
    board = [(103, .71), (176, .81), (285, .44), (468, .31), (754, .20)]

    save("blade", sweep(.096, .061, 1.14) + .23 * resonate(.081, steel, .055)
         + .17 * burst(.054, .048, 5100, 9000, .015), .26)
    save("spear", sweep(.075, .043, 1.41) + .48 * resonate(.011, shaft, .023)
         + .15 * burst(.002, .018, 1100, 5100), .20)
    save("axe", sweep(.105, .075, .63) + .44 * burst(.022, .032, 75, 415)
         + .22 * resonate(.087, steel, .035), .29)

    bow = .69 * burst(.001, .011, 800, 11700) + .53 * resonate(.003, shaft, .043)
    # A taut string rebounding against wood, with the brief hiss of fletching.
    for i, at in enumerate([.002, .0061, .0112, .0174, .0245, .0326, .0417, .0522]):
        bow += .56 * (.84 ** i) * burst(at, .003, 340, 4700, .00012)
    save("bow", bow + .39 * sweep(.074, .066, 1.64), .25)
    save("crossbow", .71 * burst(.0, .005, 1100, 13100, .0001)
         + .88 * resonate(.002, shaft, .024) + .45 * burst(.009, .015, 470, 6500)
         + .57 * burst(.012, .027, 160, 660) + .24 * sweep(.037, .032, 1.55), .14)

    impact = .85 * burst(.001, .009, 720, 10600, .00015) + .86 * burst(.002, .034, 80, 330)
    save("body", impact + .40 * burst(.003, .025, 260, 980)
         + .36 * burst(.019, .027, 1700, 4500) + .62 * resonate(.008, board, .024), .23)
    save("armor", .68 * impact + 1.32 * resonate(.001, steel, .113)
         + .46 * burst(.003, .029, 1300, 8400) + .68 * resonate(.019, shaft, .048)
         + .21 * burst(.034, .041, 4200, 9800), .53)
    splinters = sum(.32 * burst(at, .012, 1130, 5800) for at in [.006, .026, .031, .078, .099])
    save("timber", impact + 1.12 * resonate(.002, board, .084) + splinters
         + .47 * resonate(.026, shaft, .05) + .32 * burst(.018, .072, 82, 250), .41)
    save("arrow_hit", .57 * impact + .82 * resonate(.003, shaft, .038)
         + .51 * burst(.005, .022, 125, 460) + .21 * burst(.021, .018, 1300, 7000), .22)


if __name__ == "__main__":
    main()

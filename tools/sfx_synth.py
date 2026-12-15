"""Render the A7 layers as deterministic mono PCM with NumPy."""
import wave

if __package__:
    from . import theme_pack
else:
    import theme_pack

import numpy as np

RATE = 44100
# Score transcribed from audio.json layers. Each tuple gives the waveform,
# pitch or filter trajectory (Hz), relative gain, onset, decay and attack (ms).
# Expand chords, arpeggios and cascades into individual voices.
PATCHES = {
    "ui_hover": [("pink", 1400, .6, 0, 22), ("sin", 620, .6, 0, 18)],
    "ui_click": [("tri", (520, 360), 1, 0, 42), ("band", 1800, .5, 0, 14)],
    "ui_confirm": [("sin", 587, 1, 0, 85), ("tri", 880, .85, 45, 110), ("sin", 1760, .13, 45, 75)],
    "ui_cancel": [("tri", 440, 1, 0, 45), ("sin", 330, .9, 32, 60)],
    "ui_error": [("tri", 195, 1, 0, 55), ("tri", 165, .9, 75, 85)],
    "ui_open": [("pink", (900, 2200), .5, 0, 110, 20), ("sin", 740, .7, 0, 55)],
    "ui_close": [("pink", (1900, 750), .5, 0, 95, 16), ("sin", 310, .7, 35, 65)],
    "turn_ready": [("fm", 587, 1, 0, 220), ("sin", 880, .6, 35, 180)],
    "hour_chime": [("bell", 440, 1, 0, 500), ("sin", 220, .7, 0, 420), ("band", 1600, .3, 0, 18)],
    "mp_upkeep": [("sin", 440, 1, 0, 260, 40), ("sin", 659, .8, 0, 260, 40), ("tri", 1318, .3, 70, 190)],
    "step_walk": [("sin", (155, 62), 1, 0, 55), ("low", 1100, .6, 0, 45)],
    "step_water": [("band", (700, 1800), 1, 0, 130), ("sin", (920, 1280), .36, 8, 35),
                   ("sin", (1150, 1520), .27, 48, 35)],
    "step_fly": [("pink", (420, 980, 500), 1, 0, 120, 45), ("sin", (130, 85), .6, 0, 90)],
    "attack_melee": [("band", (1900, 550), 1, 0, 140, 30), ("saw", (480, 180), .8, 58, 70)],
    "attack_arc": [("tri", (260, 175), 1, 0, 95), ("band", (1100, 1750, 950), .6, 0, 210, 38)],
    "attack_line": [("sin", (1250, 340), 1, 0, 190), ("high", 2000, .5, 0, 160), ("sin", 880, .5, 0, 85)],
    "hit": [("sin", (145, 52), 1, 0, 115), ("band", 1350, .8, 0, 55)],
    "hit_strong": [("sin", (170, 45), 1, 0, 180), ("band", 1600, .85, 0, 85), ("fm", 1046, .46, 0, 210)],
    "hit_weak": [("sin", (125, 68), 1, 0, 95), ("low", 650, .6, 0, 40)],
    "hit_resist": [("sin", 980, 1, 0, 150), ("sin", 1495, .6, 0, 150), ("band", 2600, .6, 0, 22)],
    "unit_death": [("tri", (480, 140), 1, 0, 340), ("band", (1200, 450), .55, 0, 420, 55)] + [
        ("sin", hz, .27, 60 + i * 72, 160) for i, hz in enumerate([1480, 1860, 1240])],
    "master_death": [("sin", (120, 36), 1, 0, 780), ("saw", 146.8, .55, 0, 820, 60),
                     ("low", 500, .65, 0, 650)] + [
        ("fm", hz, .42, 60 + i * 120, 330) for i, hz in enumerate([1175, 988, 784, 587])],
    "summon": [("tri", (220, 440), 1, 0, 380, 140), ("sin", 587, .8, 180, 340),
               ("sin", 880, .6, 180, 340), ("band", (800, 2800), .4, 100, 260, 50)],
    "dismiss": [("sin", (660, 330), 1, 0, 260), ("band", (1500, 600), .6, 0, 300, 30)],
    "spell_earth": [("wobble", (95, 42), 1, 0, 480), ("low", 460, .9, 0, 440)] + [
        ("band", hz, .7, i * 95, 62) for i, hz in enumerate([900, 1500, 1130])],
    "spell_water": [("pink", (450, 1650, 620), 1, 0, 460, 65)] + [
        ("sin", hz, .6, i * 85, 180) for i, hz in enumerate([523, 659, 784, 1046])],
    "spell_fire": [("low", (350, 1500, 420), 1, 0, 440, 45), ("tri", (110, 72), .8, 0, 320)] + [
        ("high", hz, .52, ms, 38) for hz, ms in [(2500, 10), (3600, 86), (3100, 125), (2400, 245), (2900, 330)]],
    "spell_sky": [("high", 2200, 1, 0, 90), ("fm", (1900, 620), .7, 0, 220),
                  ("sin", 1175, .45, 65, 380), ("sin", 1760, .3, 65, 380)],
    "spell_heal": [("band", 900, .45, 0, 400, 100)] + [
        ("tri", hz, .8, i * 65, 260) for i, hz in enumerate([587, 659, 880, 1175])],
    "spell_status": [("ring", (540, 320), 1, 0, 360), ("band", 2100, .6, 140, 95),
                     ("sin", (130, 75), .9, 140, 120)],
    "level_up": [("fm", hz, 1, i * 80, 320) for i, hz in enumerate([587, 740, 880, 1175])] + [
        ("sin", hz, .16, 240, 340) for hz in [1760, 2349]],
    "tide_change": [("sin", (65, 115, 58), 1, 0, 540, 180), ("pink", (280, 1100, 360), 1, 0, 720, 140),
                    ("sin", 440, .4, 0, 480, 45), ("sin", 659, .3, 0, 480, 45)],
    "dialogue_advance": [("pink", 1650, .6, 0, 20), ("sin", 720, .65, 0, 18)],
}


def noise(rng, kind, hz, n):
    freq = np.fft.rfftfreq(n, 1 / RATE)
    spectrum = np.fft.rfft(rng.normal(size=n))
    if kind == "low":
        mask = np.exp(-(freq / hz) ** 2)
    elif kind == "high":
        mask = (1 - np.exp(-(freq / hz) ** 2)) * np.exp(-(freq / 5500) ** 2)
    else:
        mask = np.exp(-5 * (freq / hz - 1) ** 2)
        if kind == "pink":
            mask /= np.sqrt(freq + 50)
    signal = np.fft.irfft(spectrum * mask, n)
    return signal / (2 * signal.std())


def layer(rng, kind, pitch, decay, attack=4):
    n = round(RATE * (attack + decay) / 1000)
    ms = np.arange(n) * 1000 / RATE
    u = np.linspace(0, 1, n)
    points = np.atleast_1d(pitch)
    knots = np.linspace(0, 1, len(points))
    if kind in ("low", "high", "band", "pink"):
        # Crossfade filtered bands to follow the sweep.
        signal = np.zeros(n)
        for pos, hz in zip(knots, points):
            weight = np.maximum(0, 1 - abs(u - pos) * (len(points) - 1))
            signal += noise(rng, kind, hz, n) * np.sqrt(weight)
    else:
        phase = 2 * np.pi * np.cumsum(np.interp(np.sqrt(u), knots, points)) / RATE
        signal = np.sin(phase)
        if kind == "tri":
            signal -= np.sin(3 * phase) / 9
        elif kind == "saw":
            signal += .5 * np.sin(2 * phase) + .33 * np.sin(3 * phase)
        elif kind in ("bell", "fm"):
            mod = phase * (1214 / 440 if kind == "bell" else 2)
            index = (1.2 if kind == "bell" else .75) * np.exp(-2 * u)
            signal = np.sin(phase + index * np.sin(mod))
        elif kind == "ring":
            signal *= np.sin(phase * 1.5)
        elif kind == "wobble":
            signal *= .8 + .2 * np.cos(2 * np.pi * 18 * ms / 1000)
    envelope = np.sin(np.minimum(ms / attack, 1) * np.pi / 2) ** 2
    envelope *= np.maximum(0, 1 - np.maximum(ms - attack, 0) / decay) ** 3
    return signal * envelope


def render(name, spec):
    mix = np.zeros(round(RATE * spec["length_ms"] / 1000))
    rng = np.random.default_rng(list(name.encode()))
    for kind, pitch, gain, delay, *times in PATCHES[name]:
        start = round(RATE * delay / 1000)
        voice = layer(rng, kind, pitch, *times)
        tail = mix[start:start + len(voice)]
        tail += gain * voice[:len(tail)]
    mix *= np.minimum(np.arange(len(mix))[::-1] / (.006 * RATE), 1) ** 2
    peak = 32767 * 10 ** (spec["volume_db"] / 20)
    return np.rint(mix * (peak / np.max(np.abs(mix)))).astype("<i2")


def main():
    pack, _ = theme_pack.selected()
    specs = theme_pack.content(pack, "audio.json")["sfx"]
    directory = theme_pack.audio_dir(pack) / "sfx"
    directory.mkdir(parents=True, exist_ok=True)
    for name, spec in specs.items():
        samples = render(name, spec)
        with wave.open(str(directory / f"{name}.wav"), "wb") as out:
            out.setparams((1, 2, RATE, 0, "NONE", ""))
            out.writeframes(samples.tobytes())


if __name__ == "__main__":
    main()

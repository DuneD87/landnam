#!/usr/bin/env python3
"""Las tonadas de lira de las veladas (FireGathering): tres bucles sintetizados, sin grabaciones.

Cada cuerda es una Karplus-Strong (un chasquido de ruido que da vueltas por una línea de retardo y se va
apagando) pasada por la caja de la lira (unas resonancias graves). Las tonadas van en modo dórico y menor
pentatónico, con un bordón debajo; lo que resuena al acabar entra por el principio, así el bucle no se nota.
Escribe audio/effects/lyre_song_<n>.wav (mono, 16 bits, 24 kHz).

  python3 tools/audio/build_lyre_songs.py
"""
import os
import wave

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "audio", "effects")
RATE = 24000

# Por tonada: negras por minuto, tónica (Hz), y las notas (semitonos sobre ella, tiempos); None, silencio.
# "bass": un bordón por compás de [bar] tiempos.
SONGS = [
    {"bpm": 84, "root": 220.0, "bar": 4, "bass": [0, 0, -5, -2, 0, 3, -2, 0], "tune": [
        (0, 1), (3, .5), (5, .5), (7, 1), (5, .5), (3, .5), (2, 1), (0, .5), (2, .5), (3, 1), (0, 1),
        (7, 1), (9, .5), (10, .5), (12, 1), (10, .5), (7, .5), (9, 1), (7, .5), (5, .5), (7, 2),
        (12, 1), (10, .5), (9, .5), (7, 1), (5, 1), (3, .5), (5, .5), (7, 1), (5, .5), (3, .5), (2, 1),
        (0, .5), (3, .5), (2, .5), (-2, .5), (0, 1), (3, 1), (2, 1), (-2, 1), (0, 2)]},
    {"bpm": 112, "root": 246.9, "bar": 6, "bass": [0, -2, 0, -5, 3, -2, 0, 0], "tune": [
        (0, 1), (0, .5), (3, 1), (5, .5), (7, 1), (5, .5), (3, 1.5), (-2, 1), (0, .5), (3, 1), (2, .5), (0, 3),
        (7, 1), (7, .5), (10, 1), (7, .5), (5, 1), (7, .5), (3, 1.5), (5, 1), (3, .5), (0, 1), (-2, .5), (0, 3),
        (3, 1), (5, .5), (7, 1), (10, .5), (12, 1.5), (10, 1.5), (7, 1), (5, .5), (3, 1), (5, .5), (7, 3),
        (5, 1), (3, .5), (0, 1), (-2, .5), (3, 1), (2, .5), (0, 1.5), (-5, 1), (-2, .5), (0, 1), (0, .5), (0, 3)]},
    {"bpm": 66, "root": 196.0, "bar": 4, "bass": [0, -4, 3, -2, 0, -4, -5, 0], "tune": [
        (7, 1.5), (8, .5), (7, 1), (3, 1), (5, 1.5), (3, .5), (0, 2), (3, 1), (5, 1), (7, 1), (10, 1),
        (8, 1.5), (7, .5), (5, 2), (12, 1.5), (10, .5), (8, 1), (7, 1), (8, 1), (7, .5), (5, .5), (3, 2),
        (2, 1), (3, 1), (5, 1), (2, 1), (0, 1.5), (-1, .5), (0, 2)]},
]


def pluck(freq, seconds, bright, rng):
    n = int(RATE * seconds)
    period = RATE / freq
    size = int(period)
    line = rng.uniform(-1.0, 1.0, size)
    # El ataque, más apagado cuanto más suave el dedo.
    for _ in range(int(3 + 5 * (1.0 - bright))):
        line = 0.5 * (line + np.roll(line, 1))
    line -= line.mean()
    out = np.empty(n)
    decay = 0.5 * 0.9975 ** (220.0 / freq)
    done = 0
    while done < n:
        take = min(size, n - done)
        out[done:done + take] = line[:take]
        line = decay * (line + np.roll(line, -1))
        done += take
    # La afinación fina que se pierde al redondear el retardo, remuestreando.
    ratio = freq * size / RATE
    at = np.arange(int(n / max(ratio, 1.0)) - 1) * ratio
    out = np.interp(at, np.arange(n), out)
    fade = min(len(out), int(RATE * 0.3))
    out[-fade:] *= np.linspace(1.0, 0.0, fade)
    return out / (np.abs(out).max() + 1e-9)


def body(x):
    """La caja: unas resonancias anchas sumadas a la cuerda seca (en frecuencia; el bucle ya es circular)."""
    f = np.fft.rfftfreq(len(x), 1.0 / RATE)
    gain = 0.55 + sum(g * np.exp(-((f - c) / w) ** 2) for c, w, g in [(210, 70, .9), (420, 120, .6), (900, 300, .35)])
    gain *= 1.0 / (1.0 + (f / 5200.0) ** 4)
    gain[f < 70] = 0.0
    return np.fft.irfft(np.fft.rfft(x) * gain, len(x))


def render(song, seed):
    rng = np.random.default_rng(seed)
    beat = 60.0 / song["bpm"]
    total = sum(d for _, d in song["tune"])
    bars = int(np.ceil(total / song["bar"] - 1e-6))
    length = int(RATE * beat * bars * song["bar"])
    out = np.zeros(length)

    def add(at, freq, level, seconds, bright):
        note = pluck(freq, seconds, bright, rng) * level
        idx = (int(at * RATE) + np.arange(len(note))) % length
        np.add.at(out, idx, note)

    t = 0.0
    for semi, dur in song["tune"]:
        if semi is not None:
            strong = abs(t % song["bar"]) < 1e-6
            human = rng.uniform(0.0, 0.018)
            freq = song["root"] * 2.0 ** (semi / 12.0)
            add(t * beat + human, freq, (0.85 if strong else 0.62) * rng.uniform(0.88, 1.0), 2.6, 0.8 if strong else 0.5)
        t += dur
    for k in range(bars):
        semi = song["bass"][k % len(song["bass"])]
        low = song["root"] * 0.5 * 2.0 ** (semi / 12.0)
        add(k * song["bar"] * beat, low, 0.6, 3.6, 0.3)
        add((k * song["bar"] + song["bar"] / 2.0) * beat + 0.01, low * 1.5, 0.3, 2.8, 0.3)
    out = body(out)
    return out / np.abs(out).max() * 0.8


for i, song in enumerate(SONGS):
    data = render(song, 40 + i)
    path = os.path.join(OUT, "lyre_song_%d.wav" % (i + 1))
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes((data * 32767.0).astype("<i2").tobytes())
    rms = 20 * np.log10(np.sqrt(np.mean(data ** 2)))
    print("%s  %.1f s  %.1f dB" % (os.path.basename(path), len(data) / RATE, rms))

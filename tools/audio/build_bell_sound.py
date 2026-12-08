"""Toques de la campana del campanario (TowerBell): audio/effects/bell_toll_0N.wav.

Síntesis aditiva de una campana de bronce: los parciales de una campana de iglesia (hum, prime, tierce
menor, quint, nominal y los de arriba) con su caída (los agudos se apagan antes), cada uno en dos
frecuencias muy cercanas que baten como en una campana de verdad, y el golpe del badajo (un chasquido
de ruido filtrado). Cada variante cambia un poco la afinación y la fuerza del golpe.

    build/fauna_tools/bin/python tools/audio/build_bell_sound.py
"""
import os
import sys

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, lfilter

RATE = 44100
LENGTH = 7.0
# (razón con el nominal, amplitud, segundos hasta 1/e, batido en Hz)
PARTIALS = [
    (0.25, 0.55, 3.6, 0.35),  # hum
    (0.5, 0.65, 2.6, 0.5),  # prime
    (0.6, 0.5, 2.0, 0.8),  # tierce (tercera menor)
    (0.75, 0.25, 1.6, 0.6),  # quint
    (1.0, 0.9, 1.5, 1.1),  # nominal
    (1.25, 0.35, 0.9, 1.4),
    (1.5, 0.3, 0.7, 1.7),
    (2.0, 0.22, 0.45, 2.3),
    (2.6, 0.12, 0.3, 2.9),
    (3.2, 0.08, 0.2, 3.5),
]


def toll(nominal: float, strike: float, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    t = np.arange(int(RATE * LENGTH)) / RATE
    out = np.zeros_like(t)
    for ratio, amp, decay, beat in PARTIALS:
        f = nominal * ratio * (1.0 + rng.uniform(-0.004, 0.004))
        phase = rng.uniform(0, 2 * np.pi)
        env = np.exp(-t / decay) * amp
        # Dos modos casi iguales: el batido lento que se oye en las campanas.
        tone = np.sin(2 * np.pi * f * t + phase) + 0.6 * np.sin(2 * np.pi * (f + beat) * t + phase * 1.7)
        out += env * tone / 1.6
    # El golpe del badajo: ruido de banda media que dura unos milisegundos.
    noise = rng.normal(0, 1, t.size)
    b, a = butter(2, [800 / (RATE / 2), 5000 / (RATE / 2)], btype="band")
    click = lfilter(b, a, noise) * np.exp(-t / 0.012) * strike
    out += click
    # Ataque de 2 ms y cola que se funde a cero.
    attack = np.clip(t / 0.002, 0, 1)
    tail = np.clip((LENGTH - t) / 1.0, 0, 1)
    out *= attack * tail
    out /= np.max(np.abs(out)) * 1.12
    return (out * 32767).astype(np.int16)


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    folder = os.path.join(root, "audio", "effects")
    for i, (nominal, strike) in enumerate([(392.0, 1.2), (388.0, 1.5), (395.0, 1.0)]):
        path = os.path.join(folder, "bell_toll_%02d.wav" % (i + 1))
        wavfile.write(path, RATE, toll(nominal, strike, 17 + i))
        print("escrito", path)


if __name__ == "__main__":
    sys.exit(main())

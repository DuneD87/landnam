#!/usr/bin/env python3
"""Voz de los trasgos de las cuevas (Goblin), sintetizada con las mismas piezas que la de los espectros
(tools/audio/build_wraith_sounds.py): pulso glotal con formantes de vocal, trozos de las voces de dolor
del jugador (audio/combat/player_*, CC0). Secos, sin reverberación: salen también fuera de las cuevas.

El espectro es una garganta humana rota y grave; el trasgo es pequeño y chillón: voz alta y nasal
(formantes subidos), a borbotones de sílabas rápidas, con risitas y gruñidos de dientes.

Deja OGG mono en audio/monsters/goblin/ y añade sus fuentes a audio/monsters/credits.json.

  build/fauna_tools/bin/python tools/audio/build_goblin_sounds.py [--only=chatter,snarl,...]

Qué sale:
  chatter  parloteo de sílabas agudas y risitas (acecha, espera su turno, come)
  snarl    gruñido nasal entre dientes (aviso y ataque)
  screech  chillido agudo y corto (al descubrirte, llama a los demás)
  hurt     gañido corto
  death    chillido que se quiebra y acaba en estertor
"""
import argparse
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cthulhu_sounds as base  # noqa: E402
from build_cthulhu_sounds import RATE, highpass, lowpass, normalize  # noqa: E402
from build_wraith_sounds import contour, formant, glottal, human, mix_at  # noqa: E402

# Nariz: los formantes de la vocal subidos tanto (cabeza pequeña) y un pico nasal.
NOSE = 1.35


def nasal(x):
    """Un resonador estrecho hacia 2,6 kHz: el timbre de nariz tapada."""
    from scipy import signal
    r = np.exp(-np.pi * 180.0 / RATE)
    theta = 2 * np.pi * 2600.0 / RATE
    return x + signal.lfilter([1.0 - r], [1.0, -2 * r * np.cos(theta), r * r], x) * 1.6


def syllable(rng, f_top, dur, vowel):
    n = int(dur * RATE)
    f0 = contour(n, [(0, f_top * rng.uniform(0.8, 0.95)), (0.35, f_top), (1, f_top * rng.uniform(0.6, 0.85))])
    v = formant(glottal(f0, rng, fry=0.15, jitter=0.05), vowel, NOSE * rng.uniform(0.95, 1.1))
    v = nasal(v)
    return v * contour(n, [(0, 0), (0.12, 1), (0.7, 0.8), (1, 0)])


def build_chatter():
    for i in range(5):
        rng = np.random.default_rng(1100 + i)
        dur = rng.uniform(1.1, 1.9)
        x = np.zeros(int(dur * RATE))
        t = rng.uniform(0.0, 0.05)
        top = rng.uniform(220, 300)
        while t < dur - 0.2:
            d = rng.uniform(0.06, 0.13)
            s = syllable(rng, top * rng.uniform(0.85, 1.35), d, rng.choice(["e", "a", "o"]))
            mix_at(x, s / (np.abs(s).max() + 1e-9), t, rng.uniform(0.5, 1.0))
            # Ráfagas de parloteo con alguna pausa, y de vez en cuando una risita (tres sílabas que suben).
            if rng.random() < 0.15:
                for k in range(3):
                    r = syllable(rng, top * (1.4 + 0.15 * k), 0.07, "e")
                    mix_at(x, r / (np.abs(r).max() + 1e-9), t + d + 0.08 * k, 0.7)
                t += d + 0.3
            t += d + (rng.uniform(0.01, 0.05) if rng.random() < 0.75 else rng.uniform(0.15, 0.3))
        x = highpass(lowpass(x, 7000), 140)
        base.write("goblin/chatter_%02d" % (i + 1), normalize(x, 0.8), [])


def build_snarl():
    for i in range(5):
        rng = np.random.default_rng(1200 + i)
        dur = rng.uniform(0.5, 0.85)
        n = int(dur * RATE)
        f0 = contour(n, [(0, 90), (0.3, rng.uniform(120, 150)), (1, 80)])
        rasp = nasal(formant(glottal(f0, rng, fry=0.8, jitter=0.15), "e", NOSE))
        air = highpass(formant(rng.standard_normal(n), "e", NOSE * 1.1), 1200) * 0.6
        x = (rasp / (np.abs(rasp).max() + 1e-9) + air) * contour(n, [(0, 0), (0.07, 1), (0.6, 0.8), (1, 0)])
        # Entre dientes: el aire pasa a golpes rápidos.
        x *= 0.65 + 0.35 * np.sign(np.sin(2 * np.pi * rng.uniform(22, 30) * np.arange(n) / RATE))
        x = np.tanh(x * 2.0)
        x = highpass(lowpass(x, 7500), 120)
        base.write("goblin/snarl_%02d" % (i + 1), normalize(x), [])


def build_screech():
    for i in range(5):
        rng = np.random.default_rng(1300 + i)
        dur = rng.uniform(0.55, 0.85)
        n = int(dur * RATE)
        top = rng.uniform(520, 640)
        f0 = contour(n, [(0, top * 0.7), (0.12, top), (0.6, top * 1.05), (1, top * 0.75)])
        voices = np.zeros(n)
        for v, detune in enumerate([1.0, rng.uniform(0.96, 0.98), rng.uniform(1.02, 1.04)]):
            g = glottal(f0 * detune, rng, fry=0.2, jitter=0.04)
            voices += nasal(formant(g, "e", NOSE * 1.1)) * (1.0 if v == 0 else 0.5)
        x = np.tanh(voices / (np.abs(voices).max() + 1e-9) * 3.0)
        x *= contour(n, [(0, 0), (0.04, 1), (0.8, 0.85), (1, 0)])
        h = human("player_agony", [2, 4, 6], rng, 1.25)
        x = mix_at(x, highpass(h, 500) / (np.abs(h).max() + 1e-9), 0.0, 0.25)
        x = highpass(lowpass(x, 9000), 200)
        base.write("goblin/screech_%02d" % (i + 1), normalize(x), ["player_agony"])


def build_hurt():
    for i in range(5):
        rng = np.random.default_rng(1400 + i)
        dur = rng.uniform(0.25, 0.4)
        n = int(dur * RATE)
        f0 = contour(n, [(0, rng.uniform(420, 500)), (0.25, rng.uniform(380, 440)), (1, 180)])
        x = nasal(formant(glottal(f0, rng, fry=0.2, jitter=0.05), rng.choice(["a", "e"]), NOSE))
        x = np.tanh(x / (np.abs(x).max() + 1e-9) * 2.2) * contour(n, [(0, 0), (0.05, 1), (0.5, 0.7), (1, 0)])
        h = human("player_hurt", [2, 4, 6, 9], rng, 1.2)
        x = mix_at(x, h / (np.abs(h).max() + 1e-9), 0.0, 0.3)
        x = highpass(lowpass(x, 8000), 150)
        base.write("goblin/hurt_%02d" % (i + 1), normalize(x), ["player_hurt"])


def build_death():
    for i in range(3):
        rng = np.random.default_rng(1500 + i)
        wail_n = int(rng.uniform(0.7, 1.0) * RATE)
        f0 = contour(wail_n, [(0, 520), (0.15, 580), (0.6, 400), (1, 160)])
        wail = nasal(formant(glottal(f0, rng, fry=0.3, jitter=0.08), "e", NOSE))
        wail = np.tanh(wail / (np.abs(wail).max() + 1e-9) * 2.0)
        wail *= contour(wail_n, [(0, 0), (0.06, 1), (0.7, 0.6), (1, 0.25)])
        tail_n = int(rng.uniform(0.6, 0.9) * RATE)
        fry = formant(glottal(contour(tail_n, [(0, 50), (1, 20)]), rng, fry=1.0, jitter=0.25), "o", 1.1)
        fry *= contour(tail_n, [(0, 0.5), (0.6, 0.35), (1, 0)])
        x = np.concatenate([wail, fry / (np.abs(fry).max() + 1e-9) * 0.5])
        g = human("player_gurgle", [1, 2, 3], rng, 1.1)
        x = mix_at(x, lowpass(g, 3000) / (np.abs(g).max() + 1e-9), len(wail) / RATE - 0.15, 0.35)
        x = highpass(lowpass(x, 7000), 100)
        base.write("goblin/death_%02d" % (i + 1), normalize(x), ["player_gurgle"])


BUILDERS = {"chatter": build_chatter, "snarl": build_snarl, "screech": build_screech, "hurt": build_hurt,
    "death": build_death}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", default="")
    args = parser.parse_args()
    only = [s for s in args.only.split(",") if s] or list(BUILDERS)
    credits_path = os.path.join(base.OUT, "credits.json")
    data = json.load(open(credits_path)) if os.path.exists(credits_path) else {"clips": {}, "sources": {}}
    base.CREDITS.update(data["clips"])
    for name in only:
        print(name)
        BUILDERS[name]()
    combat = json.load(open(os.path.join(base.COMBAT, "credits.json")))
    sources = data.get("sources", {})
    for clips in base.CREDITS.values():
        for event in clips:
            for sid in sorted({c["source"] for c in combat["events"].get(event, [])}):
                meta = combat["sources"].get(str(sid))
                sources[str(sid)] = meta or {"url": "https://freesound.org/s/%d/" % sid,
                    "license": "http://creativecommons.org/publicdomain/zero/1.0/"}
    json.dump({"clips": base.CREDITS, "sources": sources}, open(credits_path, "w"), indent=1, ensure_ascii=False)


if __name__ == "__main__":
    main()

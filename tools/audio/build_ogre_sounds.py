#!/usr/bin/env python3
"""Voz del ogro de las cuevas (Ogre): el oso y el león de la fauna (audio/combat, CC0) bajados como una cinta
lenta, con una garganta sintetizada debajo (el pulso glotal de los espectros, tools/audio/build_wraith_sounds.py,
a 40-70 Hz), seco: sin reverberación, que sale también fuera de las cuevas. Es grande y pesado: todo más grave y más largo que el trasgo, con pecho.

Deja OGG mono en audio/monsters/ogre/ y añade sus fuentes a audio/monsters/credits.json.

  build/fauna_tools/bin/python tools/audio/build_ogre_sounds.py [--only=roar,grunt,...]

Qué sale:
  roar   rugido (al descubrirte, llama a los trasgos, y al atacar)
  grunt  gruñido corto con resoplido (espera su turno)
  hurt   bramido corto de dolor
  death  bramido que se ahoga en un estertor largo
"""
import argparse
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cthulhu_sounds as base  # noqa: E402
from build_cthulhu_sounds import RATE, clip, envelope, fit, highpass, lowpass, normalize, onset, slow  # noqa: E402
from build_wraith_sounds import contour, formant, glottal, mix_at  # noqa: E402


def throat(rng, n, f0_points, vowel="o", fry=0.6):
    """La garganta: pulso glotal grave con fritura y formantes bajados (caja de pecho enorme)."""
    f0 = contour(n, f0_points)
    v = formant(glottal(f0, rng, fry=fry, jitter=0.12), vowel, 0.62)
    return v / (np.abs(v).max() + 1e-9)


def chest(x, amount=0.3):
    """Un sub que sigue la envolvente: lo que se nota en el pecho."""
    n = len(x)
    env = envelope(x, 0.08)
    env /= env.max() + 1e-12
    t = np.arange(n) / RATE
    return x + np.sin(2 * np.pi * 38.0 * t) * env * amount


def animal(event, ids, rng, factor):
    x = clip(event, int(rng.choice(ids)))
    x = slow(x[onset(x):], factor)
    return x / (np.abs(x).max() + 1e-9)


def build_roar():
    for i in range(4):
        rng = np.random.default_rng(2100 + i)
        bear = animal("bear_roar", [1, 2, 3], rng, rng.uniform(0.62, 0.7))
        lion = animal("lion_roar", list(range(1, 10)), rng, rng.uniform(0.5, 0.58))
        n = int(min(len(bear), int(3.2 * RATE)))
        voice = throat(rng, n, [(0, 55), (0.2, rng.uniform(68, 78)), (0.7, 60), (1, 42)], "a", 0.5)
        voice *= contour(n, [(0, 0), (0.08, 1), (0.75, 0.8), (1, 0)])
        x = fit(bear, n) * 1.0 + fit(lion, n) * 0.55 + voice * 0.45
        x = chest(np.tanh(x * 1.4), 0.35)
        x = highpass(lowpass(x, 5500), 28)
        base.write("ogre/roar_%02d" % (i + 1), normalize(x), ["bear_roar", "lion_roar"])


def build_grunt():
    for i in range(5):
        rng = np.random.default_rng(2200 + i)
        g = animal("bear_growl", [1, 2, 3, 4, 5], rng, rng.uniform(0.6, 0.72))
        n = int(min(len(g), int(rng.uniform(0.9, 1.5) * RATE)))
        voice = throat(rng, n, [(0, 48), (0.3, rng.uniform(55, 62)), (1, 40)], "o", 0.9)
        voice *= contour(n, [(0, 0), (0.1, 1), (0.6, 0.7), (1, 0)])
        x = fit(g, n) * 0.9 + voice * 0.6
        # El resoplido por la nariz al acabar.
        huff = animal("bear_huff", [1, 2], rng, 0.7) if os.path.isdir(os.path.join(base.ROOT, "audio/combat/bear_huff")) else None
        if huff is not None:
            x = np.concatenate([x, np.zeros(int(0.1 * RATE))])
            x = mix_at(x, lowpass(huff[:int(0.6 * RATE)], 2500), n / RATE - 0.15, 0.5)
        x = chest(x, 0.25)
        x = highpass(lowpass(x, 4500), 30)
        base.write("ogre/grunt_%02d" % (i + 1), normalize(x, 0.8), ["bear_growl", "bear_huff"])


def build_hurt():
    for i in range(4):
        rng = np.random.default_rng(2300 + i)
        h = animal("bear_hurt", [1, 2, 3, 4], rng, rng.uniform(0.6, 0.7))
        n = int(min(len(h), int(rng.uniform(0.6, 0.9) * RATE)))
        voice = throat(rng, n, [(0, 90), (0.2, 80), (1, 45)], "a", 0.4)
        voice *= contour(n, [(0, 0), (0.05, 1), (0.5, 0.7), (1, 0)])
        x = np.tanh((fit(h, n) + voice * 0.5) * 1.6)
        x = highpass(lowpass(chest(x, 0.2), 6000), 35)
        base.write("ogre/hurt_%02d" % (i + 1), normalize(x), ["bear_hurt"])


def build_death():
    for i in range(3):
        rng = np.random.default_rng(2400 + i)
        d = animal("bear_death", [1, 2, 3], rng, rng.uniform(0.55, 0.62))
        n = int(min(len(d), int(2.4 * RATE)))
        voice = throat(rng, n, [(0, 70), (0.25, 62), (0.7, 40), (1, 22)], "o", 0.8)
        voice *= contour(n, [(0, 0), (0.06, 1), (0.7, 0.6), (1, 0)])
        x = fit(d, n) + voice * 0.5
        g = animal("player_gurgle", [1, 2, 3], rng, 0.55)
        x = np.concatenate([x, np.zeros(int(0.6 * RATE))])
        x = mix_at(x, lowpass(g, 2000), n / RATE - 0.5, 0.4)
        x = highpass(lowpass(chest(x, 0.3), 5000), 28)
        base.write("ogre/death_%02d" % (i + 1), normalize(x), ["bear_death", "player_gurgle"])


BUILDERS = {"roar": build_roar, "grunt": build_grunt, "hurt": build_hurt, "death": build_death}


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

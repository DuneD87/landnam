#!/usr/bin/env python3
"""Voz de los espectros de las cuevas (Wraith), sintetizada sobre voces CC0 que ya están en el repo.

Antes usaban los sonidos de puma y lince, y en grupo sonaban a gatos peleándose. Esta voz es humana pero
rota: una garganta que ya no respira bien. La fuente es un pulso glotal sintetizado (con fritura vocal:
pulsos irregulares a muy baja frecuencia) pasado por formantes de vocal, mezclado con trozos de las
voces de dolor del jugador (audio/combat/player_*, CC0) bajados de tono, y con reverberación de cueva.
Nada de barridos agudos y tonales: eso es lo que suena a gato.

Deja OGG mono en audio/monsters/wraith/ y añade sus fuentes a audio/monsters/credits.json.

  build/fauna_tools/bin/python tools/audio/build_wraith_sounds.py [--only=rattle,hiss,...]

Qué sale:
  rattle   estertor grave de garganta (acecha, espera su turno, come)
  hiss     bufido de aire con estertor (aviso, ataque, al toparse con el fuego)
  shriek   chillido ronco y desgarrado, de garganta humana (al lanzarse desde la pared o el techo)
  hurt     quejido corto y ahogado
  death    lamento que baja y acaba en gorgoteo
  crawl    chasquidos de articulaciones y dientes (mientras trepa)
"""
import argparse, json, os, sys

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cthulhu_sounds as base  # noqa: E402  (las mismas ayudas y el mismo credits.json)
from build_cthulhu_sounds import (RATE, bandpass, clip, envelope, fades, highpass, lowpass,  # noqa: E402
    normalize, reverb, slow)

# Formantes (Hz, ancho de banda) de las vocales que se usan.
VOWELS = {
    "a": [(750, 90), (1150, 110), (2500, 160), (3400, 250)],
    "o": [(480, 80), (850, 100), (2450, 160), (3300, 250)],
    "u": [(330, 70), (700, 90), (2300, 160), (3200, 250)],
    "e": [(500, 80), (1750, 120), (2550, 160), (3500, 250)],
}


def formant(source, vowel, shift=1.0):
    """La fuente por un banco de resonadores (los formantes de [vowel], subidos [shift] veces)."""
    out = np.zeros_like(source)
    for k, (f, bw) in enumerate(VOWELS[vowel]):
        f = min(f * shift, RATE * 0.45)
        r = np.exp(-np.pi * bw / RATE)
        theta = 2 * np.pi * f / RATE
        b = [1.0 - r]
        a = [1.0, -2 * r * np.cos(theta), r * r]
        out += signal.lfilter(b, a, source) / (1.0 + k * 0.6)
    return out


def glottal(f0, rng, fry=0.0, jitter=0.03):
    """Pulsos glotales que siguen la altura [f0] (array por muestra). [fry] (0..1): pulsos que se
    saltan y se agrupan de dos en dos, la voz de quien raspa la garganta."""
    n = len(f0)
    out = np.zeros(n)
    phase = 0.0
    i = 0
    while i < n:
        period = RATE / max(f0[i], 8.0) * (1.0 + rng.normal(0, jitter))
        if fry > 0.0 and rng.random() < fry * 0.5:
            period *= rng.uniform(1.6, 2.6)
        width = int(min(period * 0.6, RATE * 0.012))
        if width > 4:
            pulse = np.sin(np.linspace(0, np.pi, width)) ** 2 * rng.uniform(0.6, 1.0)
            end = min(n, i + width)
            out[i:end] += pulse[:end - i]
        i += max(int(period), 1)
        phase += 1
    return np.diff(out, prepend=0.0)


def human(event, ids, rng, factor):
    """Un trozo de las voces de dolor del jugador, bajado [factor] (< 1: más lento y grave)."""
    x = clip(event, int(rng.choice(ids)))
    x = x[base.onset(x):]
    return slow(x, factor)


def mix_at(dst, src, at, gain=1.0):
    start = int(at * RATE)
    end = min(len(dst), start + len(src))
    if end > start:
        dst[start:end] += src[:end - start] * gain
    return dst


def cave(x, seed, wet=0.22):
    return reverb(x, 0.45, wet, length=1.6, tone=3500.0, seed=seed, predelay=0.015)


def contour(n, points):
    """Curva por puntos (fracción del tiempo, valor) interpolada en [n] muestras."""
    t = np.linspace(0, 1, n)
    xs, ys = zip(*points)
    return np.interp(t, xs, ys)


# --- Sonidos -------------------------------------------------------------------------------------

def build_rattle():
    for i in range(5):
        rng = np.random.default_rng(100 + i)
        dur = rng.uniform(1.3, 2.4)
        n = int(dur * RATE)
        f0 = contour(n, [(0, rng.uniform(26, 34)), (0.5, rng.uniform(34, 48)), (1, rng.uniform(22, 30))])
        voice = formant(glottal(f0, rng, fry=0.9, jitter=0.12), rng.choice(["o", "u", "a"]), 0.85)
        breath = formant(rng.standard_normal(n) * 0.15, "a", 0.9)
        # Lo que gorgotea: la amplitud tiembla a 6-11 Hz.
        wobble = 0.6 + 0.4 * np.sin(2 * np.pi * rng.uniform(6, 11) * np.arange(n) / RATE + rng.uniform(0, 6))
        x = (voice * wobble + breath) * contour(n, [(0, 0), (0.12, 1), (0.75, 0.8), (1, 0)])
        g = human("player_gurgle", [1, 2, 3], rng, 0.62)
        x = mix_at(x, lowpass(g, 2500) * envelope(x, 0.1).max() / (np.abs(g).max() + 1e-9), 0.1, 0.35)
        x = highpass(lowpass(x, 3800), 60)
        base.write("wraith/rattle_%02d" % (i + 1), normalize(cave(x, 120 + i)), ["player_gurgle"])


def build_hiss():
    for i in range(5):
        rng = np.random.default_rng(200 + i)
        dur = rng.uniform(0.7, 1.1)
        n = int(dur * RATE)
        env = contour(n, [(0, 0), (0.06, 1), (0.45, 0.85), (1, 0)]) ** 1.3
        air = formant(rng.standard_normal(n), "e", rng.uniform(1.0, 1.25))
        air = highpass(air, 900) * 0.8
        f0 = contour(n, [(0, 40), (0.3, 55), (1, 30)])
        rasp = formant(glottal(f0, rng, fry=1.0, jitter=0.2), "a", 1.0)
        x = (air + rasp * 0.7) * env
        # Dientes apretados: el aire pasa a golpes.
        teeth = 0.7 + 0.3 * np.sign(np.sin(2 * np.pi * rng.uniform(14, 22) * np.arange(n) / RATE))
        x = lowpass(x * teeth, 7000)
        base.write("wraith/hiss_%02d" % (i + 1), normalize(cave(x, 220 + i, 0.18)), [])


def build_shriek():
    for i in range(5):
        rng = np.random.default_rng(300 + i)
        dur = rng.uniform(0.9, 1.4)
        n = int(dur * RATE)
        # Una garganta que grita sin aire: altura de voz humana (no de gato), rota y ronca.
        top = rng.uniform(260, 340)
        f0 = contour(n, [(0, top * 0.7), (0.15, top), (0.7, top * 0.92), (1, top * 0.6)])
        voices = np.zeros(n)
        for v, detune in enumerate([1.0, rng.uniform(0.94, 0.97), rng.uniform(1.03, 1.06)]):
            g = glottal(f0 * detune, rng, fry=0.35, jitter=0.06)
            voices += formant(g, "a", rng.uniform(1.05, 1.2)) * (1.0 if v == 0 else 0.6)
        breath = formant(rng.standard_normal(n), "a", 1.15) * 0.9
        x = voices + breath
        # Desgarro: saturación fuerte y modulación en anillo grave (lo que no es humano).
        x = np.tanh(x / (np.abs(x).max() + 1e-9) * 4.0)
        x *= 0.75 + 0.25 * np.sin(2 * np.pi * rng.uniform(55, 80) * np.arange(n) / RATE)
        x *= contour(n, [(0, 0), (0.05, 1), (0.8, 0.85), (1, 0)])
        h = human("player_agony", [1, 3, 5, 7, 10], rng, 0.8)
        x = mix_at(x, highpass(h, 300) / (np.abs(h).max() + 1e-9), 0.0, 0.3)
        # La toma de aire antes del grito: ruido al revés.
        gasp = formant(rng.standard_normal(int(0.25 * RATE)), "u", 1.4)
        gasp *= np.linspace(0, 1, len(gasp)) ** 2
        x = np.concatenate([gasp / (np.abs(gasp).max() + 1e-9) * 0.4, x])
        x = highpass(lowpass(x, 7500), 120)
        base.write("wraith/shriek_%02d" % (i + 1), normalize(cave(x, 320 + i, 0.25)), ["player_agony"])


def build_hurt():
    for i in range(5):
        rng = np.random.default_rng(400 + i)
        dur = rng.uniform(0.35, 0.55)
        n = int(dur * RATE)
        f0 = contour(n, [(0, rng.uniform(220, 280)), (0.3, rng.uniform(180, 210)), (1, 60)])
        voice = formant(glottal(f0, rng, fry=0.5, jitter=0.08), rng.choice(["a", "e"]), 1.05)
        voice = np.tanh(voice / (np.abs(voice).max() + 1e-9) * 2.5)
        x = voice * contour(n, [(0, 0), (0.05, 1), (0.5, 0.7), (1, 0)])
        h = human("player_hurt", [1, 3, 5, 8, 11], rng, 0.78)
        x = mix_at(x, h / (np.abs(h).max() + 1e-9), 0.0, 0.35)
        x = highpass(lowpass(x, 6000), 100)
        base.write("wraith/hurt_%02d" % (i + 1), normalize(cave(x, 420 + i, 0.18)), ["player_hurt"])


def build_death():
    for i in range(3):
        rng = np.random.default_rng(500 + i)
        wail_n = int(rng.uniform(1.2, 1.6) * RATE)
        f0 = contour(wail_n, [(0, 300), (0.2, 330), (1, 90)])
        wail = formant(glottal(f0, rng, fry=0.25, jitter=0.07), "o", 1.0)
        wail += formant(rng.standard_normal(wail_n), "o", 1.0) * 0.5
        wail = np.tanh(wail / (np.abs(wail).max() + 1e-9) * 2.0)
        wail *= contour(wail_n, [(0, 0), (0.08, 1), (0.7, 0.7), (1, 0.3)])
        tail_n = int(rng.uniform(1.0, 1.4) * RATE)
        fry = formant(glottal(contour(tail_n, [(0, 30), (1, 14)]), rng, fry=1.0, jitter=0.25), "u", 0.8)
        fry *= contour(tail_n, [(0, 0.6), (0.6, 0.4), (1, 0)])
        x = np.concatenate([wail, fry / (np.abs(fry).max() + 1e-9) * 0.6])
        g = human("player_gurgle", [1, 2, 3], rng, 0.7)
        x = mix_at(x, lowpass(g, 2500) / (np.abs(g).max() + 1e-9), len(wail) / RATE - 0.2, 0.4)
        x = highpass(lowpass(x, 5000), 60)
        base.write("wraith/death_%02d" % (i + 1), normalize(cave(x, 520 + i, 0.3)), ["player_gurgle"])


def build_crawl():
    for i in range(5):
        rng = np.random.default_rng(600 + i)
        n = int(rng.uniform(0.8, 1.3) * RATE)
        x = np.zeros(n)
        t = rng.uniform(0.0, 0.08)
        while t < n / RATE - 0.05:
            # Un chasquido: un golpe seco y corto, filtrado como hueso o como dientes.
            m = int(rng.uniform(0.004, 0.012) * RATE)
            click = rng.standard_normal(m) * np.exp(-np.linspace(0, rng.uniform(6, 12), m))
            lo = rng.uniform(900, 2200)
            click = bandpass(np.concatenate([click, np.zeros(int(0.03 * RATE))]), lo, lo * rng.uniform(2.5, 4.0))
            mix_at(x, click, t, rng.uniform(0.4, 1.0))
            # En ráfagas: dientes que castañetean y, de vez en cuando, una articulación.
            t += rng.uniform(0.025, 0.06) if rng.random() < 0.7 else rng.uniform(0.12, 0.3)
        x = fades(x, 0.01, 0.1)
        base.write("wraith/crawl_%02d" % (i + 1), normalize(cave(x, 620 + i, 0.2), 0.7), [])


BUILDERS = {"rattle": build_rattle, "hiss": build_hiss, "shriek": build_shriek, "hurt": build_hurt,
    "death": build_death, "crawl": build_crawl}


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

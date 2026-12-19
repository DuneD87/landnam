"""Corteza del yarumo (cecropia) a partir de la de la ceiba (Poly Haven CC0, chinese_hackberry_bark).

El yarumo tiene el fuste liso y blanquecino con anillos: las cicatrices de las hojas caídas, una
cada pocos centímetros. Aclara y desatura la corteza de la ceiba, alisa su relieve y le suma
anillos horizontales con algo de ondulación (en el color, el relieve y la rugosidad), repetibles
en vertical: un número entero de anillos por repetición.

    python3 tools/vegetation/make_cecropia_bark.py
"""
import math
import random
from pathlib import Path

from PIL import Image

TRUNK = Path(__file__).resolve().parents[2] / "textures/planet/vegetation/tree/trunk"
RINGS = 9  # anillos por repetición de la textura (bark_tile del preset)


def ring_profile(w, h, seed=7):
    """Por fila y columna: (oscuro de la cicatriz, pendiente del relieve) en [-1, 1]."""
    rng = random.Random(seed)
    rings = []
    for i in range(RINGS):
        rings.append({
            "y": (i + rng.uniform(-0.18, 0.18)) * h / RINGS,
            "width": rng.uniform(12.0, 22.0),
            "wave": rng.uniform(4.0, 11.0),
            "phase": rng.uniform(0.0, math.tau),
            "waves": rng.choice([1, 2, 3]),
            "depth": rng.uniform(0.7, 1.0),
        })
    return rings


def main():
    albedo = Image.open(TRUNK / "bark_kapok_albedo.jpg").convert("RGB")
    normal = Image.open(TRUNK / "bark_kapok_normal.jpg").convert("RGB")
    rough = Image.open(TRUNK / "bark_kapok_roughness.jpg").convert("L")
    w, h = albedo.size
    rings = ring_profile(w, h)
    a_px, n_px, r_px = albedo.load(), normal.load(), rough.load()
    out_a = Image.new("RGB", (w, h))
    out_n = Image.new("RGB", (w, h))
    out_r = Image.new("L", (w, h))
    oa, on, orr = out_a.load(), out_n.load(), out_r.load()
    base = (0.80, 0.79, 0.72)
    for x in range(w):
        # Centro de cada anillo en esta columna (ondulado y continuo al repetir en horizontal).
        centers = [(r, r["y"] + r["wave"] * math.sin(r["waves"] * math.tau * x / w + r["phase"])) for r in rings]
        for y in range(h):
            scar = 0.0
            slope = 0.0
            for r, cy in centers:
                d = (y - cy + h * 0.5) % h - h * 0.5  # distancia vertical con repetición
                g = math.exp(-(d / r["width"]) ** 2)
                scar = max(scar, g * r["depth"])
                slope += -2.0 * d / (r["width"] ** 2) * g * r["depth"] * r["width"] * 0.6
            cr, cg, cb = a_px[x, y]
            lum = (0.3 * cr + 0.59 * cg + 0.11 * cb) / 255.0
            # Corteza clara, casi gris blanquecina, con la textura de la ceiba muy suavizada.
            k = 0.55 + 0.6 * lum
            col = [base[i] * k for i in range(3)]
            dark = 1.0 - 0.3 * scar
            col = [c * dark for c in col]
            col[0] *= 1.0 - 0.04 * scar  # cicatriz algo verdosa
            oa[x, y] = tuple(max(0, min(255, int(c * 255))) for c in col)
            nr, ng, nb = n_px[x, y]
            nx = (nr / 255.0 * 2 - 1) * 0.45
            ny = (ng / 255.0 * 2 - 1) * 0.45 + max(-0.8, min(0.8, slope))
            nz = math.sqrt(max(0.05, 1.0 - nx * nx - ny * ny))
            ln = math.sqrt(nx * nx + ny * ny + nz * nz)
            on[x, y] = tuple(int((v / ln * 0.5 + 0.5) * 255) for v in (nx, ny, nz))
            rv = r_px[x, y] / 255.0
            orr[x, y] = int(255 * max(0.0, min(1.0, 0.55 + 0.25 * rv + 0.2 * scar)))
    out_a.save(TRUNK / "bark_cecropia_albedo.jpg", quality=92)
    out_n.save(TRUNK / "bark_cecropia_normal.jpg", quality=95)
    out_r.save(TRUNK / "bark_cecropia_roughness.jpg", quality=92)
    print("bark_cecropia_* escritos en", TRUNK)


if __name__ == "__main__":
    main()

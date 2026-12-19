#!/usr/bin/env python3
"""Máscara de emisión de los ojos de un monstruo de Meshy, sacada de su textura de color.

Los ojos se dan a mano (--eyes, píxeles de la textura de 2048: en Meshy la UV cambia con cada modelo) y
de cada uno se toma la mancha roja de alrededor (con el hueco de la pupila relleno), más un disco
mínimo por si el rojo no llega a cerrar el anillo. Se ensancha un poco y se suaviza. El rojo de las
encías no entra: la sangre está en manchas grandes que ningún ojo toca.

Espectro de las cuevas (Crimson Eyed Wraith): el tercer ojo de la frente, los dos de la cara y el de
cada palma (sacados con la posición 3D de cada mancha roja sobre la malla en reposo).

  build/fauna_tools/bin/python -I tools/monsters/make_eye_mask.py <albedo.png> <salida.png> \
      --eyes=988:1872,1027:53,1659:373,176:930,39:1938 [--size=512] [--debug=<png>]
"""
import argparse

import numpy as np
from PIL import Image, ImageFilter
from scipy import ndimage

## Ventana (px) alrededor de cada ojo donde se busca su rojo, y el disco que se pone siempre.
WINDOW = 24
MIN_RADIUS = 9


def red(a: np.ndarray) -> np.ndarray:
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    return (r > 0.35) & (r > g * 1.8) & (r > b * 1.8)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("albedo")
    ap.add_argument("out")
    ap.add_argument("--eyes", required=True)
    ap.add_argument("--size", type=int, default=512)
    ap.add_argument("--debug", default="")
    args = ap.parse_args()
    im = Image.open(args.albedo).convert("RGB")
    a = np.asarray(im).astype(float) / 255.0
    h, w = a.shape[:2]
    mask = red(a)
    keep = np.zeros((h, w), dtype=bool)
    yy, xx = np.mgrid[0:h, 0:w]
    for seed in args.eyes.split(","):
        x, y = (int(v) for v in seed.split(":"))
        x0, x1 = max(0, x - WINDOW), min(w, x + WINDOW + 1)
        y0, y1 = max(0, y - WINDOW), min(h, y + WINDOW + 1)
        window = ndimage.binary_fill_holes(mask[y0:y1, x0:x1])
        lab, _n = ndimage.label(window)
        # La mancha que toca el centro (o la más cercana a él).
        here = lab[y - y0, x - x0]
        if here == 0 and lab.max() > 0:
            dist = ndimage.distance_transform_edt(lab == 0, return_indices=True)[1]
            here = lab[dist[0][y - y0, x - x0], dist[1][y - y0, x - x0]]
        if here > 0:
            keep[y0:y1, x0:x1] |= lab == here
        keep |= (xx - x) ** 2 + (yy - y) ** 2 <= MIN_RADIUS * MIN_RADIUS
        print("ojo en (%d, %d)" % (x, y))
    keep = ndimage.binary_dilation(keep, iterations=3)
    out = Image.fromarray((keep * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2))
    out = out.resize((args.size, args.size), Image.LANCZOS)
    out.save(args.out)
    if args.debug:
        viz = np.asarray(im).copy()
        viz[keep] = [0, 255, 0]
        Image.fromarray(viz).save(args.debug)


main()

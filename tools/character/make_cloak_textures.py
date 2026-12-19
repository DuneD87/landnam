"""Weave the four cloaks. Run from the project root (NumPy, Pillow).

The atlas holds the shoulder wrap, pin and hanging panel in that order.
The same indexed pattern drives dye, relief, metal and roughness.
"""
from pathlib import Path
from math import cos, sin, tau

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUTPUT = Path("models/equipable")
SIZE = (1536, 2048)
# Ground, shadow, edging, two thread colours, bronze, patina.
PALETTES = {
    "wolfeater": "292f39 101620 141e2a a0adb8 e4e0cf c3c9cf 535a62",
    "bearpaw": "502e29 27191a 311e1c b57945 e3b97f d6974d 674128",
    "stormraven": "1c4859 101e2b 132f3f 6fabb2 d2ddcc c49554 5d4834",
    "dawn": "922c26 44161d 5c1a21 d89034 ffd985 edac4f 723824",
}


def ring(d, x, y, r, ink, width=0):
    bounds = (x-r, y-r, x+r, y+r)
    if width:
        d.ellipse(bounds, outline=ink, width=width)
    else:
        d.ellipse(bounds, fill=ink)


def bear(d):
    # Bilateral mask. Negative spaces separate the cheek, brow and muzzle.
    for sign in (-1, 1):
        def patch(ink, *points):
            d.polygon([(768 + sign*x, 1080+y) for x, y in points], fill=ink)

        patch(3, (0,-267),(111,-202),(173,-240),(234,-226),(269,-162),(235,-90),
              (271,45),(193,9),(226,114),(142,87),(119,186),(0,270))
        patch(1, (0,-237),(122,-168),(186,-210),(227,-177),(207,-101),
              (218,-22),(159,-54),(178,45),(115,18),(93,146),(0,226))
        patch(4, (0,-215),(100,-150),(36,-139),(0,-55))
        patch(3, (14,-51),(64,-120),(173,-150),(139,-111),(62,-65),(42,3))
        patch(4, (65,-53),(125,-86),(104,-49),(74,-37))
        patch(3, (0,-34),(80,70),(73,134),(14,160),(14,118),(57,76),(0,69))
        patch(4, (0,174),(45,160),(0,200))
        patch(3, (113,180),(276,68),(214,167),(50,253))
        patch(4, (19,294),(180,225),(112,292),(0,351))
    ring(d, 768, 781, 13, 4)


def wolf(d):
    # Long pointed ears, flared cheek fur and a tapering muzzle.
    for sign in (-1, 1):
        def patch(ink, *points):
            d.polygon([(768 + sign*x, 1090+y) for x, y in points], fill=ink)

        patch(3, (0,-164),(108,-132),(240,-306),(213,-61),(302,38),
              (226,19),(277,120),(188,94),(212,171),(0,340))
        patch(1, (0,-129),(106,-94),(204,-225),(172,-49),(227,-3),
              (143,-32),(199,67),(116,37),(140,104),(0,286))
        patch(4, (0,-101),(83,-80),(0,32))
        patch(3, (0,59),(126,-73),(95,-10),(26,88),(70,153),(0,140))
        patch(4, (47,80),(120,16),(101,66))
        patch(4, (143,72),(118,153),(18,265),(78,161))
        patch(3, (0,184),(43,175),(0,237))
        patch(4, (225,-110),(241,-188),(272,-67),(308,-21))
    ring(d,768,854,43,4)
    ring(d,768,838,35,0)


def raven(d):
    # Swept primaries on both wings and a head in profile.
    for s in (-1, 1):
        def feather(ink, *points):
            d.polygon([(768+s*x, 1050+y) for x, y in points], fill=ink)

        feather(3, (0,62),(137,-177),(485,-304),(393,-196),(159,-106),(74,77))
        feather(4, (146,-164),(463,-288),(347,-227),(155,-134),(55,-7))
        for i in range(5):
            x, y = 166-i*22, -85+i*50
            feather(4 if i % 2 == 0 else 3, (x,y),(406-i*47,y-99+i*9),
                    (344-i*41,y-25+i*8),(x-22,y+42))
        feather(3, (0,-47),(59,12),(30,124),(102,263),(34,229),(0,300))
        feather(1, (0,95),(53,208),(0,166))
    d.polygon([(710,1070),(723,960),(755,924),(814,928),(895,988),(811,980),
               (793,1001),(810,1082),(768,1120)], fill=4)
    d.polygon([(751,953),(800,948),(785,967)], fill=1)


def sun(d):
    for i in range(24):
        a = i*tau/24
        tip = 361 if i % 2 == 0 else 257
        d.polygon([(768+cos(a+b)*r, 1112+sin(a+b)*r)
                   for b, r in [(-.115,178),(0,tip),(.115,178),(0,209)]], 3 if i % 2 else 4)
    for r, ink in [(168,3),(153,1),(141,4),(116,3),(100,0),(78,3),(51,4)]:
        ring(d, 768, 1112, r, ink)
    for i in range(12):
        a = tau*(i+.5)/12
        ring(d, 768+cos(a)*316, 1112+sin(a)*316, 11, 4)


def pattern(name):
    mask = Image.new("L", SIZE)
    d = ImageDraw.Draw(mask)
    # Borders following the cut, including the pointed hems.
    for x, y, w, h, band in [(32,464,1472,1552,90),(24,24,1120,376,50)]:
        for i, ink in [(0,1),(6,3),(13,2),(band-10,3),(band,1),(band+5,0)]:
            d.rectangle((x+i,y+i,x+w-i,y+h-i), fill=ink)
        for side in (-1,1):
            cx = x+w/2+side*(w-band)/2
            cy = y+h/2+side*(h-band)/2
            for vertical in [True,False]:
                length = (h if vertical else w)-band
                count = round(length/(band*1.25))
                for k in range(count):
                    def point(a, b):
                        t = (k+a)*length/count
                        return (cx+b*band, y+band/2+t) if vertical else (x+band/2+t, cy+b*band)
                    for slope in (-1,1):
                        d.line([point(0,0),point(.5,.27*slope),point(1,0)], 3, band//10)
                    d.polygon([point(.39,0),point(.5,-.09),point(.61,0),point(.5,.09)],4)
    # Embroidered spine and pendant.
    for sign in (-1,1):
        for y in range(1460,1850,90):
            w = (1880-y)*.48
            d.line([(768+sign*w,y),(768,y+93),(768-sign*w,y)],3,9)
        for x in (194, 235):
            d.line([(768+sign*x,580),(768+sign*x,732)],3,5)
    {"wolfeater": wolf, "bearpaw": bear, "stormraven": raven, "dawn": sun}[name](d)
    # Pin face with a raised boss, ring of studs and enamel.
    for r, ink in [(176,6),(157,5),(147,6),(105,5),(96,1),(74,3),(62,5)]:
        ring(d, 1344, 212, r, ink)
    for i in range(12):
        a = tau*i/12
        ring(d, 1344+cos(a)*126, 212+sin(a)*126, 10, 5)
    return mask


def weave(name, palette):
    mask = pattern(name)
    m = np.asarray(mask)
    rng = np.random.default_rng(349)
    h, w = m.shape
    y, x = np.indices(m.shape, dtype=np.float32)
    twill = np.sin(2.1*y+np.sign((x//20)%2-.5)*x)
    yarn = rng.standard_normal(m.shape, dtype=np.float32)
    dye = np.ones_like(yarn)
    for n, strength in [(14,.08),(80,.046),(340,.037)]:
        noise = Image.fromarray(rng.standard_normal((n,n), dtype=np.float32))
        dye += np.asarray(noise.resize(SIZE, Image.Resampling.BICUBIC))*strength
    thread = (m==3)|(m==4)
    dye += yarn*.078 + twill*.052 + thread*(.14*np.sin(1.63*x+y*.65))
    # Darken under the shoulder wrap and the troughs of the main pleats.
    u = (x-768)/736
    v = (y-464)/1552
    dye *= np.where(v >= 0, (.61+.39*np.clip(v*5,0,1)) *
                    (.94+.11*np.cos(17*u+v)), 1)
    rgb = np.array([list(bytes.fromhex(c)) for c in palette.split()])
    color = np.clip(rgb[m]*dye[:,:,None],0,255).astype('uint8')
    ridge = np.array([0,5,11,45,57,100,26], dtype=np.uint8)[m]
    relief = np.asarray(Image.fromarray(ridge).filter(ImageFilter.GaussianBlur(2)), dtype=float)
    relief += twill*2.7 + yarn*3 + thread*6*np.sin(1.63*x+y*.65)
    dy, dx = np.gradient(relief/28)
    normal = np.stack([-dx,dy,np.ones_like(dy)], axis=2)
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)
    maps = dict(albedo=color, normal=(127.5+127.5*normal).astype('uint8'),
                roughness=np.clip(236 - thread*43 - (m>=5)*127 + yarn*8,0,255).astype('uint8'),
                metallic=np.where(m>=5,210,0).astype('uint8'))
    folder = OUTPUT / ("iron_age" if name == "wolfeater" else "bronze_age")
    for kind, pixels in maps.items():
        path = folder / f"{name}_cloak_{kind}.jpg"
        image = Image.fromarray(pixels)
        if kind in ("roughness","metallic"):
            image = image.resize((768,1024), Image.Resampling.LANCZOS)
        image.save(path, quality=94 if kind=="normal" else 90)
        settings = path.with_suffix(".jpg.import")
        if not settings.exists():
            settings.write_text('[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n'
                                '[params]\ncompress/mode=2\nmipmaps/generate=true\n'
                                f'compress/normal_map={int(kind=="normal")}\n')


if __name__ == "__main__":
    for garment, colors in PALETTES.items():
        weave(garment, colors)

"""Tailor cloaks in player skin space (Y up, +Z forwards), in metres.

python3 tools/character/build_cloaks.py build/cloaks/body.json build/cloaks
See docs/character_creation.md for baking and rendering. Requires NumPy.
"""
import argparse
import json
from pathlib import Path

import numpy as np
from numpy import cos, sin, pi

from make_cloak_textures import PALETTES, SIZE


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)


def smooth(a, b, x):
    t = np.clip((x-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def grid(columns, rows):
    return np.meshgrid(np.linspace(-1, 1, columns+1), np.linspace(0, 1, rows+1))


def sheet(pos, x, y):
    """Clockwise triangles and outward normals. Atlas coordinates in pixels."""
    down, across = np.gradient(pos, axis=(0, 1))
    rows, cols = x.shape
    a = np.arange(x.size).reshape(x.shape)[:-1, :-1].ravel()
    triangles = np.array([a,a+cols,a+1, a+1,a+cols,a+cols+1]).T.reshape(-1, 3)
    uv = np.stack([x,y], -1)/SIZE
    return pos.reshape(-1,3), unit(np.cross(across,down)).reshape(-1,3), uv.reshape(-1,2), triangles


def panel(name):
    u, v = grid(96, 76)
    edge = abs(u)
    if name == "stormraven":
        hem = -.395 + .31*edge + .028*cos(7*pi*u)
        flare = .043
    elif name == "dawn":
        hem = -.635 + .24*edge**1.4
        flare = .095
    else:
        hem = -.53 + .095*edge**3 + .013*sin(9*u)
        flare = .07
    # The centre lies flatter for the embroidery. Flutes fan out below
    # the hips and the selvedges curve forward behind the upper arms.
    wave = 17*u+v+.55*sin(6*u-3*v)
    pleat = (.005+.017*edge+.008*v)*(cos(wave)+.34*sin(1.9*wave))
    width = .30 + flare*v**2 - .028*sin(pi*v)
    x = width*(1.12*u-.12*u**3) + .008*v*sin(wave)
    y = (.622-.063*edge**2)*(1-v) + v*hem
    z = -.223 + .084*edge**3 - pleat - .026*v - .05*v**3
    z += .056*smooth(.50,.62,y)
    return sheet(np.stack([x,y,z], -1), 768+736*u, 464+1552*v)


def wrap(name, u, v):
    # Half an ellipse on either side of the spine, ending at the pin.
    a = u*(pi-.055)
    front = smooth(.4, 1, -cos(a))
    back = smooth(.35, 1, cos(a))
    reach = sin(v*pi*.53)
    x = sin(a)*(.123+.244*reach)
    y = .71-.205*v**1.55 - front*(.122+.036*v) - back*.104*v
    z = -.025-cos(a)*(.123+.121*reach)
    # Gather the front down the chest. Let the back lap the panel.
    z += front*(.026-.018*v)
    z -= back*.014
    # Clear the draped coif and the Wolf Eater's high right pauldron.
    y += .022*sin(pi*v)
    z -= cos(a)*.021*sin(pi*v)
    if name == "wolfeater":
        shoulder = smooth(.13,.33,-x)
        x -= .032*shoulder
        y += .032*shoulder
    ripple = .003*sin(13*a+3*v) + .005*sin(21*v+cos(5*a))
    x += sin(a)*ripple
    z -= cos(a)*ripple
    y += ripple*(1-v)
    if name == "stormraven":
        y += .04*v*cos(9*a)
    if name == "dawn":
        y -= .061*back*v
    return np.stack([x,y,z], -1)


def clasp():
    u, v = grid(48, 12)
    a = pi*u
    r = .001+.046*v
    depth = np.interp(v, [0,.34,.52,.67,.83,.94,1], [.025,.022,.012,.014,.01,.015,-.015])
    x, y = r*cos(a), r*sin(a)
    pos = np.stack([x,.451+y,.228+depth-.36*y], -1)
    return sheet(pos,1344+3500*x,212-3500*y)


def fur(name):
    """Comb tufts outwards along the wrap, past the hem at the shoulders."""
    rng = np.random.default_rng(126)
    count = 1350
    u = rng.uniform(-.91,.91,count)
    v = rng.uniform(.025,.92,count)
    p = wrap(name,u,v)
    across = unit(wrap(name,u+.001,v)-p)
    down = unit(wrap(name,u,v+.001)-p)
    n = unit(np.cross(across,down))
    down = unit(down+across*rng.normal(0,.23,(count,1)))
    s = np.linspace(0,1,4)[None,:,None]
    length = rng.uniform(.05,.13,(count,1,1))
    spine = p[:,None,:]+length*(s*down[:,None,:] + (.06+.35*sin(s*2.7))*n[:,None,:]
                                - s**2*np.array([0,.31,0]))
    side = unit(across + n*rng.normal(0,.38,(count,1)))*rng.uniform(.016,.039,(count,1))
    points = np.stack([spine-side[:,None,:],spine+side[:,None,:]],2)
    cells = rng.integers(8,size=(count,1,1))
    uv = np.empty((count,4,2,2))
    uv[:,:,:,0] = (cells+np.array([.02,.98]))/8
    uv[:,:,:,1] = .004+s*.492
    idx = np.arange(8*count).reshape(count,4,2)[:,:-1,0].ravel()
    tris = np.stack([idx,idx+2,idx+1,idx+1,idx+2,idx+3],-1)
    tint = [.43,.43,.42] if name == "wolfeater" else [.26,.154,.09]
    rgb = np.array(tint)*rng.uniform(.54,1.35,(count,1))
    colors = np.column_stack([rgb,np.ones(count)])
    return points.reshape(-1,3), n.repeat(8,axis=0), uv.reshape(-1,2), tris.reshape(-1,3), colors.repeat(8,axis=0)


class Tailor:
    def __init__(self, body):
        self.names = [b["name"] for b in body["bones"] + body["cloak"]]
        self.chains = np.array([self.names.index(b["name"]) for b in body["cloak"]]).reshape(7,8)
        self.heights = np.array([b["joint"][1] for b in body["cloak"]]).reshape(7,8)

    def skin(self, p, hanging):
        """Blend the wrap from spine to shoulders. The panel hands over
        gradually to neighbouring chains, at the midpoint of each link."""
        x, y, z = p.T
        weights = np.zeros((len(p),len(self.names)))
        swing = smooth(.55,.28,y) if hanging else np.zeros(len(p))
        shoulder = smooth(.085,.295,abs(x))*(1-swing)
        weights[:,self.names.index("mixamorig_Spine2")] = 1-swing-shoulder
        for sign, side in [(1,"Left"),(-1,"Right")]:
            share = shoulder*(sign*x>0)
            arm = .44*smooth(.17,.36,abs(x))
            weights[:,self.names.index("mixamorig_"+side+"Shoulder")] = share*(1-arm)
            weights[:,self.names.index("mixamorig_"+side+"Arm")] = share*arm
        if hanging:
            chain = np.interp(x, [-.37,-.277,-.15,0,.15,.277,.37], np.arange(7))
            for i, ids in enumerate(self.chains):
                h = self.heights[i]
                row = np.clip((h[0]-y)/(h[0]-h[1])-.5,0,len(h)-1)
                around = swing*np.maximum(1-abs(chain-i),0)
                weights[:,ids] = around[:,None]*np.maximum(1-abs(row[:,None]-np.arange(len(h))),0)
        bones = np.argsort(-weights, axis=1, kind="stable")[:,:8]
        return bones, np.take_along_axis(weights,bones,axis=1)

    def surface(self, parts):
        out = {k: [] for k in ("positions","normals","uvs","indices","influences","weights")}
        for hanging, (p,n,uv,tris,*colors) in parts:
            bones, weights = self.skin(p,hanging)
            tris = tris+len(out["positions"])//3
            for key, values in zip(out,(p,n,uv,tris,bones,weights)):
                out[key].extend(values.round(6).ravel().tolist())
            if colors:
                out["colors"] = colors[0].round(5).ravel().tolist()
                out["material"] = "res://models/equipable/stone_age/fur/fur_card.tres"
        return out

    def garment(self, name):
        u, v = grid(112,22)
        collar = sheet(wrap(name,u,v),584+560*u,24+376*v)
        surfaces = [self.surface([(True,panel(name)), (False,collar), (False,clasp())])]
        if name in ("bearpaw","wolfeater"):
            surfaces.append(self.surface([(False,fur(name))]))
        return dict(bones=self.names, surfaces=surfaces)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("body",type=Path)
    parser.add_argument("output",type=Path)
    args = parser.parse_args()
    tailor = Tailor(json.loads(args.body.read_text()))
    args.output.mkdir(parents=True,exist_ok=True)
    for name in PALETTES:
        path = args.output / f"{name}_cloak.json"
        path.write_text(json.dumps(tailor.garment(name),separators=(",",":")))

"""El pelo de una mascota (AnimalCompanion): mechones (tarjetas de pelo, como los de las prendas de piel,
build_fur_armor.card_part) sobre su cuerpo, sus orejas y su cola, que rompen la silueta lisa del modelo.

Lo llama export_pet_blend.py (--fur=tools/fauna/pet_fur.json) antes de exportar: los mechones salen en
el GLB como una malla más ("<cuerpo> · pelo", material "fur_card"), con su color en el color de los
vértices y los pesos de la piel de debajo, así que siguen la animación. En el juego llevan el shader de
las pieles (fur_card + fur_card_fringe) con el atlas models/equipable/stone_age/fur/fur_cards.png.

Vista previa sin ventana (Cycles), del .blend de la mascota:
    ~/tools/blender-5.2.3-linux-x64/blender -b <mascota.blend> --factory-startup -P tools/fauna/pet_fur.py -- \\
        --rig="Perro · rig" --prefix=nuca --fur=tools/fauna/pet_fur.json --render=<carpeta> [--views=front,three,side,back,top]

Cómo crece (lo que se ajusta en pet_fur.json, por mascota; medidas en metros del .blend):
 - Raíces repartidas por área sobre las mallas de "surfaces" (con los materiales que se dicen): "locks"
   mechones largos y "tufts" cortos entre ellos (la capa de debajo).
 - Sin pelo donde el albedo es oscuro ("dark", luminancia sRGB): ojos, nariz, boca; ni a menos de
   "clear_dark" de esos puntos en los huesos de "clear_bones" (que el flequillo no tape los ojos), ni en
   las plantas de las patas (normal hacia abajo a menos de "soles" del suelo). Salvo en los huesos de
   "clear_skip" (la mandíbula: la barba nace pegada al labio).
 - "density" (por malla): más o menos mechones que lo que le toca por área (la cola, más poblada).
 - "top" ({"lift", "noise", "droop", "width"}): multiplica eso donde la superficie mira hacia arriba (lomo,
   cuello, coronilla), para que el pelo de arriba vaya peinado y pegado.
 - Por región también "width" (ancho, sobre el general), "lift", "droop" y "density" (más mechones ahí:
   la cabeza, donde las mechas esculpidas del modelo son más altas).
 - "bare" (por malla: [x, y, z, umbral]): sin pelo en la cara cuya normal suavizada va hacia ese
   vector más que el umbral (el interior rosado de las orejas).
 - Cada raíz es de la región de su hueso con más peso ("regions", con comodines; si no, "default"): hacia
   dónde se peina ("comb": un vector en el marco del esqueleto, +Y hacia la cola, -Z abajo; o "along":
   a lo largo de su hueso) y lo largo ("length"). La dirección va por la superficie (con las normales
   suavizadas: el modelo de Meshy lleva mechones esculpidos que apuntan a todas partes) y un poco al azar
   ("noise"); el mechón se levanta "lift" radianes y cae "droop" de su largo por su peso.
 - "shells" ({"surfaces", "layers", "height", "spacing", "base", "clear", "skip_bones", "skip", "min_luma"}): capas de pelo sobre la piel
   (segundo material de la malla, fur_shell.gdshader en el juego): que entre los mechones no se vea el
   cuerpo del modelo, sino subpelo.
 - "envelope" ({"radius", "cap", "keep"}): la raíz sube hasta lo alto de las mechas esculpidas que tenga
   alrededor (si no, quedan debajo y se ve el pelo liso del modelo).
 - Color: el albedo bajo la raíz (lineal) por "shade". Pesos: los de la piel bajo la raíz, los 4 mayores.
"""

import fnmatch
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

## El atlas (render_fur_maps.py): 8 columnas; fila 0 mechones largos, fila 1 mechones cortos. En Godot la v
## va de la raíz (arriba de la celda) a la punta.
CARD_COLUMNS = 8
ATLAS = "models/animals/pet_fur/pet_fur_cards.png"
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
GRAVITY = np.array([0.0, 0.0, -1.0])
MATERIAL = "fur_card"
SHELL_MATERIAL = "fur_shell"


def load_config(path, prefix):
    with open(path if os.path.isabs(path) else os.path.join(ROOT, path)) as f:
        return json.load(f).get(prefix)


def normalized(v):
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.maximum(n, 1e-9)


def tangent(v, n):
    return v - n * np.sum(v * n, axis=1)[:, None]


# --- La superficie -------------------------------------------------------------------------------

class Surface:
    """Una malla en reposo, en el marco del esqueleto: triángulos, normales suavizadas, UV, material,
    albedo (sRGB, la imagen enlazada al color base) y pesos por hueso."""

    def __init__(self, obj, materials, bones, smooth_rounds, blur=1):
        dg = bpy.context.evaluated_depsgraph_get()
        ev = obj.evaluated_get(dg)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        self.name = obj.name
        mw = np.array(obj.matrix_world)
        co = np.zeros(len(me.vertices) * 3)
        me.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        self.points = co @ mw[:3, :3].T + mw[:3, 3]
        tris = np.zeros(len(me.loop_triangles) * 3, dtype=np.int64)
        me.loop_triangles.foreach_get("vertices", tris)
        loops = np.zeros(len(me.loop_triangles) * 3, dtype=np.int64)
        me.loop_triangles.foreach_get("loops", loops)
        mats = np.zeros(len(me.loop_triangles), dtype=np.int64)
        me.loop_triangles.foreach_get("material_index", mats)
        uv = np.zeros(len(me.loops) * 2)
        me.uv_layers.active.data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
        tris = tris.reshape(-1, 3)
        loops = loops.reshape(-1, 3)
        keep = np.isin(mats, materials)
        self.tris = tris[keep]
        self.tri_uv = uv[loops[keep]]
        self.tri_mat = mats[keep]
        ev.to_mesh_clear()
        self.normals = self._smooth_normals(smooth_rounds)
        # El albedo de cada material (filas desde abajo, sRGB).
        self.albedo = {}
        self.sharp = {}
        for index, mat in enumerate(obj.data.materials):
            self.sharp[index] = _albedo_pixels(mat)
            self.albedo[index] = _albedo_pixels(mat, blur)
        # Los pesos: vértice x hueso (los huesos de [bones]).
        self.weights = np.zeros((len(self.points), len(bones)))
        index = {name: i for i, name in enumerate(bones)}
        groups = {g.index: g.name for g in obj.vertex_groups}
        for v in obj.data.vertices:
            for g in v.groups:
                name = groups.get(g.group)
                if name in index:
                    self.weights[v.index, index[name]] = g.weight
        a, b, c = (self.points[self.tris[:, k]] for k in range(3))
        self.areas = 0.5 * np.linalg.norm(np.cross(b - a, c - a), axis=1)

    def _smooth_normals(self, rounds):
        """Las normales de la envoltura: las de los triángulos repartidas a sus vértices (soldados por
        posición: las costuras de UV no cortan) y suavizadas [rounds] veces con sus vecinos."""
        p, t = self.points, self.tris
        _, same = np.unique(np.round(p / 1e-5).astype(np.int64), axis=0, return_inverse=True)
        same = same.ravel()
        count = same.max() + 1
        wt = same[t]
        face = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
        n = np.zeros((count, 3))
        for k in range(3):
            np.add.at(n, wt[:, k], face)
        n = normalized(n)
        edges = np.concatenate([wt[:, [0, 1]], wt[:, [1, 2]], wt[:, [2, 0]]])
        for _ in range(rounds):
            acc = n.copy()
            np.add.at(acc, edges[:, 0], n[edges[:, 1]])
            np.add.at(acc, edges[:, 1], n[edges[:, 0]])
            n = normalized(acc)
        return n[same]

    def scatter(self, count, rng):
        """[count] puntos repartidos por área: (puntos, normales, albedo de la zona sRGB, pesos, luminancia
        del píxel justo debajo)."""
        if count <= 0 or len(self.tris) == 0:
            return None
        pick = rng.choice(len(self.tris), count, p=self.areas / self.areas.sum())
        r1, r2 = np.sqrt(rng.random(count)), rng.random(count)
        bary = np.stack([1.0 - r1, r1 * (1.0 - r2), r1 * r2], axis=1)
        corners = self.tris[pick]
        points = np.einsum("ij,ijk->ik", bary, self.points[corners])
        normals = normalized(np.einsum("ij,ijk->ik", bary, self.normals[corners]))
        uv = np.einsum("ij,ijk->ik", bary, self.tri_uv[pick])
        weights = np.einsum("ij,ijk->ik", bary, self.weights[corners])
        albedo = np.full((count, 3), 0.8)
        luma = np.full(count, 0.8)
        for mat in np.unique(self.tri_mat[pick]):
            mine = self.tri_mat[pick] == mat
            for table, sharp in ((self.albedo, False), (self.sharp, True)):
                pixels = table.get(int(mat))
                if pixels is None:
                    continue
                h, w = pixels.shape[:2]
                x = np.clip((uv[mine, 0] % 1.0) * w, 0, w - 1).astype(int)
                y = np.clip((uv[mine, 1] % 1.0) * h, 0, h - 1).astype(int)
                if sharp:
                    luma[mine] = pixels[y, x, :3] @ np.array([0.2126, 0.7152, 0.0722])
                else:
                    albedo[mine] = pixels[y, x, :3]
        return points, normals, albedo, weights, luma


def _albedo_pixels(mat, blur=1):
    """El albedo enlazado al color base de [mat] (filas desde abajo, sRGB), promediado en bloques de [blur]
    píxeles: el color de la zona, no el de la grieta pintada en la que cae la raíz."""
    if mat is None or mat.node_tree is None:
        return None
    for node in mat.node_tree.nodes:
        if node.type == "TEX_IMAGE" and node.image is not None \
                and any(link.to_socket.name == "Base Color" for link in node.outputs["Color"].links):
            image = node.image
            w, h = image.size
            pixels = np.zeros(w * h * 4, dtype=np.float32)
            image.pixels.foreach_get(pixels)
            pixels = pixels.reshape(h, w, 4)
            if blur > 1 and h % blur == 0 and w % blur == 0:
                pixels = pixels.reshape(h // blur, blur, w // blur, blur, 4).mean(axis=(1, 3))
            return pixels
    return None


# --- Alisar el modelo ----------------------------------------------------------------------------

def flatten(rig, meshes, cfg):
    """Funde con el cuerpo las mechas esculpidas del modelo (Meshy) donde va pelo nuestro: sin esto
    asoman entre los mechones como placas lisas ("pelo plastificado"). No borra nada (la piel es una
    malla cerrada: quedarían agujeros); alisa la superficie (Taubin, que no encoge) con una máscara: la
    cara (lo oscuro de la textura: ojos, nariz, boca, y "keep_radius" alrededor) y las cajas de "keep"
    (el morro) se quedan como están, con un borde suave. Modifica las mallas de [meshes] en sitio.
    cfg["flatten"] = {"<malla>": {"rounds", "keep_radius", "keep": [{"bones", "where"}], "feather"}}."""
    spec = cfg.get("flatten") if cfg else None
    if not spec:
        return
    by_name = {o.name: o for o in meshes}
    bones = [b.name for b in rig.data.bones if b.use_deform]
    for name, opts in spec.items():
        obj = by_name.get(name)
        if obj is None:
            continue
        me = obj.data
        if me.shape_keys is not None:
            print("FLATTEN %s: tiene shape keys, no se toca" % name)
            continue
        count = len(me.vertices)
        co = np.zeros(count * 3)
        me.vertices.foreach_get("co", co)
        co = co.reshape(-1, 3)
        mw = np.array(obj.matrix_world)
        world = co @ mw[:3, :3].T + mw[:3, 3]
        # Soldar por posición (las costuras de UV duplican vértices).
        _, same = np.unique(np.round(co / 1e-5).astype(np.int64), axis=0, return_inverse=True)
        same = same.ravel()
        welded = same.max() + 1
        pts = np.zeros((welded, 3))
        pts[same] = co
        wpts = np.zeros((welded, 3))
        wpts[same] = world
        ev = np.zeros(len(me.edges) * 2, dtype=np.int64)
        me.edges.foreach_get("vertices", ev)
        edges = same[ev.reshape(-1, 2)]
        edges = edges[edges[:, 0] != edges[:, 1]]
        # Lo oscuro de la textura: ojos, nariz, boca. Por triángulo y muestreando también su interior (el
        # modelo tiene pocos polígonos: un ojo pintado cabe dentro de un triángulo sin tocar sus esquinas).
        dark = np.zeros(welded, bool)
        me.calc_loop_triangles()
        tri_loops = np.zeros(len(me.loop_triangles) * 3, dtype=np.int64)
        me.loop_triangles.foreach_get("loops", tri_loops)
        tri_loops = tri_loops.reshape(-1, 3)
        tri_verts = np.zeros(len(me.loop_triangles) * 3, dtype=np.int64)
        me.loop_triangles.foreach_get("vertices", tri_verts)
        tri_verts = same[tri_verts.reshape(-1, 3)]
        tri_mat = np.zeros(len(me.loop_triangles), dtype=np.int64)
        me.loop_triangles.foreach_get("material_index", tri_mat)
        uv = np.zeros(len(me.loops) * 2)
        me.uv_layers.active.data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)[tri_loops]
        steps = 6
        bary = np.array([(i / steps, j / steps, 1.0 - (i + j) / steps)
                         for i in range(steps + 1) for j in range(steps + 1 - i)])
        for index, mat in enumerate(obj.data.materials):
            pixels = _albedo_pixels(mat)
            mine = np.flatnonzero(tri_mat == index)
            if pixels is None or len(mine) == 0:
                continue
            h, w = pixels.shape[:2]
            samples = np.einsum("sk,tkc->tsc", bary, uv[mine])
            x = np.clip((samples[..., 0] % 1.0) * w, 0, w - 1).astype(int)
            y = np.clip((samples[..., 1] % 1.0) * h, 0, h - 1).astype(int)
            luma = pixels[y, x, :3] @ np.array([0.2126, 0.7152, 0.0722])
            hit = mine[(luma < cfg.get("dark", 0.3)).any(axis=1)]
            dark[tri_verts[hit].ravel()] = True
        print("FLATTEN %s: %d vértices oscuros (cara)" % (name, dark.sum()))
        free = np.ones(welded)
        radius = opts.get("keep_radius", 0.05)
        if dark.any() and radius > 0.0:
            from mathutils import kdtree
            tree = kdtree.KDTree(int(dark.sum()))
            for i, p in enumerate(wpts[dark]):
                tree.insert(p, i)
            tree.balance()
            for i, p in enumerate(wpts):
                _, _, dist = tree.find(p)
                free[i] = min(free[i], smoothstep_np(dist / radius))
        # Las cajas que se quedan (el morro), por hueso con más peso y posición.
        if opts.get("keep"):
            weights = np.zeros((welded, len(bones)))
            index = {b: i for i, b in enumerate(bones)}
            groups = {g.index: g.name for g in obj.vertex_groups}
            for v in me.vertices:
                for g in v.groups:
                    b = groups.get(g.group)
                    if b in index:
                        weights[same[v.index], index[b]] = max(weights[same[v.index], index[b]], g.weight)
            owner = np.argmax(weights, axis=1)
            axes = {"x": 0, "y": 1, "z": 2}
            for box in opts["keep"]:
                pats = box.get("bones", ["*"])
                pats = pats if isinstance(pats, list) else [pats]
                hit = np.array([any(fnmatch.fnmatchcase(bones[b], pat) for pat in pats) for b in owner], bool)
                for axis, (lo, hi) in box.get("where", {}).items():
                    hit &= (wpts[:, axes[axis]] >= lo) & (wpts[:, axes[axis]] <= hi)
                free[hit] = 0.0
        # Borde suave de la máscara.
        degree = np.zeros(welded)
        np.add.at(degree, edges[:, 0], 1.0)
        np.add.at(degree, edges[:, 1], 1.0)
        degree = np.maximum(degree, 1.0)

        def neighbour_mean(values):
            acc = np.zeros_like(values)
            np.add.at(acc, edges[:, 0], values[edges[:, 1]])
            np.add.at(acc, edges[:, 1], values[edges[:, 0]])
            return acc / (degree[:, None] if values.ndim == 2 else degree)
        for _ in range(opts.get("feather", 3)):
            free = np.minimum(free, neighbour_mean(free) * 0.5 + free * 0.5)
        before = pts.copy()
        for _ in range(opts.get("rounds", 30)):
            for step in (0.5, -0.53):
                pts += step * free[:, None] * (neighbour_mean(pts) - pts)
        moved = np.linalg.norm(pts - before, axis=1)
        print("FLATTEN %s: %d vértices, se mueven %.3f de media, p90 %.3f, máx %.3f (libres %.0f %%)" % (
            name, welded, moved.mean(), np.quantile(moved, 0.9), moved.max(), 100.0 * (free > 0.5).mean()))
        me.vertices.foreach_set("co", pts[same].ravel())
        me.update()


def smoothstep_np(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


# --- Los mechones ---------------------------------------------------------------------------------

def cards(roots, normals, directions, lengths, widths, lift, roll, droop, row, rng, segments):
    """Tarjetas de pelo como build_fur_armor.card_part: una tira doblada desde su raíz por la superficie,
    levantada [lift] y que vuelve a posarse, cayendo [droop] de su largo por su peso, girada [roll] sobre
    su eje. UV de una celda al azar de la fila [row] del atlas (en Blender: v hacia arriba). Devuelve
    (vértices, triángulos, uv por esquina, índice de tarjeta por vértice)."""
    count = len(roots)
    s = np.linspace(0.0, 1.0, segments + 1)
    side = normalized(np.cross(normals, directions))
    across = side * np.cos(roll)[:, None] + normals * np.sin(roll)[:, None]
    spine = roots.copy()
    step = 1.0 / segments
    spines = [spine.copy()]
    for k in range(segments):
        angle = lift * (1.0 - (s[k] + step * 0.5) * 1.6)
        heading = directions * np.cos(angle)[:, None] + normals * np.sin(angle)[:, None]
        spine = spine + heading * (lengths * step)[:, None]
        spine = spine + GRAVITY * (np.broadcast_to(droop, lengths.shape) * lengths * step * (s[k] + step) * 2.0)[:, None]
        spines.append(spine.copy())
    cell = rng.integers(CARD_COLUMNS, size=count)
    flip = rng.random(count) < 0.5
    u0 = (cell + 0.02) / CARD_COLUMNS
    u1 = (cell + 0.98) / CARD_COLUMNS
    u0, u1 = np.where(flip, u1, u0), np.where(flip, u0, u1)
    v0, v1 = 0.5 * row + 0.004, 0.5 * row + 0.496
    vertices = []
    for k, spine in enumerate(spines):
        half = (widths * 0.5 * (1.0 - 0.15 * s[k]))[:, None]
        vertices.append(spine - across * half)
        vertices.append(spine + across * half)
    vertices = np.stack(vertices, axis=1).reshape(-1, 3)
    per = 2 * (segments + 1)
    base = (np.arange(count) * per)[:, None]
    quad = []
    for k in range(segments):
        a, b, c, d = 2 * k, 2 * k + 1, 2 * k + 3, 2 * k + 2
        quad += [(a, c, b), (a, d, c)]
    quad = np.array(quad)
    tris = (base[:, None, :] + quad[None, :, :]).reshape(-1, 3)
    uv = np.zeros((count, per, 2))
    for k in range(segments + 1):
        v = v0 + (v1 - v0) * s[k]
        # Godot (v hacia abajo) -> Blender (v hacia arriba): el glTF le da la vuelta.
        uv[:, 2 * k] = np.stack([u0, np.full(count, 1.0 - v)], axis=1)
        uv[:, 2 * k + 1] = np.stack([u1, np.full(count, 1.0 - v)], axis=1)
    uv = uv.reshape(-1, 2)
    owner = np.repeat(np.arange(count), per)
    return vertices, tris, uv[tris].reshape(-1, 2), owner


def _regions(cfg, bones, owner_bone, points):
    """La región de cada raíz: la primera de "regions" (en orden) cuyo hueso ("bones", comodines) es el
    de la raíz y, si trae "where" ({"x"|"y"|"z": [desde, hasta]}, marco del esqueleto en reposo), en cuya
    caja está; si ninguna, "default". Lista de diccionarios, uno por raíz."""
    out = [None] * len(points)
    axes = {"x": 0, "y": 1, "z": 2}
    for region in cfg.get("regions", []):
        patterns = region["bones"] if isinstance(region["bones"], list) else [region["bones"]]
        match = np.array([any(fnmatch.fnmatchcase(bones[b], pat) for pat in patterns) for b in owner_bone], bool)
        for axis, (lo, hi) in region.get("where", {}).items():
            match &= (points[:, axes[axis]] >= lo) & (points[:, axes[axis]] <= hi)
        merged = {**cfg["default"], **region}
        for i in np.flatnonzero(match):
            if out[i] is None:
                out[i] = merged
    return [r if r is not None else cfg["default"] for r in out]


def _directions(cfg, rig, bones, owner_bone, points, normals, rng):
    """Hacia dónde se peina cada raíz (unitario, por la superficie), lo largo y lo que se levanta."""
    dirs = np.zeros_like(points)
    lengths = np.zeros(len(points))
    lifts = np.zeros(len(points))
    widths = np.ones(len(points))
    droops = np.zeros(len(points))
    regions = _regions(cfg, bones, owner_bone, points)
    lo, hi = cfg.get("lift", [0.1, 0.4])
    for i, region in enumerate(regions):
        if region["comb"] == "along":
            bone = rig.data.bones[bones[owner_bone[i]]]
            axis = np.array(bone.tail_local - bone.head_local)
            dirs[i] = axis / max(np.linalg.norm(axis), 1e-9)
        else:
            dirs[i] = region["comb"]
        lengths[i] = region["length"]
        lifts[i] = rng.uniform(*region.get("lift", [lo, hi]))
        widths[i] = region.get("width", 1.0)
        droops[i] = region.get("droop", cfg.get("droop", 0.3))
    # Arriba (lomo, cuello, coronilla: la normal hacia arriba), peinado y pegado ("top": cuánto se
    # levanta y cuánto se desordena allí, sobre lo de su región; en medio, a proporción).
    top = cfg.get("top")
    noise_scale = np.ones(len(points))
    if top:
        upness = np.clip((normals[:, 2] - 0.2) / 0.6, 0.0, 1.0)
        lifts *= 1.0 + (top.get("lift", 1.0) - 1.0) * upness
        droops *= 1.0 + (top.get("droop", 1.0) - 1.0) * upness
        widths *= 1.0 + (top.get("width", 1.0) - 1.0) * upness
        noise_scale = 1.0 + (top.get("noise", 1.0) - 1.0) * upness
    flat = tangent(dirs, normals)
    # Donde el peinado sale de la superficie (la panza para "abajo"): hacia la cola.
    weak = np.linalg.norm(flat, axis=1) < 0.25
    flat[weak] = tangent(np.tile([0.0, 1.0, -0.3], (weak.sum(), 1)), normals[weak])
    flat = normalized(flat)
    flat = normalized(tangent(flat + rng.normal(0.0, cfg.get("noise", 0.25), flat.shape) * noise_scale[:, None],
                              normals))
    return flat, lengths, lifts, widths, droops


def _envelope(roots, normals, surfaces, cfg):
    """Lo que hay que subir cada raíz para que quede encima de las mechas esculpidas del modelo (las de
    Meshy sobresalen varios cm de la piel y, si no, tapan los mechones: arriba se veía el pelo
    "plastificado" del modelo). Por raíz: hasta dónde llega la malla a menos de "radius" a lo largo de su
    normal suavizada (el percentil "keep"), sin pasar de "cap". Solo cuenta la malla que mira hacia el
    mismo lado (no la pata de al lado)."""
    env = cfg.get("envelope")
    if not env:
        return np.zeros(len(roots))
    from mathutils import kdtree
    pts = np.concatenate([s.points for s in surfaces])
    nrm = np.concatenate([s.normals for s in surfaces])
    tree = kdtree.KDTree(len(pts))
    for i, p in enumerate(pts):
        tree.insert(p, i)
    tree.balance()
    radius, cap, keep = env.get("radius", 0.05), env.get("cap", 0.05), env.get("keep", 0.9)
    out = np.zeros(len(roots))
    for i, (p, n) in enumerate(zip(roots, normals)):
        near = [idx for _, idx, _ in tree.find_range(p, radius)]
        if not near:
            continue
        near = np.array(near)
        near = near[nrm[near] @ n > 0.3]
        if len(near) == 0:
            continue
        h = (pts[near] - p) @ n
        out[i] = min(max(np.quantile(h, keep), 0.0), cap)
    return out


def _shells(surfaces, cfg, clear, bones):
    """Capas de pelo ("shells") sobre las mallas de cfg["shells"]["surfaces"]: copias de la superficie
    (alisada) separadas hacia fuera hasta "height", la primera opaca (tapa la piel del modelo con color
    de pelo) y las demás con pelos sueltos (fur_shell.gdshader: la altura de la capa va en la segunda
    UV). Fuera de ojos, nariz y boca (lo oscuro y "clear_dark" alrededor), del interior de las orejas
    ("bare") y de las plantas. (verts, tris, uv, uv2, color lineal, normales, pesos) o None."""
    sh = cfg.get("shells")
    if not sh:
        return None
    layers = sh.get("layers", 4)
    height = sh.get("height", 0.035)
    spacing = sh.get("spacing", 0.006)
    out = {k: [] for k in ("verts", "tris", "uv", "uv2", "color", "normal", "weight")}
    base = 0
    for surface in surfaces:
        if surface.name not in sh.get("surfaces", [surface.name]):
            continue
        P, N, T, TUV = surface.points, surface.normals, surface.tris, surface.tri_uv
        cent = P[T].mean(axis=1)
        cnorm = normalized(N[T].mean(axis=1))
        cuv = TUV.mean(axis=1)
        luma = np.full(len(T), 1.0)
        for mat in np.unique(surface.tri_mat):
            pixels = surface.sharp.get(int(mat))
            if pixels is None:
                continue
            mine = surface.tri_mat == mat
            h, w = pixels.shape[:2]
            x = np.clip((cuv[mine, 0] % 1.0) * w, 0, w - 1).astype(int)
            y = np.clip((cuv[mine, 1] % 1.0) * h, 0, h - 1).astype(int)
            luma[mine] = pixels[y, x, :3] @ np.array([0.2126, 0.7152, 0.0722])
        keep = luma >= cfg.get("dark", 0.3)
        if len(clear) and cfg.get("clear_dark", 0.0) > 0.0:
            reach = sh.get("clear", cfg["clear_dark"])
            for start in range(0, len(cent), 512):
                d = np.min(np.linalg.norm(cent[start:start + 512, None, :] - clear[None, :, :], axis=2), axis=1)
                keep[start:start + 512] &= d > reach
        keep &= ~((cnorm[:, 2] < -0.6) & (cent[:, 2] < cfg.get("soles", 0.1)))
        bare = cfg.get("bare", {}).get(surface.name)
        if bare is not None:
            keep &= cnorm @ np.array(bare[:3], dtype=float) < bare[3]
        # Sin capas donde manda alguno de "skip_bones" (la mandíbula: su textura es oscura y el modelo,
        # de pocos polígonos, dejaba placas planas bajo la boca).
        skip = [i for i, name in enumerate(bones) if name in sh.get("skip_bones", [])]
        owner = np.argmax(surface.weights[T].sum(axis=1), axis=1)
        if skip:
            keep &= ~np.isin(owner, skip)
        # Y en las cajas de "skip" ({"bones", "where", "facing_down"}): la cara (que se vea la pintada
        # del modelo) y lo que mira hacia abajo bajo la barbilla (ahí, barba de mechones).
        axes = {"x": 0, "y": 1, "z": 2}
        for box in sh.get("skip", []):
            pats = box.get("bones", ["*"])
            pats = pats if isinstance(pats, list) else [pats]
            hit = np.array([any(fnmatch.fnmatchcase(bones[b], pat) for pat in pats) for b in owner], bool)
            for axis, (lo, hi) in box.get("where", {}).items():
                hit &= (cent[:, axes[axis]] >= lo) & (cent[:, axes[axis]] <= hi)
            if "facing_down" in box:
                hit &= cnorm[:, 2] < -box["facing_down"]
            keep &= ~hit
        T, TUV, tmat = T[keep], TUV[keep], surface.tri_mat[keep]
        if len(T) == 0:
            continue
        # Un vértice por (vértice, uv): las costuras de UV se cortan, el resto se comparte.
        key = np.concatenate([T.reshape(-1, 1).astype(np.float64), np.round(TUV.reshape(-1, 2), 5)], axis=1)
        uniq, inverse = np.unique(key, axis=0, return_inverse=True)
        inverse = inverse.ravel()
        vid = uniq[:, 0].astype(np.int64)
        vuv = uniq[:, 1:]
        tri = inverse.reshape(-1, 3)
        # Pelos de "spacing" de lado: la UV del modelo escalada por su densidad media (uv por metro).
        a3 = 0.5 * np.linalg.norm(np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]), axis=1).sum()
        e1, e2 = TUV[:, 1] - TUV[:, 0], TUV[:, 2] - TUV[:, 0]
        auv = 0.5 * np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]).sum()
        scale = 1.0 / (spacing * math.sqrt(max(auv, 1e-12) / max(a3, 1e-12)))
        # Color: el albedo (por zonas) bajo cada vértice.
        mat_of = np.zeros(len(uniq), dtype=np.int64)
        mat_of[inverse] = np.repeat(tmat, 3)
        albedo = np.full((len(uniq), 3), 0.8)
        for mat in np.unique(mat_of):
            pixels = surface.albedo.get(int(mat))
            if pixels is None:
                continue
            mine = mat_of == mat
            h, w = pixels.shape[:2]
            x = np.clip((vuv[mine, 0] % 1.0) * w, 0, w - 1).astype(int)
            y = np.clip((vuv[mine, 1] % 1.0) * h, 0, h - 1).astype(int)
            albedo[mine] = pixels[y, x, :3]
        linear = np.clip(albedo, 0.0, 1.0) ** 2.2 * cfg.get("shade", 1.0)
        # Nunca más oscuras que "min_luma" (lineal): manchas pintadas de la textura (la barba, la boca)
        # no son pelo oscuro.
        luma_lin = linear @ np.array([0.2126, 0.7152, 0.0722])
        floor = sh.get("min_luma", 0.0)
        low = luma_lin < floor
        linear[low] *= (floor / np.maximum(luma_lin[low], 1e-4))[:, None]
        for i in range(layers + 1):
            t = i / layers
            lift = sh.get("base", 0.002) + height * t
            out["verts"].append(P[vid] + N[vid] * lift)
            out["tris"].append(tri + base)
            out["uv"].append(vuv * scale)
            out["uv2"].append(np.tile([t, 1.0], (len(vid), 1)))
            out["color"].append(linear)
            out["normal"].append(N[vid])
            out["weight"].append(surface.weights[vid])
            base += len(vid)
    if not out["verts"]:
        return None
    return {k: np.concatenate(v) for k, v in out.items()}


def grow(rig, meshes, cfg):
    """Los mechones de [cfg] (pet_fur.json) sobre las mallas de [meshes]: un objeto nuevo, hijo de [rig]
    con su modificador de esqueleto, o None si [cfg] no trae pelo."""
    if not cfg:
        return None
    rng = np.random.default_rng(cfg.get("seed", 7))
    bones = [b.name for b in rig.data.bones if b.use_deform]
    pose = rig.data.pose_position
    rig.data.pose_position = "REST"
    bpy.context.view_layer.update()
    by_name = {o.name: o for o in meshes}
    surfaces = []
    for name, materials in cfg["surfaces"].items():
        if name in by_name:
            surfaces.append(Surface(by_name[name], materials, bones, cfg.get("smooth_normals", 12),
                                    cfg.get("albedo_blur", 1)))
    rig.data.pose_position = pose
    total_area = sum(s.areas.sum() for s in surfaces)
    clear_bones = [bones.index(b) for b in cfg.get("clear_bones", []) if b in bones]
    parts = []
    dark_points = []
    # Zonas más pobladas ("density" en la región): se reparten de más y cada raíz se queda con la
    # probabilidad de su región entre la mayor.
    most = max([1.0] + [r.get("density", 1.0) for r in cfg.get("regions", [])])
    for row, key, segments, scale in ((0, "locks", 3, 1.0), (1, "tufts", 2, cfg.get("tuft_length", 0.5))):
        for surface in surfaces:
            count = int(round(cfg[key] * surface.areas.sum() / total_area * cfg.get("density", {}).get(surface.name, 1.0)
                              * most))
            got = surface.scatter(count, rng)
            if got is None:
                continue
            points, normals, albedo, weights, luma = got
            dark = luma < cfg.get("dark", 0.3)
            owner_bone = np.argmax(weights, axis=1)
            if clear_bones:
                near_face = np.isin(owner_bone, clear_bones)
                dark_points.append(points[dark & near_face])
            keep = ~dark
            if most > 1.0:
                wanted = np.array([r.get("density", 1.0) for r in _regions(cfg, bones, owner_bone, points)])
                keep &= rng.random(len(points)) < wanted / most
            keep &= ~((normals[:, 2] < -0.6) & (points[:, 2] < cfg.get("soles", 0.1)))
            # Sin pelo en la cara que mira hacia "bare" ([x, y, z, umbral]) de esa superficie: el interior
            # de las orejas.
            bare = cfg.get("bare", {}).get(surface.name)
            if bare is not None:
                keep &= normals @ np.array(bare[:3], dtype=float) < bare[3]
            parts.append((row, segments, scale, points[keep], normals[keep], albedo[keep], weights[keep],
                          owner_bone[keep]))
    clear = np.concatenate(dark_points) if dark_points else np.zeros((0, 3))
    verts_all, tris_all, uv_all, color_all, normal_all, weight_all = [], [], [], [], [], []
    offset = 0
    for row, segments, scale, points, normals, albedo, weights, owner_bone in parts:
        keep = np.ones(len(points), bool)
        if len(clear) and cfg.get("clear_dark", 0.0) > 0.0:
            reach = cfg.get("clear_dark", 0.0)
            # Lejos de ojos y nariz: la distancia al punto oscuro más cercano (por bloques).
            for start in range(0, len(points), 512):
                chunk = points[start:start + 512]
                d = np.min(np.linalg.norm(chunk[:, None, :] - clear[None, :, :], axis=2), axis=1)
                keep[start:start + 512] = d > reach
            # Los huesos de "clear_skip" (la mandíbula) no: la barba nace pegada al labio (lo oscuro
            # mismo ya se queda sin pelo).
            skip = [bones.index(b) for b in cfg.get("clear_skip", []) if b in bones]
            if skip:
                keep |= np.isin(owner_bone, skip)
        points, normals, albedo, weights, owner_bone = (a[keep] for a in (points, normals, albedo, weights, owner_bone))
        count = len(points)
        if count == 0:
            continue
        dirs, lengths, lift, width_scale, droop = _directions(cfg, rig, bones, owner_bone, points, normals, rng)
        lengths = lengths * scale * rng.uniform(0.6, 1.3, count)
        widths = lengths * rng.uniform(0.4, 0.55, count) * cfg.get("width", 1.0) * width_scale * (cfg.get("tuft_width", 1.4) if row == 1 else 1.0)
        roll = rng.uniform(0.1, 0.6, count) * rng.choice([-1, 1], count) if row == 0 else rng.uniform(-0.3, 0.3, count)
        lift_out = _envelope(points, normals, surfaces, cfg)
        if cfg.get("envelope"):
            print("FUR envolvente %s: media %.3f, p90 %.3f, máx %.3f" % ("locks" if row == 0 else "tufts",
                  lift_out.mean(), np.quantile(lift_out, 0.9), lift_out.max()))
        roots = points + normals * (lift_out - cfg.get("sink", 0.004))[:, None]
        v, t, uv, owner = cards(roots, normals, dirs, lengths, widths, lift, roll,
                                droop, row, rng, segments)
        tint = rng.uniform(0.9, 1.1, (count, 1))
        linear = np.clip(albedo, 0.0, 1.0) ** 2.2 * cfg.get("shade", 1.0) * tint * (cfg.get("tuft_shade", 0.85) if row == 1 else 1.0)
        verts_all.append(v)
        tris_all.append(t + offset)
        uv_all.append(uv)
        color_all.append(linear[owner])
        normal_all.append(normals[owner])
        weight_all.append(weights[owner])
        offset += len(v)
        print("FUR %s %d (%d triángulos)" % ("locks" if row == 0 else "tufts", count, len(t)))
    if not verts_all:
        return None
    verts = np.concatenate(verts_all)
    tris = np.concatenate(tris_all)
    uv = np.concatenate(uv_all)
    colors = np.concatenate(color_all)
    vnormals = np.concatenate(normal_all)
    weights = np.concatenate(weight_all)
    # uv va por esquina de triángulo (cards); la segunda UV, la altura de la capa (0 en los mechones).
    uv2 = np.zeros((len(uv), 2))
    tri_mat = np.zeros(len(tris), dtype=np.int64)
    shells = _shells(surfaces, cfg, clear, bones)
    if shells is not None:
        offset = len(verts)
        corner = shells["tris"].ravel()
        verts = np.concatenate([verts, shells["verts"]])
        tris = np.concatenate([tris, shells["tris"] + offset])
        uv = np.concatenate([uv, shells["uv"][corner]])
        uv2 = np.concatenate([uv2, shells["uv2"][corner]])
        colors = np.concatenate([colors, shells["color"]])
        vnormals = np.concatenate([vnormals, shells["normal"]])
        weights = np.concatenate([weights, shells["weight"]])
        tri_mat = np.concatenate([tri_mat, np.ones(len(shells["tris"]), dtype=np.int64)])
        print("FUR capas: %d vértices, %d triángulos" % (len(shells["verts"]), len(shells["tris"])))
    body = cfg.get("name", "pelo")
    me = bpy.data.meshes.new(body)
    me.from_pydata(verts.tolist(), [], tris.tolist())
    me.update()
    layer = me.uv_layers.new(name="UVMap")
    layer.data.foreach_set("uv", uv.ravel())
    # La segunda UV: la altura de la capa (fur_shell); en los mechones, 0.
    layer2 = me.uv_layers.new(name="Capa")
    layer2.data.foreach_set("uv", uv2.ravel())
    attr = me.color_attributes.new(name="Pelo", type="FLOAT_COLOR", domain="POINT")
    rgba = np.concatenate([colors, np.ones((len(colors), 1))], axis=1)
    attr.data.foreach_set("color", rgba.astype(np.float32).ravel())
    me.color_attributes.active_color = attr
    me.color_attributes.render_color_index = me.color_attributes.find("Pelo")
    me.normals_split_custom_set_from_vertices([tuple(n) for n in vnormals])
    me.materials.append(_material())
    if shells is not None:
        me.materials.append(_shell_material())
        me.polygons.foreach_set("material_index", tri_mat.astype(np.int32))
    obj = bpy.data.objects.new(body, me)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = rig
    obj.matrix_parent_inverse.identity()
    obj.matrix_world.identity()
    # Pesos: los 4 mayores de cada vértice, normalizados.
    top = np.argsort(-weights, axis=1)[:, :4]
    picked = np.take_along_axis(weights, top, axis=1)
    picked = picked / np.maximum(picked.sum(axis=1, keepdims=True), 1e-9)
    groups = {}
    for b in np.unique(top[picked > 0.0]):
        groups[b] = obj.vertex_groups.new(name=bones[b])
    # Una llamada por (hueso, peso) redondeado: los vértices de una tarjeta pesan lo mismo.
    keyed = {}
    for k in range(4):
        w = np.round(picked[:, k], 3)
        for vertex in np.flatnonzero(w > 0.0):
            keyed.setdefault((int(top[vertex, k]), float(w[vertex])), []).append(int(vertex))
    for (b, w), indices in keyed.items():
        groups[b].add(indices, w, "REPLACE")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    print("FUR %s: %d vértices, %d triángulos" % (body, len(verts), len(tris)))
    return obj


def _material():
    """En Blender, para la vista previa: el color de los vértices por la oclusión del atlas y su cobertura
    como alfa. En el juego se cambia por el shader de las pieles (fur_card)."""
    mat = bpy.data.materials.get(MATERIAL) or bpy.data.materials.new(MATERIAL)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = 0.75
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(ROOT, ATLAS), check_existing=True)
    tex.image.colorspace_settings.name = "Non-Color"
    tex.interpolation = "Closest"
    sep = nodes.new("ShaderNodeSeparateColor")
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Pelo"
    occ = nodes.new("ShaderNodeMapRange")
    occ.inputs["To Min"].default_value = 0.35
    mul = nodes.new("ShaderNodeMix")
    mul.data_type = "RGBA"
    mul.blend_type = "MULTIPLY"
    mul.inputs["Factor"].default_value = 1.0
    links.new(tex.outputs["Color"], sep.inputs["Color"])
    links.new(sep.outputs["Blue"], occ.inputs["Value"])
    links.new(attr.outputs["Color"], mul.inputs["A"])
    links.new(occ.outputs["Result"], mul.inputs["B"])
    links.new(mul.outputs["Result"], bsdf.inputs["Base Color"])
    links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def _shell_material():
    """En Blender, solo el color de los vértices (la vista previa); en el juego, fur_shell.gdshader."""
    mat = bpy.data.materials.get(SHELL_MATERIAL) or bpy.data.materials.new(SHELL_MATERIAL)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Pelo"
    links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


# --- Vista previa ---------------------------------------------------------------------------------

def render(rig, out_dir, views, rest=True):
    """Cycles sin ventana: el perro (en reposo, o en su pose de ahora si no [rest]) desde [views], con
    tres luces de área."""
    sc = bpy.context.scene
    meshes = [o for o in sc.objects if o.type == "MESH"]
    rig.data.pose_position = "REST" if rest else "POSE"
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ Vector(c) for o in meshes for c in o.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    centre = (lo + hi) / 2
    size = (hi - lo).length
    cam_data = bpy.data.cameras.new("Vista")
    cam = bpy.data.objects.new("Vista", cam_data)
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam_data.lens = 50
    for name, loc, energy in (("Clave", (2, -4, 5), 400), ("Relleno", (-4, -2, 2), 150), ("Contra", (0, 5, 4), 250)):
        light = bpy.data.lights.new(name, "AREA")
        light.energy = energy
        light.size = 3
        lo_ = bpy.data.objects.new(name, light)
        sc.collection.objects.link(lo_)
        lo_.location = centre + Vector(loc)
        lo_.rotation_euler = (centre - lo_.location).to_track_quat("-Z", "Y").to_euler()
    world = bpy.data.worlds.new("Vista")
    sc.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.05, 0.055, 0.06, 1)
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.cycles.device = "CPU"
    sc.cycles.transparent_max_bounces = 64
    sc.render.resolution_x = 760
    sc.render.resolution_y = 760
    sc.view_settings.view_transform = "Standard"
    # La cabeza mira a -Y.
    where = {"front": (0.0, -1.25, 0.25), "three": (0.75, -0.95, 0.3), "side": (1.3, 0.0, 0.2),
             "back": (-0.5, 1.2, 0.35), "top": (0.4, -0.5, 1.1), "face": (0.15, -0.6, 0.12)}
    os.makedirs(out_dir, exist_ok=True)
    for view in views:
        d = where[view]
        target = centre + (Vector((0, -0.55, 0.25)) if view == "face" else Vector())
        cam.location = target + Vector(d) * size
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out_dir, "fur_%s.png" % view)
        bpy.ops.render.render(write_still=True)
        print("RENDER", sc.render.filepath)


def main():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import export_pet_blend
    a = export_pet_blend.args()
    rig, meshes = export_pet_blend.prepare(a)
    cfg = load_config(a["fur"], a.get("prefix", "pet"))
    grow(rig, meshes, cfg)
    if a.get("render"):
        render(rig, a["render"], a.get("views", "front,three,side").split(","))


if __name__ == "__main__":
    main()

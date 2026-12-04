"""El esqueleto de Tuna (gata negra de ojos dorados) sobre la malla de Meshy, por script y repetible.

    ~/tools/blender-5.2.3-linux-x64/blender -b ~/Downloads/Meshy_AI_Golden_Eyed_Midnight_20261201_texture.blend \\
        --factory-startup -P tools/fauna/tuna_rig.py -- --out=~/Documents/Tuna/tuna_rig.blend [--preview=build/pet/tuna]

El .blend resultante va fuera del proyecto (dentro, el editor de Godot intenta importarlo y la importación
del GLB falla); de ahí, al juego: tools/fauna/import_pet.sh ~/Documents/Tuna/tuna_rig.blend "Gata · rig" tuna
(con LAYER="": las orejas van en los clips del cuerpo).

El .blend de Meshy trae solo la malla (sin esqueleto ni acciones), de pie a media zancada (una delantera y
una trasera adelantadas), con el tronco curvado y la cabeza girada ~90° a su izquierda. Así que:

1. La malla, de pie sobre z = 0 y mirando a -y (como Nuca: x a su izquierda).
2. Un esqueleto con los nombres del de Nuca (pet_anims y pet_ears funcionan igual) y seis vértebras de
   cola, colocado en esa pose: las patas siguen su eje (medido por conectividad), la cola su línea media,
   la cabeza los ojos (dorados en la textura), la nariz y las orejas.
3. Pesos automáticos (calor) a los huesos que deforman.
4. Se endereza con el propio esqueleto (columna, cuello y cabeza al frente; patas simétricas bajo los
   hombros y la cadera) y esa pose pasa a ser la de reposo, con la malla deformada.
5. Encima, los controles de Nuca: IK de dos huesos en cada pata (Pata delantera/trasera) con su polo
   (Codo/Rodilla), y la mano o el corvejón copiando el giro del control.

Medidas en unidades del esqueleto: la cruz a ~0,97 (en el juego, escala ~0,26: unos 25 cm).
"""

import math
import os
import sys
from collections import deque

import bpy
from mathutils import Matrix, Vector

# --- Dónde está cada cosa en la malla tal cual (ya girada y en el suelo: ver place_mesh) -------------
# Medido sobre la malla (tools: build/pet/tuna_measure en el scratch de la sesión; ver la memoria).
EYES = (Vector((0.336, -0.750, 1.034)), Vector((0.322, -0.586, 1.051)))
NOSE = Vector((0.427, -0.670, 0.946))
# Patas en el suelo (centro de la almohadilla) e índice de mano/corvejón.
PAWS = {"FR": (-0.038, -0.765), "FL": (0.178, -0.510), "HR": (-0.333, 0.008), "HL": (-0.031, 0.340)}

# Huesos que deforman, en la pose del modelo: nombre -> (cabeza, cola, padre).
BONES = {
    "Pelvis": ((-0.165, 0.40, 0.76), (-0.175, 0.10, 0.79), "Raíz"),
    "Lomo": ((-0.175, 0.10, 0.79), (-0.10, -0.28, 0.80), "Pelvis"),
    "Pecho": ((-0.10, -0.28, 0.80), (-0.02, -0.50, 0.83), "Lomo"),
    "Cuello": ((-0.02, -0.50, 0.83), (0.09, -0.67, 1.02), "Pecho"),
    "Cabeza": ((0.09, -0.67, 1.02), (0.40, -0.668, 0.985), "Cuello"),
    "Mandíbula": ((0.15, -0.668, 0.93), (0.385, -0.668, 0.855), "Cabeza"),
    "Oreja.L": ((0.175, -0.545, 1.15), (0.215, -0.512, 1.245), "Cabeza"),
    "Punta de oreja.L": ((0.215, -0.512, 1.245), (0.238, -0.489, 1.328), "Oreja.L"),
    "Oreja.R": ((0.195, -0.815, 1.14), (0.245, -0.875, 1.225), "Cabeza"),
    "Punta de oreja.R": ((0.245, -0.875, 1.225), (0.280, -0.924, 1.302), "Oreja.R"),
    # Delanteras: escápula + brazo hasta el codo, antebrazo hasta la muñeca, mano hasta la punta.
    "Hombro.R": ((-0.085, -0.53, 0.80), (-0.115, -0.615, 0.42), "Pecho"),
    "Antebrazo.R": ((-0.115, -0.615, 0.42), (-0.090, -0.690, 0.10), "Hombro.R"),
    "Mano.R": ((-0.090, -0.690, 0.10), (-0.040, -0.805, 0.025), "Antebrazo.R"),
    "Hombro.L": ((0.085, -0.50, 0.80), (0.105, -0.430, 0.42), "Pecho"),
    "Antebrazo.L": ((0.105, -0.430, 0.42), (0.105, -0.440, 0.10), "Hombro.L"),
    "Mano.L": ((0.105, -0.440, 0.10), (0.190, -0.545, 0.025), "Antebrazo.L"),
    # Traseras: muslo hasta la rodilla, pierna hasta el corvejón, pie (metatarso y almohadilla).
    "Muslo.R": ((-0.285, 0.33, 0.72), (-0.320, 0.13, 0.46), "Pelvis"),
    "Pierna.R": ((-0.320, 0.13, 0.46), (-0.333, 0.125, 0.175), "Muslo.R"),
    "Corvejón.R": ((-0.333, 0.125, 0.175), (-0.335, -0.030, 0.025), "Pierna.R"),
    "Muslo.L": ((-0.060, 0.33, 0.72), (-0.045, 0.27, 0.46), "Pelvis"),
    "Pierna.L": ((-0.045, 0.27, 0.46), (-0.055, 0.410, 0.18), "Muslo.L"),
    "Corvejón.L": ((-0.055, 0.410, 0.18), (-0.030, 0.270, 0.025), "Pierna.L"),
}
# Las dos patas de cada par, igual de largas (brazo o muslo, antebrazo o pierna): el codo y la rodilla se
# recolocan entre el hombro o la cadera y la muñeca o el corvejón medidos.
LEG_LENGTHS = {"F": (0.385, 0.335), "H": (0.30, 0.29)}
TAIL_BASE = Vector((-0.150, 0.47, 0.73))
SMOOTH_ITERATIONS = 20
TAIL_BONES = 6

LEGS = {
    "FL": ("Pata delantera.L", "Codo.L", "Hombro.L", "Antebrazo.L", "Mano.L"),
    "FR": ("Pata delantera.R", "Codo.R", "Hombro.R", "Antebrazo.R", "Mano.R"),
    "HL": ("Pata trasera.L", "Rodilla.L", "Muslo.L", "Pierna.L", "Corvejón.L"),
    "HR": ("Pata trasera.R", "Rodilla.R", "Muslo.R", "Pierna.R", "Corvejón.R"),
}

# De pie y simétrica: dónde quedan las puntas de las patas (x a cada lado del eje, y) en el reposo nuevo.
STANCE = {"F": (0.085, -0.73), "H": (0.095, 0.20)}


def args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = {}
    for a in argv:
        if a.startswith("--") and "=" in a:
            k, v = a[2:].split("=", 1)
            out[k] = v
    return out


def ctx_mode(obj, mode):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    if obj.mode != mode:
        bpy.ops.object.mode_set(mode=mode)


# --- 1. La malla ----------------------------------------------------------------------------------

def place_mesh():
    src = [o for o in bpy.data.objects if o.type == "MESH"][0]
    for o in list(bpy.data.objects):
        if o != src:
            bpy.data.objects.remove(o, do_unlink=True)
    src.name = "Gata · cuerpo"
    src.data.name = "Gata · cuerpo"
    me = src.data
    me.transform(src.matrix_world)
    src.matrix_world = Matrix.Identity(4)
    me.transform(Matrix.Rotation(math.radians(90), 4, "Z"))
    vs = [v.co for v in me.vertices]
    lo = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    hi = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    me.transform(Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z)))
    me.update()
    return src


def tail_centerline(body):
    """La línea media de la cola: vértices unidos a la punta (y máxima) por detrás de la grupa, por
    rebanadas de y."""
    me = body.data
    co = [v.co.copy() for v in me.vertices]
    adj = [[] for _ in co]
    for e in me.edges:
        a, b = e.vertices
        adj[a].append(b)
        adj[b].append(a)
    tip = max(range(len(co)), key=lambda i: co[i].y)
    seen = {tip}
    q = deque([tip])
    while q:
        i = q.popleft()
        for j in adj[i]:
            if j not in seen and co[j].y > 0.53:
                seen.add(j)
                q.append(j)
    pts = [co[i] for i in seen]
    line = [TAIL_BASE.copy()]
    y = 0.53
    while y < co[tip].y - 0.02:
        s = [p for p in pts if y <= p.y < y + 0.04]
        if s:
            line.append(sum(s, Vector()) / len(s))
        y += 0.04
    line.append(co[tip].copy())
    return line


def resample(line, n):
    """[n + 1] puntos a distancias iguales a lo largo de la polilínea."""
    seg = [(line[i + 1] - line[i]).length for i in range(len(line) - 1)]
    total = sum(seg)
    out = [line[0].copy()]
    for k in range(1, n):
        want = total * k / n
        acc = 0.0
        for i, s in enumerate(seg):
            if acc + s >= want:
                out.append(line[i].lerp(line[i + 1], (want - acc) / s))
                break
            acc += s
    out.append(line[-1].copy())
    return out


# --- 2. El esqueleto ------------------------------------------------------------------------------

COLLECTIONS = ("Cuerpo", "Cara y cola", "Deformación de patas", "Patas IK", "Dirección de articulaciones")


def collection_of(name):
    if name in ("Raíz", "Pelvis", "Lomo", "Pecho"):
        return "Cuerpo"
    if any(name.startswith(p) for p in ("Hombro", "Antebrazo", "Mano", "Muslo", "Pierna", "Corvejón")):
        return "Deformación de patas"
    return "Cara y cola"


def build_armature(body):
    arm = bpy.data.armatures.new("Gata · rig")
    rig = bpy.data.objects.new("Gata · rig", arm)
    bpy.context.scene.collection.objects.link(rig)
    arm.display_type = "STICK"
    rig.show_in_front = True
    for c in COLLECTIONS:
        arm.collections.new(c)
    ctx_mode(rig, "EDIT")
    eb = arm.edit_bones
    root = eb.new("Raíz")
    root.head, root.tail = (0, 0, 0), (0, -0.45, 0)
    root.use_deform = False
    defs = dict(BONES)
    for leg, (_ik, _pole, upper, lower, _foot) in LEGS.items():
        a, b = LEG_LENGTHS[leg[0]]
        joint, wrist = Vector(defs[upper][0]), Vector(defs[lower][1])
        knee = two_bone(joint, wrist, a, b, Vector(defs[upper][1]) * 2 - (joint + wrist) * 0.5)
        defs[upper] = (defs[upper][0], tuple(knee), defs[upper][2])
        defs[lower] = (tuple(knee), defs[lower][1], defs[lower][2])
    tail_pts = resample(tail_centerline(body), TAIL_BONES)
    parent = "Pelvis"
    for i in range(TAIL_BONES):
        name = "Cola.%02d" % (i + 1)
        defs[name] = (tuple(tail_pts[i]), tuple(tail_pts[i + 1]), parent)
        parent = name
    for name, (h, t, _p) in defs.items():
        b = eb.new(name)
        b.head, b.tail = h, t
    for name, (_h, _t, p) in defs.items():
        eb[name].parent = eb[p]
    # El giro de cada hueso: su z hacia arriba (columna, cabeza) o hacia delante (patas), para que los
    # ejes locales sean previsibles.
    for b in eb:
        if b.name == "Raíz":
            continue
        d = (b.tail - b.head).normalized()
        up = Vector((0, -1, 0)) if abs(d.z) > 0.7 else Vector((0, 0, 1))
        b.align_roll(up)
    for b in eb:
        arm.collections[collection_of(b.name)].assign(b)
    ctx_mode(rig, "OBJECT")
    return rig


def skin(body, rig):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    groups = {g.index: g.name for g in body.vertex_groups}
    empty = sum(1 for v in body.data.vertices if not any(g.weight > 0.01 for g in v.groups))
    print("WEIGHTS", len(groups), "grupos;", empty, "vértices sin peso")
    return empty


# Los pesos de calor cambian de golpe entre cabeza y cuello (en la mejilla) y entre las vértebras: al girar
# el cuello queda un pliegue. Se suavizan entre estos huesos (lo que suman en cada vértice no cambia).
SMOOTH_GROUPS = ("Pelvis", "Lomo", "Pecho", "Cuello", "Cabeza")
WEIGHT_ROUNDS = 12


def smooth_weights(body, groups=SMOOTH_GROUPS, rounds=WEIGHT_ROUNDS, k=0.5):
    import numpy as np
    me = body.data
    n = len(me.vertices)
    idx = {body.vertex_groups[g].index: j for j, g in enumerate(groups) if g in body.vertex_groups}
    w = np.zeros((n, len(groups)))
    for v in me.vertices:
        for g in v.groups:
            j = idx.get(g.group)
            if j is not None:
                w[v.index, j] = g.weight
    total = w.sum(axis=1)
    edges = np.array([e.vertices[:] for e in me.edges])
    deg = np.bincount(edges.ravel(), minlength=n).astype(float)
    deg[deg == 0] = 1
    live = total > 1e-6
    for _ in range(rounds):
        acc = np.zeros_like(w)
        np.add.at(acc, edges[:, 0], w[edges[:, 1]])
        np.add.at(acc, edges[:, 1], w[edges[:, 0]])
        w = w + k * (acc / deg[:, None] - w)
        s_ = w.sum(axis=1)
        w[live] *= (total[live] / np.maximum(s_[live], 1e-9))[:, None]
        w[~live] = 0.0
    for name, j in ((g, idx[body.vertex_groups[g].index]) for g in groups if g in body.vertex_groups):
        vg = body.vertex_groups[name]
        for i in np.nonzero(live)[0]:
            if w[i, j] > 1e-4:
                vg.add([int(i)], float(w[i, j]), "REPLACE")
            else:
                vg.remove([int(i)])
    print("WEIGHTS suavizados entre %s (%d vueltas)" % (", ".join(groups), rounds))


# --- 4. Enderezar y aplicar como reposo ----------------------------------------------------------

def yaw_about(point, angle):
    return Matrix.Translation(point) @ Matrix.Rotation(angle, 4, "Z") @ Matrix.Translation(-point)


def horizontal_yaw(d, want=Vector((0, -1))):
    """El giro en z que lleva la parte horizontal de [d] a [want]."""
    h = d.xy
    if h.length < 1e-6:
        return 0.0
    return math.atan2(want.y, want.x) - math.atan2(h.y, h.x)


def wrap(a):
    return (a + math.pi) % (2 * math.pi) - math.pi


def two_bone(joint, target, a, b, bend_hint):
    """Rodilla/codo de una cadena de dos huesos [a], [b] de [joint] a [target], doblada hacia
    [bend_hint] (un punto del lado al que sale la articulación)."""
    d = target - joint
    dist = min(d.length, (a + b) * 0.999)
    dn = d.normalized()
    x = (a * a - b * b + dist * dist) / (2 * dist)
    h = math.sqrt(max(a * a - x * x, 0.0))
    side = bend_hint - joint
    side = (side - dn * side.dot(dn)).normalized()
    return joint + dn * x + side * h


def straighten(body, rig):
    """Posa el esqueleto recto y simétrico (matrices en el espacio del esqueleto) y lo aplica como reposo."""
    bones = rig.data.bones
    rest = {b.name: b.matrix_local.copy() for b in bones}
    head = {b.name: b.head_local.copy() for b in bones}
    tail = {b.name: b.tail_local.copy() for b in bones}
    parent = {b.name: b.parent.name if b.parent else None for b in bones}
    posed = {"Raíz": rest["Raíz"]}

    def child_of(name, turn_parent):
        return turn_parent @ rest[name]

    turn = {"Raíz": Matrix.Identity(4)}
    # La columna: cada hueso girado en z para que vaya a -y (lo que ya hacen sus padres, sumado).
    for name in ("Pelvis", "Lomo", "Pecho", "Cuello", "Cabeza"):
        acc = turn[parent[name]]
        h = acc @ head[name]
        d = (acc @ tail[name]) - h
        want = Vector((0, -1)) if name != "Pelvis" else Vector((0, -1))
        ang = wrap(horizontal_yaw(d, want))
        turn[name] = yaw_about(h, ang) @ acc
        print("STRAIGHT %s %.1f°" % (name, math.degrees(ang)))
    # La pelvis gira la cadera alrededor de su cabeza: la cola y los muslos la siguen.
    for name in ("Mandíbula", "Oreja.L", "Punta de oreja.L", "Oreja.R", "Punta de oreja.R"):
        turn[name] = turn["Cabeza"]
    for i in range(TAIL_BONES):
        name = "Cola.%02d" % (i + 1)
        acc = turn[parent[name]]
        h = acc @ head[name]
        d = (acc @ tail[name]) - h
        ang = wrap(horizontal_yaw(d, Vector((0, 1))))
        # Solo lo que se tuerce a un lado (la cola cae hacia atrás).
        turn[name] = yaw_about(h, ang) @ acc
    # El eje: donde queda la columna (x de la pelvis), y la anchura de las patas alrededor.
    axis_x = (turn["Pelvis"] @ head["Pelvis"]).x
    for leg, (ik, pole, upper, lower, foot) in LEGS.items():
        girdle = "Pecho" if leg[0] == "F" else "Pelvis"
        g = turn[girdle]
        joint = g @ head[upper]
        knee0 = g @ tail[upper]
        toe0 = tail[foot]
        side = 1.0 if leg[1] == "L" else -1.0
        sx, sy = STANCE[leg[0]]
        toe = Vector((axis_x + side * sx, sy, toe0.z))
        # El pie (mano o metatarso) conserva su giro: se traslada con la punta (y se endereza en z).
        foot_d = tail[foot] - head[foot]
        ang_f = wrap(horizontal_yaw(foot_d, Vector((0, -1)))) if leg[0] == "F" else 0.0
        if leg[0] == "H":
            ang_f = wrap(horizontal_yaw(foot_d, Vector((0, -1))))
        fm = Matrix.Rotation(ang_f, 4, "Z")
        wrist = toe - fm.to_3x3() @ foot_d
        a = (tail[upper] - head[upper]).length
        b = (tail[lower] - head[lower]).length
        # La rodilla sale hacia delante, el codo hacia atrás (como en el modelo).
        hint = joint + Vector((0, 1.0 if leg[0] == "F" else -1.0, 0)) * 0.3 + Vector((0, 0, -(a + b) * 0.5))
        knee = two_bone(joint, wrist, a, b, hint)
        print("LEG %s joint %s wrist %s reach %.3f/%.3f" % (leg, tuple(round(c, 3) for c in joint),
              tuple(round(c, 3) for c in wrist), (wrist - joint).length, a + b))
        posed[upper] = aim(rest[upper], head[upper], tail[upper], joint, knee, g)
        posed[lower] = aim(rest[lower], head[lower], tail[lower], knee, wrist, g)
        posed[foot] = Matrix.Translation(wrist) @ fm @ Matrix.Translation(-head[foot]) @ rest[foot]
        del knee0
    for name in turn:
        if name not in posed:
            posed[name] = turn[name] @ rest[name]
    # Centrado en x = 0.
    shift = Matrix.Translation((-axis_x, 0, 0))
    for name in posed:
        if name != "Raíz":
            posed[name] = shift @ posed[name]
    apply_rest(body, rig, posed)


def aim(rest_m, h0, t0, h1, t1, girdle):
    """La matriz del hueso que va de [h1] a [t1], girada lo mínimo desde su reposo (ya girado con
    [girdle], para que no se tuerza)."""
    base = girdle @ rest_m
    d0 = (girdle.to_3x3() @ (t0 - h0)).normalized()
    d1 = (t1 - h1).normalized()
    q = d0.rotation_difference(d1)
    rot = q.to_matrix().to_4x4() @ base.to_3x3().to_4x4()
    return Matrix.Translation(h1) @ rot


def apply_rest(body, rig, posed):
    """Pone [posed] (matrices en el espacio del esqueleto) como pose, hornea la malla y la hace reposo."""
    ctx_mode(rig, "POSE")
    order = [b.name for b in rig.data.bones]  # padres antes que hijos
    for name in order:
        pb = rig.pose.bones[name]
        pb.rotation_mode = "QUATERNION"
        pb.matrix = posed.get(name, pb.matrix)
        bpy.context.view_layer.update()
    ctx_mode(rig, "OBJECT")
    # La malla deformada pasa a ser la malla, con el pliegue que deja girar tanto (la cabeza 90°, una
    # delantera adelantada) alisado: el suavizado correctivo solo toca lo que se deformó, no el detalle.
    smooth = body.modifiers.new("Alisar", "CORRECTIVE_SMOOTH")
    smooth.rest_source = "ORCO"
    smooth.smooth_type = "LENGTH_WEIGHTED"
    smooth.iterations = SMOOTH_ITERATIONS
    smooth.factor = 0.5
    dg = bpy.context.evaluated_depsgraph_get()
    ev = body.evaluated_get(dg)
    coords = [v.co.copy() for v in ev.data.vertices]
    body.modifiers.remove(smooth)
    for v, c in zip(body.data.vertices, coords):
        v.co = c
    body.data.update()
    # Y la pose, el reposo.
    ctx_mode(rig, "POSE")
    bpy.ops.pose.armature_apply(selected=False)
    ctx_mode(rig, "OBJECT")
    # El suelo: las patas otra vez en z = 0.
    zmin = min(v.co.z for v in body.data.vertices)
    print("REST ok; suelo a %.3f" % zmin)


# El surco esculpido entre la carrillera y el hombro izquierdo (el lado de dentro del giro de cabeza del
# modelo): con la cabeza al frente queda como un tajo vertical detrás del hombro. (y central, ancho,
# z de/a, x desde) en el reposo nuevo.
CREASES = [(-0.44, 0.09, 0.42, 1.04, 0.0), (-0.53, 0.08, 0.85, 1.16, 0.02)]


def smooth_creases(body, rounds=30):
    """Taubin (alisa sin encoger) con una máscara suave sobre cada surco de CREASES."""
    import numpy as np
    me = body.data
    n = len(me.vertices)
    co = np.array([v.co[:] for v in me.vertices])
    w = np.zeros(n)
    for yc, half, z0, z1, x0 in CREASES:
        ty = np.clip(1.0 - np.abs(co[:, 1] - yc) / half, 0.0, 1.0)
        tz = np.clip(np.minimum(co[:, 2] - z0, z1 - co[:, 2]) / 0.08, 0.0, 1.0)
        tx = np.clip((co[:, 0] - x0) / 0.08, 0.0, 1.0)
        m = ty * tz * tx
        w = np.maximum(w, m * m * (3 - 2 * m))
    edges = np.array([e.vertices[:] for e in me.edges])
    deg = np.bincount(edges.ravel(), minlength=n).astype(float)
    deg[deg == 0] = 1

    def lap(p):
        acc = np.zeros_like(p)
        np.add.at(acc, edges[:, 0], p[edges[:, 1]])
        np.add.at(acc, edges[:, 1], p[edges[:, 0]])
        return acc / deg[:, None] - p
    p = co.copy()
    for _ in range(rounds):
        p += 0.6 * w[:, None] * lap(p)
        p -= 0.63 * w[:, None] * lap(p)
    for v, c in zip(me.vertices, p):
        v.co = c
    me.update()
    print("CREASE %d vértices alisados" % int((w > 0.05).sum()))


# El largo del pie (lo que apoya: almohadilla y dedos) respecto al de Meshy, que es largo y, al levantarse
# la pata, se veía como una pezuña. Las piernas no cambian.
FOOT_SCALE = 0.5


def shorten_feet(body, rig, k=FOOT_SCALE):
    """Acorta el pie a [k] de su largo, ya en la pose de reposo: lo que va por delante del talón (lo más
    atrasado del pie en el suelo) se acerca a él en horizontal. Del todo hasta lo alto de los dedos y nada a la altura
    de la muñeca o el corvejón, que no se mueven: las piernas quedan igual y la pata sigue apoyada. La
    punta del hueso del pie va con los dedos."""
    import numpy as np
    me = body.data
    to_arm = rig.matrix_world.inverted() @ body.matrix_world
    from_arm = to_arm.inverted()
    co = np.array([(to_arm @ v.co)[:] for v in me.vertices])
    n = len(co)
    groups = {g.name: g.index for g in body.vertex_groups}
    weights = {}
    for v in me.vertices:
        for g in v.groups:
            weights.setdefault(g.group, np.zeros(n))[v.index] = g.weight

    def smooth(e0, e1, x):
        t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
        return t * t * (3 - 2 * t)
    ctx_mode(rig, "EDIT")
    eb = rig.data.edit_bones
    for leg, (_ik, _pole, _upper, lower, foot) in LEGS.items():
        b = eb[foot]
        h = np.array([b.tail.x - b.head.x, b.tail.y - b.head.y, 0.0])
        h /= np.linalg.norm(h)
        w_foot = weights.get(groups[foot], np.zeros(n))
        w_leg = np.clip(w_foot + weights.get(groups[lower], np.zeros(n)), 0.0, 1.0)
        paw = (w_foot > 0.5) & (co[:, 2] < 0.04)
        heel = co[paw] @ h
        pivot = heel.min()
        before = heel.max() - pivot
        # Entero hasta lo alto de los dedos (si no, la parte de arriba asoma en cuña); se apaga por encima.
        fz = 1.0 - smooth(0.065, max(b.head.z, 0.13), co[:, 2])
        d = np.maximum(0.0, co @ h - pivot)
        co -= np.outer(w_leg * fz * (1.0 - k) * d, h)
        toe = Vector(b.tail)
        dt = max(0.0, toe.dot(Vector(h)) - pivot)
        b.tail = toe - Vector(h) * dt * (1.0 - k)
        after = (co[paw] @ h).max() - pivot
        print("FOOT %s %s: largo en el suelo %.3f -> %.3f" % (leg, foot, before, after))
    ctx_mode(rig, "OBJECT")
    for v, c in zip(me.vertices, co):
        v.co = from_arm @ Vector(c)
    me.update()


def clean_head_weights(body, rig):
    """Los pesos de calor de la cabeza se desbordan: las orejas llegaban a los ojos (15-30 %), la mandíbula a
    la nariz y al cuello, y el cuello hasta los ojos. Cada vez que una oreja se sacudía o la cabeza giraba
    de golpe, se deformaba un ojo o la cara entera. Ya en la pose de reposo (la malla no cambia, solo cómo
    la mueven los huesos), cada hueso pequeño se queda en lo suyo y lo que suelta pasa a la cabeza:
    - las orejas, de su base hacia arriba y sin pasar de su borde delantero;
    - la mandíbula, por debajo de su línea, por delante de la bisagra y cerca de su hueso (no el pecho);
    - el cuello (y lo que no sea de la cabeza), detrás del cráneo, con el empalme en la nuca; solo cerca
      de la cabeza (las manos también quedan por delante de la nuca)."""
    import numpy as np
    me = body.data
    to_arm = rig.matrix_world.inverted() @ body.matrix_world
    co = np.array([(to_arm @ v.co)[:] for v in me.vertices])
    n = len(co)
    groups = {g.name: g for g in body.vertex_groups}
    w = {name: np.zeros(n) for name in groups}
    for v in me.vertices:
        for g in v.groups:
            w[body.vertex_groups[g.group].name][v.index] = g.weight
    bones = rig.data.bones

    def smooth(e0, e1, x):
        t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
        return t * t * (3 - 2 * t)

    def along(origin, axis):
        return (co - np.array(origin[:])) @ np.array(axis.normalized()[:])
    head = bones["Cabeza"]
    fwd = head.tail_local - head.head_local
    freed = np.zeros(n)
    for ear in ("L", "R"):
        base = bones["Oreja." + ear]
        tip = bones["Punta de oreja." + ear]
        axis = (tip.tail_local - base.head_local).normalized()
        t = along(base.head_local, axis)
        keep = smooth(-0.09, 0.0, t)
        # Por delante del eje de la oreja (que se inclina hacia la cara), no de su base.
        rel = co - np.array(base.head_local[:]) - np.outer(np.clip(t, 0.0, None), np.array(axis[:]))
        ahead = (fwd - axis * fwd.dot(axis)).normalized()
        keep *= 1.0 - smooth(0.03, 0.13, rel @ np.array(ahead[:]))
        for name in ("Oreja." + ear, "Punta de oreja." + ear):
            freed += w[name] * (1.0 - keep)
            w[name] *= keep
    jaw = bones["Mandíbula"]
    d = (jaw.tail_local - jaw.head_local).normalized()
    up = Vector((0, 0, 1))
    up = (up - d * up.dot(d)).normalized()
    keep = (1.0 - smooth(-0.005, 0.03, along(jaw.head_local, up))) * smooth(-0.06, 0.0, along(jaw.head_local, d))
    # Y cerca de su hueso: por debajo y por delante de la bisagra también queda el pecho.
    a, b = np.array(jaw.head_local[:]), np.array(jaw.tail_local[:])
    t = np.clip((co - a) @ (b - a) / np.dot(b - a, b - a), 0.0, 1.0)
    keep *= 1.0 - smooth(0.12, 0.2, np.linalg.norm(co - (a + np.outer(t, b - a)), axis=1))
    freed += w["Mandíbula"] * (1.0 - keep)
    w["Mandíbula"] *= keep
    # Solo cerca de la cabeza: por delante de la nuca también caen, muy abajo, las manos.
    a, b = np.array(head.head_local[:]), np.array(head.tail_local[:])
    t = np.clip((co - a) @ (b - a) / np.dot(b - a, b - a), 0.0, 1.0)
    near = 1.0 - smooth(0.33, 0.43, np.linalg.norm(co - (a + np.outer(t, b - a)), axis=1))
    keep = 1.0 - smooth(0.02, 0.12, along(head.head_local, fwd)) * near
    head_bones = {"Cabeza", "Mandíbula", "Oreja.L", "Oreja.R", "Punta de oreja.L", "Punta de oreja.R"}
    for name in groups:
        if name not in head_bones and bones.get(name) is not None and bones[name].use_deform:
            freed += w[name] * (1.0 - keep)
            w[name] *= keep
    # A la cabeza lo que suelta cerca de ella; lejos (el pecho), se reparte entre lo que ya lo mueve.
    w["Cabeza"] += freed * near
    total = sum(w[name] for name in groups if bones.get(name) is not None)
    total[total == 0] = 1.0
    for name, g in groups.items():
        if bones.get(name) is None:
            continue
        vals = w[name] / total
        nz = np.nonzero(vals > 1e-4)[0]
        g.remove(list(range(n)))
        for i in nz:
            g.add([int(i)], float(vals[i]), "REPLACE")
    print("HEAD WEIGHTS %d vértices pasan peso a la cabeza (%.1f en total)" % (int((freed > 0.01).sum()), freed.sum()))


# --- 5. Los controles de las patas ----------------------------------------------------------------

def pole_angle(base_h, base_t, lower_t, base_x, pole):
    normal = (lower_t - base_h).cross(pole - base_h)
    proj = normal.cross(base_t - base_h)
    ang = base_x.angle(proj)
    if (base_t - base_h).dot(base_x.cross(proj)) < 0:
        ang = -ang
    return ang


def add_controls(rig):
    arm = rig.data
    ctx_mode(rig, "EDIT")
    eb = arm.edit_bones
    for leg, (ik, pole, upper, lower, foot) in LEGS.items():
        f = eb[foot]
        c = eb.new(ik)
        c.head, c.tail, c.roll = f.head.copy(), f.tail.copy(), f.roll
        c.parent = eb["Raíz"]
        c.use_deform = False
        u = eb[upper]
        side = 1.0 if leg[1] == "L" else -1.0
        # El polo, por donde sale la articulación: atrás el codo, delante la rodilla.
        p = u.tail + Vector((side * 0.05, 0.6 if leg[0] == "F" else -0.6, 0))
        pb = eb.new(pole)
        pb.head, pb.tail = p, p + Vector((0, 0, 0.1))
        pb.parent = eb["Raíz"]
        pb.use_deform = False
        arm.collections["Patas IK"].assign(c)
        arm.collections["Dirección de articulaciones"].assign(pb)
    ctx_mode(rig, "OBJECT")
    bones = arm.bones
    for leg, (ik, pole, upper, lower, foot) in LEGS.items():
        u, lo = bones[upper], bones[lower]
        angle = pole_angle(u.head_local, u.tail_local, lo.tail_local, u.matrix_local.to_3x3().col[0],
                           bones[pole].head_local)
        pbl = rig.pose.bones[lower]
        con = pbl.constraints.new("IK")
        con.target, con.subtarget = rig, ik
        con.pole_target, con.pole_subtarget = rig, pole
        con.chain_count = 2
        con.pole_angle = angle
        cr = rig.pose.bones[foot].constraints.new("COPY_ROTATION")
        cr.target, cr.subtarget = rig, ik
    # Que el reposo no se mueva con las restricciones: prueba el ángulo del polo y sus vecinos.
    bpy.context.view_layer.update()
    for leg, (ik, pole, upper, lower, foot) in LEGS.items():
        con = rig.pose.bones[lower].constraints[0]
        best = None

        def trial(angle):
            con.pole_angle = wrap(angle)
            bpy.context.view_layer.update()
            return max((rig.pose.bones[n].tail - bones[n].tail_local).length
                       + (rig.pose.bones[n].x_axis - bones[n].matrix_local.to_3x3().col[0]).length * 0.1
                       for n in (upper, lower))
        for deg in range(-180, 180, 3):
            err = trial(math.radians(deg))
            if best is None or err < best[0]:
                best = (err, math.radians(deg))
        for step in (1.0, 0.25, 0.05):
            center = best[1]
            for k in range(-3, 4):
                ang = center + math.radians(k * step)
                err = trial(ang)
                if err < best[0]:
                    best = (err, wrap(ang))
        con.pole_angle = best[1]
        bpy.context.view_layer.update()
        print("IK %s polo %.1f° desvío %.4f" % (leg, math.degrees(best[1]), best[0]))


# --- Vista previa --------------------------------------------------------------------------------

def preview(body, rig, out_dir, tag):
    """Lado, frente y arriba (Workbench), con los huesos como palitos."""
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "OBJECT"
    sc.display.shading.show_xray = True
    sc.display.shading.xray_alpha = 0.45
    sc.render.resolution_x, sc.render.resolution_y = 900, 700
    sticks = []
    body.color = (0.8, 0.8, 0.8, 1)
    for b in rig.data.bones:
        if not b.use_deform:
            continue
        pb = rig.pose.bones[b.name]
        h, t = rig.matrix_world @ pb.head, rig.matrix_world @ pb.tail
        bpy.ops.mesh.primitive_cylinder_add(radius=0.008, depth=(t - h).length, location=(h + t) / 2)
        ob = bpy.context.active_object
        ob.rotation_euler = (t - h).to_track_quat("Z", "Y").to_euler()
        ob.color = (1, 0.2, 0.1, 1) if b.name.endswith(".L") else ((0.1, 0.4, 1, 1) if b.name.endswith(".R")
                                                                    else (1, 0.85, 0.1, 1))
        sticks.append(ob)
    cam = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.2
    tgt = Vector((0, 0, 0.6))
    os.makedirs(out_dir, exist_ok=True)
    for view, d in (("side", (1, 0, 0.02)), ("front", (0, -1, 0.05)), ("top", (0.001, 0.001, 1)),
                    ("three", (0.7, -0.6, 0.35))):
        d = Vector(d).normalized()
        cam.location = tgt + d * 6
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(out_dir, "%s_%s.png" % (tag, view))
        bpy.ops.render.render(write_still=True)
    for ob in sticks:
        bpy.data.objects.remove(ob, do_unlink=True)
    bpy.data.objects.remove(cam, do_unlink=True)
    sc.display.shading.show_xray = False


def main():
    a = args()
    # Los clips de pet_anims van a 30 fotogramas por segundo; el .blend de Meshy viene a 24.
    bpy.context.scene.render.fps = 30
    bpy.context.scene.render.fps_base = 1.0
    body = place_mesh()
    rig = build_armature(body)
    skin(body, rig)
    smooth_weights(body)
    if a.get("preview"):
        preview(body, rig, a["preview"], "0_modelo")
    straighten(body, rig)
    smooth_creases(body)
    shorten_feet(body, rig)
    clean_head_weights(body, rig)
    add_controls(rig)
    if a.get("preview"):
        preview(body, rig, a["preview"], "1_reposo")
    out = a.get("out")
    if out:
        out = os.path.abspath(os.path.expanduser(out))
        os.makedirs(os.path.dirname(out), exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=out)
        print("SAVED", out)


if __name__ == "__main__":
    main()

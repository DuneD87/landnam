"""Las animaciones del cuerpo de una mascota (AnimalCompanion), hechas aquí en vez de a mano en el .blend:
las marchas salen de un patrón de pisadas (qué pata apoya cuándo, cuánto rato, cuánto levanta) y el resto
de poses clave; encima, lo que les da vida: la columna y la cadera siguen a las patas, la cabeza se
estabiliza, la cola tiene inercia (un muelle por vértebra) y la respiración no para.

Las acciones sustituyen a las del .blend con el mismo nombre de juego (walk, trot...): export_pet_blend.py
--anims=tools/fauna/<mascota>_anims.py las crea antes de exportar. El contenido (qué clips, sus poses y
sus marchas) va en ese módulo; aquí solo el motor, que no sabe de perros:

- Canales: una pose es un dict plano de floats con nombre ("body.z", "FL.f", "head.p"...), 0 por defecto
  = la pose de reposo del modelo (con la cabeza y la cola enderezadas: ver neutral). Así se interpolan
  todos igual y una pose clave solo dice lo que cambia.
- Ángulos en grados en los ejes del esqueleto (x a la izquierda del animal, -y hacia delante, z arriba):
  p = cabeceo (positivo morro arriba), yw = guiñada (positivo a su izquierda), r = alabeo (positivo el
  costado izquierdo arriba).
- Cuerpo: body.f/x/z (adelante, izquierda, arriba) y body.p/yw/r, alrededor del centro del tronco;
  hips.* inclina la cadera respecto al tronco; loin.* y chest.* doblan la columna; neck.* y head.*;
  head.stab (0-1) estabiliza la cabeza en el mundo (head.ap/ayw/ar es hacia dónde mira entonces); jaw.
- Patas (FL, FR, HL, HR): <leg>.f/out/z = dónde está la punta de la pata respecto a la de reposo (adelante,
  hacia fuera, arriba); <leg>.flex dobla la mano o el corvejón hacia atrás (en grados, alrededor de la
  punta si <leg>.piv = 1, de la muñeca si 0); <leg>.rel = 1 la lleva pegada al cuerpo (en el aire, al
  nadar) en vez de al suelo.
- Cola: tail.up/side (la base), tail.curl (lo que se curva hacia la punta), tail.wag (amplitud del
  meneo, grados) a tail.hz; tail.stiff escala sus muelles; tail.wrap la curva de lado (enroscada alrededor
  de las patas o del cuerpo), repartida como tail.curl. Cuántas vértebras y cómo se reparten la base,
  la curva y el meneo entre ellas: spec["tail_dyn"] (ver TAIL_DYN; por defecto, la cola de tres de Nuca).
  tail.erect (0-1) lleva la cola hacia la forma de spec["tail_erect"] (el ángulo de cada vértebra sobre la
  horizontal, hacia atrás: 90 = vertical); tail.up y tail.curl suman encima. Con spec["tail_erect"], la
  inercia empuja a cada vértebra según hacia dónde apunta (a una cola tiesa no la dobla el bote).
  Con spec["tail_axes"] = "bone", lo de lado (side, wrap, meneo) gira sobre el eje dorsal de cada vértebra
  y no sobre la vertical del esqueleto: así una cola alzada se mece de lado y una tendida en el suelo se
  enrosca sobre el suelo (con la vertical, con la grupa inclinada, se enrosca hacia arriba).
- Orejas (solo si spec["ears"] = {"L": [base, punta], "R": [...]}; si no, van en su capa, pet_ears.py):
  ears.back (hacia atrás, aplastadas), ears.out (abiertas a los lados), ears.turn (el pabellón girado hacia
  fuera y atrás), en grados alrededor de la base y en los ejes del esqueleto; earL.* y earR.* suman a cada una.

Vista previa sin ventana (Workbench, una hoja de fotogramas por clip):
    ~/tools/blender-5.2.3-linux-x64/blender -b <mascota.blend> --factory-startup -P tools/fauna/pet_anims.py -- \\
        --rig="Perro · rig" --anims=tools/fauna/nuca_anims.py --sheet=build/pet/anims [--clips=walk,trot] \\
        [--n=10] [--views=side,front]
Con --save=<ruta.blend> guarda el esqueleto con todas las acciones (para verlas en Blender).
"""

import importlib.util
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

FPS = 30
LEGS = ("FL", "FR", "HL", "HR")


# --- Matemáticas ----------------------------------------------------------------------------------

def R(p=0.0, yw=0.0, r=0.0):
    """Giro en los ejes del esqueleto (grados): alabeo, luego cabeceo, luego guiñada."""
    return (Matrix.Rotation(math.radians(yw), 4, "Z") @ Matrix.Rotation(math.radians(-p), 4, "X")
            @ Matrix.Rotation(math.radians(-r), 4, "Y"))


def about(point, m):
    return Matrix.Translation(point) @ m @ Matrix.Translation(-point)


def rot_part(m):
    return m.to_quaternion().to_matrix().to_4x4()


def smooth(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)


def smoother(t):
    t = min(max(t, 0.0), 1.0)
    return t * t * t * (t * (6.0 * t - 15.0) + 10.0)


def bump(t, peak=0.5):
    """0 en 0 y 1, 1 en [peak], suave."""
    if t <= 0.0 or t >= 1.0:
        return 0.0
    a = math.log(0.5) / math.log(peak)
    return math.sin(math.pi * t ** a)


def hermite(p0, p1, m0, m1, t):
    t2, t3 = t * t, t * t * t
    return ((2 * t3 - 3 * t2 + 1) * p0 + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * p1 + (t3 - t2) * m1)


def periodic_curve(points, t):
    """Catmull-Rom cerrada por [(fase 0-1, valor)] ordenados; [t] en 0-1."""
    n = len(points)
    t %= 1.0
    for i in range(n):
        t0, v0 = points[i]
        t1, v1 = points[(i + 1) % n]
        span = (t1 - t0) % 1.0 or 1.0
        if ((t - t0) % 1.0) <= span:
            u = ((t - t0) % 1.0) / span
            tp, vp = points[(i - 1) % n]
            tn, vn = points[(i + 2) % n]
            sp = ((t0 - tp) % 1.0 or 1.0) + span
            sn = span + ((tn - t1) % 1.0 or 1.0)
            m0 = (v1 - vp) / sp * span
            m1 = (vn - v0) / sn * span
            return hermite(v0, v1, m0, m1, u)
    return points[0][1]


def lowpass_periodic(values, harmonics):
    """[values] (una vuelta, sin repetir el primero) con solo sus [harmonics] primeros armónicos."""
    n = len(values)
    out = [0.0] * n
    mean = sum(values) / n
    for i in range(n):
        out[i] = mean
    for k in range(1, harmonics + 1):
        a = sum(v * math.cos(2 * math.pi * k * i / n) for i, v in enumerate(values)) * 2 / n
        b = sum(v * math.sin(2 * math.pi * k * i / n) for i, v in enumerate(values)) * 2 / n
        for i in range(n):
            out[i] += a * math.cos(2 * math.pi * k * i / n) + b * math.sin(2 * math.pi * k * i / n)
    return out


def wobble(t, seed, hz=0.3, loop=None):
    """Ruido suave en -1..1 (suma de senos). Con [loop] (s), periódico en él: frecuencias enteras."""
    out = 0.0
    for i, (mul, amp) in enumerate(((1.0, 0.55), (2.31, 0.3), (4.7, 0.15))):
        f = hz * mul
        if loop:
            f = max(1, round(f * loop)) / loop
        out += amp * math.sin(2 * math.pi * f * t + seed * (1.7 + i * 2.3))
    return out


# --- El esqueleto ---------------------------------------------------------------------------------

class PetRig:
    """Lo que el motor necesita del esqueleto: el reposo de cada hueso y qué hueso es qué (spec)."""

    def __init__(self, obj, spec):
        self.obj = obj
        self.spec = spec
        self.rest = {b.name: b.matrix_local.copy() for b in obj.data.bones}
        self.head = {b.name: b.head_local.copy() for b in obj.data.bones}
        self.tail = {b.name: b.tail_local.copy() for b in obj.data.bones}
        self.parent = {b.name: (b.parent.name if b.parent else None) for b in obj.data.bones}
        s = spec
        self.pivot = (self.head[s["pelvis"]] + self.head[s["chest"]]) * 0.5
        self.legs = {}
        for leg, d in s["legs"].items():
            toe = self.tail[d["foot"]]
            joint = self.head[d["upper"]]
            reach = ((self.tail[d["upper"]] - self.head[d["upper"]]).length
                     + (self.tail[d["lower"]] - self.head[d["lower"]]).length)
            self.legs[leg] = {
                "toe": toe, "off": self.head[d["ik"]] - toe, "joint": joint, "reach": reach,
                "side": 1.0 if self.head[d["ik"]].x > 0 else -1.0,
                "girdle": s["chest"] if leg[0] == "F" else s["pelvis"],
                "rest_ext": (self.head[d["ik"]] - joint).length / reach,
            }
        # La bisagra de la mandíbula: su eje x de hueso (la cabeza del modelo viene girada, así que no es
        # la x del esqueleto: abrir sobre esa la tuerce y se ve a través), con el signo que baja la punta.
        jaw = s["jaw"]
        hinge = self.rest[jaw].to_3x3().col[0].normalized()
        tip = self.tail[jaw] - self.head[jaw]
        if hinge.cross(tip).z > 0:
            hinge = -hinge
        self.jaw_hinge = hinge
        # El eje dorsal de cada vértebra (ver tail_axes): perpendicular a ella y al eje x.
        self.tail_dorsal = {}
        for name in s["tail"]:
            d = (self.tail[name] - self.head[name]).normalized()
            self.tail_dorsal[name] = Vector((1.0, 0.0, 0.0)).cross(d).normalized()
        # Enderezar: la cabeza y la cola del modelo vienen giradas a un lado; guiñada por hueso para que
        # la pose "0" mire al frente.
        self.neutral = {}
        for chain in (s["neck_chain"], s.get("straighten_tail", [])):
            acc = Matrix.Identity(4)
            for name in chain:
                h = acc @ self.head[name]
                t = acc @ self.tail[name]
                d = t - h
                ang = math.atan2(d.x, -d.y) if d.y < 0 else math.atan2(-d.x, d.y)
                fix = about(self.head[name], Matrix.Rotation(-ang, 4, "Z"))
                self.neutral[name] = Matrix.Rotation(-ang, 4, "Z")
                acc = acc @ fix

    def leg_spec(self, leg):
        return self.spec["legs"][leg]


# --- De canales a huesos --------------------------------------------------------------------------

# Los canales que no valen 0 si nadie dice nada.
DEFAULTS = {"FL.piv": 1.0, "FR.piv": 1.0, "HL.piv": 1.0, "HR.piv": 1.0, "tail.hz": 1.5, "tail.stiff": 1.0,
            "tail.inertia": 1.0}


def ch(c, name, default=None):
    return c.get(name, DEFAULTS.get(name, 0.0) if default is None else default)


def rot3(c, prefix):
    return R(ch(c, prefix + ".p"), ch(c, prefix + ".yw"), ch(c, prefix + ".r"))


def solve(rig, c, stats=None):
    """{hueso: matriz de pose en el espacio del esqueleto} para los canales [c]."""
    s = rig.spec
    posed_turn = {}
    body = (Matrix.Translation(Vector((ch(c, "body.x"), -ch(c, "body.f"), ch(c, "body.z"))))
            @ about(rig.pivot, rot3(c, "body")))
    loin_head = rig.head[s["loin"]]
    hips = rot3(c, "hips")
    posed_turn[s["pelvis"]] = body @ about(loin_head, hips)
    own = {s["loin"]: about(loin_head, hips.inverted() @ rot3(c, "loin")),
           s["chest"]: about(rig.head[s["chest"]], rot3(c, "chest"))}
    neck, head = s["neck_chain"][0], s["neck_chain"][1]
    own[neck] = about(rig.head[neck], rot3(c, "neck") @ rig.neutral.get(neck, Matrix.Identity(4)))
    for name in (s["loin"], s["chest"], neck):
        posed_turn[name] = posed_turn[rig.parent[name]] @ own[name]
    # La cabeza: suya, o fija en el mundo (head.stab) mirando a head.a*.
    n_head = rig.neutral.get(head, Matrix.Identity(4))
    local = rot3(c, "head") @ n_head
    stab = ch(c, "head.stab")
    if stab > 0.0:
        world = (R(ch(c, "head.ap"), ch(c, "head.ayw"), ch(c, "head.ar"))
                 @ rot_part(rig.neutral.get(neck, Matrix.Identity(4))) @ n_head)
        want = rot_part(posed_turn[neck]).inverted() @ world
        q = local.to_quaternion().slerp(want.to_quaternion(), stab)
        local = q.to_matrix().to_4x4()
    posed_turn[head] = posed_turn[neck] @ about(rig.head[head], local)
    jaw = s["jaw"]
    # La boca no cierra más allá del reposo (el jadeo oscila alrededor de lo que abre).
    opening = math.radians(max(ch(c, "jaw"), 0.0))
    posed_turn[jaw] = posed_turn[head] @ about(rig.head[jaw], Matrix.Rotation(opening, 4, rig.jaw_hinge))
    for side, (base, *rest_bones) in s.get("ears", {}).items():
        sg = 1.0 if side == "L" else -1.0
        back = ch(c, "ears.back") + ch(c, "ear%s.back" % side)
        out_ = ch(c, "ears.out") + ch(c, "ear%s.out" % side)
        turn = ch(c, "ears.turn") + ch(c, "ear%s.turn" % side)
        m = (Matrix.Rotation(math.radians(sg * turn), 4, "Z") @ Matrix.Rotation(math.radians(sg * out_), 4, "Y")
             @ Matrix.Rotation(math.radians(-back), 4, "X"))
        posed_turn[base] = posed_turn[head] @ about(rig.head[base], m)
        for name in rest_bones:
            posed_turn[name] = posed_turn[base]
    # La cola: ya resuelta por vértebra (tail.<i>.up/side), ver tail_dynamics.
    parent = s["pelvis"]
    for i, name in enumerate(s["tail"]):
        up, side = ch(c, "tail.%d.up" % i), ch(c, "tail.%d.side" % i)
        if s.get("tail_axes") == "bone":
            m = (Matrix.Rotation(math.radians(up), 4, "X")
                 @ Matrix.Rotation(math.radians(-side), 4, rig.tail_dorsal[name]))
        else:
            m = Matrix.Rotation(math.radians(-side), 4, "Z") @ Matrix.Rotation(math.radians(up), 4, "X")
        posed_turn[name] = posed_turn[parent] @ about(rig.head[name], m @ rig.neutral.get(name, Matrix.Identity(4)))
        parent = name
    out = {name: turn @ rig.rest[name] for name, turn in posed_turn.items()}
    # Las patas: el objetivo del IK (muñeca o corvejón) y su polo.
    for leg, L in rig.legs.items():
        d = rig.leg_spec(leg)
        girdle = posed_turn[L["girdle"]]
        g_rot = rot_part(girdle)
        side = L["side"]
        offset = Vector((side * ch(c, leg + ".out"), -ch(c, leg + ".f"), ch(c, leg + ".z")))
        rel = ch(c, leg + ".rel")
        flex = R(-ch(c, leg + ".flex"), side * ch(c, leg + ".yw"), side * ch(c, leg + ".r"))
        p_ground = L["toe"] + offset
        p_body = girdle @ L["toe"] + g_rot @ offset
        point = p_ground.lerp(p_body, rel)
        q = flex.to_quaternion().slerp((g_rot @ flex).to_quaternion(), rel)
        delta = q.to_matrix().to_4x4()
        piv = ch(c, leg + ".piv", 1.0)
        target = point + L["off"].lerp(delta @ L["off"], piv)
        joint = girdle @ L["joint"]
        far = (target - joint).length
        top = L["reach"] * 0.995
        if far > top:
            if stats is not None:
                stats.setdefault("reach", {}).setdefault(leg, 0.0)
                stats["reach"][leg] = max(stats["reach"][leg], far - top)
            target = joint + (target - joint) * (top / far)
        rest = rig.rest[d["ik"]]
        out[d["ik"]] = Matrix.Translation(target) @ (delta @ rot_part(rest))
        pole = rig.rest[d["pole"]]
        out[d["pole"]] = girdle @ pole
    return out


def local_bases(rig, posed):
    """{hueso: (loc, quat)} de la pose: lo que va en el canal de cada hueso."""
    out = {}
    for name, m in posed.items():
        par = rig.parent[name]
        parent_posed = posed.get(par, rig.rest[par]) if par else Matrix.Identity(4)
        parent_rest = rig.rest[par] if par else Matrix.Identity(4)
        local_rest = parent_rest.inverted() @ rig.rest[name]
        basis = local_rest.inverted() @ parent_posed.inverted() @ m
        loc, q, _ = basis.decompose()
        out[name] = (loc, q)
    return out


# --- La cola --------------------------------------------------------------------------------------

# Grados/s² de giro de la cola por unidad/s² que se acelera la cadera (un péndulo de ~0,2 unidades).
TAIL_INERTIA = 250.0

# Cómo se reparte la cola entre sus vértebras (spec["tail_dyn"] para otra): weights (el peso de cada una:
# de él salen las demás por defecto), freqs (Hz de su muelle, más blando hacia la punta), lag (retraso del
# meneo por vértebra, en vueltas); y, si no, de los pesos: up (la parte de tail.up de cada una), curl (de
# tail.curl), side (de tail.side) y wag (de tail.wag).
TAIL_DYN = {"weights": [0.45, 0.33, 0.22], "freqs": [3.0, 2.6, 2.2], "lag": 0.16}


def tail_shares(spec):
    dyn = dict(TAIL_DYN, **spec.get("tail_dyn", {}))
    n = len(spec["tail"])
    w = dyn["weights"]
    up = dyn.get("up") or [w[k] / w[0] * (1.0 if k == 0 else 0.6) for k in range(n)]
    curl = dyn.get("curl") or [k / max(1, n - 1) for k in range(n)]
    side = dyn.get("side") or [1.0 if k == 0 else 0.5 for k in range(n)]
    wag = dyn.get("wag") or [w[k] / w[0] * 0.8 for k in range(n)]
    return dyn["freqs"], dyn["lag"], up, curl, side, wag

def tail_dynamics(rig, frames, loop):
    """Rellena tail.<i>.up/side de cada fotograma: la base (tail.up/side/curl), el meneo (tail.wag a
    tail.hz, una onda que baja hacia la punta) y la inercia: cada vértebra es un muelle que sigue a la
    anterior, empujado por cómo se mueve y gira la cadera."""
    n_seg = len(rig.spec["tail"])
    count = len(frames)
    dt = 1.0 / FPS
    # El movimiento de la cadera: cuánto gira (en unidades de la cola) y cómo se acelera.
    pelvis = rig.spec["pelvis"]
    hip_point = rig.head[rig.spec["tail"][0]]
    ang, pos = [], []
    for c in frames:
        posed = solve(rig, c)
        m = posed[pelvis] @ rig.rest[pelvis].inverted()
        fwd = m.to_3x3() @ Vector((0, 1, 0))
        ang.append((math.degrees(math.atan2(fwd.z, fwd.y)), math.degrees(math.atan2(fwd.x, fwd.y))))
        pos.append(m @ hip_point)

    def at(seq, i):
        return seq[i % (count - 1)] if loop else seq[min(max(i, 0), count - 1)]

    acc = []
    for i in range(count):
        a = (at(pos, i + 1) - 2 * at(pos, i) + at(pos, i - 1)) / (dt * dt)
        acc.append(a)
    freqs, lag_k, up_share, curl_share, side_share, wag_share = tail_shares(rig.spec)
    # La cola erguida (tail.erect): lo que gira cada vértebra respecto a la anterior para tener la forma de
    # spec["tail_erect"], desde su reposo. rest_ang: el ángulo de cada una en reposo (para la inercia).
    names = rig.spec["tail"]
    rest_ang = [math.degrees(math.atan2(rig.tail[nm].z - rig.head[nm].z, rig.tail[nm].y - rig.head[nm].y))
                for nm in names]
    erect = rig.spec.get("tail_erect")
    erect_rel = [0.0] * n_seg
    if erect:
        for k in range(n_seg):
            erect_rel[k] = (erect[k] - rest_ang[k]) - ((erect[k - 1] - rest_ang[k - 1]) if k else 0.0)
    state = [[0.0, 0.0, 0.0, 0.0] for _ in range(n_seg)]  # up, side, v_up, v_side (mundo)
    passes = 3 if loop else 1
    results = None
    t_wag = 0.0
    # En bucle, el meneo da vueltas enteras en el clip.
    wag_scale = 1.0
    if loop:
        total = sum(ch(c, "tail.hz") * dt for c in frames[:-1])
        if total > 0:
            wag_scale = max(1, round(total)) / total
    # Un clip suelto (no en bucle) empieza con la cola ya asentada en su primera pose, si la mascota lo
    # pide (spec["tail_settle"]): si no, sale del reposo del modelo y da un latigazo al empezar.
    pre = round(1.5 * FPS) if (not loop and rig.spec.get("tail_settle")) else 0
    still = Vector((0.0, 0.0, 0.0))
    for p in range(passes):
        results = []
        seq = frames[:-1] if loop else [frames[0]] * pre + frames
        for i_seq, c in enumerate(seq):
            i = max(0, i_seq - pre)
            a_i = acc[i] if i_seq >= pre else still
            t = i_seq * dt
            hz = ch(c, "tail.hz") * wag_scale
            stiff = ch(c, "tail.stiff")
            inertia = TAIL_INERTIA * ch(c, "tail.inertia")
            base_up, base_side, curl = ch(c, "tail.up"), ch(c, "tail.side"), ch(c, "tail.curl")
            wag = ch(c, "tail.wag")
            wrap = ch(c, "tail.wrap")
            parent_up, parent_side = ang[i][0], ang[i][1]
            seg_out = []
            for k in range(n_seg):
                lag = k * lag_k
                wave = wag * wag_share[k] * math.sin(2 * math.pi * (t_wag - lag))
                tgt_up = base_up * up_share[k] + curl * curl_share[k] + ch(c, "tail.erect") * erect_rel[k]
                tgt_side = base_side * side_share[k] + wrap * curl_share[k] + wave
                # El muelle: más blando hacia la punta.
                f = freqs[k] * stiff
                kk = (2 * math.pi * f) ** 2
                damp = 2 * 0.32 * (2 * math.pi * f)
                sub = 6
                for _ in range(sub):
                    h = dt / sub
                    w_up = parent_up + tgt_up
                    w_side = parent_side + tgt_side
                    s = state[k]
                    # La cadera sube: la cola se queda abajo; se va a un lado: la cola al otro.
                    if erect:
                        # Hacia donde apunta la vértebra: el empuje que la hace girar es el perpendicular.
                        th = math.radians(rest_ang[k] + s[0])
                        push = a_i.y * math.sin(th) - a_i.z * math.cos(th)
                    else:
                        push = -a_i.z
                    a_up = kk * (w_up - s[0]) - damp * s[2] + push * inertia
                    a_side = kk * (w_side - s[1]) - damp * s[3] - a_i.x * inertia
                    s[2] += a_up * h
                    s[3] += a_side * h
                    s[0] += s[2] * h
                    s[1] += s[3] * h
                seg_out.append((state[k][0] - parent_up, state[k][1] - parent_side))
                parent_up, parent_side = state[k][0], state[k][1]
            results.append(seg_out)
            t_wag += hz * dt
        if loop:
            # Que el meneo cierre la vuelta: la fase vuelve a empezar en cada pasada.
            t_wag = 0.0
    if loop:
        results.append(results[0])
    results = results[pre:]
    for c, segs in zip(frames, results):
        for k, (u, sd) in enumerate(segs):
            c["tail.%d.up" % k] = u
            c["tail.%d.side" % k] = sd


# --- Clips ----------------------------------------------------------------------------------------

class Clip:
    def __init__(self, name, frames, loop):
        self.name = name
        self.frames = frames
        self.loop = loop


def keyed(name, seconds, keys, loop=False, layers=(), defaults=None):
    """Un clip de poses clave: [keys] = [(segundos, {canal: valor})], cada una hereda de la anterior.
    Entre claves, una curva suave por canal (Catmull-Rom; en bucle, cerrada). [layers] son funciones
    (t, canales) que suman encima (respiración, ruido, jadeo...)."""
    full = []
    cur = dict(defaults or {})
    for t, pose in keys:
        cur = dict(cur)
        cur.update(pose)
        full.append((t, cur))
    names = set()
    for _, p in full:
        names.update(p)
    count = round(seconds * FPS)
    frames = []
    times = [t for t, _ in full]
    for i in range(count + 1):
        t = i / FPS
        c = {}
        for n in names:
            vals = [p.get(n, DEFAULTS.get(n, 0.0)) for _, p in full]
            c[n] = _interp(times, vals, t, seconds if loop else None)
        for layer in layers:
            layer(t, c)
        frames.append(c)
    if loop:
        frames[-1] = dict(frames[0])
    return Clip(name, frames, loop)


def _interp(times, vals, t, loop):
    n = len(times)
    if n == 1:
        return vals[0]
    if loop:
        ts = times + [times[0] + loop]
        vs = vals + [vals[0]]
        t = t % loop
    else:
        ts, vs = times, vals
        if t <= ts[0]:
            return vs[0]
        if t >= ts[-1]:
            return vs[-1]
    for i in range(len(ts) - 1):
        if ts[i] <= t <= ts[i + 1]:
            span = ts[i + 1] - ts[i]
            u = (t - ts[i]) / span if span > 0 else 1.0

            def tangent(j):
                if loop:
                    jp, jn = (j - 1) % n, (j + 1) % n
                    tp = ts[j] - (ts[j] - times[jp]) % loop if j < n else None
                    dp = (times[j % n] - times[jp]) % loop or loop
                    dn = (times[jn] - times[j % n]) % loop or loop
                    return (vals[jn] - vals[jp]) / (dp + dn)
                if j == 0 or j == len(ts) - 1:
                    return 0.0
                # Sin pasarse: si la clave es un pico o un valle, tangente plana.
                a, b, cc = vs[j - 1], vs[j], vs[j + 1]
                if (b - a) * (cc - b) <= 0:
                    return 0.0
                return (cc - a) / (ts[j + 1] - ts[j - 1])
            m0 = tangent(i) * span
            m1 = tangent(i + 1) * span
            return hermite(vs[i], vs[i + 1], m0, m1, u)
    return vs[-1]


class Gait:
    """Una marcha en bucle a partir de sus pisadas. Para cada pata: cuándo apoya (fase 0-1 de la vuelta),
    cuánto rato apoya (duty), cuánto se levanta y cómo dobla la mano. El tronco sube y baja lo que piden
    las patas apoyadas (la extensión [ext] de cada una), y gira y se inclina con ellas."""

    def __init__(self, **kw):
        self.cycle = kw.pop("cycle")            # s por vuelta
        self.speed = kw.pop("speed")            # unidades del esqueleto por s
        self.touch = kw.pop("touch")            # {pata: fase de apoyo}
        self.duty = kw.pop("duty")              # {pata: fracción apoyada}
        self.lift = kw.pop("lift")              # {"F": alto, "H": alto}
        self.lift_peak = kw.pop("lift_peak", {"F": 0.4, "H": 0.45})
        self.flex = kw.pop("flex")              # {"F": grados en el vuelo, "H": ...}
        self.roll_off = kw.pop("roll_off", {"F": 25.0, "H": 20.0})
        self.reach_pad = kw.pop("reach_pad", {"F": 0.0, "H": 0.0})   # adelanta el apoyo (f)
        self.out = kw.pop("out", {"F": 0.0, "H": 0.0})
        self.ext = kw.pop("ext", {"F": 0.95, "H": 0.88})
        self.squash = kw.pop("squash", 0.0)     # cuánto se encoge la pata a mitad de apoyo
        # Cuánto del sube y baja que piden las patas se queda (0-1, por cintura): por debajo de lo que
        # piden siempre llegan (la pata va algo más doblada), así que se recorta por arriba.
        self.bob = kw.pop("bob", {"F": 1.0, "H": 1.0})
        self.harmonics = kw.pop("harmonics", 4)
        self.pull_back = kw.pop("pull_back", 0.5)
        self.extra = kw.pop("extra", None)      # (fase, canales, patas) -> suma lo suyo
        self.defaults = kw.pop("defaults", {})
        if kw:
            raise ValueError("Gait: %s" % list(kw))

    def stride(self, leg):
        return self.speed * self.cycle * self.duty[leg]

    def leg_state(self, leg, s):
        """(f, z, flex, piv, apoyada, u) de la pata en la fase [s] de la vuelta."""
        kind = leg[0]
        duty = self.duty[leg]
        u = (s - self.touch[leg]) % 1.0
        st = self.stride(leg)
        f0 = self.reach_pad[kind]
        roll = self.roll_off[kind]
        flex_max = self.flex[kind]
        if u < duty:
            w = u / duty
            f = f0 + st * 0.5 - st * w
            # Al final del apoyo se despega el talón (gira sobre la punta).
            fl = roll * smooth((w - 0.6) / 0.4)
            # Al tocar, la mano aún algo levantada de punta: se asienta.
            fl -= 6.0 * (1.0 - smooth(w / 0.12))
            return f, 0.0, fl, 1.0, True, w
        w = (u - duty) / (1.0 - duty)
        back = -(1.0 - duty) / duty * self.pull_back
        f = f0 - st * 0.5 + st * hermite(0.0, 1.0, back, back, w)
        z = self.lift[kind] * bump(w, self.lift_peak[kind])
        # Dobla deprisa al despegar y se estira antes de tocar (algo de punta arriba).
        fl = _interp([0.0, 0.3, 0.62, 0.86, 1.0], [roll, flex_max, flex_max * 0.2, -5.0, -6.0], w, None)
        piv = 1.0 - smooth(w / 0.18) if w < 0.5 else smooth((w - 0.85) / 0.15)
        return f, z, fl, piv, False, w

    def build(self, rig, name):
        count = max(4, round(self.cycle * FPS))
        frames = []
        states = []
        for i in range(count):
            s = i / count
            c = dict(self.defaults)
            legs = {}
            for leg in LEGS:
                f, z, fl, piv, down, u = self.leg_state(leg, s)
                c[leg + ".f"] = c.get(leg + ".f", 0.0) + f
                c[leg + ".z"] = c.get(leg + ".z", 0.0) + z
                c[leg + ".flex"] = c.get(leg + ".flex", 0.0) + fl
                c[leg + ".piv"] = piv
                c[leg + ".out"] = c.get(leg + ".out", 0.0) + self.out[leg[0]]
                legs[leg] = (down, u, f, z)
            frames.append(c)
            states.append(legs)
        if self.extra:
            for i, c in enumerate(frames):
                self.extra(i / count, c, states[i])
        # El alto de cada cintura: el que deja a sus patas apoyadas con la extensión que toca. Dos pasadas:
        # la segunda corrige lo que mueven la inclinación y la columna (las articulaciones ya en su sitio).
        piv = rig.pivot
        a_front = piv.y - rig.legs["FL"]["joint"].y
        a_hind = rig.legs["HL"]["joint"].y - piv.y
        for rep in range(2):
            need = {"F": [], "H": []}
            for c, legs in zip(frames, states):
                posed = solve(rig, c)
                for kind in "FH":
                    want = []
                    for leg in LEGS:
                        if leg[0] != kind or not legs[leg][0]:
                            continue
                        L = rig.legs[leg]
                        girdle = posed[L["girdle"]] @ rig.rest[L["girdle"]].inverted()
                        joint = girdle @ L["joint"]
                        u = legs[leg][1]
                        ext = self.ext[kind] - self.squash * math.sin(math.pi * u)
                        side = L["side"]
                        toe = L["toe"] + Vector((side * c.get(leg + ".out", 0.0), -c[leg + ".f"], 0))
                        target = toe + R(-c[leg + ".flex"]) @ L["off"]
                        dh = (target.xy - joint.xy).length
                        top = ext * L["reach"]
                        dz = math.sqrt(max(top * top - dh * dh, 0.0))
                        want.append(target.z + dz - joint.z)
                    # La que menos alto pide manda (si no, la otra no llega al suelo), suavizado.
                    if want:
                        lo, mean = min(want), sum(want) / len(want)
                        need[kind].append(lo * 0.8 + mean * 0.2)
                    else:
                        need[kind].append(None)
            for kind in "FH":
                vals = _fill_gaps(need[kind])
                if rep == 0:
                    low = min(vals)
                    vals = [low + self.bob[kind] * (v - low) for v in vals]
                else:
                    vals = [min(v, 0.0) for v in vals]
                need[kind] = lowpass_periodic(vals, self.harmonics)
            for i, c in enumerate(frames):
                d_f, d_h = need["F"][i], need["H"][i]
                sin_p = max(-0.9, min(0.9, (d_f - d_h) / (a_front + a_hind)))
                c["body.p"] = c.get("body.p", 0.0) + math.degrees(math.asin(sin_p))
                c["body.z"] = c.get("body.z", 0.0) + d_h + a_hind * sin_p
        frames.append(dict(frames[0]))
        return Clip(name, frames, True)


def _fill_gaps(values):
    """Los fotogramas sin apoyo (None) por interpolación lineal entre los vecinos (en bucle)."""
    n = len(values)
    known = [i for i, v in enumerate(values) if v is not None]
    if not known:
        return [0.0] * n
    out = list(values)
    for i in range(n):
        if out[i] is not None:
            continue
        prev = max([k for k in known if k < i], default=known[-1] - n)
        nxt = min([k for k in known if k > i], default=known[0] + n)
        a, b = values[prev % n], values[nxt % n]
        out[i] = a + (b - a) * (i - prev) / (nxt - prev)
    return out


# --- A acciones de Blender ------------------------------------------------------------------------

def write_action(rig, clip, stats=None):
    """La acción [clip.name] (sustituye a la que hubiera) con un fotograma por pose."""
    obj = rig.obj
    old = bpy.data.actions.get(clip.name)
    if old is not None:
        bpy.data.actions.remove(old)
    act = bpy.data.actions.new(clip.name)
    act.use_fake_user = True
    ad = obj.animation_data or obj.animation_data_create()
    ad.action = act
    keyed_bones = set()
    s = rig.spec
    keyed_bones.update([s["pelvis"], s["loin"], s["chest"], s["jaw"]] + list(s["neck_chain"]) + list(s["tail"]))
    for d in s["legs"].values():
        keyed_bones.update([d["ik"], d["pole"]])
    for bones in s.get("ears", {}).values():
        keyed_bones.update(bones)
    still = [n for n in s.get("still", [])]
    prev_q = {}
    for i, c in enumerate(clip.frames):
        posed = solve(rig, c, stats)
        bases = local_bases(rig, posed)
        frame = 1 + i
        for name in keyed_bones:
            loc, q = bases[name]
            if name in prev_q and prev_q[name].dot(q) < 0:
                q = -q
            prev_q[name] = q
            pb = obj.pose.bones[name]
            pb.rotation_mode = "QUATERNION"
            pb.location = loc
            pb.rotation_quaternion = q
            pb.keyframe_insert("location", frame=frame, group=name)
            pb.keyframe_insert("rotation_quaternion", frame=frame, group=name)
        if i == 0:
            for name in still:
                pb = obj.pose.bones[name]
                pb.rotation_mode = "QUATERNION"
                pb.location = Vector()
                pb.rotation_quaternion = Quaternion()
                pb.keyframe_insert("location", frame=frame, group=name)
                pb.keyframe_insert("rotation_quaternion", frame=frame, group=name)
    # Lineal entre fotogramas: cada uno ya es una muestra.
    for fc in _fcurves(act):
        for k in fc.keyframe_points:
            k.interpolation = "LINEAR"
    ad.action = None
    return act


def _fcurves(act):
    if hasattr(act, "layers") and act.layers:
        for layer in act.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    yield from bag.fcurves
    elif hasattr(act, "fcurves"):
        yield from act.fcurves


def load_content(path):
    root = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    full = path if os.path.isabs(path) else os.path.join(root, path)
    spec = importlib.util.spec_from_file_location(os.path.splitext(os.path.basename(full))[0], full)
    mod = importlib.util.module_from_spec(spec)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    spec.loader.exec_module(mod)
    return mod


def build(obj, content_path, only=None, report=True):
    """Las acciones del módulo [content_path] (su SPEC y su clips(rig) -> [Clip]) sobre el esqueleto [obj]."""
    mod = load_content(content_path)
    rig = PetRig(obj, mod.SPEC)
    made = []
    for clip in mod.clips(rig):
        if only and clip.name not in only:
            continue
        tail_dynamics(rig, clip.frames, clip.loop)
        stats = {}
        made.append(write_action(rig, clip, stats))
        if report:
            reach = ", ".join("%s %.3f" % kv for kv in sorted(stats.get("reach", {}).items()))
            print("ANIM %s %d fotogramas%s%s" % (clip.name, len(clip.frames), " bucle" if clip.loop else "",
                                                ("  (no llega: %s)" % reach) if reach else ""))
    for name, speed in getattr(mod, "SPEEDS", {}).items():
        print("SPEED %s %.3f" % (name, speed))
    return made


# --- Vista previa ---------------------------------------------------------------------------------

def sheet(obj, actions, out_dir, n=10, views=("side",), size=(320, 260), tag="", target=None, zoom=2.7):
    """Una hoja por clip (filas = vistas, columnas = [n] instantes), Workbench sin ventana."""
    import numpy as np
    sc = bpy.context.scene
    for o in sc.objects:
        if o.type == "MESH" and o.find_armature() != obj:
            o.hide_render = True
        elif o.type not in ("MESH", "ARMATURE"):
            o.hide_render = True
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "SINGLE"
    sc.display.shading.single_color = (0.86, 0.83, 0.78)
    sc.render.resolution_x, sc.render.resolution_y = size
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    cam = bpy.data.objects.new("Hoja", bpy.data.cameras.new("Hoja"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = zoom
    mesh = bpy.data.meshes.new("Suelo")
    mesh.from_pydata([(-3, -3, 0), (3, -3, 0), (3, 3, 0), (-3, 3, 0)], [], [(0, 1, 2, 3)])
    floor = bpy.data.objects.new("Suelo", mesh)
    sc.collection.objects.link(floor)
    target = Vector(target) if target else Vector((0, -0.2, 0.62))
    dirs = {"side": Vector((1, 0, 0.02)), "three": Vector((0.75, -0.6, 0.3)), "front": Vector((0, -1, 0.12)),
            "back": Vector((0.2, 1, 0.35)), "top": Vector((0.05, 0.02, 1))}
    ad = obj.animation_data or obj.animation_data_create()
    os.makedirs(out_dir, exist_ok=True)
    tmp = os.path.join(out_dir, "_frame.png")
    w, h = size
    for act in actions:
        ad.action = act
        if getattr(act, "slots", None) and len(act.slots):
            ad.action_slot = act.slots[0]
        f0, f1 = act.frame_range
        grid = np.ones((h * len(views), w * n, 4), dtype=np.float32)
        for r, view in enumerate(views):
            d = dirs[view].normalized()
            cam.location = target + d * 8
            cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
            for k in range(n):
                f = f0 + (f1 - f0) * k / (n - 1 if n > 1 else 1)
                sc.frame_set(int(f), subframe=f - int(f))
                sc.render.filepath = tmp
                bpy.ops.render.render(write_still=True)
                img = bpy.data.images.load(tmp)
                px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
                bpy.data.images.remove(img)
                rows = len(views)
                y0 = (rows - 1 - r) * h
                grid[y0:y0 + h, k * w:(k + 1) * w] = px
        out = bpy.data.images.new("hoja", w * n, h * len(views), alpha=True)
        out.pixels = grid.ravel()
        path = os.path.join(out_dir, "%s%s.png" % (act.name, tag))
        out.filepath_raw = path
        out.file_format = "PNG"
        out.save()
        bpy.data.images.remove(out)
        print("SHEET", path)
    if os.path.exists(tmp):
        os.remove(tmp)


def _args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = {}
    for a in argv:
        if a.startswith("--") and "=" in a:
            k, v = a[2:].split("=", 1)
            out[k] = v
    return out


def main():
    a = _args()
    obj = bpy.data.objects[a.get("rig", "Perro · rig")]
    obj.parent = None
    obj.matrix_world.identity()
    keep = {obj} | {o for o in bpy.data.objects if o.type == "MESH" and o.parent == obj}
    for o in list(bpy.data.objects):
        if o not in keep:
            bpy.data.objects.remove(o, do_unlink=True)
    ad = obj.animation_data or obj.animation_data_create()
    for track in ad.nla_tracks:
        track.mute = True
    only = set(a["clips"].split(",")) if a.get("clips") else None
    made = build(obj, a["anims"], only)
    if a.get("save"):
        bpy.context.scene.render.fps = FPS
        ad.action = made[0] if made else None
        if made and getattr(made[0], "slots", None) and len(made[0].slots):
            ad.action_slot = made[0].slots[0]
        out = os.path.abspath(os.path.expanduser(a["save"]))
        bpy.ops.wm.save_as_mainfile(filepath=out)
        print("SAVED", out)
    if a.get("sheet"):
        size = tuple(int(v) for v in a.get("size", "320x260").split("x"))
        target = tuple(float(v) for v in a["target"].split(",")) if a.get("target") else None
        sheet(obj, made, a["sheet"], int(a.get("n", 10)), a.get("views", "side").split(","), size, a.get("tag", ""),
              target, float(a.get("zoom", 2.7)))


if __name__ == "__main__":
    main()

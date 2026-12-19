"""Exporta los monstruos de las cuevas hechos en Meshy con rig Mixamo (el espectro, Crimson Eyed Wraith, el
trasgo, Goblin Nightmare, y el ogro, Pale Cave Ogre) a GLB con los clips que usa el juego.

Uso (Blender portable 4.5; el FBX "All_animation" de Meshy con sus texturas al lado):
    ~/blender/blender-4.5.14-linux-x64/blender -b --factory-startup \
        -P tools/monsters/blender/export_cave_mixamo.py -- wraith <Crimson_Eyed_Wraith_All_animation.fbx> \
        models/monsters/crimson_wraith/crimson_wraith.glb --donor=<Goblin_Nightmare_All_animation.fbx>
    ~/blender/blender-4.5.14-linux-x64/blender -b --factory-startup \
        -P tools/monsters/blender/export_cave_mixamo.py -- goblin <Goblin_Nightmare_All_animation.fbx> \
        models/monsters/goblin/goblin.glb
    ~/blender/blender-4.5.14-linux-x64/blender -b --factory-startup \
        -P tools/monsters/blender/export_cave_mixamo.py -- ogre <Pale_Cave_Ogre_All_animation.fbx> \
        models/monsters/ogre/ogre.glb

Cada clip del juego sale de uno de Meshy (CLIPS), muestreado fotograma a fotograma y vuelto a clavar en una
acción nueva, con lo que haga falta:
  - in_place: la cadera no avanza. "lock" la deja donde empieza (ataques: el avance lo pone el cuerpo,
    el lunge del ataque); "trend" quita solo la deriva de principio a fin (ciclos de andar: el vaivén se
    queda).
  - loop: los últimos fotogramas se funden con el primero, para que el ciclo cierre.
  - center: la cadera del primer fotograma sobre la de reposo (clips de Meshy que empiezan corridos).
  - repeat: el ciclo n veces seguidas (la embestida del ogro, de medio segundo).
  - reverse / speed: al revés (trepar hacia arriba es bajar al revés) y más deprisa.
  - wall: el cuerpo tumbado contra la pared. En el juego, trepando, el arriba del espectro es la normal de
    la pared y su frente es hacia donde va (Wraith._attach); los clips de Mixamo trepan de pie con la pared
    delante: se giran 90° (la pared queda bajo los pies del modelo) y se centran en el origen.
  - donor: el clip se saca de otro rig Mixamo (el salto del trasgo para el espectro), pasando las rotaciones
    de cada hueso en el espacio de la armadura (los dos rigs tienen los huesos girados distinto en reposo).
  - mirror: la versión en espejo (izquierda por derecha).
  - arc / no_rise: el salto con el arco más bajo, o sin subir por encima de la postura de pie (el drop:
    la caída la hace el cuerpo).
  - hold: una postura quieta de un clip, respirando (idle, colgado en la pared) o comiendo (feed: el
    aterrizaje agachado del salto, del rig del trasgo en el espectro; crouch la baja más doblando las
    rodillas, con los pies donde estaban).
  - death: se derrumba de lado desde la postura de idle.
Los huesos pierden el prefijo "mixamorig:" (Hips, LeftHand...). A 30 fps. Mira a -Y en Blender (+Z en Godot).
"""

import math
import os
import shutil
import sys
import tempfile

import bpy
from mathutils import Matrix, Quaternion, Vector

FPS = 30
PREFIX = "mixamorig:"

# Huesos que respiran (cabeceo en grados) y los que bajan al comer.
BREATHE = {"Spine1": 1.2, "Spine2": 1.6, "Neck": -0.8, "LeftShoulder": 1.0, "RightShoulder": 1.0}
FEED_DIP = {"Spine1": 14.0, "Spine2": 20.0, "Neck": 14.0, "Head": 18.0}
# Separación extra de la pared (m) en los clips de trepar.
WALL_MARGIN = 0.05

CLIPS = {
    "wraith": [
        {"name": "idle", "hold": ("Right_Hand_Sword_Slash", 1), "length": 6.4, "breathe": 3.2},
        {"name": "walk", "src": "Walking", "range": (1, 32), "in_place": "trend"},
        {"name": "stalk", "src": "test", "range": (3, 62), "in_place": "trend", "loop": 8},
        {"name": "run", "src": "Run_02", "range": (1, 22), "in_place": "trend"},
        {"name": "claw_left", "src": "Shield_Push_Left", "range": (9, 72), "in_place": "lock"},
        {"name": "claw_right", "src": "Right_Hand_Sword_Slash", "range": (1, 46), "in_place": "lock"},
        {"name": "flurry", "src": "Punch_Combo", "range": (1, 75), "in_place": "lock"},
        {"name": "palm_gaze", "src": "mage_soell_cast_3", "range": (1, 101), "in_place": "lock"},
        {"name": "threaten", "src": "test2", "range": (30, 110), "in_place": "lock"},
        {"name": "pounce", "donor": "Basic_Jump", "range": (37, 121), "in_place": "lock", "arc": 0.7},
        {"name": "drop", "donor": "Basic_Jump", "range": (55, 121), "in_place": "lock", "no_rise": True},
        {"name": "climb_up", "src": "climbing_down_wall", "range": (4, 61), "reverse": True, "speed": 3.2,
         "in_place": "trend", "wall": True, "loop": 4},
        {"name": "climb_down", "src": "climbing_down_wall", "range": (4, 61), "speed": 3.2,
         "in_place": "trend", "wall": True, "loop": 4},
        {"name": "climb_idle", "hold": ("climbing_down_wall", 32), "length": 3.2, "breathe": 3.2, "wall": True},
        {"name": "feed", "hold": ("Basic_Jump", 79), "donor": "Basic_Jump", "crouch": 0.12, "length": 1.6,
         "feed": True},
        {"name": "death", "death": ("Right_Hand_Sword_Slash", 1)},
    ],
    "goblin": [
        {"name": "idle", "hold": ("Basic_Jump", 1), "length": 6.4, "breathe": 3.2},
        {"name": "walk", "src": "Walking", "range": (1, 32), "in_place": "trend"},
        {"name": "run", "src": "Running", "range": (1, 20), "in_place": "trend"},
        {"name": "claw", "src": "Shield_Push_Left", "range": (9, 72), "in_place": "lock"},
        {"name": "slash", "src": "Charged_Upward_Slash", "range": (1, 96), "in_place": "lock"},
        {"name": "combo", "src": "Weapon_Combo", "range": (1, 111), "in_place": "lock"},
        {"name": "pounce", "src": "Basic_Jump", "range": (37, 121), "in_place": "lock", "arc": 0.7},
        {"name": "drop", "src": "Basic_Jump", "range": (55, 121), "in_place": "lock", "no_rise": True},
        {"name": "climb_up", "src": "climbing_down_wall", "range": (4, 61), "reverse": True, "speed": 3.2,
         "in_place": "trend", "wall": True, "loop": 4},
        {"name": "climb_down", "src": "climbing_down_wall", "range": (4, 61), "speed": 3.2,
         "in_place": "trend", "wall": True, "loop": 4},
        {"name": "climb_left", "src": "Climb_Left_with_Both_Limbs_inplace", "range": (1, 36),
         "in_place": "trend", "wall": True},
        {"name": "climb_right", "src": "Climb_Right_with_Both_Limbs_inplace", "range": (1, 36),
         "in_place": "trend", "wall": True},
        {"name": "climb_idle", "hold": ("climbing_down_wall", 32), "length": 3.2, "breathe": 3.2, "wall": True},
        {"name": "feed", "hold": ("Basic_Jump", 79), "crouch": 0.08, "length": 1.6, "feed": True},
        {"name": "death", "death": ("Basic_Jump", 1)},
    ],
    "ogre": [
        # De pie con las dos manos juntas delante, como agarrando el mango del arma.
        {"name": "idle", "hold": ("Attack", 1), "length": 6.4, "breathe": 3.2},
        {"name": "walk", "src": "Walking", "range": (1, 32), "in_place": "trend"},
        {"name": "run", "src": "Running", "range": (1, 20), "in_place": "trend"},
        {"name": "smash", "src": "Attack", "range": (1, 85), "in_place": "lock", "center": True},
        {"name": "hammer", "src": "Heavy_Hammer_Swing", "range": (1, 56), "in_place": "lock", "center": True},
        {"name": "spin", "src": "Axe_Spin_Attack", "range": (1, 76), "in_place": "lock", "center": True},
        {"name": "charge", "src": "Male_Head_Down_Charge", "range": (1, 16), "in_place": "trend", "repeat": 3},
        {"name": "hurt", "src": "Face_Punch_Reaction_1", "range": (55, 136), "speed": 1.6, "in_place": "lock",
         "center": True},
        {"name": "death", "src": "Fall_Dead_from_Abdominal_Injury", "range": (1, 106), "center": True},
    ],
}

NAMES = {"wraith": ("WraithRig", "WraithBody"), "goblin": ("GoblinRig", "GoblinBody"), "ogre": ("OgreRig", "OgreBody")}

# Espejo izquierda/derecha (los huesos de la mano que mete el SmartRig de Meshy en el espectro, también).
MIRROR_EXTRA = {"Bone_028": "Bone_029", "Bone_019": "Bone_024", "Bone_018": "Bone_023"}


def short(name: str) -> str:
    return name[len(PREFIX):] if name.startswith(PREFIX) else name


def mirror_name(name: str) -> str:
    for a, b in MIRROR_EXTRA.items():
        if name == a:
            return b
        if name == b:
            return a
    if "Left" in name:
        return name.replace("Left", "Right")
    if "Right" in name:
        return name.replace("Right", "Left")
    return name


# --- Lectura ---------------------------------------------------------------------------------------

def import_fbx(path: str):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=path)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    mesh = next(o for o in bpy.data.objects if o.type == "MESH")
    bpy.context.scene.render.fps = FPS
    return arm, mesh


def actions_by_name() -> dict:
    out = {}
    for act in bpy.data.actions:
        parts = act.name.split("|")
        out[parts[1] if len(parts) > 1 else act.name] = act
    return out


def rest_data(arm) -> dict:
    """Reposo de cada hueso (nombre corto): matriz en el espacio de la armadura y su padre."""
    return {short(b.name): {"rest": b.matrix_local.copy(), "parent": short(b.parent.name) if b.parent else None}
            for b in arm.data.bones}


def sample(arm, action, frames) -> list:
    """Por fotograma (admite fracciones): {hueso: (base local, pose en la armadura)}."""
    arm.animation_data.action = action
    if len(action.slots):
        arm.animation_data.action_slot = action.slots[0]
    scene = bpy.context.scene
    out = []
    for f in frames:
        whole = math.floor(f)
        scene.frame_set(int(whole), subframe=f - whole)
        out.append({short(pb.name): (pb.matrix_basis.copy(), pb.matrix.copy()) for pb in arm.pose.bones})
    return out


def frame_list(spec: dict) -> list:
    a, b = spec["range"]
    speed = spec.get("speed", 1.0)
    n = int(round((b - a) / speed)) + 1
    frames = [min(b, a + i * speed) for i in range(n)]
    return frames[::-1] if spec.get("reverse") else frames


# --- Pasar de un rig a otro ------------------------------------------------------------------------

def retarget(samples: list, src_rest: dict, dst_rest: dict, mirror=False, scale=1.0) -> list:
    """Las poses de [samples] (otro rig, o este en espejo) en este rig: cada hueso gira en la armadura lo
    mismo que su igual desde el reposo; los que no tienen igual se quedan en reposo. La cadera se mueve lo
    mismo que la de origen desde su reposo, por [scale]."""
    order = []
    seen = set()

    def visit(name):
        if name in seen:
            return
        parent = dst_rest[name]["parent"]
        if parent is not None:
            visit(parent)
        seen.add(name)
        order.append(name)

    for name in dst_rest:
        visit(name)
    flip = Matrix.Scale(-1.0, 4, Vector((1, 0, 0)))
    out = []
    for frame in samples:
        arm_pose = {}
        basis = {}
        for name in order:
            rest = dst_rest[name]["rest"]
            parent = dst_rest[name]["parent"]
            src_name = mirror_name(name) if mirror else name
            target_rot = None
            if src_name in frame and src_name in src_rest:
                src_rot = frame[src_name][1].to_quaternion()
                delta = src_rot @ src_rest[src_name]["rest"].to_quaternion().inverted()
                if mirror:
                    delta = Quaternion((delta.w, delta.x, -delta.y, -delta.z))
                target_rot = delta @ rest.to_quaternion()
            if parent is None:
                if src_name in frame:
                    src_pos = frame[src_name][1].translation
                    src_rest_pos = src_rest[src_name]["rest"].translation
                    move = (src_pos - src_rest_pos) * scale
                    if mirror:
                        move = (flip @ move.to_4d()).to_3d()
                    pos = rest.translation + move
                else:
                    pos = rest.translation
                rot = target_rot if target_rot is not None else rest.to_quaternion()
                pose = Matrix.Translation(pos) @ rot.to_matrix().to_4x4()
                basis[name] = rest.inverted() @ pose
            else:
                base = arm_pose[parent] @ dst_rest[parent]["rest"].inverted() @ rest
                if target_rot is None:
                    basis[name] = Matrix()
                else:
                    local_rot = base.to_quaternion().inverted() @ target_rot
                    basis[name] = local_rot.to_matrix().to_4x4()
                pose = base @ basis[name]
            arm_pose[name] = pose
        out.append(basis)
    return out


# --- La cadera ---------------------------------------------------------------------------------------

def hips_track(poses: list, rest: dict) -> list:
    return [rest["Hips"]["rest"] @ p["Hips"] for p in poses]


def set_hips(poses: list, rest: dict, track: list) -> None:
    inv = rest["Hips"]["rest"].inverted()
    for p, m in zip(poses, track):
        p["Hips"] = inv @ m


def in_place(track: list, mode: str) -> list:
    """Sin avance de la cadera en el plano del suelo (x, z de la armadura: y es arriba)."""
    first = track[0].translation.copy()
    last = track[-1].translation.copy()
    n = max(1, len(track) - 1)
    out = []
    for i, m in enumerate(track):
        t = m.translation.copy()
        if mode == "lock":
            t.x = first.x
            t.z = first.z
        else:
            k = i / n
            t.x -= (last.x - first.x) * k
            t.z -= (last.z - first.z) * k
        m = m.copy()
        m.translation = t
        out.append(m)
    return out


def remove_rise_drift(track: list) -> list:
    """Trepando: quita la subida o bajada de principio a fin (la hace el cuerpo)."""
    first = track[0].translation.y
    last = track[-1].translation.y
    n = max(1, len(track) - 1)
    out = []
    for i, m in enumerate(track):
        m = m.copy()
        m.translation.y -= (last - first) * i / n
        out.append(m)
    return out


def shape_arc(track: list, arc: float, no_rise: bool) -> list:
    """Lo que la cadera sube por encima de la postura de pie, por [arc]; con [no_rise], nada. De pie: el
    principio del clip o, sin subir (el drop, que empieza ya en el aire), el final."""
    stand = track[-1].translation.y if no_rise else track[0].translation.y
    out = []
    for m in track:
        m = m.copy()
        rise = m.translation.y - stand
        if rise > 0.0:
            m.translation.y = stand + (0.0 if no_rise else rise * arc)
        out.append(m)
    return out


def wall_distance(samples: list) -> float:
    """Lo que hay de la cadera a la pared en un clip de trepar: hasta dónde llegan delante las manos y los
    pies (la mediana de lo más adelantado de cada fotograma), en z de la armadura."""
    ends = ("LeftHand", "RightHand", "LeftToeBase", "RightToeBase")
    reach = []
    for frame in samples:
        hips_z = frame["Hips"][1].translation.z
        reach.append(max(frame[e][1].translation.z for e in ends if e in frame) - hips_z)
    reach.sort()
    # Un poco más: las manos de la mediana se meten unos centímetros en la roca.
    return reach[len(reach) // 2] + WALL_MARGIN


def to_wall(track: list, distance: float) -> list:
    """De pie con la pared delante → tumbado sobre ella: lo que era arriba (y) pasa a ser adelante (z) y lo
    que era adelante, abajo. La pared queda en y = 0 y el cuerpo centrado en el origen a lo largo de ella."""
    turn = Matrix.Rotation(math.radians(90.0), 4, "X")
    mean_y = sum(m.translation.y for m in track) / len(track)
    mean_z = sum(m.translation.z for m in track) / len(track)
    # La cadera, a [distance] de la pared y a ~0,2 m por encima del centro del cuerpo.
    shift = Matrix.Translation(Vector((0.0, distance, 0.2 - mean_y)))
    back = Matrix.Translation(Vector((0.0, 0.0, -mean_z)))
    return [shift @ turn @ back @ m for m in track]


# --- Posturas sintéticas -----------------------------------------------------------------------------

def fk(basis: dict, rest: dict) -> dict:
    """Pose de cada hueso en el espacio de la armadura a partir de sus bases locales."""
    out = {}

    def visit(name):
        if name in out:
            return out[name]
        parent = rest[name]["parent"]
        m = basis.get(name, Matrix())
        if parent is None:
            out[name] = rest[name]["rest"] @ m
        else:
            out[name] = visit(parent) @ rest[parent]["rest"].inverted() @ rest[name]["rest"] @ m
        return out[name]

    for name in rest:
        visit(name)
    return out


def local_basis(name: str, pose: Matrix, arm_pose: dict, rest: dict) -> Matrix:
    """La base local de [name] para que quede en [pose] (armadura) bajo su padre tal como está."""
    parent = rest[name]["parent"]
    base = arm_pose[parent] @ rest[parent]["rest"].inverted() @ rest[name]["rest"]
    m = base.inverted() @ pose
    return Matrix.Translation(m.translation) @ m.to_quaternion().to_matrix().to_4x4() \
        if parent is None else m.to_quaternion().to_matrix().to_4x4()


def crouch(basis: dict, rest: dict, drop: float) -> dict:
    """[basis] con la cadera [drop] m más baja y los pies donde estaban: las rodillas se doblan más (IK de
    dos huesos en el plano en que ya lo estaban), los pies conservan su giro."""
    before = fk(basis, rest)
    out = {k: v.copy() for k, v in basis.items()}
    hips = rest["Hips"]["rest"] @ out["Hips"]
    hips.translation.y -= drop
    out["Hips"] = rest["Hips"]["rest"].inverted() @ hips
    for side in ("Left", "Right"):
        up, leg, foot = side + "UpLeg", side + "Leg", side + "Foot"
        if foot not in rest:
            continue
        now = fk(out, rest)
        a_pos = now[up].translation
        target = before[foot].translation
        a = (before[leg].translation - before[up].translation).length
        b = (before[foot].translation - before[leg].translation).length
        to = target - a_pos
        d = min(to.length, (a + b) * 0.999)
        t_dir = to.normalized()
        bend = before[leg].translation - before[up].translation
        old_t = (before[foot].translation - before[up].translation).normalized()
        bend = bend - old_t * bend.dot(old_t)
        bend = bend - t_dir * bend.dot(t_dir)
        bend = bend.normalized() if bend.length > 1e-6 else Vector((0.0, 0.0, -1.0))
        cos_a = max(-1.0, min(1.0, (a * a + d * d - b * b) / (2.0 * a * d)))
        thigh = t_dir * cos_a + bend * math.sqrt(max(0.0, 1.0 - cos_a * cos_a))
        old_thigh = (now[leg].translation - a_pos).normalized()
        swing = old_thigh.rotation_difference(thigh).to_matrix().to_4x4()
        up_pose = Matrix.Translation(a_pos) @ swing @ Matrix.Translation(-a_pos) @ now[up]
        out[up] = local_basis(up, up_pose, now, rest)
        now = fk(out, rest)
        knee = now[leg].translation
        swing = (now[foot].translation - knee).normalized().rotation_difference((target - knee).normalized())
        leg_pose = Matrix.Translation(knee) @ swing.to_matrix().to_4x4() @ Matrix.Translation(-knee) @ now[leg]
        out[leg] = local_basis(leg, leg_pose, now, rest)
        now = fk(out, rest)
        out[foot] = local_basis(foot, Matrix.Translation(now[foot].translation)
            @ before[foot].to_quaternion().to_matrix().to_4x4(), now, rest)
    return out


def pitch(m: Matrix, degrees: float) -> Matrix:
    return m @ Quaternion(Vector((1, 0, 0)), math.radians(degrees)).to_matrix().to_4x4()


def hold(base: dict, length: float, breathe: float = 0.0, feed: bool = False) -> list:
    """[base] quieta [length] s, respirando (periodo [breathe] s) o comiendo: el pecho, el cuello y la cabeza
    bajan a la carne dos veces por ciclo y la cabeza da un tirón de lado."""
    n = int(round(length * FPS)) + 1
    out = []
    keys = [(0.0, 0.0), (0.45, 1.0), (0.75, 0.7), (1.05, 1.0), (length, 0.0)]
    for i in range(n):
        t = i / FPS
        pose = {k: v.copy() for k, v in base.items()}
        if breathe > 0.0:
            s = math.sin(t / breathe * math.tau)
            for bone, amp in BREATHE.items():
                if bone in pose:
                    pose[bone] = pitch(pose[bone], amp * s)
            if "Head" in pose:
                sway = math.sin(t / (breathe * 2.0) * math.tau)
                pose["Head"] = pose["Head"] @ Quaternion(Vector((0, 1, 0)), math.radians(4.0 * sway)).to_matrix().to_4x4()
        if feed:
            w = 0.0
            for (t0, w0), (t1, w1) in zip(keys, keys[1:]):
                if t0 <= t <= t1:
                    u = (t - t0) / max(1e-6, t1 - t0)
                    w = w0 + (w1 - w0) * (0.5 - 0.5 * math.cos(u * math.pi))
                    break
            for bone, amp in FEED_DIP.items():
                if bone in pose:
                    pose[bone] = pitch(pose[bone], amp * w)
            if "Head" in pose:
                tug = math.sin(t / length * math.tau * 2.0) * w
                pose["Head"] = pose["Head"] @ Quaternion(Vector((0, 0, 1)), math.radians(9.0 * tug)).to_matrix().to_4x4()
        out.append(pose)
    return out


def death(base: dict, rest: dict) -> list:
    """Se le doblan las rodillas y cae de lado (hacia su derecha, -x de la armadura), girando sobre el pie de
    ese lado; rebota un poco al dar en el suelo y se queda."""
    length = 1.4
    n = int(round(length * FPS)) + 1
    start = rest["Hips"]["rest"] @ base["Hips"]
    pivot = Vector((start.translation.x - 0.18, 0.0, start.translation.z))
    out = []
    for i in range(n):
        t = i / FPS
        buckle = min(1.0, t / 0.3)
        buckle = 0.5 - 0.5 * math.cos(buckle * math.pi)
        fall = max(0.0, min(1.0, (t - 0.15) / 0.6))
        angle = 88.0 * fall * fall
        if t > 0.75:
            angle = 88.0 - 6.0 * math.sin(min(1.0, (t - 0.75) / 0.35) * math.pi)
        pose = {k: v.copy() for k, v in base.items()}
        m = Matrix.Translation(Vector((0.0, -0.12 * buckle, 0.0))) @ start
        m = Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(angle), 4, "Z") @ Matrix.Translation(-pivot) @ m
        pose["Hips"] = rest["Hips"]["rest"].inverted() @ m
        for bone, amp in (("Spine1", 8.0), ("Spine2", 10.0), ("Neck", 12.0), ("Head", 18.0)):
            if bone in pose:
                pose[bone] = pitch(pose[bone], amp * buckle)
        for bone in ("LeftLeg", "RightLeg"):
            if bone in pose:
                pose[bone] = pitch(pose[bone], -20.0 * buckle)
        out.append(pose)
    return out


def loop_blend(poses: list, frames: int) -> list:
    """Funde los últimos [frames] fotogramas con el primero: el último queda igual al primero."""
    if frames <= 0 or len(poses) <= frames:
        return poses
    first = poses[0]
    n = len(poses)
    for j in range(frames):
        i = n - frames + j
        w = (j + 1) / frames
        w = 0.5 - 0.5 * math.cos(w * math.pi)
        blended = {}
        for bone, m in poses[i].items():
            a_loc, a_rot, _a = m.decompose()
            b_loc, b_rot, _b = first[bone].decompose()
            if a_rot.dot(b_rot) < 0.0:
                b_rot = -b_rot
            rot = a_rot.slerp(b_rot, w)
            blended[bone] = Matrix.Translation(a_loc.lerp(b_loc, w)) @ rot.to_matrix().to_4x4()
        poses[i] = blended
    return poses


# --- Escritura -----------------------------------------------------------------------------------------

def write_action(arm, name: str, poses: list):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    bones = [pb.name for pb in arm.pose.bones]
    prev = {}
    columns = {b: {"loc": [[], [], []], "rot": [[], [], [], []]} for b in bones}
    for i, pose in enumerate(poses):
        frame = float(i + 1)
        for b in bones:
            m = pose.get(b, Matrix())
            loc, rot, _s = m.decompose()
            if b in prev and prev[b].dot(rot) < 0.0:
                rot = -rot
            prev[b] = rot
            for k in range(3):
                columns[b]["loc"][k] += [frame, loc[k]]
            for k in range(4):
                columns[b]["rot"][k] += [frame, rot[k]]
    for b in bones:
        pb = arm.pose.bones[b]
        pb.rotation_mode = "QUATERNION"
        for path, chans in (("location", columns[b]["loc"]), ("rotation_quaternion", columns[b]["rot"])):
            for k, co in enumerate(chans):
                fc = act.fcurve_ensure_for_datablock(arm, 'pose.bones["%s"].%s' % (b, path), index=k)
                fc.keyframe_points.add(len(co) // 2)
                fc.keyframe_points.foreach_set("co", co)
                for kp in fc.keyframe_points:
                    kp.interpolation = "LINEAR"
                fc.update()
    return act


# --- Texturas ----------------------------------------------------------------------------------------

def relink_textures(mesh, fbx_path: str) -> None:
    """El FBX de Meshy apunta a Material_0_baseColor.jpg y compañía, que no vienen: las texturas del zip se
    llaman como el FBX (.png, _normal.png, _roughness.png, _metallic.png)."""
    stem = os.path.splitext(fbx_path)[0]
    suffix = {"basecolor": "", "normal": "_normal", "roughness": "_roughness", "metallic": "_metallic"}
    for mat in mesh.data.materials:
        for node in mat.node_tree.nodes:
            if node.type != "TEX_IMAGE" or node.image is None:
                continue
            low = os.path.basename(node.image.filepath).lower()
            for key, suf in suffix.items():
                if key in low:
                    path = stem + suf + ".png"
                    if os.path.exists(path):
                        # Godot saca las texturas del GLB como <modelo>_<archivo>.jpg: con nombre corto.
                        short_path = os.path.join(tempfile.gettempdir(), "cave_mixamo",
                            ("albedo" if key == "basecolor" else key) + ".png")
                        os.makedirs(os.path.dirname(short_path), exist_ok=True)
                        shutil.copyfile(path, short_path)
                        node.image = bpy.data.images.load(short_path, check_existing=False)
                        if key != "basecolor":
                            node.image.colorspace_settings.name = "Non-Color"
                    else:
                        print("AVISO: falta", path)
                    break


# --- Principal -----------------------------------------------------------------------------------------

def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:]
    kind, fbx, out = argv[0], os.path.abspath(argv[1]), os.path.abspath(argv[2])
    donor_path = next((a.split("=", 1)[1] for a in argv[3:] if a.startswith("--donor=")), "")
    specs = CLIPS[kind]

    donor = {}
    donor_rest = {}
    if any("donor" in s for s in specs):
        if not donor_path:
            raise SystemExit("falta --donor=<fbx> (los clips %s salen de otro rig)" % [s["name"] for s in specs if "donor" in s])
        d_arm, _d_mesh = import_fbx(os.path.abspath(donor_path))
        d_actions = actions_by_name()
        donor_rest = rest_data(d_arm)
        for s in specs:
            if "donor" in s:
                frames = [s["hold"][1]] if "hold" in s else frame_list(s)
                donor[s["name"]] = sample(d_arm, d_actions[s["donor"]], frames)

    arm, mesh = import_fbx(fbx)
    actions = actions_by_name()
    rest = rest_data(arm)
    hips_height = rest["Hips"]["rest"].translation.y
    donor_scale = hips_height / donor_rest["Hips"]["rest"].translation.y if donor_rest else 1.0

    built = {}
    for s in specs:
        name = s["name"]
        if "hold" in s:
            src, frame = s["hold"]
            if "donor" in s:
                base = retarget(donor[name], donor_rest, rest, scale=donor_scale)[0]
            else:
                base = {k: v[0] for k, v in sample(arm, actions[src], [frame])[0].items()}
            if not s.get("wall"):
                # Sin lo que haya avanzado el clip hasta ese fotograma (el aterrizaje del salto, a 1,3 m):
                # la cadera sobre el origen, entre los pies.
                hips = hips_track([base], rest)[0]
                hips.translation.x = rest["Hips"]["rest"].translation.x
                hips.translation.z = rest["Hips"]["rest"].translation.z
                set_hips([base], rest, [hips])
            if s.get("crouch"):
                base = crouch(base, rest, s["crouch"])
            poses = hold(base, s["length"], s.get("breathe", 0.0), s.get("feed", False))
            if s.get("wall"):
                d = wall_distance(sample(arm, actions[src], [frame]))
                track = to_wall(hips_track(poses, rest), d)
                set_hips(poses, rest, track)
        elif "death" in s:
            src, frame = s["death"]
            base = {k: v[0] for k, v in sample(arm, actions[src], [frame])[0].items()}
            poses = death(base, rest)
        else:
            if "donor" in s:
                samples = donor[name]
                poses = retarget(samples, donor_rest, rest, scale=donor_scale)
            else:
                samples = sample(arm, actions[s["src"]], frame_list(s))
                if s.get("mirror"):
                    poses = retarget(samples, rest, rest, mirror=True)
                else:
                    poses = [{k: v[0] for k, v in f.items()} for f in samples]
            track = hips_track(poses, rest)
            if s.get("wall"):
                track = remove_rise_drift(track)
            if "in_place" in s:
                track = in_place(track, s["in_place"])
            if s.get("center"):
                # La cadera del primer fotograma sobre la de reposo (Meshy deja algunos clips corridos).
                rest_t = rest["Hips"]["rest"].translation
                dx = track[0].translation.x - rest_t.x
                dz = track[0].translation.z - rest_t.z
                track = [Matrix.Translation(Vector((-dx, 0.0, -dz))) @ m for m in track]
            if "arc" in s or s.get("no_rise"):
                track = shape_arc(track, s.get("arc", 1.0), s.get("no_rise", False))
            if s.get("wall"):
                track = to_wall(track, wall_distance(samples))
            set_hips(poses, rest, track)
            poses = loop_blend(poses, s.get("loop", 0))
            if s.get("repeat", 1) > 1:
                poses = poses[:-1] * (s["repeat"] - 1) + poses
        built[name] = poses
        print("CLIP %-12s %3d fotogramas (%.2f s)" % (name, len(poses), (len(poses) - 1) / FPS))

    # Fuera los clips de Meshy y el prefijo de los huesos (los grupos de vértices se renombran con ellos).
    arm.animation_data.action = None
    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act)
    for bone in arm.data.bones:
        bone.name = short(bone.name)
    for name, poses in built.items():
        write_action(arm, name, poses)
    for pb in arm.pose.bones:
        pb.matrix_basis = Matrix()
    arm.animation_data.action = bpy.data.actions["idle"]
    arm.animation_data.action_slot = bpy.data.actions["idle"].slots[0]

    rig_name, mesh_name = NAMES[kind]
    arm.name = rig_name
    mesh.name = mesh_name
    relink_textures(mesh, fbx)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=False,
        export_anim_slide_to_zero=True,
        export_frame_step=1,
        export_anim_single_armature=True,
        export_reset_pose_bones=True,
        export_def_bones=False,
        export_skins=True,
        export_yup=True,
        export_apply=False,
        export_tangents=True,
        export_image_format="JPEG",
        export_jpeg_quality=90,
    )
    print("EXPORTED", out)


main()

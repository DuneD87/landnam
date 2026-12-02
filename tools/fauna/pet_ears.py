"""Las orejas de una mascota (AnimalCompanion) como clips aparte, solo de orejas: caídas (en bucle, con
un vaivén), y de vez en cuando alzar una o las dos. Las acciones se añaden al esqueleto antes de exportar
(export_pet_blend.py --ears=tools/fauna/pet_ears.json): sus nombres van en el JSON y en el juego las
pone una capa propia (AnimalCompanion._ears) sobre los clips del cuerpo, a los que import_pack_model.gd
(--layer) les quita las pistas de las orejas.

Cada pose se da como giros (grados) de cada hueso en el marco del esqueleto en reposo (x a la izquierda
del perro, y hacia la cola, z arriba), alrededor de la cabeza del hueso: así no depende de cómo estén
orientados los huesos. La pose "up" es la de reposo (las orejas de punta del modelo).

Vista previa sin ventana (Cycles), con el pelo:
    ~/tools/blender-5.2.3-linux-x64/blender -b <mascota.blend> --factory-startup -P tools/fauna/pet_ears.py -- \\
        --rig="Perro · rig" --prefix=nuca --ears=tools/fauna/pet_ears.json --fur=tools/fauna/pet_fur.json \\
        --render=<carpeta> [--pose=down|left|up] [--views=face,front,three]
"""

import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


def load_config(path, prefix):
    with open(path if os.path.isabs(path) else os.path.join(ROOT, path)) as f:
        return json.load(f).get(prefix)


def _world_rotation(degrees):
    """Giros sobre x, y, z del esqueleto (grados), en ese orden."""
    rx, ry, rz = (math.radians(d) for d in degrees)
    return (Matrix.Rotation(rz, 4, "Z") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rx, 4, "X"))


def pose_quaternions(rig, pose):
    """{hueso: cuaternión local (rotation_quaternion)} que deja las orejas en [pose] ({hueso: [x, y, z]}
    grados), con los padres en reposo. Un hijo gira sobre lo que ya giró su padre."""
    out = {}
    # Lo que se acumula en el marco del esqueleto, de padre a hijo.
    applied = {}
    order = sorted(pose, key=lambda name: len(rig.data.bones[name].parent_recursive))
    for name in order:
        bone = rig.data.bones[name]
        parent_turn = applied.get(bone.parent.name, Matrix.Identity(4)) if bone.parent else Matrix.Identity(4)
        head = bone.head_local
        own = Matrix.Translation(head) @ _world_rotation(pose[name]) @ Matrix.Translation(-head)
        turn = parent_turn @ own
        applied[name] = turn
        rest = bone.matrix_local
        parent_rest = bone.parent.matrix_local if bone.parent else Matrix.Identity(4)
        # La pose del hueso en el marco del esqueleto y su base respecto al padre ya girado.
        posed = turn @ rest
        parent_posed = parent_turn @ parent_rest if bone.parent else Matrix.Identity(4)
        local_rest = parent_rest.inverted() @ rest
        basis = local_rest.inverted() @ (parent_posed.inverted() @ posed)
        out[name] = basis.to_quaternion()
    return out


def _key(rig, quats, frame, action):
    for name, q in quats.items():
        pb = rig.pose.bones[name]
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = q
        pb.keyframe_insert("rotation_quaternion", frame=frame, group=name)


def _blend(a, b, t):
    return {name: a[name].slerp(b[name], t) for name in a}


def build(rig, cfg):
    """Las acciones de orejas de [cfg] (pet_ears.json) en [rig]. Nada si no hay config."""
    if not cfg:
        return []
    bones = cfg["bones"]
    up = {name: Quaternion() for name in bones}
    down = pose_quaternions(rig, cfg["down"])
    sway = pose_quaternions(rig, cfg.get("sway", cfg["down"]))
    ad = rig.animation_data or rig.animation_data_create()
    made = []
    clips = cfg["clips"]
    fps = bpy.context.scene.render.fps

    def new_action(name):
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        ad.action = act
        return act

    def frame(seconds):
        return 1 + round(seconds * fps)

    # Caídas: de la caída al vaivén y vuelta.
    loop = cfg.get("loop_seconds", 4.0)
    act = new_action(clips["down"])
    _key(rig, down, frame(0.0), act)
    _key(rig, sway, frame(loop * 0.5), act)
    _key(rig, down, frame(loop), act)
    made.append(act)
    # Alzar: sube en "rise" s, se queda "hold" s (con un respingo a la mitad) y vuelve a caer en "fall" s.
    rise, hold, fall = cfg.get("rise", 0.35), cfg.get("hold", 2.2), cfg.get("fall", 0.7)
    for clip, which in ((clips["left_up"], cfg["left"]), (clips["both_up"], bones)):
        act = new_action(clip)
        raised = {name: (up[name] if name in which else down[name]) for name in bones}
        twitch = _blend(raised, down, cfg.get("twitch", 0.25))
        twitch = {name: (twitch[name] if name in which else down[name]) for name in bones}
        _key(rig, down, frame(0.0), act)
        _key(rig, raised, frame(rise), act)
        _key(rig, raised, frame(rise + hold * 0.45), act)
        _key(rig, twitch, frame(rise + hold * 0.55), act)
        _key(rig, raised, frame(rise + hold * 0.65), act)
        _key(rig, raised, frame(rise + hold), act)
        _key(rig, down, frame(rise + hold + fall), act)
        made.append(act)
    ad.action = None
    for pb in rig.pose.bones:
        pb.rotation_quaternion = Quaternion()
    for act in made:
        print("EARS %s (%d-%d)" % (act.name, act.frame_range[0], act.frame_range[1]))
    return made


def main():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import export_pet_blend
    import pet_fur
    a = export_pet_blend.args()
    rig, meshes = export_pet_blend.prepare(a)
    cfg = load_config(a["ears"], a.get("prefix", "pet"))
    if a.get("fur"):
        pet_fur.grow(rig, meshes, pet_fur.load_config(a["fur"], a.get("prefix", "pet")))
    build(rig, cfg)
    pose = a.get("pose", "down")
    quats = {"down": pose_quaternions(rig, cfg["down"]), "up": {n: Quaternion() for n in cfg["bones"]},
             "left": {n: (Quaternion() if n in cfg["left"] else q) for n, q in pose_quaternions(rig, cfg["down"]).items()}}[pose]
    for name, q in quats.items():
        rig.pose.bones[name].rotation_mode = "QUATERNION"
        rig.pose.bones[name].rotation_quaternion = q
    if a.get("render"):
        pet_fur.render(rig, a["render"], a.get("views", "face,front,three").split(","), rest=False)


if __name__ == "__main__":
    main()

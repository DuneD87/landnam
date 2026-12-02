"""Exporta el Obsidian Winged Terror (primer jefe, guardián de las bajadas al nivel 2 de las cuevas) a GLB.

Uso:
    ~/tools/blender-5.2.3-linux-x64/blender -b <Obsidian_Winged_Terror_Rig_vN.blend> \
        -P tools/monsters/blender/export_obsidian_terror.py -- models/monsters/obsidian_terror/obsidian_terror.glb

(El Blender del sistema no trae numpy y el exportador glTF lo pide: el 5.2 portable sí.)

Deja el rig y la malla. La malla aparte de las falanges entrelazadas del Jump_Slam (y el modificador MASK que
esconde los dedos mientras dura el agarre, movido por drivers) no sale: en el juego el golpe es rápido y las
manos ya se juntan con los huesos. Las patas van con IK (foot_IK, hock_target): el exportador muestrea la pose
final con las restricciones (export_force_sampling).

Nombres de clip en el juego: idle, walk, run, claw_right, jump_slam, y los que se añadan al .blend: uno de
recibir daño (nombre con hit/hurt/damage/daño/golpe) sale como "hurt", y uno de morir (death/die/dead/muerte/
morir) como "death". Cualquier otra acción sale con su nombre en minúsculas. A 30 fps. Mide 0,93 m y mira a -Y
en Blender (a +Z en Godot); la escena del juego lo escala.

Con "--measure" en vez de la ruta, mide los clips: velocidad de la garra derecha y altura de las manos y la
cadera por fotograma, para ajustar los golpes (data/fauna/combat/attacks/obsidian_*.tres).
"""

import sys

import bpy

RIG = "Obsidian · Rig"
MESH = "Obsidian Winged Terror"
FIXED = {
    "Idle": "idle",
    "Walk": "walk",
    "Run": "run",
    "Claw_Swipe_R": "claw_right",
    "Jump_Slam": "jump_slam",
}
HURT_WORDS = ("hit", "hurt", "damage", "daño", "dano", "golpe", "impact", "flinch")
DEATH_WORDS = ("death", "die", "dead", "muerte", "morir", "muere")


def game_name(action_name: str) -> str:
    if action_name in FIXED:
        return FIXED[action_name]
    low = action_name.lower()
    if any(w in low for w in DEATH_WORDS):
        return "death"
    if any(w in low for w in HURT_WORDS):
        return "hurt"
    return low.replace(" ", "_")


def measure() -> None:
    sc = bpy.context.scene
    rig = bpy.data.objects[RIG]
    for act_name in ("Claw_Swipe_R", "Jump_Slam"):
        act = bpy.data.actions.get(act_name)
        if act is None:
            continue
        rig.animation_data.action = act
        f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
        prev = None
        print("MEASURE", act_name, f0, f1)
        for f in range(f0, f1 + 1):
            sc.frame_set(f)
            pb = rig.pose.bones
            claw = rig.matrix_world @ pb["claws.R"].tail
            hand_l = rig.matrix_world @ pb["hand.L"].head
            hand_r = rig.matrix_world @ pb["hand.R"].head
            hips = rig.matrix_world @ pb["hips"].head
            speed = 0.0 if prev is None else (claw - prev).length * sc.render.fps
            prev = claw.copy()
            print("  f%3d t%.2f claw(%.2f,%.2f,%.2f) v%.2f  handsZ %.2f %.2f  handsY %.2f  hipsZ %.2f hipsY %.2f" % (
                f, (f - f0) / sc.render.fps, claw.x, claw.y, claw.z, speed, hand_l.z, hand_r.z,
                (hand_l.y + hand_r.y) * 0.5, hips.z, hips.y))


def main() -> None:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not argv:
        raise SystemExit("falta la ruta del .glb de salida (o --measure)")
    if argv[0] == "--measure":
        measure()
        return
    out = argv[0]

    rig = bpy.data.objects[RIG]
    mesh = bpy.data.objects[MESH]
    for ob in list(bpy.data.objects):
        if ob not in (rig, mesh):
            bpy.data.objects.remove(ob, do_unlink=True)
    # Los drivers y el MASK de las falanges: fuera.
    if mesh.animation_data:
        for d in list(mesh.animation_data.drivers):
            mesh.animation_data.drivers.remove(d)
    for md in list(mesh.modifiers):
        if md.type == "MASK":
            mesh.modifiers.remove(md)

    keep = set()
    used = {}
    for act in list(bpy.data.actions):
        name = game_name(act.name)
        if name in used:
            print("AVISO: '%s' y '%s' salen los dos como '%s'; se queda el primero" % (used[name], act.name, name))
            bpy.data.actions.remove(act)
            continue
        used[name] = act.name
        act.name = name
        act.use_fake_user = True
        keep.add(act)
    print("CLIPS", sorted(used.items()))

    rig.animation_data.action = bpy.data.actions["idle"]
    rig.name = "ObsidianRig"
    mesh.name = "ObsidianBody"
    for ob in (rig, mesh):
        ob.hide_set(False)
        ob.hide_viewport = False
        ob.hide_render = False
        for col in ob.users_collection:
            col.hide_viewport = False
            col.hide_render = False
    bpy.context.scene.render.fps = 30
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        use_selection=False,
        use_visible=False,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_anim_slide_to_zero=True,
        export_frame_step=1,
        export_anim_single_armature=True,
        export_reset_pose_bones=True,
        export_def_bones=False,
        export_skins=True,
        export_yup=True,
        export_apply=False,
        export_tangents=True,
    )
    print("EXPORTED", out)


main()

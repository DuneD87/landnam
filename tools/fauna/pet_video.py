"""Vídeo de repaso de las animaciones de una mascota (AnimalCompanion): todos los clips seguidos, cada uno
rotulado con su nombre, en Workbench y sin ventana. Para revisar a ojo lo que hace pet_anims.py.

    ~/tools/blender-5.2.3-linux-x64/blender -b "<rig y animaciones>.blend" --factory-startup \\
        -P tools/fauna/pet_video.py -- --rig="Gata · rig" --out="<vídeo>.mp4" [--clips=walk,sit] \\
        [--size=960x540] [--min=2.5] [--target=0,-0.1,0.55] [--dist=5.5] [--still=<fotograma>] [--look=color]

--look=color: con su textura y color (EEVEE, sol y cielo); si no, gris en Workbench (se lee mejor el
movimiento).

El .blend sale de pet_anims.py --save. Los clips en bucle se repiten hasta durar al menos --min segundos;
entre clip y clip, medio segundo quieto en la última pose.
"""

import math
import os
import sys

import bpy
from mathutils import Vector

FPS = 30


def args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = {}
    for a in argv:
        if a.startswith("--") and "=" in a:
            k, v = a[2:].split("=", 1)
            out[k] = v
    return out


def is_loop(act):
    """Un clip en bucle acaba en su primera pose (pet_anims lo cierra así)."""
    for fc in _fcurves(act):
        pts = fc.keyframe_points
        if len(pts) > 2 and abs(pts[0].co[1] - pts[-1].co[1]) > 1e-4:
            return False
    return True


def _fcurves(act):
    if hasattr(act, "layers") and act.layers:
        for layer in act.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    yield from bag.fcurves
    elif hasattr(act, "fcurves"):
        yield from act.fcurves


def _mat(name, color, emit=False, rough=0.9):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    if emit:
        bsdf.inputs["Emission Color"].default_value = color
        bsdf.inputs["Emission Strength"].default_value = 1.0
    return m


def color_look(sc, meshes, floor, texts, target):
    """--look=color: con su textura y color de verdad (EEVEE), sol de tarde y cielo. El brillo del modelo de
    Meshy (rugosidad 0,64 en su ORM) se ve de plástico: aquí, como en el juego, la piel va mate."""
    for o in meshes:
        if o.type != "MESH":
            continue
        for m in o.data.materials:
            if m is None or not m.use_nodes:
                continue
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    r = n.inputs["Roughness"]
                    for link in list(r.links):
                        m.node_tree.links.remove(link)
                    r.default_value = 0.85
    floor.data.materials.append(_mat("Suelo", (0.32, 0.36, 0.26, 1)))
    for t in texts:
        t.data.materials.append(_mat("Rótulo", (0.95, 0.95, 0.95, 1), emit=True))
    world = bpy.data.worlds.new("Cielo")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.55, 0.68, 0.85, 1)
    bg.inputs["Strength"].default_value = 0.9
    sc.world = world
    sun = bpy.data.objects.new("Sol", bpy.data.lights.new("Sol", "SUN"))
    sc.collection.objects.link(sun)
    sun.data.energy = 3.5
    sun.data.angle = math.radians(3)
    sun.rotation_euler = (math.radians(50), 0.0, math.radians(35))
    fill = bpy.data.objects.new("Contraluz", bpy.data.lights.new("Contraluz", "SUN"))
    sc.collection.objects.link(fill)
    fill.data.energy = 1.2
    fill.rotation_euler = (math.radians(60), 0.0, math.radians(200))
    sc.view_settings.view_transform = "AgX"


def main():
    a = args()
    sc = bpy.context.scene
    rig = bpy.data.objects[a["rig"]]
    rig.parent = None
    rig.matrix_world.identity()
    keep = {rig} | {o for o in bpy.data.objects if o.type == "MESH" and o.parent == rig}
    for o in list(bpy.data.objects):
        if o not in keep:
            bpy.data.objects.remove(o, do_unlink=True)
    bones = {b.name for b in rig.data.bones}
    only = a["clips"].split(",") if a.get("clips") else None
    actions = []
    for act in bpy.data.actions:
        names = {fc.data_path.split('"')[1] for fc in _fcurves(act) if fc.data_path.startswith("pose.bones")}
        if names and names <= bones and (only is None or act.name in only):
            actions.append(act)
    if only:
        actions.sort(key=lambda x: only.index(x.name))
    ad = rig.animation_data or rig.animation_data_create()
    for track in list(ad.nla_tracks):
        ad.nla_tracks.remove(track)
    ad.action = None
    track = ad.nla_tracks.new()
    track.name = "Repaso"
    min_s = float(a.get("min", 2.5))
    gap = round(0.5 * FPS)
    frame = 1
    labels = []
    for act in actions:
        f0, f1 = act.frame_range
        length = f1 - f0
        reps = max(1, math.ceil(min_s * FPS / max(length, 1))) if is_loop(act) else 1
        strip = track.strips.new(act.name, int(frame), act)
        strip.repeat = reps
        strip.extrapolation = "HOLD_FORWARD"
        if getattr(act, "slots", None) and len(act.slots):
            strip.action_slot = act.slots[0]
        end = frame + length * reps
        labels.append((act.name, int(frame), int(end + gap)))
        print("CLIP %s %d-%d x%d" % (act.name, frame, end, reps))
        frame = end + gap
    sc.frame_start, sc.frame_end = 1, int(frame)
    # Rótulos: un texto por clip, visible solo en su tramo.
    for name, s0, s1 in labels:
        cu = bpy.data.curves.new(name, "FONT")
        cu.body = name
        cu.size = 0.15
        txt = bpy.data.objects.new("Rótulo " + name, cu)
        sc.collection.objects.link(txt)
        txt.color = (0.1, 0.1, 0.1, 1)
        txt.visible_shadow = False
        keys = ([(1, True)] if s0 > 1 else []) + [(s0, False), (s1, True)]
        for f, hide in keys:
            txt.hide_render = hide
            txt.keyframe_insert("hide_render", frame=f)
    # Suelo, cámara y luz de estudio.
    mesh = bpy.data.meshes.new("Suelo")
    mesh.from_pydata([(-6, -6, 0), (6, -6, 0), (6, 6, 0), (-6, 6, 0)], [], [(0, 1, 2, 3)])
    floor = bpy.data.objects.new("Suelo", mesh)
    sc.collection.objects.link(floor)
    floor.color = (0.62, 0.64, 0.6, 1)
    target = Vector(tuple(float(v) for v in a.get("target", "0,-0.1,0.55").split(",")))
    dist = float(a.get("dist", "5.5"))
    cam = bpy.data.objects.new("Cámara", bpy.data.cameras.new("Cámara"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    cam.data.lens = 50
    d = Vector((0.78, -0.55, 0.3)).normalized()
    cam.location = target + d * dist
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    # Los rótulos, arriba a la izquierda de la imagen, mirando a la cámara.
    rot = cam.rotation_euler.to_matrix()
    right = rot @ Vector((1, 0, 0))
    up = rot @ Vector((0, 1, 0))
    half_w = dist * 18.0 / cam.data.lens
    for o in sc.objects:
        if o.type == "FONT":
            o.location = target - right * half_w * 0.92 + up * half_w * 0.48
            o.rotation_euler = cam.rotation_euler
    rig.color = (1, 1, 1, 1)
    for o in keep:
        if o.type == "MESH":
            o.color = (0.86, 0.83, 0.78, 1)
    if a.get("look") == "color":
        color_look(sc, keep, floor, [o for o in sc.objects if o.type == "FONT"], target)
    sh = sc.display.shading
    sc.render.engine = "BLENDER_WORKBENCH"
    sh.light = "STUDIO"
    sh.color_type = "OBJECT"
    sh.show_cavity = True
    sh.show_shadows = True
    sc.display.shadow_focus = 0.2
    if a.get("look") == "color":
        sc.render.engine = "BLENDER_EEVEE"
    w, h = (int(v) for v in a.get("size", "960x540").split("x"))
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.render.fps = FPS
    sc.render.fps_base = 1.0
    if hasattr(sc.render.image_settings, "media_type"):  # Blender 5: imagen o vídeo, antes del formato
        sc.render.image_settings.media_type = "VIDEO"
    sc.render.image_settings.file_format = "FFMPEG"
    sc.render.ffmpeg.format = "MPEG4"
    sc.render.ffmpeg.codec = "H264"
    sc.render.ffmpeg.constant_rate_factor = "HIGH"
    out = os.path.abspath(os.path.expanduser(a["out"]))
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if a.get("still"):
        # Solo un fotograma (para encuadrar): --still=<fotograma>, a PNG junto al vídeo.
        sc.frame_set(int(a["still"]))
        if hasattr(sc.render.image_settings, "media_type"):
            sc.render.image_settings.media_type = "IMAGE"
        sc.render.image_settings.file_format = "PNG"
        sc.render.filepath = os.path.splitext(out)[0] + "_%s.png" % a["still"]
        bpy.ops.render.render(write_still=True)
        print("STILL", sc.render.filepath)
        return
    sc.render.filepath = out
    bpy.ops.render.render(animation=True)
    print("VIDEO", out, "%d fotogramas (%.0f s)" % (sc.frame_end, sc.frame_end / FPS))


if __name__ == "__main__":
    main()

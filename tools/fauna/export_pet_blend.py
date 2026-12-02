"""Saca de un .blend de mascota (AnimalCompanion: el perro Nuca, más adelante el gato) lo que el juego usa.

    ~/tools/blender-5.2.3-linux-x64/blender -b <mascota.blend> --factory-startup -P tools/fauna/export_pet_blend.py -- \
        --rig="Perro · rig" --out=models/_pack/nuca/nuca.glb --textures=models/animals/nuca --prefix=nuca

- Se queda con el esqueleto (--rig) y las mallas que cuelgan de él; lo demás del .blend (la vista
  previa: agua, cuenco, cámaras, el recorrido del que cuelga el esqueleto) se borra.
- Las acciones del esqueleto salen todas, como clips del GLB, con nombre ASCII: las conocidas con el de
  CLIP_NAMES y el resto pasado a minúsculas sin acentos ("Ataque · mordisco corto" -> "ataque_mordisco_corto").
  Se muestrean (export_force_sampling): las patas llevan IK y copias de rotación, y el clip guarda el resultado.
  Las pistas NLA se silencian para que no se sumen al muestrear.
- Los materiales procedurales (los que no son una textura: el pelaje de orejas y cola, ruido sobre el
  color de los vértices) se hornean a texturas de color y de relieve (Cycles; bake_procedural) sobre un
  desplegado nuevo. Las texturas de imagen se guardan en --textures (<prefix>_<nombre>.png, o .jpg si vienen así).
- La oclusión ambiental de la geometría se hornea a "<color>_ao" (bake_ao): sombra entre los mechones.
- El Blender del sistema (5.0.1 de la distribución) no trae numpy y el exportador de glTF lo necesita:
  usar el portable.
- Los colores planos de los demás materiales (boca, lengua) se imprimen ("COLOR <material> r g b") para
  ponerlos en sus .tres.
"""

import os
import re
import sys
import unicodedata

import bpy

# El nombre del clip en el juego (AnimalCompanionProfile) para cada acción conocida del .blend.
CLIP_NAMES = {
    "Idle sentado": "sit",
    "Idle sentado · orejas quietas": "sit_still",
    "Idle · alerta": "idle_alert",
    "Caminar": "walk",
    "Correr · galope": "gallop",
    "Nadar · avance": "swim",
    "Idle nadando · flotar": "swim_idle",
    "Caer · aterrizar": "fall_land",
    "Alimentarse · comer": "eat",
    "Saltar · impulso y aterrizaje": "jump",
    "Ataque · mordisco corto": "bite",
    "Ataque · mordisco con salto": "bite_leap",
    "Trote": "trot",
    "Herido · reacción al daño": "hurt",
    "Caer malherido": "down",
    "Idle · herido": "idle_hurt",
    "Gruñir · recelo": "growl",
    "Olfatear": "sniff",
    # Las orejas (pet_ears.py): una capa aparte sobre los clips del cuerpo.
    "Orejas · caídas": "ears_down",
    "Oreja izquierda · alzada": "ear_left_up",
    "Orejas · alzadas": "ears_up",
}


# El nombre del PNG (<prefix>_<nombre>.png) de cada imagen conocida.
IMAGE_NAMES = {"Image_0": "fur", "Image_1": "fur_orm", "normal": "fur_normal",
               "pelaje_orejas_y_cola": "ears_tail", "pelaje_orejas_y_cola_normal": "ears_tail_normal",
               "Image_0_ao": "fur_ao", "pelaje_orejas_y_cola_ao": "ears_tail_ao"}


def slug(name: str) -> str:
    plain = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "_", plain.lower()).strip("_")


def args() -> dict:
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = {}
    for a in argv:
        key, _, value = a.lstrip("-").partition("=")
        out[key] = value
    return out


def action_fcurves(action):
    """Las fcurves de [action] (Blender 5: capas y ranuras; antes, action.fcurves)."""
    curves = []
    layers = getattr(action, "layers", None)
    if layers:
        for layer in layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    curves.extend(bag.fcurves)
    else:
        curves.extend(getattr(action, "fcurves", []))
    return curves


def deselect_all():
    for obj in bpy.context.view_layer.objects:
        obj.select_set(False)


def is_rig_action(action, bone_names) -> bool:
    for fc in action_fcurves(action):
        m = re.match(r'pose\.bones\["(.+?)"\]', fc.data_path)
        if m and m.group(1) in bone_names:
            return True
    return False


# Lado (px) de la textura a la que se hornea cada material procedural, y su margen (px).
BAKE_SIZE = 1024
BAKE_MARGIN = 8


def bake_procedural(meshes, prefix):
    """Hornea a texturas (color y relieve) los materiales sin imagen que llevan nodos: el pelaje de
    orejas y cola (ruido sobre el color de los vértices). Las mallas de cada material comparten un
    desplegado nuevo ("Horneado", smart project) y una textura de BAKE_SIZE; el material queda como
    imagen de color + mapa de normales, que el glTF lleva tal cual, y fuera los UV y colores de antes."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    bake = scene.render.bake
    bake.target = "IMAGE_TEXTURES"
    bake.margin = BAKE_MARGIN
    bake.use_pass_direct = False
    bake.use_pass_indirect = False
    bake.use_pass_color = True
    bake.normal_space = "TANGENT"
    groups = {}
    for obj in meshes:
        mats = [m for m in obj.data.materials if m is not None]
        if len(mats) != 1 or any(n.type == "TEX_IMAGE" for n in mats[0].node_tree.nodes):
            continue
        if not any(n.type in ("TEX_NOISE", "VALTORGB", "VERTEX_COLOR") for n in mats[0].node_tree.nodes):
            continue
        groups.setdefault(mats[0], []).append(obj)
    for mat, objs in groups.items():
        # Un desplegado para todas las mallas del material, juntas en la misma textura.
        for obj in objs:
            uv = obj.data.uv_layers.new(name="Horneado")
            obj.data.uv_layers.active = uv
        deselect_all()
        for obj in objs:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=0.004, scale_to_bounds=True)
        bpy.ops.object.mode_set(mode="OBJECT")
        name = slug(mat.name)
        color = bpy.data.images.new(name, BAKE_SIZE, BAKE_SIZE)
        normal = bpy.data.images.new(name + "_normal", BAKE_SIZE, BAKE_SIZE)
        normal.colorspace_settings.name = "Non-Color"
        nodes = mat.node_tree.nodes
        target = nodes.new("ShaderNodeTexImage")
        nodes.active = target
        target.image = color
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, target="IMAGE_TEXTURES")
        target.image = normal
        bpy.ops.object.bake(type="NORMAL", target="IMAGE_TEXTURES")
        # El material, de nuevo: las dos imágenes horneadas sobre el mismo BSDF (su aspereza se queda).
        bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
        out = next(n for n in nodes if n.type == "OUTPUT_MATERIAL")
        for n in list(nodes):
            if n not in (bsdf, out):
                nodes.remove(n)
        links = mat.node_tree.links
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = color
        links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        ntex = nodes.new("ShaderNodeTexImage")
        ntex.image = normal
        nmap = nodes.new("ShaderNodeNormalMap")
        links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        for obj in objs:
            me = obj.data
            for uv_name in [u.name for u in me.uv_layers if u.name != "Horneado"]:
                me.uv_layers.remove(me.uv_layers[uv_name])
            for attr_name in [c.name for c in me.color_attributes]:
                me.color_attributes.remove(me.color_attributes[attr_name])
        print("BAKED", mat.name, "->", name, [o.name for o in objs])


# Oclusión horneada: hasta dónde (m, en el tamaño del .blend) mira cada punto, y con cuántas muestras.
AO_DISTANCE = 0.12
AO_SAMPLES = 96


def bake_ao(meshes):
    """Hornea la oclusión ambiental de la geometría (los mechones se tapan unos a otros) a una textura
    gris por cada imagen de color: "<imagen de color>_ao", del mismo tamaño y sobre el mismo UV. Las
    mallas que comparten imagen de color (orejas y cola) comparten la de oclusión. El juego la pone como
    ao_texture: sin SSAO (solo en ultra), es lo que da sombra entre los mechones."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = AO_SAMPLES
    if scene.world is None:
        scene.world = bpy.data.worlds.new("AO")
    scene.world.light_settings.distance = AO_DISTANCE
    bake = scene.render.bake
    bake.target = "IMAGE_TEXTURES"
    bake.margin = BAKE_MARGIN
    groups = {}
    for obj in meshes:
        base = None
        for m in obj.data.materials:
            if m is None:
                continue
            for n in m.node_tree.nodes:
                if n.type == "TEX_IMAGE" and n.image is not None and n.image.colorspace_settings.name == "sRGB" \
                        and any(l.to_socket.name == "Base Color" for l in n.outputs["Color"].links):
                    base = n.image
            if base is not None:
                break
        if base is not None:
            groups.setdefault(base, []).append(obj)
    for base, objs in groups.items():
        ao = bpy.data.images.new(base.name + "_ao", base.size[0], base.size[1])
        ao.colorspace_settings.name = "Non-Color"
        temp = []
        for obj in objs:
            for m in obj.data.materials:
                if m is None:
                    continue
                node = m.node_tree.nodes.new("ShaderNodeTexImage")
                node.image = ao
                m.node_tree.nodes.active = node
                temp.append((m, node))
        deselect_all()
        for obj in objs:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.bake(type="AO", target="IMAGE_TEXTURES")
        for m, node in temp:
            m.node_tree.nodes.remove(node)
        # Que save_images la encuentre: un nodo suelto (sin enlazar) en el material de la primera malla.
        holder = objs[0].data.materials[0].node_tree.nodes.new("ShaderNodeTexImage")
        holder.image = ao
        print("AO", base.name, "->", ao.name, [o.name for o in objs])


def flat_colors(meshes):
    seen = set()
    for obj in meshes:
        for m in obj.data.materials:
            if m is None or m.name in seen:
                continue
            seen.add(m.name)
            for n in m.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    base = n.inputs["Base Color"]
                    if not base.is_linked:
                        c = base.default_value
                        print("COLOR %s %.4f %.4f %.4f rough %.3f" % (m.name, c[0], c[1], c[2],
                              n.inputs["Roughness"].default_value))


def save_images(meshes, folder, prefix):
    os.makedirs(folder, exist_ok=True)
    done = set()
    for obj in meshes:
        for m in obj.data.materials:
            if m is None:
                continue
            for n in m.node_tree.nodes:
                if n.type != "TEX_IMAGE" or n.image is None or n.image.name in done:
                    continue
                done.add(n.image.name)
                img = n.image
                # Tal como viene empaquetada (sin recomprimir): una JPEG sigue siendo .jpg.
                ext = "jpg" if img.file_format == "JPEG" else "png"
                path = os.path.join(folder, "%s_%s.%s" % (prefix, IMAGE_NAMES.get(img.name, slug(img.name)), ext))
                img.filepath_raw = path
                if img.source == "GENERATED":
                    img.file_format = "PNG"
                    img.save(filepath=path)
                else:
                    img.save()
                print("IMAGE", img.name, img.colorspace_settings.name, "->", path)


def prepare(a):
    """Lo común a exportar y a la vista previa del pelo (pet_fur.py): el esqueleto y sus mallas solos,
    los clips con su nombre, los materiales procedurales y la oclusión horneados. (rig, meshes)."""
    rig = bpy.data.objects[a["rig"]]
    prefix = a.get("prefix", "pet")
    meshes = [o for o in bpy.data.objects if o.type == "MESH" and o.parent == rig]
    keep = set([rig] + meshes)
    # El esqueleto cuelga del recorrido de la vista previa: suelto, donde está en reposo.
    rig.parent = None
    rig.matrix_world.identity()
    for obj in list(bpy.data.objects):
        if obj not in keep:
            bpy.data.objects.remove(obj, do_unlink=True)
    bone_names = {b.name for b in rig.data.bones}
    ad = rig.animation_data or rig.animation_data_create()
    for track in ad.nla_tracks:
        track.mute = True
    ad.action = None
    actions = [act for act in bpy.data.actions if is_rig_action(act, bone_names)]
    for act in bpy.data.actions:
        if act not in actions:
            bpy.data.actions.remove(act)
    for act in actions:
        new = CLIP_NAMES.get(act.name, slug(act.name))
        print("CLIP %s <- %s (%d-%d)" % (new, act.name, act.frame_range[0], act.frame_range[1]))
        act.name = new
        act.use_fake_user = True
    # Las mechas esculpidas del modelo, fundidas con el cuerpo donde va nuestro pelo (pet_fur.flatten):
    # antes de hornear la oclusión, que no se quede con su sombra.
    if a.get("fur"):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import pet_fur
        pet_fur.flatten(rig, meshes, pet_fur.load_config(a["fur"], prefix))
    flat_colors(meshes)
    bake_procedural(meshes, prefix)
    bake_ao(meshes)
    return rig, meshes


def main():
    a = args()
    rig, meshes = prepare(a)
    prefix = a.get("prefix", "pet")
    if a.get("textures"):
        save_images(meshes, a["textures"], prefix)
    keep = [rig] + meshes
    # Las orejas (pet_ears.py): sus clips, con el nombre del juego.
    if a.get("ears"):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import pet_ears
        for act in pet_ears.build(rig, pet_ears.load_config(a["ears"], prefix)):
            act.name = CLIP_NAMES.get(act.name, slug(act.name))
            print("CLIP %s (orejas)" % act.name)
    # Las animaciones del cuerpo (pet_anims.py con el módulo de la mascota): sustituyen a las del .blend
    # con el mismo nombre de juego y añaden las que falten.
    if a.get("anims"):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import pet_anims
        for act in pet_anims.build(rig, a["anims"]):
            print("CLIP %s (pet_anims)" % act.name)
    # El pelo (pet_fur.py): mechones sobre el cuerpo, si la mascota los tiene en --fur.
    if a.get("fur"):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import pet_fur
        fur = pet_fur.grow(rig, meshes, pet_fur.load_config(a["fur"], prefix))
        if fur is not None:
            keep.append(fur)
    deselect_all()
    for obj in keep:
        obj.select_set(True)
    out = a["out"]
    os.makedirs(os.path.dirname(out), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out,
        export_format="GLB",
        use_selection=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_frame_step=1,
        export_anim_slide_to_zero=True,
        export_def_bones=False,
        # El color de los mechones (pet_fur): las demás mallas no llevan.
        export_vertex_color="ACTIVE",
        export_yup=True,
        export_apply=False,
        export_image_format="NONE",
    )
    print("EXPORTED", out, "fps", bpy.context.scene.render.fps)


if __name__ == "__main__":
    main()

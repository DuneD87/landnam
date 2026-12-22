extends RefCounted

## Árboles ya generados, en user://maps/trees/<escena>-<huella>.res. Crear un Tree3D Branching cuesta
## ~1,3 s (la extensión lo genera al instanciar la escena y otra vez al duplicarla, y luego va el
## sombreado de la copa) y sale siempre igual; leerlo guardado, ~2 ms. La huella lleva la escena, la
## extensión y los scripts que retocan la malla: al cambiar cualquiera se vuelve a generar solo.
##
## Las texturas, los shaders y los scripts van por referencia, no dentro del fichero.

const DIR := "user://maps/trees/"
## Subir si cambia lo que guarda Planet._build_tree_packed_scene sin que cambie ningún fichero de SOURCES.
const VERSION := 1
const SOURCES: Array[String] = ["res://scripts/planet/tree_crown_shading.gd", "res://scripts/planet/palm_vertex_data.gd"]
const EXTENSION_DIR := "res://addons/Tree3D/"
const _META := &"tree"

static var _generator_key := ""


## El árbol guardado de [scene_path], como lo devuelve Planet._build_tree_packed_scene (sin
## perch_data), o {} si no está, si la escena no es un árbol o si algo de lo que depende ha cambiado.
static func fetch(scene_path: String) -> Dictionary:
	var path := path_for(scene_path)
	if not FileAccess.file_exists(path):
		return {}
	var saved := ResourceLoader.load(path)
	var tree: Variant = saved.get_meta(_META, {}) if saved != null else {}
	if not (tree is Dictionary) or not (tree.get("scene") is PackedScene) or not (tree.get("mesh") is ArrayMesh):
		return {}
	# Copia: el recurso es de todos los que lo lean. El tipo del array no se guarda.
	var out: Dictionary = tree.duplicate()
	var points: Array[Vector3] = []
	points.assign(tree.perch_points)
	out.perch_points = points
	return out


static func store(scene_path: String, tree: Dictionary) -> void:
	var path := path_for(scene_path)
	DirAccess.make_dir_recursive_absolute(DIR)
	var saved := Resource.new()
	var content := tree.duplicate()
	content.erase("perch_data")
	saved.set_meta(_META, content)
	# Con otro nombre hasta que está entero: puede haber otro proceso del juego leyéndolo.
	var pending := "%s.%d.res" % [path.get_basename(), OS.get_process_id()]
	var err := ResourceSaver.save(saved, pending, ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = DirAccess.rename_absolute(pending, path)
	if err != OK:
		push_warning("[árboles] no se pudo guardar %s: %s" % [path, error_string(err)])
		return
	# Las versiones anteriores de este árbol.
	var prefix := scene_path.get_file().get_basename() + "-"
	for file in DirAccess.get_files_at(DIR):
		if file.begins_with(prefix) and file != path.get_file():
			DirAccess.remove_absolute(DIR + file)


static func path_for(scene_path: String) -> String:
	var key := "%s|%s|%s" % [scene_path, PlanetRelief.content_hash(scene_path), generator_key()]
	return "%s%s-%s.res" % [DIR, scene_path.get_file().get_basename(), key.md5_text()]


static func generator_key() -> String:
	if _generator_key == "":
		var parts := PackedStringArray(["v%d" % VERSION, Engine.get_version_info().string])
		for source in SOURCES:
			parts.append(PlanetRelief.content_hash(source))
		for file in DirAccess.get_files_at(EXTENSION_DIR):
			if file.get_extension() in ["so", "dll"]:
				parts.append(FileAccess.get_md5(EXTENSION_DIR + file))
		_generator_key = "|".join(parts)
	return _generator_key

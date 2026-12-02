extends SceneTree

## Saca de un FBX de un pack de animales (WildMesh) lo que el juego usa, para no meter el FBX en el
## repositorio: traen todas sus animaciones y pesan decenas o cientos de MB.
##   - El modelo (mallas, esqueleto y piel) como escena .scn, con los mismos nombres de nodo que el
##     FBX importado, así que los clips sacados de él le sirven tal cual. Sin materiales (los pone
##     cada especie) y con su AnimationPlayer vacío (SkinnedModel le pone la librería).
##   - Los clips que se piden (--clips, con comodines; sin --clips, todos) en una AnimationLibrary,
##     sin el prefijo de la toma ("SK-Wolf|Walk" → "Walk"), en bucle los que casan con --loop, con
##     los alias de --alias ("Idle:Idle_Breathing": el mismo clip con el nombre común de las
##     escenas de criatura, aunque el pack traiga uno con ese nombre) y, con --root, colgando las
##     pistas del nodo del modelo bajo NPCModel.
## --in_place="Raíz" quita la pista de posición de esos huesos (separados por comas): el clip se queda en
## el sitio y lo que avanza, salta o cae lo pone el código (las mascotas, AnimalCompanion).
## --layer="ear*=Oreja*|Punta de oreja*": los clips que casan con el patrón de la izquierda se quedan
## solo con las pistas de esos huesos (una capa aparte: las orejas de las mascotas, AnimalCompanion) y
## a los demás se les quitan.
## --add="Death:res://models/animals/horse/horse_death.res" añade a la librería clips sacados de otro
## animal con tools/fauna/retarget_clip.gd (con --track_root al nodo del modelo bajo NPCModel).
## El FBX se copia antes a models/_pack/ (fuera de git) para que Godot lo importe.
##   godot --headless --path . --script res://tools/fauna/import_pack_model.gd -- \
##       --source=res://models/_pack/boar/SK_Boar.fbx --out=res://models/animals/boar/boar.scn \
##       --anims=res://models/animals/boar/boar_anims.res --clips="Idle_Breathing,WalkMedium_F,RunFast_F" \
##       [--loop="Idle*,Walk*,Run*"] [--alias="Idle:Idle_Breathing,Run:WalkMedium_F"] [--root=boar]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		args[parts[0]] = parts[1] if parts.size() > 1 else ""
	for key in ["source", "out", "anims"]:
		if not args.has(key):
			push_error("Falta --%s" % key)
			quit(1)
			return
	var scene: Node3D = (load(args.source) as PackedScene).instantiate()
	var players := scene.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_error("%s no trae AnimationPlayer" % args.source)
		quit(1)
		return
	var player := players[0] as AnimationPlayer
	var library := _library(player, args)
	if library == null:
		quit(1)
		return
	var err := ResourceSaver.save(library, args.anims, ResourceSaver.FLAG_COMPRESS)
	print("%d clips → %s (%s)" % [library.get_animation_list().size(), args.anims, error_string(err)])
	if err != OK:
		quit(1)
		return
	# El modelo: sus recursos, copias propias, para que la escena no dependa del FBX importado.
	for library_name in player.get_animation_library_list():
		player.remove_animation_library(library_name)
	for node in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		var mesh := mesh_instance.mesh.duplicate() as ArrayMesh
		mesh.shadow_mesh = null
		for i in mesh.get_surface_count():
			mesh.surface_set_material(i, null)
		mesh_instance.mesh = mesh
		if mesh_instance.skin != null:
			mesh_instance.skin = mesh_instance.skin.duplicate()
		for i in mesh_instance.get_surface_override_material_count():
			mesh_instance.set_surface_override_material(i, null)
	var packed := PackedScene.new()
	err = packed.pack(scene)
	if err == OK:
		err = ResourceSaver.save(packed, args.out, ResourceSaver.FLAG_COMPRESS)
	scene.free()
	var dependencies := ResourceLoader.get_dependencies(args.out)
	print("modelo → %s (%s), dependencias: %s" % [args.out, error_string(err), dependencies])
	quit(0 if err == OK and dependencies.is_empty() else 1)


func _library(player: AnimationPlayer, args: Dictionary) -> AnimationLibrary:
	var wanted: PackedStringArray = String(args.get("clips", "")).split(",", false)
	var loops: PackedStringArray = String(args.get("loop", "")).split(",", false)
	var root_path: String = args.get("root", "")
	var aliases := {}
	for pair in String(args.get("alias", "")).split(",", false):
		aliases[pair.get_slice(":", 0).strip_edges()] = pair.get_slice(":", 1).strip_edges()
	var library := AnimationLibrary.new()
	for take in player.get_animation_list():
		var clip_name := String(take).get_slice("|", String(take).get_slice_count("|") - 1)
		var keep := wanted.is_empty() or aliases.values().has(clip_name)
		for pattern in wanted:
			keep = keep or clip_name.match(pattern.strip_edges())
		if not keep:
			continue
		var anim := player.get_animation(take).duplicate(true) as Animation
		_split_layer(anim, clip_name, String(args.get("layer", "")))
		for bone in String(args.get("in_place", "")).split(",", false):
			for track in range(anim.get_track_count() - 1, -1, -1):
				if anim.track_get_type(track) == Animation.TYPE_POSITION_3D \
						and String(anim.track_get_path(track)).ends_with(":" + bone.strip_edges()):
					anim.remove_track(track)
		for pattern in loops:
			if clip_name.match(pattern.strip_edges()):
				anim.loop_mode = Animation.LOOP_LINEAR
				break
		if root_path != "":
			for track in anim.get_track_count():
				anim.track_set_path(track, NodePath("%s/%s" % [root_path, anim.track_get_path(track)]))
		library.add_animation(StringName(clip_name), anim)
	for pair in String(args.get("add", "")).split(",", false):
		var added := load(pair.get_slice(":", 1).strip_edges() + ":" + pair.get_slice(":", 2).strip_edges()) as Animation \
			if pair.get_slice_count(":") > 2 else null
		if added == null:
			push_error("--add: no se puede cargar %s" % pair)
			return null
		library.add_animation(StringName(pair.get_slice(":", 0).strip_edges()), added)
	# Los orígenes, todos antes de poner ninguno: con "Run:Walk,Sprint:Run", Sprint es el Run del
	# pack y no el Walk que acaba de pasar a llamarse Run.
	var sources := {}
	for alias in aliases:
		var source := StringName(aliases[alias])
		if not library.has_animation(source):
			push_error("--alias %s: no hay clip %s" % [alias, source])
			return null
		sources[alias] = library.get_animation(source)
	# El alias pisa el clip del pack que se llame igual (la cierva trae su propio Run, un galope):
	# saltárselo dejaba ese clip donde se pedía otro, sin avisar.
	for alias in sources:
		if library.has_animation(StringName(alias)):
			if library.get_animation(StringName(alias)) != sources[alias]:
				print("--alias %s: sustituye al %s del pack" % [alias, alias])
			library.remove_animation(StringName(alias))
		library.add_animation(StringName(alias), sources[alias])
	for pattern in wanted:
		if not library.get_animation_list().any(func(clip: StringName) -> bool: return String(clip).match(pattern.strip_edges())):
			push_error("--clips: ninguno casa con %s" % pattern)
			return null
	return library


## --layer: deja en [anim] solo las pistas de los huesos de la capa si [clip] es de ella, o se las quita.
func _split_layer(anim: Animation, clip: String, spec: String) -> void:
	if spec == "" or not spec.contains("="):
		return
	var clip_pattern := spec.get_slice("=", 0).strip_edges()
	var bones := Array(spec.get_slice("=", 1).split("|", false))
	var in_layer := clip.match(clip_pattern)
	for track in range(anim.get_track_count() - 1, -1, -1):
		var path := String(anim.track_get_path(track))
		var bone := path.get_slice(":", 1) if path.contains(":") else ""
		var of_layer := bones.any(func(p: String) -> bool: return bone.match(p.strip_edges()))
		if of_layer != in_layer:
			anim.remove_track(track)

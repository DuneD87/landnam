class_name RenderCommands
extends ConsoleCommandGroup

## Dibujo y rendimiento: perfilado, escala, terreno, sombras y luz por bandas.

const TERRAIN_USAGE := "terrain [collision <lods>] [normalmap on|off] [blocks 16|32] [shadowlod <lod>|all] [horizon on|off] [shader on|off]"
## Fragmento mínimo de `terrain shader off`: gris liso, y los varyings que lee light() (la sombra del
## horizonte del planeta), para que la luz sea la de siempre.
const TERRAIN_FLAT_FRAGMENT := """void fragment() {
	vec3 up = normalize(world_pos - (center - u_world_offset));
	v_planet_up_view = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
	v_surface_radius = max(radius + height, radius + 0.001);
	v_fragment_ao = 1.0;
	v_snow_sparkle = 0.0;
	ALBEDO = vec3(0.3);
	ROUGHNESS = 0.8;
	AO = 1.0;
	AO_LIGHT_AFFECT = 0.0;
	METALLIC = 0.0;
}

"""
const TOON_USAGE := "toon [on|off|<0-1>] [threshold <x>] [softness <x>] [gradient <0-1>]"
## Palabras de `toon` y el global uniform de toon_light.gdshaderinc que ajusta cada una.
const TOON_KEYS := {"threshold": &"toon_threshold", "softness": &"toon_softness", "gradient": &"toon_gradient"}
## Alias del prototipo para conservar los comandos ya usados; la ayuda y Tab usan inglés.
const TOON_ALIASES := {"umbral": "threshold", "suave": "softness", "degradado": "gradient"}
## Valores de la luz por bandas tal como se subieron (global uniform -> float); vacío hasta el
## primer `toon`, que parte de los de project.godot.
var _toon: Dictionary = {}


func _register() -> void:
	_add("perf", "perf [on|off]", "CON_HELP_PERF", _cmd_perf)
	_add("fps", "fps [n]", "CON_HELP_FPS", _cmd_fps)
	_add("scale", "scale [0.25-2.0]", "CON_HELP_SCALE", _cmd_scale)
	_add("shadows", "shadows [on|off]", "CON_HELP_SHADOWS", _cmd_shadows)
	_add("toon", TOON_USAGE, "CON_HELP_TOON", _cmd_toon, 0, _complete_toon)
	_add("terrain", TERRAIN_USAGE, "CON_HELP_TERRAIN", _cmd_terrain)


## Enciende o apaga el perfilado. Apagado, los report_cost repartidos por el juego no hacen nada
## y el detector de picos ni siquiera pide estadísticas al terreno.
func _cmd_perf(args: PackedStringArray) -> String:
	DebugStats.profiling = _switch(args, DebugStats.profiling)
	if not DebugStats.profiling:
		return paint(COLOR_MUTED, tr("CON_PERF_OFF"))
	return "%s %s" % [paint(COLOR_OK, tr("CON_PERF_ON")), tr("CON_PERF_ON_HINT")]


## Techo de FPS. Sin vsync el frame corre tan rapido como la GPU deje, asi que fijar el ritmo separa
## un paron de verdad de la variacion normal.
func _cmd_fps(args: PackedStringArray) -> String:
	if not args.is_empty():
		if not args[0].is_valid_int():
			return paint(COLOR_ERR, tr("CON_FPS_USAGE"))
		Engine.max_fps = maxi(args[0].to_int(), 0)
	if Engine.max_fps == 0:
		return paint(COLOR_MUTED, tr("CON_FPS_UNCAPPED"))
	return paint(COLOR_OK, tr("CON_FPS_CAP") % Engine.max_fps)


## Escala de render 3D. Es la biseccion de la fase 'dibujo': si un pico se cae al bajar la escala el
## cuello es de pixel (fill), y si no se mueve es envio de comandos o driver.
func _cmd_scale(args: PackedStringArray) -> String:
	var vp := get_viewport()
	if not args.is_empty():
		if not args[0].is_valid_float():
			return _usage("scale <0.25-2.0>")
		vp.scaling_3d_scale = clampf(args[0].to_float(), 0.25, 2.0)
	var size := vp.get_visible_rect().size
	return paint(COLOR_OK, tr("CON_SCALE") % [vp.scaling_3d_scale,
		int(size.x * vp.scaling_3d_scale), int(size.y * vp.scaling_3d_scale),
		int(size.x), int(size.y)])


func _cmd_shadows(args: PackedStringArray) -> String:
	var sun := _get_sun()
	var light: DirectionalLight3D = sun.get("sun_light") if sun != null else null
	if light == null:
		return paint(COLOR_ERR, tr("CON_NO_SUN"))
	if not args.is_empty():
		light.shadow_enabled = _is_on(args[0])
	var elevation := rad_to_deg(asin(clampf(light.global_basis.z.normalized().dot(_local_up()), -1.0, 1.0))) if _local_up() != Vector3.ZERO else NAN
	return paint(COLOR_OK if light.shadow_enabled else COLOR_MUTED, tr("CON_SHADOWS") % [
		_on_off(light.shadow_enabled), elevation])


## Arriba local del jugador (desde el centro de su planeta), o cero sin jugador.
func _local_up() -> Vector3:
	var player := _get_player()
	var loader = player.planet if player != null else null
	if loader == null:
		return Vector3.ZERO
	return (player.global_position - loader.global_position).normalized()


func _cmd_toon(args: PackedStringArray) -> String:
	if _toon.is_empty():
		for key: StringName in [&"toon_amount", &"toon_threshold", &"toon_softness", &"toon_gradient"]:
			_toon[key] = float(ProjectSettings.get_setting("shader_globals/" + key)["value"])
	var next := _toon.duplicate()
	if args.is_empty():
		next[&"toon_amount"] = 0.0 if next[&"toon_amount"] > 0.0 else 1.0
	var i := 0
	while i < args.size():
		var word := args[i].to_lower()
		word = TOON_ALIASES.get(word, word)
		if word in ["on", "off"]:
			next[&"toon_amount"] = 1.0 if word == "on" else 0.0
			i += 1
		elif word.is_valid_float():
			next[&"toon_amount"] = clampf(word.to_float(), 0.0, 1.0)
			i += 1
		elif TOON_KEYS.has(word) and i + 1 < args.size() and args[i + 1].is_valid_float():
			var key: StringName = TOON_KEYS[word]
			var value := maxf(args[i + 1].to_float(), 0.0)
			next[key] = minf(value, 1.0) if key == &"toon_gradient" else value
			i += 2
		else:
			return _usage(TOON_USAGE)
	_toon = next
	for key: StringName in _toon:
		RenderingServer.global_shader_parameter_set(key, _toon[key])
	var amount: float = _toon[&"toon_amount"]
	return paint(COLOR_OK if amount > 0.0 else COLOR_MUTED, tr("CON_TOON_STATUS") % [
		amount, _toon[&"toon_threshold"], _toon[&"toon_softness"], _toon[&"toon_gradient"]])


func _complete_toon() -> PackedStringArray:
	return PackedStringArray(["on", "off"] + TOON_KEYS.keys())


## Colisión y normalmaps de detalle de todos los VoxelLodTerrain. collision_lod_count 0 = colisión en
## TODOS los LOD (medido); solo afecta a los bloques que se mallen a partir de ahora.
func _cmd_terrain(args: PackedStringArray) -> String:
	var terrains := get_tree().root.find_children("*", "VoxelLodTerrain", true, false)
	if terrains.is_empty():
		return paint(COLOR_ERR, tr("CON_NO_TERRAIN"))
	var i := 0
	while i + 1 < args.size():
		var key := args[i].to_lower()
		var value := args[i + 1].to_lower()
		if key == "shader":
			# Todos los bloques comparten el Shader: con cambiarle el código basta. Al volver a uno
			# ya compilado, unos segundos con el pipeline de reserva (docs/terrain_materials.md).
			if not value in ["on", "off", "1", "0", "true", "false"] or not _set_terrain_shader(terrains, _is_on(value)):
				return _usage(TERRAIN_USAGE)
			i += 2
			continue
		for t: VoxelLodTerrain in terrains:
			if key == "collision" and value.is_valid_int():
				t.collision_lod_count = maxi(value.to_int(), 0)
			elif key == "normalmap":
				t.normalmap_enabled = _is_on(value)
			elif key == "blocks" and value in ["16", "32"]:
				# Remalla el terreno entero (unos 40 s). Con 32 hay un tercio menos de bloques y de
				# draws (medido: -0,7 ms de CPU de render), pero cada bloque del instancer y cada
				# remallado al cavar abarca ocho veces más volumen.
				t.mesh_block_size = value.to_int()
			elif key in ["shadowlod", "shadow"] and "shadow_casting_max_lod" in t \
					and (value.is_valid_int() or value == "all"):
				# LOD más grueso cuyos bloques proyectan sombra (módulo parcheado); "all" = todos.
				# Mirando hacia el barco el sol añadía ~860 dibujos de bloques lejanos al pase de sombra.
				t.set("shadow_casting_max_lod", 32 if value == "all" else maxi(value.to_int(), 0))
			elif key == "horizon" and "horizon_culling_enabled" in t:
				# Descarte de los bloques tapados por la curvatura del planeta (PlanetLoader._setup_horizon_culling).
				# Sin radio de esfera maciza (planeta sin buscar) no hace nada.
				t.set("horizon_culling_enabled", _is_on(value))
			else:
				return _usage(TERRAIN_USAGE)
		i += 2
	var out := paint(COLOR_INFO, tr("CON_TERRAINS"))
	for t: VoxelLodTerrain in terrains:
		var owner_name: String = t.owner.name if t.owner != null else t.name
		out += "\n  %s: %s" % [owner_name, tr("CON_TERRAIN_LINE") % [
			tr("CON_TERRAIN_ALL") if t.collision_lod_count == 0 else str(t.collision_lod_count), t.lod_count,
			"on" if t.normalmap_enabled else "off"]]
		if "shadow_casting_max_lod" in t:
			out += " · shadowlod %d" % int(t.get("shadow_casting_max_lod"))
		if "horizon_culling_enabled" in t:
			if t.get("horizon_culling_enabled"):
				var st: Dictionary = t.get_statistics()
				out += " · horizon %d/%d bloques ocultos (r %.0f)" % [int(st.get("horizon_culled_blocks", 0)),
					int(st.get("horizon_tested_blocks", 0)), float(t.get("horizon_occluder_radius"))]
				var skip := str(st.get("horizon_skip_reason", ""))
				if not skip.is_empty():
					out += " [%s]" % skip
			else:
				out += " · horizon off"
		var shader := _terrain_shader(t)
		if shader != null:
			out += " · shader %s" % ("off" if shader.has_meta(&"full_code") else "on")
	return out


## El Shader del material del terreno (planet_biomes.gdshader), o null.
func _terrain_shader(terrain: VoxelLodTerrain) -> Shader:
	var material := terrain.material as ShaderMaterial
	if material == null or material.shader == null \
			or not material.shader.resource_path.ends_with("planet_biomes.gdshader"):
		return null
	return material.shader


## `terrain shader off`: el fragmento del terreno pasa a gris liso, con la luz de siempre (light() y
## el vértice no cambian), para ver en el juego lo que cuesta su shader; `on` lo devuelve. El código
## original se guarda en el propio Shader mientras está apagado.
func _set_terrain_shader(terrains: Array, on: bool) -> bool:
	var done := false
	for t: VoxelLodTerrain in terrains:
		var shader := _terrain_shader(t)
		if shader == null:
			continue
		done = true
		if on and shader.has_meta(&"full_code"):
			shader.code = shader.get_meta(&"full_code")
			shader.remove_meta(&"full_code")
		elif not on and not shader.has_meta(&"full_code"):
			var code := shader.code
			var a := code.find("void fragment() {")
			var b := code.find("void light()")
			if a < 0 or b < a:
				return false
			shader.set_meta(&"full_code", code)
			shader.code = code.substr(0, a) + TERRAIN_FLAT_FRAGMENT + code.substr(b)
	return done

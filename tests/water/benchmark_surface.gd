extends Node

## Forward+ con ventana. El SubViewport a 1080p mide la escena completa, incluido el fondo.
## -- --reference=res://...gdshader alterna con otra versión en la misma ejecución.
## --msaa=2 o --msaa=4 para comprobar los bordes al resolver la profundidad.
const SIZE := Vector2i(1920, 1080)
const VIEWS := [&"sea", &"storm", &"far", &"river", &"slope", &"rapids", &"mouth",
	&"bank", &"wake", &"horizon", &"hidden", &"shore", &"cliff"]
const R := 29950.0
const TIME_S := 84.2
const FRAMES := 48
const PASSES := 4

# --axis coloca la cámara cerca del eje Z del planeta, donde domina un plano
# de la espuma. La orientación predeterminada necesita las tres proyecciones.
var up := Vector3(0.0, 0.08, -0.99679486) if "--axis" in OS.get_cmdline_user_args() else Vector3(0.6, 0.64, 0.48)
var forward := Vector3.UP.cross(up).normalized()
var right := forward.cross(up)

var view := SubViewport.new()
var camera := Camera3D.new()
var surface := MeshInstance3D.new()
var bottom := MeshInstance3D.new()
var variants := {}
var output := ""


func _ready() -> void:
	get_window().mode = Window.MODE_MINIMIZED
	_run.call_deferred()


func _run() -> void:
	var source := OceanSystem.SURFACE_MATERIAL
	if not source.shader or source.shader.get_shader_uniform_list().is_empty():
		push_error("Shader de agua inválido")
		get_tree().quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--reference="):
			var shader := load(arg.trim_prefix("--reference=")) as Shader
			if not shader or shader.get_shader_uniform_list().is_empty():
				push_error("Shader de referencia inválido")
				get_tree().quit(1)
				return
			var reference := source.duplicate() as ShaderMaterial
			reference.shader = shader
			variants["base"] = reference
		elif arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
		elif arg == "--msaa=2":
			view.msaa_3d = Viewport.MSAA_2X
		elif arg == "--msaa=4":
			view.msaa_3d = Viewport.MSAA_4X
	if not output.is_empty() and DirAccess.make_dir_recursive_absolute(output) != OK:
		push_error("No se pudo crear " + output)
		get_tree().quit(1)
		return
	variants["live"] = source.duplicate()
	_setup()
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for mat: ShaderMaterial in variants.values():
		_configure(mat)
	# Dejar que terminen las texturas procedurales y las primeras compilaciones.
	for mat: ShaderMaterial in variants.values():
		_place(&"sea", mat)
		for i in 12:
			await get_tree().process_frame
			RenderingServer.force_draw(false)
	for scene: StringName in VIEWS:
		var times := {}
		for key in variants:
			times[key] = PackedFloat64Array()
		for run in PASSES:
			var keys := variants.keys()
			if run % 2:
				keys.reverse()
			for key in keys:
				_place(scene, variants[key])
				await get_tree().process_frame
				for i in FRAMES + 10:
					RenderingServer.force_draw(false)
					if i >= 10:
						times[key].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
				if run == PASSES - 1 and not output.is_empty():
					var path := output.path_join("%s_%s.png" % [scene, key])
					if view.get_texture().get_image().save_png(path) != OK:
						push_error("No se pudo guardar " + path)
						get_tree().quit(1)
						return
		for key in times:
			var samples: PackedFloat64Array = times[key]
			samples.sort()
			var median := samples[samples.size() / 2]
			print("GPU %s %s %.4f ms (p90 %.4f)" % [scene, key, median, samples[samples.size() * 9 / 10]])
			if median <= 0.0:
				push_error("La medición de GPU requiere un dispositivo gráfico")
				get_tree().quit(1)
				return
	get_tree().quit()


func _setup() -> void:
	view.size = SIZE
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	view.add_child(camera)
	camera.far = 6000.0
	camera.environment = Environment.new()
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color(0.46, 0.52, 0.65)
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color(0.7, 0.83, 0.94)
	var light := DirectionalLight3D.new()
	view.add_child(light)
	light.look_at_from_position(up + forward + right * 0.6, Vector3.ZERO, up)
	for part in [surface, bottom]:
		view.add_child(part)
		part.basis = Basis(right, up, -forward)
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var box := BoxMesh.new()
	box.size = Vector3(4500, 1, 4500)
	bottom.mesh = box
	var sand := StandardMaterial3D.new()
	sand.albedo_color = Color(0.63, 0.53, 0.37)
	bottom.material_override = sand


func _configure(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("shore_waves_enabled", false)
	mat.set_shader_parameter("sea_ice_enabled", false)
	mat.set_shader_parameter("water_radius", R)
	mat.set_shader_parameter("sun_direction", -(up + forward + right * 0.6).normalized())
	mat.set_shader_parameter("water_time", TIME_S)
	mat.set_shader_parameter("waterline_point", Vector3.ZERO)
	mat.set_shader_parameter("waterline_normal", up)
	var waves := OceanChop.waves(Vector3.BACK)
	mat.set_shader_parameter("chop_waves", waves)
	mat.set_shader_parameter("chop_anchor", up * R)
	mat.set_shader_parameter("chop_state", OceanChop.state(waves, up * R, TIME_S, 1.0))

	# La vista de estela activa este tramo con wake_count.
	var bounds := PackedVector4Array()
	var ranges := PackedVector2Array()
	var points := PackedVector4Array()
	var alphas := PackedFloat32Array()
	bounds.resize(GridManager.MAX_WAKES)
	ranges.resize(GridManager.MAX_WAKES)
	points.resize(GridManager.MAX_WAKE_POINTS)
	alphas.resize(GridManager.MAX_WAKE_POINTS)
	bounds[0] = Vector4(0, 0, 0, 18)
	ranges[0] = Vector2(0, 2)
	for i in 2:
		var pos := forward * (-6.0 if i == 0 else 14.0)
		points[i] = Vector4(pos.x, pos.y, pos.z, 1.0 + i)
		alphas[i] = 1.0 - 0.6 * i
	mat.set_shader_parameter("wake_bounds", bounds)
	mat.set_shader_parameter("wake_ranges", ranges)
	mat.set_shader_parameter("wake_points", points)
	mat.set_shader_parameter("wake_alphas", alphas)


func _place(scene: StringName, mat: ShaderMaterial) -> void:
	var river := scene in [&"bank", &"wake", &"river", &"slope", &"rapids", &"mouth"]
	var far := scene in [&"far", &"cliff"]
	var storm := scene == &"storm"
	var height := 650.0 if far else (14.0 if storm else 8.0)
	var level := 1.5 if scene == &"mouth" else (50.0 if river else 0.0)
	var depth := 3.5 if river else (28.0 if storm else 10.0)
	bottom.position = up * (2.0 if scene == &"hidden" else -depth - 0.5)
	bottom.basis = surface.basis
	# La orilla cruza el agua junto a la cámara. Desde el acantilado se ve
	# mar al fondo y una gran parte de la malla queda detrás de la ladera.
	if scene in [&"bank", &"shore", &"cliff"]:
		bottom.rotate(forward, 0.36)
		bottom.position = up * (315.0 if scene == &"cliff" else -1.5)
	camera.look_at_from_position(up * height, forward * height * (1.3 if storm else 0.5), up)
	if scene == &"horizon":
		camera.look_at_from_position(up * 3.0, forward * 20.0, up)
	mat.set_shader_parameter("planet_center", -up * (R + level))
	mat.set_shader_parameter("wave_amplitude", 4.0 if storm else 0.9)
	mat.set_shader_parameter("foam_crest_amount", 2.4 if storm else 0.56)
	mat.set_shader_parameter("wave_base_length", 78.0 if storm else 30.0)
	mat.set_shader_parameter("wake_count", 1 if scene == &"wake" else 0)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (4000.0 if far else 360.0)
	plane.subdivide_width = 32 if river else 192
	plane.subdivide_depth = plane.subdivide_width
	var arrays := plane.get_mesh_arrays()
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	var slope := 0.62 if scene == &"rapids" else (0.09 if scene == &"slope" else 0.0)
	colors.fill(Color(slope, 0, minf(level / RiverWater.MOUTH_HEIGHT, 1.0), 1))
	arrays[Mesh.ARRAY_COLOR] = colors
	var flow := PackedVector2Array()
	flow.resize(colors.size())
	flow.fill(Vector2.RIGHT)
	arrays[Mesh.ARRAY_TEX_UV2] = flow
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	surface.mesh = mesh
	surface.material_override = mat
	surface.set_instance_shader_parameter("river_bank_fade", Vector2(0.68, 0.8) if river else Vector2.ZERO)

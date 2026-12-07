extends Node

## El hueco del pozo (Well.carve y Well.dig) sobre un terreno de vóxeles llano de verdad, con el pozo
## girado y algo inclinado respecto a los ejes de los vóxeles (como en un planeta): la boca queda
## vacía hasta el fondo, la tierra de alrededor de la boca y la de debajo del fondo siguen ahí, cada
## golpe baja el fondo lo que dice y al llegar al agua baja WATER_COLUMN más y el pozo la tiene.
##   godot --headless --path . res://tests/world/test_well.tscn

const OFFSET := Vector3(300.0, 40.0, -200.0)
## Cuánto se mete en la tierra o en el hueco cada muestra (m): con vóxeles de 1 m, las esquinas se
## redondean.
const PROBE := 0.45

var failures := 0
var terrain: VoxelLodTerrain
var tool: VoxelToolLodTerrain


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	var holder_script := GDScript.new()
	holder_script.source_code = "extends Node3D\nvar voxel_terrain: VoxelLodTerrain\n"
	holder_script.reload()
	var planet := Node3D.new()
	planet.set_script(holder_script)
	add_child(planet)
	terrain = VoxelLodTerrain.new()
	var generator := VoxelGeneratorFlat.new()
	generator.height = 0.0
	terrain.generator = generator
	terrain.mesher = VoxelMesherTransvoxel.new()
	terrain.lod_count = 4
	terrain.voxel_bounds = AABB(Vector3(-2048, -64, -2048), Vector3(4096, 128, 4096))
	terrain.view_distance = 128
	terrain.position = OFFSET
	planet.add_child(terrain)
	planet.set("voxel_terrain", terrain)
	terrain.add_child(VoxelViewer.new())
	tool = terrain.get_voxel_tool() as VoxelToolLodTerrain
	var loaded := false
	for i in 300:
		await get_tree().process_frame
		if tool.is_area_editable(AABB(Vector3(-24, -24, -24), Vector3(48, 48, 48))):
			loaded = true
			break
	check(loaded, "el terreno de prueba carga")
	if not loaded:
		_finish()
		return

	# Un pozo de boca 1,5 × 2 m (bloques de 0,5) con el brocal de 1 m, girado 35° e inclinado 8°.
	var basis := Basis(Vector3.UP, deg_to_rad(35.0)) * Basis(Vector3.RIGHT, deg_to_rad(8.0))
	var corner := OFFSET + Vector3(-1.2, 0.0, -1.4)
	var well := Well.create(planet, Transform3D(basis, corner), {"width": 3, "length": 4, "height": 2}, 0.5, "")
	well.water_depth = 2.0
	check(well.capacity() == roundi(1.5 * 2.0 * Well.SIPS_PER_M2), "guarda %d tragos por m² de boca" % roundi(Well.SIPS_PER_M2))

	# Golpes hasta el agua: cada uno baja HIT_VOLUME / área (dentro de HIT_STEP).
	var step := clampf(Well.HIT_VOLUME / 3.0, Well.HIT_STEP.x, Well.HIT_STEP.y)
	var first: Dictionary = well.dig(1.0)
	check(first.status == &"dug" and absf(well.dug - step) < 0.001, "un golpe baja el fondo %.3f m (%.3f)" % [step, well.dug])
	var hits := 1
	var last: Dictionary = first
	while last.status == &"dug" and hits < 40:
		last = well.dig(1.0)
		hits += 1
	check(last.status == &"found", "da con el agua a los %d golpes" % hits)
	check(well.found and absf(well.dug - (well.water_depth + Well.WATER_COLUMN)) < 0.001,
		"al dar con el agua el fondo baja %.1f m más (%.2f)" % [Well.WATER_COLUMN, well.dug])
	check(well.dig(1.0).status == &"water", "con agua no se cava más")
	await get_tree().process_frame

	# Apuntar: mirando hacia la boca desde fuera vale aunque el fondo quede a más del alcance; mirando
	# a otro lado, no; de pie en el hueco, siempre.
	var up := well.global_basis.y.normalized()
	var head := well.global_transform * Vector3(-1.0, 2.5, 1.5)
	var into := (well.mouth_center(-well.dug) - head).normalized()
	check(Well.aimed(get_tree(), head, into, 5.0, head - up * 2.5) == well, "mirando a la boca desde fuera, cava el pozo")
	check(Well.aimed(get_tree(), head, -into, 5.0, head - up * 2.5) == null, "mirando a otro lado, no")
	var inside := well.mouth_center(-well.dug)
	check(Well.aimed(get_tree(), inside + up * 2.5, Vector3(1, 0, 0), 5.0, inside) == well, "dentro del hueco, cava el pozo mire adonde mire")
	check(Well.aimed(get_tree(), head + well.global_basis.x * 20.0, into, 5.0, head) == null, "lejos, no")

	var size := well.inner_size()
	var depth := well.dug
	# Dentro de la boca, de arriba abajo, aire; la tierra de los lados y la del fondo, ahí.
	var air_ok := true
	var solid_ok := true
	for y in [-0.3, -depth * 0.5, -depth + PROBE]:
		for fx in [0.2, 0.5, 0.8]:
			for fz in [0.2, 0.5, 0.8]:
				var p := Vector3(0.5 + size.x * fx, y, 0.5 + size.y * fz)
				if _sdf(well, p) <= 0.0:
					air_ok = false
					push_error("tierra dentro de la boca en %s (sdf %.3f)" % [p, _sdf(well, p)])
		for side: Vector3 in [Vector3(0.5 - PROBE, 0, 0.5 + size.y * 0.5), Vector3(0.5 + size.x + PROBE, 0, 0.5 + size.y * 0.5),
				Vector3(0.5 + size.x * 0.5, 0, 0.5 - PROBE), Vector3(0.5 + size.x * 0.5, 0, 0.5 + size.y + PROBE)]:
			var p := side + Vector3(0, y, 0)
			if y < -PROBE and _sdf(well, p) >= 0.0:
				solid_ok = false
				push_error("aire fuera de la boca en %s (sdf %.3f)" % [p, _sdf(well, p)])
	check(air_ok, "la boca está vacía hasta el fondo")
	check(solid_ok, "la tierra de alrededor de la boca sigue ahí")
	var below := Vector3(0.5 + size.x * 0.5, -depth - PROBE - 0.3, 0.5 + size.y * 0.5)
	check(_sdf(well, below) < 0.0, "bajo el fondo hay tierra (sdf %.3f)" % _sdf(well, below))
	# ground_height busca a ±4 m: con el fondo hondo, se mide desde 2 m por encima de él.
	var bottom := TerrainLeveling.ground_height(TerrainLeveling.voxel_tool(terrain), well.mouth_center(-depth + 2.0),
		well.global_basis.y.normalized())
	var measured := depth - 2.0 - bottom
	check(not is_nan(bottom) and absf(measured - depth) < 0.2, "el fondo está a %.2f m (%.2f)" % [depth, measured])

	# El agua: take saca tragos enteros y nunca más de los que hay.
	well.water = 10.4
	check(well.take(4) == 4 and well.sips() == 6, "take saca tragos enteros")
	check(well.take(50) == 6 and well.sips() == 0, "take no saca más de lo que hay")
	# Sola se llena en PASSIVE_HOURS; con la lluvia más fuerte, además, en RAIN_HOURS; nunca de más.
	var full := float(well.capacity())
	well.water = 0.0
	well._refill(Well.PASSIVE_HOURS * 0.5)
	check(absf(well.water - full * 0.5) < 0.01, "sola, a la mitad en %d horas (%.1f de %d)" % [Well.PASSIVE_HOURS * 0.5, well.water, full])
	well.water = 0.0
	well._refill(Well.RAIN_HOURS * 0.5, 1.0)
	var expected := full * Well.RAIN_HOURS * 0.5 * (1.0 / Well.PASSIVE_HOURS + 1.0 / Well.RAIN_HOURS)
	check(absf(well.water - expected) < 0.01, "con lluvia fuerte, deprisa (%.1f de %d)" % [well.water, full])
	well._refill(Well.PASSIVE_HOURS, 1.0)
	check(well.sips() == well.capacity(), "y no se pasa del lleno")

	# Nadar: en el hueco, la superficie es la de la lámina; fuera del hueco o sin agua, ninguna.
	var center := well.global_transform * Vector3(1.0, -1000.0, 1.0)
	var lamina := well.global_transform * well._local_center(well.surface_height())
	var swim := Well.swim_surface(get_tree(), well.mouth_center(-2.0), center)
	check(absf(swim - center.distance_to(lamina)) < 0.001, "en el hueco se nada en la lámina del pozo")
	check(Well.swim_surface(get_tree(), well.global_transform * Vector3(-3.0, -2.0, 1.0), center) < 0.0,
		"fuera del hueco, no")
	well.water = 0.0
	check(Well.swim_surface(get_tree(), well.mouth_center(-2.0), center) < 0.0, "sin agua, no")
	_finish()


## La SDF del terreno en [local] (marco del pozo), interpolada.
func _sdf(well: Well, local: Vector3) -> float:
	tool.channel = VoxelBuffer.CHANNEL_SDF
	return tool.get_voxel_f_interpolated(terrain.to_local(well.global_transform * local))


func _finish() -> void:
	print("RESULT: %s (%d fallos)" % ["OK" if failures == 0 else "FAIL", failures])
	get_tree().quit(1 if failures > 0 else 0)

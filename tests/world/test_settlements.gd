extends Node

## Los poblados (SettlementSites, SettlementLayout, SettlementField, SettlementManager) sin el planeta:
## los prefabs y su puerta, las puntas sueltas y los sitios junto a unas sendas inventadas, el trazado sobre un llano, una
## ladera, un risco y el mar, la imagen del claro y lo que aparta de los árboles, la caché, y el gestor
## levantando y quitando casas con las grids de verdad: que no se guardan, que al tocarlas pasan a la
## partida y que una partida cargada no las cuenta como tocadas; y su gente (Villager).
##   godot --headless --path . res://tests/world/test_settlements.tscn [-- --only=prefabs,layout]

const VillagerRest := preload("res://scripts/world/villager_rest.gd")
const RADIUS := 30000.0
const GROUND := 120.0
const LAT := 40.0
const LON := 20.0

var failures := 0
var origin: Vector3
var east: Vector3
var north: Vector3
## Pendiente del relieve inventado hacia el este (desnivel / distancia).
var slope := 0.0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	var lat := deg_to_rad(LAT)
	var lon := deg_to_rad(LON)
	origin = Vector3(cos(lat) * cos(lon), sin(lat), -cos(lat) * sin(lon))
	east = Vector3(-sin(lon), 0.0, -cos(lon))
	north = origin.cross(east).normalized()

	# -- --only=prefabs,sites,layout,fields,rampart,walled,nav,clearance,flatten,manager,retirement,villagers,rest,borrowed,crowd corre solo esas secciones.
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",")
	var run := func(section: String) -> bool: return only.is_empty() or section in only
	if run.call("prefabs"):
		_check_prefabs()
	if run.call("sites"):
		_check_sites()
	if run.call("layout"):
		_check_layout()
	if run.call("fields"):
		_check_fields()
	if run.call("rampart"):
		_check_rampart()
	if run.call("walled"):
		await _check_walled()
	if run.call("nav"):
		await _check_nav()
	if run.call("clearance"):
		_check_clearance()
	if run.call("flatten"):
		_check_flatten()
	if run.call("manager"):
		await _check_manager()
	if run.call("retirement"):
		await _check_retirement()
	if run.call("villagers"):
		await _check_villagers()
	if run.call("rest"):
		await _check_rest()
	if run.call("borrowed"):
		await _check_borrowed()
	if run.call("crowd"):
		_check_crowd()
	print("SETTLEMENT TESTS: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_prefabs() -> void:
	var rack := SettlementDecor.prop({"kind": &"fish_rack", "pose": Transform3D.IDENTITY}, Transform3D.IDENTITY)
	var hanging := 0
	for part in rack.find_children("*", "MeshInstance3D", false, false):
		if part.mesh == SimpleFishMesh.mesh(SimpleFishMesh.Kind.SARDINE):
			hanging += 1
	check(hanging == 7, "el secadero ya tiene pescado en los siete ganchos antes de entrar al árbol")
	rack.free()
	for kind in [&"barrel", &"sack", &"hide_rack", &"sign", &"fish_rack", &"anvil", &"cross"]:
		var mesh := SettlementDecor.prop_mesh(kind)
		check(mesh != null and mesh.get_surface_count() > 0 and mesh == SettlementDecor.prop_mesh(kind),
			"el poblado reutiliza la malla de %s" % kind)
	var templates := SettlementField.load_templates()
	check(templates.size() >= 3, "hay plantillas (%d)" % templates.size())
	var seen := {}
	for t in templates:
		var prefabs: Array = t.all_prefabs()
		for p: SettlementPrefab in prefabs:
			if p == null or seen.has(p.id):
				continue
			seen[p.id] = true
			var m := p.measure()
			var blocks := GridBlueprint.blocks_dict((p.load_data().grids as Array)[0])
			var floor_y: int = m.floor_y
			var door := Vector3i(p.door_cell.x, floor_y, p.door_cell.y)
			var gap := not blocks.has(door + Vector3i.UP) and not blocks.has(door + Vector3i.UP * 2)
			var outside := door + Vector3i(p.door.x, 0, p.door.z)
			check(not (m.floor as Array).is_empty() and blocks.has(door) and gap and not blocks.has(outside),
				"%s: suelo, hueco de puerta de dos celdas sobre él y nada delante" % p.id)
			# Lo que tenía mal la primera tanda: el alero a la altura de la cabeza delante de la puerta.
			check(not blocks.has(outside + Vector3i.UP) and not blocks.has(outside + Vector3i.UP * 2),
				"%s: delante de la puerta no hay tejado hasta los 2 m" % p.id)
			var reach := _walkable_from(blocks, door, floor_y)
			check(reach >= (m.floor as Array).size() * 0.3,
				"%s: desde la puerta se entra andando (%d de %d celdas de suelo)" % [p.id, reach, (m.floor as Array).size()])
			var windows := 0
			var outward := true
			for c: Vector3i in blocks:
				var info: Dictionary = blocks[c]
				if info.material_id != "glass":
					continue
				windows += 1
				# El panel va en la cara -Z de su celda: girado, tiene que dar a fuera (sin suelo).
				if blocks.has(Vector3i(c.x, floor_y, c.z)):
					var face: Vector3 = (info.rotation_basis as Basis) * Vector3(0, 0, -1)
					var beyond := Vector3i(c.x + roundi(face.x), floor_y, c.z + roundi(face.z))
					if blocks.has(beyond):
						outward = false
			# Los puestos y la herrería son abiertos por delante: ni ventanas ni hoja de puerta. Las casas de
			# HouseDesign tienen ventanucos sin cristal.
			var open_front := p.kind in [&"stall", &"smithy"]
			if not p.design.is_empty():
				windows = HouseDesign.windows(p.design).size()
			check((windows >= 2 or open_front) and outward, "%s: %d ventanas, todas por fuera" % [p.id, windows])
			# La hoja de la puerta (wooden_door) cierra el hueco de la puerta, de pie y hasta el suelo.
			var closes := false
			for prop: Dictionary in (p.load_data().grids as Array)[0].get("props", []):
				if StringName(prop.item_id) != DoorDesign.DOOR:
					continue
				var size := DoorDesign.cells(DoorDesign.normalize(prop.state, DoorDesign.DOOR))
				var slots := WoodenDoor.slot_cells(GridBase._array_to_transform(prop.local_transform), size, m.cell)
				closes = closes or (slots.has(door + Vector3i.UP) and slots.has(door + Vector3i.UP * 2))
			check(closes or open_front, "%s: una puerta cierra el hueco de la entrada" % p.id)
	check(SettlementField.signature(templates) == SettlementField.signature(templates),
		"la firma de las plantillas es estable")


## Cuántas celdas de suelo se alcanzan andando desde [door]: con suelo debajo y dos celdas libres encima.
func _walkable_from(blocks: Dictionary, door: Vector3i, floor_y: int) -> int:
	var seen := {door: true}
	var open: Array[Vector3i] = [door]
	while not open.is_empty():
		var c: Vector3i = open.pop_back()
		for step in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var n: Vector3i = c + step
			if seen.has(n) or not blocks.has(n) or n.y != floor_y:
				continue
			if blocks.has(n + Vector3i.UP) or blocks.has(n + Vector3i.UP * 2):
				continue
			seen[n] = true
			open.append(n)
	return seen.size()


## Una senda que sigue (de oeste a este), otra que acaba en ella y un ramal que acaba suelto.
func _check_sites() -> void:
	var main := _line(Vector2(-900, 0), Vector2(1800, 0))
	var branch := _line(Vector2(100, 600), Vector2(0, -600))
	var spur := _line(Vector2(-400, -100), Vector2(0, -500))
	var ends := SettlementSites.dead_ends([main, branch, spur], RADIUS)
	var tips: Array = []
	for e: Dictionary in ends:
		tips.append(_local(e.dir))
	# Puntas sueltas: las dos de la que sigue, la de arriba de la que llega y la de abajo del ramal (la
	# de arriba del ramal está a 100 m de la que sigue: también es suelta).
	var bottom := false
	var into_ok := false
	for i in ends.size():
		if (tips[i] as Vector2).distance_to(Vector2(-400, -600)) < 1.0:
			bottom = true
			var into: Vector3 = ends[i].into
			into_ok = into.dot(-north) > 0.99
	check(bottom and into_ok, "la punta suelta del ramal, con la senda siguiendo hacia el sur")
	var at_main := false
	for t: Vector2 in tips:
		if t.distance_to(Vector2(100, 0)) < 1.0:
			at_main = true
	check(not at_main and ends.size() == 5, "la punta que acaba en otra senda no cuenta (%d puntas)" % ends.size())

	# A un lado de la senda, uno cada 400 m: en la que sigue a -696, -300 y 504 (el de 100 cae en el
	# cruce), uno en la que llega y otro en el ramal.
	var road := SettlementSites.roadside([main, branch, spur], RADIUS, 400.0, 14.0)
	var axes := [[Vector2(-900, 0), Vector2(900, 0)], [Vector2(100, 600), Vector2(100, 0)],
		[Vector2(-400, -100), Vector2(-400, -600)]]
	var beside := true
	var sides := {}
	for r: Dictionary in road:
		var q := _local(r.dir)
		var foot := Vector2.INF
		for axis: Array in axes:
			var f := Geometry2D.get_closest_point_to_segment(q, axis[0], axis[1])
			if q.distance_to(f) < q.distance_to(foot):
				foot = f
		var out := (q - foot).normalized()
		var into := Vector2((r.into as Vector3).dot(east), (r.into as Vector3).dot(north))
		var alt := _local(r.alt.dir)
		beside = beside and absf(q.distance_to(foot) - 14.0) < 0.5 and into.dot(out) > 0.99 \
			and alt.distance_to(foot * 2.0 - q) < 0.5 and foot.distance_to(Vector2(100, 0)) > 150.0
		sides[signf(out.x + out.y)] = true
	check(road.size() == 5 and beside and sides.size() == 2,
		"junto a la senda: %d sitios a 14 m del eje, mirando hacia fuera, a los dos lados y lejos del cruce" % road.size())

	var chances := PackedFloat32Array()
	chances.resize(40)
	chances.fill(0.33)
	var a := SettlementSites.roll(chances, 7)
	var b := SettlementSites.roll(chances, 7)
	var none_first := chances.duplicate()
	for i in 10:
		none_first[i] = 0.0
	var later := PackedInt32Array()
	for i in a:
		if i >= 10:
			later.append(i)
	check(a == b and a.size() > 2 and a.size() < 30 and SettlementSites.roll(none_first, 7) == later,
		"el sorteo es siempre el mismo, de unos pocos, y la suerte de un sitio no depende de los de antes (%d de 40)" % a.size())
	var dirs: Array = []
	for i in 40:
		dirs.append(_dir(Vector2(i * 300.0, 0)))
	var kept := SettlementSites.space(dirs, RADIUS, 1000.0)
	var spaced := kept.size() > 0 and kept[0] == 0
	for i in 40:
		# Queda si no hay otro de los que quedan antes que él a menos de la separación.
		var blocked := false
		for j in kept:
			if j < i and (i - j) * 300.0 < 1000.0:
				blocked = true
		spaced = spaced and ((i in kept) != blocked)
	check(spaced and kept.size() == 10, "los primeros mandan y quedan separados (%d de 40)" % kept.size())


func _check_layout() -> void:
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS + 50.0, "max_slope": 0.25, "max_step": 3.0}
	var site := {"dir": _dir(Vector2.ZERO), "into": north}
	var measures := _measures()
	var road := func(dir: Vector3) -> float:
		var p := _local(dir)
		return absf(p.x) if p.y < 0.0 else p.length()
	for s in [0.0, 0.12]:
		slope = s
		var center := SettlementLayout.find_center(site, _ground, cfg)
		check(not center.is_empty() and _local(center.dir).y > 0.0,
			"con pendiente %.2f hay plaza, más allá de la punta" % s)
		for t in SettlementField.load_templates():
			var rng := RandomNumberGenerator.new()
			rng.seed = 11
			var plan := SettlementLayout.plan(t, center, north, measures, _ground, road, cfg, rng)
			check(not plan.is_empty() and (plan.buildings as Array).size() >= mini(t.count_min + 1, 4),
				"%s con pendiente %.2f: %d construcciones" % [t.id, s, (plan.get("buildings", []) as Array).size()])
			if plan.is_empty():
				continue
			_check_plan(plan, t, measures, s)
			if t.layout == &"streets":
				_check_trail_street(plan, t, s)
	slope = 0.6
	check(SettlementLayout.find_center(site, _ground, cfg).is_empty(), "en un risco no hay plaza")
	slope = 0.0
	var wet := cfg.duplicate()
	wet.sea_radius = RADIUS + GROUND + 10.0
	check(SettlementLayout.find_center(site, _ground, wet).is_empty(), "bajo el mar no hay plaza")


## Los campos de labor (SettlementCropland) de cada plantilla, en llano y en ladera: los que pide, fuera
## del poblado y de la senda, sin pisarse, con el suelo de su rejilla y sin subir de más; sus celdas y su
## estación.
func _check_fields() -> void:
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0,
		"max_grade": 0.25}
	var road := func(dir: Vector3) -> float:
		var p := _local(dir)
		return absf(p.x) if p.y < 0.0 else p.length()
	var measures := _measures()
	for s in [0.0, 0.1]:
		slope = s
		var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
		for t in SettlementField.load_templates():
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			var plan := SettlementLayout.plan(t, center, north, measures, _ground, road, cfg, rng)
			if plan.is_empty():
				continue
			var fields: Array = plan.get("fields", [])
			var inner := SettlementCropland._inner(plan, plan.center, (plan.center as Vector3).cross(plan.into).normalized(),
				plan.into, RADIUS)
			var outside := true
			var off_road := true
			var apart := true
			var on_ground := 0.0
			var rise := 0.0
			var cells_ok := true
			var areas: Array = []
			for block: Dictionary in fields:
				var xf := Transform3D(block.basis, block.origin)
				var size: Vector2i = block.size
				var heights: PackedFloat32Array = block.heights
				rise = maxf(rise, Array(heights).max() - Array(heights).min())
				var cells := SettlementCropland.cells_of(block)
				cells_ok = cells_ok and cells.size() == SettlementCropland.cell_count(block) and size.x <= CropField.SPAN \
					and size.y <= CropField.SPAN
				var poly := PackedVector2Array()
				for k: Vector2 in [Vector2.ZERO, Vector2(size.x, 0), Vector2(size), Vector2(0, size.y)]:
					poly.append(_plane_of(plan, xf * Vector3(k.x, 0.0, k.y)))
				for key: Vector2i in cells:
					if (key.x + key.y) % 3 != 0:
						continue
					var cell: Dictionary = cells[key]
					var at := xf * Vector3(key.x + 0.5, float(cell.y), key.y + 0.5)
					var q := _plane_of(plan, at)
					outside = outside and q.length() > inner + SettlementCropland.GAP - 1.0
					off_road = off_road and road.call(at.normalized()) >= SettlementCropland.TRAIL_GAP - 0.5
					on_ground = maxf(on_ground, absf(at.length() - _ground(at.normalized())))
					for other: PackedVector2Array in areas:
						apart = apart and not Geometry2D.is_point_in_polygon(q, other)
				areas.append(poly)
			var tag := "%s con pendiente %.2f" % [t.id, s]
			check(fields.size() >= t.fields.x and fields.size() <= t.fields.y,
				"%s: %d campos (pide %d-%d)" % [tag, fields.size(), t.fields.x, t.fields.y])
			check(outside and off_road and apart and cells_ok,
				"%s: los campos fuera del poblado (más allá de %.0f m) y de la senda, sin pisarse" % [tag, inner])
			check(on_ground < 0.25 and rise <= SettlementCropland.MAX_RISE,
				"%s: las celdas en el suelo (a %.2f m como mucho), %.1f m de desnivel" % [tag, on_ground, rise])
			if not fields.is_empty():
				check(float(plan.reach) > inner, "%s: el claro llega a los campos (%.0f m)" % [tag, float(plan.reach)])
	slope = 0.0
	# La estación: sin calendario, lo del sorteo; con él, se siembra en primavera, grana en verano y se siega.
	var local := origin * RADIUS
	var was := [Seasons.enabled, Seasons.year_phase]
	check(is_equal_approx(SettlementCropland.stage(Crops.BARLEY, 0.0, local, 0.6), 0.6), "sin estaciones, lo del sorteo")
	Seasons.enabled = true
	Seasons.year_phase = 0.15
	var spring := SettlementCropland.stage(Crops.BARLEY, 0.0, local, 0.6)
	Seasons.year_phase = 0.35
	var summer := SettlementCropland.stage(Crops.BARLEY, 0.0, local, 0.6)
	var turnip := SettlementCropland.stage(Crops.TURNIP, 0.0, local, 0.6)
	Seasons.year_phase = 0.8
	var winter := SettlementCropland.stage(Crops.BARLEY, 0.0, local, 0.6)
	Seasons.enabled = was[0]
	Seasons.year_phase = was[1]
	check(spring > 0.2 and spring < 0.8 and summer == 1.0 and turnip > 0.5 and turnip < 1.0 and winter < 0.0,
		"la cebada crece en primavera (%.2f), está granada en verano (%.2f) y segada en invierno; los nabos, aún creciendo (%.2f)"
		% [spring, summer, turnip])


## La muralla de piedra (SettlementRampart) de una villa con wall = &"stone", en llano y en ladera, con
## dos sendas: un recinto cerrado de lados que no pasan de WallDesign.MAX_SIDE, con portones en las
## calles (cada calle pasa por uno), ninguna construcción encima del muro, el zócalo en su sitio y los
## blueprints de los lienzos iguales al rehacerlos de lo guardado.
func _check_rampart() -> void:
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS + 50.0, "max_slope": 0.25, "max_step": 3.0,
		"max_grade": 0.25}
	var measures := _measures()
	var road := func(dir: Vector3) -> float:
		var p := _local(dir)
		return minf(absf(p.x) if p.y < 0.0 else p.length(), absf(p.y - 30.0))
	var villa: SettlementTemplate = SettlementField.template(&"villa").duplicate()
	villa.wall = &"stone"
	for s in [0.0, 0.1]:
		slope = s
		var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var plan := SettlementLayout.plan(villa, center, north, measures, _ground, road, cfg, rng)
		check(not plan.is_empty() and StringName(plan.wall.kind) == &"stone",
			"villa amurallada con pendiente %.2f: sale, con muralla de piedra" % s)
		if plan.is_empty():
			continue
		var wall: Dictionary = plan.wall
		var plane: PackedVector2Array = wall.plane
		var longest := 0.0
		for i in plane.size():
			longest = maxf(longest, plane[i].distance_to(plane[(i + 1) % plane.size()]))
		check(plane.size() >= 3 and longest <= WallDesign.MAX_SIDE + 0.5,
			"pendiente %.2f: %d esquinas, el lado más largo %.0f m" % [s, plane.size(), longest])
		# Cada calle que sale de la plaza cruza la muralla por un portón.
		var to_plane := func(p: Vector3) -> Vector2: return _plane_of(plan, p)
		var gates: Array[Vector2] = []
		for gp: Vector3 in wall.gate_points:
			gates.append(to_plane.call(gp))
		var crossings := 0
		var through := 0
		for street: Dictionary in plan.streets:
			var pts: PackedVector3Array = street.points
			var line := PackedVector2Array()
			for p in pts:
				line.append(to_plane.call(p))
			# Solo las radiales, las que salen de la plaza (las cuerdas de la ronda no llegan a la muralla).
			if line[0].length() > villa.plaza_radius + 1.0:
				continue
			var hit := SettlementRampart._exit(plane, line)
			if hit.is_empty():
				continue
			var a := plane[int(hit.side)]
			var b := plane[(int(hit.side) + 1) % plane.size()]
			var at := a + (b - a).normalized() * float(hit.at)
			crossings += 1
			for g in gates:
				if g.distance_to(at) < float(WallDesign.normalize(wall.design).gate_width) * 0.5 + 0.5:
					through += 1
					break
		check(crossings >= 2 and through == crossings,
			"pendiente %.2f: %d de %d calles salen por un portón" % [s, through, crossings])
		# Nada del poblado a menos de medio grueso del eje del muro.
		var half_t := int(WallDesign.normalize(wall.design).thickness) * 0.5
		var clear := true
		for b: Dictionary in plan.buildings:
			if b.has("part"):
				continue
			var prefab := SettlementField.prefab(StringName(b.prefab))
			var m: Dictionary = measures[prefab.id]
			var frame := Transform3D(b.basis, b.origin)
			for corner: Vector3 in [Vector3(m.body_min.x, 0, m.body_min.z), Vector3(m.body_max.x, 0, m.body_min.z),
					Vector3(m.body_max.x, 0, m.body_max.z), Vector3(m.body_min.x, 0, m.body_max.z)]:
				var q: Vector2 = to_plane.call(frame * corner)
				for i in plane.size():
					var e := Geometry2D.get_closest_point_to_segment(q, plane[i], plane[(i + 1) % plane.size()])
					if e.distance_to(q) < half_t:
						clear = false
		check(clear, "pendiente %.2f: ninguna construcción pisa el muro" % s)
		var kinds := {}
		var empty := false
		for b: Dictionary in plan.buildings:
			if not b.has("part"):
				continue
			var part: Dictionary = b.part
			kinds[part.kind] = int(kinds.get(part.kind, 0)) + 1
			var data := SettlementRampart.prefab(b).load_data()
			empty = empty or int(data.get("block_count", 0)) == 0
		check(not empty and int(kinds.get(&"tower", 0)) == plane.size() + 0
			and int(kinds.get(&"gate", 0)) == (wall.gates as Dictionary).size() and int(kinds.get(&"run", 0)) > 0,
			"pendiente %.2f: obras %s, todas con bloques" % [s, kinds])
		check(float(wall.stats.buried) <= SettlementRampart.MAX_BURY,
			"pendiente %.2f: el terreno no tapa el paso más de %.1f m (%.2f)" % [s, SettlementRampart.MAX_BURY,
			float(wall.stats.buried)])
	slope = 0.0
	# Lo guardado de un lienzo rehace el mismo blueprint.
	var d := WallDesign.normalize(SettlementRampart.DESIGN)
	var cols := {}
	for x in 6:
		var rows := PackedByteArray([1, 1, 1 if x > 0 else 0])
		cols[x] = {"b": x / 2, "rows": rows, "merlon": x % 2 == 0, "door": x == 3}
	var original := WallDesign.run_blueprint(d, [cols[0], cols[1], cols[2], cols[3], cols[4], cols[5]])
	var again := WallDesign.run_blueprint_from(d, WallDesign.pack_columns(cols))
	check(JSON.stringify(original) == JSON.stringify(again), "un lienzo guardado en poco sitio rehace su blueprint")


## Una villa amurallada levantada por el gestor: las obras de la muralla salen como las casas (grids del
## poblado, sin guardar), cada casa de HouseDesign y cada torre lleva su nodo House de poblado (sin
## guardar; la iglesia, con su campana), la malla de lejos lleva la muralla, y al irse se quita todo.
func _check_walled() -> void:
	slope = 0.0
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0,
		"max_grade": 0.25}
	var road := func(dir: Vector3) -> float:
		var p := _local(dir)
		return absf(p.x) if p.y < 0.0 else p.length()
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var plan := SettlementLayout.plan(SettlementField.template(&"villa"), center, north, _measures(), _ground,
		road, cfg, rng)
	check(not plan.is_empty(), "la villa amurallada cabe en el llano")
	if plan.is_empty():
		return
	var buildings: Array = plan.buildings
	var count := buildings.size()
	var parts := 0
	var houses := 0
	for b: Dictionary in buildings:
		if b.has("part"):
			parts += 1
			if StringName(b.part.kind) == &"tower":
				houses += 1
		elif not SettlementField.prefab(StringName(b.prefab)).design.is_empty():
			houses += 1
	var planet := Node3D.new()
	add_child(planet)
	var terrain := Node3D.new()
	planet.add_child(terrain)
	var player := Node3D.new()
	add_child(player)
	var manager := SettlementManager.new()
	manager.entity_id = "test_walled"
	add_child(manager)
	manager.setup(planet, terrain, player, {"radius": RADIUS, "villages": [plan]}, {"load_distance": 300.0,
		"unload_distance": 500.0, "villager_distance": 0.0})
	var center_world: Vector3 = (plan.center as Vector3) * (RADIUS + GROUND)
	var before := GridManager.get_all_grids().size()
	player.global_position = center_world + origin * 2.0
	manager._update()
	var start := Time.get_ticks_msec()
	var worst := 0
	var last := Time.get_ticks_usec()
	var frames := 0
	var spikes: Array = []
	for i in 6000:
		var doing := str(manager._pending.get("key", "-"))
		var kind := ""
		if doing != "-":
			var info: Dictionary = buildings[int(doing.get_slice(":", 1))]
			kind = str(info.part.kind) if info.has("part") else str(info.prefab)
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		spikes.append([now - last, i, kind])
		last = now
		frames += 1
		if manager._queue.is_empty() and manager._pending.is_empty():
			break
	spikes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for k in mini(3, spikes.size()):
		print("    %.1f ms en el fotograma %d (%s)" % [spikes[k][0] / 1000.0, spikes[k][1], spikes[k][2]])
	# Unos segundos más: los nodos House rehacen sus remates en su primera mirada (CHECK).
	for i in 90:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
	print("  villa amurallada: %d fotogramas, el peor de %.1f ms (sin ventana)" % [frames, worst / 1000.0])
	var built := manager.get_built()
	var walls := 0
	for b in count:
		if (buildings[b] as Dictionary).has("part") and built.has("0:%d" % b):
			walls += 1
	check(built.size() == count and walls == parts and manager.village_ready(0),
		"se levantan las %d construcciones con las %d obras de la muralla (%d ms)" % [count, parts,
		Time.get_ticks_msec() - start])
	var saved: Dictionary = GridManager.get_save_data().grids
	var leaked := false
	for key: String in built:
		for grid: GridBase in built[key]:
			leaked = leaked or saved.has(grid.grid_id)
	var nodes: Array = []
	for node in get_tree().get_nodes_in_group(House.GROUP):
		if (node as House).village:
			nodes.append(node)
	var decor_worst := 0.0
	var decor_name := ""
	for house: House in nodes:
		var grid := GridManager.get_grid(house.grid_id)
		var t0 := Time.get_ticks_usec()
		house._rebuild_decor(grid)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if ms > decor_worst:
			decor_worst = ms
			decor_name = str(house.design.shape)
	print("  remates de House: el más caro %.1f ms (%s)" % [decor_worst, decor_name])
	var unsaved := true
	var bell := false
	for house: House in nodes:
		unsaved = unsaved and not house.is_in_group(GameManager.SAVEABLE_GROUP)
		house._process(House.CHECK + 0.1)
		bell = bell or house.bell() != null
	check(not leaked and nodes.size() == houses and unsaved and bell,
		"%d casas y torres con su House de poblado (de %d), sin guardar ni ellas ni sus grids; la iglesia con su campana"
		% [nodes.size(), houses])
	var crops: Array = get_tree().get_nodes_in_group(CropField.DECOR_GROUP)
	var filled := true
	var sown := 0
	var wanted := 0
	for node: CropField in crops:
		filled = filled and node.cells.size() == SettlementCropland.cell_count(node.decor_block)
		for key: Vector2i in node.cells:
			wanted += 1 if Crops.has(node.cells[key].plan) else 0
			sown += 1 if node.cells[key].crop != &"" else 0
	var lone := true
	for node in get_tree().get_nodes_in_group(CropField.GROUP):
		lone = lone and not (node as CropField).decor
	var unsaved_fields := true
	for node: CropField in crops:
		unsaved_fields = unsaved_fields and not node.is_in_group(GameManager.SAVEABLE_GROUP)
	check(crops.size() == (plan.get("fields", []) as Array).size() and crops.size() > 0 and filled and lone
		and unsaved_fields and sown == wanted and sown > 0,
		"los %d campos de labor con todas sus celdas (%d sembradas), fuera de los del jugador y sin guardar"
		% [crops.size(), sown])
	var t_fill := Time.get_ticks_usec()
	SettlementCropland.cells_of((crops[0] as CropField).decor_block, 0, CropField.DECOR_FILL)
	print("  celdas de un campo: %.1f ms cada tanda de %d" % [(Time.get_ticks_usec() - t_fill) / 1000.0, CropField.DECOR_FILL])
	var first := crops[0] as CropField
	var t_draw := Time.get_ticks_usec()
	var items := first._snapshot()
	var t_copy := Time.get_ticks_usec()
	var buffers := CropField._plant_buffers(items)
	var t_buffers := Time.get_ticks_usec()
	first._apply(buffers)
	print("  matas de un campo (%d celdas): %.1f ms de copiar las celdas y %.1f de ponerlas; %.1f ms en un hilo"
		% [first.cells.size(), (t_copy - t_draw) / 1000.0, (Time.get_ticks_usec() - t_buffers) / 1000.0,
		(t_buffers - t_copy) / 1000.0])
	var only_walls := {}
	for b in count:
		if not (buildings[b] as Dictionary).has("part"):
			only_walls[b] = true
	var arrays := SettlementFar.village_arrays(plan, manager._far._data, only_walls)
	check(not arrays.is_empty() and (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 0,
		"de lejos sale la muralla (%d triángulos)" % ((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		if not arrays.is_empty() else 0))
	player.global_position = center_world + east * 2000.0
	manager._update()
	for i in 3000:
		await get_tree().process_frame
		if manager._retiring.is_empty() and manager.get_built().is_empty():
			break
	await get_tree().process_frame
	var left := 0
	for node in get_tree().get_nodes_in_group(House.GROUP):
		if (node as House).village and not node.is_queued_for_deletion():
			left += 1
	var crops_left := 0
	for node in get_tree().get_nodes_in_group(CropField.DECOR_GROUP):
		crops_left += 0 if node.is_queued_for_deletion() else 1
	check(manager.get_built().is_empty() and GridManager.get_all_grids().size() == before and left == 0
		and crops_left == 0, "al irse se quitan las casas, la muralla, sus House y los campos")
	manager.queue_free()
	player.queue_free()
	planet.queue_free()
	await get_tree().process_frame


## [p] (marco del terreno) en el plano del poblado [plan], como en SettlementLayout: x hacia la derecha
## de la llegada (centro × into) e y hacia into, en m desde el centro.
func _plane_of(plan: Dictionary, p: Vector3) -> Vector2:
	var c: Vector3 = plan.center
	var into: Vector3 = plan.into
	var right := c.cross(into).normalized()
	var q := p.normalized() / p.normalized().dot(c) * RADIUS
	return Vector2(q.dot(right), q.dot(into))


## El aplanado (SettlementFlatten.fit e images) en un poblado falso sobre suelo inclinado: el plano sigue
## la pendiente (con tope), pesa entero dentro y nada lejos, no toca el mar y deja libre un barranco.
func _check_flatten() -> void:
	var plan := {"center": origin, "into": north, "ground": RADIUS + GROUND, "extent": 50.0}
	var sea := RADIUS + GROUND - 400.0
	for s in [0.08, 0.4]:
		slope = s
		var flat := SettlementFlatten.fit(plan, _ground, {}, RADIUS, sea)
		var plane: Vector3 = flat.get("plane", Vector3.ZERO)
		var want := minf(s, SettlementFlatten.MAX_TILT)
		# _ground sube hacia el este: right del poblado (into = norte) es el este.
		check(not flat.is_empty() and absf(absf(plane.y) - want) < 0.005 and absf(plane.z) < 0.005,
			"con pendiente %.2f el plano la sigue con tope (%.3f, %.3f)" % [s, plane.y, plane.z])
		var texels: PackedInt32Array = flat.texels
		var weights: PackedFloat32Array = flat.w
		var center_w := 0.0
		var far_w := 0.0
		for k in weights.size():
			var p := _texel_dir(texels[2 * k], texels[2 * k + 1])
			var d := _local(p).distance_to(Vector2.ZERO)
			if d < 50.0:
				center_w = maxf(center_w, weights[k])
			elif d > 50.0 + SettlementFlatten.PLATEAU + SettlementFlatten.FALL + 5.0:
				far_w = maxf(far_w, weights[k])
		var full := center_w > SettlementFlatten.STRENGTH - 0.01 if s < SettlementFlatten.MAX_TILT else true
		check(full and far_w < 0.01, "con pendiente %.2f pesa STRENGTH dentro (%.2f) y nada lejos (%.2f)" % [s, center_w, far_w])
	slope = 0.0
	# Un barranco de 30 m al este, a 60 m: ahí no se rellena.
	var gully := func(dir: Vector3) -> float:
		var q := _local(dir)
		return RADIUS + GROUND - (30.0 if q.x > 60.0 and q.x < 90.0 else 0.0)
	var flat := SettlementFlatten.fit(plan, gully, {}, RADIUS, sea)
	var in_gully := 0.0
	var texels: PackedInt32Array = flat.texels
	for k in (flat.w as PackedFloat32Array).size():
		var q := _local(_texel_dir(texels[2 * k], texels[2 * k + 1]))
		if q.x > 65.0 and q.x < 85.0 and absf(q.y) < 40.0:
			in_gully = maxf(in_gully, flat.w[k])
	check(in_gully == 0.0, "no rellena un barranco de 30 m junto al poblado (peso %.2f)" % in_gully)
	var imgs := SettlementFlatten.images({"flats": [flat]})
	check(not imgs.is_empty() and (imgs.t as Image).get_format() == Image.FORMAT_RF,
		"las imágenes del grafo salen de los téxeles")


## La dirección del téxel [x], [y] de las imágenes del aplanado (convención del nodo).
func _texel_dir(x: int, y: int) -> Vector3:
	var size := SettlementFlatten.SIZE
	var yy := RiverField.inv_node_v(float(y) / size.y)
	var st := sqrt(maxf(1.0 - yy * yy, 0.0))
	var lon := (float(x) / size.x - 0.5) * TAU
	return Vector3(st * cos(lon), yy, -st * sin(lon))


## Que en la villa [plan] la senda que llega (la de _check_sites: x = 0 hacia el sur) vaya por el eje de
## una calle desde la cerca hasta fuera, alineada con la de fuera.
func _check_trail_street(plan: Dictionary, t: SettlementTemplate, s: float) -> void:
	var c := _local(plan.center)
	var lines: Array = []
	for street: Dictionary in plan.get("streets", []):
		var line := PackedVector2Array()
		for q: Vector3 in street.points:
			line.append(_local(q.normalized()))
		lines.append(line)
	var worst := 0.0
	var outer := t.street_length + SettlementLayout.WALL_GAP + 2.0
	for k in 7:
		# Puntos de la senda entre la ronda y la punta de la calle.
		var r := lerpf(t.street_length * SettlementLayout.RING_AT + 6.0, outer, k / 6.0)
		var y := c.y - sqrt(maxf(0.0, r * r - c.x * c.x))
		var p := Vector2(0.0, y)
		var best := INF
		for line: PackedVector2Array in lines:
			for i in line.size() - 1:
				best = minf(best, Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_to(p))
		worst = maxf(worst, best)
	check(worst < 1.0, "%s (%.2f): la calle de la llegada va encima de la senda (se aparta %.2f m)" % [t.id, s, worst])


## Que [plan] no solape, mire a la plaza, deje libre la llegada y apoye en el suelo.
func _check_plan(plan: Dictionary, t: SettlementTemplate, measures: Dictionary, s: float) -> void:
	var buildings: Array = plan.buildings
	var centers: Array = []
	var facing := true
	var grounded := true
	var footed := true
	var free_entry := true
	var c := _local(plan.center)
	# Las obras de la muralla de piedra se miran aparte (_check_rampart).
	buildings = buildings.filter(func(b: Dictionary) -> bool: return not b.has("part"))
	for b: Dictionary in buildings:
		var m: Dictionary = measures[b.prefab]
		var basis: Basis = b.basis
		var o: Vector3 = b.origin
		var cell: float = m.cell
		# El centro del cuerpo, sin el huerto ni el cercado.
		var mid := o + basis * Vector3((m.body_min.x + m.body_max.x) * 0.5, 0.0, (m.body_min.z + m.body_max.z) * 0.5)
		centers.append(_local(mid.normalized()))
		var to_center: Vector2 = (c - _local(mid.normalized())).normalized()
		# Hacia dónde da la cara de la puerta (la de la casa en L no está en el centro del cuerpo).
		var face := basis * Vector3(SettlementField.prefab(StringName(b.prefab)).door)
		var face_plane := _local((mid + face).normalized()) - _local(mid.normalized())
		facing = facing and face_plane.normalized().dot(to_center) > 0.7
		if (_local(mid.normalized()) - c).normalized().dot(Vector2(0, -1)) > cos(deg_to_rad(30.0)):
			free_entry = false
		# La cara de arriba del suelo, sobre el terreno y a menos de un escalón de lo más alto.
		var top := -INF
		var floor_m := (int(m.floor_y) + 1) * cell
		for f: Vector2i in m.floor:
			var p := o + basis * Vector3((f.x + 0.5) * cell, floor_m, (f.y + 0.5) * cell)
			var above: float = p.length() - _ground.call(p.normalized())
			top = maxf(top, -above)
			if above < 0.0:
				grounded = false
		if -top > 0.55:
			grounded = false
		# El pie de cada columna de zócalo, bajo el terreno.
		var extra: PackedInt32Array = b.extra
		var lowest := {}
		for i in range(0, extra.size(), 5):
			var k := Vector2i(extra[i], extra[i + 2])
			lowest[k] = mini(lowest.get(k, 1 << 20), extra[i + 1])
		for k: Vector2i in lowest:
			var p := o + basis * Vector3((k.x + 0.5) * cell, lowest[k] * cell, (k.y + 0.5) * cell)
			if p.length() > _ground.call(p.normalized()):
				footed = false
	var apart := true
	for i in centers.size():
		for j in range(i + 1, centers.size()):
			if (centers[i] as Vector2).distance_to(centers[j]) < 4.0:
				apart = false
				print("  juntas: %s y %s" % [buildings[i].prefab, buildings[j].prefab])
	if t.layout == &"streets":
		# En la villa, cada puerta da a una calle (a su eje: medio ancho, el retranqueo y la holgura) o a la
		# plaza, y no hay corona que deje libre la llegada: la llegada es una calle.
		var lines: Array = []
		for street: Dictionary in plan.get("streets", []):
			var line := PackedVector2Array()
			for q: Vector3 in street.points:
				line.append(_local(q.normalized()))
			lines.append(line)
		var by_street := true
		for b: Dictionary in buildings:
			var door := _local((b.door as Vector3).normalized())
			# Las del castillo dan a su patio, y las arrimadas a la muralla, hacia dentro.
			if b.get("wall_lot", false) or b.get("castle", false):
				continue
			var near := door.distance_to(c) < t.plaza_radius + 5.0
			for line: PackedVector2Array in lines:
				for i in line.size() - 1:
					near = near or Geometry2D.get_closest_point_to_segment(door, line[i], line[i + 1]).distance_to(door) \
						< t.street_width * 0.5 + SettlementLayout.STREET_SETBACK + 2.5
			if not near:
				print("  sin calle: %s" % b.prefab)
			by_street = by_street and near
		check(apart and by_street, "%s (%.2f): separadas (%s), con la puerta a una calle o a la plaza (%s)"
			% [t.id, s, apart, by_street])
	else:
		check(apart and facing and free_entry, "%s (%.2f): separadas (%s), con la puerta a la plaza (%s) y la llegada libre (%s)"
			% [t.id, s, apart, facing, free_entry])
	check(grounded and footed, "%s (%.2f): el suelo a menos de un escalón sobre el terreno y el zócalo dentro de él" % [t.id, s])
	var reach := t.street_length + 12.0 if t.layout == &"streets" else t.plaza_radius + t.ring_depth + 30.0
	if t.wall == &"stone":
		reach += 40.0
	check(float(plan.extent) > t.plaza_radius and float(plan.extent) < reach,
		"%s (%.2f): ocupa %.0f m" % [t.id, s, plan.extent])
	if t.wall != &"" and t.wall != &"stone":
		# La cerca rodea todas las construcciones y tiene puerta en la llegada de la senda (por el sur).
		var wall: Dictionary = plan.get("wall", {})
		var ring := PackedVector2Array()
		for q: Vector3 in wall.get("points", PackedVector3Array()):
			ring.append(_local(q.normalized()))
		var inside := ring.size() >= 3
		for mid: Vector2 in centers:
			inside = inside and Geometry2D.is_point_in_polygon(mid, ring)
		var gate := false
		var open: PackedByteArray = wall.get("open", PackedByteArray())
		for j in open.size():
			var at := (ring[j] + ring[(j + 1) % ring.size()]) * 0.5
			if open[j] == 1 and absf(at.x) < 4.0 and at.y < c.y:
				gate = true
		check(inside and gate, "%s (%.2f): la cerca rodea las %d construcciones y tiene puerta en la senda" % [t.id, s, centers.size()])


func _check_clearance() -> void:
	var field := {"radius": RADIUS, "villages": [{"center": _dir(Vector2.ZERO), "extent": 30.0}]}
	var with_fields := {"radius": RADIUS, "villages": [{"center": _dir(Vector2.ZERO), "extent": 30.0, "reach": 70.0}]}
	var fields_edge := SettlementField.clearance_distance(SettlementField.clearance_image(with_fields, 10.0),
		_dir(Vector2(80, 0)))
	check(absf(fields_edge) < 14.0, "el claro llega hasta los campos (borde a %.1f m)" % fields_edge)
	var img := SettlementField.clearance_image(field, 10.0)
	var inside := SettlementField.clearance_distance(img, _dir(Vector2(0, 0)))
	var edge := SettlementField.clearance_distance(img, _dir(Vector2(40, 0)))
	var edge2 := SettlementField.clearance_distance(img, _dir(Vector2(0, -40)))
	var far := SettlementField.clearance_distance(img, _dir(Vector2(200, 0)))
	check(inside < -20.0 and absf(edge) < 14.0 and absf(edge2) < 14.0 and far >= SettlementField.CLEAR_FAR - 1.0,
		"la imagen del claro: dentro %.1f, en el borde %.1f y %.1f, lejos %.1f" % [inside, edge, edge2, far])
	var density := VoxelGraphFunction.new()
	density.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2())
	density.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2())
	density.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2())
	var one := density.create_node(VoxelGraphFunction.NODE_CONSTANT, Vector2())
	density.set_node_param(one, 0, 1.0)
	var out := density.create_node(VoxelGraphFunction.NODE_CUSTOM_OUTPUT, Vector2())
	density.set_node_name(out, "density")
	density.add_connection(one, 0, out, 0)
	density.set("input_definitions", [["x", "InputX", 0], ["y", "InputY", 0], ["z", "InputZ", 0]])
	density.set("output_definitions", [["density", "CustomOutput", 0]])
	var cleared := SettlementField.clear_vegetation(density, img, RADIUS)
	var at_center := _density_at(cleared, _dir(Vector2(5, 5)))
	var away := _density_at(cleared, _dir(Vector2(150, 0)))
	check(at_center < 0.05 and away > 0.95, "los árboles no brotan en el poblado (%.2f) y sí lejos (%.2f)" % [at_center, away])

	var path := "user://test_settlements.bin"
	SettlementField.save_to(field, path, "clave")
	var back := SettlementField.load_from(path, "clave")
	check(not back.is_empty() and (back.villages as Array).size() == 1 and SettlementField.load_from(path, "otra").is_empty(),
		"la caché vuelve con su clave y no con otra")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## El gestor con un poblado en un llano: levanta, no guarda, quita, y al tocar una casa es de la partida.
func _check_manager() -> void:
	slope = 0.0
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0}
	var template := SettlementField.template(&"aldea")
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var road := func(_d: Vector3) -> float: return 100.0
	var plan := SettlementLayout.plan(template, center, north, _measures(), _ground, road, cfg, rng)
	var field := {"radius": RADIUS, "villages": [plan]}
	var count := (plan.buildings as Array).size()

	var planet := Node3D.new()
	add_child(planet)
	var terrain := Node3D.new()
	planet.add_child(terrain)
	var player := Node3D.new()
	add_child(player)
	var manager := SettlementManager.new()
	manager.entity_id = "test_settlements"
	add_child(manager)
	manager.setup(planet, terrain, player, field, {"load_distance": 300.0, "unload_distance": 500.0,
		"villager_distance": 0.0})
	var center_world: Vector3 = (plan.center as Vector3) * (RADIUS + GROUND)
	var before := GridManager.get_all_grids().size()
	var site: Dictionary = manager.map_sites()[0]
	check(site.kind == &"aldea" and String(site.name).is_empty() and (site.dir as Vector3).is_normalized(),
		"en el mapa sale el poblado, sin nombre mientras no se conoce")

	player.global_position = center_world + origin * 2.0
	# Sobrevuelo: salir mientras la primera casa aún está en el hilo y volver antes
	# de recoger su resultado. Ni la tarea ni la cola anterior deben revivirla.
	manager._update()
	manager._process(0.0)
	if manager._pending.is_empty():
		manager._process(0.0)
	check(manager._pending.has("task"), "la primera casa empieza en segundo plano")
	player.global_position = center_world + east * 2000.0
	manager._update()
	check(manager._pending.is_empty() and manager._queue.is_empty() and manager.get_built().is_empty()
		and GridManager.get_all_grids().size() == before, "un sobrevuelo cancela la casa en curso y la cola")
	player.global_position = center_world + origin * 2.0
	await _settle(manager)
	var wood := SurvivalMeshes.make_material(WeaponMeshes.WOOD)
	var other := SurvivalMeshes.make_material(WeaponMeshes.WOOD)
	var image := wood.albedo_texture.get_image()
	check(wood != other and wood.albedo_texture == other.albedo_texture and image != null
		and image.get_size() == Vector2i(256, 256) and image.has_mipmaps(),
		"la madera comparte la textura completa y conserva materiales independientes")
	site = manager.map_sites()[0]
	check(manager.is_known(0) and not String(site.name).is_empty(), "visto de cerca, el mapa lo nombra (%s)" % site.name)
	var built := manager.get_built()
	var meshed := true
	for key: String in built:
		for grid: GridBase in built[key]:
			meshed = meshed and not grid.get_chunk_mesh_instances().is_empty()
	check(built.size() == count and meshed, "cerca se levantan las %d casas, malladas" % count)
	check(GridManager.get_all_grids().size() == before + count and manager._discarded.is_empty(),
		"al volver no se duplica la casa cancelada")
	var complete := true
	for key: String in built:
		for grid: GridBase in built[key]:
			var snapshot := _geometry(grid)
			grid.rebuild_mesh()
			complete = complete and snapshot == _geometry(grid)
	check(complete, "las mallas, cajas, volumen y masa coinciden con la reconstrucción normal")
	var saved: Dictionary = GridManager.get_save_data().grids
	var leaked := false
	for key: String in built:
		for grid: GridBase in built[key]:
			if saved.has(grid.grid_id) or grid.settlement != key:
				leaked = true
	check(not leaked, "las casas sin tocar no van en la partida")

	# Abrir su puerta no es tocarla.
	var opened := false
	for key: String in built:
		var grid: GridBase = built[key][0]
		var props := grid.get_all_props()
		for prop_key: String in props:
			# Como WoodenDoor.toggle: el estado entero, con "open" cambiado.
			var state: Dictionary = props[prop_key].get("state", {}).duplicate(true)
			state["open"] = 1
			grid.set_prop_state(prop_key, state)
			opened = true
	check(opened and manager.get_built().size() == count and (manager.get_save_data().claimed as Array).is_empty(),
		"las casas llevan puerta, y abrirla no las hace de la partida")

	# Tocar una: poner un bloque en su grid.
	var key0: String = built.keys()[0]
	var grid0: GridBase = built[key0][0]
	var free := Vector3i(0, 40, 0)
	grid0.place_block(free, BlockDatabase.get_block(0), Basis.IDENTITY,
		Transform3D(grid0.get_basis_world(), grid0.grid_to_world(free)), "wood")
	check(grid0.settlement == "" and GridManager.get_save_data().grids.has(grid0.grid_id)
		and not manager.get_built().has(key0), "al poner un bloque la casa pasa a la partida")
	# Otra desaparece por su cuenta (desmontada).
	var key1: String = manager.get_built().keys()[0]
	GridManager.remove_grid((manager.get_built()[key1][0] as GridBase).grid_id)
	manager._update()
	check(not manager.get_built().has(key1) and manager.get_save_data().claimed.has(key1),
		"una casa desmontada no vuelve a salir")

	player.global_position = center_world + east * 2000.0
	manager._update()
	manager._process(0.0)
	check(manager.get_built().size() == count - 3, "al salir se retira una sola casa por fotograma")
	player.global_position = center_world
	await _settle(manager)
	check(manager.get_built().size() == count - 2 and GridManager.get_all_grids().size() == before + count - 1,
		"dar media vuelta durante la descarga conserva las casas pendientes sin duplicarlas")
	player.global_position = center_world + east * 2000.0
	await _settle(manager)
	check(manager.get_built().is_empty() and GridManager.get_grid(grid0.grid_id) == grid0
		and GridManager.get_all_grids().size() == before + 1, "lejos se quitan, menos la tocada")
	# De lejos, la malla barata del poblado, sin las dos que son de la partida.
	for i in 200:
		if manager._far._nodes.has(0) and (manager._far._nodes[0] as MeshInstance3D).visible:
			break
		manager._update()
		await get_tree().process_frame
	var far: MeshInstance3D = manager._far._nodes.get(0)
	var full := SettlementFar.village_arrays(plan, manager._far._data, {})
	var full_tris := (full[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	var far_tris := (far.mesh as ArrayMesh).surface_get_array_len(0) / 3 if far != null else 0
	check(far != null and far.visible and far_tris > 0 and far_tris < full_tris and full_tris < count * 800,
		"de lejos se ve la malla barata (%d triángulos de %d, %d casas), sin las de la partida" % [far_tris, full_tris, count])

	player.global_position = center_world
	await _settle(manager)
	check(manager.get_built().size() == count - 2, "al volver salen otra vez, menos las dos que son de la partida")
	manager._update()
	check(manager._far._nodes.has(0) and not (manager._far._nodes[0] as MeshInstance3D).visible,
		"con todas levantadas, la malla de lejos se esconde")

	# Una partida cargada: GridManager quita todas las grids y no cuenta como tocarlas.
	var data := manager.get_save_data()
	manager.prepare_restore()
	GridManager.clear_all()
	manager.restore_save_data(data)
	check((manager.get_save_data().claimed as Array).size() == 2 and manager.get_built().is_empty()
		and manager.is_known(0), "al cargar, las de la partida siguen siéndolo y ninguna más, y se sigue conociendo")
	await _settle(manager)
	check(manager.get_built().size() == count - 2, "y las demás se vuelven a levantar")
	GridManager.clear_all()
	manager.queue_free()
	planet.queue_free()
	player.queue_free()


## El descanso de los vecinos: los asientos de sus muebles y de la plaza, sentarse en ellos y levantarse, la
## velada de la hoguera, y el hogar de casa con frío. Sin humanos (cuerpo prestado) y con los pasos a mano.
func _check_rest() -> void:
	slope = 0.0
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0}
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var road := func(_d: Vector3) -> float: return 100.0
	var plan := SettlementLayout.plan(SettlementField.template(&"aldea"), center, north, _measures(), _ground, road, cfg, rng)
	var prefabs := {}
	var expected := 0
	for b: Dictionary in plan.buildings:
		var prefab := SettlementField.prefab(StringName(b.prefab))
		prefabs[StringName(b.prefab)] = prefab
	var terrain := Node3D.new()
	add_child(terrain)
	var village := SettlementVillage.new(0, plan, prefabs, terrain)
	village.nav = SettlementNav.build(plan, _all_prefabs())
	village.door_of = func(_b: int) -> Node: return null
	var warm := 0
	var floors := true
	for b: int in village.homes:
		var home: Dictionary = village.homes[b]
		if (home.beds as Array).is_empty():
			continue
		expected += 1
		var hearth := village.hearth_near(b, home.inside)
		if not hearth.is_finite():
			continue
		warm += 1
		for i in 6:
			var spot := village.hearth_spot(b, hearth, rng)
			floors = floors and (village.nav.kind_at(spot) == SettlementNav.Ground.FLOOR or spot == village.bed_foot(b, 0))
		var up := hearth.normalized()
		for seat in village.seats:
			if int(seat.house) == b:
				var stand: Vector3 = seat.stand
				floors = floors and absf((stand - hearth).dot(up)) < 0.6 and stand.distance_to(home.inside) < 20.0
	check(warm * 2 >= expected, "las casas tienen hogar (%d de %d)" % [warm, expected])
	check(floors, "junto al hogar se sientan en el suelo de la casa, y a los asientos se llega")
	check(village.seats.size() > 0, "las casas llevan bancos (%d asientos)" % village.seats.size())

	# Los bancos de la plaza, como si ya hubieran dado con el suelo.
	for pose in SettlementVillage.Furniture.plaza_benches(village.center):
		village._add_seats(&"long_bench", pose, -1)
	var plaza := village.seats.filter(func(s: Dictionary) -> bool: return int(s.house) == -1)
	var facing := plaza.all(func(s: Dictionary) -> bool:
		var pose: Transform3D = s.pose
		return (-pose.basis.z).dot((village.center - pose.origin).normalized()) > 0.8)
	check(plaza.size() == 8 and facing, "cuatro bancos en la plaza, de cara a la hoguera")
	village.fire = SettlementFire.new()
	terrain.add_child(village.fire)
	village.fire.position = village.center
	village.fire.set_lit(true)
	CrowdClips.ensure()
	village.hour_override = 19.0
	village._weather_age = -INF
	village._danger_age = -INF
	var people := SettlementPopulation.residents(plan, 0, prefabs, 9)
	var villagers: Array[Villager] = []
	for who in people:
		var v := Villager.new()
		v.setup(who, village, null)
		terrain.add_child(v)
		v.set_physics_process(false)
		village.villagers.append(v)
		villagers.append(v)
	var step := func(seconds: float) -> void:
		for i in int(seconds * 30.0):
			for v in villagers:
				v._physics_process(1.0 / 30.0)
			if i % 15 == 0:
				await get_tree().physics_frame
	for v in villagers:
		v.rest.go(-1, Villager.Act.SIT, Vector2(200.0, 200.0))
	var evening := VillagerRest.FireGathering.of(village.fire)
	var began := false
	var good := true
	for k in 60:
		await step.call(2.0)
		began = began or evening.active()
	var seated := 0
	for v in villagers:
		if v.act != Villager.Act.SIT or not v.rest.there or v.rest.seat.is_empty():
			continue
		seated += 1
		var pose: Transform3D = v.rest.seat.pose
		var flat := (v.local_position() - pose.origin)
		good = good and flat.length() < 0.6 and v._forward.dot(-pose.basis.z) > 0.9
	check(seated >= mini(villagers.size(), 6) and good, "al atardecer se sientan en los bancos, mirando al fuego (%d de %d)" % [seated, villagers.size()])
	var owners := {}
	for seat: Dictionary in plaza:
		if is_instance_valid(seat.who):
			owners[seat.who] = true
	check(owners.size() == plaza.filter(func(s: Dictionary) -> bool: return is_instance_valid(s.who)).size(), "cada uno en el suyo")
	check(began, "y hay velada")
	var one := villagers[0]
	for v in villagers:
		if v.rest.there and not v.rest.seat.is_empty():
			one = v
	var place: Dictionary = one.rest.seat
	one._abort_leg()
	one._stand(1.0)
	check(not one.rest.there and one.rest.seat.is_empty() and place.who == null
		and one.local_position().distance_to(place.stand) < 0.01,
		"al hacer otra cosa se levanta y deja el sitio")
	# Con frío: al hogar de casa, y los hogares arden.
	check(not village.cold(), "sin frío los hogares no arden de día")
	village.chilly = true
	check(village.cold(), "con frío, sí")
	var sheltered := 0
	var inside := 0
	for v in villagers:
		if village.hearth_near(v.resident.home, village.center).is_finite():
			sheltered += 1
			v._abort_leg()
			v._shelter()
	for k in 60:
		await step.call(1.0)
	for v in villagers:
		if v.act == Villager.Act.SHELTER and v._inside == int(v.resident.home) and v.rest.there:
			inside += 1
	check(sheltered > 0 and inside * 3 >= sheltered * 2, "a cubierto se sientan junto al hogar de su casa (%d de %d)" % [inside, sheltered])
	# Amigos, siempre los mismos y mutuos.
	var mutual := true
	for a in people:
		for b in people:
			mutual = mutual and SettlementVillage.friends(a, b) == SettlementVillage.friends(b, a)
	check(mutual, "las amistades son mutuas")
	terrain.queue_free()
	await get_tree().process_frame


## Vivir sin cuerpo propio: con uno prestado anda, trabaja, habla y duerme; ninguna fiera lo mata, y se pone el
## suyo cuando está vestido, siguiendo por donde iba. Y el cuerpo que se presta.
func _check_borrowed() -> void:
	slope = 0.0
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0}
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var road := func(_d: Vector3) -> float: return 100.0
	var plan := SettlementLayout.plan(SettlementField.template(&"aldea"), center, north, _measures(), _ground, road, cfg, rng)
	var prefabs := {}
	for b: Dictionary in plan.buildings:
		prefabs[StringName(b.prefab)] = SettlementField.prefab(StringName(b.prefab))
	var terrain := Node3D.new()
	add_child(terrain)
	var village := SettlementVillage.new(0, plan, prefabs, terrain)
	village.door_of = func(_b: int) -> Node: return null
	var people := SettlementPopulation.residents(plan, 0, prefabs, 9)
	var who: Dictionary = people[0]
	for other in people:
		if StringName(other.get("job", {}).get("kind", &"")) == &"woodpile":
			who = other
	CrowdClips.ensure()
	village.hour_override = 10.0
	# Sin los cuerpos que dejaran otras secciones.
	CrowdBody._by_owner.clear()
	CrowdBody._order.clear()
	CrowdBody._by_kind.clear()

	# Un humano de verdad, para sacarle el cuerpo que se presta.
	AppearanceCatalog.categories()
	CharacterAppearanceRig.warm_materials()
	var model := Villager.build_model(who, SettlementVillagers.pieces_of(who), SettlementVillagers.tool_of(who))
	var donor := Node3D.new()
	add_child(donor)
	donor.add_child(model)
	var rig := model.get_node("AppearanceRig") as CharacterAppearanceRig
	for i in 1200:
		if not rig.is_dressing():
			break
		await get_tree().process_frame
	var job := HumanMerge.gather(model)
	job.close = true
	job.far_only = true
	var result := HumanMerge.build(job)
	var body := HumanMerge.crowd(result)
	var tris := func(mesh: ArrayMesh) -> int:
		var n := 0
		for s in mesh.get_surface_count():
			n += mesh.surface_get_array_index_len(s) / 3
		return n
	check(body != null and body.close != null and tris.call(body.close) > tris.call(body.mesh),
		"el cuerpo prestado lleva malla de cerca, con más detalle (%s triángulos de %s)" % [
			tris.call(body.close) if body != null and body.close != null else 0, tris.call(body.mesh) if body != null else 0])
	check(body.close.get_surface_count() > body.mesh.get_surface_count(), "y la cara entera: ojos y cejas")

	body.kind = CrowdBody.kind_of(who)
	CrowdBody.remember("prestado", body)
	var sex := body.kind.get_slice(":", 0)
	var other_sex := "male" if sex == "female" else "female"
	check(CrowdBody.stand_in("nadie", body.kind) == body and CrowdBody.stand_in("nadie", sex + ":otra") == body
		and CrowdBody.stand_in("nadie", other_sex + ":otra") == null,
		"se presta uno de su clase o, si no, de su sexo; nunca del otro")

	var villager := Villager.new()
	villager.setup(who, village)
	add_child(villager)
	villager.set_physics_process(false)
	villager.set_process(false)
	check(villager.wants_figure() and villager.can_chat() and villager.is_in_group(Villager.GROUP),
		"sin cuerpo propio ya está en el poblado y se le puede hablar")
	# Una cámara: a 5 m y mirándolo, de espaldas o lejos.
	var camera := Camera3D.new()
	add_child(camera)
	camera.make_current()
	var watch := func(distance: float, facing := true) -> void:
		var up: Vector3 = villager.global_basis.y
		var eye: Vector3 = villager.global_position + villager.global_basis.z * distance + up
		camera.look_at_from_position(eye, villager.global_position + up if facing else eye * 2.0 - villager.global_position, up)
		await get_tree().process_frame
	await watch.call(5.0)
	villager.lend(body)
	check(villager._figure == null, "de cerca y a la vista no se le presta el cuerpo de otro")
	villager.lend(body, true)
	var figure := villager._figure
	villager.lend(body)
	check(figure != null and villager._figure == figure and figure.get_child_count() == 3 and not villager.has_own_body(),
		"lleva el prestado, con sus tres mallas por distancia, y no lo cambia por otro igual")
	var step := func(seconds: float) -> void:
		for i in int(seconds * 30.0):
			villager._physics_process(1.0 / 30.0)
	step.call(12.0)
	var worked := villager.act == Villager.Act.WORK
	check(worked or who.get("job", {}).is_empty(), "trabaja (también a golpes) sin animaciones propias")
	var from := villager.local_position()
	villager._go_to(village.plaza_spot(rng), -1, func() -> void: villager._stand(500.0))
	step.call(60.0)
	check(villager.act == Villager.Act.STAND and villager.local_position().distance_to(from) > 1.0, "anda hasta donde va")
	check(villager.begin_chat() and villager.is_chatting(), "se para a hablar")
	villager.say()
	villager.end_chat()

	village.hour_override = 23.0
	villager._decide()
	step.call(120.0)
	villager._update_figure(5.0)
	check(villager.act == Villager.Act.SLEEP and not villager._figure.visible and not villager.wants_figure(),
		"de noche se acuesta, y no se le ve de pie en el lecho")
	village.hour_override = 10.0
	step.call(Villager.SLEEP_CHECK + 1.0)
	villager._update_figure(5.0)
	check(villager.act != Villager.Act.SLEEP and villager._figure.visible, "y de día se levanta")
	villager._abort_leg()
	villager._stand(500.0)

	var beast := NPCController.new()
	var blow := DamageInfo.create(Villager.HEALTH * 5.0, beast, villager.global_position, Vector3.FORWARD, 0.0)
	villager._hurtbox.receive(blow)
	check(villager.act != Villager.Act.DEAD and villager.health.health > 0.0,
		"una fiera no lo mata mientras no tiene cuerpo que caiga")
	beast.free()
	villager._stand(500.0)

	# Le llega el suyo. (Que no se mire él solo en su fotograma: aún vería la cámara de antes.)
	villager.set_process(false)
	donor.remove_child(model)
	villager.wear(model)
	check(villager._model == model and not model.visible and not villager.has_own_body(),
		"su humano entra oculto, detrás del prestado")
	await watch.call(5.0)
	villager._update_figure(5.0)
	check(not villager.has_own_body(), "a la vista no cambia de cuerpo, aunque el suyo ya esté")
	await watch.call(5.0, false)
	villager._update_figure(5.0)
	check(villager.has_own_body() and model.visible and villager._player.current_animation == String(villager._anim),
		"y en cuanto no se le mira suelta el prestado y sigue con su animación")
	villager.set_process(true)
	villager._go_work(who.job) if not who.get("job", {}).is_empty() else villager._stand(1.0)

	# Se va con el jugador antes de estar vestido.
	var leaver := Villager.new()
	leaver.setup(who, village)
	village.villagers.append(leaver)
	add_child(leaver)
	leaver.lend(body, true)
	var own := leaver.leave_with_player()
	check(own != null and own.get_parent() == null and own.visible and not village.villagers.has(leaver),
		"si se va con el jugador sin estar vestido, se viste para irse")
	own.free()
	leaver.queue_free()

	# La ropa, primero deprisa y luego del todo, sin dejar de estar vestido.
	var rough := Villager.build_model(who, SettlementVillagers.pieces_of(who), "", {}, true)
	add_child(rough)
	var rough_rig := rough.get_node("AppearanceRig") as CharacterAppearanceRig
	for i in 1200:
		if not rough_rig.is_dressing():
			break
		await get_tree().process_frame
	var pieces := rough_rig._dressed.filter(func(item: Node) -> bool: return item is MeshInstance3D)
	var first: Mesh = pieces[0].mesh
	check(rough_rig.is_draft() and pieces[0].visible, "sale con la ropa ajustada deprisa")
	rough_rig.refine()
	var always := true
	for i in 1800:
		always = always and pieces[0].visible and not rough_rig.is_dressing()
		if not rough_rig.is_draft():
			break
		await get_tree().process_frame
	check(always and not rough_rig.is_draft() and pieces[0].mesh != first,
		"y se le termina de ajustar puesta, sin que desaparezca")
	rough.queue_free()
	camera.queue_free()
	villager.queue_free()
	donor.queue_free()
	terrain.queue_free()
	CrowdBody._forget_kind("prestado")
	CrowdBody._by_owner.erase("prestado")
	CrowdBody._order.erase("prestado")


## Cruzar el límite mientras se viste el vecino. El cálculo no puede terminar
## hasta que comprobemos que la retirada le ha cedido la tarea al gestor.
func _check_retirement() -> void:
	var people := SettlementVillagers.new()
	var villager := Villager.new()
	var rig := CharacterAppearanceRig.new()
	villager.add_child(rig)
	villager._rig = rig
	var gate := Semaphore.new()
	var task := WorkerThreadPool.add_task(gate.wait)
	rig._task_contexts[task] = ArmorFit.new()
	rig._fitting[ArrayMesh.new()] = {"task": task}
	people._retire(villager)
	people._reap_fits()
	check(villager.is_queued_for_deletion() and not rig.is_dressing() and people._retired_fits.has(task),
		"el vecino se retira aunque el ajuste de ropa siga en curso")
	gate.post()
	for i in 120:
		await get_tree().process_frame
		people._reap_fits()
		if people._retired_fits.is_empty():
			break
	check(not is_instance_valid(villager) and people._retired_fits.is_empty(),
		"se recoge el ajuste terminado sin conservar al vecino")

	# Otro modelo termina de vestirse en el hilo cuando ya no queda nadie.
	var model := Node3D.new()
	var late := CharacterAppearanceRig.new()
	late.name = "AppearanceRig"
	model.add_child(late)
	var hair := WorkerThreadPool.add_task(func(): pass)
	late._hair_task = hair
	var entry := {"state": SettlementVillagers.DRESSING}
	people._spawn({"village": 0, "generation": 0, "entry": entry}, model)
	check(not is_instance_valid(model) and entry.state == SettlementVillagers.AWAY and people._retired_fits.has(hair),
		"un modelo tardío se descarta sin esperar al pelo")
	people._reap_fits(true)
	check(people._retired_fits.is_empty(), "al cerrar no quedan tareas de modelos retirados")
	people.free()


## La gente: se viste en un hilo y aparece en la plaza (de día; sin sol es mediodía), con un lecho por
## vecino en su casa y los sitios de trabajo puestos; de noche entra por su puerta, que abre y cierra, y
## se tumba en su lecho; de día sale y los que tienen oficio trabajan en su sitio con su herramienta; a
## mediodía se sientan delante de casa; la hoguera se enciende al atardecer; saludan al jugador; se
## esquivan; con una fiera cerca corren a casa y salen cuando se va; dos se juntan a charlar; lejos se
## van. Los pasos de física se dan a mano, más deprisa.
func _check_villagers() -> void:
	slope = 0.0
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0}
	var template := SettlementField.template(&"aldea")
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var road := func(_d: Vector3) -> float: return 100.0
	var plan := SettlementLayout.plan(template, center, north, _measures(), _ground, road, cfg, rng)
	var field := {"radius": RADIUS, "villages": [plan]}
	field.navs = SettlementNav.build_all(field, _all_prefabs())
	var planet := Node3D.new()
	add_child(planet)
	var terrain := Node3D.new()
	planet.add_child(terrain)
	var player := Node3D.new()
	add_child(player)
	var manager := SettlementManager.new()
	manager.entity_id = "test_villagers"
	add_child(manager)
	# Los pasos se dan a mano abajo. Mientras se visten los demás, los primeros tampoco
	# deben avanzar por el reloj real: cambiaba el resultado según lo que tardase la máquina.
	get_tree().node_added.connect(_freeze_villager)
	var settings := {"seed": 9, "load_distance": 300.0, "unload_distance": 500.0, "villager_distance": 300.0}
	manager.setup(planet, terrain, player, field, settings)
	var center_world: Vector3 = (plan.center as Vector3) * (RADIUS + GROUND)
	# Lejos de la plaza (a 60 m) para que no saluden hasta que toque.
	player.global_position = center_world + east * 60.0
	await _settle(manager)

	var prefabs := {}
	var beds := 0
	for b: Dictionary in plan.buildings:
		var prefab := SettlementField.prefab(StringName(b.prefab))
		prefabs[prefab.id] = prefab
		beds += prefab.beds.size()
	var everyone := SettlementPopulation.residents(plan, 0, prefabs, 9)
	var expected := everyone.size()
	var guards := everyone.filter(func(who: Dictionary) -> bool:
		return StringName(who.get("job", {}).get("kind", &"")) == &"guard")
	var wall: Dictionary = plan.get("wall", {})
	check(guards.size() >= 2 and not (wall.get("posts", []) as Array).is_empty()
		and (wall.get("patrol", PackedVector3Array()) as PackedVector3Array).size() >= 3,
		"la empalizada tiene guardias en las puertas (%d) y su ronda" % guards.size())
	var people := manager.get_people()
	var waited := 0.0
	while (people.get_villagers().size() < expected or people.pending() > 0) and waited < 120.0:
		await get_tree().process_frame
		waited += get_process_delta_time()
	var villagers := people.get_villagers()
	get_tree().node_added.disconnect(_freeze_villager)
	check(expected > 0 and villagers.size() == expected,
		"aparece la gente del poblado (%d de %d, %.0f s vistiéndolos)" % [villagers.size(), expected, waited])
	check(planet.find_children("SettlementBed*", "", false, false).size() == beds,
		"cada casa lleva sus lechos (%d)" % beds)
	var works := 0
	for b: Dictionary in plan.buildings:
		works += (b.get("work", []) as Array).size()
	check(works > 0 and planet.find_children("SettlementWork*", "", false, false).size() == works,
		"y sus sitios de trabajo (%d)" % works)
	if villagers.is_empty():
		manager.queue_free()
		planet.queue_free()
		player.queue_free()
		return
	var village := villagers[0].village
	var in_plaza := true
	for v in villagers:
		in_plaza = in_plaza and v.local_position().distance_to(village.center) < village.plaza_radius
	check(in_plaza, "de día aparecen en la plaza")

	village.hour_override = 23.0
	for v in villagers:
		v._decide()
	var opened := await _run_villagers(villagers, village, 90.0)
	var in_bed := true
	for v in villagers:
		var bed := village.bed(v.resident.home, v.resident.bed)
		# El apoyo de la pose sube el cuerpo sobre el lecho; la posición en planta identifica
		# el lecho correcto sin confundir esa altura con que no haya llegado.
		var offset := Villager._tangent_raw(v.local_position() - bed.origin, bed.origin).length()
		in_bed = in_bed and v.act == Villager.Act.SLEEP and v._inside == v.resident.home and offset < 0.2
	check(in_bed and opened and _doors_shut(village),
		"de noche entran por su puerta, que abren y cierran, y se tumban en su lecho")

	village.hour_override = 9.0
	for v in villagers:
		v._decide()
	opened = await _run_villagers(villagers, village, 90.0)
	var out := true
	var working := 0
	var at_work := true
	for v in villagers:
		var job: Dictionary = v.resident.get("job", {})
		out = out and v.act != Villager.Act.SLEEP and (v._inside < 0 or (not job.is_empty() and v._inside == job.building))
		if v.act == Villager.Act.WORK:
			working += 1
			var stand: Vector3 = (village.workplace(job).stands as PackedVector3Array)[job.stand]
			# Sin la colisión del terreno (aquí no hay) fuera siguen a la altura que traían: se mide en el plano.
			var off := Villager._tangent_raw(v.local_position() - stand, stand).length()
			# Los que venden atienden sin nada en la mano.
			var seller := StringName(job.kind) in SettlementWorkplace.SELLERS
			if off >= 0.4 or (not seller and (v._tool == null or not v._tool.visible)):
				at_work = false
	check(out and opened and _doors_shut(village), "de día salen de casa y la puerta queda cerrada")
	check(working > 0 and at_work, "los de oficio trabajan en su sitio con la herramienta en la mano, o atienden su puesto (%d)" % working)

	village.hour_override = 12.5
	for v in villagers:
		v._decide()
	await _run_villagers(villagers, village, 60.0)
	var lunching := 0
	for v in villagers:
		var home: Dictionary = village.homes[v.resident.home]
		if v.act == Villager.Act.SIT and (v._inside == int(v.resident.home) or v.local_position().distance_to(home.outside) < 3.5):
			lunching += 1
	check(lunching * 2 >= villagers.size(), "a mediodía se sientan en casa o delante de ella (%d de %d)" % [lunching, villagers.size()])

	village.update(0.0)
	var lit_noon := village.fire.lit
	village.hour_override = 19.0
	village.update(0.0)
	check(not lit_noon and village.fire.lit, "la hoguera de la plaza se enciende al atardecer")
	village.hour_override = 10.0

	# El jugador a 4 m de uno de pie: lo saluda y luego sigue.
	var greeter: Villager
	for v in villagers:
		if v._inside < 0:
			greeter = v
			break
	greeter._stand(30.0)
	greeter._greet_left = 0.0
	var side := Villager._tangent(greeter._forward.cross(greeter.local_position()), greeter.local_position())
	player.global_position = terrain.global_transform * (greeter.local_position() + side * 4.0 + greeter.local_position().normalized())
	await _run_villagers([greeter] as Array[Villager], village, 1.0)
	var waved := greeter.act == Villager.Act.WAVE
	await _run_villagers([greeter] as Array[Villager], village, 3.0)
	check(waved and greeter.act == Villager.Act.STAND, "saluda al jugador cuando se acerca y luego sigue")
	player.global_position = center_world + east * 60.0

	# Dos que se cruzan de frente se esquivan.
	var a := villagers[0]
	var b := villagers[1]
	for v in [a, b]:
		v._decide()
		v._abort_leg()
		v._inside = -1
		v._set_solid(true)
	var from_a := village.plaza_spot(rng)
	var dir := Villager._tangent(village.center - from_a, from_a)
	var to_a := (from_a + dir * 8.0).normalized() * from_a.length()
	a._pos = from_a
	b._pos = to_a
	a._go_to(to_a, -1, func() -> void: a._stand(30.0))
	b._go_to(from_a, -1, func() -> void: b._stand(30.0))
	var closest := INF
	# Con la hoguera en medio, que se rodea.
	for i in 400:
		a._physics_process(1.0 / 30.0)
		b._physics_process(1.0 / 30.0)
		closest = minf(closest, Villager._tangent_raw(a._pos - b._pos, a._pos).length())
	check(closest > 0.5 and a.act == Villager.Act.STAND and b.act == Villager.Act.STAND,
		"dos que se cruzan de frente se esquivan (%.2f m como poco)" % closest)

	# Una fiera: todos a casa, dentro y la puerta cerrada; cuando se va, salen.
	village.danger = true
	village._calm = -1.0e6
	for v in villagers:
		v.alarm()
	await _run_villagers(villagers, village, 60.0)
	var hidden := true
	for v in villagers:
		hidden = hidden and v.act == Villager.Act.HIDE and v._inside == v.resident.home
	check(hidden and _doors_shut(village), "con una fiera cerca corren a casa y cierran la puerta")
	village.danger = false
	await _run_villagers(villagers, village, 30.0)
	var calm := true
	for v in villagers:
		calm = calm and v.act != Villager.Act.HIDE
	check(calm, "cuando se va, vuelven a salir")

	var talker: Villager
	for v in villagers:
		v._stand(200.0)
	# Uno de fuera con alguien a mano: en un poblado grande el primero puede no tener a nadie cerca.
	for v in villagers:
		if v._inside < 0 and village.partner_for(v) != null:
			talker = v
			break
	var paired := talker != null and talker._start_talk()
	var talking := false
	for i in 40:
		if not paired:
			break
		await _run_villagers(villagers, village, 1.0)
		if talker.act == Villager.Act.TALK:
			talking = talker._partner != null and talker._partner.act == Villager.Act.TALK \
				and talker._partner._partner == talker
			break
	check(paired and talking, "dos se juntan a charlar")

	player.global_position = center_world + east * 2000.0
	await _settle(manager)
	# El reloj de la gente es independiente de la cola de edificios.
	await get_tree().create_timer(SettlementVillagers.CHECK_INTERVAL + 0.1).timeout
	check(people.get_villagers().is_empty() and people._dogs.is_empty() and people._dog_jobs.is_empty(),
		"lejos se van los vecinos y los perros, incluidos los que estaban en cola")
	GridManager.clear_all()
	manager.queue_free()
	planet.queue_free()
	player.queue_free()


func _all_prefabs() -> Dictionary:
	var out := {}
	for t in SettlementField.load_templates():
		for p: SettlementPrefab in t.all_prefabs():
			if p != null:
				out[p.id] = p
	return out


## El plano de paso (SettlementNav) de una villa amurallada: todos llegan a todo sin atravesar nada, se guarda
## y se lee igual, tiene en cuenta lo del jugador y nadie se sube a un tejado.
func _check_nav() -> void:
	slope = 0.0
	var cfg := {"radius": RADIUS, "sea_radius": RADIUS - 50.0, "max_slope": 0.25, "max_step": 3.0, "max_grade": 0.25}
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, _ground, cfg)
	var road := func(_d: Vector3) -> float: return 100.0
	var plan := {}
	for seed in range(3, 12):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		plan = SettlementLayout.plan(SettlementField.template(&"villa"), center, north, _measures(), _ground, road, cfg, rng, road)
		if not plan.is_empty():
			break
	check(not plan.is_empty(), "hay una villa que recorrer")
	if plan.is_empty():
		return
	var prefabs := _all_prefabs()
	var nav := SettlementNav.build(plan, prefabs)
	var village := SettlementVillage.new(0, plan, prefabs, null)
	village.nav = nav
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var trips: Array = []
	for who in SettlementPopulation.residents(plan, 0, prefabs, 9):
		var home: Dictionary = village.homes[who.home]
		var spot := village.plaza_spot(rng)
		trips.append([home.outside, spot])
		var job: Dictionary = who.get("job", {})
		if not job.is_empty() and not bool(village.workplace(job).get("indoor", false)):
			var stand: Vector3 = village.workplace(job).stands[job.stand]
			trips.append([home.outside, stand])
			trips.append([stand, spot])
	var arrive := 0
	var clean := 0
	var straight := 0
	for trip: Array in trips:
		var walk := SettlementNav.Walk.new(nav, trip[0], trip[1], rng.randf_range(-0.8, 0.8))
		var line := _walked(nav, walk, trip[0])
		arrive += 1 if walk.found and line[-1] == trip[1] else 0
		clean += 1 if _crosses(nav, line) == 0 else 0
		straight += 1 if _crosses(nav, PackedVector3Array([trip[0], trip[1]])) > 0 else 0
	check(trips.size() > 40 and arrive == trips.size(), "todos los viajes tienen camino (%d de %d)" % [arrive, trips.size()])
	check(clean == trips.size() and straight > trips.size() / 2,
		"y ninguno atraviesa una casa ni la muralla (%d de %d; en línea recta, %d)" % [clean, trips.size(), straight])
	# Persiguiendo a alguien se mira cada poco por dónde seguir.
	var caught := 0
	for trip: Array in trips:
		var at: Vector3 = trip[0]
		var hunt := SettlementNav.Walk.new(nav, at, trip[1])
		for i in 1500:
			hunt.follow(at, trip[1])
			var to := Villager._tangent_raw(hunt.way - at, at)
			if Villager._tangent_raw(trip[1] - at, at).length() < 1.0:
				caught += 1
				break
			at = (at + to.limit_length(0.35)).normalized() * at.length()
	check(caught == trips.size(), "persiguiendo a alguien se llega hasta él (%d de %d)" % [caught, trips.size()])
	var free := 0
	for i in 200:
		free += 1 if nav.is_open(village.plaza_spot(rng)) else 0
	check(free == 200, "nadie va a un sitio de la plaza ocupado por un puesto (%d de 200)" % free)

	var back := SettlementNav.unpack(plan, nav.pack())
	check(back.cells == nav.cells and back._floors == nav._floors and back._near == nav._near and back._next == nav._next
		and back.nodes == nav.nodes and back.hub == nav.hub, "guardado y leído es el mismo")
	var path := "user://test_nav.bin"
	SettlementNav.save_to([nav.pack()], path, "clave")
	check(SettlementNav.load_from(path, "clave").size() == 1 and SettlementNav.load_from(path, "otra").is_empty(),
		"y con otra clave se rehace")
	DirAccess.remove_absolute(path)

	# Lo del jugador: una pared de 3 m de alto de lado a lado de una calle, y una casa que ya es suya.
	var street: PackedVector3Array = plan.streets[0].points
	var k := street.size() / 2
	var up := street[k].normalized()
	var along := (street[k + 1] - street[k]).slide(up).normalized()
	var blocks: Array[Vector3i] = []
	for x in range(-6, 6):
		for y in 3:
			blocks.append(Vector3i(x, y, 0))
	var pose := Transform3D(Basis(up.cross(along), up, along), street[k])
	var gone := -1
	for b in (plan.buildings as Array).size():
		if StringName(plan.buildings[b].kind) == &"house":
			gone = b
			break
	var own := SettlementNav.build(plan, prefabs, {"claimed": {gone: true},
		"grids": [{"pose": pose, "cell": 1.0, "blocks": blocks, "doors": []}]})
	var before := street[k] - along * 5.0
	var after := street[k] + along * 5.0
	var round_trip := SettlementNav.Walk.new(own, before, after)
	var detour := _walked(own, round_trip, before)
	check(_crosses(nav, PackedVector3Array([before, after])) == 0 and _crosses(own, PackedVector3Array([before, after])) > 0
		and round_trip.found and _crosses(own, detour) == 0, "una pared del jugador en la calle se rodea")
	var inside: Vector3 = plan.buildings[gone].door
	check(nav.kind_at(inside) == SettlementNav.Ground.BLOCKED and own.kind_at(inside) != SettlementNav.Ground.BLOCKED,
		"y una casa que ya no es del poblado no estorba")

	# Un alero a 3,3 m sobre uno que está en la calle: el suelo sigue siendo el de abajo.
	var terrain := Node3D.new()
	add_child(terrain)
	terrain.position = -street[k]
	for piece: Array in [[Vector3.ZERO, -0.5, false], [up, 3.3, true]]:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(6.0, 1.0 if not piece[2] else 0.3, 6.0)
		shape.shape = box
		body.add_child(shape)
		if piece[2]:
			body.set_meta("grid_id", "tejado")
		body.basis = pose.basis
		body.position = up * float(piece[1])
		add_child(body)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_viewport().world_3d.direct_space_state
	var feet := nav.ground_at(space, terrain.global_transform, street[k] - up * 0.2, 4.0, 60.0)
	check(feet.is_finite() and absf((feet - street[k]).dot(up)) < 0.05, "bajo un alero se pisa el suelo, no el tejado (%.2f m)" % (
		(feet - street[k]).dot(up) if feet.is_finite() else NAN))
	for child in get_children():
		if child is StaticBody3D or child == terrain:
			child.queue_free()


## Los puntos por los que pasa [walk] desde [from] hasta el final.
func _walked(_nav: SettlementNav, walk: SettlementNav.Walk, from: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array([from, walk.way])
	for i in 300:
		if walk.last:
			break
		walk.advance(out[-1])
		out.append(walk.way)
	return out


## Las casillas cerradas de verdad (con otra cerrada a cada lado: rozar una esquina no cuenta) que pisa [line].
## Las puntas no cuentan: el puesto de un leñador está pegado a su leñera.
func _crosses(nav: SettlementNav, line: PackedVector3Array) -> int:
	var hits := 0
	var ends := [nav.plane_of(line[0]), nav.plane_of(line[-1])]
	for i in line.size() - 1:
		var a := nav.plane_of(line[i])
		var b := nav.plane_of(line[i + 1])
		var steps := maxi(1, ceili(a.distance_to(b) / 0.25))
		var run := 0
		for s in steps + 1:
			var q := a.lerp(b, float(s) / steps)
			var shut := nav.cells[nav._index(q)] == SettlementNav.Ground.BLOCKED \
				and q.distance_to(ends[0]) > 1.6 and q.distance_to(ends[1]) > 1.6
			run = run + 1 if shut else 0
			hits += 1 if run >= 3 else 0
	return hits


func _freeze_villager(node: Node) -> void:
	if node is Villager:
		# El motor habilita los callbacks del script al preparar el nodo: se apaga tras su ready.
		node.ready.connect(node.set_physics_process.bind(false), CONNECT_ONE_SHOT)


## [seconds] de vida de [villagers] a pasos de 1/30 s. Si alguna puerta de [village] se ha abierto.
func _run_villagers(villagers: Array[Villager], village: SettlementVillage, seconds: float) -> bool:
	var opened := false
	for i in int(seconds * 30.0):
		for v in villagers:
			v._physics_process(1.0 / 30.0)
		for b: int in village.homes:
			var leaf := village._leaf(b)
			opened = opened or (leaf != null and leaf.open_side != 0)
		if i % 30 == 0:
			await get_tree().process_frame
	return opened


func _doors_shut(village: SettlementVillage) -> bool:
	for b: int in village.homes:
		# Los puestos y la herrería no tienen puerta.
		if StringName(village.plan.buildings[b].kind) in [&"stall", &"smithy"]:
			continue
		var leaf := village._leaf(b)
		if leaf == null or leaf.open_side != 0:
			return false
	return true


func _geometry(grid: GridBase) -> Array:
	var result := [grid.get_total_mass(), grid.get_total_volume()]
	for instance in grid.get_chunk_mesh_instances():
		var mesh := instance.mesh
		for i in mesh.get_surface_count():
			result.append(mesh.surface_get_material(i))
			result.append(mesh.surface_get_arrays(i))
	for shapes: Array in grid._chunk_colliders.values():
		for shape: CollisionShape3D in shapes:
			result.append([shape.position, (shape.shape as BoxShape3D).size, shape.get_meta("buoyant")])
	return result


## Espera a las tareas, con límite también si el hilo falla.
func _settle(manager: SettlementManager) -> void:
	manager._update()
	for i in 600:
		await get_tree().process_frame
		if manager._queue.is_empty() and manager._pending.is_empty() and manager._retiring.is_empty() \
				and manager._discarded.is_empty():
			return
	check(false, "se vacía la cola de poblados dentro del plazo")


func _measures() -> Dictionary:
	var out := {}
	for t in SettlementField.load_templates():
		var prefabs: Array = t.all_prefabs()
		for p: SettlementPrefab in prefabs:
			if p != null:
				out[p.id] = p.measure()
	return out


## El relieve inventado: GROUND m sobre el radio, subiendo hacia el este con [slope].
func _ground(dir: Vector3) -> float:
	return RADIUS + GROUND + _local(dir).x * slope


## Lo que da el grafo de densidad [density] en la dirección [dir] (como en test_trails).
func _density_at(density: VoxelGraphFunction, dir: Vector3) -> float:
	var values := []
	for with_density in [true, false]:
		var gen := VoxelGeneratorGraph.new()
		var f := gen.get_main_function()
		var x := f.create_node(VoxelGraphFunction.NODE_INPUT_X, Vector2())
		var y := f.create_node(VoxelGraphFunction.NODE_INPUT_Y, Vector2())
		var z := f.create_node(VoxelGraphFunction.NODE_INPUT_Z, Vector2())
		var sphere := f.create_node(VoxelGraphFunction.NODE_SDF_SPHERE, Vector2())
		f.set_node_default_input_by_name(sphere, "radius", RADIUS + 120.0)
		f.add_connection(x, 0, sphere, 0)
		f.add_connection(y, 0, sphere, 1)
		f.add_connection(z, 0, sphere, 2)
		var sdf := f.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2())
		if with_density:
			var fn := f.create_function_node(density, Vector2())
			f.add_connection(x, 0, fn, 0)
			f.add_connection(y, 0, fn, 1)
			f.add_connection(z, 0, fn, 2)
			var scaled := f.create_node(VoxelGraphFunction.NODE_MULTIPLY, Vector2())
			f.add_connection(fn, 0, scaled, 0)
			f.set_node_default_input(scaled, 1, 0.001)
			var sum := f.create_node(VoxelGraphFunction.NODE_ADD, Vector2())
			f.add_connection(sphere, 0, sum, 0)
			f.add_connection(scaled, 0, sum, 1)
			f.add_connection(sum, 0, sdf, 0)
		else:
			f.add_connection(sphere, 0, sdf, 0)
		gen.compile()
		var b := VoxelBuffer.new()
		b.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
		b.create(1, 1, 1)
		gen.generate_block(b, Vector3i((dir * (RADIUS + 120.0)).round()), 0)
		values.append(b.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF))
	return (values[0] - values[1]) * 1000.0


func _dir(p: Vector2) -> Vector3:
	return (origin * RADIUS + east * p.x + north * p.y).normalized()


func _local(dir: Vector3) -> Vector2:
	var p := dir / dir.dot(origin) * RADIUS
	return Vector2(p.dot(east), p.dot(north))


func _line(from: Vector2, delta: Vector2) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := int(ceil(delta.length() / 12.0))
	for i in n + 1:
		out.append(_dir(from + delta * float(i) / n))
	return out


## Las piezas de la multitud de lejos que no necesitan renderer: los clips muestreados, el sombreador con
## el paso de la pose por delante y la fusión de vértices con sus huesos.
func _check_crowd() -> void:
	CrowdClips.ensure()
	check(CrowdClips.has(&"idle") and CrowdClips.has(&"village/walk_normal") and CrowdClips.has(&"attack_vertical"),
		"la multitud tiene los clips de los aldeanos")
	check(CrowdClips.bones().size() == 65 and CrowdClips.rows().size() > 100 and (CrowdClips.rows()[0] as Array).size() == 65,
		"muestreados por filas, una pose por hueso (%d filas)" % CrowdClips.rows().size())
	var loop := CrowdClips.params(&"village/walk_normal", 2.0)
	var once := CrowdClips.params(&"attack_vertical")
	check(loop.g > 0.0 and once.g < 0.0 and loop.a > 0.0 and is_equal_approx(loop.b, CrowdClips.time),
		"un clip en bucle da sus filas en positivo y uno de una vez en negativo")
	check(CrowdClips.params(&"no_existe").r == CrowdClips.params(&"idle").r, "un clip que no está suena como el de estar de pie")

	var bodies: Array[CrowdBody] = []
	for i in 3:
		var body := CrowdBody.new()
		body.kind = "female:fur_coat" if i < 2 else "male:fur_coat"
		CrowdBody.remember("prueba:%d" % i, body)
		bodies.append(body)
	check(CrowdBody.borrow("prueba:0", "") == bodies[0] and CrowdBody.borrow("otro", "male:fur_coat") == bodies[2]
		and CrowdBody.borrow("otro", "female:fur_coat") in [bodies[0], bodies[1]] and CrowdBody.borrow("otro", "nadie") == null,
		"un vecino sin cuerpo toma el suyo o uno de su clase")
	var changed := CrowdBody.new()
	changed.kind = "male:fur_coat"
	CrowdBody.remember("prueba:0", changed)
	check(CrowdBody.borrow("x", "female:fur_coat") == bodies[1] and CrowdBody.has_kind("male:fur_coat"),
		"y si cambia el cuerpo de alguien, cambia su clase")

	var with_vertex := CrowdShader._derived("shader_type spatial;\nvoid vertex() {\n\tVERTEX.y += 1.0;\n}\n")
	var without := CrowdShader._derived("shader_type spatial;\nvoid fragment() {\n\tALBEDO = vec3(1.0);\n}\n")
	check(with_vertex != null and with_vertex.code.find("crowd_pose(CUSTOM0") < with_vertex.code.find("VERTEX.y += 1.0")
		and with_vertex.code.find("crowd_pose(CUSTOM0") > with_vertex.code.find("void vertex()"),
		"el paso de la pose va al principio del vertex() del sombreador")
	check(without != null and without.code.contains("void vertex() {") and without.code.contains("crowd_pose(CUSTOM0"),
		"y si no tenía vertex(), se le pone")
	check(CrowdShader._derived("shader_type spatial;\nrender_mode world_vertex_coords;\n") == null,
		"un sombreador en coordenadas de mundo no se convierte")
	var standard := StandardMaterial3D.new()
	standard.albedo_color = Color(0.2, 0.4, 0.6)
	standard.cull_mode = BaseMaterial3D.CULL_DISABLED
	var converted := CrowdShader.material(standard, null)
	check(converted != null and converted.shader.code.contains("cull_disabled")
		and (converted.get_shader_parameter(&"albedo") as Color).is_equal_approx(standard.albedo_color),
		"un material corriente pasa con su color y su cara doble")

	# Un triángulo con ocho pesos por vértice: se queda con los cuatro que más pesan, el mismo hueso suma,
	# y el vértice va a la pose de reposo y al espacio del modelo.
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for v in 3:
		bones.append_array([0, 1, 2, 3, 4, 5, 0, 0])
		weights.append_array([0.4, 0.2, 0.2, 0.1, 0.05, 0.05, 0.0, 0.0])
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	# Los binds 1 y 2 van al mismo hueso de la multitud (7): pesan 0,4 entre los dos.
	var bind_map := PackedInt32Array([3, 7, 7, 9, 11, 12])
	var shift := Transform3D(Basis.IDENTITY, Vector3(0, 0, 10))
	var at_rest: Array[Transform3D] = [shift, shift, shift, shift, shift, shift]
	var group := HumanMerge.Group.new()
	HumanMerge._append(group, arrays, PackedInt32Array([0, 1, 2, 2, 1, 0]), bind_map, at_rest,
		Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.01), Vector3.ZERO))
	var picked := {}
	var total := 0
	for j in 4:
		picked[group.custom_bones[j]] = group.custom_weights[j]
		total += group.custom_weights[j]
	check(group.vertex.size() == 3 and group.index.size() == 6 and group.custom_bones.size() == 12,
		"la fusión no repite los vértices que comparten los triángulos")
	check(total == 255 and picked.has(3) and picked.has(7) and picked.has(9) and not picked.has(12)
		and absi(int(picked[7]) - int(picked[3])) <= 2,
		"cada vértice lleva sus cuatro huesos de más peso, en bytes que suman uno (%s)" % str(picked))
	check(group.vertex[0].is_equal_approx(Vector3(0.01, 0.0, 0.1)),
		"y va a la pose de reposo y al espacio del modelo (%s)" % str(group.vertex[0]))
	var near := HumanMerge.Group.new()
	HumanMerge._append(near, arrays, PackedInt32Array([0, 1, 2]), bind_map, [], Transform3D.IDENTITY)
	check(near.bones.size() == 12 and is_equal_approx(near.weights[0] + near.weights[1] + near.weights[2] + near.weights[3], 1.0)
		and near.vertex[0].is_equal_approx(Vector3(1, 0, 0)),
		"la malla fundida deja el vértice donde estaba, con cuatro pesos que suman uno")

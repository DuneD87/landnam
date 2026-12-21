extends Node

## El plano de un poblado visto desde arriba, en un PNG, sin ventana: el relieve sombreado, las calles,
## cada bloque de cada construcción (el más alto de cada píxel, coloreado por material) y la muralla de
## piedra con sus portones y postigos. Sobre un relieve inventado (como test_settlements: un llano a
## GROUND m que sube hacia el este con --slope y con lomas de --bumps m), con una senda que llega desde el
## sur hasta la plaza y, con --cross, otra que cruza de este a oeste. Saca también lo que mide la muralla.
##
##   godot --headless --path . res://tools/settlement_plan_preview.tscn -- [--template=villa]
##     [--wall=stone] [--seed=3] [--slope=0.08] [--bumps=1.5] [--cross] [--scale=0.25]
##     [--out=build/settlements/plan.png]

const RADIUS := 30000.0
const GROUND := 120.0
const LAT := 40.0
const LON := 20.0

const COLORS := {
	"drystone": Color("8f8a80"), "straw": Color("c9a55a"), "weathered": Color("7d7468"),
	"stone": Color("968b79"), "wood": Color("6a492d"), "glass": Color("2e383d"), "thatch": Color("8d7749"),
	"plaster": Color("d4ccb9"), "planks": Color("594433"), "shingles": Color("73604c"), "turf": Color("4c5926"),
	"ashlar": Color("989286"), "cloth": Color("af8b70"),
}
## Los campos, por cultivo (&"" arada sin sembrar, &"fallow" en barbecho).
const CROP_COLORS := {&"barley": Color("c8b25a"), &"bean": Color("4f7a32"), &"turnip": Color("7f9a3e"),
	&"flax": Color("7a8fb8"), &"": Color("6b5236"), &"fallow": Color("74804a")}

var origin: Vector3
var east: Vector3
var north: Vector3
var slope := 0.08
var bumps := 1.5
var cross := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var kv := arg.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var template_id := StringName(args.get("template", "villa"))
	var seed := int(args.get("seed", "3"))
	slope = float(args.get("slope", "0.08"))
	bumps = float(args.get("bumps", "1.5"))
	cross = args.has("cross")
	var scale := float(args.get("scale", "0.25"))
	var out_path := str(args.get("out", "build/settlements/plan_%s_%d.png" % [template_id, seed]))

	var lat := deg_to_rad(LAT)
	var lon := deg_to_rad(LON)
	origin = Vector3(cos(lat) * cos(lon), sin(lat), -cos(lat) * sin(lon))
	east = Vector3(-sin(lon), 0.0, -cos(lon))
	north = origin.cross(east).normalized()

	var template: SettlementTemplate = null
	for t in SettlementField.load_templates():
		if t.id == template_id:
			template = t.duplicate()
	if template == null:
		push_error("no hay plantilla %s" % template_id)
		get_tree().quit(1)
		return
	if args.has("wall"):
		template.wall = StringName(args.wall)
	if args.has("count_min"):
		template.count_min = int(args.count_min)
	if args.has("streets"):
		template.streets = int(args.streets)
	if args.has("length"):
		template.street_length = float(args.length)
	# Las de todas las plantillas, como SettlementField.build.
	var measures := {}
	for t in SettlementField.load_templates():
		for p: SettlementPrefab in t.all_prefabs():
			if p != null:
				measures[p.id] = p.measure()

	var cfg := {"radius": RADIUS, "sea_radius": RADIUS + 50.0, "max_slope": 0.25, "max_step": 3.0,
		"max_grade": 0.25}
	var ground := Callable(self, "_ground")
	var road := Callable(self, "_road")
	var center := SettlementLayout.find_center({"dir": _dir(Vector2.ZERO), "into": north}, ground, cfg)
	if center.is_empty():
		push_error("no hay plaza")
		get_tree().quit(1)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	SettlementLayout.verbose = true
	var t0 := Time.get_ticks_usec()
	var plan := SettlementLayout.plan(template, center, north, measures, ground, road, cfg, rng)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	if plan.is_empty():
		push_error("la plantilla %s no cabe (semilla %d)" % [template_id, seed])
		get_tree().quit(1)
		return
	print("plano: %s, %d construcciones, %.0f ms" % [template_id, (plan.buildings as Array).size(), ms])
	var wall: Dictionary = plan.get("wall", {})
	var parts := 0
	var blocks := 0
	var beds := 0
	for b: Dictionary in plan.buildings:
		if b.has("part"):
			parts += 1
		else:
			var prefab := SettlementField.prefab(StringName(b.prefab))
			blocks += int(prefab.load_data().block_count)
			beds += prefab.beds.size()
	print("casas: %d bloques, %d lechos" % [blocks, beds])
	if StringName(wall.get("kind", &"")) == &"stone":
		print("muralla: %.0f m, %d esquinas, %d portones, %d postigos, %d obras (con el castillo), %d bloques (%d de zócalo), enterrada %.2f m, en el aire %.2f m, %d guardias, %d puntos de ronda"
			% [float(wall.length), (wall.plane as PackedVector2Array).size(), (wall.gates as Dictionary).size(),
			(wall.posterns as Dictionary).size(), parts, int(wall.stats.blocks),
			int(wall.stats.footing), float(wall.stats.buried), float(wall.stats.lifted),
			(wall.get("posts", []) as Array).size() * 2, (wall.get("patrol", PackedVector3Array()) as PackedVector3Array).size()])
	var cells := 0
	for block: Dictionary in plan.get("fields", []):
		cells += SettlementCropland.cell_count(block)
	print("campos: %d, %d celdas aradas, hasta %.0f m del centro (las casas hasta %.0f)" % [
		(plan.get("fields", []) as Array).size(), cells, float(plan.get("reach", 0.0)), float(plan.extent)])
	if plan.has("castle"):
		print("castillo: %d bloques de muralla, enterrada %.2f m" % [int(plan.castle.stats.blocks),
			float(plan.castle.stats.buried)])
	_render(plan, scale, out_path)
	get_tree().quit(0)


func _render(plan: Dictionary, scale: float, out_path: String) -> void:
	var c: Vector3 = plan.center
	var half := maxf(float(plan.extent), float(plan.get("reach", 0.0))) + 24.0
	var size := mini(ceili(half * 2.0 / scale), 4096)
	scale = half * 2.0 / size
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var top := PackedFloat32Array()
	top.resize(size * size)
	top.fill(-INF)
	var base := float(plan.ground)
	# El relieve: verde más claro en lo alto, sombreado desde el noroeste.
	for py in size:
		for px in size:
			var q := _plane_of_pixel(px, py, size, scale, half)
			var h := _ground(_dir(q)) - base
			var hx := _ground(_dir(q + Vector2(1, 0))) - base - h
			var hy := _ground(_dir(q + Vector2(0, 1))) - base - h
			var shade := clampf(0.75 + (hy - hx) * 1.5, 0.4, 1.1)
			var col := Color("5b6b3a").lerp(Color("8a8f55"), clampf(h / 20.0 + 0.5, 0.0, 1.0)) * shade
			img.set_pixel(px, py, col)
	# Los campos de labor (SettlementCropland), franja a franja, del color de su cultivo.
	for block: Dictionary in plan.get("fields", []):
		var basis: Basis = block.basis
		var o: Vector3 = block.origin
		var lx := float((block.size as Vector2i).x)
		for strip: Array in block.strips:
			var quad: Array = []
			for k: Vector2 in [Vector2(0, strip[0]), Vector2(lx, strip[0]), Vector2(lx, strip[1]), Vector2(0, strip[1])]:
				quad.append(_local((o + basis.x * k.x + basis.z * k.y).normalized()))
			_quad(img, top, quad, -1000.0, CROP_COLORS.get(StringName(strip[2]), Color("c050c0")), size, scale, half)
	# Las calles.
	for street: Dictionary in plan.get("streets", []):
		var pts: PackedVector3Array = street.points
		for i in pts.size() - 1:
			_segment(img, _local(pts[i].normalized()), _local(pts[i + 1].normalized()), float(street.width) * 0.5,
				Color("9b8466"), size, scale, half)
	# Las construcciones, bloque a bloque.
	# Las construcciones y las obras de las murallas (con su prefab hecho en memoria), bloque a bloque.
	for b: Dictionary in plan.buildings:
		var prefab := SettlementRampart.prefab(b) if b.has("part") else SettlementField.prefab(StringName(b.prefab))
		if prefab == null:
			continue
		var frame := Transform3D(b.basis, b.origin)
		_blocks(img, top, prefab.load_data(), frame, size, scale, half, base)
	var wall: Dictionary = plan.get("wall", {})
	if StringName(wall.get("kind", &"")) == &"stone":
		var gates: PackedVector3Array = wall.gate_points
		if plan.has("castle"):
			gates.append_array(plan.castle.gate_points)
		for gp: Vector3 in gates:
			_dot(img, _local(gp.normalized()), 1.2, Color("e0b030"), size, scale, half)
		for post: Dictionary in wall.get("posts", []):
			for st: Vector3 in post.stands:
				_dot(img, _local(st.normalized()), 0.6, Color("d03020"), size, scale, half)
		for p: Vector3 in wall.get("patrol", PackedVector3Array()):
			_dot(img, _local(p.normalized()), 0.4, Color("3050d0"), size, scale, half)
	elif not wall.is_empty():
		var pts: PackedVector3Array = wall.points
		for j in pts.size():
			var col := Color("5e4630") if wall.open[j] == 0 else Color("e0b030")
			if wall.open[j] != 2:
				_segment(img, _local(pts[j].normalized()), _local(pts[(j + 1) % pts.size()].normalized()), 0.3,
					col, size, scale, half)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_path.get_base_dir()))
	img.save_png("res://" + out_path)
	print("png: ", ProjectSettings.globalize_path("res://" + out_path))


## Cada bloque de [data] puesto en [frame] (marco del terreno), el más alto de cada píxel, con su color
## de material sombreado por la altura.
func _blocks(img: Image, top: PackedFloat32Array, data: Dictionary, frame: Transform3D, size: int, scale: float,
		half: float, base: float) -> void:
	for grid: Dictionary in data.get("grids", []):
		var cell := float(grid.get("cell_size", 1.0))
		for key: String in (grid.get("blocks", {}) as Dictionary):
			var at: Variant = GridBlueprint.parse_cell(key)
			if at == null:
				continue
			var cc: Vector3i = at
			var info: Dictionary = grid.blocks[key]
			var col: Color = COLORS.get(str(info.get("material_id", "")), Color("c050c0"))
			var corners: Array[Vector2] = []
			var height := 0.0
			for k in 4:
				var o := Vector3(cc.x + (k % 2), cc.y + 1, cc.z + (k / 2)) * cell
				var p := frame * o
				height = p.length() - base
				corners.append(_local(p.normalized()))
			col = col * clampf(0.75 + height * 0.02, 0.6, 1.25)
			_quad(img, top, [corners[0], corners[1], corners[3], corners[2]], height, col, size, scale, half)


func _quad(img: Image, top: PackedFloat32Array, quad: Array, height: float, col: Color, size: int, scale: float,
		half: float) -> void:
	var poly := PackedVector2Array()
	var lo := Vector2(INF, INF)
	var hi := -lo
	for q: Vector2 in quad:
		var px := _pixel(q, size, scale, half)
		poly.append(px)
		lo = lo.min(px)
		hi = hi.max(px)
	for py in range(maxi(0, floori(lo.y)), mini(size, ceili(hi.y) + 1)):
		for px in range(maxi(0, floori(lo.x)), mini(size, ceili(hi.x) + 1)):
			if Geometry2D.is_point_in_polygon(Vector2(px + 0.5, py + 0.5), poly) and height >= top[py * size + px]:
				top[py * size + px] = height
				img.set_pixel(px, py, col)


func _segment(img: Image, a: Vector2, b: Vector2, w: float, col: Color, size: int, scale: float, half: float) -> void:
	var n := (b - a).normalized().orthogonal() * w
	var poly := PackedVector2Array()
	for q in [a + n, b + n, b - n, a - n]:
		poly.append(_pixel(q, size, scale, half))
	var lo := poly[0]
	var hi := poly[0]
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	for py in range(maxi(0, floori(lo.y)), mini(size, ceili(hi.y) + 1)):
		for px in range(maxi(0, floori(lo.x)), mini(size, ceili(hi.x) + 1)):
			if Geometry2D.is_point_in_polygon(Vector2(px + 0.5, py + 0.5), poly):
				img.set_pixel(px, py, col)


func _dot(img: Image, q: Vector2, r: float, col: Color, size: int, scale: float, half: float) -> void:
	var p := _pixel(q, size, scale, half)
	var rp := r / scale
	for py in range(maxi(0, floori(p.y - rp)), mini(size, ceili(p.y + rp) + 1)):
		for px in range(maxi(0, floori(p.x - rp)), mini(size, ceili(p.x + rp) + 1)):
			if Vector2(px, py).distance_to(p) <= rp:
				img.set_pixel(px, py, col)


## Píxel de [q] (m: x al este, y al norte desde el centro de la imagen); el norte arriba.
func _pixel(q: Vector2, size: int, scale: float, half: float) -> Vector2:
	return Vector2((q.x + half) / scale, (half - q.y) / scale)


func _plane_of_pixel(px: int, py: int, size: int, scale: float, half: float) -> Vector2:
	return Vector2((px + 0.5) * scale - half, half - (py + 0.5) * scale)


## El relieve inventado: GROUND m sobre el radio, subiendo hacia el este con [slope], con lomas de
## [bumps] m.
func _ground(dir: Vector3) -> float:
	var p := _local(dir)
	var lumps := bumps * (sin(p.x / 23.0 + 1.3) * cos(p.y / 31.0) + 0.5 * sin((p.x + p.y) / 11.0))
	return RADIUS + GROUND + p.x * slope + lumps


## La senda: llega por el sur hasta el centro y, con --cross, otra de este a oeste a 30 m al norte.
func _road(dir: Vector3) -> float:
	var p := _local(dir)
	var d := absf(p.x) if p.y < 0.0 else p.length()
	if cross:
		d = minf(d, absf(p.y - 30.0))
	return d


func _dir(p: Vector2) -> Vector3:
	return (origin * RADIUS + east * p.x + north * p.y).normalized()


func _local(dir: Vector3) -> Vector2:
	var p := dir / dir.dot(origin) * RADIUS
	return Vector2(p.dot(east), p.dot(north))

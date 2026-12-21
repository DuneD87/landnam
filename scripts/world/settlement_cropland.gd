class_name SettlementCropland extends RefCounted

## Los campos de labor de alrededor de los poblados. De adorno: no se cosechan, no se aran ni se
## guardan; crecen con la estación. Los traza plan() con el resto del poblado (SettlementLayout.plan) y
## los pone SettlementManager con la cerca (CropField en modo decor: la tierra arada la pinta el terreno,
## Farmland, y las matas son las del sotobosque, como en los campos del jugador).
##
## Cada campo es un bloque de labor de hasta SPAN × SPAN celdas de 1 m (lo que da de sí un CropField), en
## la corona de BELT m que empieza a GAP m de lo más lejano del poblado (casas, cerca o muralla, corrales),
## fuera de las calles y de las sendas. El lado largo sigue las curvas de nivel y el bloque no sube más de
## MAX_RISE m de punta a punta (el terreno pinta los surcos a menos de 3 m del plano del campo). Va partido
## en franjas a lo largo de los surcos, de STRIP celdas, cada una con su cultivo (CROPS: también las hay en
## barbecho, sin arar, y aradas sin sembrar), y una linde de hierba entre ellas. Ver docs/settlements.md.

const SPAN := CropField.SPAN
## Lo que se aparta de lo más lejano del poblado y lo ancho de la corona donde caben los campos (m).
const GAP := 6.0
const BELT := 40.0
## Entre dos campos (m).
const BETWEEN := 2.0
## Hasta las sendas (distancia al eje) y hasta el borde de las calles (m).
const TRAIL_GAP := 6.0
const STREET_GAP := 3.0
## Los tamaños que se prueban (celdas: a lo largo de los surcos × de través), del mayor al menor.
const SIZES: Array[Vector2i] = [Vector2i(32, 32), Vector2i(32, 24), Vector2i(28, 20), Vector2i(24, 16), Vector2i(20, 12)]
## Lo más que sube el suelo dentro de un campo (m) y lo que se deja para el error de la pendiente medida.
const MAX_RISE := 4.5
const RISE_MARGIN := 0.75
## La rejilla del suelo que se guarda de cada campo (m entre nodos: 4 × 4 en uno de 32 m) y lo que se
## aparta del centro para medir la pendiente. De cerca, CropField vuelve a medir el suelo de verdad.
const STEP := 10.0
const PROBE := 8.0
## Las comprobaciones de sendas y calles, cada tanto (m).
const CHECK_STEP := 4.0
## Intentos por campo.
const TRIES := 12
## El ancho de una franja (celdas) y el de la linde (filas sin arar) entre dos.
const STRIP := Vector2i(5, 10)
const BALK := 1
## Lo que se siembra en cada franja: [cultivo, peso]. &"" arada y sin sembrar; FALLOW, en barbecho (sin arar).
const FALLOW := &"fallow"
const CROPS := [[Crops.BARLEY, 0.34], [Crops.BEAN, 0.18], [Crops.TURNIP, 0.14], [Crops.FLAX, 0.14],
	[&"", 0.10], [FALLOW, 0.10]]
## El año del campo, en fase del año local (0 el equinoccio de primavera, Seasons.local_phase): cuándo se
## siembra, cuándo está granado y cuándo se siega (luego queda la tierra arada hasta la siembra).
const CALENDAR := {
	Crops.BARLEY: [0.0, 0.30, 0.42],
	Crops.BEAN: [0.02, 0.27, 0.40],
	Crops.FLAX: [0.04, 0.30, 0.42],
	Crops.TURNIP: [0.12, 0.40, 0.62],
}
## Lo que se adelanta o se retrasa cada campo (fase del año), para que no vayan todos a la par.
const LAG := 0.04
## Por debajo de esta fuerza de las estaciones (Seasons.strength, 0 en el ecuador) cada franja se queda
## como la dejó el sorteo (su "fixed").
const SEASONLESS := 0.35

## Con SettlementLayout.verbose: por qué se descarta cada intento (motivo -> veces).
static var reasons := {}


## Los campos del poblado [out] (el plano de SettlementLayout, ya con sus casas, su cerca y sus calles)
## de la plantilla [template]: out.fields = [{"origin" (la esquina de la celda 0, 0 en el marco del
## terreno), "basis" (X a lo largo de los surcos, Y la vertical, Z de través), "size" (celdas),
## "heights" (el suelo sobre el plano del campo en una rejilla "grid" de nodos), "strips" ([fila de
## inicio, de fin, cultivo, lo crecido sin estaciones]), "phase" (su adelanto en el año)}] y
## out.reach (m del centro a lo más lejano de los campos). Sin campos en la plantilla no toca nada.
static func plan(out: Dictionary, template: SettlementTemplate, c: Vector3, right: Vector3, fwd: Vector3,
		ground: Callable, trail_distance: Callable, cfg: Dictionary, rng: RandomNumberGenerator) -> void:
	var count := rng.randi_range(template.fields.x, template.fields.y)
	if count <= 0:
		return
	var radius := float(cfg.radius)
	var inner := _inner(out, c, right, fwd, radius) + GAP
	var outer := inner + BELT
	var streets: Array = []
	for street: Dictionary in out.get("streets", []):
		var half := float(street.width) * 0.5 + STREET_GAP
		var pts: PackedVector3Array = street.points
		for i in pts.size() - 1:
			streets.append([plane_of(pts[i], c, right, fwd, radius), plane_of(pts[i + 1], c, right, fwd, radius), half])
	var blocks: Array = []
	var rects: Array = []
	var reach := 0.0
	var turn := rng.randf() * TAU
	for attempt in count * TRIES:
		if blocks.size() >= count:
			break
		# Repartidos alrededor (ángulo de oro), cada vez algo más afuera si no caben.
		var theta := turn + attempt * 2.39996 + rng.randf_range(-0.15, 0.15)
		var radial := Vector2(sin(theta), cos(theta))
		var start := inner + rng.randf() * 6.0 + float(attempt / (count * 4)) * 4.0
		var block := _try(radial, start, outer, c, right, fwd, ground, trail_distance, streets, rects, cfg, rng)
		if block.is_empty():
			continue
		rects.append(block.rect)
		for q: Vector2 in block.rect:
			reach = maxf(reach, q.length())
		block.erase("rect")
		blocks.append(block)
	if SettlementLayout.verbose:
		SettlementLayout._why("campos: %d de %d, descartes %s" % [blocks.size(), count, reasons])
		reasons.clear()
	if not blocks.is_empty():
		out.fields = blocks
		out.reach = reach


## Un campo a [start] m del centro hacia [radial], o {} si no cabe.
static func _try(radial: Vector2, start: float, outer: float, c: Vector3, right: Vector3, fwd: Vector3,
		ground: Callable, trail_distance: Callable, streets: Array, rects: Array, cfg: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var radius := float(cfg.radius)
	var sea := float(cfg.sea_radius) + 1.0
	# La pendiente donde caería, con cinco lecturas.
	var mid := radial * (start + 12.0)
	var h := PackedFloat32Array()
	for q: Vector2 in [Vector2.ZERO, Vector2(PROBE, 0), Vector2(-PROBE, 0), Vector2(0, PROBE), Vector2(0, -PROBE)]:
		var g: float = ground.call(SettlementLayout._at(c, right, fwd, mid.x + q.x, mid.y + q.y, radius))
		if is_nan(g) or g < sea:
			return _reject("suelo")
		h.append(g)
	var grad := Vector2(h[1] - h[2], h[3] - h[4]) / (2.0 * PROBE)
	# El lado largo (los surcos) por la curva de nivel; en llano, alrededor del poblado.
	var along := Vector2(-radial.y, radial.x)
	if grad.length() > 0.02:
		along = Vector2(-grad.y, grad.x).normalized()
	along = along.rotated(rng.randf_range(-0.12, 0.12))
	var across := Vector2(-along.y, along.x)
	# El mayor que no suba de más y que quepa en la corona (de su lado más cercano, a [start] m del centro,
	# hacia fuera).
	var size := Vector2i.ZERO
	var half_radial := 0.0
	var steep := false
	for s in SIZES:
		if absf(grad.dot(along)) * s.x + absf(grad.dot(across)) * s.y > MAX_RISE - RISE_MARGIN:
			steep = true
			continue
		half_radial = (absf(along.dot(radial)) * s.x + absf(across.dot(radial)) * s.y) * 0.5
		if start + half_radial * 2.0 <= outer:
			size = s
			break
	if size == Vector2i.ZERO:
		return _reject("pendiente" if steep else "corona")
	var lx := float(size.x)
	var lz := float(size.y)
	var pc := radial * (start + half_radial)
	var rect: Array[Vector2] = [pc - along * lx * 0.5 - across * lz * 0.5, pc + along * lx * 0.5 - across * lz * 0.5,
		pc + along * lx * 0.5 + across * lz * 0.5, pc - along * lx * 0.5 + across * lz * 0.5]
	for other: Array in rects:
		if SettlementLayout._overlap(rect, other, BETWEEN):
			return _reject("otro campo")
	var nx := ceili(lx / CHECK_STEP) + 1
	var nz := ceili(lz / CHECK_STEP) + 1
	for i in nx:
		for j in nz:
			var q: Vector2 = rect[0] + along * lx * i / (nx - 1) + across * lz * j / (nz - 1)
			if trail_distance.call(SettlementLayout._at(c, right, fwd, q.x, q.y, radius)) < TRAIL_GAP:
				return _reject("senda")
			for street: Array in streets:
				if Geometry2D.get_closest_point_to_segment(q, street[0], street[1]).distance_to(q) < float(street[2]):
					return _reject("calle")

	# El marco del campo: la vertical en su centro, X a lo largo de los surcos.
	var up := SettlementLayout._at(c, right, fwd, pc.x, pc.y, radius)
	var ax := (right * along.x + fwd * along.y).slide(up).normalized()
	var az := ax.cross(up)
	# Z de través, hacia donde cae across (si no, se le da la vuelta a la esquina de partida).
	var corner2 := pc - along * lx * 0.5 - across * lz * 0.5
	if az.dot(right * across.x + fwd * across.y) < 0.0:
		corner2 = pc - along * lx * 0.5 + across * lz * 0.5
	var gx := ceili(lx / STEP) + 1
	var gz := ceili(lz / STEP) + 1
	var center_g := float(h[0])
	var base := up * center_g
	var corner3 := base + (right * (corner2.x - pc.x) + fwd * (corner2.y - pc.y)).slide(up)
	var heights := PackedFloat32Array()
	var low := INF
	var high := -INF
	for j in gz:
		for i in gx:
			var p := corner3 + ax * lx * i / (gx - 1) + az * lz * j / (gz - 1)
			var d := p.normalized()
			var g: float = ground.call(d)
			if is_nan(g) or g < sea:
				return _reject("suelo")
			var y := (d * g - corner3).dot(up)
			heights.append(y)
			low = minf(low, y)
			high = maxf(high, y)
	if high - low > MAX_RISE:
		return _reject("desnivel")
	# El plano del campo a media altura de su suelo.
	var lift := (low + high) * 0.5
	for k in heights.size():
		heights[k] -= lift
	return {"origin": corner3 + up * lift, "basis": Basis(ax, up, az), "size": size, "heights": heights,
		"grid": Vector2i(gx, gz), "strips": _strips(size.y, rng), "phase": rng.randf_range(-LAG, LAG), "rect": rect}


static func _reject(reason: String) -> Dictionary:
	if SettlementLayout.verbose:
		reasons[reason] = int(reasons.get(reason, 0)) + 1
	return {}


## Las franjas de un campo de [rows] filas: [[desde, hasta (sin incluir), cultivo, lo crecido sin estaciones]].
static func _strips(rows: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var z := 0
	var last := &"-"
	while z < rows:
		var width := rng.randi_range(STRIP.x, STRIP.y)
		if rows - (z + width) < STRIP.x:
			width = rows - z
		var crop := _pick(rng)
		if crop == last:
			crop = _pick(rng)
		last = crop
		out.append([z, z + width, crop, rng.randf_range(0.3, 1.0)])
		z += width + BALK
	return out


static func _pick(rng: RandomNumberGenerator) -> StringName:
	var total := 0.0
	for entry: Array in CROPS:
		total += float(entry[1])
	var roll := rng.randf() * total
	for entry: Array in CROPS:
		roll -= float(entry[1])
		if roll < 0.0:
			return entry[0]
	return Crops.BARLEY


## Lo más lejano del poblado [out] (m del centro, en su plano): su extent, la cerca y los corrales.
static func _inner(out: Dictionary, c: Vector3, right: Vector3, fwd: Vector3, radius: float) -> float:
	var far := float(out.get("extent", 0.0))
	var wall: Dictionary = out.get("wall", {})
	for p: Vector3 in wall.get("points", PackedVector3Array()):
		far = maxf(far, plane_of(p, c, right, fwd, radius).length())
	for b: Dictionary in out.get("buildings", []):
		for prop: Dictionary in b.get("props", []):
			for p: Vector3 in prop.get("outline", PackedVector3Array()):
				far = maxf(far, plane_of(p, c, right, fwd, radius).length())
	return far


## [p] (marco del terreno) en el plano del poblado de centro [c] (m hacia [right] y hacia [fwd]).
static func plane_of(p: Vector3, c: Vector3, right: Vector3, fwd: Vector3, radius: float) -> Vector2:
	var d := p.normalized()
	var facing := maxf(d.dot(c), 1.0e-6)
	return Vector2(d.dot(right), d.dot(fwd)) * radius / facing


## Las celdas de CropField del campo [block] (de plan), sin sembrar: cada una con su altura ("y" y "h",
## de la rejilla del suelo), su cultivo del plano ("plan") y lo crecido sin estaciones ("fixed"). Las franjas
## en barbecho no llevan celdas. Por tandas: las [count] desde la [from] (en el orden de las franjas), en [into].
static func cells_of(block: Dictionary, from := 0, count := 1 << 30, into := {}) -> Dictionary:
	var size: Vector2i = block.size
	var grid: Vector2i = block.grid
	var heights: PackedFloat32Array = block.heights
	var span := Vector2(size)
	var rows := PackedInt32Array()
	var plan_of: Array = []
	for strip: Array in block.strips:
		if StringName(strip[2]) == FALLOW:
			continue
		for z in range(int(strip[0]), int(strip[1])):
			rows.append(z)
			plan_of.append(strip)
	var total := rows.size() * size.x
	for k in range(from, mini(from + count, total)):
		var z := rows[k / size.x]
		var x := k % size.x
		var h: Array = []
		var sum := 0.0
		for s: Vector2 in CropField.SAMPLES:
			var y := SettlementLayout._bilinear(heights, grid.x, grid.y, Vector2(x + s.x, z + s.y), span)
			h.append(y)
			sum += y
		var strip: Array = plan_of[k / size.x]
		into[Vector2i(x, z)] = {"y": sum / h.size(), "h": h, "crop": &"", "growth": 0.0, "water": 0.0,
			"dry": 0.0, "plan": StringName(strip[2]), "fixed": float(strip[3])}
	return into


## Cuántas celdas tiene el campo [block] (las de cells_of).
static func cell_count(block: Dictionary) -> int:
	var rows := 0
	for strip: Array in block.strips:
		if StringName(strip[2]) != FALLOW:
			rows += int(strip[1]) - int(strip[0])
	return rows * (block.size as Vector2i).x


## Lo crecido de [crop] en un campo de adelanto [phase] en [local] (respecto al centro del planeta) con
## la fecha de ahora: 0..1, o -1 si toca la tierra arada sin nada (antes de la siembra o ya segado).
## Sin estaciones (herramientas, el ecuador) da [fixed].
static func stage(crop: StringName, phase: float, local: Vector3, fixed: float) -> float:
	if not CALENDAR.has(crop):
		return -1.0
	if not Seasons.enabled or Seasons.strength(local) < SEASONLESS:
		return fixed
	var p := fposmod(Seasons.local_phase(local, Seasons.year_phase) - phase, 1.0)
	var when: Array = CALENDAR[crop]
	if p < float(when[0]) or p >= float(when[2]):
		return -1.0
	return clampf((p - float(when[0])) / (float(when[1]) - float(when[0])), 0.0, 1.0)

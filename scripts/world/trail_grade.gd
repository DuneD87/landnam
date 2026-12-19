class_name TrailGrade extends RefCounted

## La rasante de las sendas del mundo: a lo largo de cada trazo, la cota que lleva la senda, con la
## pendiente limitada a grade_limit cortando los bultos y rellenando los hoyos. El grafo del terreno
## (trail_carve.tres) deja la senda plana de lado a lado a esa cota y le pone taludes a los lados (ver
## tools/build_trail_carve.gd); TrailField la rasteriza en el juego "grade".
##
## Sobre el suelo del generador ya con los ríos tallados y sin cuevas (el que hornea el trazado), leído
## en cada punto del trazo (cada 12 m) con SettlementField.GroundProbe, en hilos:
##  1. Se suaviza el suelo a lo largo (grade_smooth): de la rasante no se esperan escalones de 12 m.
##  2. Dos envolventes con la pendiente limitada: la más alta que no pasa del suelo (solo corta) y la
##     más baja que no baja de él (solo rellena). La rasante es su media (grade_fill pesa el relleno):
##     corta los bultos y rellena los hoyos a partes iguales, y sigue sin pasar de grade_limit.
##  3. El corte no pasa de grade_max_cut m del suelo suavizado, ni el relleno de grade_max_fill (menos:
##     un terraplén alto en un llano es una muralla): donde haría falta más
##     (una ladera que no cabe en la pendiente) la senda sube más empinada antes que abrir una zanja.
##  4. Cerca de un río la rasante solo corta: no pasa de un techo que es el suelo sin suavizar a menos
##     de grade_river_near m del cauce y se va soltando hasta grade_river_far, con la pendiente
##     limitada a grade_limit desde él. El vado baja al lecho por una rampa cortada en la orilla y no
##     se rellena el cauce; en la orilla la rasante no baja del nivel del agua (sin zanjas secas junto
##     al río).
##  5. Los extremos sueltos (los que no acaban en otro trazo) se llevan al suelo con una rampa como las
##     de los cruces: la explanación no se corta en seco donde acaba la senda.
##  6. Los cruces: donde dos trazos se tocan (el que llega acaba sobre el que pasa de largo; dos que
##     pasan de largo se cortan) el segundo se lleva a la cota del primero con una rampa a lo largo de
##     sus dos lados, para que la senda no haga escalón al cambiar de capa.

const _CONTACT := 1.5
## Lo mínimo que mide la rampa de un cruce a cada lado (m).
const _PIN_RAMP := 40.0
const _PIN_ROUNDS := 3


## Si [cfg] (trail_settings) pide rasante.
static func enabled(cfg: Dictionary) -> bool:
	return float(cfg.get("grade_limit", 0.0)) > 0.0


## La rasante de cada trazo de [strokes] (direcciones unitarias) con el suelo de [generator] en un
## planeta de [radius] con el mar a [sea_radius]. [rivers]: Planet.get_river_network() ({} sin ríos).
## {"h": Array de PackedFloat32Array (m sobre el radio, uno por punto), "w": ídem (el peso de la
## rasante, de 0 a 1), "stats": {...}}.
static func profiles(strokes: Array[PackedVector3Array], generator: VoxelGenerator, radius: float,
		sea_radius: float, rivers: Dictionary, cfg: Dictionary) -> Dictionary:
	var hs: Array = []
	var ws: Array = []
	hs.resize(strokes.size())
	ws.resize(strokes.size())
	var lock := Mutex.new()
	var lower := sea_radius - 40.0
	var upper := radius + 4000.0
	var gs: Array = []
	gs.resize(strokes.size())
	var task := WorkerThreadPool.add_group_task(func(k: int) -> void:
		var probe := SettlementField.GroundProbe.new(generator, lower, upper)
		var ground := PackedFloat32Array()
		var line := strokes[k]
		ground.resize(line.size())
		for i in line.size():
			ground[i] = probe.radius_at(line[i]) - radius
		var out := profile(line, ground, radius, sea_radius - radius, rivers, cfg)
		lock.lock()
		hs[k] = out.h
		ws[k] = out.w
		gs[k] = ground
		lock.unlock()
	, strokes.size(), -1, true, "trail grade")
	WorkerThreadPool.wait_for_group_task_completion(task)
	var contacts := pin_crossings(strokes, hs, radius, cfg, gs)
	var steep := 0
	var points := 0
	var limit := float(cfg.get("grade_limit", 0.12))
	for k in strokes.size():
		var line := strokes[k]
		var h: PackedFloat32Array = hs[k]
		var w: PackedFloat32Array = ws[k]
		for i in range(1, line.size()):
			var run := line[i].distance_to(line[i - 1]) * radius
			if run > 1.0 and w[i] > 0.5 and absf(h[i] - h[i - 1]) > (limit + 0.02) * run:
				steep += 1
		points += line.size()
	return {"h": hs, "w": ws, "g": gs, "stats": {"contacts": contacts, "steep": steep, "points": points}}


## Las celdas de la rejilla de trazado ([size], la de TrailNetwork) donde la rasante [grade] (de
## profiles) no cabe: corta o rellena más de grade_reroute_depth m sobre el suelo sin suavizar (un
## risco que el relieve de 92 m no ve; el grafo no llega a juntar un corte así con el terreno antes de
## grade_reach) o sube a más del doble de grade_limit. {celda: true}.
static func trouble_cells(strokes: Array[PackedVector3Array], grade: Dictionary, size: Vector2i,
		radius: float, cfg: Dictionary) -> Dictionary:
	var depth := float(cfg.get("grade_reroute_depth", 12.0))
	var steep := 2.0 * float(cfg.get("grade_limit", 0.12))
	var out := {}
	for k in strokes.size():
		var line := strokes[k]
		var h: PackedFloat32Array = grade.h[k]
		var w: PackedFloat32Array = grade.w[k]
		var g: PackedFloat32Array = grade.g[k]
		for i in line.size():
			if w[i] < 0.5:
				continue
			var bad := not is_nan(g[i]) and absf(g[i] - h[i]) > depth
			if not bad and i > 0 and w[i - 1] >= 0.5:
				var run := line[i].distance_to(line[i - 1]) * radius
				bad = run > 1.0 and absf(h[i] - h[i - 1]) > steep * run
			if bad:
				var c := TrailNetwork.cell_of(line[i], size.x, size.y)
				out[c.y * size.x + c.x] = true
	return out


## La rasante de un trazo: [line] (direcciones unitarias) con el suelo [ground] en cada punto (m sobre
## el radio, NAN donde no se encontró) y el mar a [sea_height] m. {"h", "w"} (PackedFloat32Array).
static func profile(line: PackedVector3Array, ground: PackedFloat32Array, radius: float, sea_height: float,
		rivers: Dictionary, cfg: Dictionary) -> Dictionary:
	var n := line.size()
	var limit := float(cfg.get("grade_limit", 0.12))
	var max_cut := float(cfg.get("grade_max_cut", 5.0))
	var max_fill := float(cfg.get("grade_max_fill", max_cut))
	var fill := float(cfg.get("grade_fill", 0.5))
	var near := float(cfg.get("grade_river_near", 15.0))
	var far := float(cfg.get("grade_river_far", 50.0))
	var w := PackedFloat32Array()
	w.resize(n)
	w.fill(1.0)
	# Sin suelo (no debería pasar sobre tierra): el del vecino y sin rasante.
	var g := ground.duplicate()
	var last := NAN
	for i in n:
		if is_nan(g[i]) or g[i] < sea_height + 0.5:
			w[i] = 0.0
			g[i] = last
		else:
			last = g[i]
	last = NAN
	for i in range(n - 1, -1, -1):
		if is_nan(g[i]):
			g[i] = last
		else:
			last = g[i]
	if is_nan(last):
		g.fill(0.0)
		w.fill(0.0)
		return {"h": g, "w": w}

	var step := PackedFloat32Array()
	step.resize(n)
	for i in range(1, n):
		step[i] = line[i].distance_to(line[i - 1]) * radius
	var smooth := _smooth(g, step, float(cfg.get("grade_smooth", 20.0)))
	# Envolventes de pendiente limitada: la más alta por debajo (corta) y la más baja por encima (rellena).
	var below := smooth.duplicate()
	var above := smooth.duplicate()
	for i in range(1, n):
		below[i] = minf(below[i], below[i - 1] + limit * step[i])
		above[i] = maxf(above[i], above[i - 1] - limit * step[i])
	for i in range(n - 2, -1, -1):
		below[i] = minf(below[i], below[i + 1] + limit * step[i + 1])
		above[i] = maxf(above[i], above[i + 1] - limit * step[i + 1])
	var h := PackedFloat32Array()
	h.resize(n)
	var capped := false
	for i in n:
		var level := lerpf(below[i], above[i], fill)
		if level - smooth[i] < -max_cut or level - smooth[i] > max_fill:
			capped = true
		h[i] = smooth[i] + clampf(level - smooth[i], -max_cut, max_fill)
	# Los codos que deja el tope de corte, redondeados.
	if capped:
		h = _smooth(h, step, 12.0)
	if not rivers.is_empty():
		_ford(h, g, line, step, sea_height, rivers, near, far, limit, max_cut)
	return {"h": h, "w": w}


## La rasante [h] junto a los ríos: solo corta. Techo en el suelo [g] (sin suavizar) a menos de [near]
## m del cauce, que se suelta hasta [far] (2 · [max_cut] m más arriba), propagado con la pendiente
## [limit]; en la orilla, sobre el agua, no baja del nivel del río.
static func _ford(h: PackedFloat32Array, g: PackedFloat32Array, line: PackedVector3Array,
		step: PackedFloat32Array, sea_height: float, rivers: Dictionary, near: float, far: float,
		limit: float, max_cut: float) -> void:
	var n := h.size()
	var dist := PackedFloat32Array()
	dist.resize(n)
	var any := false
	for i in n:
		dist[i] = RiverField.distance_at(rivers, line[i])
		any = any or dist[i] < far
	if not any:
		return
	var ceiling := PackedFloat32Array()
	ceiling.resize(n)
	for i in n:
		ceiling[i] = INF if dist[i] >= far else g[i] + 2.0 * max_cut * smoothstep(near, far, dist[i])
	for i in range(1, n):
		ceiling[i] = minf(ceiling[i], ceiling[i - 1] + limit * step[i])
	for i in range(n - 2, -1, -1):
		ceiling[i] = minf(ceiling[i], ceiling[i + 1] + limit * step[i + 1])
	for i in n:
		h[i] = minf(h[i], ceiling[i])
		if dist[i] < far:
			var water := sea_height + RiverField.level_at(rivers, line[i])
			if g[i] > water:
				h[i] = maxf(h[i], minf(water + 0.2, g[i]))


## [values] suavizado a lo largo con una gaussiana de [sigma] m (pasadas de vecinos a 1/4 y el punto
## a 1/2, que suman paso²/2 a la varianza cada una). Los extremos se quedan.
static func _smooth(values: PackedFloat32Array, step: PackedFloat32Array, sigma: float) -> PackedFloat32Array:
	var n := values.size()
	if n < 3 or sigma <= 0.0:
		return values.duplicate()
	var mean := 0.0
	for i in range(1, n):
		mean += step[i]
	mean = maxf(mean / (n - 1), 1.0)
	var passes := int(ceil(2.0 * sigma * sigma / (mean * mean)))
	var out := values.duplicate()
	for pass_ in passes:
		var prev := out.duplicate()
		for i in range(1, n - 1):
			out[i] = (prev[i - 1] + prev[i] * 2.0 + prev[i + 1]) * 0.25
	return out


## Lleva a una sola cota los trazos de [strokes] que se tocan, cambiando [hs] (la rasante de cada uno).
## En cada contacto manda el trazo que pasa por él: si uno acaba allí, se acomoda él; si pasan los dos,
## el de índice más alto. El que se acomoda recibe una rampa a cada lado del contacto, de _PIN_RAMP m
## o lo que haga falta para no pasar de media grade_limit de más. Devuelve cuántos contactos hubo.
static func pin_crossings(strokes: Array[PackedVector3Array], hs: Array, radius: float, cfg: Dictionary,
		grounds: Array = []) -> int:
	var contacts := find_contacts(strokes, radius)
	var limit := float(cfg.get("grade_limit", 0.12))
	var arcs: Array = []
	for line in strokes:
		var arc := PackedFloat32Array([0.0])
		for i in range(1, line.size()):
			arc.append(arc[i - 1] + line[i].distance_to(line[i - 1]) * radius)
		arcs.append(arc)
	if not grounds.is_empty():
		_pin_free_ends(strokes, hs, arcs, grounds, contacts, limit)
	for round_ in _PIN_ROUNDS:
		var shifts: Array = []
		for c: Dictionary in contacts:
			var slave: int = c.slave
			var master: int = c.master
			var target := _at(hs[master], arcs[master], float(c.master_arc))
			var here := _at(hs[slave], arcs[slave], float(c.slave_arc))
			if absf(target - here) > 0.01:
				shifts.append([slave, float(c.slave_arc), target - here])
		if shifts.is_empty():
			break
		for s: Array in shifts:
			var h: PackedFloat32Array = hs[s[0]]
			var arc: PackedFloat32Array = arcs[s[0]]
			var delta: float = s[2]
			var ramp := maxf(_PIN_RAMP, absf(delta) / (0.5 * limit))
			for i in h.size():
				var t := 1.0 - absf(arc[i] - float(s[1])) / ramp
				if t > 0.0:
					h[i] += delta * t
			hs[s[0]] = h
	return contacts.size()


## Lleva al suelo [grounds] los extremos de los trazos que no tocan otro (ningún contacto de
## [contacts] a menos de 2 m del extremo), con la misma rampa que los cruces.
static func _pin_free_ends(strokes: Array[PackedVector3Array], hs: Array, arcs: Array, grounds: Array,
		contacts: Array, limit: float) -> void:
	var tied := {}
	for c: Dictionary in contacts:
		for side in [["slave", "slave_arc"], ["master", "master_arc"]]:
			var k: int = c[side[0]]
			var at: float = c[side[1]]
			var total: float = arcs[k][arcs[k].size() - 1]
			if at < 2.0:
				tied[Vector2i(k, 0)] = true
			if at > total - 2.0:
				tied[Vector2i(k, 1)] = true
	for k in strokes.size():
		var h: PackedFloat32Array = hs[k]
		var g: PackedFloat32Array = grounds[k]
		var arc: PackedFloat32Array = arcs[k]
		var n := h.size()
		if n < 2 or g.size() != n:
			continue
		for end in 2:
			var i := 0 if end == 0 else n - 1
			if tied.has(Vector2i(k, end)) or is_nan(g[i]):
				continue
			var delta := g[i] - h[i]
			if absf(delta) < 0.01:
				continue
			var ramp := maxf(_PIN_RAMP, absf(delta) / (0.5 * limit))
			for j in n:
				var t := 1.0 - absf(arc[j] - arc[i]) / ramp
				if t > 0.0:
					h[j] += delta * t
		hs[k] = h


## Los contactos entre trazos: [{"slave", "slave_arc", "master", "master_arc"}] (índices de trazo y m
## a lo largo de cada uno). Dos tramos de trazos distintos se tocan a menos de _CONTACT m.
static func find_contacts(strokes: Array[PackedVector3Array], radius: float) -> Array:
	var cell := 40.0 / radius
	var grid := {}
	for s in strokes.size():
		var line := strokes[s]
		for i in line.size() - 1:
			var lo := Vector3i(((line[i].min(line[i + 1])) / cell).floor())
			var hi := Vector3i(((line[i].max(line[i + 1])) / cell).floor())
			for x in range(lo.x, hi.x + 1):
				for y in range(lo.y, hi.y + 1):
					for z in range(lo.z, hi.z + 1):
						var key := Vector3i(x, y, z)
						if not grid.has(key):
							grid[key] = []
						grid[key].append(Vector2i(s, i))
	var arcs: Array = []
	for line in strokes:
		var arc := PackedFloat32Array([0.0])
		for i in range(1, line.size()):
			arc.append(arc[i - 1] + line[i].distance_to(line[i - 1]) * radius)
		arcs.append(arc)
	# Por pareja de trazos y zona (cada 60 m del primero), el contacto más estrecho.
	var best := {}
	var limit := _CONTACT / radius
	for key: Vector3i in grid:
		var here: Array = grid[key]
		for a in here.size():
			for b in range(a + 1, here.size()):
				var ea: Vector2i = here[a]
				var eb: Vector2i = here[b]
				if ea.x == eb.x:
					continue
				if ea.x > eb.x:
					var tmp := ea
					ea = eb
					eb = tmp
				var la := strokes[ea.x]
				var lb := strokes[eb.x]
				var hit := _closest(la[ea.y], la[ea.y + 1], lb[eb.y], lb[eb.y + 1])
				if hit.z > limit:
					continue
				var arc_a: float = lerpf(arcs[ea.x][ea.y], arcs[ea.x][ea.y + 1], hit.x)
				var arc_b: float = lerpf(arcs[eb.x][eb.y], arcs[eb.x][eb.y + 1], hit.y)
				var zone := Vector3i(ea.x, eb.x, int(arc_a / 60.0))
				if not best.has(zone) or float(best[zone][2]) > hit.z:
					best[zone] = [arc_a, arc_b, hit.z]
	var out: Array = []
	var seen := {}
	for zone: Vector3i in best:
		var e: Array = best[zone]
		var a := zone.x
		var b := zone.y
		var arc_a: float = e[0]
		var arc_b: float = e[1]
		# Un contacto que cae justo en el borde de dos zonas sale dos veces.
		var tag := Vector3i(a, b, int(round(arc_a / 30.0)))
		if seen.has(tag) or seen.has(tag - Vector3i(0, 0, 1)) or seen.has(tag + Vector3i(0, 0, 1)):
			continue
		seen[tag] = true
		var end_a := arc_a < 1.0 or arc_a > float(arcs[a][arcs[a].size() - 1]) - 1.0
		var end_b := arc_b < 1.0 or arc_b > float(arcs[b][arcs[b].size() - 1]) - 1.0
		if end_a and not end_b:
			out.append({"slave": a, "slave_arc": arc_a, "master": b, "master_arc": arc_b})
		else:
			# b acaba en a, o pasan (o acaban) los dos: manda el de índice más bajo, a.
			out.append({"slave": b, "slave_arc": arc_b, "master": a, "master_arc": arc_a})
	return out


## Los puntos más cercanos entre los tramos [a0]-[a1] y [b0]-[b1]: Vector3(t en a, t en b, distancia).
static func _closest(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3) -> Vector3:
	var d1 := a1 - a0
	var d2 := b1 - b0
	var r := a0 - b0
	var aa := d1.dot(d1)
	var ee := d2.dot(d2)
	var ff := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if aa <= 1.0e-18 and ee <= 1.0e-18:
		return Vector3(0.0, 0.0, r.length())
	if aa <= 1.0e-18:
		t = clampf(ff / ee, 0.0, 1.0)
	else:
		var cc := d1.dot(r)
		if ee <= 1.0e-18:
			s = clampf(-cc / aa, 0.0, 1.0)
		else:
			var bb := d1.dot(d2)
			var den := aa * ee - bb * bb
			if den > 1.0e-24:
				s = clampf((bb * ff - cc * ee) / den, 0.0, 1.0)
			t = (bb * s + ff) / ee
			if t < 0.0:
				t = 0.0
				s = clampf(-cc / aa, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((bb - cc) / aa, 0.0, 1.0)
	return Vector3(s, t, (a0 + d1 * s).distance_to(b0 + d2 * t))


## [values] a [at] m a lo largo, con [arc] los metros de cada punto.
static func _at(values: PackedFloat32Array, arc: PackedFloat32Array, at: float) -> float:
	var n := values.size()
	if at <= arc[0]:
		return values[0]
	for i in range(1, n):
		if arc[i] >= at:
			var t := (at - arc[i - 1]) / maxf(arc[i] - arc[i - 1], 1.0e-6)
			return lerpf(values[i - 1], values[i], t)
	return values[n - 1]

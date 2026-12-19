class_name CaveLevels
extends RefCounted

## Los niveles de las cuevas: la forma la talla el grafo data/graph_functions/cave_field_v2.tres (lo
## construye tools/build_terrain_v2.gd con estas mismas constantes) y aquí está su espejo en GDScript,
## para saber en el juego dónde cae cada cosa sin leer vóxeles.
##
## - Nivel 1: la red de galerías a L1_DEPTH ± L1_DEPTH_VAR m bajo la superficie (sin cuevas), con las
##   bocas en rampa hasta fuera (zonas de boca, MOUTH_*: dos campos de ruido juntos con max).
## - Nivel 2: la MISMA red (los mismos bordes de Voronoi sobre la esfera) a L2_DEPTH ∓ L2_DEPTH_VAR m,
##   más ancha. Comparte el ruido caro (el celular) con el nivel 1: cuesta un término más en la
##   expresión, no otro ruido.
## - Bajadas: zonas sueltas (DESC_*, ruido simplex como las bocas) donde la galería del nivel 1 baja en
##   rampa hasta fundirse con la del nivel 2. A media bajada se allana en la sala del guardián (HALL_*):
##   más ancha y alta, a HALL_FRACTION de la bajada. Justo pasada la sala, en u = SEAL_U, va el sello de
##   obsidiana (CaveGuardian) que cierra el nivel 2 hasta que muere el guardián.
##
## u es la coordenada de la bajada (0 fuera, 1 en el fondo): sube al entrar en la zona y es la misma en
## todas las galerías que la cruzan.

const PLANET_RADIUS := 30000.0          # solo fija la escala de la proyección a la esfera

# --- Red de galerías (compartida) ---
const CELL := 900.0                     # periodo del ruido celular: celdas de ~800 m entre galerías
const WARP_PERIOD := 437.5
const WARP_AMP := 35.0
const DEPTH_PERIOD := 600.0

# --- Nivel 1 ---
const L1_RADIUS := 8.75                 # radio horizontal
const L1_WALL_AMP := 6.125              # rugosidad de pared, periodo 25
const L1_HEIGHT := 0.7                  # alto / ancho
const L1_DEPTH := 50.0                  # centro de la galería bajo la superficie
const L1_DEPTH_VAR := 9.0               # sube y baja ± esto (ruido de periodo DEPTH_PERIOD)
## Roca que el gate siempre deja sobre el centro de la galería del nivel 1 (ver build_terrain_v2).
const GATE_MARGIN := 12.0

# --- Nivel 2 ---
const L2_DEPTH := 110.0
## Con el signo contrario al del nivel 1: donde aquel sube, este baja.
const L2_DEPTH_VAR := 8.0
const L2_RADIUS := 10.5
const L2_WALL_AMP := 6.5
const L2_HEIGHT := 0.75

# --- Bocas ---
## Cuatro campos de simplex con semillas distintas, juntos con max: más bocas con las rampas igual de
## tendidas (~2,3 entradas por km² por el ruido, ~1,9 contando las que salen de verdad; zona de boca en el
## 42 % del suelo). Hasta 2026-12-19 era uno solo con umbrales 0,58-0,84 (0,46 por km²).
## Ruidos del grafo: cave_mouth_noise el primero, cave_mouth_<k>_noise los demás (k desde 2).
const MOUTH_PERIOD := 1550.0
const MOUTH_Q0 := 0.52
const MOUTH_Q1 := 0.80
const MOUTH_SEEDS := [909, 3307, 5113, 7741]

# --- Bajadas al nivel 2 ---
const DESC_PERIOD := 2700.0
const DESC_Q0 := 0.48
const DESC_Q1 := 0.75
const DESC_SEED := 1717
## Perfil de la bajada (fracción de L1 → L2 según u): HALL_FRACTION en [HALL_U0, HALL_U1] (la sala,
## llana), suave antes y después.
const HALL_FRACTION := 0.4
const HALL_U0 := 0.3
const HALL_U1 := 0.55
## La sala: radio × (1 + HALL_WIDEN) entre HALL_U0 y HALL_U1, con HALL_EDGE de borde a cada lado.
const HALL_WIDEN := 0.6
const HALL_EDGE := 0.05
## Donde va el sello: justo pasada la sala, con la galería ya de su tamaño.
const SEAL_U := 0.64

# --- Bocas (find_mouths: CaveMouthGoblins) ---
## Hondura del centro de la galería (m bajo la superficie sin cuevas) que se toma por la entrada de una
## boca: con la galería de ~12 m de alto, ahí el techo llega a la superficie. Más afuera es zanja.
const ENTRANCE_DEPTH := 7.0
## Lo que puede apartarse de ENTRANCE_DEPTH un punto de la rejilla de find_mouths, el paso de esa rejilla
## (m), hasta qué distancia del eje vale un punto y a qué distancia dos entradas son la misma boca.
const MOUTH_SCAN_SLACK := 3.0
const MOUTH_SCAN_STEP := 8.0
const MOUTH_SCAN_AXIS := 5.0
## Lo que tiene que subir la galería desde la entrada, y en cuántos m, para contar como boca.
const MOUTH_OPEN_DEPTH := 5.0
const MOUTH_OPEN_REACH := 48.0
const MOUTH_MERGE := 60.0

## Roca encima (m) a partir de la que el pico no entra mientras el guardián siga vivo: por debajo del
## suelo más hondo del nivel 1 (59 m de centro + ~10 de medio alto).
const DIG_LOCK_DEPTH := 72.0

static var _noises: Dictionary = {}


static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Profundidad del centro del nivel 1 en la bajada, como fracción de L1 → L2 (0 arriba, 1 abajo).
static func descent_profile(u: float) -> float:
	return HALL_FRACTION * smooth(u / HALL_U0) + (1.0 - HALL_FRACTION) * smooth((u - HALL_U1) / (1.0 - HALL_U1))


## Cuánto de la sala hay en u (0..1).
static func hall_amount(u: float) -> float:
	return smooth(minf((u - (HALL_U0 - HALL_EDGE)) / HALL_EDGE, ((HALL_U1 + HALL_EDGE) - u) / HALL_EDGE))


## Una octava de simplex por zona. La boca suaviza su rampa, la bajada aplica su propio
## perfil más adelante. Los umbrales se comparten con tools/build_terrain_v2.gd.
## Nombre en el grafo de la zona de boca [k] (0..MOUTH_SEEDS.size()-1).
static func mouth_zone(k: int) -> String:
	return "cave_mouth" if k == 0 else "cave_mouth_%d" % (k + 1)


static func _mouth(p: Vector3) -> float:
	var v := -INF
	for k in MOUTH_SEEDS.size():
		v = maxf(v, _noise(mouth_zone(k) + "_noise").get_noise_3d_single(p))
	return smooth((v - MOUTH_Q0) / (MOUTH_Q1 - MOUTH_Q0))


static func _descent(p: Vector3) -> float:
	return clampf((_noise("cave_descent_noise").get_noise_3d_single(p) - DESC_Q0) / (DESC_Q1 - DESC_Q0), 0.0, 1.0)


## Las FastNoise2 del grafo de cuevas (las mismas instancias de recurso): túneles, serpenteo y hondura.
static func _noise(node_name: String) -> FastNoise2:
	if _noises.has(node_name):
		return _noises[node_name]
	var f := load("res://data/graph_functions/cave_field_v2.tres") as VoxelGraphFunction
	var n: FastNoise2 = null
	if f != null:
		var id := f.find_node_by_name(node_name)
		if id >= 0:
			# Copia propia: la del grafo la usan los hilos del terreno. Y update_generator, que es lo
			# que aplica el periodo (y el fractal): al cargar el recurso no se aplica, lo hace la
			# compilación del grafo; sin esto sale ruido de periodo 1.
			var src := f.get_node_param(id, 0) as FastNoise2
			if src != null:
				n = src.duplicate() as FastNoise2
				n.update_generator()
	if n == null:
		push_error("CaveLevels: no está el ruido '%s' en cave_field_v2.tres" % node_name)
	_noises[node_name] = n
	return n


static func _proj(local: Vector3) -> Vector3:
	return local.normalized() * PLANET_RADIUS


## Distancia horizontal (m, aproximada) al eje de la galería más cercana en [local] (coordenadas del
## terreno). Es |h·CELL| del grafo: h es el F2-F1 del celular en el punto proyectado y serpenteado,
## que FastNoise2 da entre -1 y 1; la galería va por donde vale 0.
static func gallery_distance(local: Vector3) -> float:
	var p := _proj(local)
	var warped := Vector3(
		p.x + WARP_AMP * _noise("cave_warp_0").get_noise_3d_single(p),
		p.y + WARP_AMP * _noise("cave_warp_1").get_noise_3d_single(p),
		p.z + WARP_AMP * _noise("cave_warp_2").get_noise_3d_single(p))
	return absf(_noise("cave_tunnels").get_noise_3d_single(warped) * CELL)


## Todo lo que el grafo calcula en [local] salvo el relieve: {n, m, q, u, g, hall, c1, c2} (c1 y c2:
## hondura del centro del nivel 1 y del 2, en m bajo la superficie).
static func fields(local: Vector3) -> Dictionary:
	var p := _proj(local)
	var n := _noise("cave_depth_noise").get_noise_3d_single(p)
	var m := _mouth(p)
	var q := _descent(p)
	var u := q * (1.0 - m)
	var g := descent_profile(u)
	var c2 := L2_DEPTH - L2_DEPTH_VAR * n
	var c1 := lerpf(L1_DEPTH + L1_DEPTH_VAR * n, c2, g) * (1.0 - m)
	return {"n": n, "m": m, "q": q, "u": u, "g": g, "hall": hall_amount(u), "c1": c1, "c2": c2}


## u de la bajada en [local] (0 fuera de toda bajada).
static func descent_u(local: Vector3) -> float:
	var p := _proj(local)
	var m := _mouth(p)
	var q := _descent(p)
	return q * (1.0 - m)


## Medio ancho (m) que puede tener la galería del nivel 1 en [local] (en su eje) a lo largo de
## [across]: hasta donde la distancia al eje pasa del radio más la rugosidad más alta, por los dos
## lados. La distancia del grafo (|F2-F1|·CELL) no crece un metro por metro: la galería es a menudo más
## ancha que su radio. Para tapar la galería entera (el sello).
static func half_width(local: Vector3, across: Vector3, limit := 60.0) -> float:
	var r := local.length()
	var reach := (L1_RADIUS + L1_WALL_AMP) * (1.0 + HALL_WIDEN * hall_amount(descent_u(local))) + 1.0
	var widest := 0.0
	for side in [1.0, -1.0]:
		var s := 0.0
		while s < limit:
			s += 1.0
			if gallery_distance((local + across * side * s).normalized() * r) > reach:
				break
		widest = maxf(widest, s)
	return widest


## Las entradas de las bocas del nivel 1 a menos de [radius] m de [local] (marco del terreno): donde la
## galería que sube en rampa por una zona de boca tiene el centro a ENTRANCE_DEPTH m bajo la superficie
## sin cuevas. Una rejilla de MOUTH_SCAN_STEP m sobre el plano tangente: casi todos los puntos se
## descartan con el ruido de las bocas solo (c1 no baja de (L1_DEPTH - L1_DEPTH_VAR)·(1 - m)); los que
## quedan cerca del eje y a esa hondura se juntan por boca (MOUTH_MERGE) y se llevan al eje.
## Solo ruidos, sin el terreno: se puede llamar desde un hilo (con los ruidos ya cargados, _noise), y no
## sabe de los techos que ponen los poblados y las sendas ni de lo cavado: eso lo mira quien la usa.
## [{"point": la entrada en el eje, al radio de [local], "out": hacia fuera (tangente, hacia donde la
## galería sube), "c1": hondura del centro ahí}], de la más cercana a la más lejana.
static func find_mouths(local: Vector3, radius: float) -> Array:
	var r := local.length()
	var up := local.normalized()
	var basis := _tangent_basis(up)
	var min_m := 1.0 - (ENTRANCE_DEPTH + MOUTH_SCAN_SLACK) / (L1_DEPTH - L1_DEPTH_VAR)
	var n := int(ceil(radius / MOUTH_SCAN_STEP))
	var picks: Array = []
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var off: Vector3 = basis[0] * (i * MOUTH_SCAN_STEP) + basis[1] * (j * MOUTH_SCAN_STEP)
			if off.length() > radius:
				continue
			var p := (local + off).normalized() * r
			if _mouth(_proj(p)) < min_m:
				continue
			var c1: float = fields(p).c1
			if absf(c1 - ENTRANCE_DEPTH) > MOUTH_SCAN_SLACK:
				continue
			var d := gallery_distance(p)
			if d > MOUTH_SCAN_AXIS:
				continue
			var score := absf(c1 - ENTRANCE_DEPTH) + d * 0.3
			var merged := false
			for pick in picks:
				if (pick[0] as Vector3).distance_to(p) < MOUTH_MERGE:
					merged = true
					if score < pick[1]:
						pick[0] = p
						pick[1] = score
					break
			if not merged:
				picks.append([p, score])
	var out: Array = []
	for pick in picks:
		var at := snap_to_axis(pick[0], 1.0)
		var a := _axis_direction(at, 6.0, Vector3.ZERO)
		if a == Vector3.ZERO:
			continue
		var b := _axis_direction(at, 6.0, -a)
		var way := a
		if b != Vector3.ZERO and fields((at + b * 6.0).normalized() * r).c1 < fields((at + a * 6.0).normalized() * r).c1:
			way = b
		if not _reaches_surface(at, way):
			continue
		out.append({"point": at, "out": way, "c1": fields(at).c1})
	out.sort_custom(func(x, y): return (x.point as Vector3).distance_to(local) < (y.point as Vector3).distance_to(local))
	return out


## Si la galería, siguiendo su eje desde [at] hacia [way], sube de verdad hasta asomar (centro a menos de
## MOUTH_OPEN_DEPTH m: con 12 m de alto, el techo sale 1 m por encima) en MOUTH_OPEN_REACH m. Con varios campos de boca hay galerías que corren a la misma
## hondura a lo largo de una cresta de la zona (centro a 8-9 m todo el rato): no son entradas.
static func _reaches_surface(at: Vector3, way: Vector3) -> bool:
	var r := at.length()
	var pos := at
	var dir := way
	var walked := 0.0
	while walked < MOUTH_OPEN_REACH:
		if float(fields(pos).c1) < MOUTH_OPEN_DEPTH:
			return true
		var nxt := snap_to_axis((pos + dir * 6.0).normalized() * r, 1.5)
		walked += 6.0
		var d := _axis_direction(nxt, 6.0, (nxt - pos).normalized())
		if d == Vector3.ZERO:
			return false
		pos = nxt
		dir = d
	return float(fields(pos).c1) < MOUTH_OPEN_DEPTH


## Base del plano tangente a la esfera en [up].
static func _tangent_basis(up: Vector3) -> Array:
	var a := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	return [a, up.cross(a).normalized()]


## Lleva [local] al eje de la galería más cercana sin cambiar su radio. gallery_distance es en V (F2-F1:
## pico en el eje), así que no se usa su gradiente en el eje: se baja por pasos en la mejor de
## SNAP_DIRS direcciones, acortando el paso, hasta quedar a menos de [tolerance] m.
static func snap_to_axis(local: Vector3, tolerance := 0.4) -> Vector3:
	var r := local.length()
	var d := gallery_distance(local)
	var step := clampf(d, 0.5, 12.0)
	for i in 24:
		if d <= tolerance or step < 0.2:
			break
		var up := local.normalized()
		var basis := _tangent_basis(up)
		var best := local
		var best_d := d
		for k in 12:
			var ang := TAU * k / 12.0
			var cand: Vector3 = (local + (basis[0] * cos(ang) + basis[1] * sin(ang)) * step).normalized() * r
			var cd := gallery_distance(cand)
			if cd < best_d:
				best_d = cd
				best = cand
		if best_d < d:
			local = best
			d = best_d
			step = clampf(d, 0.2, step)
		else:
			step *= 0.5
	return local


## Sigue la galería desde [local] (cerca de su eje) hacia donde la bajada se hunde, hasta u =
## [target_u]. Devuelve {"point": eje en ese u al radio de partida, "dir": hacia dónde baja (tangente),
## "walked": m recorridos} o {} si la galería no llega (sale de la zona o da la vuelta). Si [local] ya
## está más abajo que target_u, busca hacia arriba. [max_dist] en m.
static func trace_down(local: Vector3, target_u: float, max_dist := 600.0, step := 3.0) -> Dictionary:
	var r := local.length()
	var p := snap_to_axis(local)
	var sense := -1.0 if descent_u(p) >= target_u else 1.0
	var u := descent_u(p)
	var prev := Vector3.ZERO
	var walked := 0.0
	while walked < max_dist:
		var dir := _axis_direction(p, step, prev)
		if dir == Vector3.ZERO:
			return {}
		if prev == Vector3.ZERO:
			# El primer paso: de los dos sentidos del eje, el que lleva u hacia target_u.
			var other := _axis_direction(p, step, -dir)
			if other != Vector3.ZERO:
				var ua := descent_u((p + dir * step).normalized() * r)
				var ub := descent_u((p + other * step).normalized() * r)
				if (ub - ua) * sense > 0.0:
					dir = other
		var next := snap_to_axis((p + dir * step).normalized() * r, 1.0)
		var next_u := descent_u(next)
		walked += step
		if (next_u - target_u) * sense >= 0.0:
			var t := clampf((target_u - u) / (next_u - u), 0.0, 1.0) if absf(next_u - u) > 1e-6 else 1.0
			var at := p.lerp(next, t).normalized() * r
			var down := ((next - p) * sense).slide(at.normalized()).normalized()
			return {"point": at, "dir": down, "walked": walked}
		if next_u <= 0.0 and walked > step * 6.0:
			return {}
		prev = (next - p).slide(next.normalized()).normalized()
		p = next
		u = next_u
	return {}


## Dirección (tangente a la esfera) en la que sigue el eje de la galería desde [p]: la de menor
## distancia al eje a [step] m, sin volver atrás respecto a [prev] (si lo hay).
static func _axis_direction(p: Vector3, step: float, prev: Vector3) -> Vector3:
	var r := p.length()
	var basis := _tangent_basis(p.normalized())
	var best := Vector3.ZERO
	var best_d := INF
	for k in 24:
		var ang := TAU * k / 24.0
		var dir: Vector3 = basis[0] * cos(ang) + basis[1] * sin(ang)
		if prev != Vector3.ZERO and dir.dot(prev) < 0.35:
			continue
		var d := gallery_distance((p + dir * step).normalized() * r)
		if d < best_d:
			best_d = d
			best = dir
	return best

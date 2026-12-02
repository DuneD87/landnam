class_name CaveLevels
extends RefCounted

## Los niveles de las cuevas: la forma la talla el grafo data/graph_functions/cave_field_v2.tres (lo
## construye tools/build_terrain_v2.gd con estas mismas constantes) y aquí está su espejo en GDScript,
## para saber en el juego dónde cae cada cosa sin leer vóxeles.
##
## - Nivel 1: la red de galerías a L1_DEPTH ± L1_DEPTH_VAR m bajo la superficie (sin cuevas), con las
##   bocas en rampa hasta fuera (zonas de boca, MOUTH_*).
## - Nivel 2: la MISMA red (los mismos bordes de Voronoi sobre la esfera) a L2_DEPTH ∓ L2_DEPTH_VAR m,
##   más ancha. Comparte el ruido caro (el celular) con el nivel 1: cuesta un término más en la
##   expresión, no otro ruido.
## - Bajadas: zonas sueltas (DESC_*, suma de senos como las bocas) donde la galería del nivel 1 baja en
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
const MOUTH_WAVES := 6
const MOUTH_WAVELENGTH := 900.0
const MOUTH_Q0 := 2.2
const MOUTH_Q1 := 3.6
const MOUTH_SEED := 909

# --- Bajadas al nivel 2 ---
const DESC_WAVES := 6
const DESC_WAVELENGTH := 1600.0
const DESC_Q0 := 1.8
const DESC_Q1 := 3.0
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

## Roca encima (m) a partir de la que el pico no entra mientras el guardián siga vivo: por debajo del
## suelo más hondo del nivel 1 (59 m de centro + ~10 de medio alto).
const DIG_LOCK_DEPTH := 72.0

static var _noises: Dictionary = {}
static var _waves: Dictionary = {}


static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Profundidad del centro del nivel 1 en la bajada, como fracción de L1 → L2 (0 arriba, 1 abajo).
static func descent_profile(u: float) -> float:
	return HALL_FRACTION * smooth(u / HALL_U0) + (1.0 - HALL_FRACTION) * smooth((u - HALL_U1) / (1.0 - HALL_U1))


## Cuánto de la sala hay en u (0..1).
static func hall_amount(u: float) -> float:
	return smooth(minf((u - (HALL_U0 - HALL_EDGE)) / HALL_EDGE, ((HALL_U1 + HALL_EDGE) - u) / HALL_EDGE))


## Las ondas de una suma de senos: [fase, dirección × número de onda] redondeadas como las escribe el
## grafo (%.4f y %.7f), para que el espejo dé lo mismo.
static func waves(seed: int, count: int, wavelength: float) -> Array:
	var key := "%d_%d_%f" % [seed, count, wavelength]
	if _waves.has(key):
		return _waves[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var k := TAU / wavelength
	var out := []
	for i in count:
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized() * k
		var phase := rng.randf() * TAU
		out.append([snappedf(phase, 0.0001), Vector3(snappedf(d.x, 1e-7), snappedf(d.y, 1e-7), snappedf(d.z, 1e-7))])
	_waves[key] = out
	return out


## La suma de senos como texto para un nodo Expression con entradas px, py, pz.
static func waves_expression(seed: int, count: int, wavelength: float) -> String:
	var terms := PackedStringArray()
	for w in waves(seed, count, wavelength):
		var d: Vector3 = w[1]
		# Sin menos unario: el parser de Expression no lo admite.
		terms.append("sin(%.4f%s%.7f*px%s%.7f*py%s%.7f*pz)" % [w[0],
			"-" if d.x < 0 else "+", absf(d.x), "-" if d.y < 0 else "+", absf(d.y),
			"-" if d.z < 0 else "+", absf(d.z)])
	return "+".join(terms)


static func _wave_sum(seed: int, count: int, wavelength: float, p: Vector3) -> float:
	var s := 0.0
	for w in waves(seed, count, wavelength):
		s += sin(float(w[0]) + (w[1] as Vector3).dot(p))
	return s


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
	var m := smooth((_wave_sum(MOUTH_SEED, MOUTH_WAVES, MOUTH_WAVELENGTH, p) - MOUTH_Q0) / (MOUTH_Q1 - MOUTH_Q0))
	var q := clampf((_wave_sum(DESC_SEED, DESC_WAVES, DESC_WAVELENGTH, p) - DESC_Q0) / (DESC_Q1 - DESC_Q0), 0.0, 1.0)
	var u := q * (1.0 - m)
	var g := descent_profile(u)
	var c2 := L2_DEPTH - L2_DEPTH_VAR * n
	var c1 := lerpf(L1_DEPTH + L1_DEPTH_VAR * n, c2, g) * (1.0 - m)
	return {"n": n, "m": m, "q": q, "u": u, "g": g, "hall": hall_amount(u), "c1": c1, "c2": c2}


## u de la bajada en [local] (0 fuera de toda bajada).
static func descent_u(local: Vector3) -> float:
	var p := _proj(local)
	var m := smooth((_wave_sum(MOUTH_SEED, MOUTH_WAVES, MOUTH_WAVELENGTH, p) - MOUTH_Q0) / (MOUTH_Q1 - MOUTH_Q0))
	var q := clampf((_wave_sum(DESC_SEED, DESC_WAVES, DESC_WAVELENGTH, p) - DESC_Q0) / (DESC_Q1 - DESC_Q0), 0.0, 1.0)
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

class_name RiverMap extends RefCounted

## Los ríos (Planet.get_river_network) listos para dibujarlos como líneas azules sobre el mapa grande
## (WorldMapUI) y el minimapa (Minimap), igual que las sendas (TrailMap). world_map.gdshader solo
## pinta agua donde el terreno queda bajo el nivel del mar, y un cauce de tierra adentro corre por
## encima: sin esto el mapa enseñaba el surco del valle pero no el agua. Una imagen más en el shader
## tampoco serviría: el mapa tiene ~92 m por téxel y los cauces miden de 10 a 75 m de ancho.
##
## La red son tramos sueltos (RiverField: 8 floats por tramo, en téxeles del mapa de hidrología). Se
## encadenan siguiendo la corriente; en cada confluencia sigue el afluente más ancho y los demás
## acaban ahí. Las cadenas se parten en trozos de anchura parecida (cada uno se dibuja con la suya)
## y de como mucho PIECE metros, para descartar de un vistazo lo que no cae en la vista. Solo entran
## los tramos con agua sobre el mar: los de la desembocadura ya los pinta el shader como mar.
## Se preparan una vez y se guardan en el propio campo.

## Tolerancia de la simplificación de lejos (m); de cerca van todos los puntos (cada ~50 m).
const COARSE := 60.0
## Por encima de estos metros por píxel el mapa grande usa los trazos simplificados.
const COARSE_FROM := 40.0
## Largo máximo de un trozo (m).
const PIECE := 1500.0
## Un trozo se corta cuando la anchura se aparta más de esta fracción de la de su arranque.
const WIDTH_STEP := 0.3
## Azul del agua, entre el agua somera del mapa y un tono más hondo para que se lea sobre el verde.
const COLOR := Color(0.24, 0.53, 0.82, 0.95)


## {"fine": [{"points": PackedVector3Array (direcciones), "center": Vector3, "reach": float (en la
## esfera unidad), "width": float (m)}], "coarse": igual, "fine_uv": [{"points": PackedVector2Array
## (UV del mapa), "box": Rect2, "width": float (m)}], "coarse_uv": igual}. {} sin ríos.
static func lines(field: Dictionary) -> Dictionary:
	if field.is_empty() or not field.has("seg"):
		return {}
	if field.has("map_lines"):
		return field.map_lines
	var radius := float(field.radius)
	var out := {"fine": [], "coarse": [], "fine_uv": [], "coarse_uv": []}
	for chain in _chains(field):
		for part in _split(chain.points, chain.half, PIECE / radius):
			var width := float(part.width)
			var fine: PackedVector3Array = part.points
			var coarse := TrailMap._simplify(fine, COARSE / radius)
			for pair in [["fine", fine], ["coarse", coarse]]:
				var piece := TrailMap._bounded(pair[1])
				piece.width = width
				out[pair[0]].append(piece)
				for run: Dictionary in TrailMap._uv_runs(pair[1]):
					run.width = width
					out[pair[0] + "_uv"].append(run)
	field.map_lines = out
	return out


## Anchura dibujada en píxeles: la real a la escala de la vista, con un mínimo que crece con el río
## para que de lejos se siga distinguiendo un río grande de un arroyo.
static func pixel_width(width_m: float, meters_per_px: float, ui_scale: float) -> float:
	return maxf(width_m / maxf(meters_per_px, 0.001), (1.0 + clampf(width_m / 60.0, 0.0, 1.0)) * ui_scale)


## Cadenas de tramos con agua en el sentido de la corriente: [{"points": PackedVector3Array
## (direcciones), "half": PackedFloat32Array (semianchura en cada punto, m)}].
static func _chains(field: Dictionary) -> Array:
	var seg: PackedFloat32Array = field.seg
	var hs: Vector2i = field.hydro_size
	var n := seg.size() / 8
	# Con agua propia (water_levels) seg[4..5] son la cota del agua; sin ella son el lecho y todo
	# tramo cuenta.
	var sea_h := float(field.sea_radius) - float(field.radius) if field.has("sea_radius") else -INF
	var wet := PackedByteArray()
	wet.resize(n)
	var starting := {}
	for k in n:
		var o := k * 8
		if maxf(seg[o + 4], seg[o + 5]) > sea_h + 0.01:
			wet[k] = 1
			var a := Vector2(seg[o], seg[o + 1])
			if not starting.has(a):
				starting[a] = k
	# En cada punto sigue el tramo que llega más ancho.
	var best_in := {}
	for k in n:
		if wet[k] == 0:
			continue
		var o := k * 8
		var next: int = starting.get(Vector2(seg[o + 2], seg[o + 3]), -1)
		if next < 0 or next == k:
			continue
		var best: int = best_in.get(next, -1)
		if best < 0 or seg[o + 7] > seg[best * 8 + 7]:
			best_in[next] = k
	var next_of := PackedInt32Array()
	next_of.resize(n)
	next_of.fill(-1)
	var has_prev := PackedByteArray()
	has_prev.resize(n)
	for next: int in best_in:
		next_of[best_in[next]] = next
		has_prev[next] = 1

	var chains: Array = []
	var seen := PackedByteArray()
	seen.resize(n)
	# Primero desde las cabeceras; luego lo que quede (un ciclo no tiene cabecera).
	for pass_heads in [true, false]:
		for k in n:
			if wet[k] == 0 or seen[k] != 0 or (pass_heads and has_prev[k] != 0):
				continue
			var points := PackedVector3Array()
			var half := PackedFloat32Array()
			var o := k * 8
			points.append(RiverField.hydro_dir(seg[o], seg[o + 1], hs.x, hs.y))
			half.append(seg[o + 6])
			var at := k
			while at >= 0 and seen[at] == 0 and wet[at] != 0:
				seen[at] = 1
				o = at * 8
				points.append(RiverField.hydro_dir(seg[o + 2], seg[o + 3], hs.x, hs.y))
				half.append(seg[o + 7])
				at = next_of[at]
			chains.append({"points": points, "half": half})
	return chains


## Parte una cadena en trozos que comparten el punto del corte: uno nuevo cuando la anchura se aparta
## WIDTH_STEP de la del arranque del trozo o cuando pasa de [length] (en la esfera unidad). Cada trozo
## lleva la anchura media de sus puntos.
static func _split(points: PackedVector3Array, half: PackedFloat32Array, length: float) -> Array:
	var out: Array = []
	var start := 0
	var run := 0.0
	var sum := half[0]
	for i in range(1, points.size()):
		run += points[i].distance_to(points[i - 1])
		sum += half[i]
		var base := maxf(half[start], 0.5)
		if i == points.size() - 1 or run >= length or absf(half[i] - base) > base * WIDTH_STEP:
			out.append({"points": points.slice(start, i + 1), "width": 2.0 * sum / (i - start + 1)})
			start = i
			run = 0.0
			sum = half[i]
	return out

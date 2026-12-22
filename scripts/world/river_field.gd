class_name RiverField extends RefCounted

## Convierte la red de cauces en las dos imágenes equirect que consume el grafo del terreno.
##
## Las imágenes NO están en el espacio del WorldMap. El nodo SdfSphereHeightmap del módulo de vóxeles
## mapea la latitud con v = 0.5 - (y + y^3)/4 (una aproximación polinómica barata de asin, medida
## contra el propio nodo), mientras que bake_sphere_bumpmap y WorldMapData usan acos: leer una imagen
## de mapa tal cual con ese nodo desplaza el contenido hasta 7 grados de latitud, o sea kilómetros.
## Aquí se rasteriza directamente en la convención del nodo, así no hace falta re-muestrear después.

## La orilla necesita precisión horizontal. La altura del agua necesita además
## precisión vertical para conservar desniveles pequeños en una cuenca grande.
const DIST_FORMAT := Image.FORMAT_R8
const BED_FORMAT := Image.FORMAT_RF

## Cuánto más allá del alcance del tallado se escribe la cota del lecho. En el borde del área pintada
## el filtro bilineal mezcla el lecho real con el valor neutro; escribiendo de más, esa mezcla cae
## fuera de donde el tallado sigue vivo y no se nota.
const _BED_MARGIN := 1.6


const FILE_MAGIC := "GVRF"
## 2: el fichero incluye la red de tramos, de la que sale la lámina de agua.
## 3: y los parámetros de rugosidad de las paredes.
## 4: comprimido con zstd. La imagen de distancias es casi toda ceros y en crudo pasaba de 130 MB.
## 5: distancia normalizada por el alcance del valle de cada río, e incisión y orilla del cauce.
## 6: horneado sin cuevas (los túneles hundían el relieve de las montañas).
## 7: cota de los lagos (RiverHydrology.extract_lakes), para la lámina de agua.
## 8: solo los lagos que toca un cauce.
## 9-15: cota del agua sobre el terreno real (RiverLevels) y perfil del tallado v2 con sus ajustes.
## 16-18: altura sobre el mar, drenaje y celdas que cubre la corriente.
## 19–21: lagunas de cabecera al final de la red, con el centro nivelado.
## 24: el afluente toma la cota del río que lo recibe desde su orilla, y cada orilla la de su cauce.
## (22 y 23 fueron pruebas que no se quedaron, pero pueden existir en alguna caché.)
const FILE_VERSION := 24

## Escalares del campo, en el orden en que se serializan.
const _SCALARS := ["radius", "height_min", "height_span", "carve_range", "bank_slope",
	"blend_range", "wall_amplitude", "wall_period", "wall_start", "wall_full", "channel_incision",
	"bank_width", "channel_depth", "bank_height", "valley_slope", "valley_curve", "fill_slope"]


## Guarda el campo horneado junto a su clave de configuración. Sin caché, cada arranque se comería
## el horneado entero.
static func save_to(field: Dictionary, path: String, key: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("[rivers] no se pudo escribir el caché en %s" % path)
		return
	f.store_string(FILE_MAGIC)
	f.store_32(FILE_VERSION)
	f.store_pascal_string(key)
	for name in ["dist", "bed", "lake"]:
		var img: Image = field[name]
		f.store_32(img.get_width())
		f.store_32(img.get_height())
		f.store_32(img.get_format())
		var data := img.get_data()
		f.store_32(data.size())
		f.store_buffer(data)
	for name in _SCALARS:
		f.store_double(float(field[name]))
	# La red también se guarda: de ella sale la lámina de agua, y volver a deducirla costaría el
	# horneado entero.
	var hydro: Vector2i = field.hydro_size
	f.store_32(hydro.x)
	f.store_32(hydro.y)
	var seg: PackedFloat32Array = field.seg
	f.store_32(seg.size())
	f.store_buffer(seg.to_byte_array())
	var surface: PackedInt32Array = field.get("surface_cells", PackedInt32Array())
	f.store_32(surface.size())
	f.store_buffer(surface.to_byte_array())
	f.store_32(int(field.get("pool_start", seg.size() / 8)))
	f.close()


## Devuelve el campo cacheado, o {} si no hay o la clave no coincide.
static func load_from(path: String, key: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	# Un fichero de antes de la compresión no pasa de aquí: se rehornea y se reescribe comprimido.
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	if f.get_buffer(4).get_string_from_ascii() != FILE_MAGIC or f.get_32() != FILE_VERSION:
		return {}
	if f.get_pascal_string() != key:
		return {}
	var out := {}
	for name in ["dist", "bed", "lake"]:
		var w := f.get_32()
		var h := f.get_32()
		var fmt := f.get_32()
		var n := f.get_32()
		if w <= 0 or h <= 0 or n <= 0:
			return {}
		out[name] = Image.create_from_data(w, h, false, fmt, f.get_buffer(n))
	for name in _SCALARS:
		out[name] = f.get_double()
	out.hydro_size = Vector2i(f.get_32(), f.get_32())
	var floats := f.get_32()
	out.seg = f.get_buffer(floats * 4).to_float32_array()
	out.segments = out.seg.size() / 8
	var n_cells := f.get_32()
	out.surface_cells = f.get_buffer(n_cells * 4).to_int32_array() if n_cells > 0 else PackedInt32Array()
	out.pool_start = f.get_32()
	return out


## dist guarda 1 - distancia al borde / alcance del valle. Un cero queda
## fuera del tallado. Con agua propia, bed contiene metros sobre el mar y
## surface_cells guarda pares de índices (celda de dist, tramo que la cruza).
## El perfil costero conserva el lecho normalizado desde el techo del rango.
static func rasterize(net: Dictionary, hydro_size: Vector2i, radius: float,
		height_min: float, height_span: float, cfg: Dictionary, sea_h: float = 0.0) -> Dictionary:
	var dist_size: Vector2i = cfg.get("dist_size", Vector2i(4096, 2048))
	var bed_size: Vector2i = cfg.get("bed_size", Vector2i(2048, 1024))
	var range_m := float(cfg.get("carve_range", 220.0))
	# El alcance de búsqueda de la distancia va ampliado por la semianchura máxima: la distancia que
	# se guarda es al BORDE del cauce, así que un río ancho todavía tiene borde cerca a 'range_m + w'
	# del eje, y truncando en 'range_m' se le comería media ribera.
	var dist_reach := range_m + float(cfg.get("max_half_width", 60.0))

	var valley := Vector2(float(cfg.get("valley_base", range_m)), float(cfg.get("valley_per_width", 0.0)))
	var water := bool(cfg.get("water_levels", false))
	var cells := {}
	var dist_m := _paint(net, hydro_size, dist_size, radius, dist_reach, range_m, false, 0.0, 0.0, valley,
		cells, float(cfg.get("bank_width", 6.0)) if water else 0.0)
	var dist := Image.create_from_data(dist_size.x, dist_size.y, false, Image.FORMAT_RF, dist_m.to_byte_array())
	dist_m.clear()
	dist.convert(DIST_FORMAT)
	var surface := PackedInt32Array()
	for i: int in cells:
		surface.append(i)
		surface.append(cells[i])
	var bed_m := _paint(net, hydro_size, bed_size, radius, range_m * _BED_MARGIN, range_m,
		true, height_min, height_span, valley, {}, 0.0, sea_h, water, float(cfg.get("waterfall_drop", 10.0)))

	if water:
		_drain_grid(bed_m, bed_size, net.seg, hydro_size, int(net.get("pool_start", net.count)))
	return {
		"dist": dist,
		"surface_cells": surface,
		"bed": Image.create_from_data(bed_size.x, bed_size.y, false, BED_FORMAT,
			bed_m.to_byte_array()),
		"seg": net.seg,
		"segments": int(net.count),
		"hydro_size": hydro_size,
	}


## El mismo recorrido geométrico genera la distancia y la cota del cauce más cercano.
static func _paint(net: Dictionary, hydro_size: Vector2i, size: Vector2i, radius: float,
		reach_m: float, range_m: float, want_bed: bool, height_min: float,
		height_span: float, valley: Vector2, cells: Dictionary, bank: float,
		sea_h: float = 0.0, water: bool = false, fall_drop: float = INF) -> PackedFloat32Array:
	var w := size.x
	var h := size.y
	var out := PackedFloat32Array()
	out.resize(w * h)
	# Cero fuera del valle en ambas imágenes. Se cuantiza a R8 en código nativo.

	var seg: PackedFloat32Array = net.seg
	var count: int = net.count
	if count <= 0:
		return out

	# Mejor distancia vista por téxel, para que un segmento no pise el resultado de otro más cercano.
	var best := PackedFloat32Array()
	if want_bed:
		best.resize(w * h)
		best.fill(1.0e20)

	# Tablas por columna: la longitud solo depende de x, y es la misma para todas las filas.
	var cosl := PackedFloat32Array()
	var sinl := PackedFloat32Array()
	cosl.resize(w)
	sinl.resize(w)
	for x in w:
		var lon := (float(x) / w - 0.5) * TAU
		cosl[x] = cos(lon)
		sinl[x] = sin(lon)

	# Tablas por fila: la latitud del nodo NO es lineal, así que se invierte una vez y se guarda.
	var row_y := PackedFloat32Array()
	var row_st := PackedFloat32Array()
	row_y.resize(h)
	row_st.resize(h)
	for y in h:
		var yy := inv_node_v(float(y) / h)
		row_y[y] = yy
		row_st[y] = sqrt(maxf(1.0 - yy * yy, 0.0))

	var hw := hydro_size.x
	var hh := hydro_size.y
	var ang := reach_m / radius

	for k in count:
		var o := k * 8
		var a := hydro_dir(seg[o], seg[o + 1], hw, hh)
		var b := hydro_dir(seg[o + 2], seg[o + 3], hw, hh)
		var pa := a * radius
		var pb := b * radius
		var ab := pb - pa
		var ab2 := ab.length_squared()
		var bed0 := seg[o + 4]
		var bed1 := seg[o + 5]
		# En un salto natural se conserva una cornisa y una poza en vez de repartir
		# todo el desnivel en una rampa. La interpolación del mapa cose los dos planos.
		var fall := bed0 - bed1 >= fall_drop and bed0 - bed1 > 0.25 * sqrt(ab2)
		var half0 := seg[o + 6]
		var half1 := seg[o + 7]

		# Caja de búsqueda: se evalúa el mapeo de fila en los extremos de latitud alcanzables en vez
		# de derivarlo, que cerca de los polos se dispara.
		var lat_a := asin(clampf(a.y, -1.0, 1.0))
		var lat_b := asin(clampf(b.y, -1.0, 1.0))
		var lat_lo := minf(lat_a, lat_b) - ang
		var lat_hi := maxf(lat_a, lat_b) + ang
		var y_lo := clampi(int(floor(node_v(sin(minf(lat_hi, PI * 0.5))) * h)), 0, h - 1)
		var y_hi := clampi(int(ceil(node_v(sin(maxf(lat_lo, -PI * 0.5))) * h)), 0, h - 1)

		var ua := fposmod(0.5 - atan2(a.z, a.x) / TAU, 1.0)
		var ub := fposmod(0.5 - atan2(b.z, b.x) / TAU, 1.0)
		var xa := ua * w
		var xb := ub * w
		if xb - xa > w * 0.5:
			xb -= w
		elif xa - xb > w * 0.5:
			xb += w

		for y in range(y_lo, y_hi + 1):
			var st: float = row_st[y]
			# Cuántas columnas caben en el alcance a esta latitud. Cerca del polo el paralelo es
			# minúsculo y la caja se come la fila entera.
			var span_f := reach_m * w / maxf(radius * st * TAU, 1.0e-3)
			var x_lo: int
			var x_hi: int
			if span_f >= w * 0.5:
				x_lo = 0
				x_hi = w - 1
			else:
				var span := int(ceil(span_f))
				x_lo = int(floor(minf(xa, xb))) - span
				x_hi = int(ceil(maxf(xa, xb))) + span
			var yy: float = row_y[y]
			var row := y * w
			for xr in range(x_lo, x_hi + 1):
				var xi := posmod(xr, w)
				var px := st * cosl[xi] * radius
				var pz := -st * sinl[xi] * radius
				var vx := px - pa.x
				var vy := yy * radius - pa.y
				var vz := pz - pa.z
				var t := 0.0
				if ab2 > 1.0e-9:
					t = clampf((vx * ab.x + vy * ab.y + vz * ab.z) / ab2, 0.0, 1.0)
				var qx := vx - ab.x * t
				var qy := vy - ab.y * t
				var qz := vz - ab.z * t
				var d := sqrt(qx * qx + qy * qy + qz * qz)
				if d > reach_m:
					continue
				var i := row + xi
				if want_bed:
					# El agua de la orilla es la del cauce que la baña, el del borde más próximo, como
					# en la imagen de distancias. Con el eje, un arroyo le ganaba la orilla a un río ancho.
					var rank := d - lerpf(half0, half1, t) if water else d
					if rank >= best[i]:
						continue
					best[i] = rank
					if water:
						var f := smoothstep(0.40, 0.60, t) if fall else t
						out[i] = maxf(0.0, lerpf(bed0, bed1, f) - sea_h)
					else:
						out[i] = (height_min + height_span - lerpf(bed0, bed1, t)) / height_span
				else:
					# Distancia al BORDE del cauce, no al eje: así el fondo sale plano y del ancho
					# que toca sin que el grafo tenga que saber nada de anchuras. Escalada por el
					# alcance del valle de este río (ver rasterize).
					var half := lerpf(half0, half1, t)
					var local_range := clampf(valley.x + valley.y * half, 1.0, range_m)
					# En un arroyo la propia rampa ya aporta varios metros de
					# agua. Acortar el fondo plano, salvo junto a los polos,
					# donde la proyección separa mucho las filas.
					if bank > 0.0 and half < 12.0:
						half = flat_half(half, yy)
					var edge := maxf(d - half, 0.0) / local_range
					if 1.0 - edge <= out[i]:
						continue
					out[i] = 1.0 - edge
					# Las cuatro caras que comparten un vértice mojado. Se guarda
					# también el tramo para orientar el flujo sin buscarlo por frame.
					if edge * range_m < bank and y > 0 and y < h - 1:
						var left := row + posmod(xi - 1, w)
						cells[i] = k
						cells[i - w] = k
						cells[left] = k
						cells[left - w] = k
	return out


## Semianchura del fondo plano que se talla para un cauce, con 'y' la componente polar unitaria.
static func flat_half(half: float, y: float) -> float:
	if half >= 12.0:
		return half
	var shrink := 2.0 * (1.0 - smoothstep(5.0, 12.0, half))
	return maxf(2.5, half - shrink * (1.0 - smoothstep(0.72, 0.87, absf(y))))


## Un afluente alto junto a un cauce bajo puede elevar un vértice compartido y
## crear una presa al interpolar, aunque los extremos de ambos tramos desciendan.
## Se recorren las celdas que cruza cada eje. Si las dos aristas de cada eje
## coordenado bajan en el sentido del flujo, también baja su interpolación bilineal.
static func _drain_grid(levels: PackedFloat32Array, size: Vector2i, seg: PackedFloat32Array,
		hs: Vector2i, pool_start: int) -> void:
	var links := {}
	for o in range(0, seg.size(), 8):
		# Cada laguna ocupa dos tramos. Solo el segundo puede caer hacia la salida.
		var basin := o >= pool_start * 8 and (o - pool_start * 8) % 16 == 0
		var a := Vector2(seg[o] * size.x / hs.x, node_v(cos(PI * seg[o + 1] / hs.y)) * size.y)
		var b := Vector2(seg[o + 2] * size.x / hs.x, node_v(cos(PI * seg[o + 3] / hs.y)) * size.y)
		var delta := b - a
		var cell := Vector2i(a.floor())
		var end := Vector2i(b.floor())
		var step := Vector2i(delta.sign())
		var tx := (cell.x + int(step.x > 0) - a.x) / delta.x if step.x != 0 else INF
		var ty := (cell.y + int(step.y > 0) - a.y) / delta.y if step.y != 0 else INF
		while true:
			var row := clampi(cell.y, 0, size.y - 2) * size.x
			var left := row + posmod(cell.x, size.x)
			var right := row + posmod(cell.x + 1, size.x)
			var lower := size.x
			if basin:
				# Un ciclo iguala las cuatro cotas aunque otro cauce comparta un vértice.
				_link(links, left, right)
				_link(links, right, right + lower)
				_link(links, right + lower, left + lower)
				_link(links, left + lower, left)
			elif step.x != 0:
				var u := left if step.x > 0 else right
				var v := right if step.x > 0 else left
				_link(links, u, v)
				_link(links, u + lower, v + lower)
			if not basin and step.y != 0:
				var u := 0 if step.y > 0 else lower
				_link(links, left + u, left + lower - u)
				_link(links, right + u, right + lower - u)
			if cell == end:
				break
			if cell.y == end.y or (cell.x != end.x and tx < ty):
				cell.x += step.x
				tx += 1.0 / absf(delta.x)
			else:
				cell.y += step.y
				ty += 1.0 / absf(delta.y)

	# Solo se propagan descensos. En un ciclo de celdas comparten el mínimo.
	var queue := links.keys()
	var head := 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		for j: int in links[i]:
			if levels[j] > levels[i]:
				levels[j] = levels[i]
				if links.has(j):
					queue.append(j)


static func _link(links: Dictionary, a: int, b: int) -> void:
	if not links.has(a):
		links[a] = []
	if not links[a].has(b):
		links[a].append(b)


## Dirección de una coordenada de téxel fraccionaria del mapa de hidrología (convención acos, la de
## WorldMapData).
static func hydro_dir(px: float, py: float, w: int, h: int) -> Vector3:
	var theta := clampf(py / h, 0.0, 1.0) * PI
	var lon := (px / w - 0.5) * TAU
	var st := sin(theta)
	return Vector3(st * cos(lon), cos(theta), -st * sin(lon))


## Distancia (m) al río más cercano en la dirección [up] desde el centro del planeta, con la red de
## Planet.get_river_network() (su campo "dist" y su "carve_range"). INF sin red o lejos de todo río.
## Usa la latitud polinómica del mapa de alturas del vóxel, no las UV del mapa del mundo.
static func distance_at(rivers: Dictionary, up: Vector3) -> float:
	if rivers.is_empty() or not rivers.has("dist"):
		return INF
	var uv := Vector2(fposmod(0.5 - atan2(up.z, up.x) / TAU, 1.0), node_v(up.y))
	var value := sample(rivers.dist, uv)
	if value <= 0.0:
		return INF
	return (1.0 - value) * float(rivers.carve_range)


## Altura sobre el mar, en metros. Se consulta también en las orillas para
## reconstruir la superficie hasta que entre en el terreno.
static func level_at(rivers: Dictionary, up: Vector3) -> float:
	if not rivers.has("sea_radius"):
		return 0.0
	var uv := Vector2(fposmod(0.5 - atan2(up.z, up.x) / TAU, 1.0), node_v(up.y))
	return sample(rivers.bed, uv)


## Radio de la superficie fluvial en coordenadas del planeta, o cero en tierra,
## en cuevas profundas y donde el agua ya la aporta el océano. Coste constante.
static func surface_at(rivers: Dictionary, local: Vector3) -> float:
	if not rivers.has("sea_radius"):
		return 0.0
	var up := local.normalized()
	var edge := distance_at(rivers, up)
	var bank := float(rivers.bank_width)
	if edge >= bank:
		return 0.0
	var depth := float(rivers.channel_depth)
	var floor_h := lerpf(-depth, float(rivers.bank_height), smoothstep(0.0, bank, edge))
	if floor_h > 0.0:
		return 0.0
	var level := level_at(rivers, up)
	var surface := float(rivers.sea_radius) + level
	if level <= 0.01 or local.length() < surface - depth - 1.5:
		return 0.0
	return surface


## La red es fija. Para buscar agua o colocar peces basta mirar la celda del observador.
## En cada celda entran todos los tramos cuya caja, ampliada por la semianchura máxima
## del tramo y el alcance de la consulta, la toca. En coordenadas del planeta no hay
## que tratar aparte los polos ni la costura del mapa.
const CHANNEL_CELL := 512.0
const CHANNEL_REACH := 64.0


static func index_channels(rivers: Dictionary) -> void:
	var seg: PackedFloat32Array = rivers.seg
	var size: Vector2i = rivers.hydro_size
	var radius: float = rivers.radius
	var cells := {}
	for k in seg.size() / 8:
		var o := k * 8
		var a := hydro_dir(seg[o], seg[o + 1], size.x, size.y) * radius
		var b := hydro_dir(seg[o + 2], seg[o + 3], size.x, size.y) * radius
		var pad := Vector3.ONE * (CHANNEL_REACH + maxf(seg[o + 6], seg[o + 7]))
		var lo := Vector3i(((a.min(b) - pad) / CHANNEL_CELL).floor())
		var hi := Vector3i(((a.max(b) + pad) / CHANNEL_CELL).floor())
		for z in range(lo.z, hi.z + 1):
			for y in range(lo.y, hi.y + 1):
				for x in range(lo.x, hi.x + 1):
					# Conserva el orden original para desempatar en cruces y confluencias.
					cells.get_or_add(Vector3i(x, y, z), []).append(k)
	rivers.channel_cells = cells


## Cauce al alcance, medido contra los segmentos originales. Para interacciones de pocos metros
## no basta la imagen: su interpolación puede alejar una ribera real más allá del alcance.
## Devuelve la distancia al borde y una dirección dentro del cauce, o {} si ninguno está cerca.
static func nearby_channel_at(rivers: Dictionary, up: Vector3, reach: float) -> Dictionary:
	var seg: PackedFloat32Array = rivers.get("seg", PackedFloat32Array())
	var size: Vector2i = rivers.get("hydro_size", Vector2i.ZERO)
	var radius := float(rivers.get("radius", 0.0))
	if seg.is_empty() or size.x <= 0 or size.y <= 0 or radius <= 0.0:
		return {}
	# La imagen sobrestima la distancia como mucho un téxel
	# (11 m medidos contra los tramos): con tres de margen, si dice que no hay cauce, no lo hay.
	if rivers.has("dist"):
		var margin := 3.0 * TAU * radius / float((rivers.dist as Image).get_width())
		if reach + margin < float(rivers.get("carve_range", 0.0)) and distance_at(rivers, up) > reach + margin:
			return {}
	var point := up.normalized() * radius
	var best := reach
	var channel := {}
	# Sin índice o para búsquedas más amplias, se recorre la red completa.
	var candidates: Variant = seg.size() / 8
	if reach <= CHANNEL_REACH and rivers.has("channel_cells"):
		candidates = rivers.channel_cells.get(Vector3i((point / CHANNEL_CELL).floor()), [])
	for k: int in candidates:
		var o := k * 8
		var a := hydro_dir(seg[o], seg[o + 1], size.x, size.y) * radius
		var b := hydro_dir(seg[o + 2], seg[o + 3], size.x, size.y) * radius
		var ab := b - a
		var t := 0.0 if ab.length_squared() < 0.0001 else clampf(
			(point - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var axis := a + ab * t
		var half := lerpf(seg[o + 6], seg[o + 7], t)
		var edge := maxf(point.distance_to(axis) - half, 0.0)
		if edge > best:
			continue
		best = edge
		channel = {"distance": edge, "direction": axis.normalized(),
			"tangent": ab.slide(axis.normalized()).normalized(), "half_width": half,
			"start": a, "end": b}
	return channel


## Bilineal como SdfSphereHeightmap. El téxel x está en x/ancho, sin desfase de medio téxel.
static func sample(img: Image, uv: Vector2) -> float:
	var x := uv.x * img.get_width()
	var y := uv.y * img.get_height()
	var ix := int(floor(x))
	var iy := int(floor(y))
	var a := img.get_pixel(wrapi(ix, 0, img.get_width()), clampi(iy, 0, img.get_height() - 1)).r
	var b := img.get_pixel(wrapi(ix + 1, 0, img.get_width()), clampi(iy, 0, img.get_height() - 1)).r
	var c := img.get_pixel(wrapi(ix, 0, img.get_width()), clampi(iy + 1, 0, img.get_height() - 1)).r
	var d := img.get_pixel(wrapi(ix + 1, 0, img.get_width()), clampi(iy + 1, 0, img.get_height() - 1)).r
	return lerpf(lerpf(a, b, x - floor(x)), lerpf(c, d, x - floor(x)), y - floor(y))


## Fila normalizada que SdfSphereHeightmap asigna a una componente Y (unitaria). Medido contra el
## nodo, no documentado: encaja hasta el sexto decimal en todo el barrido de latitudes.
static func node_v(y: float) -> float:
	return 0.5 - (y + y * y * y) * 0.25


## Inversa de node_v: raíz real de y^3 + y = c por Cardano.
static func inv_node_v(v: float) -> float:
	var c := 2.0 - 4.0 * v
	var q := sqrt(c * c * 0.25 + 1.0 / 27.0)
	var lo := c * 0.5 + q
	var hi := c * 0.5 - q
	return signf(lo) * pow(absf(lo), 1.0 / 3.0) + signf(hi) * pow(absf(hi), 1.0 / 3.0)

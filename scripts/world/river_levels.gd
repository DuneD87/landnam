class_name RiverLevels extends RefCounted

## Cota del AGUA de cada tramo de río, medida sobre el terreno real (el generador sin ríos), no sobre
## el mapa de hidrología.
##
## El mapa de hidrología tiene un píxel cada ~90 m y el cauce no pasa por los centros de sus celdas
## (suavizado, meandros, Catmull-Rom): con su cota el agua quedaba metros por encima del terreno real
## en muchos sitios, y el tallado (que solo excava) no podía arreglarlo. Aquí se muestrea la superficie
## en cada nodo del cauce, de orilla a orilla, y el agua va 'bank_height' por debajo del punto más
## bajo. Después:
##   - aguas abajo nunca sube (mínimo con los de aguas arriba): donde el terreno remonta, el río lo
##     atraviesa en garganta;
##   - el corte tiene tope ('level_max_cut'): pasado ese punto el agua se queda más alta y el grafo
##     levanta una ribera bajo ella (relleno), en vez de abrir un cañón de cientos de metros.
## Sustituye seg[4] y seg[5] (antes, cota del lecho) por la cota del agua en cada extremo.
##
## La red une los ejes: un afluente llegaba hasta el centro del río que lo recibe, a veces tras
## cientos de metros por dentro de su cauce y con la cota de la ladera, así que su agua quedaba
## colgada sobre la del otro. Desde que su eje cruza la orilla ('_join_banks') toma la cota del río
## que lo recibe: si llega alto, cae en un salto en la misma orilla.

const _OFFSETS := [-1.2, -0.6, 0.0, 0.6, 1.2]


## Cuántos nodos aguas arriba de la confluencia se busca la orilla del río que recibe.
const _JOIN_NODES := 24


## Resuelve net.seg en el sitio. Al final van las lagunas de cabecera, desde net.pool_start.
static func resolve(generator: VoxelGeneratorGraph, net: Dictionary, hs: Vector2i,
		radius: float, sea_h: float, cfg: Dictionary) -> void:
	var seg: PackedFloat32Array = net.seg
	var count := seg.size() / 8
	net.pool_start = count
	if count == 0 or generator == null:
		return
	var t0 := Time.get_ticks_msec()
	var bank_h := float(cfg.get("bank_height", 1.5))
	var max_cut := float(cfg.get("level_max_cut", 40.0))

	# Nodos por extremo. El meridiano de cierre comparte la misma clave.
	var node_of := {}
	var dirs := PackedVector3Array()
	var tang := PackedVector3Array()
	var half := PackedFloat32Array()
	var guess := PackedFloat32Array()
	var ends := PackedInt32Array()
	ends.resize(count * 2)
	for k in count:
		var o := k * 8
		for e in 2:
			var key := Vector2i(roundi(seg[o + e * 2] * 64.0), roundi(seg[o + e * 2 + 1] * 64.0))
			key.x = posmod(key.x, hs.x * 64)
			var id: int = node_of.get(key, -1)
			if id < 0:
				id = dirs.size()
				node_of[key] = id
				dirs.append(RiverField.hydro_dir(seg[o + e * 2], seg[o + e * 2 + 1], hs.x, hs.y))
				tang.append(Vector3.ZERO)
				half.append(0.0)
				guess.append(seg[o + 4 + e])
			ends[k * 2 + e] = id
			half[id] = maxf(half[id], seg[o + 6 + e])
	var n := dirs.size()
	for k in count:
		var a := ends[k * 2]
		var b := ends[k * 2 + 1]
		var d := (dirs[b] - dirs[a]).normalized() * seg[k * 8 + 6]
		tang[a] += d
		tang[b] += d

	# Orden de aguas arriba a aguas abajo (cada tramo va de a, aguas arriba, a b).
	var indeg := PackedInt32Array()
	indeg.resize(n)
	var outs := []
	outs.resize(n)
	for i in n:
		outs[i] = PackedInt32Array()
	for k in count:
		var a := ends[k * 2]
		var b := ends[k * 2 + 1]
		if a == b:
			continue
		outs[a].append(b)
		indeg[b] += 1
	var order := PackedInt32Array()
	for i in n:
		if indeg[i] == 0:
			order.append(i)
	# Guardar los nacimientos antes de consumir los grados de entrada.
	var sources := order.duplicate()
	var head := 0
	while head < order.size():
		var i := order[head]
		head += 1
		for b in outs[i]:
			indeg[b] -= 1
			if indeg[b] == 0:
				order.append(b)
	if order.size() < n:
		# Ciclos por claves que coinciden: los que falten se tratan al final, sin orden.
		var seen := PackedByteArray()
		seen.resize(n)
		for i in order:
			seen[i] = 1
		for i in n:
			if seen[i] == 0:
				order.append(i)

	# Encaje en el fondo real del valle: el trazado sale de un mapa de ~90 m por píxel (más el
	# suavizado y los meandros), y en un valle estrecho eso lo deja en la ladera. Cada nodo se mueve
	# en horizontal, perpendicular al cauce, hasta el punto más bajo cerca (con una pequeña
	# preferencia por no moverse), y los desplazamientos se suavizan a lo largo del río.
	var buf := VoxelBuffer.new()
	buf.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buf.create(1, 1, 1)
	var calls := 0
	var sides := PackedVector3Array()
	sides.resize(n)
	for i in n:
		var up := dirs[i]
		var side := tang[i].cross(up)
		if side.length_squared() < 1.0e-12:
			side = up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT)
		sides[i] = side.normalized()
	var snap_reach := float(cfg.get("snap_reach", 40.0))
	var snap_step := float(cfg.get("snap_step", 6.0))
	var snap_cost := float(cfg.get("snap_cost", 0.04))
	var shift := PackedFloat32Array()
	shift.resize(n)
	if snap_reach > 0.0:
		var ups := []
		ups.resize(n)
		for i in n:
			ups[i] = PackedInt32Array()
		for i in n:
			for b in outs[i]:
				ups[b].append(i)
		for i in n:
			var reach := snap_reach + half[i] * 2.0
			var steps := int(ceil(reach / snap_step))
			var best := INF
			var h := guess[i]
			for j in range(-steps, steps + 1):
				var o := j * reach / steps
				var dir := (dirs[i] * radius + sides[i] * o).normalized()
				var r := _surface(generator, buf, dir, radius, h)
				calls += int(r.y)
				h = r.x
				var score := r.x + snap_cost * absf(o)
				if score < best:
					best = score
					shift[i] = o
		for it in 3:
			var nxt := shift.duplicate()
			for i in n:
				var sum := shift[i] * 2.0
				var wsum := 2.0
				for b in outs[i]:
					sum += shift[b]
					wsum += 1.0
				for u in ups[i]:
					sum += shift[u]
					wsum += 1.0
				nxt[i] = sum / wsum
			shift = nxt
		for i in n:
			dirs[i] = (dirs[i] * radius + sides[i] * shift[i]).normalized()
		# Extremos de los tramos a la nueva posición (coordenadas de téxel de hidrología).
		for k in count:
			var o := k * 8
			for e in 2:
				var d := dirs[ends[k * 2 + e]]
				var pos := _hydro_pos(d, hs, seg[o + e * 2])
				seg[o + e * 2] = pos.x
				seg[o + e * 2 + 1] = pos.y
	var shifts := shift.duplicate()
	for i in n:
		shifts[i] = absf(shifts[i])
	shifts.sort()
	print("[rivers] encaje en el fondo del valle: desplazamiento p50 %.0f p90 %.0f máx %.0f m" % [
		shifts[n / 2], shifts[n * 9 / 10], shifts[n - 1]])

	var joins := _join_banks(seg, hs, radius, dirs, ends, half, outs, order,
		maxi(int(cfg.get("channel_subdivide", 1)), 1), TAU * radius / Vector2i(cfg.get("bed_size", Vector2i(2048, 1024))).x)
	if not joins.is_empty():
		count = seg.size() / 8
		for i in range(n, dirs.size()):
			var from: int = joins[i].from
			shift.append(0.0)
			sides.append((dirs[i] - dirs[from]).cross(dirs[i]).normalized())
			guess.append(guess[from])
		n = dirs.size()

	# Terreno más bajo de orilla a orilla (un poco más allá del borde, para que la ribera también
	# quede por encima del agua).
	var tmin := PackedFloat32Array()
	tmin.resize(n)
	for i in n:
		var up := dirs[i]
		var side := sides[i]
		var m := INF
		var h := guess[i]
		for s: float in _OFFSETS:
			var dir := (up * radius + side * (s * half[i])).normalized()
			var r := _surface(generator, buf, dir, radius, h)
			calls += int(r.y)
			m = minf(m, r.x)
		tmin[i] = m

	var dem_err := PackedFloat32Array()
	for i in n:
		dem_err.append(tmin[i] - guess[i])
	dem_err.sort()
	print("[rivers] terreno real - lecho viejo: p1 %.1f p10 %.1f p50 %.1f p90 %.1f p99 %.1f m" % [
		dem_err[n / 100], dem_err[n / 10], dem_err[n / 2], dem_err[n * 9 / 10], dem_err[n * 99 / 100]])

	var level := PackedFloat32Array()
	level.resize(n)
	for i in n:
		level[i] = tmin[i] - bank_h
	for i in order:
		for b in outs[i]:
			level[b] = minf(level[b], level[i])
	var cut := PackedFloat32Array()
	for i in n:
		cut.append(tmin[i] - bank_h - level[i])
	cut.sort()
	print("[rivers] corte sobre terreno real (sin tope): p50 %.1f p90 %.1f p99 %.1f máx %.1f m" % [
		cut[n / 2], cut[n * 9 / 10], cut[n * 99 / 100], cut[n - 1]])
	# Nunca levantar un valle entero hasta la cota de una divisoria. Donde no sea
	# posible limitar a la vez la excavación y el relleno, se excava la garganta.
	var max_fill := float(cfg.get("level_max_fill", 4.0))
	var raised := 0
	var max_raise := 0.0
	for idx in range(order.size() - 1, -1, -1):
		var i := order[idx]
		var want := minf(tmin[i] - bank_h - max_cut, level[i] + max_fill)
		for b in outs[i]:
			want = maxf(want, level[b])
		if want > level[i]:
			level[i] = want
		var over := level[i] - (tmin[i] - bank_h)
		if over > 0.5:
			raised += 1
			max_raise = maxf(max_raise, over)

	# Pendiente máxima del agua: sin esto el nivel se queda plano mientras el terreno remonta y luego
	# cae de golpe donde el terreno vuelve a bajar (rampas de agua). Solo se BAJA el nivel aguas arriba
	# de cada caída (el cauce se talla un poco más), así que sigue sin flotar. Los ríos anchos van más
	# tendidos que los arroyos. Hacia el mar la rampa termina en su nivel, no en el fondo marino.
	var slope_k := float(cfg.get("water_slope_k", 0.8))
	var slope_lo := float(cfg.get("water_slope_min", 0.02))
	var slope_hi := float(cfg.get("water_slope_max", 0.10))
	# Tope de lo que se baja cada nodo: un río de montaña con más pendiente media que el límite no se
	# entierra (rápidos), solo se reparten los escalones.
	var max_lower := float(cfg.get("water_max_lower", 15.0))
	var env := level.duplicate()
	var lowered := PackedFloat32Array()
	lowered.resize(n)
	# La segunda pasada parte de la cota definitiva del río que recibe a cada afluente.
	for step in 2:
		for i: int in joins:
			var join: Dictionary = joins[i]
			# El punto más cercano del río puede quedar aguas abajo de la confluencia, más bajo que ella.
			level[i] = clampf(lerpf(level[join.a], level[join.b], join.t), level[join.mouth], maxf(level[join.mouth], level[join.from]))
		for idx in range(order.size() - 1, -1, -1):
			var i := order[idx]
			var s_max := clampf(slope_k / maxf(half[i], 1.0), slope_lo, slope_hi)
			for b in outs[i]:
				var lim := maxf(level[b], sea_h - 1.0) + s_max * (dirs[b] - dirs[i]).length() * radius
				lim = maxf(lim, env[i] - max_lower)
				if level[i] > lim:
					level[i] = lim
			lowered[i] = env[i] - level[i]
	for i in order:
		for b in outs[i]:
			level[b] = minf(level[b], level[i])
	var low_sorted := lowered.duplicate()
	low_sorted.sort()
	print("[rivers] pendiente del agua limitada: bajada extra p50 %.1f p90 %.1f p99 %.1f máx %.1f m" % [
		low_sorted[n / 2], low_sorted[n * 9 / 10], low_sorted[n * 99 / 100], low_sorted[n - 1]])

	var diffs := PackedFloat32Array()
	for k in count:
		var o := k * 8
		var a := ends[k * 2]
		var b := ends[k * 2 + 1]
		diffs.append(level[a] - seg[o + 4])
		seg[o + 4] = maxf(sea_h, level[a])
		seg[o + 5] = maxf(sea_h, level[b])
	diffs.sort()
	var m2 := diffs.size()
	var slopes := PackedFloat32Array()
	for k in count:
		var o := k * 8
		var len_m := (dirs[ends[k * 2 + 1]] - dirs[ends[k * 2]]).length() * radius
		slopes.append((seg[o + 4] - seg[o + 5]) / maxf(len_m, 1.0))
	slopes.sort()
	print("[rivers] pendiente del agua por tramo: p50 %.3f p90 %.3f p99 %.3f máx %.3f" % [
		slopes[m2 / 2], slopes[m2 * 9 / 10], slopes[m2 * 99 / 100], slopes[m2 - 1]])
	print(("[rivers] cota del agua sobre terreno real: %d nodos, %d muestras en %.1f s; respecto al " +
		"lecho viejo p10 %.1f p50 %.1f p90 %.1f m; %d nodos con ribera levantada (máx %.1f m)") % [n,
		calls, (Time.get_ticks_msec() - t0) / 1000.0, diffs[m2 / 10], diffs[m2 / 2], diffs[m2 * 9 / 10],
		raised, max_raise])
	net.pool_start = count
	var pool_radius := float(cfg.get("source_pool_radius", 0.0))
	if pool_radius > 0.0:
		# Índice local de tramos cercanos para no excavar la laguna sobre otro
		# cauce, que puede estar a una cota muy distinta al otro lado de una loma.
		var bucket_size := maxf(200.0, pool_radius * 6.0)
		var buckets := {}
		for i in n:
			var key := Vector3i((dirs[i] * radius / bucket_size).floor())
			if not buckets.has(key):
				buckets[key] = []
			buckets[key].append(i)
		for i in sources:
			if outs[i].is_empty():
				continue
			var up := dirs[i]
			var upstream := (up - dirs[outs[i][0]]).slide(up).normalized()
			if upstream.is_zero_approx():
				continue
			var key := Vector3i((up * radius / bucket_size).floor())
			var nearby: Array[Vector3] = []
			for x in range(-1, 2):
				for y in range(-1, 2):
					for z in range(-1, 2):
						for j: int in buckets.get(key + Vector3i(x, y, z), []):
							if j == i or up.distance_to(dirs[j]) * radius > bucket_size:
								continue
							for b in outs[j]:
								nearby.append(dirs[j] * radius)
								nearby.append(dirs[b] * radius)
			_add_pool(generator, buf, seg, hs, radius, up, upstream,
				maxf(sea_h, level[i]), half[i], pool_radius, nearby)
	net.seg = seg


## Busca dónde entra por primera vez el eje de cada afluente en el cauce del río que lo recibe y pone
## ahí un nodo. De ese nodo a la confluencia el agua es la del río: los tramos siguen excavando el
## mismo cauce, pero sus cotas se copian de él. Devuelve, por nodo y de aguas arriba a aguas abajo,
## el tramo del río (nodos 'a' y 'b', fracción 't') que da la cota y el nodo anterior ('from').
## La última arista del afluente ('subdivide' tramos) se abre hasta la anchura del río: antes de la
## orilla conserva la suya.
## 'reach': a menos de un píxel del mapa de cotas de la orilla no caben dos alturas, y un afluente que
## llegaba casi en paralelo se derramaba por todo el costado. El cambio de cota ocurre antes.
static func _join_banks(seg: PackedFloat32Array, hs: Vector2i, radius: float,
		dirs: PackedVector3Array, ends: PackedInt32Array, half: PackedFloat32Array, outs: Array,
		order: PackedInt32Array, subdivide: int, reach: float) -> Dictionary:
	var n := dirs.size()
	var into := []
	into.resize(n)
	for i in n:
		into[i] = PackedInt32Array()
	for k in ends.size() / 2:
		if ends[k * 2] != ends[k * 2 + 1]:
			into[ends[k * 2 + 1]].append(k)
	# El río que sigue tras una confluencia es el que llega más ancho.
	var stem := PackedInt32Array()
	stem.resize(n)
	stem.fill(-1)
	for i in n:
		for k: int in into[i]:
			var best := stem[i]
			if best < 0 or Vector2(seg[k * 8 + 7], seg[k * 8 + 6]) > Vector2(seg[best * 8 + 7], seg[best * 8 + 6]):
				stem[i] = k
	var joins := {}
	var count := 0
	for i in n:
		if into[i].size() < 2:
			continue
		# El río que recibe, aguas arriba y aguas abajo de la confluencia.
		var host := PackedInt32Array()
		var at := i
		for hop in _JOIN_NODES:
			var k := stem[at]
			if k < 0:
				break
			host.append(k)
			at = ends[k * 2]
		at = i
		for hop in _JOIN_NODES:
			if outs[at].is_empty():
				break
			var next: int = outs[at][0]
			for k: int in into[next]:
				if ends[k * 2] == at:
					host.append(k)
			at = next
		for last: int in into[i].duplicate():
			if last == stem[i]:
				continue
			# Tramos del afluente, desde la confluencia hacia arriba.
			var path := PackedInt32Array()
			var up := last
			while up >= 0 and path.size() < _JOIN_NODES:
				path.append(up)
				up = stem[ends[up * 2]]
			for j in range(path.size() - 1, -1, -1):
				var k := path[j]
				var from := ends[k * 2]
				var b := ends[k * 2 + 1]
				var hit := _entry(dirs[from] * radius, dirs[b] * radius, host, dirs, ends, half, radius, reach)
				if hit.is_empty():
					continue
				count += 1
				var taper := mini(subdivide, path.size())
				var own := seg[path[taper - 1] * 8 + 6]
				var prev := from
				if hit.at > 0.0:
					var id := dirs.size()
					var o := k * 8
					dirs.append(dirs[from].slerp(dirs[b], hit.at))
					half.append(lerpf(seg[o + 6], seg[o + 7], hit.at))
					var pos := _hydro_pos(dirs[id], hs, seg[o])
					# De la orilla a la confluencia, con la anchura que ya tenía.
					seg.append_array([pos.x, pos.y, seg[o + 2], seg[o + 3], seg[o + 4], seg[o + 5], half[id], seg[o + 7]])
					ends.append_array([id, b])
					var rest := ends.size() / 2 - 1
					var arrivals: PackedInt32Array = into[b]
					arrivals[arrivals.find(k)] = rest
					into[b] = arrivals
					into.append(PackedInt32Array([k]))
					stem.append(k)
					if stem[b] == k:
						stem[b] = rest
					seg[o + 2] = pos.x
					seg[o + 3] = pos.y
					seg[o + 7] = half[id]
					ends[k * 2 + 1] = id
					var next: PackedInt32Array = outs[from]
					next[next.find(b)] = id
					outs[from] = next
					outs.append(PackedInt32Array([b]))
					order.insert(order.find(from) + 1, id)
					for m in range(j, taper):
						for q in [6, 7]:
							seg[path[m] * 8 + q] = minf(seg[path[m] * 8 + q], own)
					hit.from = from
					hit.mouth = i
					joins[id] = hit
					prev = id
				# Los nodos que ya están dentro del cauce.
				for m in range(j - 1, -1, -1):
					var node := ends[path[m] * 2]
					var inside := _entry(dirs[node] * radius, dirs[node] * radius, host, dirs, ends, half, radius, INF)
					inside.from = prev
					inside.mouth = i
					joins[node] = inside
					prev = node
				break
	print("[rivers] %d afluentes toman la cota del río que los recibe desde su orilla (%d nodos)" % [count, joins.size()])
	return joins


## Primer punto de a-b dentro de los cauces de 'host': fracción 'at', y el tramo y la fracción del
## río en ese punto. {} si no entra. 'reach': margen por fuera de la orilla.
static func _entry(a: Vector3, b: Vector3, host: PackedInt32Array, dirs: PackedVector3Array,
		ends: PackedInt32Array, half: PackedFloat32Array, radius: float, reach := 0.0) -> Dictionary:
	var steps := maxi(2, ceili(a.distance_to(b) / 2.0))
	for s in steps + 1:
		var at := float(s) / steps
		var p := a.lerp(b, at)
		var nearest := INF
		var found := {}
		for k in host:
			var u := dirs[ends[k * 2]] * radius
			var uv := dirs[ends[k * 2 + 1]] * radius - u
			var t := clampf((p - u).dot(uv) / maxf(uv.length_squared(), 1.0e-6), 0.0, 1.0)
			var edge := p.distance_to(u + uv * t) - lerpf(half[ends[k * 2]], half[ends[k * 2 + 1]], t)
			if edge <= reach and edge < nearest:
				nearest = edge
				found = {"at": at, "a": ends[k * 2], "b": ends[k * 2 + 1], "t": t}
		if not found.is_empty():
			return found
	return {}


## Prolongar el nacimiento aguas arriba con dos tramos de agua quieta. El más
## ancho forma la cubeta, el otro redondea una ensenada lateral. La salida tiene
## exactamente la cota, posición y anchura del primer tramo del río.
static func _add_pool(generator: VoxelGeneratorGraph, buf: VoxelBuffer, seg: PackedFloat32Array,
		hs: Vector2i, radius: float, up: Vector3, upstream: Vector3, water: float,
		half: float, pool_radius: float, nearby: Array[Vector3]) -> void:
	var origin := up * radius
	var width := pool_radius * clampf(half / 5.0, 0.8, 1.25)
	var best := INF
	var axis := upstream
	var bend := sin(origin.dot(Vector3(0.041, 0.073, 0.057)))
	# Buscar una depresión abrigada. Penalizar sobre todo las orillas bajas
	# que obligarían a levantar un dique para sostener el agua.
	for angle: float in [0.0, -0.5, 0.5, -1.0, 1.0]:
		var along := upstream.rotated(up, angle)
		var center := origin + along * width * 1.6
		var side := up.cross(along) * width
		var cost := absf(angle) * 4.0
		var tip := center + along * width * 0.75 + side * bend * 0.8
		for j in range(0, nearby.size(), 2):
			var close := Geometry3D.get_closest_points_between_segments(center, tip, nearby[j], nearby[j + 1])
			cost += 12.0 * maxf(0.0, width + 24.0 - close[0].distance_to(close[1]))
		for point: Vector3 in [center, center + side, center - side, center + along * width]:
			var ground := _surface(generator, buf, point.normalized(), radius, water).x
			var bank := ground - water - 2.0
			cost += maxf(bank, -3.0 * bank)
		if cost < best:
			best = cost
			axis = along
	# En roca escarpada se excava una poza más pequeña. La asimetría procede
	# de la posición, sin consumir el generador aleatorio de la partida.
	width *= lerpf(1.0, 0.7, smoothstep(25.0, 125.0, best))
	var center := origin + axis * (1.6 * width)
	var inlet := center + (axis * 0.75 + up.cross(axis) * bend * 0.8) * width
	var outlet := _hydro_pos(up, hs, hs.x * 0.5)
	var mid := _hydro_pos(center.normalized(), hs, outlet.x)
	var tip := _hydro_pos(inlet.normalized(), hs, mid.x)
	seg.append_array([tip.x, tip.y, mid.x, mid.y, water, water, width * 0.7, width])
	seg.append_array([mid.x, mid.y, outlet.x, outlet.y, water, water, width, half])


## Mantiene la longitud desenvolvida en el lado de la costura del extremo vecino.
static func _hydro_pos(d: Vector3, hs: Vector2i, near_x: float) -> Vector2:
	var x := (atan2(-d.z, d.x) / TAU + 0.5) * hs.x
	x += roundf((near_x - x) / hs.x) * hs.x
	return Vector2(x, acos(clampf(d.y, -1.0, 1.0)) / PI * hs.y)


## Altura de la superficie sobre 'radius' en 'dir' (Newton sobre la SDF, que es casi una distancia
## en vertical). Devuelve (altura, llamadas al generador).
static func _surface(generator: VoxelGeneratorGraph, buf: VoxelBuffer, dir: Vector3, radius: float,
		h0: float) -> Vector2:
	var h := h0
	var calls := 0
	for it in 8:
		var p := dir * (radius + h)
		var c := Vector3i(p.round())
		generator.generate_block(buf, c, 0)
		calls += 1
		var s := buf.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)
		# El punto redondeado no es el pedido: se corrige por lo que se ha movido en vertical.
		s -= (Vector3(c) - p).dot(dir)
		h -= clampf(s, -200.0, 200.0)
		if absf(s) < 0.2:
			break
	return Vector2(h, calls)

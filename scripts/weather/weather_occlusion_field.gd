class_name WeatherOcclusionField
extends Node3D

## Rejilla de oclusión radial: por cada celda alrededor del jugador lanza un rayo hacia arriba
## buscando un techo y guarda su altura en una textura; el shader oculta las gotas que quedan por
## debajo (no llueve dentro de cuevas, pero sí al aire libre). La textura es RG: R = altura del
## techo (oclusión de lluvia), G = altura de lo primero que toca la lluvia al caer, sea el suelo o un
## tejado (para posar los splashes).
## Del mismo barrido sale open_sky_pos: la celda despejada más cercana, donde WeatherFX emite la
## precipitación cuando el jugador está bajo techo (así se ve llover por la boca de la cueva).

## Celdas por lado. El coste del barrido va con el CUADRADO de esto (un rayo por celda), y el
## borde que se ve (lluvia, niebla, splashes) lo emborronan igualmente la dilatación 5-tap del
## shader de gotas y el PCF 3x3 de la niebla, así que afinar por debajo de ~1,5 m/celda no luce.
@export var grid_resolution: int = 64
## Lado de la rejilla (m), centrada en el jugador. No cuesta rayos: solo engorda la celda
## (grid_size / grid_resolution). Es lo que fija hasta dónde se ve llover por la boca de una
## cueva, porque el emisor se ancla en la celda despejada más cercana y fuera de aquí no hay.
@export var grid_size: float = 100.0
## Altura (m) sobre cada celda desde la que se sondea el techo. El rayo BAJA desde ahí, así que
## tiene que quedar por encima de la roca: si es menor que el espesor de terreno sobre una cueva,
## arrancaría dentro de la montaña y saldría por una cara trasera sin detectar nada.
@export var probe_above: float = 800.0
## Offset de codificación (m): "sin dato" decodifica a -este valor (nunca oculta / nunca posa).
@export var probe_below: float = 60.0
## Distancia (m) que se busca el suelo hacia abajo (para los splashes).
@export var probe_ground: float = 80.0
## Solo el mundo (terreno y grids, también las que se mueven): una criatura no hace de techo ni de suelo.
@export_flags_3d_physics var terrain_mask: int = PhysicsLayers.WORLD
## Cada cuánto (s) se comprueba si toca barrer. La comprobación cuesta UN rayo (el central).
@export var update_interval: float = 0.15
## Cuánto puede alejarse el jugador (m) del centro de la rejilla publicada antes de rebarrer. La
## rejilla vieja no está mal, solo mal encuadrada: sigue midiendo el mundo donde se tomó. Esto
## acota el desencuadre, así que el coste se paga según lo que te mueves y no según el reloj.
@export var resweep_distance: float = 3.0
## Barrido de cortesía (s) aunque no te muevas: recoge cambios del terreno (excavar, construir).
@export var idle_interval: float = 1.5
## Filas de la rejilla reconstruidas por frame (time-slicing); acota el coste por frame.
@export var rows_per_update: int = 8
## Depura los rayos del barrido (VERDE = techo, ROJO = cielo abierto, AZUL = suelo, x-ray). Un rayo
## ROJO atravesando roca = el terreno no tiene colisión ahí, y por esa celda se cuela la
## precipitación. Cuesta lo mismo sondear, pero dibuja ~20k vértices: apágalo para jugar.
@export var debug_draw: bool = false

# Offset (m) sobre el jugador donde arranca el rayo de techo, para no chocar con el suelo de los pies.
const CEILING_START := 1.0
# Lo que se solapa (m) el rayo de suelo con el final del de techo, para no dejar una rendija entre los dos.
const GROUND_OVERLAP := 0.1
# Holgura (m) sobre el radio de la región de suelo. La región se congela al empezar el barrido,
# pero el emisor sigue al jugador todo el rato y los anillos viven medio segundo donde nacieron:
# sin margen, los del borde acabarían en celdas sin dato (canal G a 0) y el shader los descartaría.
const GROUND_SLACK := 8.0

var center: Vector3
var x_axis: Vector3 = Vector3.RIGHT
var z_axis: Vector3 = Vector3.BACK
var up: Vector3 = Vector3.UP

## Lo enciende WeatherFX solo con lluvia activa: añade el rayo de suelo (canal G).
var ground_enabled: bool = false

## Planeta cuyo mar y ríos se miran en el rayo de suelo: el suelo bajo el agua queda sin dato (G = 0),
## así no salen salpicaduras en el lecho; las ondas las pinta el shader del agua. Null = sin agua.
var water_planet: Planet

# Dónde caen de verdad los splashes (lo empuja WeatherFX). El canal G solo lo lee su shader, así
# que fuera de esta región el rayo de suelo no lo mira nadie y no se lanza.
var _ground_center: Vector3
var _ground_radius: float = 0.0

## True si hay techo justo sobre el jugador (cueva/voladizo). Se recalcula al inicio de cada barrido.
var player_occluded: bool = false

## Celda con cielo abierto más cercana al jugador (mundo), publicada al completar el barrido: es
## donde la precipitación puede verse desde dentro de una cueva (la boca). Válida solo si
## has_open_sky; sin ninguna despejada en la rejilla el jugador está demasiado adentro.
var open_sky_pos: Vector3
var has_open_sky: bool = false

var _player: Node3D
var _planet_center: Vector3
var _img: Image
var _tex: ImageTexture
var _accum: float = 999.0
var _idle: float = 999.0
var _debug_im: ImmediateMesh
var _debug_mi: MeshInstance3D

var _row: int = -1
var _w_center: Vector3
var _w_x: Vector3 = Vector3.RIGHT
var _w_z: Vector3 = Vector3.BACK
var _w_up: Vector3 = Vector3.UP
var _w_exclude: Array = []
var _w_inv_span: float = 0.0
var _w_ground: bool = false
var _w_sea_radius: float = 0.0
var _w_rivers: Dictionary = {}
var _w_gu: float = 0.0
var _w_gw: float = 0.0
var _w_ghalf: float = 0.0
var _drawing: bool = false
# Altura normalizada del techo por celda (el canal R) del barrido publicado y del que se está
# haciendo, para exposure_at en CPU.
var _ceil := PackedFloat32Array()
var _ceil_next := PackedFloat32Array()
var _published := false
var _w_open_pos: Vector3
var _w_open_d2: float = INF
var _debug_lines: PackedVector3Array = PackedVector3Array()
var _debug_colors: PackedColorArray = PackedColorArray()


func setup(player: Node3D, planet_center: Vector3) -> void:
	_player = player
	_planet_center = planet_center
	_ground_center = player.global_position   # hasta el primer push de WeatherFX
	var n := maxi(grid_resolution, 2)
	_img = Image.create_empty(n, n, false, Image.FORMAT_RGBAF)
	_img.fill(Color(0, 0, 0.5, 0.5))
	_tex = ImageTexture.create_from_image(_img)
	_ceil.resize(n * n)
	_ceil_next.resize(n * n)
	_create_debug()


func _create_debug() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	_debug_im = ImmediateMesh.new()
	_debug_mi = MeshInstance3D.new()
	_debug_mi.name = "OcclusionDebug"
	_debug_mi.mesh = _debug_im
	_debug_mi.material_override = mat
	_debug_mi.top_level = true
	add_child(_debug_mi)
	_debug_mi.global_transform = Transform3D.IDENTITY
	_debug_mi.visible = false


## Actualiza el centro del planeta tras un rebase de origen flotante; sin esto la radial (up) se
## desalinea porque pos se desplaza con el rebase pero _planet_center se quedaría con el valor viejo.
func set_planet_center(c: Vector3) -> void:
	_planet_center = c
	_row = -1
	has_open_sky = false
	# El barrido publicado está en el marco viejo.
	_published = false


## Cuánto le cae del cielo al punto [p] (mundo), como rain_exposure en los shaders: 0 bajo un techo
## de la rejilla publicada, 1 al aire libre o fuera de ella. [margin]: metros de techo sobre el punto
## que aún no cuentan.
func exposure_at(p: Vector3, margin: float = 0.5) -> float:
	if not _published or _ceil.is_empty():
		return 1.0
	var rel := p - center
	var half := half_size()
	var qx := rel.dot(x_axis) / half
	var qz := rel.dot(z_axis) / half
	var border := maxf(absf(qx), absf(qz))
	if border >= 1.0:
		return 1.0
	var n := _img.get_width()
	var i := clampi(roundi((qx * 0.5 + 0.5) * (n - 1)), 0, n - 1)
	var j := clampi(roundi((qz * 0.5 + 0.5) * (n - 1)), 0, n - 1)
	var c := _ceil[j * n + i]
	if c <= 0.001:
		return 1.0
	var ceiling := c * span() - probe_below
	var covered := smoothstep(margin, margin + 1.0, ceiling - rel.dot(up))
	return 1.0 - covered * (1.0 - smoothstep(0.85, 1.0, border))


## Centro (mundo) y semi-extensión (m) del disco de splashes; el rayo de suelo se limita a ahí.
func set_ground_region(center: Vector3, radius: float) -> void:
	_ground_center = center
	_ground_radius = radius


func get_height_texture() -> Texture2D:
	return _tex


func half_size() -> float:
	return grid_size * 0.5


func span() -> float:
	return probe_above + probe_below


## Reconstruye la rejilla y devuelve true solo el frame en que queda completa (centro/ejes/textura
## nuevos). Entre barridos solo paga el rayo central, que refresca player_occluded y decide si el
## encuadre publicado se ha quedado corto.
func update(delta: float) -> bool:
	if _row < 0:
		_accum += delta
		_idle += delta
		if _accum < update_interval:
			return false
		_accum = 0.0
		if not _compute_frame():
			return false
		if not _should_sweep():
			return false
		_begin_sweep()
	return _advance_sweep()


## ¿Toca rebarrer? Bajo techo siempre (ahí la oclusión cambia de metro en metro); si no, cuando el
## jugador se ha salido del encuadre publicado o cuando vence el refresco de cortesía.
func _should_sweep() -> bool:
	if player_occluded:
		return true
	if _idle >= idle_interval:
		return true
	return _w_center.distance_squared_to(center) > resweep_distance * resweep_distance


## Congela el marco de referencia del barrido (centro/ejes/up + exclusión + inv_span + ground).
func _compute_frame() -> bool:
	if _player == null or not is_instance_valid(_player) or _img == null:
		return false
	var pos := _player.global_position
	var u := pos - _planet_center
	u = u.normalized() if u.length_squared() > 0.0001 else Vector3.UP
	var ref := Vector3.FORWARD
	if absf(u.dot(ref)) > 0.99:
		ref = Vector3.RIGHT
	_w_up = u
	_w_x = ref.cross(u).normalized()
	_w_z = _w_x.cross(u).normalized()
	_w_center = pos
	_w_inv_span = 1.0 / maxf(span(), 0.001)
	_w_ground = ground_enabled
	_w_sea_radius = 0.0
	_w_rivers = {}
	if _w_ground and water_planet != null and is_instance_valid(water_planet):
		if water_planet.has_water:
			_w_sea_radius = water_planet.radius - water_planet.water_radius
		_w_rivers = water_planet.get_river_network()
	var g := _ground_center - pos
	_w_gu = g.dot(_w_x)
	_w_gw = g.dot(_w_z)
	_w_ghalf = _ground_radius + GROUND_SLACK
	_w_exclude = []
	if _player is CollisionObject3D:
		_w_exclude = [(_player as CollisionObject3D).get_rid()]
	_w_open_pos = pos
	_w_open_d2 = INF
	player_occluded = _center_has_ceiling(pos, u)
	return true


## Un único rayo central sobre el jugador (de arriba abajo, como el de cada celda): ¿hay techo?
## Da el estado de cueva de inmediato, sin esperar a que el time-slicing llegue a la celda central.
func _center_has_ceiling(pos: Vector3, u: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(
		pos + u * probe_above, pos + u * CEILING_START, terrain_mask)
	query.exclude = _w_exclude
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Arranca el barrido con el marco ya congelado por _compute_frame().
func _begin_sweep() -> void:
	_drawing = debug_draw and _debug_im != null
	if _drawing:
		_debug_lines.clear()
		_debug_colors.clear()
	elif _debug_mi != null:
		_debug_mi.visible = false
	_row = 0


## Procesa hasta rows_per_update filas; al completar el barrido publica el marco y la textura.
func _advance_sweep() -> bool:
	var space := get_world_3d().direct_space_state
	var n := _img.get_width()
	var end_row := mini(_row + maxi(rows_per_update, 1), n)
	for j in range(_row, end_row):
		for i in n:
			var cell := _probe_cell(i, j, n, space)
			_img.set_pixel(i, j, cell)
			_ceil_next[j * n + i] = cell.r
	_row = end_row
	if _row < n:
		return false
	_commit_sweep()
	_row = -1
	_accum = 0.0
	_idle = 0.0
	return true


## Acumula un segmento del barrido (solo con debug_draw); se vuelca al ImmediateMesh al publicar.
func _add_debug_line(a: Vector3, b: Vector3, c: Color) -> void:
	_debug_lines.append(a)
	_debug_lines.append(b)
	_debug_colors.append(c)
	_debug_colors.append(c)


## Vuelca de golpe los rayos del barrido recién terminado: el dibujo no parpadea a media rejilla.
func _publish_debug() -> void:
	_drawing = false
	_debug_im.clear_surfaces()
	if not _debug_lines.is_empty():
		_debug_im.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in _debug_lines.size():
			_debug_im.surface_set_color(_debug_colors[i])
			_debug_im.surface_add_vertex(_debug_lines[i])
		_debug_im.surface_end()
	_debug_mi.visible = true


## Publica el marco congelado (lo que lee WeatherFX) y sube la imagen a la GPU.
func _commit_sweep() -> void:
	center = _w_center
	x_axis = _w_x
	z_axis = _w_z
	up = _w_up
	open_sky_pos = _w_open_pos
	has_open_sky = _w_open_d2 < INF
	_tex.update(_img)
	_ceil = _ceil_next.duplicate()
	_published = true
	if _drawing:
		_publish_debug()


## Lanza los rayos de la celda (i, j) y devuelve su color RGBA: R=techo, G=suelo (o tejado), B,A=su normal.
func _probe_cell(i: int, j: int, n: int, space: PhysicsDirectSpaceState3D) -> Color:
	var fw := (float(j) / float(n - 1) - 0.5) * grid_size
	var fu := (float(i) / float(n - 1) - 0.5) * grid_size
	var cell := _w_center + _w_x * fu + _w_z * fw

	var from := cell + _w_up * CEILING_START
	var to := cell + _w_up * probe_above
	# El rayo va de ARRIBA A ABAJO (to → from). Lanzado hacia arriba, una celda que cae dentro de la
	# roca (las paredes de la cueva, la ladera sobre ti) sale por la superficie desde dentro y el
	# trimesh del terreno ignora las caras traseras: la celda daba "sin techo" y colaba lluvia y
	# niebla dentro de la cueva. Bajando, toda columna bajo terreno encuentra su superficie exterior.
	var query := PhysicsRayQueryParameters3D.create(to, from, terrain_mask)
	query.exclude = _w_exclude
	var hit := space.intersect_ray(query)
	var ceil_norm := 0.0
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		ceil_norm = clampf(((hp - _w_center).dot(_w_up) + probe_below) * _w_inv_span, 0.0, 1.0)
		if _drawing:
			_add_debug_line(from, hp, Color.GREEN)
	else:
		var d2 := fu * fu + fw * fw
		if d2 < _w_open_d2:
			_w_open_d2 = d2
			_w_open_pos = cell
		if _drawing:
			_add_debug_line(from, to, Color.RED)

	var ground_norm := 0.0
	var gn_x := 0.5
	var gn_z := 0.5
	if _w_ground and absf(fu - _w_gu) <= _w_ghalf and absf(fw - _w_gw) <= _w_ghalf:
		# La lluvia se queda en lo primero que encuentra. Si el rayo de techo ya ha dado con algo (un
		# tejado, una ladera más alta que el jugador), el suelo es eso y no lo que haya debajo: buscarlo
		# ahí ponía salpicaduras dentro de las casas. Si no, se sigue bajando desde donde acabó.
		var gfrom := cell + _w_up * (CEILING_START + GROUND_OVERLAP)
		var ghit := hit
		if ghit.is_empty():
			var gquery := PhysicsRayQueryParameters3D.create(
				gfrom, cell - _w_up * probe_ground, terrain_mask)
			gquery.exclude = _w_exclude
			ghit = space.intersect_ray(gquery)
		if not ghit.is_empty() and _is_under_water(ghit["position"]):
			ghit = {}
		if not ghit.is_empty():
			var ghp: Vector3 = ghit["position"]
			ground_norm = clampf(((ghp - _w_center).dot(_w_up) + probe_below) * _w_inv_span, 0.0, 1.0)
			var gn: Vector3 = (ghit["normal"] as Vector3).normalized()
			gn_x = clampf(gn.dot(_w_x) * 0.5 + 0.5, 0.0, 1.0)
			gn_z = clampf(gn.dot(_w_z) * 0.5 + 0.5, 0.0, 1.0)
			if _drawing:
				_add_debug_line(gfrom, ghp, Color.BLUE)

	return Color(ceil_norm, ground_norm, gn_x, gn_z)


## ¿Queda [p] (mundo) bajo el mar o bajo un río? El mar no cuenta donde no llega (cuevas bajo tierra
## firme, Planet.is_sea_blocked); solo se pregunta bajo su nivel, que es lo raro tierra adentro.
func _is_under_water(p: Vector3) -> bool:
	var local := p - _planet_center
	var r := local.length()
	if _w_sea_radius > 0.0 and r < _w_sea_radius - 0.05 and not water_planet.is_sea_blocked(p):
		return true
	if _w_rivers.is_empty():
		return false
	var river := RiverField.surface_at(_w_rivers, local)
	return river > 0.0 and r < river - 0.05

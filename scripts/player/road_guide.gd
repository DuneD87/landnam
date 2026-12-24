class_name RoadGuide
extends Node3D

## El replanteo de las calzadas trazadas (Road): con el pico o el martillo en la mano, los tramos sin
## terminar a menos de REACH m se marcan sobre su perfil, como un camino estacado: un velo del ancho del
## tramo, de ámbar (sin empezar) a verde (casi hecho), los bordes y una estaca en cada esquina. El velo va
## a la altura a la que quedará el suelo: donde el terreno lo tapa hay que cortar (a través del terreno
## se ve más tenue) y donde flota hay que rellenar. El tramo que trabajaría el golpe de pico (Road.aimed,
## mirado como el golpe) se resalta. Los tramos terminados ya los pinta el terreno.
##
## Trazando una calzada (RoadPlacer) o una muralla (WallPlacer) se ven todas las de alrededor, también lo
## terminado (tenue), y el tramo que se mira va en rojo: es el que quita Supr (con mayúsculas, la calzada
## entera; trazando murallas, la muralla entera). El terreno de las murallas (la franja y la explanada de
## cada torre) son calzadas como las demás.

## Hasta dónde de los pies se marcan los tramos (m) y cada cuánto se rehace (s).
const REACH := 80.0
const REFRESH := 0.15
## Colores: sin empezar, casi hecho y el tramo apuntado (su borde).
const PENDING_COLOR := Color(0.98, 0.72, 0.30)
const DONE_COLOR := Color(0.55, 0.90, 0.40)
const AIM_COLOR := Color(1.0, 0.95, 0.75)
## Trazando: lo terminado (y su opacidad) y el tramo que quitaría Supr.
const FINISHED_COLOR := Color(0.85, 0.95, 0.85)
const FINISHED_ALPHA := 0.07
const REMOVE_COLOR := Color(1.0, 0.3, 0.25)
## Opacidad del velo (normal y apuntado), de los bordes y de las estacas; a través del terreno, THROUGH
## de la suya.
const VEIL_ALPHA := 0.16
const VEIL_AIM_ALPHA := 0.38
const EDGE_ALPHA := 0.75
const STAKE_ALPHA := 0.9
const THROUGH := 0.35
## Lo que se levanta del perfil (m), el grueso de los bordes (m) y el alto y grueso de las estacas (m).
const LIFT := 0.05
const EDGE := 0.07
const STAKE_HEIGHT := 0.7
const STAKE_WIDTH := 0.06
## Lo que se mira desde la cámara para el tramo apuntado, más allá de los pies (m).
const AIM_EXTRA := 2.0

var _player: PlayerController
var _mesh: ImmediateMesh
var _instance: MeshInstance3D
var _left := 0.0
var _was_tracing := false


func setup(player: PlayerController) -> void:
	_player = player
	name = "RoadGuide"
	top_level = true
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_fog = true
	var through := material.duplicate() as StandardMaterial3D
	through.no_depth_test = true
	through.albedo_color = Color(1, 1, 1, THROUGH)
	material.next_pass = through
	_mesh = ImmediateMesh.new()
	_instance = MeshInstance3D.new()
	_instance.mesh = _mesh
	_instance.material_override = material
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_instance.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_instance)
	visible = false


func _process(delta: float) -> void:
	if not _active():
		_left = 0.0
		if visible:
			visible = false
			_mesh.clear_surfaces()
		return
	_left -= delta
	# Aunque no haya marcas se respeta REFRESH. Al equipar o cambiar de modo se dibuja ya.
	var tracing := _tracing()
	if _left > 0.0 and tracing == _was_tracing:
		return
	_was_tracing = tracing
	_left = REFRESH
	visible = _rebuild(tracing)


## Con el pico o el martillo en la mano y en situación de trabajar, o trazando una calzada; no
## colocando un blueprint.
func _active() -> bool:
	var p := _player
	if p == null or p.camera == null or not p.visible or not p.input_enabled or p.free_flight_enabled:
		return false
	if _tracing():
		return true
	if p.is_placing() or p.inventory_ui.visible or p.combat.is_dead() or p.climb.is_active() \
			or p.movement.is_swimming:
		return false
	return RockMining.mines(p.combat.weapon()) or p.building_system.build_mode


func _tracing() -> bool:
	return (_player.placement.road_placer != null and _player.placement.road_placer.is_active()) \
		or (_player.placement.wall_placer != null and _player.placement.wall_placer.is_active())


## Rehace las marcas de los tramos cercanos. false si no hay ninguno que marcar.
func _rebuild(tracing: bool) -> bool:
	_mesh.clear_surfaces()
	var feet := _player.global_position
	var aimed := _aimed()
	var drawn := false
	for node in get_tree().get_nodes_in_group(Road.GROUP):
		var road := node as Road
		if road == null or road.is_queued_for_deletion() or not road.is_inside_tree():
			continue
		var terrain := road.voxel_terrain()
		if terrain == null:
			continue
		var local_feet := terrain.to_local(feet)
		var pieces: Array[int] = []
		for k in road.pieces():
			var is_aimed: bool = not aimed.is_empty() and aimed[0] == road and aimed[1] == k
			if (road.progress[k] < 1.0 or is_aimed or tracing) \
					and ((road.nodes[k] + road.nodes[k + 1]) * 0.5).distance_to(local_feet) <= REACH:
				pieces.append(k)
		if pieces.is_empty():
			continue
		if not drawn:
			_instance.global_transform = terrain.global_transform
		elif not _instance.global_transform.is_equal_approx(terrain.global_transform):
			# Otro terreno (otro planeta): una sola malla, en el marco del primero.
			continue
		drawn = true
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in pieces:
			var is_aimed: bool = not aimed.is_empty() and aimed[0] == road and aimed[1] == k
			_piece(road, k, is_aimed, tracing)
		_mesh.surface_end()
	return drawn


## El tramo [k] de [road] (marco del terreno): el velo, los bordes y las estacas. Trazando ([tracing]),
## lo terminado tenue y el apuntado en rojo. La explanada de una torre de muralla (una calzada de un
## tramo más ancho que largo) va redonda.
func _piece(road: Road, k: int, is_aimed: bool, tracing: bool) -> void:
	var a := road.nodes[k]
	var b := road.nodes[k + 1]
	if road.wall_id != "" and road.pieces() == 1 and road.width > a.distance_to(b) * 2.0:
		_pad(road, is_aimed, tracing)
		return
	var up_a := a.normalized()
	var up_b := b.normalized()
	var across := (b - a).cross((up_a + up_b) * 0.5).normalized()
	var half := road.width * 0.5
	var color := PENDING_COLOR.lerp(DONE_COLOR, road.progress[k])
	var veil := VEIL_AIM_ALPHA if is_aimed else VEIL_ALPHA
	var highlight := AIM_COLOR
	if tracing and is_aimed:
		color = REMOVE_COLOR
		highlight = REMOVE_COLOR
	elif tracing and road.progress[k] >= 1.0:
		color = FINISHED_COLOR
		veil = FINISHED_ALPHA
	var a0 := a - across * half + up_a * LIFT
	var a1 := a + across * half + up_a * LIFT
	var b0 := b - across * half + up_b * LIFT
	var b1 := b + across * half + up_b * LIFT
	_quad(a0, a1, b1, b0, Color(color, veil))
	var edge_color := Color(highlight if is_aimed else color, EDGE_ALPHA)
	var inward := across * EDGE
	# Los bordes de los lados y, en el apuntado, también los de las puntas.
	_quad(a0, a0 + inward, b0 + inward, b0, edge_color)
	_quad(a1, a1 - inward, b1 - inward, b1, edge_color)
	if is_aimed:
		var along := (b - a).normalized() * EDGE
		_quad(a0, a1, a1 + along, a0 + along, edge_color)
		_quad(b0, b1, b1 - along, b0 - along, edge_color)
	var stake_color := Color(highlight if is_aimed else color, STAKE_ALPHA)
	for corner: Array in [[a0, up_a], [a1, up_a], [b0, up_b], [b1, up_b]]:
		_stake(corner[0], corner[1], across, stake_color)


## La explanada redonda de una torre de muralla ([road], de un tramo): el velo, el borde y estacas
## alrededor, con los colores de un tramo.
func _pad(road: Road, is_aimed: bool, tracing: bool) -> void:
	var center := (road.nodes[0] + road.nodes[1]) * 0.5
	var up := center.normalized()
	var x := (road.nodes[1] - road.nodes[0]).normalized()
	var z := up.cross(x).normalized()
	var radius := road.width * 0.5
	var color := PENDING_COLOR.lerp(DONE_COLOR, road.progress[0])
	var veil := VEIL_AIM_ALPHA if is_aimed else VEIL_ALPHA
	var highlight := AIM_COLOR
	if tracing and is_aimed:
		color = REMOVE_COLOR
		highlight = REMOVE_COLOR
	elif tracing and road.progress[0] >= 1.0:
		color = FINISHED_COLOR
		veil = FINISHED_ALPHA
	var sides := 24
	var lift := up * LIFT
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var p0 := center + (x * cos(a0) + z * sin(a0)) * radius + lift
		var p1 := center + (x * cos(a1) + z * sin(a1)) * radius + lift
		var q0 := center + (x * cos(a0) + z * sin(a0)) * (radius - EDGE) + lift
		var q1 := center + (x * cos(a1) + z * sin(a1)) * (radius - EDGE) + lift
		for v: Vector3 in [center + lift, q0, q1]:
			_mesh.surface_set_color(Color(color, veil))
			_mesh.surface_add_vertex(v)
		_quad(p0, p1, q1, q0, Color(highlight if is_aimed else color, EDGE_ALPHA))
		if i % 3 == 0:
			_stake(p0, up, (p0 - center).normalized().cross(up), Color(highlight if is_aimed else color, STAKE_ALPHA))


## Una estaca en [at] hacia [up]: dos tiras cruzadas, para que se vea de cualquier lado.
func _stake(at: Vector3, up: Vector3, across: Vector3, color: Color) -> void:
	var side := across * STAKE_WIDTH * 0.5
	var other := across.cross(up).normalized() * STAKE_WIDTH * 0.5
	var top := up * STAKE_HEIGHT
	_quad(at - side, at + side, at + side + top, at - side + top, color)
	_quad(at - other, at + other, at + other + top, at - other + top, color)


func _quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color) -> void:
	for v: Vector3 in [p0, p1, p2, p0, p2, p3]:
		_mesh.surface_set_color(color)
		_mesh.surface_add_vertex(v)


## El tramo que trabajaría ahora un golpe de pico: lo que mira la cámara a su alcance, como
## ActionController.dig_ahead; trazando, el que se mira (el que quitaría Supr). [Road, tramo] o [].
func _aimed() -> Array:
	if _player.placement.wall_placer != null and _player.placement.wall_placer.is_active():
		return _player.placement.wall_placer.aimed_piece()
	if _tracing():
		return _player.placement.road_placer.aimed_piece()
	if not RockMining.mines(_player.combat.weapon()):
		return []
	var camera := _player.camera
	var from := camera.global_position
	var feet := _player.global_position
	var to := from - camera.global_basis.z * (from.distance_to(feet) + ActionController.DIG_REACH + AIM_EXTRA)
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD)
	query.exclude = [_player.get_rid()]
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or not (hit.collider is VoxelLodTerrain):
		return []
	if (hit.position as Vector3).distance_to(feet) > ActionController.DIG_REACH + AIM_EXTRA:
		return []
	return Road.aimed(get_tree(), hit.position)

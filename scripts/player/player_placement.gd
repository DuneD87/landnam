class_name PlayerPlacement
extends RefCounted

## Colocar algo que va siguiendo al puntero: un blueprint (barco, pozo, casa), o el trazado de una calzada o
## de una muralla punto a punto. Lo piden los menús; el clic y la rueda son suyos mientras dura.

## Lo que espera el segundo Esc que descarta un trazado (ms).
const DISCARD_WINDOW := 3000

var blueprint_placer: BlueprintPlacer
## El trazado de una calzada (B → Calzadas), punto a punto.
var road_placer: RoadPlacer
## El de una muralla (B → Murallas).
var wall_placer: WallPlacer
## El trazado con el que se estaba (&"road" o &"wall"): aparcado al soltar el martillo o al colocar otra
## cosa, se vuelve a él con el martillo en la mano (_resume_trace). Esc dos veces lo descarta: el
## primero avisa y deja DISCARD_WINDOW ms para el segundo (_discard_until).
var _last_trace := &""
var _discard_until := 0
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Crea los tres nodos que apuntan y dibujan lo que se coloca, colgados del jugador.
func create_placers() -> void:
	blueprint_placer = BlueprintPlacer.new()
	blueprint_placer.aim_collision_mask = _player.ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	road_placer = RoadPlacer.new()
	wall_placer = WallPlacer.new()
	for placer in [blueprint_placer, road_placer, wall_placer]:
		placer.finished.connect(_let_wheel.bind(true))
		_player.add_child(placer)


## Lo que se coloca sigue al puntero (cada fotograma).
func update() -> void:
	if blueprint_placer and blueprint_placer.is_active():
		blueprint_placer.update_aim()
	if road_placer and road_placer.has_draft():
		road_placer.update_aim()
	if wall_placer and wall_placer.has_draft():
		wall_placer.update_aim()
	_resume_trace()


## Los clics, las teclas y la rueda de lo que se está colocando. Devuelve true si el evento se ha consumido.
func handle_input(event: InputEvent) -> bool:
	if blueprint_placer.is_active() and _blueprint_input(event):
		return true
	if road_placer.is_active() and _road_input(event):
		return true
	return wall_placer.is_active() and _wall_input(event)


## Esc: deja el blueprint, o el trazado (que pide confirmación). Devuelve true si había algo que dejar.
func handle_cancel() -> bool:
	if blueprint_placer and blueprint_placer.is_active():
		blueprint_placer.cancel()
		return true
	if (road_placer and road_placer.is_active()) or (wall_placer and wall_placer.is_active()):
		_discard_trace()
		return true
	return false


## Genera el barco de prueba con las dimensiones del menú y devuelve el control al jugador.
func spawn_ship(length: int, width: int, height: int, compartments: int, decks: int) -> void:
	_player.capture_mouse(true)
	_player.building_system.debug_spawn_ship(true, compartments, length, width, height, decks)


## Cierra el menú y pasa a modo colocación: el blueprint sigue al puntero hasta que confirmes.
func place_blueprint(blueprint_name: String, as_static: bool) -> void:
	var data := GridBlueprint.load_from_disk(blueprint_name)
	if data.is_empty():
		_player.grid_manipulator_menu.set_status(tr("GRID_CANT_READ") % blueprint_name, false)
		return

	if not _player.planet:
		_player.grid_manipulator_menu.set_status(tr("GRID_NO_PLANET"), false)
		return

	_player.grid_manipulator_menu.close()
	_player.capture_mouse(true)
	hold_traces()
	blueprint_placer.begin(data, _player.planet, _player, _player.camera, as_static, blueprint_name, _player.inventory)
	# La rueda solo se le cede al placer si de verdad ha arrancado; si no, el zoom se quedaría
	# apagado para siempre.
	if blueprint_placer.is_active():
		_let_wheel(false)
	print("[Player] Colocando '%s': clic izq. confirma · der. cancela · rueda gira · ctrl+rueda aleja/acerca · shift+rueda sube/baja" % blueprint_name)


## «Colocar el pozo» del menú de bloques: el brocal (WellDesign) se coloca como un blueprint, asentado
## en el suelo, y al confirmarlo sale su obra con el pozo (Well).
func place_well(design: Dictionary, cell: float) -> void:
	if not _player.planet:
		return
	_player.capture_mouse(true)
	hold_traces()
	blueprint_placer.begin(WellDesign.blueprint(design, cell), _player.planet, _player, _player.camera, true,
		tr("WELL_SITE_NAME"), _player.inventory, {"design": design, "cell": cell})
	if blueprint_placer.is_active():
		_let_wheel(false)


## «Colocar la casa» del menú de bloques: la casa (HouseDesign) se coloca como un blueprint, asentada en
## el suelo, y al confirmarla sale su obra con la casa (House).
func place_house(design: Dictionary) -> void:
	if not _player.planet:
		return
	_player.capture_mouse(true)
	hold_traces()
	blueprint_placer.begin(HouseDesign.blueprint(design), _player.planet, _player, _player.camera, true,
		tr("HOUSE_SITE_NAME"), _player.inventory, {}, {"design": HouseDesign.normalize(design)})
	if blueprint_placer.is_active():
		_let_wheel(false)


## «Trazar la calzada» del menú de bloques: se traza punto a punto (RoadPlacer) y queda una calzada
## (Road) que se abre a picazos.
func trace_road(width: float) -> void:
	if not _player.planet:
		return
	_player.capture_mouse(true)
	wall_placer.hold()
	road_placer.aim_collision_mask = _player.ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	road_placer.begin(_player.planet, _player, _player.camera, width)
	if road_placer.is_active():
		_last_trace = &"road"
		_let_wheel(false)
		_player.hotbar.notify(tr("ROAD_PLACE_BEGIN"))


## «Trazar la muralla» del menú de bloques: se traza punto a punto (WallPlacer) y queda una muralla
## (Wall): su terreno, que se abre a picazos, y sus obras, que se levantan con el martillo.
func trace_wall(design: Dictionary) -> void:
	if not _player.planet:
		return
	_player.capture_mouse(true)
	road_placer.hold()
	wall_placer.aim_collision_mask = _player.ray_collision_mask & ~PhysicsLayers.CLIMBABLE
	wall_placer.begin(_player.planet, _player, _player.camera, design)
	if wall_placer.is_active():
		_last_trace = &"wall"
		_let_wheel(false)
		_player.hotbar.notify(tr("WALL_PLACE_BEGIN"))


## Aparca los trazados a medias (calzada y muralla): se siguen viendo, sin recoger nada.
func hold_traces() -> void:
	if road_placer != null:
		road_placer.hold()
	if wall_placer != null:
		wall_placer.hold()


## Con el martillo en la mano y nada más entre manos (ni otro trazado, ni un blueprint, ni el menú),
## vuelve al último trazado aparcado.
func _resume_trace() -> void:
	if _last_trace == &"" or road_placer == null or wall_placer == null:
		return
	var road := _last_trace == &"road"
	if not (road_placer.has_draft() if road else wall_placer.has_draft()):
		_last_trace = &""
		return
	if road_placer.is_active() or wall_placer.is_active() or blueprint_placer.is_active() \
			or _player.build_menu.visible or not _player.equipment.holds_hammer():
		return
	if road:
		road_placer.resume()
	else:
		wall_placer.resume()
	_let_wheel(false)


## Esc trazando: el primero avisa; otro antes de DISCARD_WINDOW ms descarta el trazado.
func _discard_trace() -> void:
	var now := Time.get_ticks_msec()
	if now > _discard_until:
		_discard_until = now + DISCARD_WINDOW
		_player.hotbar.notify(tr("TRACE_DISCARD_CONFIRM"))
		return
	_discard_until = 0
	if road_placer.is_active():
		road_placer.cancel()
	if wall_placer.is_active():
		wall_placer.cancel()
	_player.hotbar.notify(tr("TRACE_DISCARDED"))


## Si se está colocando un blueprint o trazando una calzada o una muralla: el clic y la rueda son suyos.
func is_active() -> bool:
	return (blueprint_placer != null and blueprint_placer.is_active()) \
		or (road_placer != null and road_placer.is_active()) \
		or (wall_placer != null and wall_placer.is_active())


## Trazando una muralla: clic izquierdo pone un punto (en el primero, cierra el recinto; en el último, la
## termina), derecho quita el último, E o Intro la trazan, T quita o pone la torre del punto que se mira,
## P el portón en el lado que se mira, O un postigo donde se mira, F da la vuelta al parapeto, la rueda
## cambia el alto, Supr quita la muralla trazada que se mira y R (sin puntos puestos) reforma la que se
## mira. Devuelve true si el evento se ha consumido.
func _wall_input(event: InputEvent) -> bool:
	var message := ""
	var consumed := true
	var key := event as InputEventKey
	var pressed := key != null and key.pressed and not key.echo
	if event.is_action_pressed("attack_1"):
		var points := wall_placer.point_count()
		message = wall_placer.click()
		if message == "" and not wall_placer.is_active():
			message = tr("WALL_PLACED")
		elif message == "" and points == 0:
			message = tr("WALL_PLACE_FIRST")
	elif event.is_action_pressed("attack_2"):
		wall_placer.undo()
	elif event.is_action_pressed("action") or (pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		message = wall_placer.confirm()
		if message == "":
			message = tr("WALL_PLACED")
	elif pressed and key.keycode == KEY_T:
		message = wall_placer.toggle_tower()
	elif pressed and key.keycode == KEY_P:
		message = wall_placer.toggle_gate()
	elif pressed and key.keycode == KEY_O:
		message = wall_placer.toggle_postern()
	elif pressed and key.keycode == KEY_R:
		message = wall_placer.edit_aimed()
	elif pressed and key.keycode == KEY_F:
		message = wall_placer.flip()
	elif pressed and key.keycode == KEY_DELETE:
		var back: Variant = wall_placer.remove_aimed()
		if wall_placer.is_editing():
			message = tr("WALL_EDIT_FIXED")
		elif back == null:
			message = tr("WALL_NONE_AIMED")
		else:
			BuildCost.give(back, _player.inventory, _player, _player.gravity_direction)
			message = tr("WALL_REMOVED")
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		wall_placer.change_height(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	else:
		consumed = false
	if message != "":
		_player.hotbar.notify(message)
	if consumed:
		_player.get_viewport().set_input_as_handled()
	return consumed


## Trazando una calzada: clic izquierdo pone un punto (en el último, la termina), derecho quita el
## último, E o Intro la terminan, Supr quita el tramo de calzada que se mira (con mayúsculas, la calzada
## entera) y la rueda cambia el ancho. Devuelve true si el evento se ha consumido.
func _road_input(event: InputEvent) -> bool:
	var message := ""
	var consumed := true
	if event.is_action_pressed("attack_1"):
		var points := road_placer.point_count()
		message = road_placer.click()
		if message == "" and not road_placer.is_active():
			message = tr("ROAD_PLACED")
		elif message == "" and points == 0:
			message = tr("ROAD_PLACE_FIRST")
	elif event.is_action_pressed("attack_2"):
		road_placer.undo()
	elif event.is_action_pressed("action") or (event is InputEventKey and event.pressed and not event.echo
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER)):
		message = road_placer.confirm()
		if message == "":
			message = tr("ROAD_PLACED")
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_DELETE:
		match road_placer.remove_aimed(event.shift_pressed):
			&"piece":
				message = tr("ROAD_PIECE_REMOVED")
			&"road":
				message = tr("ROAD_REMOVED")
			_:
				message = tr("ROAD_NONE_AIMED")
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		road_placer.change_width(1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
	else:
		consumed = false
	if message != "":
		_player.hotbar.notify(message)
	if consumed:
		_player.get_viewport().set_input_as_handled()
	return consumed


## Clics y rueda del modo colocación. Devuelve true si el evento se ha consumido; la rotación
## de cámara tiene que seguir pasando o no se puede apuntar.
func _blueprint_input(event: InputEvent) -> bool:
	if event.is_action_pressed("attack_1"):
		var problem := blueprint_placer.confirm()
		if problem != "":
			_player.hotbar.notify(problem)
		elif not BuildingSystem.free_build:
			_player.hotbar.notify(tr("SITE_PLACED"))
		_player.get_viewport().set_input_as_handled()
		return true
	if event.is_action_pressed("attack_2"):
		blueprint_placer.cancel()
		_player.get_viewport().set_input_as_handled()
		return true
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_blueprint_wheel(1)
				_player.get_viewport().set_input_as_handled()
				return true
			MOUSE_BUTTON_WHEEL_DOWN:
				_blueprint_wheel(-1)
				_player.get_viewport().set_input_as_handled()
				return true
	return false


## Rueda durante la colocación: ctrl aleja/acerca, shift sube/baja, sin modificador gira.
func _blueprint_wheel(steps: int) -> void:
	if Input.is_action_pressed("left_ctrl"):
		blueprint_placer.move_depth(steps)
	elif Input.is_action_pressed("left_shift"):
		blueprint_placer.move_height(steps)
	else:
		blueprint_placer.add_yaw(steps)


## Silencia los otros usos de la rueda mientras se coloca un blueprint. Ambos nodos tienen su
## propio _input y, por ser hijos, lo reciben antes que este: consumir el evento aquí llega
## tarde. La cámara se apaga por bandera y no con set_process_input porque su _input también
## acumula el giro de ratón, que sí hace falta para apuntar.
func _let_wheel(enabled: bool) -> void:
	_player.camera_controller.zoom_enabled = enabled
	_player.free_flight_controller.set_process_input(enabled)

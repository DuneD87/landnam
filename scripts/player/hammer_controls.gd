class_name HammerControls
extends RefCounted

## El martillo en la mano (o un colocable de la barra): el clic que pone o quita, la rueda del clic derecho,
## el tamaño de celda, los giros del bloque y la simetría.

## Rueda del martillo (clic derecho con el martillo en la mano).
var radial: BuildRadialMenu
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Crea la rueda, colgada del jugador: después de la cámara en el árbol recibe la entrada antes que ella y
## se queda el ratón.
func create_radial() -> void:
	radial = BuildRadialMenu.new()
	radial.option_chosen.connect(_on_radial_chosen)
	_player.add_child(radial)
	_player.building_system.build_mode_changed.connect(func(active: bool) -> void:
		if not active:
			radial.close())


## Lo elegido en la rueda del martillo: poner o quitar se quedan como modo del clic izquierdo; los
## menús sueltan el ratón y lo vuelven a capturar al cerrarse.
func _on_radial_chosen(option: BuildRadialMenu.Option) -> void:
	match option:
		BuildRadialMenu.Option.ADD:
			_player.building_system.set_action_mode(BuildingSystem.ActionMode.BUILD)
			_player.hotbar.notify(tr("BUILD_RADIAL_ADD"))
		BuildRadialMenu.Option.REMOVE:
			_player.building_system.set_action_mode(BuildingSystem.ActionMode.DESTROY)
			_player.hotbar.notify(tr("BUILD_RADIAL_REMOVE"))
		BuildRadialMenu.Option.SELECT_BLOCK:
			_player.build_menu.open()
			_player.capture_mouse(false)
		BuildRadialMenu.Option.BLUEPRINTS:
			_player.grid_manipulator_menu.open(_player.building_system.get_aimed_grid(_player.aim.hit))
			_player.capture_mouse(false)
		BuildRadialMenu.Option.REPAIR:
			_start_repair()
		BuildRadialMenu.Option.SYMMETRY:
			if not _player.building_system.cycle_symmetry(_player.aim.hit):
				_player.hotbar.notify(tr("BUILD_SYMMETRY_AIM"))
			elif _player.building_system.is_symmetry_active():
				_player.hotbar.notify(tr("BUILD_SYMMETRY_ON") % _symmetry_axis_name())
			else:
				_player.hotbar.notify(tr("BUILD_SYMMETRY_OFF"))


## «Reparar» de la rueda: la construcción apuntada vuelve a ser la de su blueprint (RepairSite). Si
## no se sabe cuál es, se elige en la biblioteca.
func _start_repair() -> void:
	var grid := _player.building_system.get_aimed_grid(_player.aim.hit)
	if grid == null:
		_player.hotbar.notify(tr("REPAIR_AIM"))
		return
	var result := RepairSite.start(grid.grid_id)
	if result.get("error", "") == "GRID_REPAIR_NO_MATCH":
		_player.grid_manipulator_menu.open(grid, true)
		_player.capture_mouse(false)
		return
	_player.hotbar.notify(RepairSite.result_text(result))


## Eje de la simetría puesta («X», «Y», «Z») o "" sin ella.
func _symmetry_axis_name() -> String:
	if not _player.building_system.is_symmetry_active():
		return ""
	return BuildingSystem.MirrorAxis.keys()[_player.building_system.mirror_axis]


## Los clics, la rueda y las teclas con el modo construir puesto.
func handle_input(event: InputEvent) -> void:
	# Con el ratón suelto (inventario, consola) los clics son de la interfaz.
	if not _player.is_mouse_captured():
		return
	var building := _player.building_system
	var shift_held := Input.is_action_pressed("left_shift")

	if event.is_action_pressed("attack_1") and _player.fencing != null and _player.fencing.active():
		_player.fencing.primary()
		_consume()
		return
	if event.is_action_pressed("attack_1"):
		# La acción también llega desde el gatillo derecho del mando.
		_primary()
		_consume()
	elif event.is_action_pressed("attack_2"):
		if building.is_hand_prop():
			building.toggle_build_mode()
		else:
			var mode := BuildRadialMenu.Option.ADD
			if building.current_action_mode == BuildingSystem.ActionMode.DESTROY:
				mode = BuildRadialMenu.Option.REMOVE
			radial.open(mode, building.get_selected_block_item(), _symmetry_axis_name())
		_consume()

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if shift_held:
					building.increase_cell_size()
				_consume()
			MOUSE_BUTTON_WHEEL_DOWN:
				if shift_held:
					building.decrease_cell_size()
				_consume()

	if event is InputEventKey and event.pressed:
		if event.is_action_pressed("toggle_symmetry_mode"):
			building.toggle_symmetry(_player.aim.hit)
			_consume()
		elif event.is_action_pressed("switch_symmetry_plane"):
			building.switch_symmetry_plane()
			_consume()

		if event.is_action_pressed("switch_build_modes"):
			building.toggle_action_mode()
			_consume()
		elif event.is_action_pressed("rotate_block_x"):
			building.rotate_block_x()
			_consume()
		elif event.is_action_pressed("rotate_block_y"):
			building.rotate_block_y()
			_consume()
		elif event.is_action_pressed("rotate_block_z"):
			building.rotate_block_z()
			_consume()
		if event.is_action_pressed("convert_dynamic"):
			building.convert_aimed_grid(_player.aim.hit)


## El clic izquierdo: quita lo plantado que se apunta, pone el objeto del martillo, trabaja en la obra o,
## si no es para nada de eso, pone o quita un bloque.
func _primary() -> void:
	var building := _player.building_system
	if _player.placed_remover.primary_pressed() or _player.survival.place_with_hammer():
		return
	var for_building := building.is_hand_prop() or building.joins_site() \
		or (building.is_prop_mode() and not building.is_sail_mode() and not _player.site_builder.on_single())
	if for_building or not _player.site_builder.primary_pressed():
		building.execute_primary_action(_player.aim.hit)


func _consume() -> void:
	_player.get_viewport().set_input_as_handled()

class_name TravelCommands
extends ConsoleCommandGroup

## Moverse por el planeta: coordenadas, viaje rápido, vuelo libre y sendas.


func _register() -> void:
	_add("tp", "tp <x> <y> <z>", "CON_HELP_TP", _cmd_tp, 3)
	_add("fasttravel", "fasttravel [on|off]", "CON_HELP_FASTTRAVEL", _cmd_fasttravel, 0, _words(["on", "off"]))
	_add("noclip", "noclip", "CON_HELP_NOCLIP", _cmd_noclip)
	_add("trail", "trail [tp]", "CON_HELP_TRAIL", _cmd_trail, 0, _words(["tp"]))


func _cmd_tp(args: PackedStringArray) -> String:
	var player := _get_player()
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	for a in args.slice(0, 3):
		if not a.is_valid_float():
			return paint(COLOR_ERR, tr("CON_TP_INVALID"))
	var pos := Vector3(args[0].to_float(), args[1].to_float(), args[2].to_float())
	player.global_position = pos
	return paint(COLOR_OK, tr("CON_TP_DONE") % str(pos))


## Viaje rápido de depuración (FastTravel): Ctrl + clic en el mapa del mundo. Se guarda en los ajustes.
func _cmd_fasttravel(args: PackedStringArray) -> String:
	var on := _switch(args, FastTravel.is_enabled())
	Settings.set_value(FastTravel.SETTING, on)
	Settings.save()
	return paint(COLOR_OK, tr("CON_FASTTRAVEL") % _on_off(on))


func _cmd_noclip(_args: PackedStringArray) -> String:
	var player := _get_player()
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	player.free_flight_enabled = not player.free_flight_enabled
	if player.free_flight_enabled and player.get("free_flight_controller") != null and player.camera != null:
		player.free_flight_controller.orientation = Quaternion(player.camera.global_transform.basis)
	return paint(COLOR_OK, tr("CON_NOCLIP") % _on_off(player.free_flight_enabled))


## La senda del mundo más cercana (Planet.get_trail_network): a cuántos metros y en qué rumbo, o con
## "tp" el jugador de pie sobre ella.
func _cmd_trail(args: PackedStringArray) -> String:
	var core := _get_core()
	if core == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
	var trails := core.get_trail_network()
	if trails.is_empty():
		return paint(COLOR_ERR, tr("CON_TRAIL_NONE"))
	var up := _player_direction(core)
	var best := up
	var best_d := INF
	for line: PackedVector3Array in trails.strokes:
		for p in line:
			var d := p.distance_squared_to(up)
			if d < best_d:
				best_d = d
				best = p
	if args.size() > 0 and args[0] == "tp":
		if not _stand_player_at(core, best):
			return paint(COLOR_ERR, tr("CON_TRAIL_TP_FAIL"))
		return paint(COLOR_OK, tr("CON_TRAIL_TP_DONE"))
	return paint(COLOR_INFO, tr("CON_TRAIL_NEAREST") % [sqrt(best_d) * core.radius, _heading(up, best)])

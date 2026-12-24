class_name PlayerHarvest
extends CombatPart

## Lo que hace el golpe de una herramienta en lo que tiene delante: talar, picar, cavar, allanar y labrar.

## El golpe contra lo que tiene delante para cosechar: un tronco en pie (talar) o caído
## (trocear), una roca o un fragmento suyo (picar). Si hay varios, lo más cercano. Sin nada de eso,
## el pico excava el terreno que se mira. Va con la fuerza del golpe (el combo y la carga).
## No sigue la hoja: un tronco fino o una piedra baja ni los rozaba; se mira lo que hay delante
## del cuerpo. Muerde como en un cuerpo: hitstop y temblor. La azada solo trabaja el suelo.
func strike(data: ItemData) -> void:
	if TerrainLeveling.levels(data):
		_hoe(data)
		return
	var up := _combat.up_axis()
	var space := _player.get_world_3d().direct_space_state
	var feet := _player.global_position
	var tree := TreeFelling.strike(_combat.get_tree(), space, feet, _combat.body_forward(), up)
	var rock := RockMining.strike(_combat.get_tree(), space, feet, _combat.body_forward(), up)
	var force := _combat.strikes.force(data, "damage")
	var done := false
	if not rock.is_empty() and (tree.is_empty() or rock.distance < _flat_distance(feet, tree.point, up)):
		done = RockMining.hit_any(rock.body, rock.point, RockMining.mine_power(data) * force, _player)
	elif not tree.is_empty():
		done = TreeFelling.chop_any(tree.body, tree.point, TreeFelling.chop_power(data) * force, _player)
	elif RockMining.mines(data):
		_dig(data, force)
	if not done:
		return
	var weight := (1.6 if _combat.strikes.heavy else 1.0) * (1.3 if data.two_handed else 1.0)
	_combat.blade.hitstop = PlayerBlade.HITSTOP_TIME * weight
	_player.camera_controller.add_shake(0.03 * weight)


## La azada allana lo que se mira (el pesado, a la altura de los pies) o, en modo arar, labra la celda
## que se mira (PlayerFarming); en la roca rebota.
func _hoe(data: ItemData) -> void:
	if _player.farming != null and _player.farming.tilling():
		_player.farming.till_ahead(data.harvest_multiplier)
		return
	if _player.action_controller.level_ahead(_player.camera, _combat.strikes.heavy, data.harvest_multiplier) == &"rock":
		_player.survival.notify(tr("HOE_TOO_HARD"))


## El pico, en el terreno que se mira, y lo que dice de ello.
func _dig(data: ItemData, force: float) -> void:
	var actions := _player.action_controller
	var origin: Vector3 = _player.player_model.global_position - _player.gravity_direction * 2.5
	var dug := actions.dig_ahead(_player.camera, origin, RockMining.mine_power(data) * force, data)
	match dug:
		&"too_hard":
			_player.survival.notify(tr("PICK_TOO_WEAK"))
		&"sealed":
			_player.survival.notify(tr("CAVE_ROCK_SEALED"))
		&"well_dug":
			_player.survival.notify(tr("WELL_DEPTH") % ItemTrait.number(snappedf(actions.last_well.dug, 0.1)))
		&"well_found":
			_player.survival.notify(tr("WELL_FOUND") % actions.last_well.capacity())
		&"well_water":
			_player.survival.notify(tr("WELL_HAS_WATER"))
		&"road_work", &"road_piece", &"road_done", &"road_finished":
			_player.survival.notify(_road_news(dug))
		&"road_blocked":
			_player.survival.notify(tr("ROAD_BLOCKED"))


## Cómo va la calzada, o el terreno de la muralla, en la que se acaba de picar.
func _road_news(dug: StringName) -> String:
	var road := _player.action_controller.last_road
	var piece := _player.action_controller.last_road_piece
	var wall := Wall.of(_player.get_tree(), road.wall_id)
	if wall != null:
		# La franja o la explanada de una muralla: cómo va todo su terreno y cuántas obras se
		# pueden levantar ya.
		var ground := wall.ground_totals()
		var parts := wall.ready_parts()
		if ground[0] >= ground[1]:
			return tr("WALL_GROUND_FINISHED")
		return tr("WALL_GROUND_WORK") % [roundi(road.progress[piece] * 100.0), ground[0], ground[1], ground[2],
			parts[0], parts[1]]
	if dug == &"road_finished":
		return tr("ROAD_FINISHED")
	var key: String = {&"road_work": "ROAD_WORK", &"road_piece": "ROAD_PIECE_DONE", &"road_done": "ROAD_PIECE_ALREADY"}[dug]
	return tr(key) % [roundi(road.progress[piece] * 100.0), road.finished_pieces(), road.pieces(), road.hits_left()]


static func _flat_distance(from: Vector3, to: Vector3, up: Vector3) -> float:
	var offset := to - from
	return (offset - up * offset.dot(up)).length()

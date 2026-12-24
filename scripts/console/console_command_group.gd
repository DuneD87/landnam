class_name ConsoleCommandGroup
extends Node

## Un grupo de comandos de la consola por tema (scripts/console/commands/): cada uno apunta los suyos en
## _register() y guarda su estado. Aquí, lo que comparten: los colores, a quién miran (jugador, tiempo,
## sol) y las piezas repetidas. Para añadir un comando: un _add() en el grupo que toque, su función
## _cmd_<nombre>(args) -> String (lo que contesta, ya traducido) y su ayuda CON_HELP_<NOMBRE> en
## localization/translations.csv. Un grupo nuevo se apunta además en _register_commands(), en console.gd.

const COLOR_OK := "#7CFC9A"
const COLOR_ERR := "#FF6B6B"
const COLOR_INFO := "#9AD1FF"
const COLOR_MUTED := "#9aa0a6"

## Lo que dura (s) el cadáver de lo que se suelta desde la consola, para poder despellejarlo.
const DROPPED_CORPSE_TIME := 120.0

## La consola (console.gd) y los comandos de este grupo.
var console: CanvasLayer
var commands: Array[ConsoleCommand] = []


func _init(p_console: CanvasLayer) -> void:
	console = p_console
	_register()


## Los comandos del grupo, uno por _add().
func _register() -> void:
	pass


## Si lo que este grupo tiene en pantalla impide abrir y cerrar la consola.
func blocks_console() -> bool:
	return false


## Un comando con su sintaxis (en inglés, como el comando) y la clave de su ayuda.
func _add(command: String, usage: String, help: String, callable: Callable, min_args := 0,
		completer := Callable(), expander := Callable()) -> void:
	commands.append(ConsoleCommand.new(command, usage, help, callable, min_args, completer, expander))


## Completador de una lista fija de palabras.
func _words(words: Array[String]) -> Callable:
	return func() -> PackedStringArray: return PackedStringArray(words)


# --- Respuestas ----------------------------------------------------------------------------------

## [text] (ya traducido) en [color], para devolverlo como respuesta.
static func paint(color: String, text: String) -> String:
	return "[color=%s]%s[/color]" % [color, text]


func _usage(usage: String) -> String:
	return paint(COLOR_ERR, tr("CON_USAGE") % usage)


## Escribe en la consola fuera de la respuesta: lo que se sabe después de contestar.
func _print(text: String) -> void:
	console.write(text)


# --- Encendido y apagado --------------------------------------------------------------------------

static func _is_on(word: String) -> bool:
	return word.to_lower() in ["on", "1", "true"]


static func _on_off(on: bool) -> String:
	return "ON" if on else "OFF"


## Lo que piden los argumentos de un interruptor que ahora está en [current]: on u off, o sin ninguno el
## contrario.
static func _switch(args: PackedStringArray, current: bool) -> bool:
	return not current if args.is_empty() else _is_on(args[0])


# --- A quién miran los comandos ------------------------------------------------------------------

func _get_player() -> Node:
	return GameManager.player


func _get_weather() -> Node:
	return get_tree().get_first_node_in_group("weather")


func _get_sun() -> Node:
	return get_tree().get_first_node_in_group("sun_controller")


func _get_health() -> Node:
	var player := _get_player()
	if player == null:
		return null
	return player.get("health_component")


func _get_combat() -> PlayerCombat:
	var player := _get_player() as PlayerController
	return player.combat if player != null else null


## El jugador, si está en un planeta; si no, null.
func _get_planet_player() -> PlayerController:
	var player := _get_player() as PlayerController
	return player if player != null and player.planet != null else null


## El Planet del jugador (los datos del mundo), o null.
func _get_core() -> Planet:
	var player := _get_player()
	var loader = player.planet if player != null else null
	return loader.planet if loader != null else null


# --- Sobre el planeta ----------------------------------------------------------------------------

## Dirección del jugador desde el centro de [core], en el sistema del planeta.
func _player_direction(core: Planet) -> Vector3:
	return (core.voxel_terrain.global_transform.affine_inverse() * (_get_player() as Node3D).global_position).normalized()


## Rumbo (grados desde el norte) de [to] visto desde [up], direcciones desde el centro del planeta.
static func _heading(up: Vector3, to: Vector3) -> float:
	var north := (Vector3.UP - up * up.y).normalized()
	var way := (to - up).slide(up)
	return fposmod(rad_to_deg(atan2(way.dot(north.cross(up)), way.dot(north))), 360.0)


## Deja al jugador quieto y de pie sobre el terreno en [direction]; false si no se sabe a qué altura está.
func _stand_player_at(core: Planet, direction: Vector3) -> bool:
	var radius := preload("res://scripts/player/new_game_landing.gd").new().surface_radius_at(core, direction)
	if not is_finite(radius):
		return false
	var player := _get_player()
	player.global_position = core.voxel_terrain.global_transform * (direction * (radius + 1.0))
	player.velocity = Vector3.ZERO
	player.movement.velocity = Vector3.ZERO
	return true


## Hacia dónde mira [player], tumbado sobre el suelo ([up], la vertical).
static func _facing(player: PlayerController, up: Vector3) -> Vector3:
	return (-player.camera.global_basis.z).slide(up).normalized()


# --- Soltar y quitar criaturas ---------------------------------------------------------------------

## Pone en el mundo a [creature], ya en la escena: junto a [player], en [at], y con un cadáver que dura.
func _place_creature(creature: NPCController, player: PlayerController, at: Vector3) -> void:
	creature.planets = player.planets
	creature.corpse_duration = DROPPED_CORPSE_TIME
	creature.global_position = at
	creature.add_to_group("floating_origin")


## Quita del mundo todo lo que haya en [group] y dice cuánto era.
func _clear_group(group: StringName) -> int:
	var nodes := get_tree().get_nodes_in_group(group)
	for node in nodes:
		node.queue_free()
	return nodes.size()

class_name CounterWindow
extends CombatPart

## La ventana de contraataque: tras una parada o una esquiva perfecta, un rato en que el golpe siguiente
## a ese enemigo hace más.

## Tras una parada: segundos en los que el siguiente golpe es un contraataque, y cuánto más hace.
const RIPOSTE_WINDOW := 1.2
const RIPOSTE_DAMAGE := 1.6
const RIPOSTE_POISE := 2.0
## Tras una esquiva perfecta.
const DODGE_WINDOW := 0.95
const DODGE_DAMAGE := 1.25
const DODGE_POISE := 1.5
## A un enemigo con la postura rota.
const BREAK_DAMAGE := 1.5

## Lo que queda (s), contra quién y si viene de una esquiva (si no, de una parada).
var left: float = 0.0
var foe: Node3D
var after_dodge := false


## Abre la ventana contra [enemy], [extra] segundos más larga.
func open(enemy: Node3D, dodged: bool, extra: float = 0.0) -> void:
	foe = enemy
	after_dodge = dodged
	left = (DODGE_WINDOW if dodged else RIPOSTE_WINDOW) + extra


func clear() -> void:
	left = 0.0
	foe = null
	after_dodge = false


func advance(delta: float) -> void:
	if left <= 0.0:
		return
	left -= delta
	if left <= 0.0 or not is_instance_valid(foe):
		clear()


## Lo que queda de ventana contra [target] (0-1). La señal y el daño consultan el mismo objetivo. Un
## barrido no bonifica a toda la manada.
func fraction(target: Node3D) -> float:
	if left <= 0.0 or not is_instance_valid(foe) or target != foe:
		return 0.0
	return minf(1.0, left / (DODGE_WINDOW if after_dodge else RIPOSTE_WINDOW))


## Lo que gana el golpe [info] a [target] por contraatacar o por pillarlo con la postura rota.
func apply(info: DamageInfo, target: Node3D) -> void:
	var npc := target as NPCController
	var enemy := npc.ai_controller.combat_state() if npc != null else null
	var multiplier := BREAK_DAMAGE if enemy != null and enemy.exposed else 1.0
	if fraction(target) > 0.0:
		multiplier = maxf(multiplier, DODGE_DAMAGE if after_dodge else RIPOSTE_DAMAGE)
		info.poise *= DODGE_POISE if after_dodge else RIPOSTE_POISE
	info.critical = multiplier > 1.0
	info.amount *= multiplier

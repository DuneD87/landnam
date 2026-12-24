class_name BowCycle
extends CombatPart

## El gesto del arco mientras se apunta: saca la flecha de la aljaba, la encaja, acompaña la tensión y, al
## soltar, va a por otra. Con las animaciones del arquero (BowAnimRig) o procedural (ArcheryPose).

## Arco con animaciones (Pro Longbow Pack, ver BowAnimRig): velocidad de sacar la flecha de la
## aljaba y encajarla (bow_draw hasta BowAnimRig.NOCK_T), y del retroceso al soltar.
const NOCK_SPEED := 1.2
const RECOIL_SPEED := 1.2
## Arco procedural: tras soltar, cuánto se sostiene el gesto antes de ir a por otra flecha, y
## desde qué punto de la recarga se empieza al subir el arco sin flecha (la mano ya va subiendo).
const FOLLOW_THROUGH := 0.26
const RAISE_RELOAD_FROM := 0.25

## Con animaciones: "" (sin arco en alto), "nock" (encajando), "ready" (encajada, tensa con el clic),
## "recoil" (acaba de soltar) y "empty" (sin flechas). Procedural: "" (bajado), "reload" (sacando y
## encajando flecha), "ready", "release" (acaba de soltar) y "empty".
var phase: StringName = &""
## Procedural: por dónde va la recarga (0-1), los segundos desde que soltó (-1, nada de eso) y los que
## lleva sosteniendo la cuerda a tope.
var _reload: float = -1.0
var _release: float = -1.0
var _hold: float = 0.0
## La flecha sigue encajada aunque baje el arco: al volver a subirlo no hay que sacar otra.
var nocked: bool = false


func update(delta: float) -> void:
	if _combat.channels.uses_mixamo(&"bow"):
		_update_animated(delta)
	else:
		_update_posed(delta)


## Acaba de salir la flecha.
func loose() -> void:
	nocked = false
	if _combat.channels.uses_mixamo(&"bow"):
		_clip(&"bow_recoil", 0.0)
		phase = &"recoil"
	else:
		phase = &"release"
		_release = 0.0


## Aún está en el gesto de soltar.
func is_loosing() -> bool:
	return phase == &"recoil" or phase == &"release"


## El arco, bajado.
func reset() -> void:
	phase = &""
	_reload = -1.0
	_release = -1.0
	_hold = 0.0


## Arco procedural (ArcheryPose): al subirlo saca una flecha si no la lleva encajada; tras
## soltar sostiene el gesto y, si sigue apuntando y quedan flechas, va a por otra a la aljaba.
func _update_posed(delta: float) -> void:
	var has_ammo := _combat.ranged.ammo_count() > 0
	var keep := _combat.ranged.is_held()
	match phase:
		&"":
			if nocked and has_ammo:
				phase = &"ready"
			elif has_ammo:
				phase = &"reload"
				_reload = RAISE_RELOAD_FROM
			else:
				phase = &"empty"
		&"reload":
			_reload += delta / ArcheryPose.RELOAD_TIME
			if _release >= 0.0:
				_release += delta
			if _reload >= 1.0:
				_reload = -1.0
				_release = -1.0
				nocked = true
				phase = &"ready"
		&"release":
			_release += delta
			if _release >= FOLLOW_THROUGH and keep:
				if has_ammo:
					phase = &"reload"
					_reload = 0.0
				else:
					phase = &"empty"
			elif _release >= FOLLOW_THROUGH + 0.2:
				phase = &"empty"
		&"empty":
			_release = -1.0
			if has_ammo and keep:
				phase = &"reload"
				_reload = 0.0
		&"ready":
			if not has_ammo:
				nocked = false
				phase = &"empty"
	_hold = _hold + delta if _combat.ranged.draw >= 1.0 else 0.0
	var a := _combat.pose.archery
	a.draw = _combat.ranged.draw
	a.release_t = _release
	a.reload = _reload if phase == &"reload" else -1.0
	a.hold_t = _hold
	a.nocked = phase == &"ready"
	a.fatigue = clampf(1.0 - _combat.stamina.stamina / (_combat.stamina.max_stamina * 0.25), 0.0, 1.0)


## Arco con las animaciones del Pro Longbow Pack (BowAnimRig coloca arco, cuerda y flecha): la
## mano va por encima del hombro a la aljaba, saca la flecha y la encaja (bow_draw hasta
## NOCK_T); tensar arrastra el resto de bow_draw con la tensión real y a tope se queda en su
## final; al soltar suena bow_recoil, que acaba donde empieza bow_draw: si sigue apuntando, va a
## por otra flecha sin cortes.
func _update_animated(delta: float) -> void:
	var has_ammo := _combat.ranged.ammo_count() > 0
	var keep := _combat.ranged.is_held()
	var t := _combat.channels.time_of("upper")
	match phase:
		&"":
			nocked = false
			if has_ammo:
				_clip(&"bow_draw", 0.0)
				phase = &"nock"
			else:
				phase = &"empty"
		&"nock":
			t += delta * NOCK_SPEED
			_clip(&"bow_draw", minf(t, BowAnimRig.NOCK_T))
			if t >= BowAnimRig.NOCK_T:
				phase = &"ready"
				nocked = true
		&"ready":
			if not has_ammo:
				phase = &"empty"
				nocked = false
				_combat.channels.stop("upper")
			else:
				# A tope se queda en el último fotograma (ver BowAnimRig).
				var length := _combat.channels.clip_length(&"bow_draw")
				_clip(&"bow_draw", lerpf(BowAnimRig.NOCK_T, length, clampf(_combat.ranged.draw, 0.0, 1.0)))
		&"recoil":
			nocked = false
			t += delta * RECOIL_SPEED
			var length := _combat.channels.clip_length(&"bow_recoil")
			_clip(&"bow_recoil", minf(t, length))
			if t >= length:
				if keep and has_ammo:
					_clip(&"bow_draw", 0.0)
					phase = &"nock"
				else:
					phase = &"empty" if keep else &""
					if not keep:
						_combat.ranged.end()
		&"empty":
			if has_ammo and keep:
				phase = &""
	var rig := _combat.pose.bow_rig
	var ch: Dictionary = _combat.channels.clips["upper"]
	rig.clip = ch.anim if ch.active else &""
	rig.time = ch.time


## Deja el canal de tronco y brazos en [anim_name] a [time], arrastrado (el tiempo lo lleva el
## arco): los clips del arquero se encadenan sin fundidos y el canal no se acaba solo.
func _clip(anim_name: StringName, time: float) -> void:
	if _combat.channels.plays("upper", anim_name):
		_combat.channels.scrub("upper", time)
	else:
		_combat.channels.switch_to("upper", anim_name, 0.0, time)

class_name PlayerStrikes
extends CombatPart

## Los golpes del jugador: cuál toca (ligero, pesado, a la carrera, remate o de trabajo), cómo avanza con
## su animación y el combo. Lo que toca la hoja lo resuelve PlayerBlade, y lo que tala o pica, PlayerHarvest.

## Segundos para cargar del todo un golpe pesado manteniendo el botón.
const CHARGE_TIME := 0.9
## Un golpe ligero hasta estos segundos después de rodar sale como golpe a la carrera.
const DASH_WINDOW := 0.3
## Golpe en marcha: el que sale moviéndose suena solo en el tronco y los brazos (canales
## "run_a"/"run_b") y se sigue andando, corriendo o esprintando, a este ritmo de la marcha. Así se
## alcanza lo que huye (un conejo va a 5 m/s; esprintando, a 6).
const RUN_PACE := 0.85
## Tras acabar un golpe, segundos en que otro golpe todavía sigue el combo.
const COMBO_WINDOW := 0.4
## Momento del impacto dentro de la ventana del golpe (0..1) en que entra el golpe a un tronco o una
## roca (talar, picar).
const CHOP_IMPACT := 0.4

## El golpe en curso, de MeleeMoveset (o el último, mientras su animación acaba); vacío, ninguno.
var move: Dictionary = {}
## De qué tipo es ("light", "heavy", "dash", "finish"), de qué familia de armas y su puesto en el combo.
var move_kind: String = ""
var move_family: StringName = &""
var combo: int = 0
## El canal en el que suena.
var slot: String = "attack_a"
## Ritmo del golpe (escala de tiempo de su animación) y segundos de animación ya sonados.
var _speed: float = 1.0
var _time_before: float = 0.0
var heavy: bool = false
## Talar o picar con una herramienta (trabajo, no combate).
var working: bool = false
## Lo que hace el golpe de trabajo en curso al llegar al impacto (work_strike), en vez de cosechar.
var _work_impact := Callable()
## El golpe salió en marcha (RUN_PACE): suena en "run_a"/"run_b" y no para las piernas.
var on_the_run: bool = false
## Lo cargado del golpe pesado (0-1).
var charge: float = 0.0
var _charged: bool = false
var _whooshed: bool = false
## Hacia dónde va el golpe.
var attack_dir: Vector3 = Vector3.FORWARD
## La animación del último golpe sigue hasta su final aunque ya se pueda actuar; moverse o
## hacer otra cosa la corta.
var recovering: bool = false
var combo_left: float = 0.0


## Va un golpe pesado (cargándose o ya descargando): con la azada, allana a la altura de los pies.
func is_heavy() -> bool:
	return _combat.state == PlayerCombat.State.ATTACK and heavy


## Un golpe de trabajo con lo que se lleva en la mano (el martillo en una obra: SiteBuilder), parado
## y en el sitio como talar o picar. En el impacto llama a [on_impact], que devuelve si ha mordido
## (entonces, hitstop y temblor). false si ahora no se puede golpear (ocupado, sin aguante).
func work_strike(on_impact: Callable) -> bool:
	if not _combat.input.can_attack():
		return false
	start(false, on_impact)
	return _combat.state == PlayerCombat.State.ATTACK and _work_impact == on_impact


## Da un golpe, si queda aguante. [want_heavy]: el pesado; [impact]: un golpe de trabajo (work_strike).
func start(want_heavy: bool, impact := Callable()) -> void:
	var data := _combat.weapon()
	if data == null:
		return
	var plan := _plan(data, want_heavy, impact.is_valid())
	var next: Dictionary = plan.move
	if not _combat.stamina.spend(data.stamina_cost * float(next.get("stamina", 1.0)) * (1.6 if want_heavy else 1.0)):
		_combat.hud.flash_stamina()
		return
	if _combat.state == PlayerCombat.State.AIM:
		_combat.ranged.end()
	var victim: NPCController = plan.victim
	_combat.finisher.victim = victim
	move = next
	move_kind = plan.kind
	move_family = plan.family
	combo = plan.combo
	heavy = want_heavy
	working = plan.working
	on_the_run = plan.on_the_run
	_work_impact = impact
	charge = 0.0
	_charged = false
	_speed = maxf(data.attack_speed, 0.3) * float(move.get("speed", 1.0))
	attack_dir = choose_dir()
	if victim != null:
		attack_dir = _combat.flat(victim.global_position - _player.global_position)
		victim.ai_controller.combat_state().brace_finisher((float(move.hit.y) - float(move.from)) / _speed)
	_combat.blade.ready_for(data)
	_whooshed = false
	recovering = false
	combo_left = 0.0
	# Cada golpe en el canal que no suena: se funde sobre el anterior.
	var previous := slot
	if on_the_run:
		slot = "run_b" if slot == "run_a" else "run_a"
	else:
		slot = "attack_b" if slot == "attack_a" else "attack_a"
	_combat.channels.stop(previous)
	_time_before = float(move.get("from", 0.0))
	_combat.channels.play(slot, move.anim, _speed, _time_before)
	_combat.set_state(PlayerCombat.State.ATTACK)


## El golpe que toca ahora con [data]: {move, kind, family, combo, victim, working, on_the_run}.
func _plan(data: ItemData, want_heavy: bool, is_work: bool) -> Dictionary:
	var shield := _combat.offhand.shield_data
	var family := MeleeMoveset.family_for(data, shield != null and _combat.guarding.item() == shield)
	var after_dodge := _combat.state == PlayerCombat.State.DODGE or _combat.dodge.since < DASH_WINDOW
	# En marcha (andando, corriendo o esprintando) no se para: el golpe va en el tronco y los
	# brazos y las piernas siguen, también con el hacha o el pico (tala o pica igual si hay algo
	# delante). Saliendo de una voltereta, el golpe a la carrera de cuerpo entero. Un golpe de trabajo
	# (work_strike) siempre para.
	var running := not after_dodge and _combat.channels.ready and _player.movement.direction.length() > 0.3 and not is_work
	# Talar y picar parado es trabajo, no combate: el golpe se da en el sitio, sin paso adelante ni
	# a la carrera. Con un enemigo encima, la herramienta pega como un arma.
	var at_work := is_work or data.category == ItemData.Category.TOOL and (TreeFelling.fells(data)
		or RockMining.mines(data) or TerrainLeveling.levels(data)) and not _combat.input.enemy_near() and not running
	var kind := "heavy" if want_heavy else "light"
	if not want_heavy and not at_work and (after_dodge or (_player.movement.is_sprinting and not running)):
		kind = "dash"
	var victim := _combat.finisher.find(data) if kind == "light" and not at_work and not running else null
	if victim != null:
		kind = "finish"
	# Encadena el combo si la animación del anterior aún suena o acaba de terminar.
	var chained := (recovering or combo_left > 0.0) and move_family == family and not move.is_empty()
	var index := combo + 1 if chained and kind == move_kind else 0
	var next := MeleeMoveset.finisher(family) if victim != null else MeleeMoveset.move(family, kind, index)
	# Sin paso adelante: trabajando, el golpe se da en el sitio; en marcha, ya avanza la carrera.
	if at_work or running:
		next = next.duplicate()
		next.erase("lunge")
	return {"move": next, "kind": kind, "family": family, "combo": index, "victim": victim, "working": at_work,
		"on_the_run": running}


## Hacia dónde sale el golpe: al objetivo fijado; si no, hacia donde se mueve; si no, hacia
## donde mira la cámara. En primera persona, a donde se mira: el cuerpo se encara a su frente
## (FirstPersonSquare), y uno girado de lado metería el hombro en la vista.
func choose_dir() -> Vector3:
	if _combat.lock_target != null:
		return _combat.lock_dir()
	var heading := _combat.flat(_player.movement.direction)
	if _player.movement.direction.length() > 0.3 and heading != Vector3.ZERO \
			and not _player.camera_controller.first_person:
		return heading
	var cam := _combat.camera_forward()
	return cam if cam != Vector3.ZERO else _combat.body_forward()


## Encara el cuerpo al golpe. Se puede reorientar mientras prepara; desde el tajo, va a donde iba.
func turn(delta: float) -> void:
	if _combat.channels.time_of(slot) >= float(move.get("track", 0.5)):
		return
	var victim := _combat.finisher.victim
	if is_instance_valid(victim):
		attack_dir = _combat.flat(victim.global_position - _player.global_position)
	elif _combat.lock_target != null:
		attack_dir = _combat.lock_dir()
	elif on_the_run and _player.movement.direction.length() > 0.3 and not _player.camera_controller.first_person:
		# En marcha se tuerce con la carrera, tras lo que se persigue.
		attack_dir = _combat.flat(_player.movement.direction)
	_combat.face(attack_dir, delta, 9.0)


## El golpe avanza con su animación: los tiempos del golpe (MeleeMoveset) son segundos de ella.
## ActionChannels.advance ya la ha avanzado en este tick; lo que ha sonado va de _time_before a ahora.
func update(delta: float) -> void:
	var data := _combat.weapon()
	if data == null or move.is_empty():
		end()
		return
	var t := _combat.channels.time_of(slot)
	var prev := _time_before
	_time_before = t
	_step_ahead(prev, t, data, delta)
	var hit: Vector2 = move.hit
	if t < hit.x:
		_combat.blade.follow(data)
	elif prev <= hit.y:
		if not _whooshed:
			_whooshed = true
			CombatFx.play(_swing_sound(data), _player.global_position, {"pitch": _swing_pitch(data) * randf_range(0.96, 1.04)})
		_combat.blade.sweep(data)
	var impact := lerpf(hit.x, hit.y, CHOP_IMPACT)
	if prev < impact and t >= impact:
		_strike_ahead(data)
	if t >= float(move.commit):
		_finish()
		return
	_combat.channels.set_speed(slot, _pace(t, delta))


## Paso adelante: lo que ha recorrido la animación dentro del tramo del paso, a velocidad;
## se frena pegado a lo que tiene delante.
func _step_ahead(prev: float, t: float, data: ItemData, delta: float) -> void:
	var lunge: Vector3 = move.get("lunge", Vector3.ZERO)
	var victim := _combat.finisher.victim
	if lunge.z <= 0.0 or lunge.y <= lunge.x or (not is_instance_valid(victim) and _blocked_ahead()):
		return
	var covered := maxf(0.0, minf(t, lunge.y) - maxf(prev, lunge.x))
	var dist := covered / (lunge.y - lunge.x) * lunge.z * (1.0 + 0.3 * charge)
	if is_instance_valid(victim):
		var room := _player.global_position.distance_to(victim.global_position) - maxf(0.85, data.reach * 0.85)
		dist = minf(dist, maxf(0.0, room))
	_combat.motion = _combat.body_forward() * dist / maxf(delta, 1e-4)


## El impacto del gesto: tala o pica lo que hay delante, al alcance. Un golpe de trabajo hace lo suyo.
func _strike_ahead(data: ItemData) -> void:
	if not _work_impact.is_valid():
		_combat.harvest.strike(data)
		return
	var impact := _work_impact
	_work_impact = Callable()
	if impact.call():
		_combat.blade.hitstop = PlayerBlade.HITSTOP_TIME
		_player.camera_controller.add_shake(0.02)


## Ritmo del siguiente tick: casi parado en el hitstop; cargando, quieto arriba mientras se
## mantiene el botón (la carga completa lo suelta sola) y al soltar baja algo más deprisa.
func _pace(t: float, delta: float) -> float:
	var speed := _speed
	if _combat.blade.hitstop > 0.0:
		_combat.blade.hitstop -= delta
		speed *= 0.03
	elif heavy and move.has("charge") and not _charged and t >= float(move.charge):
		if Input.is_action_pressed("attack_1") and charge < 1.0:
			charge = minf(1.0, charge + delta / CHARGE_TIME)
			speed = 0.0
		else:
			_charged = true
	if _charged and _combat.blade.hitstop <= 0.0:
		speed *= 1.25
	return speed


## En qué parte del golpe va: &"windup" (aún no hiere), &"active" o &"recovering".
func phase() -> StringName:
	if move.is_empty():
		return &"active"
	var hit: Vector2 = move.hit
	var t := _combat.channels.time_of(slot)
	if t < hit.x:
		return &"windup"
	return &"active" if t <= hit.y else &"recovering"


## La hoja hiere ahora.
func cuts() -> bool:
	return _combat.state == PlayerCombat.State.ATTACK and not move.is_empty() and phase() == &"active"


## El golpe lleva los dos pies en el aire.
func is_airborne() -> bool:
	var air: Vector2 = move.get("air", Vector2.ZERO)
	var t := _combat.channels.time_of(slot)
	return _combat.state == PlayerCombat.State.ATTACK and not on_the_run and air.y > air.x and t >= air.x and t <= air.y


## Tono del silbido del arma: algo más grave en las de dos manos y en el golpe pesado.
func _swing_pitch(data: ItemData) -> float:
	var pitch := 1.0
	if data.two_handed:
		pitch = 0.9
	return pitch * (0.92 if heavy else 1.0)


## El silbido del arma: las pesadas (hachas, mazas, las de dos manos) mueven más aire.
func _swing_sound(data: ItemData) -> StringName:
	if data.two_handed:
		return &"swing_heavy"
	match data.weapon_type:
		ItemData.WeaponType.AXE, ItemData.WeaponType.MACE:
			return &"swing_heavy"
	return &"swing_light"


## Hay algo pegado delante (el objetivo fijado o una criatura en la cara): el paso del golpe no
## lo atraviesa.
func _blocked_ahead() -> bool:
	var forward := _combat.body_forward()
	if _combat.lock_target != null and is_instance_valid(_combat.lock_target):
		var to := _combat.lock_target.global_position - _player.global_position
		if to.length() < 1.9 and _combat.flat(to).dot(forward) > 0.3:
			return true
	for node in _combat.get_tree().get_nodes_in_group("npc"):
		var npc := node as NPCController
		if npc == null or not npc.active or npc.is_dead:
			continue
		var to := npc.global_position - _player.global_position
		if to.length() < 1.3 and _combat.flat(to).dot(forward) > 0.4:
			return true
	return false


## Guardia extra mientras dura la ventana de hyperarmor del golpe.
func armor() -> float:
	if _combat.state != PlayerCombat.State.ATTACK or move.is_empty() or not move.has("armor"):
		return 0.0
	var a: Vector3 = move.armor
	var t := _combat.channels.time_of(slot)
	return a.z if t >= a.x and t <= a.y else 0.0


## Lo que la fuerza del personaje (Progression) multiplica el daño cuerpo a cuerpo y lanzado, el
## desgaste de guardia y la potencia al talar y picar.
func strength() -> float:
	return _player.progression.strength_mult() if _player.progression != null else 1.0


## Por cuánto multiplica el golpe en curso el daño del arma ([key] = "damage") o su desgaste de guardia
## ("poise"): el combo, la fuerza y la carga.
func force(data: ItemData, key: String) -> float:
	var out := float(move.get(key, 1.0)) * strength()
	return out * lerpf(1.25, data.heavy_multiplier, charge) if heavy else out


## El golpe ha llegado al final de su gesto: queda libre para lo siguiente (lo que se pulsó
## sale ahora) y su animación sigue hasta acabar mientras no se haga otra cosa.
func _finish() -> void:
	_combat.finisher.victim = null
	heavy = false
	recovering = true
	combo_left = COMBO_WINDOW
	_combat.channels.set_speed(slot, _speed)
	if _combat.state == PlayerCombat.State.ATTACK:
		_combat.set_state(PlayerCombat.State.IDLE)
	_combat.ranged.resume()


## La animación del último golpe acaba sola en MeleeMoveset "end", o antes si se mueve o hace
## otra cosa.
func update_recovery(input_dir: Vector3) -> void:
	if not recovering:
		return
	var done: bool = move.is_empty() or _combat.channels.time_of(slot) >= float(move.get("end", 99.0)) \
		or not _combat.channels.clips[slot].active
	if _combat.state != PlayerCombat.State.IDLE or input_dir.length() > 0.2 or done:
		recovering = false
		if _combat.state != PlayerCombat.State.ATTACK:
			_combat.channels.stop(slot)


## Deja el golpe a medias (se ha soltado el arma).
func end() -> void:
	abort()
	move = {}
	if _combat.state == PlayerCombat.State.ATTACK:
		_combat.set_state(PlayerCombat.State.IDLE)
	_combat.ranged.resume()


## Corta el golpe y su animación (tambaleo, esquiva, muerte, carga de partida).
func abort() -> void:
	_combat.finisher.victim = null
	heavy = false
	recovering = false
	_combat.blade.hitstop = 0.0
	for channel: String in ["attack_a", "attack_b", "run_a", "run_b"]:
		_combat.channels.stop(channel)

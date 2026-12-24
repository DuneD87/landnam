class_name CompanionSeating
extends CompanionPart

## Sentarse: en una bancada de un barco a la orden, en un banco o a una mesa a descansar (SettlerLeisure) y
## en un banco de la iglesia (CompanionChurch). Sentado va pegado a su asiento y, si tiene remo, rema.

## En una bancada (RowingBench): va hasta ella y se sienta a menos de SEAT_REACH m; si en BOARD_TIME s
## no llega (un barco en el agua, sin camino), aparece sentado. Sentarse es la del trono (sentarse al
## revés para levantarse no hace falta: aparece de pie delante). Remando, ANIM_ROW si existe, a la
## par de su remo (BoatOars.phase, más ROW_PHASE de desfase).
const SEAT_REACH := 1.2
const BOARD_TIME := 12.0
const ANIM_SIT_DOWN := &"village/throne_sit"
const ANIM_SEATED := &"village/throne_idle"
const ANIM_ROW := &"village/row"
const ROW_PHASE := 0.0
const RowingPoseScript = preload("res://scripts/world/rowing_pose.gd")
## Al cargar: lo que espera a que aparezca su bancada (los barcos se recrean al cargar).
const PENDING_TIME := 5.0

## La bancada en la que se sienta o a la que va (RowingBench); on_bench mientras la tenga.
var bench: RowingBench
var on_bench := false
## Se ha sentado a descansar (SettlerLeisure), no por una orden: se levanta en cuanto le toque otra cosa.
var lounging := false
var seated := false
var _board_left := 0.0
## Sentado: su cuerpo en el marco de la bancada; sentándose, de dónde viene y cuánto lleva.
var _seat_pose := Transform3D.IDENTITY
var rowing_pose: RowingPoseScript
var _stand_pose := Transform3D.IDENTITY
var sit_time := -1.0
var _sit_length := 0.0
## Al cargar: el entity_id de la bancada en la que iba sentado, hasta encontrarla.
var pending := ""
var _pending_left := 0.0


## A sentarse en [b] (RowingBench): espera allí sentado (Mode.WAIT) hasta que se le diga que siga.
## Va andando y se sienta; si no llega en BOARD_TIME s, aparece sentado. Falso si no puede.
func board(b: RowingBench) -> bool:
	if b == null or not _c.can_obey() or not b.is_free_for(_c):
		return false
	if b == bench and on_bench:
		return true
	stand_up()
	_c.leave_base()
	_c.fight.stand_down()
	_c.chatting = false
	_c._goto = Vector3.INF
	_c.mode = Companion.Mode.WAIT
	_c.idle = 0.0
	head_for(b)
	return true


## Se queda con [b] y va a sentarse en ella.
func head_for(b: RowingBench) -> void:
	bench = b
	on_bench = true
	b.occupant = _c
	b.seated = false
	_board_left = BOARD_TIME
	_c._stuck = 0.0
	_c._path_dest = Vector3.INF


## Si va sentado a un remo.
func is_rowing() -> bool:
	return seated and is_instance_valid(bench) and bench.has_oar()


## La bancada que tiene (sentado o yendo a ella), o null. Los bancos de la iglesia no cuentan (no se
## guardan ni son de «A los bancos»: CompanionChurch.seat).
func seat() -> RowingBench:
	return bench if on_bench and not lounging and is_instance_valid(bench) and not bench is ChurchSeat else null


## Si está sentado a descansar en un banco o a una mesa (lounge).
func is_lounging() -> bool:
	return seated and lounging


## Se sienta a descansar en [b] (SettlerLeisure), desde donde está. No es una orden: no espera ni se guarda.
func lounge(b: RowingBench) -> void:
	bench = b
	on_bench = true
	lounging = true
	b.occupant = _c
	sit(true)


## Lo de cada tick mientras tiene asiento, antes que nada. Cierto si ya no hay más que hacer este tick:
## espera su bancada o va sentado, que ni pelea ni se mueve (su sitio lo pone frame, con la bancada).
func step(delta: float, distance: float) -> bool:
	if pending != "":
		_find_pending(delta)
		if pending != "":
			_c.velocity = Vector3.ZERO
			return true
	if on_bench and (not is_instance_valid(bench) or not bench.is_inside_tree() or bench.is_queued_for_deletion()):
		stand_up()
	if seated and lounging and _lounge_step(delta, distance):
		return true
	if not seated:
		return false
	_c.velocity = Vector3.ZERO
	_c.fight.target = null
	_c.wounds.recover(delta)
	_c.say_left = maxf(0.0, _c.say_left - delta)
	# En el banco de la iglesia, un rato; luego vuelve a lo suyo.
	if bench is ChurchSeat:
		_c.church.left -= delta
		if _c.church.pew != bench or _c.church.left <= 0.0 or _c.mode != Companion.Mode.SETTLE:
			_c.church.leave()
	return true


## Un paso sentado a descansar: vigila, come y vive como de pie. Falso si se levanta: le toca otra cosa.
func _lounge_step(delta: float, distance: float) -> bool:
	_c.velocity = Vector3.ZERO
	_c.wounds.recover(delta)
	_c.life.tick(delta, true)
	_c.say_left = maxf(0.0, _c.say_left - delta)
	_c.fight.watch(delta, distance)
	if _can_lounge(distance) and (_c.chatting or _keeps_lounging(delta)):
		_c.leisure.enliven(delta)
		return true
	_c.leisure.clear()
	if lounging:
		stand_up()
	return false


## Nada urgente lo levanta.
func _can_lounge(distance: float) -> bool:
	return _c.mode == Companion.Mode.SETTLE and _c.fight.target == null and distance <= Companion.FREEZE \
		and not _c.church.is_called() and not _c.life.homing and not _c._goto.is_finite() \
		and not _c.falls.is_running()


## Aún es hora de descansar (ni dormir, ni comer, ni trabajar) y SettlerLeisure sigue con el rato.
func _keeps_lounging(delta: float) -> bool:
	var h := _c.solar_hour()
	if _c.work.sleeps(h) or (_c.meals.trip != null and _c.leisure._servings.is_empty()):
		return false
	var stays := _c.leisure.warm_up() if _c.leisure.warming else (_c.leisure.dining or not _c.work.on_duty(h))
	return stays and _c.leisure.lounge(delta)


## Al cargar: se sentará en la bancada [id] (entity_id) en cuanto aparezca, si aparece pronto.
## Mientras la busca va sin colisión y quieto: se guardó sentado, con la cápsula metida en la
## cubierta, y un CharacterBody solapado con el casco lo empuja como un muro y lo lanza por el aire.
func sit_on_load(id: String) -> void:
	pending = id
	_pending_left = PENDING_TIME
	_c.shape.disabled = true
	_c.velocity = Vector3.ZERO


## Se levanta de su bancada (o deja de ir a ella) y queda de pie delante de ella.
func stand_up() -> void:
	if pending != "":
		pending = ""
		_c.shape.disabled = seated
		if not seated:
			_c.unbury()
	if not on_bench:
		return
	var b := bench if is_instance_valid(bench) else null
	bench = null
	on_bench = false
	if b != null and b.occupant == _c:
		b.occupant = null
		b.seated = false
	lounging = false
	if not seated:
		return
	seated = false
	if rowing_pose != null:
		rowing_pose.active = false
		rowing_pose.bench = null
	sit_time = -1.0
	_c.shape.disabled = false
	_c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	_c.velocity = Vector3.ZERO
	if b != null and b.is_inside_tree():
		_c.global_position = b.global_transform * b.stand_point()
		_c._forward = _c._tangent(-b.global_basis.z)
	# Delante de la bancada puede haber otra bancada, un remo o la borda.
	_c.unbury()
	_c._pose(_c.up_at(_c.global_position))
	_c.reset_physics_interpolation()
	_c.play(Villager.ANIM_IDLE, 0.3)


## Busca la bancada en la que iba sentado al guardar; si no aparece a tiempo, se queda de pie.
func _find_pending(delta: float) -> void:
	var b := RowingBench.find(_c.get_tree(), pending)
	if b != null and b.is_free_for(_c) and b.is_inside_tree():
		pending = ""
		if board(b):
			sit(false)
		else:
			_release()
		return
	_pending_left -= delta
	if _pending_left <= 0.0:
		pending = ""
		_release()


## Vuelve a chocar: se guardó sentado, con su cápsula metida en la cubierta.
func _release() -> void:
	_c.shape.disabled = false
	_c.unbury()


## Un paso hacia su bancada: [hacia dónde, a qué velocidad]. Al llegar (o al acabarse el tiempo) se sienta.
func board_step(up: Vector3, delta: float) -> Array:
	_board_left -= delta
	var to := bench.global_position - _c.global_position
	var flat := to.slide(up).length()
	if (flat < SEAT_REACH and absf(to.dot(up)) < 1.2) or _board_left <= 0.0:
		sit(flat < SEAT_REACH * 2.0)
		return STILL
	return [_c.steer(bench.global_position, SEAT_REACH * 0.5, delta), Companion.approach_speed(flat)]


## Se sienta en su bancada; con [walked], sentándose desde donde está (la del trono), y si no, de golpe.
func sit(walked: bool) -> void:
	seated = true
	bench.seated = true
	_c.fight.target = null
	_c.hands.put_down()
	_c._moving = false
	_c.shape.disabled = true
	_c.velocity = Vector3.ZERO
	# Las caderas, en el asiento: se mide con la pose sentada puesta (como el jugador en el trono).
	_c.anim_player.speed_scale = 1.0
	_c.anim_player.play(ANIM_SEATED, 0.0)
	_c.anim_player.advance(0.0)
	var facing := Basis(Vector3.UP, PI)
	# La cadera debe quedar apoyada también en reposo, antes de que intervenga RowingPose.
	_seat_pose = Transform3D(facing, bench.seat_point() - facing * hips_in_body())
	if rowing_pose == null:
		rowing_pose = RowingPoseScript.new()
		rowing_pose.frame_node = _c
		_c.model.get_node("Armature/Skeleton3D").add_child(rowing_pose)
	rowing_pose.bench = bench
	rowing_pose.active = false
	_stand_pose = bench.global_transform.orthonormalized().affine_inverse() * _c.global_transform
	_c.anim = &""
	if walked and _c.anim_player.has_animation(ANIM_SIT_DOWN):
		_c.play(ANIM_SIT_DOWN, 0.15)
		_sit_length = maxf(_c.anim_player.get_animation(ANIM_SIT_DOWN).length, 0.1)
		sit_time = 0.0
	else:
		_c.play(ANIM_SEATED, 0.0)
		sit_time = -1.0
	_c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	frame(0.0)


## Dónde quedan las caderas en su marco con su pose y sus proporciones (Villager.hips_in_body).
func hips_in_body() -> Vector3:
	return Villager.hips_in_body(_c, _c.model)


## Sentado va pegado a la bancada en cada fotograma (con la pose interpolada del barco: en el paso
## de física iría un paso por detrás y resbalaría sobre el asiento al navegar).
func frame(delta: float) -> void:
	if not seated or not is_instance_valid(bench) or not bench.is_inside_tree():
		return
	var seat_frame := bench.get_global_transform_interpolated().orthonormalized()
	if sit_time >= 0.0:
		sit_time += delta
		var s := smoothstep(0.0, 1.0, clampf(sit_time / _sit_length, 0.0, 1.0))
		_c.global_transform = seat_frame * _stand_pose.interpolate_with(_seat_pose, s)
		if sit_time >= _sit_length:
			sit_time = -1.0
			_c.play(ANIM_SEATED, 0.3)
			# Los que descansan juntos, cada uno en su punto del clip: si no, respiran todos a la vez.
			if lounging:
				_c.anim_player.seek(_c.rng.randf() * _c.anim_player.get_animation(ANIM_SEATED).length)
		return
	_c.global_transform = seat_frame * _seat_pose
	rowing_pose.active = bench.has_oar()
	_c._forward = _c._tangent(_c.global_basis.z)
	if _c.chatting:
		return
	var body := bench.ship()
	var oars := body.oars() if body != null else null
	if oars != null and oars.direction != 0 and bench.is_rowing() and _c.anim_player.has_animation(ANIM_ROW):
		_c.play(ANIM_ROW, 0.3)
		_c.anim_player.speed_scale = 0.0
		var length := _c.anim_player.get_animation(ANIM_ROW).length
		_c.anim_player.seek(fposmod(oars.phase() + ROW_PHASE, 1.0) * length, true)
	elif _c.anim != ANIM_SEATED:
		_c.play(ANIM_SEATED, 0.3)

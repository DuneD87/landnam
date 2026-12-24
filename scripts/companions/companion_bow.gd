class_name CompanionBow
extends CompanionPart

## Arco (CompanionGear.bow, con flechas en el morral): dispara a lo que está a más de MIN m y a
## menos de RANGE (más lejos, se acerca); si se le echa encima a menos de CLOSE mientras tensa,
## lo deja y pelea con la mano. Tensa con bow_draw (a DRAW_SPEED), aguanta HOLD s, suelta con
## bow_recoil y respira PAUSE s. Apunta adelantándose a la fiera y a la caída de la flecha, con
## SPREAD grados de error.
const MIN := 6.0
const CLOSE := 3.0
const RANGE := 35.0
const DRAW_SPEED := 1.0
const HOLD := Vector2(0.15, 0.5)
const PAUSE := Vector2(0.5, 1.2)
const SPREAD := 1.5
const ANIM_DRAW := &"combat/bow_draw"
const ANIM_RECOIL := &"combat/bow_recoil"

## Lo que pesa la pose del arco (0-1), sin suavizar.
var aim_weight := 0.0
## Con el arco fuera; tensándolo, lo que le queda para soltar (s; −1 si no tensa).
var out := false
var draw_left := -1.0


## Si puede disparar: lleva arco y le quedan flechas.
func can_shoot() -> bool:
	return _c.gear.bow != null and _c.gear.ammo_left(_c.pack) > 0


## Si desde el pecho ve la fiera (nada del mundo entre medias).
func clear_shot() -> bool:
	var from := _c.global_position + _c.up_direction * 1.4
	var query := PhysicsRayQueryParameters3D.create(from, _c.fight.target.get_lock_point(), PhysicsLayers.WORLD,
		[_c.get_rid()])
	return _c.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Saca el arco (guarda lo de la mano) y empieza a tensar: saca la flecha, la encaja y tensa.
func draw() -> void:
	out = true
	_c.hands.show()
	_c.defense.lower()
	_c.play(ANIM_DRAW, 0.15, true)
	_c.anim_player.speed_scale = DRAW_SPEED
	var length := _c.anim_player.get_animation(ANIM_DRAW).length / DRAW_SPEED \
		if _c.anim_player.has_animation(ANIM_DRAW) else 1.0
	draw_left = length + _c.rng.randf_range(HOLD.x, HOLD.y)
	# Mientras tensa, el movimiento no le cambia la animación (Companion._animate).
	_c.fight.attack_left = draw_left + 0.05
	_c.fight.hit_at = -1.0


## Tensando: la encara y suelta a su tiempo. Falso si lo deja porque se le ha echado encima ([distance] m).
func keep_drawing(toward: Vector3, distance: float, up: Vector3, delta: float) -> bool:
	if distance < CLOSE:
		cancel()
		return false
	_c._face(toward, delta)
	draw_left -= delta
	if draw_left < 0.0:
		_loose(up)
	return true


## Deja de tensar (sin soltar la flecha).
func cancel() -> void:
	if draw_left < 0.0:
		return
	draw_left = -1.0
	_c.fight.attack_left = 0.0
	_c.anim = &""


## Guarda el arco.
func put_away() -> void:
	cancel()
	out = false


## Suelta la flecha hacia la fiera: adelantándose a lo que corre y a lo que cae la flecha, con algo de
## error. Gasta una flecha del morral.
func _loose(up: Vector3) -> void:
	draw_left = -1.0
	var bow := _c.gear.bow
	var ammo := _c.gear.ammo()
	var target := _c.fight.target
	if bow == null or ammo == null or _c.pack.get_item_count(ammo) <= 0 or not _c.fight.alive(target):
		_c.fight.attack_left = 0.0
		return
	var from := _c.gear.bow_hand() + _c._forward * 0.3
	var aim := target.get_lock_point()
	var speed := maxf(float(bow.projectile_speed), 10.0)
	var flight := from.distance_to(aim) / speed
	aim += target.velocity * flight
	flight = from.distance_to(aim) / speed
	aim += up * 0.5 * _c.gravity * flight * flight
	var dir := (aim - from).normalized()
	var side := dir.cross(up).normalized()
	dir = dir.rotated(up, deg_to_rad(_c.rng.randf_range(-SPREAD, SPREAD)))
	if side != Vector3.ZERO:
		dir = dir.rotated(side, deg_to_rad(_c.rng.randf_range(-SPREAD, SPREAD) * 0.6))
	var projectile := CombatProjectile.new()
	projectile.kind = CombatProjectile.Kind.ARROW
	projectile.shooter = _c
	projectile.item_data = ammo
	projectile.planet_node = _player.get("planet")
	projectile.damage = (float(bow.damage) + float(ammo.damage)) * CompanionFight.DAMAGE_SCALE
	projectile.poise = bow.poise_damage * CompanionFight.DAMAGE_SCALE
	projectile.damage_kind = bow.damage_kind
	projectile.penetration = maxf(bow.armor_penetration, ammo.armor_penetration)
	projectile.set_exclude([_c.get_rid(), _c.hurtbox.get_rid()])
	_c.get_tree().current_scene.add_child(projectile)
	projectile.launch(from, dir, speed)
	CombatFx.play(&"bow_release", from)
	_c.pack.remove_item(ammo, 1)
	_c.play(ANIM_RECOIL, 0.05, true)
	_c.fight.attack_left = _c.anim_player.get_animation(ANIM_RECOIL).length \
		if _c.anim_player.has_animation(ANIM_RECOIL) else 0.5
	_c.fight.pause_left = _c.rng.randf_range(PAUSE.x, PAUSE.y)
	_c.hands.armed_left = CompanionHands.ARMED_TIME


## Con el arco tensándose o soltando: la pose del arco entra (y sale al guardarlo) y sigue el clip que
## suena, con el tronco hacia la fiera.
func update(delta: float) -> void:
	var clip := &""
	if out and (_c.anim == ANIM_DRAW or _c.anim == ANIM_RECOIL) and _c.anim_player.is_playing():
		clip = &"bow_draw" if _c.anim == ANIM_DRAW else &"bow_recoil"
	aim_weight = move_toward(aim_weight, 1.0 if clip != &"" else 0.0, delta * 6.0)
	if _c.pose == null and aim_weight <= 0.0:
		return
	var p := _c.combat_pose()
	p.aim_weight = smoothstep(0.0, 1.0, aim_weight)
	p.bow_rig.clip = clip
	p.bow_rig.time = _c.anim_player.current_animation_position if clip != &"" else 0.0
	if _c.fight.alive(_c.fight.target):
		p.aim_dir = (_c.fight.target.get_lock_point() - _c.gear.bow_hand()).normalized()
	else:
		p.aim_dir = _c._forward


## El arco, la cuerda y la flecha sobre las manos ya posadas (CombatPose.after_pose).
func place(p: CombatPose) -> void:
	_c.gear.place_bow(p, p.aim_weight)

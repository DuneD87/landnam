extends Node3D

## godot --headless --path . res://tests/monsters/test_wraith_climb.tscn
## El espectro trepa: en una galería de cajas (suelo, dos paredes y techo a 7 m), un trepador que caza
## una presa a 30 m se agarra a una pared, sube al techo, se deja caer sobre ella con el ataque drop y
## acaba de pie a su lado, sin daño por la caída. Los ojos le brillan.

const CEILING := 7.0
const HALF_WIDTH := 4.0

var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _ready() -> void:
	_run.call_deferred()


func _planet() -> Node3D:
	var planet_script := GDScript.new()
	planet_script.source_code = "extends Node3D\nvar planet = null\nvar gravity_strength := 9.8\n" \
		+ "var water_sphere = null\nvar world_map = null\n" \
		+ "func get_gravity_direction(_p: Vector3) -> Vector3:\n\treturn Vector3.DOWN\n"
	planet_script.reload()
	var planet := Node3D.new()
	planet.set_script(planet_script)
	add_child(planet)
	planet.global_position = Vector3(0, -100000, 0)
	return planet


func _box(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = center


func _gallery() -> void:
	_box(Vector3(0, -0.5, 20), Vector3(20, 1, 120))
	_box(Vector3(0, CEILING + 0.5, 20), Vector3(20, 1, 120))
	_box(Vector3(HALF_WIDTH + 0.5, CEILING * 0.5, 20), Vector3(1, CEILING, 120))
	_box(Vector3(-HALF_WIDTH - 0.5, CEILING * 0.5, 20), Vector3(1, CEILING, 120))


func _run() -> void:
	var planet := _planet()
	_gallery()
	await get_tree().physics_frame
	var wraith := (load(Wraith.SCENE_PATH) as PackedScene).instantiate() as Wraith
	add_child(wraith)
	wraith.planet = planet
	wraith.global_position = Vector3(0, 0.05, 0)
	wraith.climber = true
	wraith.perception.set_physics_process(false)
	var health := wraith.health_component.health
	var prey := Node3D.new()
	add_child(prey)
	prey.global_position = Vector3(0, 0, 30)
	for i in 10:
		await get_tree().physics_frame
	check(wraith._eye_material != null and wraith._eye_material.emission_enabled
		and wraith._eye_material.emission_energy_multiplier > 0.5,
		"los ojos brillan (%.1f)" % (wraith._eye_material.emission_energy_multiplier if wraith._eye_material else 0.0))
	wraith.hunt(prey)

	var attached := -1.0
	var top := 0.0
	var on_ceiling := false
	var ceiling_walk := 0.0
	var dropped := -1.0
	var drop_attack := false
	var climb_anim := false
	var t := 0.0
	var landed := -1.0
	while t < 25.0:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		t += dt
		if wraith.is_climbing():
			if attached < 0.0:
				attached = t
			top = maxf(top, wraith.global_position.y)
			if wraith._surface_up.dot(Vector3.UP) < -0.7:
				on_ceiling = true
				ceiling_walk += wraith.velocity.length() * dt
			climb_anim = climb_anim or wraith.current_animation in [AnimationController.Anim.SWIM,
				AnimationController.Anim.SWIM_IDLE]
		if wraith._leap_left > 0.0 and dropped < 0.0:
			dropped = t
			var runner := wraith._combat.runner
			drop_attack = runner.attack != null and runner.attack.id == &"drop"
		if dropped >= 0.0 and OS.has_environment("CLIMB_DEBUG"):
			print("t=%.2f pos=%s vel=%s floor=%s leap=%.2f up=%s" % [t, wraith.global_position, wraith.velocity, wraith.is_on_floor(), wraith._leap_left, wraith.up_direction])
		if dropped >= 0.0 and wraith._leap_left <= 0.0 and wraith.is_on_floor() and not wraith.is_climbing():
			landed = t
			break
	check(attached >= 0.0, "se agarra a una pared (a los %.1f s)" % attached)
	check(climb_anim, "trepando pone la animación de trepar")
	check(top > 3.0, "sube por la pared (hasta %.1f m)" % top)
	check(on_ceiling and ceiling_walk > 2.0, "anda por el techo (%.1f m)" % ceiling_walk)
	check(dropped >= 0.0 and drop_attack, "se deja caer con el ataque drop (a los %.1f s)" % dropped)
	check(landed >= 0.0, "toca suelo después (a los %.1f s)" % landed)
	var near := wraith.global_position.distance_to(prey.global_position)
	check(near < 3.0, "cae junto a la presa (a %.1f m)" % near)
	for i in 30:
		await get_tree().physics_frame
	check(wraith.global_basis.y.normalized().dot(Vector3.UP) > 0.9, "acaba de pie (%.2f)" % wraith.global_basis.y.normalized().dot(Vector3.UP))
	check(is_equal_approx(wraith.health_component.health, health), "sin daño por la caída (%.0f de %.0f)" % [wraith.health_component.health, health])
	print("WRAITH CLIMB: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)

class_name CombatFx
extends RefCounted

## Efectos de combate: sangre, polvo de impacto y sonidos. Cada sonido es el SoundEvent
## "combat_<id>" del catálogo de AudioManager (clips de verdad en audio/combat/, ver
## tools/audio/build_combat_sounds.py); si no está, suena una versión sintetizada (ruido filtrado,
## golpes graves, cuerda), la suya o la de SYNTH_STANDIN, servida igual por AudioManager.

const RATE := 22050
## Sonido sintetizado que hace las veces de uno que solo existe con clips de verdad.
const SYNTH_STANDIN := {
	&"swing_light": &"swing_windup", &"swing_heavy": &"swing_windup", &"claw_swipe": &"bear_swipe",
	&"hit_slash": &"hit_flesh", &"hit_pierce": &"hit_flesh",
	&"bear_huff": &"bear_growl", &"bear_hurt": &"bear_growl", &"bear_death": &"bear_roar",
	&"lion_roar": &"bear_roar", &"lion_growl": &"bear_growl", &"lion_hurt": &"bear_growl",
	&"lion_death": &"bear_roar",
	# El remate grave del cartel de HAS MUERTO: el quejido sintético, no el grito del jugador.
	&"death_stinger": &"player_death",
	&"block_wood": &"hit_blunt", &"block_metal": &"hit_world", &"parry": &"hit_world",
	&"guard_break": &"hit_blunt",
}

static var _events: Dictionary = {}
static var _droplet_mesh: QuadMesh
static var _mist_mesh: QuadMesh
static var _shrink: CurveTexture
static var _mist_grow: CurveTexture
static var _mist_fade: GradientTexture1D

const ImpactFragments := preload("res://scripts/combat/impact_fragments.gd")
const CONTACT_SHADER := preload("res://shaders/combat/contact_burst.gdshader")
const GUARD_SPARK_SHADER := preload("res://shaders/combat/guard_spark.gdshader")
const CUE_SHADER := preload("res://shaders/combat/attack_cue.gdshader")
const PARRY_SHADER := preload("res://shaders/combat/parry_burst.gdshader")
const HIT_GOLD := Color(1.0, 0.56, 0.17)
const HIT_RED := Color(1.0, 0.16, 0.06)
const HIT_STEEL := Color(0.57, 0.79, 1.0)
const DROPLET_SHADER := preload("res://shaders/combat/blood_droplet.gdshader")
const MIST_SHADER := preload("res://shaders/combat/blood_mist.gdshader")


## Suena el efecto [id] en [pos]. opts se pasa a AudioManager (pitch, volume_offset_db…), salvo
## que aquí el pitch es relativo: multiplica el del evento, en vez de sustituirlo. Es lo que piden
## quienes lo pasan (la voz de la criatura, una variación), y el del evento lleva el tono de la
## familia: el mamut barrita con los clips del elefante, más graves; el puma, con los de un gato.
static func play(id: StringName, pos: Vector3, opts: Dictionary = {}) -> void:
	var ev := _event(id)
	if ev == null:
		return
	if opts.has("pitch"):
		opts = opts.duplicate()
		opts["pitch"] = float(opts["pitch"]) * ev.roll_pitch()
	AudioManager.play_event_3d(ev, pos, opts)


## Marca el contacto aunque se juegue sin sangre. Se dibuja en el mundo, con
## profundidad, y sigue el origen flotante. En primera persona no tapa la vista.
static func contact(body: Node3D, info: DamageInfo, tint: Color, power := 1.0) -> void:
	var camera := body.get_viewport().get_camera_3d()
	var host := _host(body)
	if camera == null or host == null or camera.is_position_behind(info.point):
		return
	var distance := camera.global_position.distance_to(info.point)
	if distance < 0.7 or distance > 40.0:
		return
	var basis := camera.global_basis.orthonormalized()
	var motion := basis.inverse() * info.blade_motion
	var angle := atan2(motion.y, motion.x) if motion.length_squared() > 0.0001 else -0.75
	var pos := info.point + (camera.global_position - info.point).normalized() * 0.16
	var size := minf(1.28 * power, distance * 0.42)
	_contact_burst(host, Transform3D(basis * Basis(Vector3.BACK, angle), pos), size, tint,
		info.kind == ItemData.DamageKind.SLASH)


## El arco se abre desde la defensa. En primera persona, un arma junto al ojo
## puede quedar fuera de campo: conserva la señal en el borde interior de la vista.
static func parry(player: PlayerController, point: Vector3, direction: Vector3) -> void:
	play(&"parry", point, {"volume_offset_db": 3.0})
	sparks(player, point, direction)
	var camera := player.camera
	var host := _host(player)
	if camera == null or host == null:
		return
	var at := point
	if player.camera_controller.first_person:
		var local := camera.to_local(point)
		local.z = minf(local.z, -0.55)
		local.x = clampf(local.x, local.z * 0.55, -local.z * 0.55)
		local.y = clampf(local.y, local.z * 0.34, -local.z * 0.34)
		at = camera.to_global(local)
	var size := minf(3.8, camera.global_position.distance_to(at) * 0.55)
	_contact_burst(host, Transform3D(camera.global_basis, at), size, HIT_GOLD, false, true)


static func _contact_burst(host: Node, frame: Transform3D, size: float, tint: Color, slash: bool, parried := false) -> void:
	var mat := ShaderMaterial.new()
	if parried:
		mat.shader = PARRY_SHADER
		mat.render_priority = 2
	else:
		mat.shader = CONTACT_SHADER
		mat.set_shader_parameter(&"tint", tint)
		mat.set_shader_parameter(&"slash", 1.0 if slash else 0.28)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = mat
	var burst := MeshInstance3D.new()
	burst.name = "ParryBurst" if parried else "ContactBurst"
	burst.mesh = quad
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(burst)
	burst.global_transform = frame
	burst.add_to_group(&"floating_origin")
	burst.reset_physics_interpolation()
	var tween := burst.create_tween()
	tween.tween_method(func(t: float): mat.set_shader_parameter(&"age", t), 0.0, 1.0, 0.36 if parried else 0.22)
	tween.tween_callback(burst.queue_free)


## Salpicadura de un golpe (ver blood()): por debajo de SPRAY_MIN no saca gotas al aire, solo la
## herida; desde SPRAY_GROUND llegan al suelo.
const SPRAY_MIN := 0.12
const SPRAY_GROUND := 0.45


## Sangre de un golpe de combate ([info] ya recibido: trae lo que la armadura o la piel dejaron
## pasar). Lo que para la protección ni salpica ni mancha igual: ver blood().
static func hit_blood(target: Node, point: Vector3, direction: Vector3, info: DamageInfo) -> void:
	if info.guarded in [Guard.Result.BLOCKED, Guard.Result.PARRIED] or info.mitigated <= 0.0:
		return
	var raw := info.amount * info.part_multiplier
	var absorbed := 1.0 - clampf(info.mitigated / raw, 0.0, 1.0) if raw > 0.0 else 0.0
	blood(target, point, direction, info.kind, info.mitigated, absorbed, info)


## El daño real decide el tamaño de la herida. El combate añade un abanico
## según la trayectoria y el filo sin cambiar el goteo del despiece o la fauna.
static func blood(target: Node, point: Vector3, direction: Vector3,
		kind := ItemData.DamageKind.SLASH, amount := 25.0, absorbed := 0.0, hit: DamageInfo = null) -> void:
	var start := Time.get_ticks_usec()
	_blood(target, point, direction, kind, amount, absorbed, hit)
	DebugStats.report_cost(&"combate:sangre", Time.get_ticks_usec() - start)


static func _blood(target: Node, point: Vector3, direction: Vector3,
		kind: ItemData.DamageKind, amount: float, absorbed: float, hit: DamageInfo) -> void:
	if SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		return
	var host := _host(target)
	if host == null:
		return
	var dir := direction.normalized() if direction.length_squared() > 1e-6 else -_down()
	var severity := clampf(amount / 25.0, 0.0, 2.5)
	var open := 1.0 - clampf(absorbed, 0.0, 0.9)
	var spray := minf(pow(severity, 1.6) * open, 2.2)
	if hit != null:
		var up := -_down()
		var cut := hit.blade_motion.slide(up).normalized() if not up.is_zero_approx() else Vector3.ZERO
		if kind == ItemData.DamageKind.SLASH and not cut.is_zero_approx():
			dir = (dir * 0.45 + cut * 0.8).normalized()
		dir = (dir + up * (0.12 if kind == ItemData.DamageKind.PIERCE else 0.36)).normalized()
		var bonus := 1.35 if hit.critical or hit.broke_posture else 1.0
		spray = clampf(severity * open * bonus * 1.65, 0.0, 2.8)
		if hit.resisted:
			spray *= 0.35
		var threshold := 10.0 if kind == ItemData.DamageKind.SLASH else 36.0
		if hit.execution and SettingsManager.gore_level() == SettingsManager.GORE_FULL:
			# Segundo abanico ascendente al salir la hoja.
			var exit_dir := (up * 0.85 - dir * 0.5).normalized()
			_droplets(host, point, exit_dir, 34, 36.0, Vector2(2.5, 5.0), Vector2(1.0, 3.1), 1.2)
			_mist(host, point, exit_dir, 6, 2.2)
		if amount >= threshold and open >= 0.55 and not hit.resisted:
			ImpactFragments.burst(host, point, dir, up, spray * (1.0 if kind == ItemData.DamageKind.SLASH else 0.5))
	if spray >= SPRAY_MIN:
		spray = _blood_burst(host, point, dir, kind, spray, hit != null)
	if spray >= SPRAY_GROUND:
		_ground_splats(target, point, dir, spray)
		# Salpica las matas de alrededor, a la altura del golpe.
		BloodFoliage.add(point + dir * 0.3, 0.35 * spray)
	BloodStains.stain(target, point, dir, clampf(severity, 0.45, 1.8) * lerpf(0.6, 1.0, open),
		clampf(severity * open - 0.25, 0.0, 1.0))


## Gotas, goterones (pocos, gordos y lentos: la sangre se ve espesa) y neblina de un golpe de tipo
## [kind]. Devuelve [power] tal como lo usan las manchas: un golpe contundente salpica menos.
static func _blood_burst(host: Node, point: Vector3, dir: Vector3, kind: ItemData.DamageKind,
		power: float, combat := false) -> float:
	if combat:
		var spread := 48.0
		if kind == ItemData.DamageKind.PIERCE:
			spread = 14.0
		elif kind == ItemData.DamageKind.BLUNT:
			spread = 68.0
			power *= 0.7
		_droplets(host, point, dir, ceili(32 * power), spread, Vector2(2.2, 6.4), Vector2(1.0, 2.35), 0.92)
		_droplets(host, point, dir, ceili(12 * power), spread * 0.9, Vector2(0.8, 3.8), Vector2(2.6, 4.8))
		if kind == ItemData.DamageKind.SLASH:
			_droplets(host, point, -dir, ceili(11 * power), 62.0, Vector2(0.6, 2.8), Vector2(1.2, 2.9), 0.65)
		_mist(host, point, dir, ceili(7 * power), 2.55)
		return power
	match kind:
		ItemData.DamageKind.PIERCE:
			_droplets(host, point, dir, int(16 * power), 10.0, Vector2(2.0, 5.5), Vector2(0.35, 1.2))
			_droplets(host, point, dir, int(2.5 * power), 14.0, Vector2(1.0, 2.5), Vector2(1.6, 2.6), 1.4)
			_mist(host, point, dir, int(1.5 * power))
		ItemData.DamageKind.BLUNT:
			_droplets(host, point, dir, int(9 * power), 60.0, Vector2(1.0, 3.0), Vector2(0.35, 1.2))
			_droplets(host, point, dir, int(2 * power), 45.0, Vector2(0.6, 1.8), Vector2(1.6, 2.6), 1.4)
			_mist(host, point, dir, int(4 * power))
			power *= 0.7
		_:
			_droplets(host, point, dir, int(26 * power), 28.0, Vector2(1.5, 4.5), Vector2(0.35, 1.3))
			_droplets(host, point, dir, int(3.5 * power), 22.0, Vector2(0.8, 2.4), Vector2(1.6, 2.8), 1.4)
			_mist(host, point, dir, int(2.5 * power))
	return power


static func attack_cue(host: Node, point: Vector3) -> MeshInstance3D:
	var cue := MeshInstance3D.new()
	cue.name = "AttackCue"
	cue.mesh = QuadMesh.new()
	cue.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = CUE_SHADER
	cue.material_override = mat
	host.add_child(cue)
	cue.global_position = point
	cue.reset_physics_interpolation()
	return cue


## Distancia (m) delante de la cámara a la que prewarm lanza los efectos: sus gotas y chispas no
## llegan a un píxel, pero se dibujan.
const PREWARM_DISTANCE := 600.0


## Lanza una vez cada efecto lejos delante de [camera], para que sus shaders y pipelines se
## compilen antes de jugar: la primera sangre o las primeras chispas de la partida congelaban el
## juego ~0,1 s. Sus materiales quedan vivos (BurstParticles.keep) y no se vuelven a compilar. Deja
## además un decal oculto por cada textura de sangre: el atlas de decales se rehacía cada vez que
## una aparecía por primera vez o se iba la última que la usaba.
static func prewarm(camera: Camera3D) -> void:
	if camera == null or not camera.is_inside_tree():
		return
	var host := camera.get_tree().current_scene
	if host == null:
		return
	var point := camera.global_position - camera.global_basis.z * PREWARM_DISTANCE
	var up := camera.global_basis.y
	sparks(camera, point, up)
	var cue := attack_cue(host, point)
	cue.create_tween().tween_callback(cue.queue_free).set_delay(0.25)
	_contact_burst(host, Transform3D(camera.global_basis, point), 0.1, HIT_GOLD, true)
	_contact_burst(host, Transform3D(camera.global_basis, point), 0.1, HIT_GOLD, false, true)
	_spray(host, point, up, Color(0.45, 0.40, 0.34), 10, 0.06)
	FeatherPuff.spawn(camera, point, up, Color.WHITE, 4, 0.1)
	if SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		return
	_blood_burst(host, point, up, ItemData.DamageKind.SLASH, 0.6, true)
	if SettingsManager.gore_level() == SettingsManager.GORE_FULL:
		ImpactFragments.prepare()
	var holder := Node3D.new()
	holder.name = "BloodDecalTextures"
	host.add_child(holder)
	for textures: Array in BloodPool.POOL_TEXTURES + BloodPool.SPLAT_TEXTURES + BloodPool.SMEAR_TEXTURES:
		var decal := Decal.new()
		decal.texture_albedo = textures[0]
		decal.texture_normal = textures[1]
		decal.texture_orm = textures[2]
		decal.visible = false
		holder.add_child(decal)
	_prewarm_gore(host, point)


## Lo del devorar, dibujado una vez lejos como lo demás: la pila de vísceras, la cavidad del tronco
## (carne, sangre y hueso, que también usan los cráteres de los bocados), la carne de las hebras y la
## tapa de los muñones. Montar sus mallas y compilar sus materiales la primera vez en partida eran unos
## 60 ms de golpe al sacarle las tripas al primer devorado.
static func _prewarm_gore(host: Node, point: Vector3) -> void:
	var holder := Node3D.new()
	holder.name = "GoreWarmup"
	host.add_child(holder)
	holder.global_position = point
	var meshes: Array[Array] = [
		[GutPile.mesh(), null],
		[HumanCarcass.cavity_mesh({center = Vector3(0.0, 1.1, 0.0), radii = Vector3(0.1, 0.18, 0.13),
			front = 0.13, back = -0.13}), null],
		[BoxMesh.new(), FleshStrand._flesh()],
		[SphereMesh.new(), Dismemberment._stump()],
	]
	for pair in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = pair[0]
		if pair[1] != null:
			mi.material_override = pair[1]
		holder.add_child(mi)
	holder.get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if is_instance_valid(holder):
			holder.queue_free())


## Al cercenar un miembro: un chorro grande y abierto desde el muñón ([direction], hacia fuera).
static func sever_burst(target: Node, point: Vector3, direction: Vector3) -> void:
	var host := _host(target)
	if host == null or SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		return
	var dir := direction.normalized() if direction.length_squared() > 1e-6 else -_down()
	_droplets(host, point, dir, 70, 40.0, Vector2(1.5, 6.0), Vector2(0.4, 1.6), 1.3)
	_droplets(host, point, dir, 10, 35.0, Vector2(0.8, 3.0), Vector2(1.8, 3.0), 1.4)
	_mist(host, point, dir, 6)
	_ground_splats(target, point, dir, 2.0)
	BloodFoliage.add(point + dir * 0.4, 1.0)
	play(&"hit_blunt", point, {"pitch": randf_range(0.65, 0.75)})


## Un borbotón de una herida abierta (un muñón, a cada latido): [strength] 0..1, de goteo a chorro.
static func spurt(target: Node, point: Vector3, direction: Vector3, strength: float) -> void:
	var host := _host(target)
	if host == null or SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		return
	var s := clampf(strength, 0.0, 1.0)
	var dir := direction.normalized() if direction.length_squared() > 1e-6 else -_down()
	_droplets(host, point, dir, int(lerpf(5.0, 22.0, s)), lerpf(28.0, 12.0, s),
		Vector2(0.4, 1.0) * lerpf(1.0, 3.2, s), Vector2(0.4, 1.4), 1.1)
	_droplets(host, point, dir, int(lerpf(1.0, 4.0, s)), 15.0, Vector2(0.3, 1.0) * lerpf(1.0, 2.5, s),
		Vector2(1.6, 2.6), 1.2)


## Unas pocas gotas ([amount]) que caen sin fuerza desde [point]: el hocico de una fiera que acaba de
## comer, una hebra de carne que se rompe.
static func drip(target: Node, point: Vector3, amount: int) -> void:
	var host := _host(target)
	if host == null or SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		return
	_droplets(host, point, _down(), amount, 20.0, Vector2(0.05, 0.3), Vector2(0.7, 1.6), 1.1)


## Golpe contra algo: sonido según el tipo de golpe y, si no es carne, polvo.
static func impact(node: Node, point: Vector3, kind: ItemData.DamageKind, flesh: bool) -> void:
	if flesh:
		var id := &"hit_slash"
		match kind:
			ItemData.DamageKind.BLUNT:
				id = &"hit_blunt"
			ItemData.DamageKind.PIERCE:
				id = &"hit_pierce"
		play(id, point, {"pitch": randf_range(0.94, 1.06)})
	else:
		play(&"hit_world", point, {"pitch": randf_range(0.85, 1.15)})
		var host := _host(node)
		if host != null:
			_spray(host, point, -_down(), Color(0.45, 0.40, 0.34), 10, 0.06)


static func _host(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_tree().current_scene


static func _down() -> Vector3:
	var p := GameManager.player
	if p != null and is_instance_valid(p) and "gravity_direction" in p:
		return (p.gravity_direction as Vector3).normalized()
	# En una esfera no hay abajo fijo: sin el del jugador, ninguno.
	return Vector3.ZERO


static func _spray(host: Node, point: Vector3, direction: Vector3, color: Color, amount: int,
		size: float, speed := Vector2(1.5, 4.5), spread := 40.0) -> void:
	var particles := BurstParticles.create(amount, 0.8, 0.95)
	var process := ParticleProcessMaterial.new()
	var dir := direction.normalized() if direction.length_squared() > 1e-6 else -_down()
	process.direction = dir
	process.spread = spread
	process.initial_velocity_min = speed.x
	process.initial_velocity_max = speed.y
	process.gravity = _down() * 9.8
	process.scale_min = 0.6
	process.scale_max = 1.4
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.05
	process.damping_min = 0.5
	process.damping_max = 1.5
	particles.process_material = process
	BurstParticles.keep(&"impact_spray", process)
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 2.0
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.35 if color.r > color.g * 2.0 else 0.95
	mesh.material = mat
	BurstParticles.keep(&"impact_spray_mesh", mat)
	particles.draw_pass_1 = mesh
	particles.visibility_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
	host.add_child(particles)
	particles.global_position = point
	particles.add_to_group(&"floating_origin")
	particles.emitting = true
	particles.get_tree().create_timer(1.6).timeout.connect(particles.queue_free)


## Chispas de metal contra metal (una guardia que para un golpe): pocas, muy rápidas, encendidas y
## que se apagan enseguida. [power] (0–1) da la cantidad.
static func sparks(node: Node, point: Vector3, direction: Vector3, power: float = 1.0) -> void:
	var host := _host(node)
	if host == null:
		return
	var particles := BurstParticles.create(int(lerpf(6.0, 22.0, clampf(power, 0.0, 1.0))), 0.35, 1.0)
	var process := ParticleProcessMaterial.new()
	process.direction = direction.normalized() if direction.length_squared() > 1e-6 else -_down()
	process.spread = 60.0
	process.initial_velocity_min = 3.0
	process.initial_velocity_max = 8.0
	process.gravity = _down() * 9.8
	process.scale_min = 0.5
	process.scale_max = 1.0
	particles.process_material = process
	BurstParticles.keep(&"sparks", process)
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.026, 0.14)
	var mat := ShaderMaterial.new()
	mat.shader = GUARD_SPARK_SHADER
	mesh.material = mat
	BurstParticles.keep(&"sparks_mesh", mat)
	particles.draw_pass_1 = mesh
	particles.visibility_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
	host.add_child(particles)
	particles.global_position = point
	particles.add_to_group(&"floating_origin")
	particles.emitting = true
	particles.get_tree().create_timer(0.8).timeout.connect(particles.queue_free)


## Gotas de sangre: lágrimas alineadas con su velocidad (blood_droplet.gdshader) que salen de una
## franja corta atravesada al golpe (el tajo abre en abanico) hacia [dir] con [spread] grados, caen
## con la gravedad del planeta y se encogen al final, cuando ya han llegado al suelo.
static func _droplets(host: Node, point: Vector3, dir: Vector3, amount: int, spread: float,
		speed: Vector2, scale: Vector2, lifetime := 1.2) -> void:
	if amount <= 0:
		return
	var particles := BurstParticles.create(amount, lifetime, 0.9)
	particles.randomness = 0.45
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	var process := ParticleProcessMaterial.new()
	# En el marco del emisor (ver _frame): +Y es [dir] y +X la franja de la que salen.
	process.direction = Vector3.UP
	process.spread = spread
	process.initial_velocity_min = speed.x
	process.initial_velocity_max = speed.y
	process.gravity = _down() * 9.8
	process.damping_min = 0.2
	process.damping_max = 0.8
	process.scale_min = scale.x
	process.scale_max = scale.y
	process.scale_curve = _shrink_curve()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.06, 0.01, 0.03)
	particles.process_material = process
	BurstParticles.keep(&"blood_droplets", process)
	particles.draw_pass_1 = _droplet()
	particles.visibility_aabb = AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0)
	host.add_child(particles)
	particles.global_transform = Transform3D(_frame(dir), point)
	particles.add_to_group(&"floating_origin")
	particles.emitting = true
	particles.get_tree().create_timer(lifetime + 0.8).timeout.connect(particles.queue_free)


## Neblina: unas pocas manchas finas que salen despacio, crecen un poco y se van enseguida
## (blood_mist.gdshader).
static func _mist(host: Node, point: Vector3, dir: Vector3, amount: int, size := 1.0) -> void:
	if amount <= 0:
		return
	var particles := BurstParticles.create(amount, 0.7, 0.85)
	particles.randomness = 0.4
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 70.0
	process.initial_velocity_min = 0.4
	process.initial_velocity_max = 1.6
	process.damping_min = 2.5
	process.damping_max = 4.5
	process.gravity = _down() * 0.8
	process.scale_min = 0.1 * size
	process.scale_max = 0.24 * size
	process.scale_curve = _mist_grow_curve()
	process.color_ramp = _mist_fade_ramp()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.05
	particles.process_material = process
	BurstParticles.keep(&"blood_mist", process)
	particles.draw_pass_1 = _mist_quad()
	particles.visibility_aabb = AABB(Vector3.ONE * -2.0, Vector3.ONE * 4.0)
	host.add_child(particles)
	particles.global_transform = Transform3D(_frame(dir), point)
	particles.add_to_group(&"floating_origin")
	particles.emitting = true
	particles.get_tree().create_timer(1.5).timeout.connect(particles.queue_free)


## Manchas en el suelo donde caen las gotas: por delante del golpe, cuando llegarían (más lejos,
## más tarde), alargadas en el sentido en que iban.
static func _ground_splats(target: Node, point: Vector3, dir: Vector3, power: float) -> void:
	var body := target as Node3D
	if body == null or not body.is_inside_tree():
		return
	var down := _down()
	if down == Vector3.ZERO:
		return
	var flat := dir - down * dir.dot(down)
	flat = flat.normalized() if flat.length_squared() > 1e-4 else Vector3.ZERO
	var side := flat.cross(down)
	var mask := _ground_mask()
	var reach := sqrt(clampf(power, 0.5, 2.0))
	for i in 1 + int(power * 0.8):
		var dist := randf_range(0.35, 1.3) * reach
		var at := point + flat * dist + side * randf_range(-0.3, 0.3)
		var size := randf_range(0.3, 0.55) * clampf(power, 0.8, 1.5)
		var facing := (flat + side * randf_range(-0.25, 0.25)).normalized() if flat != Vector3.ZERO else Vector3.ZERO
		body.get_tree().create_timer(0.25 + dist * 0.2).timeout.connect(func() -> void:
			if is_instance_valid(body) and body.is_inside_tree():
				BloodPool.spawn(body, at, down * 9.8, size, 0.15, mask, true, false, facing))


## Lo que cuenta como suelo para la sangre: con lo que choca el jugador (terreno y construcciones).
static func _ground_mask() -> int:
	var p := GameManager.player
	if p != null and is_instance_valid(p) and "collision_mask" in p:
		return p.collision_mask & ~PhysicsLayers.CREATURE_BODY
	return 1


## Marco del emisor: +Y hacia [dir] y +X de través, a lo ancho.
static func _frame(dir: Vector3) -> Basis:
	var across := dir.cross(_down())
	if across.length_squared() < 1e-4:
		across = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD)
	across = across.normalized()
	return Basis(across, dir, across.cross(dir))


static func _droplet() -> QuadMesh:
	if _droplet_mesh == null:
		_droplet_mesh = QuadMesh.new()
		_droplet_mesh.size = Vector2(0.014, 0.056)
		var mat := ShaderMaterial.new()
		mat.shader = DROPLET_SHADER
		_droplet_mesh.material = mat
	return _droplet_mesh


static func _mist_quad() -> QuadMesh:
	if _mist_mesh == null:
		_mist_mesh = QuadMesh.new()
		_mist_mesh.size = Vector2.ONE
		var mat := ShaderMaterial.new()
		mat.shader = MIST_SHADER
		_mist_mesh.material = mat
	return _mist_mesh


static func _shrink_curve() -> CurveTexture:
	if _shrink == null:
		var curve := Curve.new()
		curve.add_point(Vector2(0.0, 1.0))
		curve.add_point(Vector2(0.9, 1.0))
		curve.add_point(Vector2(1.0, 0.0))
		_shrink = CurveTexture.new()
		_shrink.curve = curve
	return _shrink


static func _mist_grow_curve() -> CurveTexture:
	if _mist_grow == null:
		var curve := Curve.new()
		curve.add_point(Vector2(0.0, 0.4))
		curve.add_point(Vector2(1.0, 1.0))
		_mist_grow = CurveTexture.new()
		_mist_grow.curve = curve
	return _mist_grow


static func _mist_fade_ramp() -> GradientTexture1D:
	if _mist_fade == null:
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
		ramp.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0.0)])
		_mist_fade = GradientTexture1D.new()
		_mist_fade.gradient = ramp
	return _mist_fade


# ---------------------------------------------------------------------------------------------
# Sonido sintetizado


## Si [id] suena (con clips o sintetizado): para comprobar los nombres que traen los datos.
static func has_sound(id: StringName) -> bool:
	return _event(id) != null


static func _event(id: StringName) -> SoundEvent:
	if _events.has(id):
		return _events[id]
	var recorded := StringName("combat_" + String(id))
	if AudioManager.has_event(recorded):
		_events[id] = AudioManager.get_event(recorded)
		return _events[id]
	if SYNTH_STANDIN.has(id):
		_events[id] = _synth(SYNTH_STANDIN[id])
		return _events[id]
	_events[id] = _synth(id)
	return _events[id]


static func _synth(id: StringName) -> SoundEvent:
	var ev := SoundEvent.new()
	ev.event_id = StringName("combat_" + String(id))
	ev.bus = "SFX"
	ev.pitch_jitter = 0.06
	ev.max_voices = 6
	ev.cooldown = 0.03
	match id:
		&"swing_windup":
			ev.streams = [_whoosh(0.30, 350.0, 1900.0, 0.45)]
			ev.volume_db = -8.0
		&"bear_swipe":
			ev.streams = [_whoosh(0.45, 180.0, 900.0, 0.8)]
			ev.volume_db = -2.0
			ev.max_distance = 50.0
		&"throw":
			ev.streams = [_whoosh(0.35, 220.0, 1100.0, 0.6)]
			ev.volume_db = -5.0
		&"dodge":
			ev.streams = [_rustle(0.38)]
			ev.volume_db = -10.0
		&"hit_flesh":
			ev.streams = [_thump(0.24, 120.0, 55.0, 0.55, 900.0)]
			ev.volume_db = -1.0
		&"hit_blunt":
			ev.streams = [_thump(0.30, 85.0, 42.0, 0.35, 500.0)]
			ev.volume_db = 0.0
		&"hit_world":
			ev.streams = [_thump(0.14, 220.0, 150.0, 0.8, 2500.0)]
			ev.volume_db = -8.0
		&"bow_release":
			ev.streams = [_twang(0.4, 196.0)]
			ev.volume_db = -4.0
		&"player_hurt":
			ev.streams = [_grunt(0.22, 150.0)]
			ev.volume_db = -3.0
			ev.cooldown = 0.2
		&"player_death":
			ev.streams = [_grunt(0.7, 110.0)]
			ev.volume_db = 0.0
		&"bear_roar":
			ev.streams = [_roar(1.4, 82.0)]
			ev.volume_db = 2.0
			ev.max_distance = 90.0
			ev.cooldown = 1.0
		&"bear_growl":
			ev.streams = [_roar(0.7, 64.0)]
			ev.volume_db = -2.0
			ev.max_distance = 60.0
			ev.cooldown = 0.5
		&"heartbeat":
			ev.streams = [_heartbeat()]
			ev.volume_db = -2.0
			ev.pitch_jitter = 0.0
			ev.cooldown = 0.25
		&"lock":
			ev.streams = [_click(0.08, 1250.0)]
			ev.volume_db = -14.0
		_:
			return null
	return ev


static func _to_stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	var peak := 0.001
	for s in samples:
		peak = maxf(peak, absf(s))
	var gain := minf(0.9 / peak, 4.0)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] * gain, -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


## Filtro de variable de estado (paso banda) sobre ruido con la frecuencia barriendo: el silbido
## de algo que corta el aire.
static func _whoosh(duration: float, f_lo: float, f_hi: float, amp: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var low := 0.0
	var band := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for i in n:
		var t := float(i) / n
		var env := pow(sin(PI * t), 2.0) * (1.0 - 0.3 * t)
		var f := lerpf(f_lo, f_hi, sin(PI * t * 0.8))
		var k := 2.0 * sin(PI * f / RATE)
		var x := rng.randf_range(-1.0, 1.0)
		low += k * band
		var high := x - low - 0.5 * band
		band += k * high
		out[i] = band * env * amp
	return _to_stream(out)


static func _rustle(duration: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in n:
		var t := float(i) / n
		var env := minf(t / 0.12, 1.0) * pow(1.0 - t, 1.5)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.25
		out[i] = lp * env * (0.7 + 0.3 * sin(t * 60.0))
	return _to_stream(out)


## Golpe sordo: seno que cae de tono y ruido corto filtrado (el chasquido del contacto).
static func _thump(duration: float, f0: float, f1: float, noise_amt: float, noise_cut: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	var a := clampf(2.0 * PI * noise_cut / RATE, 0.0, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var s := float(i) / RATE
		var f := lerpf(f0, f1, minf(s / duration, 1.0))
		phase += TAU * f / RATE
		var body := sin(phase) * exp(-s * 22.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		var crack := lp * exp(-s * 45.0) * noise_amt * 2.0
		out[i] = body + crack
	return _to_stream(out)


## Cuerda de arco: armónicos que se apagan deprisa con un leve descenso de tono y el chasquido
## de la cuerda al llegar al tope.
static func _twang(duration: float, f0: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in n:
		var s := float(i) / RATE
		var f := f0 * (1.0 - 0.08 * minf(s / 0.1, 1.0))
		phase += TAU * f / RATE
		var tone := (sin(phase) + 0.5 * sin(phase * 2.0) + 0.25 * sin(phase * 3.0) + 0.12 * sin(phase * 5.0))
		var v := tone * exp(-s * 13.0) * 0.6 + rng.randf_range(-1.0, 1.0) * exp(-s * 90.0) * 0.8
		out[i] = v
	return _to_stream(out)


## Quejido corto: diente de sierra grave con dos formantes aproximados.
static func _grunt(duration: float, f0: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp1 := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / n
		var s := float(i) / RATE
		var f := f0 * (1.0 + 0.15 * sin(PI * t)) * (1.0 - 0.2 * t)
		phase = fmod(phase + f / RATE, 1.0)
		var saw := phase * 2.0 - 1.0
		lp1 += (saw - lp1) * 0.12
		lp2 += (lp1 - lp2) * 0.2
		var env := minf(s / 0.02, 1.0) * pow(1.0 - t, 1.4)
		out[i] = (lp2 * 1.4 + (lp1 - lp2) * 0.6) * env
	return _to_stream(out)


## Rugido: sierra grave con vibrato lento, un temblor rápido (la garganta) y aire filtrado.
static func _roar(duration: float, f0: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var lp := 0.0
	var lp2 := 0.0
	var nlp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	for i in n:
		var t := float(i) / n
		var s := float(i) / RATE
		var f := f0 * (1.0 + 0.25 * sin(PI * t) + 0.04 * sin(TAU * 5.0 * s))
		phase = fmod(phase + f / RATE, 1.0)
		var saw := phase * 2.0 - 1.0
		var growl := 0.55 + 0.45 * sin(TAU * 27.0 * s + sin(TAU * 3.0 * s))
		lp += (saw * growl - lp) * 0.10
		lp2 += (lp - lp2) * 0.25
		nlp += (rng.randf_range(-1.0, 1.0) - nlp) * 0.18
		var env := minf(t / 0.12, 1.0) * minf((1.0 - t) / 0.35, 1.0)
		out[i] = (lp2 * 1.6 + nlp * 0.45 * growl) * env
	return _to_stream(out)


## Latido: dos golpes graves ("pum-pum"), el segundo más flojo, con el roce sordo de la sangre.
static func _heartbeat() -> AudioStreamWAV:
	var n := int(0.55 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for i in n:
		var s := float(i) / RATE
		var v := 0.0
		for beat in [[0.0, 1.0, 58.0], [0.17, 0.6, 50.0]]:
			var t: float = s - beat[0]
			if t >= 0.0:
				var f: float = beat[2] * (1.0 - 0.25 * minf(t / 0.12, 1.0))
				v += sin(TAU * f * t) * exp(-t * 18.0) * minf(t / 0.008, 1.0) * beat[1]
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.03
		out[i] = v + lp * exp(-s * 6.0) * 0.4
	return _to_stream(out)


static func _click(duration: float, f: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var s := float(i) / RATE
		out[i] = sin(TAU * f * s) * exp(-s * 55.0)
	return _to_stream(out)

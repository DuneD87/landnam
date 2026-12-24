class_name PlayerTorch
extends RefCounted

## La antorcha del jugador: la que alza con la derecha, que abre un círculo de luz donde no entran los
## espectros; la que lleva en la izquierda, y el fuego que reflejan las vetas de gemas.

## Estados en los que el brazo izquierdo no sostiene en alto la antorcha: va con el cuerpo, como
## el de la derecha con la suya.
const LEFT_LOOSE := [AnimationController.Anim.JUMP_START, AnimationController.Anim.JUMP_IDLE,
	AnimationController.Anim.JUMP_LAND, AnimationController.Anim.FALLING, AnimationController.Anim.SWIM,
	AnimationController.Anim.SWIM_IDLE, AnimationController.Anim.DEATH]
const LEFT_RUNNING := [AnimationController.Anim.RUN, AnimationController.Anim.SPRINT,
	AnimationController.Anim.RUNNING_TORCH, AnimationController.Anim.SPRINT_TORCH]
## Radio (m) del círculo de luz de la antorcha alzada del todo: los espectros (Wraith) no entran.
const WARD_RADIUS := 6.0
## Lo que tarda en abrirse del todo al alzarla y en cerrarse al bajarla (s).
const WARD_RISE := 0.6
const WARD_FALL := 0.35
## La luz de la antorcha alzada: cuánto crece su alcance y su brillo (veces).
const WARD_LIGHT_RANGE := 1.6
const WARD_LIGHT_ENERGY := 1.8
## Cada cuánto (s) se busca de nuevo el fuego que lleva en las manos.
const LOOKUP_EVERY := 0.5

## Radio (m) del círculo de luz ahora: crece al alzar la antorcha (mantener el ataque con ella en la
## derecha) y se cierra al bajarla.
var ward := 0.0
var _light: OmniLight3D
var _light_range := 0.0
## El fuego de la antorcha (VolumetricFire, que hace parpadear la luz): lleva el brillo de más.
var _fire: Node
var _carried_fire_light: OmniLight3D
var _carried_fire_clock := 0.0
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Con la antorcha en la izquierda, ese brazo en alto (los clips de la antorcha reflejados,
## Locomotion), con el de correr corriendo y esprintando; agachado, el de quieto, como en la derecha.
## Lo de la mano derecha sigue con su estado, y al golpear con ella la antorcha sigue en alto; en
## una tarea con las manos (despellejar), apuntando o lanzando, el brazo va con la animación.
func hold_left() -> void:
	var held := _player.combat.offhand.holds_torch() and not _player.combat.channels.upper_busy() \
		and _player.current_animation not in LEFT_LOOSE
	var running: bool = _player.current_animation in LEFT_RUNNING and not _player.locomotion.crouching
	_player.animation_controller.overlay["bLeftTorch"] = 1.0 if held else 0.0
	_player.animation_controller.overlay["bLeftTorchRun"] = 1.0 if running else 0.0


## El círculo de luz de un jugador con la antorcha alzada que cubre [point] (más [margin] m), en el
## plano del suelo: {center, radius}, o vacío si no hay ninguno.
static func ward_at(point: Vector3, margin: float) -> Dictionary:
	for node in Engine.get_main_loop().get_nodes_in_group(&"player"):
		var player := node as PlayerController
		# Trepando, nadando o paralizado no la sostiene (y su paso no la cierra: lo hace aquí).
		if player == null or player.torch.ward <= 0.05 or player.is_transfixed() \
				or player.movement.is_swimming or player.climb.is_active():
			continue
		var up := -player.gravity_direction.normalized()
		var flat := (point - player.global_position).slide(up)
		if flat.length() < player.torch.ward + margin and absf((point - player.global_position).dot(up)) < 6.0:
			return {"center": player.global_position, "radius": player.torch.ward}
	return {}


## Si mantiene alzada la antorcha de la derecha (el ataque con ella; ver docs/monsters.md, Espectros).
func is_raise_held() -> bool:
	return _player.right_hand_equipped and _player.equiped_weapon != null \
		and _player.equiped_weapon.tool_type == ItemData.ToolType.TORCH \
		and _player.is_holding_atack and not _player.is_transfixed() \
		and not _player.movement.is_swimming and not _player.climb.is_active()


func update_ward(delta: float) -> void:
	var raised := _player.current_animation == AnimationController.Anim.TORCH_FOCUS \
		or _player.current_animation == AnimationController.Anim.WALK_TORCH_FOCUS
	if raised and not is_raise_held():
		raised = false
	var wanted := WARD_RADIUS if raised else 0.0
	var rate := WARD_RADIUS / (WARD_RISE if raised else WARD_FALL)
	ward = move_toward(ward, wanted, rate * delta)
	_update_light()


## La luz de la antorcha de la mano crece con el círculo: más alcance y más brillo.
func _update_light() -> void:
	var node := _player.combat.weapon_node() if _player.right_hand_equipped else null
	var light: OmniLight3D = null
	if node != null and is_instance_valid(node):
		if _light != null and is_instance_valid(_light) and node.is_ancestor_of(_light):
			light = _light
		else:
			var found := node.find_children("*", "OmniLight3D", true, false)
			light = found[0] as OmniLight3D if not found.is_empty() else null
	if light != _light:
		_restore_light()
		_light = light
		if light != null:
			_light_range = light.omni_range
			for sibling in light.get_parent().get_children():
				if &"boost" in sibling:
					_fire = sibling
	if _light == null:
		return
	var k := ward / WARD_RADIUS
	_light.omni_range = _light_range * lerpf(1.0, WARD_LIGHT_RANGE, k)
	if _fire != null and is_instance_valid(_fire):
		_fire.set(&"boost", lerpf(1.0, WARD_LIGHT_ENERGY, k))


## Publica el fuego que lleva en la mano (cualquiera de las dos) en el global de shader torch_light:
## xyz su posición, w su brillo (0 sin fuego). Las vetas de gemas (planet_gem.gdshader) lo reflejan
## desde mucho más lejos de lo que alcanza la luz de verdad.
func publish_light(delta: float) -> void:
	_carried_fire_clock -= delta
	if _carried_fire_clock <= 0.0 or not is_instance_valid(_carried_fire_light):
		_carried_fire_clock = LOOKUP_EVERY
		_carried_fire_light = null
		if _player.player_model != null:
			for found in _player.player_model.find_children("*", "OmniLight3D", true, false):
				var light := found as OmniLight3D
				# Un fuego: la luz con su VolumetricFire al lado (lo que la hace parpadear).
				if light.get_parent() != null and light.get_parent().get_children().any(
						func(sibling: Node) -> bool: return &"boost" in sibling):
					_carried_fire_light = light
					break
	var value := Vector4.ZERO
	var light := _carried_fire_light
	if light != null and is_instance_valid(light) and light.is_visible_in_tree() and _player.visible:
		var at := light.global_position
		value = Vector4(at.x, at.y, at.z, light.light_energy)
	RenderingServer.global_shader_parameter_set(&"torch_light", value)


func _restore_light() -> void:
	if _light != null and is_instance_valid(_light):
		_light.omni_range = _light_range
	if _fire != null and is_instance_valid(_fire):
		_fire.set(&"boost", 1.0)
	_light = null
	_fire = null

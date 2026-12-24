class_name ThroneView
extends CanvasLayer

## Sentado en el trono (Throne): E junto a uno sienta al jugador (village/throne_sit, luego
## village/throne_idle en bucle, con su AnimationPlayer y el árbol de animación parado, como al
## dormir) y abre la vista de la base: una cámara desde arriba, inclinada (R y F, o arrastrando con el
## botón central, que además la gira), con los colonos que viven cerca (Throne.MANAGE_RADIUS) señalados
## con su nombre y las zonas de trabajo pintadas en el suelo con su cartel. Abajo, sus tarjetas
## (CompanionCards: retrato, nombre, oficio, cómo va, vida, comida y agua); arriba a la izquierda, lo que
## tiene la base (BaseSupplies). A la derecha, el panel (ThronePanel), colono a colono: pinchando a uno
## (en su tarjeta, en su nombre en el mapa o en la lista del panel) sale su ficha con su jornada
## (SettlerDuties) y «Añadir tarea»: el oficio y luego dónde, en una zona que ya hay, alrededor de su casa
## o en una nueva que se marca arrastrando de esquina a esquina (WorkArea, con los lados a lo largo de la
## vista; un clic, un cuadrado del lado que da la rueda). Ctrl+clic elige a varios: lo que se añade es
## para todos. Arrastrar una tarjeta hasta una zona del mapa también se la añade. La pestaña de zonas las
## lista; la elegida (también pinchando dentro de ella en el mapa) se renombra, cambia su cupo o se quita
## (Supr). Es el único sitio donde se mandan oficios. La vista se mueve con WASD y se acerca con la rueda.
## Escape da un paso atrás (deja la zona a medio marcar, la elegida, los elegidos) y al final lo levanta,
## como E (sentarse al revés); un golpe también. Ver docs/villagers.md.
##
## A distancia (REMOTE_ACTION, try_remote): a menos de Throne.MANAGE_RADIUS m de un trono se abre la misma
## vista sin sentarse, empezando sobre el jugador; el cuerpo se queda donde está, como con cualquier
## menú abierto. Se cierra con E, Escape o la misma tecla; un golpe también.

enum Phase {NONE, SITTING, SEATED, STANDING, REMOTE}

## La tecla que abre la vista a distancia.
const REMOTE_ACTION := &"throne_view"
## Dónde se da una tarea sin zona del trono (give_job): sin zona (el cocinero) o alrededor de su casa.
const WHERE_NONE := -2
const WHERE_HOME := -1

const SIT_ANIM := &"village/throne_sit"
const IDLE_ANIM := &"village/throne_idle"
const HIPS := &"mixamorig_Hips"
## La vista: inclinada VIEW_PITCH rad sobre el horizonte (R y F, o el botón central, entre PITCH, a
## TILT_SPEED rad/s o DRAG rad por píxel), con VIEW_SIZE m de alto en el centro (la rueda, entre ZOOM);
## WASD la mueve PAN_SPEED veces su alto por segundo, hasta PAN_LIMIT m del trono. En perspectiva de
## teleobjetivo (VIEW_FOV°), casi como una isométrica: la ortográfica dejaba el cielo y la atmósfera en
## negro. Por eso la distancia va con lo que se ve; los cuerpos de los árboles y las rocas solo están
## cerca de la cámara (VoxelInstancer.collision_distance, ~200 m), así que alejada del todo el trabajo
## espera (SettlerWork._zone_loaded). Nunca baja de CLEARANCE m sobre el suelo que tiene debajo.
const VIEW_PITCH := 0.95
const PITCH := Vector2(0.45, 1.5)
const TILT_SPEED := 1.2
const DRAG := 0.006
const VIEW_FOV := 35.0
const VIEW_SIZE := 80.0
const ZOOM := Vector2(25.0, 170.0)
const CLEARANCE := 12.0
const PAN_SPEED := 0.6
const PAN_LIMIT := 90.0
## La marca bajo cada colono (se ve a través de los árboles): un aro fino de radio (fracción del alto de la
## vista, al menos 0,8 m); el nombre va encima, desplazado hacia arriba en pantalla LABEL_LIFT px.
const MARKER_RADIUS := 0.014
const LABEL_LIFT := 26.0
## El tamaño de los nombres en pantalla (Label3D.fixed_size, en perspectiva) y, con la vista más alejada
## que NAME_ONLY m de alto, solo el nombre (sin el oficio), que si no se amontonan.
const LABEL_PIXEL := 0.0004
const NAME_ONLY := 110.0
## El lado del cuadrado que se marca con un clic (m: entre WorkArea.MIN_SIDE y MAX_SIDE) y lo que lo
## cambia la rueda cada paso; arrastrando menos de DRAG_MIN m es un clic.
const ZONE_SIDE := 24.0
const ZONE_STEP := 4.0
const DRAG_MIN := 1.5
## Los círculos en el suelo: segmentos, ancho (fracción del alto de la vista) y colores por trabajo.
const RING_SEGMENTS := 72
const RING_WIDTH := 0.006
## La opacidad de las zonas en el suelo (el color es el del oficio, SettlerOrders).
const ZONE_ALPHA := 0.85
## El lado de los iconos de los oficios (px en la escala base) y el margen de la barra de tarjetas.
const ORDER_ICON := 30.0
const CARDS_MARGIN := 22.0
## El panel de la base (ancho, en la escala base), el alto de sus barras y sus colores (bien, regular,
## mal); las barras de comida y agua se llenan a FULL_DAYS días.
const SUPPLIES_W := 380.0
const METER_H := 7.0
const LEVEL_COLORS: Array[Color] = [Color(0.56, 0.8, 0.45), Color("d98a5b"), Color(0.86, 0.3, 0.26)]
const FULL_DAYS := 7.0
const SELECTED_COLOR := Color(1.0, 0.88, 0.35)
const LABEL_COLOR := Color(0.95, 0.93, 0.88)
## Se elige un colono pinchando a menos de esto (px) de su nombre.
const PICK_PIXELS := 48.0
const REFRESH := 0.5

var _player: PlayerController
var _throne: Throne
var _phase := Phase.NONE
var _clip_time := 0.0
var _clip_length := 1.0
## El cuerpo del jugador de pie (al empezar) y sentado, en el marco del trono; y cómo estaba.
var _stand_pose := Transform3D.IDENTITY
var _seat_pose := Transform3D.IDENTITY
var _model_transform := Transform3D.IDENTITY
var _tree_was_active := false
var _previous_mouse_mode := Input.MOUSE_MODE_CAPTURED
var _camera: Camera3D
var _pan := Vector3.ZERO
var _size := VIEW_SIZE
var _pitch := VIEW_PITCH
var _yaw := 0.0
var _dragging := false
var _markers: MeshInstance3D
## Marcando una zona para [_placing] (Job.NONE: no), con su radio y dónde está el ratón (mundo).
var _placing := SettlerWork.Job.NONE
## El turno del guardia que se está marcando (0 de día, 1 de noche).
var _placing_shift := 0
var _zone_side := ZONE_SIDE
## Donde se pulsó para arrastrar la zona (mundo), o INF.
var _drag_from := Vector3.INF
var _cursor := Vector3.INF
var _cursor_ring: MeshInstance3D
var _zones: MeshInstance3D
var _ring_material: StandardMaterial3D
var _labels := {}
## Las zonas (SettlerZones): la elegida (id, o -1) y el cartel de cada una (id -> Label3D).
var _zone_sel := -1
## La zona de la fila del panel bajo el ratón (se resalta en el mapa), o -1.
var hover_zone := -1
var _zone_labels := {}
## La zona que se marca es para los que no tienen tareas (desde la pestaña de zonas), no para los elegidos.
var _placing_free := false
## Arrastrando una tarjeta hasta una zona: la que se pulsó (-1, ninguna), dónde, y si ya se arrastra.
var _card_press := -1
var _card_press_at := Vector2.ZERO
var _card_drag := false
## La tarjeta se pulsó con Ctrl o Mayúsculas: elige a varios.
var _card_multi := false
var _selected := {}
var _settlers: Array[Companion] = []
var _refresh_left := 0.0
## El fotograma en que se sentó: la E que lo sienta no lo levanta.
var _sat_frame := -1

var _root: Control
## El panel de la derecha: la lista de colonos, la ficha del elegido y las zonas.
var _panel: ThronePanel
## Las tarjetas de los colonos (en el orden de _settlers) y sus retratos.
var _cards: CompanionCards
var _portraits: CompanionPortraits
## Lo de la base: el panel, su título y una fila por cosa (camas, comida, agua): {value, detail, meter}.
var _supplies: PanelContainer
var _supplies_margin: MarginContainer
var _supplies_title: Label
## La hora de la base y la jornada, y cuántos trabajan, descansan o no tienen tarea.
var _clock: Label
var _shift_now: Label
var _supply_rows := {}
## Los iconos de los botones, para darles tamaño con la escala ([textura, lado base]).
var _glyphs: Array = []
var _ui_scale := 1.0


func _ready() -> void:
	layer = 5
	visible = false
	_build_ui()
	_portraits = CompanionPortraits.new()
	_portraits.name = "CompanionPortraits"
	_portraits.portrait_ready.connect(_on_portrait)
	add_child(_portraits)


func setup(player: PlayerController) -> void:
	_player = player
	_player.health_component.damaged.connect(func(_amount: float, _source: Node) -> void: stand_up())
	_player.health_component.died.connect(_force_close)
	GameManager.state_changed.connect(func(_state: GameManager.State) -> void: _force_close())


## Sentado o sentándose/levantándose: el jugador no se mueve (PlayerController._physics_step). A
## distancia no: el cuerpo sigue como con un menú abierto.
func is_busy() -> bool:
	return _phase != Phase.NONE and _phase != Phase.REMOTE


func is_open() -> bool:
	return _phase != Phase.NONE


## E junto a un trono: se sienta. Falso si no hay ninguno al alcance.
func try_open() -> bool:
	return try_sit(Throne.nearest(get_tree(), _player.global_position))


## REMOTE_ACTION: abre la vista del trono más cercano a menos de Throne.MANAGE_RADIUS m sin sentarse (o
## dice que no hay ninguno). Falso si no se abre.
func try_remote() -> bool:
	if is_open() or _player.health_component.is_dead:
		return false
	var throne := Throne.nearest(get_tree(), _player.global_position, Throne.MANAGE_RADIUS)
	if throne == null:
		_notify(tr("THRONE_TOO_FAR") % roundi(Throne.MANAGE_RADIUS))
		return false
	_throne = throne
	_phase = Phase.REMOTE
	_sat_frame = Engine.get_process_frames()
	_previous_mouse_mode = Input.get_mouse_mode()
	_open_view()
	return true


## E apuntando a [throne]: se sienta en él. Falso si ahora no puede.
func try_sit(throne: Throne) -> bool:
	if throne == null or is_busy() or not _player.is_on_floor() or _player.health_component.is_dead:
		return false
	_sit(throne)
	return true


func _sit(throne: Throne) -> void:
	_throne = throne
	var animator := _animator()
	var model := _player.player_model
	if animator == null or model == null:
		return
	if not animator.has_animation_library(&"village"):
		animator.add_animation_library(&"village", load(Villager.ANIMS))
	_model_transform = model.transform
	var tree := _anim_tree()
	_tree_was_active = tree != null and tree.active
	if tree != null:
		tree.active = false
	_player.velocity = Vector3.ZERO
	_player.movement.velocity = Vector3.ZERO
	var scale := model.global_basis.get_scale()
	var to_throne := throne.global_transform.affine_inverse()
	_stand_pose = to_throne * model.global_transform
	# Sentado: las caderas, en el asiento. Se mide con la pose sentada puesta.
	animator.play(IDLE_ANIM)
	animator.advance(0.0)
	_seat_pose = Transform3D(Basis.from_scale(scale), Throne.SEAT - Basis.from_scale(scale) * _hips_in_model())
	animator.play(SIT_ANIM, 0.0)
	animator.advance(0.0)
	_clip_length = animator.current_animation_length
	_clip_time = 0.0
	_phase = Phase.SITTING
	_sat_frame = Engine.get_process_frames()
	_previous_mouse_mode = Input.get_mouse_mode()


## La tecla de REMOTE_ACTION, para la ayuda («U»).
static func _key_name() -> String:
	for event in InputMap.action_get_events(REMOTE_ACTION):
		var key := event as InputEventKey
		if key != null:
			var code := key.keycode
			if key.physical_keycode != KEY_NONE:
				code = DisplayServer.keyboard_get_keycode_from_physical(key.physical_keycode)
			return OS.get_keycode_string(code)
	return "?"


## Se levanta: sentarse al revés, y de pie delante del trono.
func stand_up() -> void:
	if _phase == Phase.REMOTE:
		_close_remote()
		return
	if _phase != Phase.SEATED and _phase != Phase.SITTING:
		return
	_close_view()
	var animator := _animator()
	animator.play_backwards(SIT_ANIM, 0.2)
	_clip_length = animator.get_animation(SIT_ANIM).length
	_clip_time = 0.0
	_phase = Phase.STANDING
	# De pie acaba delante del trono, mirando hacia fuera.
	_stand_pose = Transform3D(Basis.from_scale(_seat_pose.basis.get_scale()), Throne.STAND)


## De golpe (al morir, al cargar o al volver al menú).
func _force_close() -> void:
	if _phase == Phase.NONE:
		return
	if _phase == Phase.REMOTE:
		_close_remote()
		return
	_close_view()
	_finish_standing()


## Cierra la vista a distancia: el jugador sigue donde estaba.
func _close_remote() -> void:
	_close_view()
	_phase = Phase.NONE
	_throne = null


func _finish_standing() -> void:
	_phase = Phase.NONE
	var animator := _animator()
	if animator != null:
		animator.stop()
	if is_instance_valid(_player.player_model):
		_player.player_model.transform = _model_transform
	if _anim_tree() != null:
		_anim_tree().active = _tree_was_active
	if is_instance_valid(_throne):
		var frame := _throne.global_transform
		_player.global_position = frame * Throne.STAND
		_player.velocity = Vector3.ZERO
		_player.movement.velocity = Vector3.ZERO
	_throne = null


func _process(delta: float) -> void:
	if _phase == Phase.NONE:
		return
	if not is_instance_valid(_throne) or _throne.is_queued_for_deletion():
		_force_close()
		return
	if _phase == Phase.REMOTE:
		_update_view(delta)
		return
	var model := _player.player_model
	var frame := _throne.global_transform
	match _phase:
		Phase.SITTING:
			_clip_time += delta
			var s := smoothstep(0.0, 1.0, clampf(_clip_time / _clip_length, 0.0, 1.0))
			model.global_transform = frame * _stand_pose.interpolate_with(_seat_pose, s)
			if _clip_time >= _clip_length:
				_animator().play(IDLE_ANIM, 0.3)
				_phase = Phase.SEATED
				_open_view()
		Phase.SEATED:
			model.global_transform = frame * _seat_pose
			_update_view(delta)
		Phase.STANDING:
			_clip_time += delta
			var s := smoothstep(0.0, 1.0, clampf(_clip_time / _clip_length, 0.0, 1.0))
			model.global_transform = frame * _seat_pose.interpolate_with(_stand_pose, s)
			if _clip_time >= _clip_length:
				_finish_standing()


## Dónde quedan las caderas en el marco del cuerpo (sin su escala), con la pose que tiene ahora.
func _hips_in_model() -> Vector3:
	var model := _player.player_model
	var skeleton := model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if skeleton == null:
		return Vector3(0.0, 0.55, 0.0)
	var bone := skeleton.find_bone(HIPS)
	if bone < 0:
		return Vector3(0.0, 0.55, 0.0)
	var world := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
	var local := model.global_transform.affine_inverse() * world
	return local * model.global_basis.get_scale()


## El árbol de animación del jugador (el de AnimationController: PlayerController.animator_tree no
## siempre está puesto).
func _anim_tree() -> AnimationTree:
	if _player.animation_controller != null and _player.animation_controller.animation_tree != null:
		return _player.animation_controller.animation_tree
	return _player.animator_tree


func _animator() -> AnimationPlayer:
	return _player.animation_controller.animator if _player != null and _player.animation_controller != null else null


# --- La vista -------------------------------------------------------------------------------------

func _open_view() -> void:
	_camera = Camera3D.new()
	_camera.name = "ThroneCamera"
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.fov = VIEW_FOV
	_camera.near = 0.5
	_camera.far = 4000.0
	# Se coloca en _process (cada fotograma), no en la física: sin interpolar.
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_throne.add_child(_camera)
	_pan = Vector3.ZERO
	if _phase == Phase.REMOTE:
		# A distancia empieza sobre el jugador (en el plano del trono, sin pasar de PAN_LIMIT).
		var local := _throne.global_transform.affine_inverse() * _player.global_position
		var flat := Vector2(local.x, local.z).limit_length(PAN_LIMIT)
		_pan = Vector3(flat.x, 0.0, flat.y)
	_panel.set_keys(tr("THRONE_KEYS_REMOTE") % _key_name() if _phase == Phase.REMOTE else tr("THRONE_KEYS"))
	_panel.reset()
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.no_depth_test = true
	_ring_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring_material.vertex_color_use_as_albedo = true
	_ring_material.render_priority = 10
	_zones = _ring_node()
	_cursor_ring = _ring_node()
	_markers = _ring_node()
	_pitch = VIEW_PITCH
	_yaw = 0.0
	_dragging = false
	_update_camera()
	_camera.make_current()
	_selected.clear()
	_placing = SettlerWork.Job.NONE
	_refresh_left = 0.0
	visible = true
	_layout()
	_cards.first = 0
	_show_hotbar(false)
	_player.capture_mouse(false)
	_refresh()


func _close_view() -> void:
	if not visible:
		return
	visible = false
	_placing = SettlerWork.Job.NONE
	_drag_from = Vector3.INF
	_card_press = -1
	_card_drag = false
	_placing_free = false
	hover_zone = -1
	_panel.reset()
	for label in _labels.values():
		if is_instance_valid(label):
			(label as Node).queue_free()
	_labels.clear()
	for label in _zone_labels.values():
		if is_instance_valid(label):
			(label as Node).queue_free()
	_zone_labels.clear()
	_zone_sel = -1
	for node in [_camera, _zones, _cursor_ring, _markers]:
		if is_instance_valid(node):
			(node as Node).queue_free()
	_camera = null
	_show_hotbar(true)
	if is_instance_valid(_player.camera):
		_player.camera.make_current()
	_player.capture_mouse(_previous_mouse_mode == Input.MOUSE_MODE_CAPTURED)


## Los huecos de la hotbar (su capa va por encima de esta), que no se ven mientras la vista está abierta:
## las tarjetas van en su sitio. Las orbes y su consola las quita CombatHUD (is_viewing); los avisos sí
## salen.
func _show_hotbar(shown: bool) -> void:
	if _player != null and _player.hotbar != null:
		_player.hotbar.get_panel().visible = shown


## La vista de la base está abierta (sentado del todo).
func is_viewing() -> bool:
	return visible


func _ring_node() -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = ImmediateMesh.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_throne.add_child(node)
	return node


## Escribiendo el nombre de una zona.
func _typing() -> bool:
	return _panel != null and _panel.typing()

func _update_view(delta: float) -> void:
	var move := Vector2(Input.get_axis(&"move_left", &"move_right"), Input.get_axis(&"move_back", &"move_forward"))
	if _typing():
		move = Vector2.ZERO
	if move != Vector2.ZERO:
		# Adelante es hacia donde mira la cámara, sobre el suelo.
		var up := _up()
		var right := _camera.global_basis.x.slide(up).normalized()
		var ahead := (-_camera.global_basis.z).slide(up).normalized()
		var step := (right * move.x + ahead * move.y) * _size * PAN_SPEED * delta
		_pan += _throne.global_basis.inverse() * step
		var flat := Vector3(_pan.x, 0.0, _pan.z)
		if flat.length() > PAN_LIMIT:
			flat = flat.normalized() * PAN_LIMIT
		_pan = Vector3(flat.x, 0.0, flat.z)
	var tilt := 0.0 if _typing() else float(Input.is_physical_key_pressed(KEY_R)) - float(Input.is_physical_key_pressed(KEY_F))
	if tilt != 0.0:
		_pitch = clampf(_pitch + tilt * TILT_SPEED * delta, PITCH.x, PITCH.y)
	_update_camera()
	_place_cards()
	_draw_markers()
	_cursor = _mouse_ground()
	if _card_press >= 0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_release_card(get_viewport().get_mouse_position())
	# Soltado donde la suelta no llega a esta vista (el panel, las tarjetas): con el ratón sobre el suelo
	# se marca; sobre el panel, no.
	if _drag_from.is_finite() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		var area := _placing_area()
		_drag_from = Vector3.INF
		if area != null:
			_assign(_placing, area)
	_draw_cursor()
	if _placing != SettlerWork.Job.NONE:
		_update_hint()
	_update_labels()
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH
		_refresh()


## El arriba del planeta en el trono (mundo).
func _up() -> Vector3:
	var terrain := _terrain()
	return (_throne.global_position - terrain.global_position).normalized() if terrain != null \
		else _throne.global_basis.y.normalized()


func _terrain() -> Node3D:
	return _settlers[0]._terrain if not _settlers.is_empty() else (_player.get("planet").get("planet").voxel_terrain
		if _player.get("planet") != null else null)


func _update_camera() -> void:
	var up := _up()
	var center := _throne.global_transform * _pan
	var forward := _throne.global_basis.z.normalized()
	forward = (forward - up * forward.dot(up)).normalized().rotated(up, _yaw)
	# Desde delante del trono (girada _yaw) y por encima, mirando hacia él, a la distancia a la que el
	# centro de la vista tiene _size m de alto.
	var eye := center + (forward * cos(_pitch) + up * sin(_pitch)) * _view_distance()
	# Sin meterse en una ladera: sobre el suelo que tenga debajo, al menos CLEARANCE m.
	var space := _throne.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye + up * 400.0, eye - up * 400.0,
		PhysicsLayers.WORLD))
	if not hit.is_empty():
		var above := (eye - (hit.position as Vector3)).dot(up)
		if above < CLEARANCE:
			eye += up * (CLEARANCE - above)
	_camera.look_at_from_position(eye, center, up)


## La distancia de la cámara al centro (m) a la que este se ve con _size m de alto.
func _view_distance() -> float:
	return _size * 0.5 / tan(deg_to_rad(VIEW_FOV) * 0.5)


## Dónde toca el suelo el rayo del ratón (mundo), o INF.
func _mouse_ground() -> Vector3:
	var mouse := get_viewport().get_mouse_position()
	if _panel.get_global_rect().has_point(mouse) or _cards.covers(mouse) \
			or (_supplies.visible and _supplies.get_global_rect().has_point(mouse)):
		return Vector3.INF
	var from := _camera.project_ray_origin(mouse)
	var to := from + _camera.project_ray_normal(mouse) * (_view_distance() * 3.0 + 200.0)
	var hit := _throne.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD))
	return hit.position if not hit.is_empty() else Vector3.INF


## La zona que se marca, bajo el ratón.
func _draw_cursor() -> void:
	var mesh := _cursor_ring.mesh as ImmediateMesh
	mesh.clear_surfaces()
	var area := _placing_area()
	if area == null:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ring_material)
	var color := SettlerOrders.color_of(_placing, _placing_shift)
	color.a = ZONE_ALPHA
	_outline(mesh, area, color)
	mesh.surface_end()


## La zona que se está marcando (WorkArea), o null: arrastrando, el rectángulo de _drag_from al ratón
## con los lados a lo largo de la vista; si no, el cuadrado de _zone_side m centrado en el ratón. Sin
## pasar de WorkArea.MAX_SIDE de lado (el campo del labrador, de CropField.SPAN) ni bajar de MIN_SIDE.
func _placing_area() -> WorkArea:
	if _placing == SettlerWork.Job.NONE or not _cursor.is_finite() or _terrain() == null:
		return null
	var origin := _terrain().global_position
	var limit := _max_side(_placing)
	var dragged := _drag_from.is_finite() and _drag_from.distance_to(_cursor) >= DRAG_MIN
	var anchor := _drag_from if dragged else _cursor
	var up := (anchor - origin).normalized()
	var x := _camera.global_basis.x.slide(up).normalized() if _camera != null else Vector3.ZERO
	if not dragged:
		var side := clampf(_zone_side, WorkArea.MIN_SIDE, limit)
		return WorkArea.make(_cursor, origin, x, Vector2(side, side) * 0.5)
	var probe := WorkArea.make(anchor, origin, x, Vector2.ONE)
	var d := _cursor - anchor
	var u := clampf(d.dot(probe.x), -limit, limit)
	var v := clampf(d.dot(probe.z), -limit, limit)
	var size := Vector2(maxf(absf(u), WorkArea.MIN_SIDE), maxf(absf(v), WorkArea.MIN_SIDE))
	var center := anchor + probe.x * signf(u if u != 0.0 else 1.0) * size.x * 0.5 \
		+ probe.z * signf(v if v != 0.0 else 1.0) * size.y * 0.5
	return WorkArea.make(center, origin, x, size * 0.5)


## El lado más largo de una zona de [job] (m).
static func _max_side(job: SettlerWork.Job) -> float:
	return float(CropField.SPAN) if job == SettlerWork.Job.FARM else WorkArea.MAX_SIDE


## Un aro bajo cada colono, en el plano de sus pies (sin buscar el suelo: va cada fotograma), que se ve
## a través de los árboles; el de los elegidos, en amarillo.
func _draw_markers() -> void:
	var mesh := _markers.mesh as ImmediateMesh
	mesh.clear_surfaces()
	if _settlers.is_empty():
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ring_material)
	var radius := maxf(_size * MARKER_RADIUS, 0.8)
	var hovered := _hovered()
	for c in _settlers:
		if is_instance_valid(c):
			var r := radius * (1.6 if c == hovered else 1.0)
			_ring(mesh, c.global_position, r, SELECTED_COLOR if _selected.has(c) else LABEL_COLOR, false, 24,
				r * (0.25 if c == hovered else 0.18))
	# Una línea de cada elegido (y del de la tarjeta bajo el ratón) a cada zona de su jornada; la de lo que
	# hace ahora, más viva.
	var width := maxf(_size * RING_WIDTH * 0.8, 0.12)
	for c in _settlers:
		if not is_instance_valid(c) or not (_selected.has(c) or c == hovered):
			continue
		var duties := c.work.duties
		for i in duties.list.size():
			var duty := duties.list[i]
			if not (duty.at as Vector3).is_finite():
				continue
			var color := SettlerOrders.color_of(int(duty.job) as SettlerWork.Job, int(duty.shift))
			color.a = 0.95 if i == duties.current else 0.4
			_segment(mesh, c.global_position, c._terrain.global_transform * (duty.at as Vector3), color,
				width * (1.5 if i == duties.current else 1.0))
	# Arrastrando una tarjeta: de él hasta el ratón.
	if _card_drag and _card_press >= 0 and _card_press < _settlers.size() and _cursor.is_finite():
		_segment(mesh, _settlers[_card_press].global_position, _cursor, SELECTED_COLOR, width * 1.5)
	mesh.surface_end()


## Una cinta recta de [from] a [to] (mundo), algo por encima del suelo, de [width] m, en [mesh].
func _segment(mesh: ImmediateMesh, from: Vector3, to: Vector3, color: Color, width: float) -> void:
	var up := (from - _terrain().global_position).normalized() if _terrain() != null else _up()
	var along := (to - from)
	if along.length() < 0.5:
		return
	var side := along.cross(up).normalized() * width * 0.5
	var to_local := _throne.global_transform.affine_inverse()
	var a := to_local * (from + up * 0.6)
	var b := to_local * (to + up * 0.6)
	var sl := _throne.global_basis.inverse() * side
	for v in [a - sl, a + sl, b + sl, a - sl, b + sl, b - sl]:
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(v)


## Las zonas de los colonos: la marcada o, sin ella, su radio alrededor de la base (más tenue).
func _draw_zones() -> void:
	var mesh := _zones.mesh as ImmediateMesh
	mesh.clear_surfaces()
	var drawn := {}
	var started := false
	var zones := _zones_obj()
	if zones != null:
		for zone in zones.list:
			var center := _zone_world(zone)
			if center.distance_to(_throne.global_position) > Throne.MANAGE_RADIUS + float(zone.radius):
				continue
			if not started:
				mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ring_material)
				started = true
			var color := SettlerOrders.color_of(int(zone.job) as SettlerWork.Job, int(zone.shift))
			var lit := int(zone.id) == _zone_sel or int(zone.id) == hover_zone
			color.a = 1.0 if lit else ZONE_ALPHA
			_outline(mesh, WorkArea.of_zone(zone, _terrain()), color,
				maxf(_size * RING_WIDTH, 0.15) * (2.2 if lit else 1.0))
	for c in _settlers:
		var work := c.work
		# El cocinero no tiene zona; los de una zona del trono ya están dibujados con ella.
		if not work.active() or work.job == SettlerWork.Job.COOK or work.zone_id >= 0:
			continue
		var center: Vector3 = c._terrain.global_transform * (work.zone if work.zone.is_finite() else c.base)
		var key := "%d:%.0f:%.0f:%.0f" % [work.job, center.x, center.y, center.z]
		if drawn.has(key):
			continue
		drawn[key] = true
		if not started:
			mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ring_material)
			started = true
		var color := SettlerOrders.color_of(work.job, work.shift)
		color.a = ZONE_ALPHA
		if not work.zone.is_finite():
			color.a *= 0.45
		_outline(mesh, work.area(), color)
	if started:
		mesh.surface_end()


## El borde de [area] (WorkArea) pegado al suelo, de [width] m de ancho (sin él, el de las zonas), en
## [mesh] (marco del trono): una cinta que en las esquinas se ensancha para no abrirse.
func _outline(mesh: ImmediateMesh, area: WorkArea, color: Color, width := -1.0) -> void:
	var space := _throne.get_world_3d().direct_space_state
	var to_local := _throne.global_transform.affine_inverse()
	var half := width * 0.5 if width > 0.0 else maxf(_size * RING_WIDTH, 0.15)
	var points := area.outline(RING_SEGMENTS, 4.0)
	var count := points.size() - 1
	if count < 3:
		return
	var up := area.up
	# Hacia fuera en cada vértice: la media de los dos tramos que se juntan en él.
	var normals := PackedVector3Array()
	normals.resize(count)
	for i in count:
		var prev := points[(i - 1 + count) % count]
		var next := points[i + 1]
		var a := (points[i] - prev).cross(up).normalized()
		var b := (next - points[i]).cross(up).normalized()
		var n := (a + b).normalized()
		if n.dot(points[i] - area.center) < 0.0:
			n = -n
			a = -a
		normals[i] = n / maxf(n.dot(a), 0.5)
	var inner := PackedVector3Array()
	var outer := PackedVector3Array()
	for i in count + 1:
		var p := points[i % count]
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + up * 40.0, p - up * 40.0, PhysicsLayers.WORLD))
		if not hit.is_empty():
			p = hit.position
		p += up * 0.2
		inner.append(to_local * (p - normals[i % count] * half))
		outer.append(to_local * (p + normals[i % count] * half))
	for i in count:
		for v in [inner[i], outer[i], outer[i + 1], inner[i], outer[i + 1], inner[i + 1]]:
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(v)


## Un aro de [radius] m alrededor de [center] (mundo), pegado al suelo ([ground]; si no, en el plano de
## [center]), de [segments] tramos, en [mesh] (marco del trono).
func _ring(mesh: ImmediateMesh, center: Vector3, radius: float, color: Color, ground := true,
		segments := RING_SEGMENTS, width := -1.0) -> void:
	var up := (center - _terrain().global_position).normalized() if _terrain() != null else _up()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	var space := _throne.get_world_3d().direct_space_state
	var to_local := _throne.global_transform.affine_inverse()
	var half := width * 0.5 if width > 0.0 else maxf(_size * RING_WIDTH, 0.15)
	var inner := PackedVector3Array()
	var outer := PackedVector3Array()
	for i in segments + 1:
		var dir := side.rotated(up, TAU * i / segments)
		var p := center + dir * radius
		if ground:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + up * 40.0, p - up * 40.0, PhysicsLayers.WORLD))
			if not hit.is_empty():
				p = hit.position
		p += up * 0.2
		inner.append(to_local * (p - dir * half))
		outer.append(to_local * (p + dir * half))
	for i in segments:
		for v in [inner[i], outer[i], outer[i + 1], inner[i], outer[i + 1], inner[i + 1]]:
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(v)


## El nombre de cada colono sobre su cabeza, y lo que hace.
func _update_labels() -> void:
	for c in _settlers:
		if not is_instance_valid(c):
			continue
		var label: Label3D = _labels.get(c)
		if label == null:
			label = Label3D.new()
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.no_depth_test = true
			label.fixed_size = true
			label.pixel_size = LABEL_PIXEL
			label.font_size = 28
			label.outline_size = 8
			label.render_priority = 11
			# Encima de su aro, no sobre él.
			label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			label.offset = Vector2(0.0, LABEL_LIFT)
			_throne.add_child(label)
			_labels[c] = label
		label.global_position = c.global_position + c.up_direction * 1.9
		var job := tr(SettlerOrders.name_of(c.work.job, c.work.shift))
		if c.work.duties.list.size() > 1:
			job += " (+%d)" % (c.work.duties.list.size() - 1)
		var name := String(c.resident.get("name", ""))
		if c.work.resting():
			job += "\n" + c.work.describe_short()
		label.text = name if _size > NAME_ONLY else "%s\n%s" % [name, job]
		label.modulate = SELECTED_COLOR if _selected.has(c) \
			else (CompanionCards.REST_COLOR if c.work.resting() else LABEL_COLOR)
		label.outline_modulate = Color(0.45, 0.3, 0.05) if c == _hovered() else Color.BLACK
	_update_zone_labels()


## El cartel de cada zona del trono, en su centro: el oficio y cuántos trabajan en ella de su cupo.
func _update_zone_labels() -> void:
	var zones := _zones_obj()
	var seen := {}
	if zones != null:
		for zone in zones.list:
			var id := int(zone.id)
			var center := _zone_world(zone)
			if center.distance_to(_throne.global_position) > Throne.MANAGE_RADIUS + float(zone.radius):
				continue
			seen[id] = true
			var label: Label3D = _zone_labels.get(id)
			if label == null:
				label = Label3D.new()
				label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				label.no_depth_test = true
				label.fixed_size = true
				label.pixel_size = LABEL_PIXEL
				label.font_size = 30
				label.outline_size = 10
				label.render_priority = 10
				label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
				_throne.add_child(label)
				_zone_labels[id] = label
			label.global_position = center + (center - _terrain().global_position).normalized() * 1.0
			var job := int(zone.job) as SettlerWork.Job
			label.text = tr("THRONE_ZONE_LABEL") % [SettlerZones.title(zone, self),
				zones.members(id, _settlers).size(), int(zone.quota)]
			var color := SettlerOrders.color_of(job, int(zone.shift)).lightened(0.35)
			label.modulate = SELECTED_COLOR if id == _zone_sel or id == hover_zone else color
	for id in _zone_labels.keys():
		if not seen.has(id):
			if is_instance_valid(_zone_labels[id]):
				(_zone_labels[id] as Node).queue_free()
			_zone_labels.erase(id)
	if _zone_sel >= 0 and not seen.has(_zone_sel):
		_zone_sel = -1


func _zones_obj() -> SettlerZones:
	var companions := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	return companions.zones if companions != null else null


## El centro de [zone] (SettlerZones), en el mundo.
func _zone_world(zone: Dictionary) -> Vector3:
	var terrain := _terrain()
	return terrain.global_transform * (zone.at as Vector3) if terrain != null else zone.at as Vector3


## Sube o baja el cupo de la zona elegida.
func _on_zone_quota(step: int) -> void:
	var zones := _zones_obj()
	if zones == null or _zone_sel < 0:
		return
	var zone := zones.find(_zone_sel)
	if not zone.is_empty():
		zones.set_quota(_zone_sel, int(zone.quota) + step)
		zones.tick(SettlerZones.TICK, _all_companions())
	_refresh()


## Le cambia el nombre a la zona elegida.
func _on_zone_name(text: String) -> void:
	var zones := _zones_obj()
	if zones != null and _zone_sel >= 0:
		zones.rename(_zone_sel, text)


## Quita la zona elegida: los suyos lo dejan.
func _on_zone_remove() -> void:
	var zones := _zones_obj()
	if zones != null and _zone_sel >= 0:
		zones.remove(_zone_sel, _all_companions())
	_zone_sel = -1
	_refresh()


func _all_companions() -> Array[Companion]:
	var companions := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	return companions.get_companions() if companions != null else []


# --- Entrada --------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _phase == Phase.NONE or Engine.get_process_frames() == _sat_frame:
		return
	# Escribiendo el nombre de una zona, las teclas son del texto (Escape lo deja).
	if _typing() and event is InputEventKey:
		if event.is_action_pressed(&"ui_cancel"):
			_panel.release_typing()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"action") or (_phase == Phase.REMOTE and event.is_action_pressed(REMOTE_ACTION)
			and not event.is_echo()):
		stand_up()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo \
			and (event.physical_keycode == KEY_DELETE or event.physical_keycode == KEY_BACKSPACE) \
			and _zone_sel >= 0 and _placing == SettlerWork.Job.NONE and _panel.tab == ThronePanel.Tab.ZONES:
		# Supr (o retroceso): quita la zona elegida.
		_on_zone_remove()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel"):
		# Un paso atrás: la zona a medio marcar, la orden a medias, la zona elegida, los elegidos; y al
		# final se levanta.
		if _placing != SettlerWork.Job.NONE:
			cancel_placing()
		elif not _panel.pending.is_empty() or _panel.new_zone:
			_panel.pending = {}
			_panel.new_zone = false
		elif _zone_sel >= 0:
			_zone_sel = -1
		elif not _selected.is_empty():
			_selected.clear()
		else:
			stand_up()
		_refresh()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _phase != Phase.SEATED and _phase != Phase.REMOTE:
		return
	# Arrastrando con el botón central: arriba y abajo inclina, a los lados gira.
	var motion := event as InputEventMouseMotion
	if motion != null:
		if _card_press >= 0 and not _card_drag and motion.position.distance_to(_card_press_at) > 10.0:
			_card_drag = true
			_update_hint()
		if _dragging:
			_pitch = clampf(_pitch + motion.relative.y * DRAG, PITCH.x, PITCH.y)
			_yaw -= motion.relative.x * DRAG
			get_viewport().set_input_as_handled()
		return
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_MIDDLE:
		_dragging = button.pressed
		get_viewport().set_input_as_handled()
		return
	var click := event as InputEventMouseButton
	if click == null:
		return
	if click.pressed and _typing():
		_panel.release_typing()
	# Al soltar el botón izquierdo se marca la zona que se arrastraba (o el cuadrado, si no se movió), o
	# se suelta la tarjeta que se arrastraba.
	if not click.pressed:
		if click.button_index == MOUSE_BUTTON_LEFT and _card_press >= 0:
			_release_card(click.position)
			get_viewport().set_input_as_handled()
			return
		if click.button_index == MOUSE_BUTTON_LEFT and _drag_from.is_finite():
			var area := _placing_area()
			_drag_from = Vector3.INF
			if area != null:
				_assign(_placing, area)
			get_viewport().set_input_as_handled()
		return
	if _cards.covers(click.position):
		_on_cards_click(click)
		get_viewport().set_input_as_handled()
		return
	match click.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			var sign := -1.0 if click.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
			if _placing != SettlerWork.Job.NONE:
				_zone_side = clampf(_zone_side - sign * ZONE_STEP, WorkArea.MIN_SIDE, _max_side(_placing))
				_update_hint()
			else:
				_size = clampf(_size * (1.0 + sign * 0.12), ZOOM.x, ZOOM.y)
		MOUSE_BUTTON_LEFT:
			if _placing != SettlerWork.Job.NONE:
				if _cursor.is_finite():
					_drag_from = _cursor
			else:
				_pick(click.position, click.ctrl_pressed or click.shift_pressed)
		MOUSE_BUTTON_RIGHT:
			# Deja la zona a medio marcar.
			if _placing != SettlerWork.Job.NONE:
				cancel_placing()
		_:
			return
	get_viewport().set_input_as_handled()


## Un clic sobre las tarjetas: elige o deja al de la tarjeta (con doble clic, lo elige y lleva la vista
## hasta él); en las flechas o con la rueda, pasa de página.
func _on_cards_click(click: InputEventMouseButton) -> void:
	match click.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT:
			_cards.scroll(-1)
		MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_RIGHT:
			_cards.scroll(1)
		MOUSE_BUTTON_LEFT:
			var arrow := _cards.arrow_at(click.position)
			if arrow != 0:
				_cards.scroll(arrow * _cards.page())
				return
			var k := _cards.card_at(click.position)
			if k < 0 or k >= _settlers.size():
				return
			var c := _settlers[k]
			if click.double_click:
				pick_only(c)
				_look_at(c)
				return
			# Al soltar: si no se ha movido, la elige o la deja; si se ha arrastrado a una zona, se la añade.
			_card_press = k
			_card_press_at = click.position
			_card_drag = false
			_card_multi = click.ctrl_pressed or click.shift_pressed


## Suelta la tarjeta pulsada en [at] (pantalla): sin arrastrar, enseña su ficha (con Ctrl o Mayúsculas,
## lo suma a los elegidos o lo quita); arrastrada hasta una zona del mapa, se la añade a su jornada (y a la
## de los elegidos, si él lo está).
func _release_card(at: Vector2) -> void:
	var k := _card_press
	var dragged := _card_drag
	_card_press = -1
	_card_drag = false
	if k < 0 or k >= _settlers.size() or not is_instance_valid(_settlers[k]):
		return
	var c := _settlers[k]
	if not dragged:
		if _card_multi:
			toggle_pick(c)
		else:
			pick_only(c)
		return
	var id := _zone_at(at)
	if id < 0:
		_notify(tr("THRONE_DROP_MISS"))
		_refresh()
		return
	var who: Array[Companion] = [c]
	if _selected.has(c):
		who.clear()
		for other in _selected.keys():
			if is_instance_valid(other) and not (other as Companion).dead:
				who.append(other as Companion)
	_add_to_zone(id, who)
	_refresh()


## La zona del trono bajo [at] (pantalla): la más pequeña que contiene el suelo de ahí, o la de su cartel.
func _zone_at(at: Vector2) -> int:
	var zones := _zones_obj()
	if zones == null:
		return -1
	var best := -1
	var ground := _cursor
	if ground.is_finite():
		var best_size := INF
		for zone in zones.list:
			var area := WorkArea.of_zone(zone, _terrain())
			if area.has(ground, 1.0) and area.bound() < best_size:
				best = int(zone.id)
				best_size = area.bound()
	if best >= 0:
		return best
	var best_d := PICK_PIXELS
	for id in _zone_labels:
		var label: Label3D = _zone_labels[id]
		if label == null or _camera.is_position_behind(label.global_position):
			continue
		var d := _camera.unproject_position(label.global_position).distance_to(at)
		if d < best_d:
			best = id
			best_d = d
	return best


## Añade la zona [id] a la jornada de [who], subiéndole el cupo para que quepan.
func _add_to_zone(id: int, who: Array[Companion]) -> void:
	var zones := _zones_obj()
	var zone := zones.find(id) if zones != null else {}
	if zone.is_empty():
		return
	var added := 0
	for c in who:
		if c.work.duties.has_zone(id):
			continue
		if c.work.duties.list.size() >= SettlerDuties.MAX:
			_notify(tr("THRONE_DUTY_FULL") % String(c.resident.get("name", "")))
			continue
		zones.join(id, c)
		added += 1
	var members := zones.members(id, _all_companions()).size()
	if members > int(zone.quota):
		zones.set_quota(id, members)
	if added > 0:
		_notify_rest(who, tr("THRONE_DUTY_ADDED") % [SettlerZones.title(zone, self), added])


## Quita la tarea [i] de la jornada de [c] (desde su ficha).
func _on_duty_remove(c: Companion, i: int) -> void:
	if not is_instance_valid(c) or i < 0 or i >= c.work.duties.list.size():
		return
	c.work.duties.remove_at(i)
	_refresh()


## Lleva el centro de la vista hasta [c] (sin pasar de PAN_LIMIT).
func _look_at(c: Companion) -> void:
	var local := _throne.global_transform.affine_inverse() * c.global_position
	var flat := Vector3(local.x, 0.0, local.z)
	_pan = flat.limit_length(PAN_LIMIT)


## El colono de la tarjeta (o de la fila del panel) bajo el ratón, o null.
func _hovered() -> Companion:
	var k := _cards.hover
	if k >= 0 and k < _settlers.size() and is_instance_valid(_settlers[k]):
		return _settlers[k]
	return _panel.hovered if _panel != null and is_instance_valid(_panel.hovered) else null

## Las tarjetas abajo, de la izquierda al panel; y la que está bajo el ratón.
func _place_cards() -> void:
	var s := _ui_scale
	var margin := CARDS_MARGIN * s
	var right := _root.size.x - _panel.size.x
	_cards.strip = Rect2(Vector2(margin, _root.size.y - margin - 1.0), Vector2(maxf(right - margin * 2.0, 1.0), 1.0))
	var mouse := get_viewport().get_mouse_position()
	_cards.hover = -1 if _panel.get_global_rect().has_point(mouse) else _cards.card_at(mouse)

## Un clic en el mapa en [at] (pantalla): en el nombre de un colono, su ficha (con [multi], lo suma a los
## elegidos o lo quita); en una zona (su cartel o su suelo), si se está eligiendo dónde va una tarea de su
## oficio, esa; si no, la elige en la pestaña de zonas (o la deja).
func _pick(at: Vector2, multi := false) -> void:
	var zone_best := -1
	var zone_d := PICK_PIXELS
	for id in _zone_labels:
		var label: Label3D = _zone_labels[id]
		if label == null or _camera.is_position_behind(label.global_position):
			continue
		var d := _camera.unproject_position(label.global_position).distance_to(at)
		if d < zone_d:
			zone_best = id
			zone_d = d
	var best: Companion
	var best_d := PICK_PIXELS
	for c in _settlers:
		var label: Label3D = _labels.get(c)
		if label == null or _camera.is_position_behind(label.global_position):
			continue
		var d := _camera.unproject_position(label.global_position).distance_to(at)
		if d < best_d:
			best = c
			best_d = d
	# Sin cartel ni nombre cerca: la zona en cuyo suelo se pincha.
	if zone_best < 0 and best == null:
		zone_best = _zone_at(at)
	if zone_best >= 0 and (best == null or zone_d < best_d):
		var pending := _panel.pending
		var z := zone_by_id(zone_best)
		if not pending.is_empty() and not _selected.is_empty() and not z.is_empty() \
				and int(z.job) == int(pending.job) \
				and (not SettlerOrders.uses_shift(pending.job) or int(z.shift) == int(pending.shift)):
			give_job(pending, zone_best)
			return
		select_zone(zone_best, true)
		return
	if best == null:
		return
	if multi:
		toggle_pick(best)
	else:
		pick_only(best)

## Marcada la zona [area] (WorkArea) de [job]: queda como zona del trono (SettlerZones) y se añade a la
## jornada de los elegidos, con un cupo de tantos como ellos; desde la pestaña de zonas (_placing_free) o
## sin nadie elegido, con cupo de uno, que llenan los que no tienen tareas.
func _assign(job: SettlerWork.Job, area: WorkArea) -> void:
	var shift := _placing_shift if SettlerOrders.uses_shift(job) else 0
	var chosen: Array[Companion] = []
	if not _placing_free:
		chosen = picked()
	var zones := _zones_obj()
	_placing = SettlerWork.Job.NONE
	_placing_free = false
	_panel.pending = {}
	_panel.new_zone = false
	if area == null or zones == null or _terrain() == null:
		_refresh()
		return
	var xf := _terrain().global_transform.affine_inverse()
	var zone := zones.add(job, shift, xf * area.center, area.bound(), maxi(chosen.size(), 1), area.half,
		xf.basis * area.x)
	if zone.is_empty():
		_notify(tr("THRONE_ZONES_FULL") % SettlerZones.MAX_ZONES)
		_refresh()
		return
	for c in chosen:
		if c.work.duties.list.size() >= SettlerDuties.MAX:
			_notify(tr("THRONE_DUTY_FULL") % String(c.resident.get("name", "")))
			continue
		zones.join(int(zone.id), c)
	zones.tick(SettlerZones.TICK, _all_companions())
	_notify_rest(chosen)
	if chosen.is_empty():
		_zone_sel = int(zone.id)
	_refresh()

# --- Lo que manda el panel ------------------------------------------------------------------------

## Los elegidos, en el orden de la lista.
func picked() -> Array[Companion]:
	var out: Array[Companion] = []
	for c in _settlers:
		if _selected.has(c) and is_instance_valid(c) and not c.dead:
			out.append(c)
	return out


## Enseña la ficha de [c] (solo él elegido).
func pick_only(c: Companion) -> void:
	_selected.clear()
	_selected[c] = true
	_panel.tab = ThronePanel.Tab.SETTLERS
	_zone_sel = -1
	_panel.pending = {}
	_refresh()


## Suma [c] a los elegidos o lo quita.
func toggle_pick(c: Companion) -> void:
	if _selected.has(c):
		_selected.erase(c)
	else:
		_selected[c] = true
	_panel.tab = ThronePanel.Tab.SETTLERS
	_zone_sel = -1
	_refresh()


## Pinchado en la lista del panel: su ficha o, con Ctrl o Mayúsculas, sumarlo a los elegidos.
func pick_from_panel(c: Companion) -> void:
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_SHIFT):
		toggle_pick(c)
	else:
		pick_only(c)


## Elige la zona [id] en la pestaña de zonas (con [toggle], si ya lo estaba, la deja) y la enseña.
func select_zone(id: int, toggle := false) -> void:
	_zone_sel = -1 if toggle and _zone_sel == id else id
	_panel.tab = ThronePanel.Tab.ZONES
	_panel.new_zone = false
	_refresh()


## Le da a los elegidos la orden [order] (de SettlerOrders) en [where]: la zona del trono con ese id, o
## WHERE_HOME (alrededor de su casa) o WHERE_NONE (sin zona). Se suma a su jornada.
func give_job(order: Dictionary, where: int) -> void:
	var job := int(order.job) as SettlerWork.Job
	var shift := int(order.shift) if SettlerOrders.uses_shift(job) else 0
	var chosen := picked()
	_panel.pending = {}
	if where >= 0:
		_add_to_zone(where, chosen)
	else:
		for c in chosen:
			if not c.work.duties.add(SettlerDuties.make(job, shift)):
				if c.work.duties.list.size() >= SettlerDuties.MAX:
					_notify(tr("THRONE_DUTY_FULL") % String(c.resident.get("name", "")))
		_notify_rest(chosen)
	_refresh()


## Empieza a marcar en el mapa una zona de [order]; con [free], para los que no tienen tareas.
func start_placing(order: Dictionary, free: bool) -> void:
	_placing = int(order.job) as SettlerWork.Job
	_placing_shift = int(order.shift)
	_placing_free = free or _selected.is_empty()
	_drag_from = Vector3.INF
	_panel.pending = order if not free else {}
	_refresh()


## Deja la zona a medio marcar.
func cancel_placing() -> void:
	_placing = SettlerWork.Job.NONE
	_placing_free = false
	_drag_from = Vector3.INF
	_panel.pending = {}
	_panel.new_zone = false
	_refresh()


## Los elegidos lo dejan todo: jornada vacía.
func clear_jobs() -> void:
	for c in picked():
		c.work.clear()
	_refresh()


## Las zonas del trono de esta base (las que se ven desde él), por oficio.
func base_zones() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var zones := _zones_obj()
	if zones == null or not is_instance_valid(_throne):
		return out
	for z in zones.list:
		if _zone_world(z).distance_to(_throne.global_position) <= Throne.MANAGE_RADIUS + float(z.radius):
			out.append(z)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra := SettlerOrders.ORDERS.find(SettlerOrders.find(int(a.job) as SettlerWork.Job, int(a.shift)))
		var rb := SettlerOrders.ORDERS.find(SettlerOrders.find(int(b.job) as SettlerWork.Job, int(b.shift)))
		return ra < rb if ra != rb else int(a.id) < int(b.id))
	return out


func zone_by_id(id: int) -> Dictionary:
	var zones := _zones_obj()
	return zones.find(id) if zones != null else {}


func zone_members(id: int) -> Array[Companion]:
	var zones := _zones_obj()
	return zones.members(id, _settlers) if zones != null else [] as Array[Companion]


## Lo que mide [zone] («40 × 24 m»).
func zone_size(z: Dictionary) -> String:
	var half: Vector2 = z.get("half", Vector2.ZERO)
	var size := half * 2.0 if half != Vector2.ZERO else Vector2.ONE * float(z.radius) * 2.0
	return tr("THRONE_ZONE_SIZE") % [roundi(size.x), roundi(size.y)]


## Qué hace [c] ahora, en una frase.
func status_of(c: Companion) -> String:
	var status := c.work.describe()
	return status if status != "" else tr("THRONE_IDLE") + c.work.wants()


## Al dar una tarea a [who]: si alguno descansa, cuántos y a qué hora empiezan, tras [text].
func _notify_rest(who: Array[Companion], text := "") -> void:
	var count := 0
	var first := NAN
	var wait := INF
	for c in who:
		if not is_instance_valid(c) or not c.work.resting():
			continue
		count += 1
		var hour := c.work.starts_at()
		if not is_nan(hour) and fposmod(hour - c.solar_hour(), 24.0) < wait:
			wait = fposmod(hour - c.solar_hour(), 24.0)
			first = hour
	var parts: Array[String] = []
	if text != "":
		parts.append(text)
	if not is_nan(first):
		parts.append(tr("THRONE_RESTING_NOW") % [count, SettlerWork.clock(first)])
	if not parts.is_empty():
		_notify(" ".join(parts))


## Si [c] está parado por algo que le falta (descansando, no).
func is_stuck(c: Companion) -> bool:
	return not c.work.resting() and c.work.status in [SettlerWork.Status.NO_TOOL, SettlerWork.Status.NO_CHEST,
		SettlerWork.Status.CHEST_FULL, SettlerWork.Status.BLOCKED]


## La vida de [c] en la base: su cama, sus amigos, si está de luto y si toca la lira.
func life_of(c: Companion) -> String:
	var parts: Array[String] = [tr("THRONE_LIFE_BED" if c.sleep.has_own_bed() else ("THRONE_LIFE_ANY_BED" if c.sleep.has_bed()
		else "THRONE_LIFE_NO_BED"))]
	if c.bonds.grief > 0.0:
		parts.append(tr("THRONE_LIFE_GRIEF") % c.bonds.mourned)
	var names: Array[String] = []
	for pair: Array in c.bonds.best_of(_settlers):
		if names.size() < 3:
			names.append(tr("THRONE_LIFE_BOND") % [String(pair[0].resident.get("name", "")),
				tr(c.bonds.level(pair[1]))])
	parts.append(tr("THRONE_LIFE_FRIENDS") % ", ".join(names) if not names.is_empty() else tr("THRONE_LIFE_ALONE"))
	if c.leisure.has_lyre():
		parts.append(tr("THRONE_LIFE_LYRE"))
	return " ".join(parts)


## Las herramientas que le faltan a [c] y a quién se las ha pedido.
func wanting_of(c: Companion) -> String:
	var names: Array[String] = []
	for kind in c.work.duties.wanting:
		names.append(SettlerTools.name_of(kind, self))
	var home: Vector3 = c._terrain.global_transform * c.base if c.base.is_finite() else c.global_position
	var smith := SettlerTools.smith_near(get_tree(), home, SettlerWork.CHEST_REACH)
	return tr("THRONE_DUTY_WANTS_SMITH" if smith else "THRONE_DUTY_WANTS_PLAYER") % ", ".join(names)


## Dónde se hace la tarea [duty] de una jornada, para enseñar.
func duty_place(duty: Dictionary) -> String:
	var job := int(duty.job) as SettlerWork.Job
	if job == SettlerWork.Job.COOK or job == SettlerWork.Job.SMITH:
		return tr("THRONE_DUTY_FIRE") if job == SettlerWork.Job.COOK else tr("THRONE_DUTY_BENCH")
	var z := zone_by_id(int(duty.zone_id)) if int(duty.zone_id) >= 0 else {}
	if not z.is_empty():
		return tr("THRONE_DUTY_IN_ZONE") % [SettlerZones.title(z, self), zone_size(z)]
	if (duty.at as Vector3).is_finite():
		return tr("THRONE_DUTY_SPOT")
	return tr("THRONE_DUTY_HOME")


## Lleva la vista hasta la tarea [i] de [c] (su zona o, sin ella, su casa).
func look_at_duty(c: Companion, i: int) -> void:
	if i >= c.work.duties.list.size():
		return
	var at: Vector3 = c.work.duties.list[i].at
	if not at.is_finite():
		at = c.base
	if at.is_finite():
		_look_at_point(c._terrain.global_transform * at)
	var id := int(c.work.duties.list[i].zone_id)
	if id >= 0:
		hover_zone = id


func look_at_zone(id: int) -> void:
	var z := zone_by_id(id)
	if not z.is_empty():
		_look_at_point(_zone_world(z))


## Un aviso en la barra del jugador.
func _notify(text: String) -> void:
	if _player != null and _player.hotbar != null:
		_player.hotbar.notify(text)


## Lleva el centro de la vista hasta [point] (mundo; sin pasar de PAN_LIMIT).
func _look_at_point(point: Vector3) -> void:
	var local := _throne.global_transform.affine_inverse() * point
	_pan = Vector3(local.x, 0.0, local.z).limit_length(PAN_LIMIT)

func _zone_of(job: SettlerWork.Job, shift: int) -> SettlerOrders.Zone:
	var order := SettlerOrders.find(job, shift)
	return order.zone if not order.is_empty() else SettlerOrders.Zone.BASE


## Los elegidos se van con el jugador (los que quepan en el grupo): lo siguen en cuanto se levante.
func _on_follow() -> void:
	var companions := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if companions == null or _selected.is_empty():
		return
	var went := 0
	var left := 0
	for c in _selected.keys():
		if not is_instance_valid(c) or (c as Companion).dead:
			continue
		if companions.is_full():
			left += 1
			continue
		(c as Companion).follow()
		went += 1
	_placing = SettlerWork.Job.NONE
	if went > 0 or left > 0:
		_notify(tr("THRONE_FOLLOW_SOME") % [went, left] if left > 0 else tr("THRONE_FOLLOW_DONE") % went)
	_refresh()


func _select_all(on: bool) -> void:
	_selected.clear()
	if on:
		for c in _settlers:
			_selected[c] = true
	_refresh()


# --- La lista -------------------------------------------------------------------------------------

## Los colonos de este trono: viven en la base, con ella a menos de Throne.MANAGE_RADIUS m.
func _gather() -> void:
	_settlers.clear()
	var companions := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if companions == null or not is_instance_valid(_throne):
		return
	for c in companions.get_companions():
		if c.mode != Companion.Mode.SETTLE or not c.base.is_finite():
			continue
		if (c._terrain.global_transform * c.base).distance_to(_throne.global_position) <= Throne.MANAGE_RADIUS:
			_settlers.append(c)
	for c in _selected.keys():
		if not _settlers.has(c):
			_selected.erase(c)
	for c in _labels.keys():
		if not _settlers.has(c):
			if is_instance_valid(_labels[c]):
				(_labels[c] as Node).queue_free()
			_labels.erase(c)


func _refresh() -> void:
	if not visible:
		return
	_gather()
	# Por oficio (en el orden del catálogo, los sin oficio al final) y de cada uno por nombre.
	_settlers.sort_custom(func(a: Companion, b: Companion) -> bool:
		var ra := SettlerOrders.rank_of(a)
		var rb := SettlerOrders.rank_of(b)
		if ra != rb:
			return ra < rb
		return String(a.resident.get("name", "")).naturalnocasecmp_to(String(b.resident.get("name", ""))) < 0)
	var cards: Array[Dictionary] = []
	var picks: Array[bool] = []
	for c in _settlers:
		_portraits.request(c)
		cards.append(_card_of(c))
		picks.append(_selected.has(c))
	_cards.ui_scale = _ui_scale
	_cards.help = tr("THRONE_CARDS_HELP")
	_cards.show_roster(cards, picks)
	if _placing != SettlerWork.Job.NONE:
		_update_hint()
	elif _panel.tab == ThronePanel.Tab.ZONES:
		_panel.set_hint(tr("THRONE_HINT_ZONES"))
	elif _selected.is_empty():
		_panel.set_hint(tr("THRONE_HINT_SELECT"))
	elif _selected.size() == 1:
		_panel.set_hint(tr("THRONE_HINT_ONE"))
	else:
		_panel.set_hint(tr("THRONE_HINT_ORDER") % _selected.size())
	_panel.refresh()
	_update_supplies()
	_draw_zones()


## Lo que se dice marcando una zona: cómo, y lo que mide la que sale bajo el ratón.
func _update_hint() -> void:
	if _card_drag:
		_panel.set_hint(tr("THRONE_HINT_DROP"))
		return
	var area := _placing_area()
	var size := area.half * 2.0 if area != null else Vector2(_zone_side, _zone_side)
	var dims := tr("THRONE_ZONE_SIZE") % [roundi(size.x), roundi(size.y)]
	if _placing == SettlerWork.Job.GUARD:
		_panel.set_hint(tr("THRONE_HINT_GUARD") % [dims, floori(SettlerGuard.POST_RADIUS * sqrt(2.0))])
	elif _placing_free:
		_panel.set_hint(tr("THRONE_HINT_ZONE_FREE") % dims)
	else:
		var required := _zone_of(_placing, _placing_shift) == SettlerOrders.Zone.REQUIRED
		_panel.set_hint(tr("THRONE_HINT_CLEAR" if required else "THRONE_HINT_ZONE") % dims)


## El panel de la base: camas por colono y para cuántos días hay comida y agua (BaseSupplies), cada una
## con su barra en verde, naranja o rojo.
func _update_supplies() -> void:
	_supplies.visible = not _settlers.is_empty()
	if not _supplies.visible:
		return
	var b := BaseSupplies.gather(get_tree(), _settlers)
	var n: int = b.settlers
	_supplies_title.text = tr("THRONE_BASE_TITLE") % n
	var hours: Array[String] = [SettlerWork.clock(_settlers[0].solar_hour())]
	for span in Villager.WORK_HOURS:
		hours.append(SettlerWork.clock(span.x))
		hours.append(SettlerWork.clock(span.y))
	_clock.text = tr("THRONE_CLOCK") % hours
	var resting := _settlers.filter(func(c: Companion) -> bool: return c.work.resting()).size()
	var free := _settlers.filter(func(c: Companion) -> bool: return not c.work.active()).size()
	_shift_now.text = tr("THRONE_SHIFT_NOW") % [_settlers.size() - resting - free, resting, free]
	# Camas.
	var beds: int = b.beds
	var bed_detail := tr("THRONE_BEDS_OK")
	if beds < n:
		bed_detail = tr("THRONE_BEDS_SHORT") % (n - beds)
	elif beds > n:
		bed_detail = tr("THRONE_BEDS_SPARE") % (beds - n)
	_set_supply(&"bed", "%d / %d" % [beds, n], bed_detail, float(beds) / maxf(n, 1),
		BaseSupplies.level_of_beds(beds, n))
	# Comida.
	var food: Array[String] = []
	if int(b.feeders) == 0:
		food.append(tr("THRONE_NO_FEEDER"))
	else:
		food.append(tr("THRONE_FOOD_FEEDERS") % [b.feeder_food, b.cooked])
	if int(b.pack_food) > 0:
		food.append(tr("THRONE_FOOD_PACKS") % b.pack_food)
	if int(b.chest_food) > 0:
		food.append(tr("THRONE_FOOD_CHESTS") % b.chest_food)
	if int(b.hungry) > 0:
		food.append(tr("THRONE_HUNGRY_COUNT") % b.hungry)
	_set_supply(&"food", _days(b.food_days), " · ".join(food), b.food_days / FULL_DAYS,
		BaseSupplies.level_of_days(b.food_days))
	# Agua.
	var water: Array[String] = []
	if int(b.troughs) == 0:
		water.append(tr("THRONE_NO_TROUGH"))
	else:
		water.append(tr("THRONE_WATER_TROUGHS") % [b.water, b.water_capacity, b.troughs])
	if int(b.thirsty) > 0:
		water.append(tr("THRONE_THIRSTY_COUNT") % b.thirsty)
	_set_supply(&"water", _days(b.water_days), " · ".join(water), b.water_days / FULL_DAYS,
		BaseSupplies.level_of_days(b.water_days))
	# Fuego: los encendidos, la leña y quién pasa frío.
	var fire: Array[String] = [tr("THRONE_FIRE_WOOD") % [b.fires, b.wood]]
	if int(b.cold) > 0:
		fire.append(tr("THRONE_COLD_COUNT") % b.cold)
	if int(b.ale) > 0:
		fire.append(tr("THRONE_ALE") % b.ale)
	var fire_level := BaseSupplies.level_of_days(b.fire_days)
	if int(b.fires) == 0:
		fire_level = BaseSupplies.Level.BAD if int(b.cold) > 0 else BaseSupplies.Level.LOW
	_set_supply(&"cook", _days(b.fire_days), " · ".join(fire), b.fire_days / FULL_DAYS, fire_level)
	_supplies.reset_size()


## Para cuántos días ("~2,5 días", "nada").
func _days(days: float) -> String:
	if days < 0.05:
		return tr("THRONE_DAYS_NONE")
	if days >= 30.0:
		return tr("THRONE_DAYS_MANY")
	var text := ("%.1f" % days).trim_suffix(".0") if days < 10.0 else str(roundi(days))
	if TranslationServer.get_locale().begins_with("es"):
		text = text.replace(".", ",")
	return tr("THRONE_DAYS") % text


func _set_supply(key: StringName, value: String, detail: String, ratio: float, level: BaseSupplies.Level) -> void:
	var row: Dictionary = _supply_rows[key]
	var color := LEVEL_COLORS[level]
	(row.value as Label).text = value
	(row.value as Label).add_theme_color_override("font_color", color)
	(row.detail as Label).text = detail
	var meter := row.meter as Control
	meter.set_meta(&"ratio", clampf(ratio, 0.0, 1.0))
	meter.set_meta(&"color", color)
	meter.queue_redraw()


## La tarjeta de [c] (CompanionCards): su retrato, su nombre, el dibujo de su oficio, cómo va (en
## naranja, si está parado por algo o le falta comida o agua) y su vida, su comida y su agua.
func _card_of(c: Companion) -> Dictionary:
	var order := SettlerOrders.of(c)
	var full := status_of(c)
	var short := c.work.describe_short()
	return {"name": String(c.resident.get("name", "")), "state": short if short != "" else full, "full": full,
		"warn": is_stuck(c) or c.meals.wanting() or c.warmth.cold, "rest": c.work.resting(),
		"glyph": order.glyph if not order.is_empty() else SettlerOrders.IDLE_GLYPH,
		"glyph_color": order.color if not order.is_empty() else SettlerOrders.IDLE_COLOR,
		"bars": CompanionCards.bars_of(c), "down": c.dead, "portrait": CompanionPortraits.cached(c),
		"duties": _duty_glyphs(c)}


## Los dibujos de la jornada de [c] para su tarjeta: [[dibujo, color, si es la de ahora]].
static func _duty_glyphs(c: Companion) -> Array:
	var out: Array = []
	var duties := c.work.duties
	for i in duties.list.size():
		var order := SettlerOrders.find(int(duties.list[i].job) as SettlerWork.Job, int(duties.list[i].shift))
		if not order.is_empty():
			out.append([order.glyph, order.color, i == duties.current])
	return out


func _on_portrait(key: String, texture: Texture2D) -> void:
	if not visible:
		return
	for k in _settlers.size():
		if is_instance_valid(_settlers[k]) and CompanionPortraits.key_of(_settlers[k]) == key:
			_cards.set_portrait(k, texture)


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_cards = CompanionCards.new()
	_cards.numbers = false
	_root.add_child(_cards)
	_panel = ThronePanel.new()
	_panel.view = self
	_panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_root.add_child(_panel)
	_build_supplies()


## El panel de la base, arriba a la izquierda: el título y una fila por cosa, con su dibujo, su nombre,
## cuánto hay (a la derecha, en su color), una barra y el detalle.
func _build_supplies() -> void:
	_supplies = PanelContainer.new()
	_supplies.theme_type_variation = &"WindowPanel"
	_supplies.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_root.add_child(_supplies)
	_supplies_margin = MarginContainer.new()
	_supplies.add_child(_supplies_margin)
	var box := VBoxContainer.new()
	_supplies_margin.add_child(box)
	_supplies_title = Label.new()
	_supplies_title.theme_type_variation = &"SectionLabel"
	box.add_child(_supplies_title)
	_clock = Label.new()
	_clock.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_clock)
	_shift_now = Label.new()
	_shift_now.theme_type_variation = &"HintLabel"
	_shift_now.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_shift_now)
	for pair in [[&"bed", "THRONE_BEDS", Color(0.8, 0.68, 0.5)], [&"food", "THRONE_FOOD", Color(0.86, 0.62, 0.27)],
			[&"water", "THRONE_WATER", Color(0.42, 0.66, 0.95)], [&"cook", "THRONE_FIRE", Color(0.95, 0.5, 0.25)]]:
		box.add_child(HSeparator.new())
		var line := HBoxContainer.new()
		box.add_child(line)
		var glyph := GlyphTexture.new(pair[0], ORDER_ICON, pair[2])
		_glyphs.append([glyph, ORDER_ICON])
		var icon := TextureRect.new()
		icon.texture = glyph
		icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		line.add_child(icon)
		var name := Label.new()
		name.text = pair[1]
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var value := Label.new()
		value.theme_type_variation = &"HeaderLabel"
		line.add_child(value)
		var meter := Control.new()
		meter.set_meta(&"ratio", 0.0)
		meter.set_meta(&"color", Color.WHITE)
		meter.draw.connect(_draw_meter.bind(meter))
		box.add_child(meter)
		var detail := Label.new()
		detail.theme_type_variation = &"HintLabel"
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(detail)
		_supply_rows[pair[0]] = {value = value, detail = detail, meter = meter}


func _draw_meter(meter: Control) -> void:
	var rect := Rect2(Vector2.ZERO, meter.size)
	meter.draw_rect(rect, Color(0.0, 0.0, 0.0, 0.5))
	var fill := rect
	fill.size.x *= float(meter.get_meta(&"ratio", 0.0))
	if fill.size.x > 0.0:
		meter.draw_rect(fill, meter.get_meta(&"color", Color.WHITE) as Color)
	meter.draw_rect(rect, GameTheme.BRONZE_LINE, false, 1.0)


func _layout() -> void:
	var ui_scale := GameTheme.scale_for(get_viewport())
	_root.theme = GameTheme.build(ui_scale)
	_ui_scale = ui_scale
	_panel.set_ui_scale(ui_scale)
	for pair: Array in _glyphs:
		(pair[0] as GlyphTexture).side = float(pair[1]) * ui_scale
	for side in ["left", "top", "right", "bottom"]:
		_supplies_margin.add_theme_constant_override("margin_" + side, roundi(16.0 * ui_scale))
	_supplies.custom_minimum_size.x = SUPPLIES_W * ui_scale
	_supplies.position = Vector2.ONE * CARDS_MARGIN * ui_scale
	for row: Dictionary in _supply_rows.values():
		(row.meter as Control).custom_minimum_size.y = METER_H * ui_scale

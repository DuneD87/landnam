class_name ZoneMarkers extends Node3D

## Los mojones de las zonas del trono (SettlerZones) en el mundo, para verlas sin sentarse en el trono: una
## estaca de madera en cada esquina (en las redondas de partidas viejas, en sus cuatro puntos cardinales)
## con una cinta del color de su oficio (SettlerOrders.color_of). Solo las zonas a menos de REACH m del
## jugador. Cada estaca se clava en el suelo con un rayo; el terreno solo tiene colisión cerca, así que
## la que no lo encuentra se queda oculta y se vuelve a probar en la siguiente vuelta. No chocan ni se
## guardan: salen de las zonas. Lo lleva SettlementCompanions.

const REACH := 200.0
const EVERY := 1.0
## La estaca: lo que sale del suelo, lo que se hunde y su grosor (m); la cinta, a qué altura y cuánto mide.
const HEIGHT := 1.25
const SINK := 0.15
const RADIUS := 0.045
const BAND_AT := 1.0
const BAND_HEIGHT := 0.14

static var _post: ArrayMesh
static var _band: CylinderMesh
static var _band_materials := {}

## Por zona (su id): {"key" (cómo era al plantarla), "posts": [Node3D], "set": [bool]}.
var _shown := {}
var _left := 0.0


## Cada EVERY s: pone, mueve o quita los mojones de [zones] alrededor de [player], sobre [terrain] (cuyo
## marco es el de las zonas).
func update(zones: SettlerZones, terrain: Node3D, player: Node3D, delta: float) -> void:
	_left -= delta
	if _left > 0.0:
		return
	_left = EVERY
	var seen := {}
	for zone in zones.list:
		var area := WorkArea.of_zone(zone, terrain)
		if area.center.distance_to(player.global_position) > REACH + area.bound():
			continue
		var id := int(zone.id)
		seen[id] = true
		var key := "%s|%s|%s|%d|%d" % [zone.at, zone.get("half", Vector2.ZERO), zone.get("axis", Vector3.ZERO),
			int(zone.job), int(zone.shift)]
		var entry: Dictionary = _shown.get(id, {})
		if entry.is_empty() or entry.key != key:
			_drop(id)
			entry = _plant(area, SettlerOrders.color_of(int(zone.job) as SettlerWork.Job, int(zone.shift)))
			entry.key = key
			_shown[id] = entry
		_ground(entry, area, terrain)
	for id in _shown.keys():
		if not seen.has(id):
			_drop(id)


## Las cuatro estacas de [area], aún sin clavar (ocultas).
func _plant(area: WorkArea, color: Color) -> Dictionary:
	var posts: Array[Node3D] = []
	var grounded: Array[bool] = []
	for corner in area.corners():
		var post := MeshInstance3D.new()
		post.mesh = _post_mesh()
		post.visible = false
		var band := MeshInstance3D.new()
		band.mesh = _band_mesh()
		band.material_override = _band_material(color)
		band.position = Vector3.UP * (BAND_AT + BAND_HEIGHT * 0.5)
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.add_child(band)
		add_child(post)
		post.set_meta(&"spot", corner)
		posts.append(post)
		grounded.append(false)
	return {"posts": posts, "set": grounded}


## Clava en el suelo las estacas de [entry] que aún no lo están.
func _ground(entry: Dictionary, area: WorkArea, terrain: Node3D) -> void:
	var space := get_world_3d().direct_space_state
	var origin := terrain.global_position
	for i in entry.posts.size():
		if entry.set[i]:
			continue
		var post: Node3D = entry.posts[i]
		var spot: Vector3 = post.get_meta(&"spot")
		var up := (spot - origin).normalized()
		var query := PhysicsRayQueryParameters3D.create(spot + up * 40.0, spot - up * 40.0, PhysicsLayers.WORLD)
		var hit := space.intersect_ray(query)
		if hit.is_empty() or not hit.collider is VoxelLodTerrain:
			continue
		var x := area.x.slide(up).normalized()
		post.global_transform = Transform3D(Basis(x, up, x.cross(up)), hit.position - up * SINK)
		post.visible = true
		entry.set[i] = true


func _drop(id: int) -> void:
	var entry: Dictionary = _shown.get(id, {})
	for post in entry.get("posts", []):
		if is_instance_valid(post):
			(post as Node).queue_free()
	_shown.erase(id)


## La estaca: un palo de corteza algo más fino arriba, con la punta tallada.
static func _post_mesh() -> ArrayMesh:
	if _post != null:
		return _post
	var builder := ProcMesh.Builder.new()
	var bark := builder.st(WeaponMeshes.BARK)
	var wood := builder.st(WeaponMeshes.WOOD)
	var top := HEIGHT + SINK
	ProcMesh.tube(bark, PackedVector3Array([Vector3.ZERO, Vector3.UP * top]),
		PackedVector2Array([Vector2.ONE * RADIUS * 1.1, Vector2.ONE * RADIUS * 0.9]), 7, Vector3.RIGHT)
	ProcMesh.tube(wood, PackedVector3Array([Vector3.UP * top, Vector3.UP * (top + 0.09)]),
		PackedVector2Array([Vector2.ONE * RADIUS * 0.9, Vector2.ONE * 0.008]), 7, Vector3.RIGHT)
	_post = builder.commit(SurvivalMeshes.make_material)
	return _post


static func _band_mesh() -> CylinderMesh:
	if _band == null:
		_band = CylinderMesh.new()
		_band.top_radius = RADIUS * 1.25
		_band.bottom_radius = RADIUS * 1.3
		_band.height = BAND_HEIGHT
		_band.radial_segments = 10
		_band.rings = 1
	return _band


static func _band_material(color: Color) -> StandardMaterial3D:
	var key := color.to_html(false)
	if not _band_materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.9
		# Que se vea de lejos y al atardecer.
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.25
		_band_materials[key] = material
	return _band_materials[key]

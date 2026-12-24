extends Node3D

## Las fieras y los ríos de montaña (AIController.is_in_water, steer_clear_of_water): un lobo en la
## orilla de un río a 30 m sobre el mar lo toma por agua, lo bordea y, si está dentro, sale.
##   godot --headless --path . --audio-driver Dummy res://tests/fauna/test_creature_rivers.tscn

const SEA := 1000.0
const LEVEL := 30.0
## El cauce va por el ecuador (y = 0) a lo largo de z, mirando a +X, que es arriba.
const HALF := 8.0
const BANK_TOP := SEA + LEVEL + 2.0
const BED := SEA + LEVEL - 3.5


class Host extends Node3D:
	var planet: Planet


var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	var host := Host.new()
	var terrain := VoxelLodTerrain.new()
	host.planet = Planet.new(terrain)
	host.planet.radius = SEA + 20.0
	host.planet.water_radius = 20.0
	host.planet.has_water = true
	add_child(host)
	host.add_child(terrain)
	_ground(BANK_TOP, HALF, 60.0)
	_ground(BANK_TOP, -60.0, -HALF)
	_ground(BED, -HALF, HALF)
	var wolf := (load("res://scenes/animals/Wolf.tscn") as PackedScene).instantiate() as NPCController
	add_child(wolf)
	wolf.process_mode = Node.PROCESS_MODE_DISABLED
	wolf.planet = host
	var ai := wolf.ai_controller
	ai.gravity_direction = Vector3.LEFT
	await get_tree().physics_frame
	await get_tree().physics_frame

	var bank := Vector3(BANK_TOP, HALF + 3.0, 0.0)
	var to_river := Vector3.DOWN
	wolf.global_position = bank
	check(ai.steer_clear_of_water(to_river) == to_river, "sin río sigue derecho")
	host.planet.networks.rivers = _river()
	check(ai.is_in_water(Vector3(BED, 0.0, 0.0)), "el fondo de un río a 30 m sobre el mar es agua")
	check(not ai.is_in_water(bank), "su orilla, no")
	check(not ai.is_in_water(Vector3(BANK_TOP, 0.0, 0.0)), "ni un puente por encima")
	check(not ai.is_in_water(Vector3(SEA + 5.0, 0.0, 0.0)), "ni una cueva muy por debajo")
	var steered := ai.steer_clear_of_water(to_river)
	check(steered != to_river and not ai._probe_in_water(bank + steered * 4.0),
		"desde la orilla bordea el río en vez de meterse (%s)" % steered)
	check(ai.steer_clear_of_water(Vector3.UP) == Vector3.UP, "alejándose del río sigue derecho")
	wolf.global_position = Vector3(BED, 5.0, 0.0)
	var exit := ai.steer_clear_of_water(to_river)
	check(exit.y > 0.5, "dentro del río sale por la orilla más cercana (%s)" % exit)
	wolf.global_position = Vector3(BANK_TOP, 58.0, 0.0)
	check(not ai._near_water_zone(), "lejos del cauce ni lo mira")

	wolf.planet = null
	wolf.free()
	host.planet.free()
	host.free()
	await get_tree().process_frame
	print("CREATURE RIVERS: %d fallos" % failures)
	get_tree().quit(1 if failures else 0)


## Suelo con la cara de arriba a [top] del centro, entre [from] y [to] de y.
func _ground(top: float, from: float, to: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, to - from, 120.0)
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = Vector3(top - 2.0, (from + to) * 0.5, 0.0)


## La red de ríos con el cauce por el ecuador, a LEVEL m sobre el mar (RiverField).
func _river() -> Dictionary:
	var size := Vector2i(4096, 2048)
	var dist := Image.create(size.x, size.y, false, Image.FORMAT_R8)
	for y in range(size.y / 2 - 100, size.y / 2 + 101):
		var away := absf(RiverField.inv_node_v(float(y) / size.y)) * SEA
		dist.fill_rect(Rect2i(0, y, size.x, 1), Color(maxf(0.0, 1.0 - maxf(away - HALF, 0.0) / 190.0), 0.0, 0.0))
	var bed := Image.create(8, 4, false, Image.FORMAT_RF)
	bed.fill(Color(LEVEL, 0.0, 0.0))
	return {"dist": dist, "bed": bed, "carve_range": 190.0, "radius": SEA + 20.0, "sea_radius": SEA,
		"bank_width": 12.0, "bank_height": 2.8, "channel_depth": 3.5}

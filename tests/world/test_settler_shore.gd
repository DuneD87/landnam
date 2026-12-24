extends Node3D

## La orilla de los colonos (SettlerTask.find_shore) en un río de montaña: 30 m por encima del mar, en
## terreno de vóxeles de verdad. El pescador la encuentra, lanza, y recoge a la altura del río; el
## aguador la da por dulce; y vale una zona marcada encima del cauce.
##   godot --headless --path . --audio-driver Dummy res://tests/world/test_settler_shore.tscn

const SEA := 1000.0
const LEVEL := 30.0
## El cauce va por el ecuador (y = 0) mirando a +X, que es arriba.
const HALF := 8.0
const BANK_TOP := SEA + LEVEL + 2.0


class Host extends Node3D:
	var planet: Planet


class FakePlayer extends CharacterBody3D:
	var hotbar: Node = null
	var climb: RefCounted = null
	var planet: Node = null


var failures := 0
var _terrain: VoxelLodTerrain
var _player: FakePlayer
var _c: Companion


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
	_terrain = VoxelLodTerrain.new()
	host.planet = Planet.new(_terrain)
	host.planet.radius = SEA + 20.0
	host.planet.water_radius = 20.0
	host.planet.has_water = true
	host.planet.voxel_terrain = _terrain
	add_child(host)
	host.add_child(_terrain)
	await _carve()
	_player = FakePlayer.new()
	_player.planet = host
	add_child(_player)
	var who := {"id": "test:1", "name": "Colono", "sex": &"male", "look": 101, "outfit": [] as Array[StringName]}
	_c = Companion.new()
	_c.setup(who, 0, "Prueba", null, Villager.build_model(who, SettlementVillagers.pieces_of(who)), _terrain, _player,
		Vector3(BANK_TOP, 30.0, 0.0))
	_c.process_mode = Node.PROCESS_MODE_DISABLED
	host.add_child(_c)
	_c.up_direction = Vector3.RIGHT
	_c.global_position = Vector3(BANK_TOP, 30.0, 0.0)

	var task := _task(Vector3(BANK_TOP, 30.0, 0.0))
	check(task.find_shore().is_empty(), "sin río y con el mar 30 m bajo tierra, no hay orilla")
	host.planet.networks.rivers = _river()
	_check_shore(task.find_shore(), "el pescador ve la orilla de un río por encima del mar")
	_check_shore(task.find_shore(true), "y el aguador la da por dulce")
	_check_shore(_task(Vector3(BANK_TOP + 12.0, 30.0, 0.0)).find_shore(), "con el centro de la zona más alto que el río")
	_check_shore(_task(Vector3(BANK_TOP, 0.0, 0.0)).find_shore(), "con la zona marcada encima del río")
	_check_fishing()

	_c.work.stop()
	_player.planet = null
	_c.free()
	host.planet.free()
	host.free()
	await get_tree().process_frame
	print("SETTLER SHORE: %d fallos" % failures)
	get_tree().quit(1 if failures else 0)


## Todo roca hasta BANK_TOP, con el cauce tallado (4 m de agua).
func _carve() -> void:
	var generator := VoxelGeneratorFlat.new()
	generator.height = 5000.0
	_terrain.generator = generator
	_terrain.mesher = VoxelMesherTransvoxel.new()
	_terrain.lod_count = 3
	_terrain.view_distance = 160
	_terrain.streaming_system = VoxelLodTerrain.STREAMING_SYSTEM_CLIPBOX
	var viewer := VoxelViewer.new()
	viewer.position = Vector3(BANK_TOP, 15.0, 0.0)
	viewer.view_distance = 160
	add_child(viewer)
	var tool := _terrain.get_voxel_tool() as VoxelToolLodTerrain
	tool.channel = VoxelBuffer.CHANNEL_SDF
	var bounds := AABB(Vector3(BANK_TOP - 40.0, -45.0, -50.0), Vector3(60.0, 120.0, 100.0))
	for i in 200:
		if tool.is_area_editable(bounds):
			break
		await get_tree().create_timer(0.05).timeout
	check(tool.is_area_editable(bounds), "el terreno de prueba está cargado")
	tool.mode = VoxelTool.MODE_REMOVE
	tool.do_box(Vector3(BANK_TOP, -45.0, -50.0), Vector3(BANK_TOP + 18.0, 74.0, 49.0))
	tool.do_box(Vector3(SEA + LEVEL - 4.0, -HALF, -50.0), Vector3(BANK_TOP + 1.0, HALF, 49.0))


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


func _task(zone: Vector3) -> SettlerFish:
	_c.work.assign(SettlerWork.Job.FISH, zone, 40.0)
	return _c.work.task as SettlerFish


func _check_shore(shore: Array, message: String) -> void:
	if shore.is_empty():
		check(false, message + ": no la encuentra")
		return
	var spot: Vector3 = shore[0]
	var water: Vector3 = shore[1]
	check(absf(water.y) < HALF + 1.0 and absf(spot.y) > HALF - 1.0 and absf(spot.y) < HALF + 5.0
		and absf(spot.length() - SEA - LEVEL) < 0.5, "%s (se pone en %s, mira a %s)" % [message, spot, water])


## Lanza y recoge un pez que no se ve, con la boya siempre a la altura del río.
func _check_fishing() -> void:
	var task := _task(Vector3(BANK_TOP, 30.0, 0.0))
	check(task._find_spot(), "encuentra dónde pescar")
	if not task._spot.is_finite():
		return
	_c.global_position = task._spot.normalized() * BANK_TOP
	var rod := ItemCatalog.get_item(&"fishing_rod")
	task._unseen_left = 1.0
	var landed := false
	var level := true
	var farthest := 0.0
	var seconds := 0.0
	while not landed and seconds < 60.0:
		landed = task._fishing(0.05, rod)
		seconds += 0.05
		if task._cast == SettlerFish.Cast.WAITING or task._cast == SettlerFish.Cast.REELING:
			level = level and absf(task._float.global_position.length() - SEA - LEVEL) < 0.1
			farthest = maxf(farthest, absf(task._float.global_position.y - _c.global_position.y))
	check(landed, "saca un pez del río (%.0f s)" % seconds)
	check(level and farthest > 1.0, "con la boya siempre a la altura del río (hasta a %.1f m)" % farthest)

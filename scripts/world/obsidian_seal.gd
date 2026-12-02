class_name ObsidianSeal
extends StaticBody3D

## El sello de obsidiana que cierra una bajada al nivel 2 de las cuevas mientras vive su guardián
## (CaveGuardian). Una losa negra de cristal volcánico atravesada en la galería, más ancha y alta que
## ella (lo que sobra queda dentro de la roca), con cristales sueltos encima que destellan con la
## antorcha (planet_gem.gdshader, como las vetas de gemas). No se pica ni se rompe: la rompe
## CaveGuardian cuando muere el guardián (shatter), en pedazos que caen y se quedan un rato.
##
## Va colgada del terreno, en sus coordenadas: así sigue al planeta en los rebases del origen
## flotante. Su -Z mira hacia arriba de la rampa (hacia la sala del guardián), su +Y fuera del planeta.

## Tamaño por defecto (ancho, alto, grueso). CaveGuardian le pone el de la galería donde va (size).
const SIZE := Vector3(36.0, 24.0, 3.0)
const MATERIAL := preload("res://data/resources/rocks/obsidian_seal.tres")
## Pedazos al romperse, cuánto tardan en caer del todo y cuánto se quedan en el suelo (s).
const SHARDS := 26
const SHATTER_TIME := 1.4
const SHARD_LIFETIME := 45.0

## Ancho, alto y grueso de la losa (m), antes de entrar en el árbol.
var size := SIZE
var _slab: Node3D
var _shape: CollisionShape3D
var _broken := false


func _ready() -> void:
	collision_layer = PhysicsLayers.WORLD
	collision_mask = 0
	_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	_shape.shape = box
	add_child(_shape)
	_slab = Node3D.new()
	_slab.name = "Slab"
	add_child(_slab)
	_build(_slab)


## La losa y sus cristales: ProceduralRock con muchas caras, de semilla fija por sitio.
func _build(parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(global_position.round()) if is_inside_tree() else Vector3i.ZERO)
	var main := _rock(rng.randi(), 1.0, Vector3(size.x * 0.5, size.y * 0.5, size.z * 0.55), 24, 0.18)
	parent.add_child(main)
	# Cristales: puntas que salen de las dos caras, más hacia el centro de la galería.
	for i in 22:
		var face := 1.0 if i % 2 == 0 else -1.0
		var at := Vector3(rng.randf_range(-0.3, 0.3) * size.x, rng.randf_range(-0.3, 0.3) * size.y,
			face * size.z * 0.35)
		var long := rng.randf_range(1.2, 3.2)
		var crystal := _rock(rng.randi(), 1.0, Vector3(rng.randf_range(0.5, 1.1), rng.randf_range(0.5, 1.1), long), 12, 0.35)
		crystal.position = at
		crystal.rotation = Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5), rng.randf_range(0, TAU))
		parent.add_child(crystal)


func _rock(seed: int, radius: float, size: Vector3, facets: int, facet_depth: float) -> ProceduralRock:
	var rock := ProceduralRock.new()
	rock.rock_seed = seed
	rock.subdivisions = 3
	rock.radius = radius
	rock.size = size
	rock.size_variance = 0.05
	rock.lump_amount = 0.08
	rock.facet_count = facets
	rock.facet_depth = facet_depth
	rock.facet_variance = 0.8
	rock.facet_upward = 0.3
	rock.sink = 0.0
	rock.material_rock = MATERIAL
	return rock


func is_broken() -> bool:
	return _broken


## Se rompe: tiembla, cruje y cae en pedazos; deja de cerrar el paso.
func shatter() -> void:
	if _broken:
		return
	_broken = true
	_shape.disabled = true
	var up := global_basis.y.normalized()
	CombatFx.play(&"land_rock", global_position, {"pitch": 0.45, "volume_offset_db": 8.0})
	CombatFx.play(&"hull_slam", global_position, {"pitch": 0.5, "volume_offset_db": 6.0})
	var player := GameManager.player
	if player != null and is_instance_valid(player) and "camera_controller" in player:
		var d := (player as Node3D).global_position.distance_to(global_position)
		var amount := 0.35 * clampf(1.0 - d / 90.0, 0.0, 1.0)
		if amount > 0.01:
			player.camera_controller.add_shake(amount)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var parent := get_parent()
	for i in SHARDS:
		var body := RigidBody3D.new()
		body.collision_layer = 0
		body.collision_mask = PhysicsLayers.WORLD
		body.gravity_scale = 0.0
		var size := Vector3(rng.randf_range(0.8, 2.6), rng.randf_range(0.8, 2.2), rng.randf_range(0.5, 1.2))
		var rock := _rock(rng.randi(), 1.0, size, 10, 0.3)
		body.add_child(rock)
		var col := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = minf(size.x, minf(size.y, size.z)) * 0.8
		col.shape = sphere
		body.add_child(col)
		parent.add_child(body)
		body.global_transform = Transform3D(global_basis, global_transform * Vector3(
			rng.randf_range(-0.3, 0.3) * size.x, rng.randf_range(-0.3, 0.3) * size.y, rng.randf_range(-0.5, 0.5) * size.z))
		body.add_to_group(GameManager.RESET_ON_LOAD_GROUP)
		# Gravedad del planeta a mano: el cuerpo no es un PlanetaryBody.
		body.constant_force = -up * 9.8 * body.mass
		body.linear_velocity = (-global_basis.z * rng.randf_range(-2.0, 2.0) + up * rng.randf_range(0.0, 2.0)
			+ global_basis.x * rng.randf_range(-2.0, 2.0))
		body.angular_velocity = Vector3(rng.randf_range(-2, 2), rng.randf_range(-2, 2), rng.randf_range(-2, 2))
		get_tree().create_timer(SHARD_LIFETIME + rng.randf() * 10.0).timeout.connect(body.queue_free)
	# La losa se hunde y desaparece mientras caen los pedazos.
	var tween := create_tween()
	tween.tween_property(_slab, "scale", Vector3(1.0, 0.02, 1.0), SHATTER_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)

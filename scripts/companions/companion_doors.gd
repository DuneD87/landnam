class_name CompanionDoors
extends CompanionPart

## Las puertas del camino: abre las cerradas a menos de OPEN m por las que pasa y las cierra al quedar a más
## de CLOSE m, si no pasa nadie más.

const OPEN := 1.6
const CLOSE := 2.5

## Las puertas que ha abierto yendo por un camino (steer).
var opened: Array[WoodenDoor] = []
## Hasta qué paso de física no vuelve a mirar.
var _check := 0


## Abre la puerta cerrada que haya entre él y [next] (el siguiente punto del camino), si está cerca.
func open(next: Vector3) -> void:
	for node in _c.get_tree().get_nodes_in_group(WoodenDoor.GROUP):
		var door := node as WoodenDoor
		if door == null or door.open_side != 0 or door.global_position.distance_to(_c.global_position) > OPEN + 1.5:
			continue
		var size := GroundPath.door_size(door)
		var frame := door.closed_frame()
		if frame.basis.y.dot(_c.up_direction) < 0.9 or size.y < Villager.BODY_HEIGHT:
			continue
		# Cruzar el plano del hueco, no solo pasar cerca por la calle o por otra planta.
		var local := frame.affine_inverse()
		var a := local * _c.global_position
		var b := local * next
		if absf(a.y) > 0.9 or absf(a.z) > OPEN + size.x * 0.5 or absf(a.z - b.z) < 0.01:
			continue
		var t := a.z / (a.z - b.z)
		if t >= 0.0 and (t <= 1.0 or absf(b.z) < GroundPath.CELL) and absf(lerpf(a.x, b.x, t)) <= size.x * 0.5 + 0.01:
			door.toggle(_c.global_position)
			if not opened.has(door):
				opened.append(door)


## Cierra las que abrió al quedar lejos de ellas.
func close() -> void:
	for i in range(opened.size() - 1, -1, -1):
		var door := opened[i]
		if not is_instance_valid(door):
			opened.remove_at(i)
			continue
		if door.passage_frame().origin.distance_to(_c.global_position) <= CLOSE or _in_use(door):
			continue
		if door.open_side != 0:
			door.toggle(_c.global_position)
		opened.remove_at(i)


## Si otro compañero está pasando por [door].
func _in_use(door: WoodenDoor) -> bool:
	var frame := door.passage_frame()
	var side := frame.basis.x * GroundPath.door_size(door).x * (1.0 if door.paired else 0.5)
	for node in _c.get_tree().get_nodes_in_group(Companion.GROUP):
		if node == _c:
			continue
		var feet := (node as Node3D).global_position
		var threshold := Geometry3D.get_closest_point_to_segment(feet, frame.origin - side, frame.origin + side)
		if feet.distance_to(threshold) < OPEN:
			return true
	return false


## Abre la puerta que tiene delante en el camino.
func on_path(point: Vector3) -> void:
	var frame := Engine.get_physics_frames()
	if frame >= _check:
		_check = frame + 3
		open(point)

class_name ChurchSeat
extends RowingBench

## Un sitio en un banco de la iglesia (HouseDesign.pew_seats): se sienta en él quien acude a la campana
## (TowerBell, CompanionChurch.call_to) como en una bancada, con su misma pose. Lo pone y lo quita la House de
## la iglesia: no se planta, no se guarda (quien está sentado guarda dónde está, no el asiento) y no es
## de las bancadas a las que manda «A los bancos» (no está en su grupo).

## Las caderas de quien se sienta (local): con la pose sentada (village/throne_idle) y las articulaciones
## de su cuerpo (CompanionSeating.hips_in_body, con BodyProportions) el hueso de la cadera va unos 13 cm sobre
## la tabla (lo que abultan nalgas y muslos por debajo: medido en la malla, apoyan justo en ella) y algo
## hacia el respaldo.
const HIPS := Vector3(0.0, HouseDesign.PEW_SEAT + 0.13, 0.06)

## El punto del pasillo a la altura de su fila (en el marco de su House): se llega por él, ya dentro, y
## de ahí se va de lado hasta el sitio.
var aisle := Vector3.INF


func _ready() -> void:
	# Sin los grupos de la bancada (ni plantable, ni guardable, ni de las de «A los bancos»).
	if entity_id == "":
		entity_id = "church_seat_%d_%d" % [Time.get_unix_time_from_system(), randi()]


func seat_point() -> Vector3:
	return HIPS


## El punto del pasillo de su fila (mundo).
func aisle_point() -> Vector3:
	var house := get_parent() as Node3D
	return house.global_transform * aisle if house != null and aisle.is_finite() else global_position


## Por dónde llegar desde [world_pos] (fuera) hasta dentro de su iglesia: rodeándola hasta delante de la
## puerta (HouseDesign.door_route) y de ahí, derecho por el hueco, justo dentro (HouseDesign.door_inside).
## Puntos en el mundo; los dos últimos, los de la puerta. Vacío si ya está dentro.
func route_from(world_pos: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var house := get_parent() as House
	if house == null or house.contains(world_pos):
		return out
	var local := house.global_transform.affine_inverse() * world_pos
	for p in HouseDesign.door_route(house.design, Vector2(local.x, local.z)):
		out.append(house.global_transform * Vector3(p.x, 1.0, p.y))
	out.append(house.global_transform * HouseDesign.door_inside(house.design))
	return out


## Si [world_pos] queda dentro de su iglesia.
func in_church(world_pos: Vector3) -> bool:
	var house := get_parent() as House
	return house != null and house.contains(world_pos)

class_name GroundFrame

## Marco de la proyección cenital del suelo (ver ground_frame en terrain_utils.gdshaderinc).
##
## El terreno proyecta las texturas del suelo sobre un plano perpendicular a la vertical, y esa
## vertical es la misma para todo lo que se ve: la del centro de la celda del planeta en la que está
## la cámara. Las celdas son una rejilla sobre las caras del cubo que envuelve al planeta, así que un
## sitio tiene casi siempre el mismo marco (y el mismo dibujo en el suelo) de una sesión a otra. Al
## pasar a otra celda el dibujo del suelo cambia de golpe: los materiales son los mismos, pero la
## textura queda girada y desplazada. Fundir los dos marcos pide muestrear el suelo dos veces, y ese
## código cuesta aunque no se use mientras el motor dibuja con el pipeline de reserva (ver
## docs/terrain_materials.md), así que no se funde.
##
## Lo alimenta cada Planet desde _update_planet con la vertical de la cámara; manda el planeta que la
## tiene más cerca de su superficie.

## Celdas por media arista del cubo: 4 son ~14° en el centro de una cara (7,4 km con radio 30 km).
## En el peor caso (la esquina de la celda, más la histéresis, más 2 km de vista) el eje queda a 17°
## de la vertical del suelo y la textura se estira un 5 %; lo normal es menos del 2 %.
const CELLS := 4.0
## Fracción de celda que hay que adentrarse en la vecina para cambiar: sin esto, andar por la raya
## entre dos celdas cambiaría el dibujo del suelo una y otra vez.
const HYSTERESIS := 0.25

static var _axis := Vector3.ZERO
static var _offer_frame := -1
static var _offer_up := Vector3.ZERO
static var _offer_altitude := INF


## up: vertical de la cámara respecto al planeta (unitaria); altitude: su altura sobre la superficie.
## De los planetas que se ofrecen en un fotograma se aplica el de menor altura, en el siguiente.
static func offer(up: Vector3, altitude: float) -> void:
	var frame := Engine.get_process_frames()
	if frame != _offer_frame:
		if _offer_frame >= 0 and _offer_altitude < INF:
			_update(_offer_up)
		_offer_frame = frame
		_offer_altitude = INF
	if altitude < _offer_altitude:
		_offer_altitude = altitude
		_offer_up = up


## Centro de la celda de la rejilla en la que cae una dirección.
static func snap(up: Vector3) -> Vector3:
	var axis := up.abs().max_axis_index()
	var q := up / absf(up[axis])
	for i in 3:
		if i != axis:
			q[i] = (floorf(q[i] * CELLS) + 0.5) / CELLS
	return q.normalized()


## Tangente y bitangente del marco de un eje: [t, b], con b × t = eje (como el plano Y del triplanar).
static func basis_of(axis: Vector3) -> Array[Vector3]:
	var ref := Vector3.ZERO
	ref[axis.abs().min_axis_index()] = 1.0
	var t := (ref - axis * axis.dot(ref)).normalized()
	return [t, t.cross(axis)]


static func _update(up: Vector3) -> void:
	if up.length_squared() < 0.5:
		return
	var candidate := snap(up)
	if candidate == _axis:
		return
	if _axis != Vector3.ZERO and up.angle_to(_axis) <= up.angle_to(candidate) + HYSTERESIS * atan(1.0 / CELLS):
		return
	_axis = candidate
	var tb := basis_of(candidate)
	RenderingServer.global_shader_parameter_set(&"u_ground_frame_t", tb[0])
	RenderingServer.global_shader_parameter_set(&"u_ground_frame_b", tb[1])

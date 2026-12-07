class_name WorkArea extends RefCounted

## La forma de una zona de trabajo de los colonos en el suelo del planeta (en el mundo): un rectángulo
## girado, con su centro, la vertical del planeta allí y su eje largo (x) en el plano; o, con half en
## cero, un círculo de radius (la zona de alrededor de la base, la del campo de la rueda del grupo y las
## de partidas viejas). Las zonas del trono son rectángulos (SettlerZones, ThroneView); SettlerWork.area
## da la de un colono y los oficios la usan para saber qué cae dentro (has) y dónde andar (edge, at).
## En el plano tangente: a ~120 m de lado la curvatura del planeta no se nota.

## Lo más grande y lo más pequeño que se marca de lado (m); el campo del labrador no pasa de
## CropField.SPAN celdas de lado (la tierra arada la pinta Farmland en una textura de ese tamaño).
const MAX_SIDE := 120.0
const MIN_SIDE := 4.0

var center := Vector3.ZERO
var up := Vector3.UP
## El eje de los lados largos (half.x) y el otro (half.y), en el plano, en el mundo.
var x := Vector3.RIGHT
var z := Vector3.BACK
## La mitad de cada lado (m); en cero, un círculo de [radius].
var half := Vector2.ZERO
var radius := 0.0


## La zona con centro [at] (mundo) sobre el planeta de centro [origin], eje [axis] (mundo; se pasa al
## plano, y sin él, uno cualquiera) y la mitad de sus lados [half_size] o, si es cero, círculo de [r] m.
static func make(at: Vector3, origin: Vector3, axis: Vector3, half_size: Vector2, r := 0.0) -> WorkArea:
	var area := WorkArea.new()
	area.center = at
	area.up = (at - origin).normalized()
	var along := axis.slide(area.up)
	if along.length_squared() < 1e-6:
		along = area.up.cross(Vector3.UP if absf(area.up.y) < 0.99 else Vector3.RIGHT)
	area.x = along.normalized()
	area.z = area.x.cross(area.up).normalized()
	area.half = half_size
	area.radius = r if half_size == Vector2.ZERO else half_size.length()
	return area


func is_rect() -> bool:
	return half != Vector2.ZERO


## El radio del círculo que la contiene (m): para las búsquedas por distancia.
func bound() -> float:
	return half.length() if is_rect() else radius


## Lo que hay del centro al borde más cercano (m).
func inner() -> float:
	return minf(half.x, half.y) if is_rect() else radius


## Si [point] (mundo) cae dentro, ensanchada [margin] m por cada lado.
func has(point: Vector3, margin := 0.0) -> bool:
	var d := point - center
	if not is_rect():
		return d.slide(up).length() <= radius + margin
	return absf(d.dot(x)) <= half.x + margin and absf(d.dot(z)) <= half.y + margin


## El punto de [u], [v] (de -1 a 1 a lo largo de x y de z; en el círculo, del cuadrado que lo contiene)
## en el plano del centro (mundo).
func at(u: float, v: float) -> Vector3:
	var h := half if is_rect() else Vector2(radius, radius)
	return center + x * u * h.x + z * v * h.y


## El punto del borde a [t] de la vuelta (0..1, desde la esquina -x -z en el sentido de x), en el plano
## del centro (mundo). En el círculo, a [t] de la vuelta desde x.
func edge(t: float) -> Vector3:
	t = fposmod(t, 1.0)
	if not is_rect():
		return center + x.rotated(up, TAU * t) * radius
	var sides := [half.x * 2.0, half.y * 2.0, half.x * 2.0, half.y * 2.0]
	var run := t * (half.x + half.y) * 4.0
	var corners := [at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)]
	for i in 4:
		if run <= sides[i] or i == 3:
			var from: Vector3 = corners[i]
			var to: Vector3 = corners[(i + 1) % 4]
			return from.lerp(to, clampf(run / sides[i], 0.0, 1.0))
		run -= sides[i]
	return center


## Las cuatro esquinas (mundo, en el plano del centro), en vuelta; en el círculo, sus cuatro puntos
## cardinales.
func corners() -> PackedVector3Array:
	if not is_rect():
		return PackedVector3Array([edge(0.0), edge(0.25), edge(0.5), edge(0.75)])
	return PackedVector3Array([at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)])


## La vuelta del borde en [segments] tramos (mundo, en el plano del centro; el primero se repite al
## final). El rectángulo, con tramos de [step] m como mucho en cada lado.
func outline(segments := 72, step := 4.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not is_rect():
		for i in segments + 1:
			out.append(edge(float(i) / segments))
		return out
	var ring := corners()
	for i in 4:
		var from := ring[i]
		var to := ring[(i + 1) % 4]
		var n := maxi(1, ceili(from.distance_to(to) / step))
		for k in n:
			out.append(from.lerp(to, float(k) / n))
	out.append(ring[0])
	return out


## Los datos de una zona del trono (SettlerZones) en el mundo: [terrain] es el nodo del terreno, cuyo
## marco es el de "at" y "axis", y cuyo origen es el centro del planeta.
static func of_zone(zone: Dictionary, terrain: Node3D) -> WorkArea:
	var xf := terrain.global_transform if terrain != null else Transform3D.IDENTITY
	var half_size: Vector2 = zone.get("half", Vector2.ZERO)
	var axis: Vector3 = zone.get("axis", Vector3.ZERO)
	return make(xf * (zone.at as Vector3), xf.origin, xf.basis * axis, half_size, float(zone.get("radius", 0.0)))

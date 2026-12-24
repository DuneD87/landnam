extends PlacedStructure

## Muebles con uso: el banco largo (dos sitios) y la mesa con sus dos bancos (seis). Los colonos que
## descansan se sientan en ellos antes que en el suelo (SettlerLeisure), mejor junto a un fuego y bajo
## techo. Solo chocan con el jugador, como los bancos de la iglesia: la gente se mete entre ellos sin
## atascarse. Los poblados usan los mismos (SettlementDecor) y la misma colocación (seats_of). Ver
## docs/villagers.md (El descanso).

const GROUP := &"furniture"
const BenchSeat := preload("res://scripts/world/bench_seat.gd")
## A cuánto de la hoguera de la plaza van sus bancos (m).
const PLAZA_RADIUS := 2.7
const Visual := preload("res://scripts/world/furniture_visual.gd")

## Qué es: su item_id (long_bench, long_table). Lo lee PlacedRemover para devolverlo.
@export var item_id: StringName = &"long_bench"

var seats: Array[RowingBench] = []


func _ready() -> void:
	_enroll(GROUP, String(item_id))
	for place in seats_of(item_id):
		var seat := BenchSeat.new()
		seat.name = "Seat%d" % seats.size()
		seat.transform = place[0]
		seat.stand = place[1]
		add_child(seat)
		seats.append(seat)


## Los sitios del mueble [what], en su marco: [pose (quien se sienta mira a -Z), por dónde se llega
## (en el marco del sitio)].
static func seats_of(what: StringName) -> Array:
	match what:
		&"long_bench":
			return [[Transform3D(Basis.IDENTITY, Vector3(-0.42, 0, 0)), Vector3(0, 0.05, -0.6)],
				[Transform3D(Basis.IDENTITY, Vector3(0.42, 0, 0)), Vector3(0, 0.05, -0.6)]]
		&"long_table":
			var out := []
			for side: float in [1.0, -1.0]:
				for x: float in [-0.56, 0.0, 0.56]:
					out.append([Transform3D(Basis(Vector3.UP, 0.0 if side > 0.0 else PI),
						Vector3(x, 0, side * Visual.TABLE_BENCH_Z)), Vector3(0, 0.05, 0.6)])
			return out
	return []


## Las cajas con las que choca el jugador: [tamaño, centro].
static func boxes_of(what: StringName) -> Array:
	if what == &"ale_barrel":
		return [[Vector3(Visual.BARREL.x * 1.8, Visual.BARREL.y, Visual.BARREL.x * 1.8), Vector3.UP * Visual.BARREL.y * 0.5]]
	var bench := Vector3(Visual.BENCH.x * 2.0, Visual.BENCH.y, Visual.BENCH.z * 2.0)
	if what != &"long_table":
		return [[bench, Vector3.UP * bench.y * 0.5]]
	return [[Vector3(Visual.TABLE.x * 2.0, Visual.TABLE.y, Visual.TABLE.z * 2.0), Vector3.UP * Visual.TABLE.y * 0.5],
		[bench, Vector3(0, bench.y * 0.5, Visual.TABLE_BENCH_Z)], [bench, Vector3(0, bench.y * 0.5, -Visual.TABLE_BENCH_Z)]]


## Los bancos de la plaza de un poblado alrededor de su hoguera: sus poses, a la altura de [center] (el
## centro de la plaza, marco del terreno), cada uno de cara a ella.
static func plaza_benches(center: Vector3) -> Array[Transform3D]:
	var up := center.normalized()
	var east := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	var out: Array[Transform3D] = []
	for i in 4:
		var toward := -east.rotated(up, PI * 0.25 + TAU * i / 4.0)
		var at := (center - toward * PLAZA_RADIUS).normalized() * center.length()
		out.append(Transform3D(Basis(toward.cross(up), up, -toward), at))
	return out


## Si alguien está sentado o va a sentarse.
func occupied() -> bool:
	return seats.any(func(s: RowingBench) -> bool: return is_instance_valid(s.occupant))


func removal_problem() -> String:
	return tr("REMOVE_PLACED_OCCUPIED") if occupied() else ""

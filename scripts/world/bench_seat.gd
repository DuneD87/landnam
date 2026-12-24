extends RowingBench

## Un sitio de un banco o de una mesa (Furniture): el colono que descansa se sienta en él como en una
## bancada, con su misma pose. Cuelga de su mueble, que es lo que se planta y se guarda; no es de las
## bancadas de «A los bancos» (no está en su grupo). Quien se sienta mira a su -Z.

const HIPS := Vector3(0.0, 0.46 + 0.13, 0.03)

## Por dónde se llega y dónde se levanta (local): delante, o detrás si delante está la mesa.
var stand := Vector3(0.0, 0.05, -0.6)


func _ready() -> void:
	if entity_id == "":
		entity_id = "bench_seat_%d_%d" % [Time.get_unix_time_from_system(), randi()]


func seat_point() -> Vector3:
	return HIPS


func stand_point() -> Vector3:
	return stand

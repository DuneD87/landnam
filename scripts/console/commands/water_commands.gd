class_name WaterCommands
extends ConsoleCommandGroup

## El agua y el sonido: corriente, estelas, espuma y la mezcla de los ambientes.


func _register() -> void:
	_add("water", "water", "CON_HELP_WATER", _cmd_water)
	_add("audio", "audio [event]", "CON_HELP_AUDIO", _cmd_audio)
	_add("wake", "wake [on|off]", "CON_HELP_WAKE", _cmd_wake)
	_add("spray", "spray [river] [on|off]", "CON_HELP_SPRAY", _cmd_spray)
	_add("drift", "drift [factor]", "CON_HELP_DRIFT", _cmd_drift)


## Los factores que cruzan las camas del agua. Si el agua suena rara, aqui se ve si es cosa de la
## mezcla o de los clips.
func _cmd_water(_args: PackedStringArray) -> String:
	# El planeta del jugador es el que se oye; PlanetaryBody ya mantiene cual es el mas cercano.
	var player := _get_player()
	var loader = player.planet if player != null else null
	var amb: WaterAmbience = loader.water_ambience if loader != null else null
	if amb == null:
		return paint(COLOR_ERR, tr("CON_WATER_NO_BED"))
	var kind := tr("CON_WATER_LAKE" if amb.last_is_lake else "CON_WATER_SEA")
	var out := paint(COLOR_INFO, tr("CON_WATER_TITLE")) + "\n"
	out += "  %-13s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_WATER_STILL"), COLOR_OK, amb.last_gain, kind]
	out += "  %-13s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_WATER_SHORE"), COLOR_OK, amb.last_shore, tr("CON_WATER_SHORE_RANGE")]
	out += "  %-13s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_WATER_STORM"), COLOR_OK, amb.last_storm, tr("CON_WATER_STORM_RANGE")]
	out += "  %-13s [color=%s]%.2f[/color]" % [tr("CON_WATER_RIVER"), COLOR_OK, amb.last_river]
	return out


## Diagnostico del audio. Sin argumento, el estado del pool y la mezcla del clima: si
## dropped_no_voice sube en juego normal el pool se queda corto, y si sube dropped_budget es que
## un evento se esta pidiendo en rafaga y su cooldown lo esta tapando.
func _cmd_audio(args: PackedStringArray) -> String:
	if args.size() >= 1:
		var event_id := StringName(args[0])
		if not AudioManager.has_event(event_id):
			return paint(COLOR_ERR, tr("CON_AUDIO_NO_EVENT") % args[0])
		var player := _get_player()
		if player == null:
			return paint(COLOR_ERR, tr("CON_NO_PLAYER"))
		if AudioManager.play_3d(event_id, player.global_position) == null:
			return paint(COLOR_INFO, tr("CON_AUDIO_DROPPED") % args[0])
		return paint(COLOR_OK, tr("CON_AUDIO_PLAYING") % args[0])

	var out := paint(COLOR_INFO, tr("CON_AUDIO_TITLE")) + "\n"
	for key in AudioManager.get_debug_stats():
		out += "  %s: [color=%s]%s[/color]\n" % [key, COLOR_OK,
			AudioManager.get_debug_stats()[key]]

	var weather := _get_weather()
	var amb: WeatherAmbience = weather.ambience if weather != null else null
	if amb != null:
		var roof := tr("CON_AUDIO_SHELTERED" if amb.last_sheltered else "CON_AUDIO_OPEN_SKY")
		out += paint(COLOR_INFO, tr("CON_AUDIO_WEATHER")) + "\n"
		out += "  %s [color=%s]%.2f[/color]  (%s)\n" % [tr("CON_AUDIO_RAIN"), COLOR_OK, amb.last_rain, roof]
		out += "  %s [color=%s]%.2f[/color]\n" % [tr("CON_AUDIO_WIND"), COLOR_OK, amb.last_wind]
		out += "  blizzard [color=%s]%.2f[/color]  hush [color=%s]%.2f[/color]\n" % [COLOR_OK, amb.last_blizzard,
			COLOR_OK, amb.last_hush]
	return out.strip_edges()


func _cmd_wake(args: PackedStringArray) -> String:
	if not args.is_empty():
		GridManager.wake_enabled = _is_on(args[0])
	return paint(COLOR_OK if GridManager.wake_enabled else COLOR_MUTED, tr("CON_WAKE") % [
		_on_off(GridManager.wake_enabled), GridManager.wake_stat_wakes, GridManager.wake_stat_points])


func _cmd_spray(args: PackedStringArray) -> String:
	if not args.is_empty() and args[0].to_lower() == "river":
		if args.size() > 1:
			OceanSpray.rivers_enabled = _is_on(args[1])
		var active := OceanSpray.rivers_enabled and OceanSpray.enabled
		return paint(COLOR_OK if active else COLOR_MUTED, tr("CON_RIVER_SPRAY") % [
			_on_off(active), OceanSpray.stat_river_particles])
	if not args.is_empty():
		OceanSpray.enabled = _is_on(args[0])
	return paint(COLOR_OK if OceanSpray.enabled else COLOR_MUTED, tr("CON_SPRAY") % [
		_on_off(OceanSpray.enabled), OceanSpray.stat_bursts, OceanSpray.stat_particles])


func _cmd_drift(args: PackedStringArray) -> String:
	if not args.is_empty():
		if not args[0].is_valid_float():
			return _usage("drift [factor >= 0]")
		WaterHeightSampler.drift_scale = maxf(args[0].to_float(), 0.0)
		return paint(COLOR_OK, tr("CON_DRIFT_SET") % WaterHeightSampler.drift_scale)
	return _drift_report()


## Lectura de la corriente tal y como la ven jugador y barco: separa "no llega la fuerza" de "la
## fuerza es minúscula", que a ojo son indistinguibles.
func _drift_report() -> String:
	var out := "[color=%s]drift ×%.2f[/color]\n" % [COLOR_INFO, WaterHeightSampler.drift_scale]
	var player := _get_player()
	if player == null:
		return out + paint(COLOR_ERR, tr("CON_NO_PLAYER"))

	var sampler: WaterHeightSampler = player.water_sampler
	if sampler != null:
		out += "  " + tr("CON_DRIFT_SEA") % [
			sampler.wave_amplitude, sampler.wave_steepness,
			sampler.wave_speed, sampler.wave_base_length] + "\n"
		out += "  " + tr("CON_DRIFT_GATES") % [
			sampler.last_exposure, sampler.last_ocean_weight,
			sampler.last_shore_presence, sampler.last_amp_effective] + "\n"
		out += "  " + tr("CON_DRIFT_CURRENT") % [sampler.last_current_scale,
			WaterHeightSampler.CURRENT_RIVER_FRAC, WaterHeightSampler.CURRENT_COAST_FRAC] + "\n"

	var flow: Vector3 = player._water_flow
	var up := Vector3.UP
	if player.planet != null:
		up = (player.global_position - player.planet.global_position).normalized()
	var flow_tan := flow - up * flow.dot(up)
	out += "  " + tr("CON_DRIFT_PLAYER") % [
		flow.length(), flow_tan.length(), tr("UI_YES" if player.movement.is_swimming else "UI_NO")] + "\n"

	var boat = player._platform_body
	if boat == null or not is_instance_valid(boat):
		return out + paint(COLOR_MUTED, "  " + tr("CON_DRIFT_NO_BOAT"))

	var bw: Vector3 = boat.last_water_flow
	var bv: Vector3 = boat.linear_velocity
	var rel := bv - bw
	var accel := 0.0
	if boat.mass > 0.0:
		accel = rel.length() * boat.linear_drag * boat.last_displaced_mass / boat.mass
	out += "  " + tr("CON_DRIFT_BOAT") % [bw.length(), bv.length(), rel.length()] + "\n"
	out += "  " + tr("CON_DRIFT_MASS") % [boat.mass, boat.last_displaced_mass, accel] + "\n"

	# Velocidad horizontal respecto al agua: la que decide si se emite estela.
	var bup: Vector3 = (boat.global_position - boat.planet_node.global_pos).normalized() \
		if boat.planet_node else Vector3.UP
	var rel_h := (rel - bup * rel.dot(bup)).length()
	out += "  " + tr("CON_DRIFT_WAKE") % [boat.get_wake_points().size(), rel_h, DynamicGridBody.WAKE_MIN_SPEED] + "\n"
	out += "  " + tr("CON_DRIFT_BUOYANCY") % boat.last_wave_samples
	return out

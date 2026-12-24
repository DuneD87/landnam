class_name WorldCommands
extends ConsoleCommandGroup

## El mundo: reloj, sol, estaciones, tiempo y nieve, y lo rápido que crecen los cultivos.

const SEASON_USAGE := "season [spring|summer|autumn|winter|<day>] | season speed <x> | season perf [leaves|cold|meadow|none]"
## Fase local a la que salta cada estación: brotes, pleno verano, pleno color del otoño, pelado.
const SEASON_JUMPS := {"spring": 0.07, "summer": 0.38, "autumn": 0.6, "winter": 0.85}


func _register() -> void:
	_add("time", "time [speed <1-120>]", "CON_HELP_TIME", _cmd_time)
	_add("sun", "sun <azimuth> [elevation] | sun auto <on|off>", "CON_HELP_SUN", _cmd_sun, 1)
	_add("season", SEASON_USAGE, "CON_HELP_SEASON", _cmd_season, 0, _complete_season)
	_add("weather", "weather <event|reset|list>", "CON_HELP_WEATHER", _cmd_weather, 1, _complete_weather)
	_add("snow", "snow [fresh <0-1> | body <0-1>]", "CON_HELP_SNOW", _cmd_snow, 0, _words(["fresh", "body"]))
	_add("farm", "farm [speed <0.1-100>]", "CON_HELP_FARM", _cmd_farm)


func _cmd_time(args: PackedStringArray) -> String:
	if not args.is_empty():
		if args.size() != 2 or args[0] != "speed" or not args[1].is_valid_float():
			return _usage("time [speed <1-120>]")
		var value := args[1].to_float()
		if not is_finite(value) or value < 1.0 or value > WorldTime.MAX_SPEED:
			return _usage("time speed <1-120>")
		WorldTime.set_speed(value)
	return paint(COLOR_INFO, tr("CON_TIME_SPEED") % WorldTime.speed)


func _cmd_sun(args: PackedStringArray) -> String:
	var sun := _get_sun()
	if sun == null:
		return paint(COLOR_ERR, tr("CON_NO_SUN"))
	if args[0].to_lower() == "auto":
		var on := args.size() >= 2 and _is_on(args[1])
		sun.auto_rotate = on
		return paint(COLOR_OK, tr("CON_SUN_AUTO") % _on_off(on))
	if not args[0].is_valid_float():
		return _usage("sun <azimuth 0-360> [elevation 0-90] | sun auto on/off")
	sun.auto_rotate = false
	sun._set_azimuth(args[0].to_float())
	if args.size() >= 2 and args[1].is_valid_float():
		sun._set_elevation(args[1].to_float())
	return paint(COLOR_OK, tr("CON_SUN_PLACED") % [sun.sun_azimuth_deg, sun.sun_elevation_deg])


func _cmd_season(args: PackedStringArray) -> String:
	var sun := _get_sun()
	if sun == null:
		return paint(COLOR_ERR, tr("CON_NO_SUN"))
	var player := _get_player()
	var loader = player.planet if player != null else null
	var local: Vector3 = player.global_position - loader.global_position if loader != null else Vector3.UP
	if not args.is_empty() and args[0].to_lower() == "perf":
		return _season_perf(args)
	if not args.is_empty():
		var arg := args[0].to_lower()
		if arg == "speed":
			if args.size() < 2 or not args[1].is_valid_float():
				return _usage("season speed <x> (1 = normal)")
			sun.season_speed = maxf(args[1].to_float(), 0.0)
		elif SEASON_JUMPS.has(arg):
			# En el sur la misma estación cae medio año más tarde.
			var phase: float = SEASON_JUMPS[arg] - Seasons.local_phase(local, 0.0)
			sun.set_day_of_year(fposmod(phase, 1.0) * sun.year_days())
		elif arg.is_valid_float():
			sun.set_day_of_year(arg.to_float())
		else:
			return _usage(SEASON_USAGE)
		sun._update_sun()
		# Tras un salto de fecha el tiempo se sortea con la estación nueva.
		var weather := _get_weather()
		if arg != "speed" and weather != null and weather.has_method("reroll"):
			weather.reroll()
	var phase: float = sun.year_phase()
	var here := Seasons.local_phase(local, phase)
	var latitude := Seasons.latitude_deg(local)
	var out := paint(COLOR_INFO, tr("CON_SEASON_DATE") % [sun.day_of_year, sun.year_days(), sun.declination_deg(),
		sun.season_speed]) + "\n"
	var season_name := tr("SEASON_" + String(Seasons.KEYS[Seasons.season_index(here)]).to_upper())
	out += "  " + tr("CON_SEASON_HERE") % [absf(latitude), tr("COMPASS_N" if latitude >= 0.0 else "COMPASS_S"),
		paint(COLOR_OK, season_name), Seasons.daylight_hours(latitude, sun.declination_deg()),
		roundi(Seasons.strength(local) * 100.0)]
	return out


## season perf [leaves|cold|meadow|none]: alterna esa parte de la estación como en verano (solo en
## los shaders) para aislar lo que cuesta; none la vuelve a poner entera. Sin parte, dice cuáles están
## apagadas.
func _season_perf(args: PackedStringArray) -> String:
	if args.size() >= 2:
		var part := args[1].to_lower()
		if part == "none":
			Seasons.set_debug_off(0)
		elif Seasons.DEBUG_OFF.has(part):
			Seasons.set_debug_off(Seasons.debug_off ^ int(Seasons.DEBUG_OFF[part]))
		else:
			return _usage("season perf [leaves|cold|meadow|none]")
	var off := PackedStringArray()
	for part: String in Seasons.DEBUG_OFF:
		if Seasons.debug_off & int(Seasons.DEBUG_OFF[part]):
			off.append(part)
	if off.is_empty():
		return paint(COLOR_MUTED, tr("CON_SEASON_FULL"))
	return paint(COLOR_OK, tr("CON_SEASON_AS_SUMMER") % ", ".join(off))


func _complete_season() -> PackedStringArray:
	return PackedStringArray(Seasons.KEYS + ["speed", "perf"])


func _cmd_weather(args: PackedStringArray) -> String:
	var wc := _get_weather()
	if wc == null:
		return paint(COLOR_ERR, tr("CON_NO_WEATHER"))
	var sub := args[0].to_lower()
	if sub == "reset":
		wc.clear_force()
		return paint(COLOR_OK, tr("CON_WEATHER_RELEASED"))
	if sub == "list":
		return "%s %s\n%s %s" % [paint(COLOR_INFO, tr("CON_WEATHER_EVENTS")), " ".join(wc.get_event_names()),
			paint(COLOR_INFO, tr("CON_WEATHER_CURRENT")), wc.get_current_weather_name()]
	if sub not in wc.get_event_names():
		return paint(COLOR_ERR, tr("CON_UNKNOWN_WEATHER") % args[0])
	wc.force_weather(sub)
	return paint(COLOR_OK, tr("CON_WEATHER_FORCED") % sub)


func _complete_weather() -> PackedStringArray:
	var wc := _get_weather()
	var out := PackedStringArray(["reset", "list"])
	if wc != null:
		for e in wc.get_event_names():
			out.append(str(e))
	return out


## Nieve: sin argumentos, cómo va (nieve reciente, la del suelo, la que levanta el viento, el viento y
## la que lleva encima el jugador); fresh fija la nieve reciente (baja la cota) y body la de las personas.
func _cmd_snow(args: PackedStringArray) -> String:
	var wc := _get_weather() as WeatherController
	if wc == null:
		return paint(COLOR_ERR, tr("CON_NO_WEATHER"))
	var people := wc.get_character_snow()
	if args.size() >= 2 and args[0].to_lower() == "fresh":
		wc.set_fresh_snow(float(args[1]))
		return paint(COLOR_OK, tr("CON_SNOW_SET") % wc.get_fresh_snow())
	if args.size() >= 2 and args[0].to_lower() == "body" and people != null:
		people.set_all(float(args[1]))
		return paint(COLOR_OK, tr("CON_SNOW_BODY_SET") % clampf(float(args[1]), 0.0, 1.0))
	var player := _get_player()
	var on_you := people.amount_of(player) if people != null and player != null else 0.0
	return paint(COLOR_INFO, tr("CON_SNOW_STATUS") % [wc.get_fresh_snow(), wc.get_ground_snow(),
		wc.get_drift(), wc.get_wind_speed(), on_you])


## Lo rápido que crecen los cultivos y que pasa todo en el ganado (FarmingRules.growth_speed y
## livestock_speed), solo en esta sesión: no se guarda en data/farming/farming_rules.tres y al reiniciar
## vuelve a lo de allí.
func _cmd_farm(args: PackedStringArray) -> String:
	var rules := FarmingRules.current()
	if not args.is_empty():
		if args.size() != 2 or args[0] != "speed" or not args[1].is_valid_float():
			return _usage("farm [speed <0.1-100>]")
		var value := args[1].to_float()
		if not is_finite(value) or value < 0.1 or value > 100.0:
			return _usage("farm speed <0.1-100>")
		rules.growth_speed = value
		rules.livestock_speed = value
		return paint(COLOR_INFO, tr("CON_FARM_SPEED") % rules.growth_speed)
	# Sin argumentos, también el campo más cercano al jugador (CropField.debug_text).
	var out := paint(COLOR_INFO, tr("CON_FARM_SPEED") % rules.growth_speed)
	var player := _get_player()
	var nearest: CropField = null
	if player != null:
		for node in get_tree().get_nodes_in_group(CropField.GROUP):
			var field := node as CropField
			if field != null and (nearest == null or field.global_position.distance_to(player.global_position)
					< nearest.global_position.distance_to(player.global_position)):
				nearest = field
	var count := get_tree().get_nodes_in_group(CropField.GROUP).size()
	if nearest != null:
		out += "\n" + paint(COLOR_MUTED, tr("CON_FARM_NEAREST") % [count, nearest.debug_text()])
	return out

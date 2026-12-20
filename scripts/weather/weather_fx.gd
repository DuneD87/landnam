class_name WeatherFX
extends Node3D

## Gestiona los efectos de precipitación y su oclusión: un WeatherParticles por efecto más un
## WeatherOcclusionField compartido cuya textura de alturas se pasa cada frame al shader, que
## oculta las gotas bajo techo (no llueve dentro de cuevas, pero sí fuera). Con la lluvia van
## además las salpicaduras (WeatherSplashParticles), la lluvia lejana (WeatherRainCurtain) y los
## globales de shader de RainGlobals: lo que llueve, lo mojado que está el suelo (sube con la
## lluvia y se seca despacio) y la rejilla de techos, que leen el terreno, el agua y las rocas.
## Con la nieve van la nevada lejana (WeatherRainCurtain en modo nieve), la nieve que levanta el viento
## (WeatherDriftParticles), la nieve sobre lo construido (SnowSurfaces) y sobre las personas, con su vaho
## (CharacterSnow).

## Si se desactiva, la precipitación se ve en todas partes (incluidas cuevas).
@export var occlusion_enabled: bool = true

## Brillo de la precipitación en plena noche (0..1); sube a 1 de día.
@export_range(0.0, 1.0, 0.01) var night_brightness: float = 0.06

## Segundos de lluvia fuerte que tarda el suelo en empaparse (con lluvia floja tarda más y se queda
## en menos: la humedad tiende a la raíz de la intensidad).
@export var wet_time: float = 50.0
## Segundos que tarda el suelo empapado en secarse del todo al escampar.
@export var dry_time: float = 300.0

## El WeatherController lo activa para mantener viva la rejilla de oclusión sin precipitación (niebla pura).
var field_force_active: bool = false

var _player: Node3D
var _planet_center: Vector3
var _sun: Node3D
var _effects: Dictionary = {}
var _field: WeatherOcclusionField
var _splash: WeatherSplashParticles
var _curtain: WeatherRainCurtain
var _snow_curtain: WeatherRainCurtain
var _drift: WeatherDriftParticles
var _snow_surfaces: SnowSurfaces
var _character_snow: CharacterSnow
var _submerged: bool = false
var _rain := 0.0
var _wetness := 0.0
var _wet_started := false
var _flash := -1.0


func setup(player: Node3D, planet_center: Vector3, sun: Node3D = null) -> void:
	_player = player
	_planet_center = planet_center
	_sun = sun
	_field = WeatherOcclusionField.new()
	_field.name = "OcclusionField"
	add_child(_field)
	_field.setup(player, planet_center)
	register_effect("rain", WeatherParticlePreset.rain())
	register_effect("snow", WeatherParticlePreset.snow())
	_splash = WeatherSplashParticles.new()
	_splash.name = "FX_rain_splash"
	add_child(_splash)
	_splash.setup(player, planet_center)
	_curtain = WeatherRainCurtain.new()
	_curtain.name = "FX_rain_curtain"
	add_child(_curtain)
	_curtain.setup(planet_center)
	_snow_curtain = WeatherRainCurtain.new()
	_snow_curtain.name = "FX_snow_curtain"
	add_child(_snow_curtain)
	_snow_curtain.setup(planet_center, true)
	_drift = WeatherDriftParticles.new()
	_drift.name = "FX_snow_drift"
	add_child(_drift)
	_drift.setup(player, planet_center)
	_snow_surfaces = SnowSurfaces.new()
	_snow_surfaces.name = "SnowSurfaces"
	add_child(_snow_surfaces)
	_snow_surfaces.setup(planet_center)


## Planeta cuyo mar y ríos no reciben salpicaduras (ver WeatherOcclusionField.water_planet); su clima
## decide la nieve de las personas y su vaho.
func set_water_planet(planet: Planet) -> void:
	if _field != null:
		_field.water_planet = planet
	if _character_snow != null:
		_character_snow.set_planet(planet)


## El controlador del tiempo: la nieve de las personas sale de la nevada que cae.
func set_weather(weather: WeatherController, planet: Planet) -> void:
	if _character_snow == null:
		_character_snow = CharacterSnow.new()
		_character_snow.name = "CharacterSnow"
		add_child(_character_snow)
	_character_snow.setup(weather, _field, _planet_center)
	_character_snow.set_planet(planet)


## Nieve que levanta el viento (0..1) y si puede haber nieve cerca del jugador (enciende la de los
## tejados). Los dos los decide WeatherController con el clima del sitio.
func set_snow_state(drift: float, snow_near: bool) -> void:
	if _drift != null:
		_drift.set_intensity(drift)
	if _snow_surfaces != null:
		_snow_surfaces.set_active(snow_near)


func get_character_snow() -> CharacterSnow:
	return _character_snow


## Registra (o reemplaza) un efecto con su preset.
func register_effect(effect_name: String, preset: WeatherParticlePreset) -> WeatherParticles:
	if _effects.has(effect_name):
		_effects[effect_name].queue_free()
	var fx := WeatherParticles.new()
	fx.name = "FX_" + effect_name
	add_child(fx)
	fx.setup(_player, _planet_center, preset)
	_effects[effect_name] = fx
	return fx


func set_intensity(effect_name: String, value: float) -> void:
	var fx: WeatherParticles = _effects.get(effect_name)
	if fx != null:
		fx.set_intensity(value)
	if effect_name == "snow" and _snow_curtain != null:
		_snow_curtain.set_intensity(value)
	if effect_name != "rain":
		return
	_rain = clampf(value, 0.0, 1.0)
	if not _wet_started:
		# Al cargar en plena lluvia el suelo ya está mojado.
		_wet_started = true
		_wetness = sqrt(_rain)
	if _splash != null:
		_splash.set_intensity(value)
	if _curtain != null:
		_curtain.set_intensity(value)


## Viento en mundo (m/s): inclina la lluvia y la lluvia lejana.
func set_wind(world_velocity: Vector3) -> void:
	for effect_name in _effects:
		_effects[effect_name].set_wind(world_velocity)
	if _curtain != null:
		_curtain.set_wind(world_velocity)
	if _snow_curtain != null:
		_snow_curtain.set_wind(world_velocity)
	if _drift != null:
		_drift.set_wind(world_velocity)


## Destello del rayo (0..~1): enciende gotas, salpicaduras y lluvia lejana.
func set_flash(value: float) -> void:
	if value == _flash:
		return
	_flash = value
	for effect_name in _effects:
		_effects[effect_name].set_flash(value)
	if _splash != null:
		_splash.set_flash(value)
	if _curtain != null:
		_curtain.set_flash(value)
	if _snow_curtain != null:
		_snow_curtain.set_flash(value)
	if _drift != null:
		_drift.set_flash(value)


## Humedad del suelo (0..1) que ven los shaders.
func get_wetness() -> float:
	return _wetness


func _process(delta: float) -> void:
	var dt := delta * maxf(WorldTime.speed, 1.0)
	var target := sqrt(_rain)
	if _wetness < target:
		_wetness = minf(target, _wetness + dt * maxf(_rain, 0.1) / maxf(wet_time, 0.01))
	else:
		_wetness = maxf(target, _wetness - dt / maxf(dry_time, 0.01))
	RainGlobals.set_rain(_rain, _wetness)


func get_effect(effect_name: String) -> WeatherParticles:
	return _effects.get(effect_name)


## Acceso a la rejilla de oclusión (puede ser null antes de setup()).
func get_occlusion_field() -> WeatherOcclusionField:
	return _field


## Con la cámara bajo el agua la precipitación se oculta entera: el quad submarino escribe una
## profundidad adelantada (fuga de atmósfera) contra la que las gotas ganan el test de
## profundidad, así que si no se ocultan aquí se ven cayendo dentro del mar.
func set_submerged(value: bool) -> void:
	if value == _submerged:
		return
	_submerged = value
	DebugStats.report_event(&"clima:sumergir" if value else &"clima:emerger")
	visible = not value
	if _submerged:
		return
	# Oculto, el emisor no simula: al emerger se tira el fotograma congelado.
	for effect_name in _effects:
		_effects[effect_name].respawn()
	if _splash != null:
		_splash.respawn()
	if _drift != null:
		_drift.respawn()


func _physics_process(delta: float) -> void:
	if _submerged:
		return
	# El vaho se ve también sin precipitación: su luz no puede esperar a la rejilla.
	if _character_snow != null:
		_character_snow.set_sun_light(_compute_sun_light())
	# Con el suelo aún mojado la rejilla sigue viva: el terreno la lee para no mojar bajo techo. Con
	# nieve cerca, también: la de los tejados no cae dentro de las casas.
	var snow_needs_field := (_snow_surfaces != null and _snow_surfaces.is_active()) \
		or (_drift != null and _drift.emitting)
	if _field == null or (not _has_active_effect() and not field_force_active and _wetness < 0.01 \
			and not snow_needs_field):
		return

	# Actualiza el campo primero: así player_occluded refleja la posición de este frame, no la anterior.
	var drifting := _drift != null and _drift.emitting
	_field.ground_enabled = (_splash != null and _splash.emitting) or drifting
	var _t0 := Time.get_ticks_usec()
	var committed := _field.update(delta)
	DebugStats.report_cost(&"clima:oclusion", Time.get_ticks_usec() - _t0)

	# Al aire libre la precipitación sigue al jugador; bajo techo nace sobre el claro más cercano
	# (la boca de la cueva), y si no hay ninguno en la rejilla vuelve al jugador: allí la oculta
	# entera el shader, pero el emisor se queda al lado y reaparece en cuanto asoma un claro.
	var anchored := _field.player_occluded and _field.has_open_sky
	var anchor := _field.open_sky_pos
	if not anchored and _player != null and is_instance_valid(_player):
		anchor = _player.global_position
	for effect_name in _effects:
		_effects[effect_name].set_emit_anchor(anchor, anchored)
	if _splash != null:
		_splash.set_emit_anchor(anchor, anchored)
		# Los splashes solo nacen en el disco del emisor: el campo se ahorra el rayo de suelo en
		# el resto de la rejilla, que es ~9 de cada 10 celdas.
		_field.set_ground_region(anchor, _splash.disc_radius)
	if drifting and not (_splash != null and _splash.emitting) and _player != null and is_instance_valid(_player):
		# Los jirones corren alrededor del jugador: el suelo hace falta en la caja y en su recorrido.
		_field.set_ground_region(_player.global_position, _drift.ground_radius())
	var sheltered := _field.player_occluded and not _field.has_open_sky
	if _curtain != null:
		_curtain.set_sheltered(sheltered)
	if _snow_curtain != null:
		_snow_curtain.set_sheltered(sheltered)

	var sun_light := _compute_sun_light()
	for effect_name in _effects:
		var lit_fx: WeatherParticles = _effects[effect_name]
		if lit_fx.emitting:
			lit_fx.set_sun_light(sun_light)
	if _splash != null and _splash.emitting:
		_splash.set_sun_light(sun_light)
	if _curtain != null and _curtain.visible:
		_curtain.set_sun_light(sun_light)
	if _snow_curtain != null and _snow_curtain.visible:
		_snow_curtain.set_sun_light(sun_light)
	if drifting:
		_drift.set_sun_light(sun_light)

	if not committed:
		return
	DebugStats.report_event(&"clima:textura_oclusion")
	var tex := _field.get_height_texture()
	RainGlobals.set_occlusion(tex, _field.center, _field.half_size(), _field.x_axis, _field.z_axis,
		_field.up, _field.span(), _field.probe_below)
	for effect_name in _effects:
		var fx: WeatherParticles = _effects[effect_name]
		if not fx.emitting:
			continue
		fx.set_occlusion(
			_field.center, _field.x_axis, _field.z_axis, _field.up,
			_field.half_size(), _field.span(), _field.probe_below,
			tex, occlusion_enabled)
	if _splash != null and _splash.emitting:
		_splash.set_field(
			_field.center, _field.x_axis, _field.z_axis, _field.up,
			_field.half_size(), _field.span(), _field.probe_below,
			tex, true)
	if drifting:
		_drift.set_field(
			_field.center, _field.x_axis, _field.z_axis, _field.up,
			_field.half_size(), _field.span(), _field.probe_below,
			tex, true)


## Refresca el centro del planeta y reinicia las partículas tras un rebase de origen flotante.
func on_origin_shift(new_center: Vector3) -> void:
	DebugStats.report_event(&"clima:rebase")
	_planet_center = new_center
	# La rejilla publicada está en el marco viejo hasta el próximo barrido.
	RainGlobals.clear_occlusion()
	if _curtain != null:
		_curtain.shift_origin(new_center)
	if _snow_curtain != null:
		_snow_curtain.shift_origin(new_center)
	if _drift != null:
		_drift.shift_origin(new_center)
	if _snow_surfaces != null:
		_snow_surfaces.set_planet_center(new_center)
	if _character_snow != null:
		_character_snow.set_planet_center(new_center)
	if _field != null and _field.has_method("set_planet_center"):
		_field.set_planet_center(new_center)
	for effect_name in _effects:
		_effects[effect_name].shift_origin(new_center)
	if _splash != null:
		if _splash.has_method("shift_origin"):
			_splash.shift_origin(new_center)
		else:
			var was: bool = _splash.emitting
			_splash.restart()
			_splash.emitting = was


func _has_active_effect() -> bool:
	for effect_name in _effects:
		if _effects[effect_name].emitting:
			return true
	return false


## Color de luz que multiplica el albedo de las partículas según día/noche, con tinte cálido en el terminador.
## Con SkyLighting en la escena sale de las mismas luces que el resto (sol, luna, cielo y clima).
func _compute_sun_light() -> Color:
	var sky := get_tree().get_first_node_in_group(SkyLighting.GROUP) as SkyLighting
	if sky != null:
		return sky.get_particle_light()
	if _player == null or not is_instance_valid(_player):
		return Color.WHITE
	var up := _player.global_position - _planet_center
	up = up.normalized() if up.length_squared() > 0.0001 else Vector3.UP

	var sun_dir := Vector3.UP
	if _sun != null and is_instance_valid(_sun):
		sun_dir = _sun.global_transform.basis.z.normalized()

	var sun_dot := up.dot(sun_dir)
	var day := smoothstep(-0.15, 0.15, sun_dot)
	var sunset_f := 1.0 - smoothstep(0.0, 0.3, absf(sun_dot))
	var bright := lerpf(night_brightness, 1.0, day)
	var tint := Color.WHITE.lerp(Color(1.3, 0.9, 0.7), sunset_f)
	return Color(bright * tint.r, bright * tint.g, bright * tint.b)

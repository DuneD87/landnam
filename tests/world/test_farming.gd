extends Node

## El campo sin mundo (CropField): arar, sembrar, regar, crecer, cosechar y guardarse; las reglas duras
## de FarmingRules (helada, sequía) y lo blando por defecto; los cultivos (Crops), sus semillas y
## objetos, las recetas, y las órdenes del Labrador en el trono (SettlerOrders, turno = cultivo).
## Lo que se ve, en juego.
##   godot --headless --path . --audio-driver Dummy res://tests/world/test_farming.tscn

var failures := 0


func _ready() -> void:
	Seasons.enabled = false
	_run()
	print("RESULT: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	_check_crops()
	_check_field()
	_check_rules()
	_check_save()
	_check_orders()


func _field() -> CropField:
	var field := CropField.new()
	add_child(field)
	field.set_process(false)
	return field


func _check_crops() -> void:
	for crop: StringName in Crops.LIST:
		var data := Crops.of(crop)
		check(ItemCatalog.get_item(Crops.seed_of(crop)) != null, "%s se siembra con un objeto que existe" % crop)
		check(Crops.crop_of_seed(Crops.seed_of(crop)) == crop, "%s: la semilla lleva a su cultivo" % crop)
		for entry: Array in data["yield"]:
			check(ItemCatalog.get_item(StringName(entry[0])) != null, "%s da %s, que existe" % [crop, entry[0]])
		check(Crops.look(crop, 0.0)[0] == Crops.SPROUT and Crops.look(crop, 1.0)[0] == data.ripe,
			"%s: un tallito al sembrar, la mata madura al final" % crop)
	var cell := {"y": 0.0, "h": [0.0, 0.2, 0.0, 0.2]}
	check(is_equal_approx(CropField._height_at(cell, 0.5, 0.5), 0.1) and is_equal_approx(CropField._height_at(cell, 0.75, 0.25), 0.2),
		"las matas siguen la cuesta de la celda")
	check(CropField._height_at({"y": 0.3}, 0.1, 0.9) == 0.3, "sin medir, la altura de la celda")
	var last := 0.0
	var smooth := true
	for i in 40:
		var look := Crops.look(Crops.BARLEY, i / 40.0)
		if look[0] == "barley_young" and i > 0 and float(look[1]) < last - 0.001 and last > 0.0 and Crops.look(Crops.BARLEY, (i - 1) / 40.0)[0] == look[0]:
			smooth = false
		last = float(look[1])
	check(smooth and Crops.look(Crops.BARLEY, 0.5)[1] > Crops.look(Crops.BARLEY, 0.3)[1], "la mata crece poco a poco")
	check(Crops.season_factor(Crops.BARLEY, 0.0) == 1.0 and Crops.season_factor(Crops.BARLEY, 1.0) == 0.0,
		"en verano crece, en pleno invierno no")
	for id in [&"barley_flatbread", &"roasted_beans", &"roasted_turnip", &"barley_porridge", &"stew"]:
		var item := ItemCatalog.get_item(id)
		check(item != null and item.icon != null, "%s existe con su icono" % id)
	for path in ["res://data/recipes/stone/campfire/barley_porridge.tres", "res://data/recipes/stone/campfire/stew.tres"]:
		check(load(path) is RecipeData, "receta " + path.get_file())


func _check_field() -> void:
	var field := _field()
	var key := Vector2i(0, 0)
	check(field.till(key, 0.0) and field.empty(key), "arar deja la celda vacía")
	check(not field.till(Vector2i(CropField.SPAN + 2, 0), 0.0), "no se ara fuera de la rejilla del campo")
	check(field.sow(key, Crops.TURNIP) and not field.sow(key, Crops.BEAN), "se siembra una vez")
	field._grow(1.0, 0.0)
	check(float(field.state(key)[1]) == 0.0 and field.thirsty(key), "sin agua no crece, pide agua")
	check(field.water(key) and not field.water(key), "regar una vez basta")
	var days := float(Crops.of(Crops.TURNIP).days)
	for i in int(days * 2.0):
		if field.thirsty(key):
			field.water(key)
		field._grow(0.5, 0.0)
	check(field.ripe(key), "regado, madura en sus días")
	var got := field.harvest(key)
	var turnips := 0
	for entry: Array in got:
		if entry[0] == &"turnip":
			turnips += int(entry[1])
	check(turnips >= 1 and field.empty(key), "la cosecha da nabos y deja la tierra arada")
	field.free()


func _check_rules() -> void:
	var rules := FarmingRules.current()
	var was_drought := rules.drought_kills
	var field := _field()
	var key := Vector2i(1, 1)
	field.till(key, 0.0)
	field.sow(key, Crops.BARLEY)
	field._grow(rules.drought_days * 3.0, 0.0)
	check(field.state(key)[0] == Crops.BARLEY, "por defecto la sequía no mata: se queda esperando")
	rules.drought_kills = true
	field._grow(rules.drought_days + 0.1, 0.0)
	check(field.state(key)[0] == &"", "con drought_kills se seca")
	rules.drought_kills = was_drought
	field.sow(key, Crops.BARLEY)
	field._grow(0.1, 2.0)
	check(field.wetness(key) > 0.0, "la lluvia moja la tierra")
	field.free()


func _check_save() -> void:
	var field := _field()
	field.transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(3, 4, 5))
	field.till(Vector2i(2, 3), 0.25)
	field.sow(Vector2i(2, 3), Crops.FLAX)
	field.water(Vector2i(2, 3))
	field._grow(0.5, 0.0)
	var data := field.get_save_data()
	var back := _field()
	back.restore_save_data(data)
	check(back.transform.origin.is_equal_approx(field.transform.origin), "se guarda dónde está")
	check(back.state(Vector2i(2, 3))[0] == Crops.FLAX \
		and absf(float(back.state(Vector2i(2, 3))[1]) - float(field.state(Vector2i(2, 3))[1])) < 0.001,
		"se guarda lo sembrado y lo crecido")
	field.free()
	back.free()


func _check_orders() -> void:
	for i in Crops.LIST.size():
		var order := SettlerOrders.find(SettlerWork.Job.FARM, i)
		check(not order.is_empty(), "hay orden de Labrador para %s" % Crops.at(i))
	check(SettlerOrders.uses_shift(SettlerWork.Job.FARM), "el Labrador usa el turno para el cultivo")
	check(SettlerWork.JOB_IDS.has(SettlerWork.Job.FARM), "FARM tiene id para guardarse")

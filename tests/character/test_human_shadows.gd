extends Node

## Las sombras que HumanDetail quita y devuelve. Con mallas ya borradas en la lista, algunas en la misma
## dirección de memoria (al rehacer la ropa), restore_shadows no acababa nunca y el juego se colgaba: si
## vuelve a pasar, este test no termina.
##   timeout 60 godot --headless --path . res://tests/character/test_human_shadows.tscn

var failures := 0


func _ready() -> void:
	var model := Node3D.new()
	var shadows := {}
	var addresses_reused := false
	for i in 8:
		var gone := MeshInstance3D.new()
		model.add_child(gone)
		HumanDetail.cut_shadows(model, null, shadows)
		gone.free()
	var steps := 0
	for mesh: Variant in shadows:
		steps += 1
		if steps > shadows.size():
			addresses_reused = true
			break
	if not addresses_reused:
		print("(esta vez la memoria no se ha reutilizado: el caso del cuelgue queda sin probar)")

	var kept := MeshInstance3D.new()
	model.add_child(kept)
	var hair := MeshInstance3D.new()
	hair.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	model.add_child(hair)
	HumanDetail.cut_shadows(model, null, shadows)
	check(kept.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not hair.visible, "se quitan las sombras")
	HumanDetail.restore_shadows(shadows)
	check(kept.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "la malla que sigue recupera la suya")
	check(hair.visible and hair.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		"y la que solo daba sombra, también")
	check(shadows.is_empty(), "y la lista queda vacía")
	model.free()
	print("HUMAN SHADOWS: %d failures" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)

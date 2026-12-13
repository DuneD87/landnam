class_name RidingHUD
extends Control

## El panel de ir a caballo (PlayerRiding), bajo el minimapa como el de navegar: el caballo, a qué aire va y
## a cuánto, su aguante (la barra se pone roja agotado), si no galopa por hambre o sed y las teclas.

const SIZE := Vector2(300, 214)

var horse_name := ""
var gait := 0
var speed := 0.0
var stamina := 1.0
var winded := false
var hungry := false
var swimming := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = SIZE


func _draw() -> void:
	var w := SIZE.x
	var h := SIZE.y
	var outline := PackedVector2Array([Vector2(12, 0), Vector2(w - 12, 0), Vector2(w, 12), Vector2(w, h - 12),
		Vector2(w - 12, h), Vector2(12, h), Vector2(0, h - 12), Vector2(0, 12), Vector2(12, 0)])
	draw_colored_polygon(outline, GameTheme.IRON)
	draw_polyline(outline, GameTheme.BRONZE_LINE, 1.5, true)
	_text(Vector2(0, 32), tr("RIDE_TITLE"), GameTheme.BRONZE, 22, true)
	_text(Vector2(0, 60), horse_name, GameTheme.BONE, 20, true)
	var gaits := ["RIDE_GAIT_STOP", "RIDE_GAIT_WALK", "RIDE_GAIT_TROT", "RIDE_GAIT_GALLOP"]
	var gait_text: String = tr(gaits[clampi(gait, 0, gaits.size() - 1)])
	if swimming:
		gait_text = tr("RIDE_SWIMMING")
	_text(Vector2(22, 96), gait_text, GameTheme.BONE, 21)
	var speed_text := tr("RIDE_SPEED") % speed
	var font := GameTheme.body_font()
	_text(Vector2(w - 22 - font.get_string_size(speed_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x, 96), speed_text,
		GameTheme.MUTED, 20)
	_text(Vector2(22, 128), tr("RIDE_STAMINA"), GameTheme.MUTED, 18)
	var bar := Rect2(120, 117, w - 142, 8)
	draw_rect(bar, GameTheme.LEATHER_LIGHT)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(stamina, 0.0, 1.0), bar.size.y)),
		GameTheme.BLOOD if winded else GameTheme.BRONZE)
	var status := ""
	if winded:
		status = tr("RIDE_WINDED")
	elif hungry:
		status = tr("RIDE_HUNGRY")
	if status != "":
		_text(Vector2(0, 158), status, GameTheme.MUTED, 18, true)
	_text(Vector2(0, h - 18), tr("RIDE_CONTROLS") % [SailingHUD._key(&"Sprint"), SailingHUD._key(&"walk_toggle"),
		SailingHUD._key(&"action")], GameTheme.MUTED, 17, true)


func _text(at: Vector2, text: String, color: Color, font_size: int, centered := false) -> void:
	var font := GameTheme.body_font()
	if centered:
		at.x = (SIZE.x - font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x) * 0.5
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

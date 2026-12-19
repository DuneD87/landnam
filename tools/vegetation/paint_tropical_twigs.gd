extends SceneTree

## Pinta las texturas de ramita de los árboles de la jungla (perennes, sin foto de partida):
##   twig_kapok.png     ceiba: hojas palmeadas de 5-7 folíolos lanceolados en el extremo de
##                      peciolos largos, agrupadas en la punta de las ramillas; verde vivo.
##   twig_mahogany.png  caoba (dosel): hojas pinnadas de 4-6 pares de folíolos ovados y
##                      asimétricos, brillantes y de un verde oscuro.
##   twig_cecropia.png  yarumo: ramilla gruesa y clara que acaba en una roseta de hojas
##                      peltadas enormes, de 8-10 lóbulos en estrella, colgando de peciolos
##                      largos; haz verde oscuro y envés blanco plateado (se ve en las que cuelgan).
## Mismo encuadre que las demás (tallo abajo en el centro, abanico hacia arriba), pero con la
## tarjeta más llena: la copa de la selva es una masa cerrada. Después hay que rellenar el color
## de las zonas transparentes: python3 tools/vegetation/fill_transparent_color.py (docs/trees.md).
##   godot --path . -s res://tools/vegetation/paint_tropical_twigs.gd [-- --only=kapok]

const SIZE := 2048
const OUT_DIR := "res://textures/planet/vegetation/tree/twigs/"


class Painter extends Node2D:
	var kind := "kapok"
	var rng := RandomNumberGenerator.new()

	func _draw() -> void:
		rng.seed = {"kapok": 5309, "mahogany": 8821, "cecropia": 4127}[kind]
		if kind == "kapok":
			_kapok()
		elif kind == "cecropia":
			_cecropia()
		else:
			_mahogany()

	## Ramillas en abanico desde la base; en la punta de cada una, un ramo de hojas palmeadas.
	func _kapok() -> void:
		var wood := Color(0.36, 0.33, 0.27)
		var base := Vector2(SIZE * 0.5, SIZE * 0.99)
		var fork := Vector2(SIZE * 0.5, SIZE * 0.66)
		_stroke(base, base.lerp(fork, 0.5), fork, 20.0, 14.0, wood)
		var palette := [Color(0.33, 0.52, 0.17), Color(0.28, 0.47, 0.15), Color(0.38, 0.57, 0.2),
			Color(0.25, 0.42, 0.14), Color(0.35, 0.5, 0.18)]
		var shoots := 6
		var specs: Array[Array] = []
		for i in shoots:
			var angle := deg_to_rad(lerpf(-60.0, 60.0, float(i) / (shoots - 1)) + rng.randf_range(-7.0, 7.0))
			var dir := Vector2(sin(angle), -cos(angle))
			var length := SIZE * rng.randf_range(0.2, 0.27)
			var end := fork + dir * length
			var ctrl := fork.lerp(end, 0.5) - dir.orthogonal() * signf(angle) * length * 0.1
			_stroke(fork, ctrl, end, 11.0, 6.0, wood.lightened(0.05))
			specs.append([fork, ctrl, end])
		# Hojas de atrás (más oscuras) primero; las de delante tapan los peciolos. Un ramo en la
		# punta de cada ramilla y alguna hoja suelta a lo largo.
		for layer in 2:
			for spec in specs:
				var leaves := 5 if layer == 0 else 3
				for k in leaves:
					var t := 1.0 if k < 3 else rng.randf_range(0.45, 0.8)
					var at := _bezier(spec[0], spec[1], spec[2], t)
					var axis: Vector2 = (spec[2] - spec[0]).normalized()
					var dir := axis.rotated(deg_to_rad(rng.randf_range(-75.0, 75.0)))
					dir = (dir + Vector2(0, -0.3)).normalized()
					var hub := at + dir * rng.randf_range(70.0, 130.0)
					draw_line(at, hub, Color(0.42, 0.45, 0.22), 4.0, true)
					var color: Color = palette[rng.randi() % palette.size()]
					color = color.darkened(0.12 if layer == 0 else 0.0).lightened(rng.randf_range(-0.05, 0.05))
					var leaflets := rng.randi_range(5, 7)
					var fan := deg_to_rad(rng.randf_range(220.0, 280.0))
					var heading := dir.angle() + rng.randf_range(-0.25, 0.25)
					for n in leaflets:
						var a := heading - fan * 0.5 + fan * (n + 0.5) / leaflets
						var middle := 1.0 - absf(float(n) - (leaflets - 1) * 0.5) / leaflets
						var size := rng.randf_range(230.0, 300.0) * lerpf(0.65, 1.08, middle)
						_leaflet(hub, Vector2.from_angle(a), size, 0.27, 0.0, color.lightened(rng.randf_range(-0.04, 0.04)))

	## Roseta en la punta de una ramilla gruesa: las hojas de atrás miran hacia arriba (haz
	## oscuro) y las de delante cuelgan y enseñan el envés plateado. Cada hoja se dibuja en su
	## plano y se aplasta en una dirección (escorzo), así no todas son estrellas de frente.
	func _cecropia() -> void:
		var wood := Color(0.6, 0.58, 0.5)
		var base := Vector2(SIZE * 0.5, SIZE * 0.99)
		var hub := Vector2(SIZE * 0.5, SIZE * 0.56)
		_stroke(base, base.lerp(hub, 0.5) + Vector2(SIZE * 0.03, 0), hub, 30.0, 22.0, wood)
		var upper := [Color(0.16, 0.3, 0.1), Color(0.19, 0.34, 0.12), Color(0.14, 0.27, 0.09)]
		var under := [Color(0.62, 0.66, 0.56), Color(0.56, 0.61, 0.5), Color(0.68, 0.7, 0.62)]
		# [ángulo del peciolo respecto a la vertical, largo, radio de la hoja, escorzo, envés]
		var leaves: Array[Array] = []
		for i in 6:
			var angle := lerpf(-130.0, 130.0, float(i) / 5.0) + rng.randf_range(-12.0, 12.0)
			leaves.append([angle, rng.randf_range(400.0, 500.0), rng.randf_range(430.0, 520.0),
				rng.randf_range(0.45, 0.8), absf(angle) > 85.0])
		for i in 3:
			var angle := rng.randf_range(-45.0, 45.0)
			leaves.append([angle, rng.randf_range(280.0, 380.0), rng.randf_range(400.0, 480.0),
				rng.randf_range(0.7, 1.0), false])
		# Las que cuelgan (envés) detrás, luego las de los lados y las de arriba delante.
		leaves.sort_custom(func(a, b): return absf(a[0]) > absf(b[0]))
		for leaf in leaves:
			var dir := Vector2.from_angle(deg_to_rad(leaf[0] - 90.0))
			var center: Vector2 = hub + dir * leaf[1]
			draw_line(hub, center, wood.lightened(0.1), 7.0, true)
			var palette: Array = under if leaf[4] else upper
			var color: Color = palette[rng.randi() % palette.size()]
			_peltate(center, leaf[2], leaf[3], dir.angle(), color, leaf[4])
		# Espigas de flores (dedos amarillentos) junto a la yema.
		for i in 4:
			var d := Vector2.from_angle(deg_to_rad(rng.randf_range(-150.0, -30.0)))
			_stroke(hub, hub + d * 70.0, hub + d * rng.randf_range(150.0, 210.0), 9.0, 6.0, Color(0.62, 0.6, 0.32))
		# Yema terminal, un cuerno rojizo.
		_stroke(hub, hub + Vector2(0, -60), hub + Vector2(12, -130), 16.0, 3.0, Color(0.5, 0.3, 0.22))

	## Hoja peltada: lóbulos estrechos de punta roma que salen de un centro común. squash: escorzo
	## (1 de frente). angle: hacia dónde apunta el eje aplastado.
	func _peltate(center: Vector2, radius: float, squash: float, angle: float, color: Color, underside: bool) -> void:
		draw_set_transform_matrix(Transform2D(angle, Vector2(1.0, squash), 0.0, center))
		var lobes := rng.randi_range(8, 10)
		var turn := rng.randf_range(0.0, TAU)
		for n in lobes:
			var a := turn + TAU * (n + rng.randf_range(-0.12, 0.12)) / lobes
			var length := radius * rng.randf_range(0.78, 1.0)
			var shade := color.lightened(rng.randf_range(-0.05, 0.06))
			if not underside and sin(a) < 0.0:
				shade = shade.darkened(0.1)
			_lobe(Vector2.ZERO, Vector2.from_angle(a), length, shade, underside)
		draw_circle(Vector2.ZERO, radius * 0.07, color.darkened(0.2) if not underside else color.darkened(0.1))
		draw_set_transform_matrix(Transform2D.IDENTITY)

	## Lóbulo oblongo: estrecho en el centro de la hoja, ancho hacia el 65 % y punta redondeada;
	## nervio central claro (en el envés, más marcado) y nervios laterales finos.
	func _lobe(root: Vector2, dir: Vector2, length: float, color: Color, underside: bool) -> void:
		var across := dir.orthogonal()
		var steps := 14
		var width := length * 0.3
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		for i in range(steps + 1):
			var t := float(i) / steps
			var profile := sqrt(maxf(0.0, sin(PI * pow(t, 1.5)))) * (0.35 + 0.65 * smoothstep(0.0, 0.55, t))
			var p := root + dir * length * (0.08 + 0.92 * t)
			left.append(p + across * width * 0.5 * profile)
			right.append(p - across * width * 0.5 * profile)
		var outline := PackedVector2Array()
		outline.append_array(left)
		for i in range(right.size() - 1, -1, -1):
			outline.append(right[i])
		draw_polygon(outline, PackedColorArray([color]))
		var edge := color.darkened(0.25)
		draw_polyline(outline + PackedVector2Array([outline[0]]), edge, 1.5, true)
		var rib := color.lightened(0.25) if underside else color.lightened(0.12)
		draw_line(root + dir * length * 0.08, root + dir * length * 0.96, rib, maxf(2.0, length * 0.014), true)
		for v in 6:
			var t := 0.25 + v * 0.12
			var o := root + dir * length * t
			for s in [-1.0, 1.0]:
				draw_line(o, o + (dir * 0.5 + across * s).normalized() * width * 0.42, rib.darkened(0.08), 1.2, true)

	## Hojas pinnadas que salen alternas de una ramilla central y de dos laterales.
	func _mahogany() -> void:
		var wood := Color(0.38, 0.27, 0.2)
		var base := Vector2(SIZE * 0.5, SIZE * 0.99)
		var top := Vector2(SIZE * 0.5, SIZE * 0.28)
		var axes: Array[Array] = []
		axes.append([base, base.lerp(top, 0.5) + Vector2(SIZE * 0.02, 0), top])
		for side in [-1.0, 1.0]:
			var start := base.lerp(top, 0.3)
			var end := start + Vector2(side * SIZE * 0.3, -SIZE * 0.42)
			axes.append([start, start.lerp(end, 0.5) + Vector2(-side * SIZE * 0.05, 0), end])
		for spec in axes:
			_stroke(spec[0], spec[1], spec[2], 16.0, 7.0, wood)
		var palette := [Color(0.16, 0.33, 0.1), Color(0.19, 0.37, 0.12), Color(0.14, 0.29, 0.09),
			Color(0.22, 0.4, 0.13)]
		for layer in 2:
			for spec in axes:
				var count := 4 if layer == 0 else 3
				for k in count:
					var t := 0.25 + 0.75 * (k + rng.randf_range(0.0, 0.6)) / count
					var p := _bezier(spec[0], spec[1], spec[2], minf(t, 1.0))
					var tangent := (_bezier(spec[0], spec[1], spec[2], minf(t + 0.01, 1.0)) - p).normalized()
					var side := -1.0 if (k + layer) % 2 == 0 else 1.0
					var dir := tangent.rotated(side * deg_to_rad(rng.randf_range(30.0, 62.0)))
					dir = (dir + Vector2(0, -0.15)).normalized()
					var color: Color = palette[rng.randi() % palette.size()]
					color = color.darkened(0.1 if layer == 0 else 0.0)
					_pinnate(p, dir, rng.randf_range(420.0, 560.0), color)
		# Hojas de la punta de cada eje.
		for spec in axes:
			var tangent: Vector2 = (spec[2] - spec[1]).normalized()
			_pinnate(spec[2], tangent, rng.randf_range(380.0, 460.0), palette[1])

	## Raquis algo curvado con pares de folíolos casi opuestos y uno terminal.
	func _pinnate(root: Vector2, dir: Vector2, length: float, color: Color) -> void:
		var bend := dir.orthogonal() * length * rng.randf_range(-0.12, 0.12)
		var end := root + dir * length
		var ctrl := root.lerp(end, 0.5) + bend
		_stroke(root, ctrl, end, 5.0, 2.5, Color(0.36, 0.34, 0.18))
		var pairs := rng.randi_range(4, 6)
		for i in pairs:
			var t := 0.22 + 0.72 * float(i) / pairs
			var p := _bezier(root, ctrl, end, t)
			var tangent := (_bezier(root, ctrl, end, minf(t + 0.02, 1.0)) - p).normalized()
			for side in [-1.0, 1.0]:
				var a := tangent.rotated(side * deg_to_rad(rng.randf_range(50.0, 68.0)))
				var size := length * rng.randf_range(0.3, 0.36) * lerpf(1.0, 0.8, t)
				_leaflet(p + tangent * side * 4.0, a, size, 0.36, side * 0.12,
					color.lightened(rng.randf_range(-0.04, 0.05)))
		var tangent_end := (end - _bezier(root, ctrl, end, 0.97)).normalized()
		_leaflet(end, tangent_end, length * 0.3, 0.34, 0.0, color)

	## Folíolo elíptico con punta acuminada. width: ancho / largo. skew: asimetría de la base
	## (la caoba los tiene oblicuos). Haz con brillo en la mitad que mira a la luz y nervio central.
	func _leaflet(root: Vector2, dir: Vector2, size: float, width: float, skew: float, color: Color) -> void:
		var across := dir.orthogonal()
		var steps := 12
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		for i in range(steps + 1):
			var t := float(i) / steps
			# Ancho máximo hacia el 40 %, punta estirada (acuminada) y base en cuña.
			var profile := pow(sin(PI * pow(t, 0.75)), 1.25) * (1.0 - 0.25 * t * t)
			var half := size * width * 0.5 * profile
			var p := root + dir * size * t
			left.append(p + across * half * (1.0 + skew * (1.0 - t)))
			right.append(p - across * half * (1.0 - skew * (1.0 - t)))
		var outline := PackedVector2Array()
		outline.append_array(left)
		for i in range(right.size() - 2, 0, -1):
			outline.append(right[i])
		var lit := color.lightened(0.1)
		var shade := color.darkened(0.06)
		var half_colors := PackedColorArray()
		for i in outline.size():
			half_colors.append(lit if i <= steps else shade)
		draw_polygon(outline, half_colors)
		# Brillo de la cutícula: una banda clara a lo largo de la mitad iluminada.
		var gloss := PackedVector2Array()
		for i in range(2, steps - 1):
			var t := float(i) / steps
			var mid := root + dir * size * t
			gloss.append(mid + (left[i] - mid) * 0.45)
		for i in range(gloss.size() - 1):
			draw_line(gloss[i], gloss[i + 1], color.lightened(0.22), maxf(2.0, size * width * 0.06), true)
		draw_polyline(outline + PackedVector2Array([outline[0]]), color.darkened(0.3), 1.5, true)
		draw_line(root, root + dir * size * 0.94, color.darkened(0.25), maxf(1.5, size * 0.012), true)
		for v in 5:
			var t := 0.2 + v * 0.14
			var o := root + dir * size * t
			for s in [-1.0, 1.0]:
				var reach := size * width * 0.42 * pow(sin(PI * pow(t, 0.75)), 1.25)
				draw_line(o, o + (dir * 0.7 + across * s).normalized() * reach, color.darkened(0.16), 1.0, true)

	func _stroke(a: Vector2, c: Vector2, b: Vector2, w0: float, w1: float, color: Color) -> void:
		var prev := a
		for s in range(1, 21):
			var t := float(s) / 20.0
			var p := _bezier(a, c, b, t)
			draw_line(prev, p, color.lightened(t * 0.1), lerpf(w0, w1, t), true)
			prev = p

	func _bezier(a: Vector2, c: Vector2, b: Vector2, t: float) -> Vector2:
		return a.lerp(c, t).lerp(c.lerp(b, t), t)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var kinds := ["kapok", "mahogany", "cecropia"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			kinds = Array(arg.substr(7).split(","))
	for kind in kinds:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(SIZE, SIZE)
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		root.add_child(viewport)
		var painter := Painter.new()
		painter.kind = kind
		viewport.add_child(painter)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var path := OUT_DIR + "twig_%s.png" % kind
		image.save_png(path)
		print("TWIG ", path)
		viewport.queue_free()
	quit()

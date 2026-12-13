extends SceneTree

## Relieve de pinceladas para las copas lejanas. Se genera una vez para todas
## las especies con godot --headless --path . -s res://tools/vegetation/paint_tree_clusters.gd
const SIZE := 256
const OUTPUT := "res://textures/planet/vegetation/tree/impostors/leaf_clusters.res"

var _rng := RandomNumberGenerator.new()
var _image := Image.create(SIZE, SIZE, false, Image.FORMAT_R8)


func _initialize() -> void:
	_rng.seed = 31817
	_image.fill(Color(0.5, 0.0, 0.0))
	# Los abanicos pequeños rompen las masas grandes. Cada uno comparte
	# un valor de sombra y tiene varias puntas que recogen la luz.
	for layer in 2:
		for i in [125, 265][layer]:
			var base := Vector2(_rng.randf(), _rng.randf()) * SIZE
			var axis := _rng.randf_range(-0.9, 0.9)
			var value := _rng.randf_range(0.14, 0.68)
			var length := _rng.randf_range(20.0, 32.0) * (1.0 if layer == 0 else 0.48)
			for j in 5:
				var angle := axis + (j - 2) * 0.53 + _rng.randf_range(-0.14, 0.14)
				var reach := length * _rng.randf_range(0.68, 1.15)
				_stroke(base, Vector2.UP.rotated(angle), reach, value + _rng.randf_range(-0.1, 0.1))
	_image.generate_mipmaps()
	var err := ResourceSaver.save(ImageTexture.create_from_image(_image), OUTPUT, ResourceSaver.FLAG_COMPRESS)
	quit(err)


## Pincel de dos caras con punta asimétrica. Envolver cada trazo evita costuras.
func _stroke(base: Vector2, axis: Vector2, length: float, value: float) -> void:
	var across := axis.orthogonal()
	var width := length * 0.23
	var end := base + axis * length
	var low := Vector2i((base.min(end) - Vector2.ONE * width).floor())
	var high := Vector2i((base.max(end) + Vector2.ONE * width).ceil())
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var p := Vector2(x, y) - base
			var t := p.dot(axis) / length
			var side := p.dot(across) / width + 0.3 * (t - 0.5)
			if absf(side) > minf(0.22 + 1.4 * t, 2.8 * (1.0 - t)) or t < 0.0:
				continue
			var tone := value + (0.18 if side > 0.0 else -0.02) + (0.14 if t > 0.72 else 0.0)
			_image.set_pixel(posmod(x, SIZE), posmod(y, SIZE), Color(clampf(tone, 0.0, 1.0), 0.0, 0.0))

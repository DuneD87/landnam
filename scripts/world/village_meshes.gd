extends RefCounted

## Adornos del poblado. SettlementDecor comparte una malla por modelo.
const C := preload("res://scripts/items/prop_carpentry.gd")
const IRON := WeaponMeshes.IRON
const TIMBER := WeaponMeshes.WOOD
const ROPE := WeaponMeshes.CORD
const BRASS := WeaponMeshes.BRONZE


static func barrel(b: ProcMesh.Builder, size: Vector2) -> void:
	var wood := b.st(TIMBER)
	var iron := b.st(IRON)
	var profile: Array[Vector2] = []
	for i in 9:
		var t := i / 8.0
		profile.append(Vector2(size.x * (0.84 + 0.16 * sin(t * PI)), size.y * t))
	C.staves(wood, profile, 18, 0.024)
	# Tapa encajada en el rebaje, con tapón a un lado.
	for i in range(-4, 5):
		var z := i * 0.05
		var half := sqrt(0.236 ** 2 - z * z)
		for y: float in [0.024, size.y - 0.041]:
			C.beam(wood, Vector3(-half, y, z), Vector3(half, y, z), 0.032, 0.049, C.OAK)
	C.rod(b.st(C.TURNED), Vector3(0.113, size.y - 0.034, 0.05), Vector3(0.113, size.y - 0.011, 0.05), 0.034, 0.032)
	for t: float in [0.067, 0.27, 0.73, 0.933]:
		var y := size.y * t
		var r := size.x * (0.84 + 0.16 * sin(t * PI)) + 0.007
		var dr := 0.004 * cos(t * PI)
		# Aro hueco, sin tapas que atraviesen el barril.
		var rings := []
		for p in [Vector2(r - dr - 0.012, y - 0.024), Vector2(r - dr, y - 0.021),
				Vector2(r + dr, y + 0.021), Vector2(r + dr - 0.012, y + 0.024)]:
			var ring := PackedVector3Array()
			for i in 36:
				var a := TAU * i / 36
				ring.append(Vector3(sin(a) * p.x, p.y, cos(a) * p.x))
			rings.append(ring)
		ProcMesh.loft(iron, rings, false, false)
		for j in 9:
			var a := TAU * j / 9
			var axis := Vector3(sin(a), 0, cos(a))
			C.rod(b.st(BRASS), Vector3.UP * y + axis * (r - 0.006), Vector3.UP * y + axis * (r + 0.006), 0.011, 0.007)


static func sack(b: ProcMesh.Builder, size: Vector2) -> void:
	var cloth := b.st(C.CLOTH)
	var cord := b.st(ROPE)
	var profile := [Vector2(0.69, 0), Vector2(0.95, 0.06), Vector2(1, 0.26), Vector2(0.99, 0.54),
		Vector2(0.94, 0.6), Vector2(0.95, 0.64), Vector2(0.72, 0.74), Vector2(0.27, 0.845),
		Vector2(0.24, 0.89), Vector2(0.41, 0.99), Vector2(0.34, 0.987), Vector2(0.16, 0.86)]
	var seam := PackedVector3Array()
	var cap := PackedVector3Array()
	const N := 36
	for j in profile.size():
		var p: Vector2 = profile[j]
		cap.clear()
		for k in N + 1:
			var a := TAU * k / N
			var fold := sin(9 * a + p.y * 1.3) * (0.024 + p.y ** 5 * 0.15) + 0.041 * sin(5 * a + 1)
			var r := size.x * p.x * (1 + fold)
			var y := p.y * size.y + sin(3 * a + j * 0.3) * p.y * 0.011
			var v := Vector3(r * sin(a) - 0.035 * p.y, y, r * cos(a) * 0.9)
			if k == 0 and j < 8:
				seam.append(v)
			if k < N:
				cap.append(v)
			var stripe := k in [3, 33]
			cloth.set_color(Color("8f3227") if stripe or j > 9 else Color("cda573").darkened(-fold))
			var idx := ProcMesh.vertex_count(cloth)
			ProcMesh.emit(cloth, Vector2(0.012 + absf((k % 6) - 3.0) * 0.031, p.y), v)
			if k > 0 and j > 0:
				for offset in [-N-2, -N-1, 0, -N-2, 0, -1]:
					cloth.add_index(idx + offset)
		if j == 0 or j == profile.size() - 1:
			var start := ProcMesh.vertex_count(cloth)
			cloth.set_color(Color("684128"))
			for pt in cap:
				ProcMesh.emit(cloth, Vector2(0.068 + pt.x * 0.16, pt.z), pt)
			for k in range(1, N - 1):
				ProcMesh._tri(cloth, start, start + k, start + k + 1, j == 0)
	C.cord(cord, seam, 0.004, Vector3.RIGHT)
	var neck := Vector3(-0.031, size.y * 0.865, 0)
	for i in 3:
		C.loop(cord, neck + Vector3.UP * (i - 1) * 0.012, Vector3.RIGHT * 0.066, Vector3.BACK * 0.059, 0.009)
	for side: float in [-1, 1]:
		C.cord(cord, [neck + Vector3(0, 0, 0.057), neck + Vector3(side * 0.045, -0.024, 0.094),
			neck + Vector3(side * 0.066, -0.069, 0.172), neck + Vector3(side * 0.075, -0.123, 0.212)], 0.008, Vector3.RIGHT)


static func anvil(b: ProcMesh.Builder) -> void:
	var iron := b.st(IRON)
	var stump := b.st(C.TURNED)
	ProcMesh.lathe(stump, [Vector2(0.237, 0), Vector2(0.21, 0.075), Vector2(0.195, 0.38),
		Vector2(0.207, 0.425), Vector2(0.19, 0.44)], 14)
	for y in [0.087, 0.363]:
		ProcMesh.lathe(iron, [Vector2(0.213, y - 0.018), Vector2(0.217, y - 0.013),
			Vector2(0.213, y + 0.015), Vector2(0.208, y + 0.019)], 16)
	# Pie, cintura y tabla de trabajo forjados en una pieza.
	var rings := []
	ProcMesh.set_flat(iron, true)
	for p in [Vector3(0.15, 0.432, 0.112), Vector3(0.162, 0.45, 0.117), Vector3(0.15, 0.474, 0.111),
			Vector3(0.082, 0.535, 0.068), Vector3(0.075, 0.586, 0.065), Vector3(0.14, 0.658, 0.092),
			Vector3(0.184, 0.692, 0.1), Vector3(0.184, 0.738, 0.1), Vector3(0.177, 0.75, 0.093)]:
		var ring := PackedVector3Array()
		for q in C.section(p.x, p.z, 0.017):
			ring.append(Vector3(q.x - (0.03 if p.y > 0.68 else 0.0), p.y, -q.y))
		rings.append(ring)
	ProcMesh.loft(iron, rings)
	ProcMesh.set_flat(iron, false)
	ProcMesh.tube(iron, [Vector3(0.113, 0.677, 0), Vector3(0.184, 0.691, 0),
		Vector3(0.251, 0.71, 0), Vector3(0.33, 0.734, 0)],
		[Vector2(0.071, 0.09), Vector2(0.052, 0.073), Vector2(0.034, 0.047), Vector2.ONE * 0.007],
		12, Vector3.UP, true, true)
	for s: float in [-1, 1]:
		for t: float in [-1, 1]:
			var p := Vector3(s * 0.11, 0.462, t * 0.082)
			C.rod(b.st(BRASS), p, p + Vector3.UP * 0.028, 0.018, 0.015)


static func rack(b: ProcMesh.Builder, fish: bool) -> void:
	var wood := b.st(TIMBER)
	var rope := b.st(ROPE)
	if fish:
		for side: float in [-1, 1]:
			var x := side * 0.89
			for s: float in [-1, 1]:
				C.beam(wood, Vector3(x + s * 0.034, 0, s * 0.35), Vector3(x + s * 0.034, 1.64, -s * 0.042),
					0.07, 0.073, C.WALNUT)
			C.beam(wood, Vector3(x, 0.28, -0.317), Vector3(x, 0.28, 0.317), 0.062, 0.068, C.OAK)
			C.lash(rope, Vector3(x, 1.48, 0), 0.085)
		C.beam(wood, Vector3(-1.04, 1.49, 0), Vector3(1.04, 1.49, 0), 0.082, 0.087, C.OAK)
		for k in 7:
			var x := -0.75 + k * 0.25
			C.loop(rope, Vector3(x, 1.49, 0), Vector3.UP * 0.055, Vector3.BACK * 0.056, 0.009)
			C.cord(b.st(IRON), [Vector3(x, 1.448, 0), Vector3(x, 1.39, 0), Vector3(x, 1.348, 0.025),
				Vector3(x, 1.325, 0), Vector3(x, 1.34, -0.029), Vector3(x, 1.368, -0.024)], 0.007, Vector3.RIGHT)
		return
	for side: float in [-1, 1]:
		var x := side * 0.65
		C.beam(wood, Vector3(x, 0, 0), Vector3(x, 1.755, 0), 0.092, 0.079, C.WALNUT)
		C.beam(wood, Vector3(x, 0.039, -0.19), Vector3(x, 0.039, 0.19), 0.078, 0.1, C.OAK)
	for y in [0.25, 1.6]:
		C.beam(wood, Vector3(-0.75, y, 0.018), Vector3(0.75, y, 0.018), 0.076, 0.064, C.OAK)
		for x in [-0.65, 0.65]:
			C.lash(rope, Vector3(x, y, 0.012), 0.067)
	# Piel tensada con un borde desigual. Los tirantes salen del contorno real.
	var fur := b.st(C.FUR)
	var center := Vector3(0, 0.925, 0.04)
	var edge := PackedVector3Array()
	for i in 64:
		var a := TAU * i / 64
		var r := 0.83 + 0.32 * sin(2 * a) ** 6 + 0.04 * sin(13 * a) + 0.06 * cos(4 * a)
		var p := center + Vector3(0.54 * cos(a) * r, 0.635 * sin(a) * r, 0.02 * sin(5 * a))
		edge.append(p)
		if i % 4 == 0:
			var anchor := center + (p - center) / maxf(absf(p.x) / 0.65, absf(p.y - center.y) / 0.675)
			anchor.z = 0.027
			C.rod(rope, anchor, p.lerp(center, 0.04), 0.007, 0.009)
	for i in 64:
		var start := ProcMesh.vertex_count(fur)
		for p in [center, edge[i], edge[(i + 1) % 64]]:
			var d: Vector3 = p - center
			fur.set_color(Color("6b3724") if p == center else Color("f4d396"))
			ProcMesh.emit(fur, Vector2(0.5 + d.x, 0.5 - d.y * 0.84), p)
		ProcMesh._tri(fur, start, start + 1, start + 2, false)


static func signboard(b: ProcMesh.Builder, center: Vector3) -> void:
	var wood := b.st(TIMBER)
	var rope := b.st(ROPE)
	C.beam(wood, Vector3.ZERO, Vector3.BACK, 0.081, 0.087, C.WALNUT)
	C.beam(wood, Vector3(0, -0.5, 0.052), Vector3(0, 0.09, 0.052), 0.109, 0.086, C.OAK)
	C.beam(wood, Vector3(0, -0.38, 0.054), Vector3(0, -0.024, 0.52), 0.067, 0.065, C.OAK)
	C.beam(wood, Vector3(-0.36, 0, center.z), Vector3(0.36, 0, center.z), 0.064, 0.069, C.OAK)
	for i in range(-1, 2):
		var p := center + Vector3.UP * i * 0.135
		var dx := Vector3.RIGHT * (0.34 - 0.025 * absi(i))
		C.beam(wood, p - dx, p + dx, 0.134, 0.051, C.OAK.darkened(0.09 * (i + 1)))
	for side: float in [-1, 1]:
		var post := center + Vector3.RIGHT * side * 0.264
		C.beam(wood, post - Vector3.UP * 0.21, post + Vector3.UP * 0.21, 0.052, 0.074, C.WALNUT)
		C.loop(rope, Vector3(post.x, 0, center.z), Vector3.UP * 0.046, Vector3.BACK * 0.048, 0.01)
		for s: float in [-1, 1]:
			C.rod(rope, Vector3(post.x, -0.032, center.z + s * 0.029), post + Vector3(0, 0.163, s * 0.039), 0.009, 0.009)
			var pin := post + Vector3(0, s * 0.16, 0.031)
			C.rod(b.st(BRASS), pin, pin + Vector3.BACK * 0.026, 0.02, 0.014)


static func cross(b: ProcMesh.Builder) -> void:
	var wood := b.st(TIMBER)
	C.beam(wood, Vector3.ZERO, Vector3.UP * 1.8, 0.149, 0.14, C.WALNUT)
	C.beam(wood, Vector3(-0.475, 1.3, 0.024), Vector3(0.475, 1.3, 0.024), 0.14, 0.14, C.OAK)
	C.lash(b.st(ROPE), Vector3(0, 1.3, 0.016), 0.112)
	for y in [0.09, 0.20, 1.72]:
		C.beam(wood, Vector3(0, y - 0.022, 0), Vector3(0, y + 0.022, 0), 0.173, 0.164, C.OAK)

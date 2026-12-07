class_name WellDesign
extends RefCounted

## Las medidas de un pozo (B → Pozos, WellBuildPanel), en bloques del tamaño de celda del martillo:
## la boca (el hueco que se cava: «width» en X y «length» en Z) y el alto del brocal («height», Y). El
## brocal es un muro de un bloque de grueso alrededor de la boca, de piedra seca (MATERIAL, el material
## «piedra»: cantos sin labrar amontonados), y se levanta como una obra (BlueprintSite) con el blueprint
## que da blueprint(). Ver docs/wells.md.

const MATERIAL := "stone"
## La boca, por lado, y el alto del brocal (m). En bloques, lo que quepa a cada tamaño de celda.
const INNER_METERS := Vector2(1.0, 4.0)
const HEIGHT_METERS := Vector2(0.75, 2.0)
## Lo que sale al abrir el menú (m).
const DEFAULT_INNER := 1.5
const DEFAULT_HEIGHT := 1.0


## [config] con las medidas dentro de los límites a [cell] m por bloque: {"width", "length",
## "height"} en bloques.
static func normalize(config: Dictionary, cell: float) -> Dictionary:
	var inner := inner_limits(cell)
	var tall := height_limits(cell)
	var fallback := clampi(roundi(DEFAULT_INNER / cell), inner.x, inner.y)
	return {
		"width": clampi(int(config.get("width", fallback)), inner.x, inner.y),
		"length": clampi(int(config.get("length", fallback)), inner.x, inner.y),
		"height": clampi(int(config.get("height", roundi(DEFAULT_HEIGHT / cell))), tall.x, tall.y),
	}


## Lo que puede medir la boca por lado, en bloques de [cell] m (mínimo, máximo).
static func inner_limits(cell: float) -> Vector2i:
	return _limits(INNER_METERS, cell)


## Lo que puede medir de alto el brocal, en bloques de [cell] m.
static func height_limits(cell: float) -> Vector2i:
	return _limits(HEIGHT_METERS, cell)


static func _limits(meters: Vector2, cell: float) -> Vector2i:
	var low := maxi(1, ceili(meters.x / cell - 0.001))
	return Vector2i(low, maxi(low, floori(meters.y / cell + 0.001)))


## Bloques del brocal por lado (con el muro) y de alto.
static func outer_cells(design: Dictionary) -> Vector3i:
	return Vector3i(int(design.width) + 2, int(design.height), int(design.length) + 2)


## La boca en m (X, Z).
static func inner_size(design: Dictionary, cell: float) -> Vector2:
	return Vector2(int(design.width), int(design.length)) * cell


## El blueprint del brocal a [cell] m por bloque: una grid con el anillo de bloques de MATERIAL, con la
## esquina en el origen.
static func blueprint(design: Dictionary, cell: float) -> Dictionary:
	var size := outer_cells(design)
	var blocks := {}
	var rotation := GridBase._basis_to_array(Basis.IDENTITY)
	for y in size.y:
		for x in size.x:
			for z in size.z:
				if x != 0 and z != 0 and x != size.x - 1 and z != size.z - 1:
					continue
				blocks["%d,%d,%d" % [x, y, z]] = {"block_id": BlockDatabase.BLOCK_CUBE_ID, "rotation_basis": rotation,
					"material_id": MATERIAL, "mirrored": false, "mirror_axis": -1}
	return {
		"version": GridBlueprint.FORMAT_VERSION,
		"dynamic": false,
		"bounds_min": [0.0, 0.0, 0.0],
		"bounds_max": [size.x * cell, size.y * cell, size.z * cell],
		"block_count": blocks.size(),
		"prop_count": 0,
		"grids": [{"cell_size": cell, "blocks": blocks, "props": [], "materials": {}}],
	}


## Lo que cuesta levantar el brocal (id de objeto → cantidad).
static func cost(design: Dictionary, cell: float) -> Dictionary:
	return BuildCost.of_blueprint(blueprint(design, cell))

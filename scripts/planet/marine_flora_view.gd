class_name MarineFloraView
extends Node

## Qué flora sumergida pinta la cámara del juego, según su altura sobre el mar (radio desde el centro del
## planeta menos el del mar en calma). La flora va en dos capas de render (Planet, items "underwater"):
## RenderLayers.MARINE_NEAR, la banda cercana del instancer (LOD 0, unos 50-60 m alrededor), y
## RenderLayers.MARINE_FAR, las lejanas.
##   - Bajo el agua (o a menos de SURFACE_BAND m sobre ella, entre las olas): las dos.
##   - Por encima: solo la cercana. Desde fuera, de lejos, el agua refleja casi todo el cielo y el fondo
##     no se distingue; eran dos tercios de la pradera marina.
##   - A más de HIGH m (un acantilado, una montaña, volando): ninguna. Vuelve a pintarse al bajar de
##     HIGH - HIGH_HYSTERESIS m.
## Solo cambia esos dos bits del cull_mask de la cámara activa; lo demás de la máscara no lo toca.

const SURFACE_BAND := 1.0
const HIGH := 28.0
const HIGH_HYSTERESIS := 3.0

var _center: Node3D
var _sea_radius := 0.0
var _active := false
var _high := false


## [center]: el nodo en el centro del planeta (el terreno); [sea_radius]: el radio del mar en calma.
func setup(center: Node3D, sea_radius: float, active: bool) -> void:
	_center = center
	_sea_radius = sea_radius
	_active = active
	if not active:
		_apply(RenderLayers.MARINE_NEAR | RenderLayers.MARINE_FAR)


func _process(_delta: float) -> void:
	if not _active or _center == null or not is_instance_valid(_center):
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var height := camera.global_position.distance_to(_center.global_position) - _sea_radius
	_high = height > (HIGH - HIGH_HYSTERESIS if _high else HIGH)
	var show := 0
	if height < SURFACE_BAND:
		show = RenderLayers.MARINE_NEAR | RenderLayers.MARINE_FAR
	elif not _high:
		show = RenderLayers.MARINE_NEAR
	_apply(show, camera)


func _apply(show: int, camera: Camera3D = null) -> void:
	if camera == null:
		camera = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	var both := RenderLayers.MARINE_NEAR | RenderLayers.MARINE_FAR
	var mask := (camera.cull_mask & ~both) | show
	if mask != camera.cull_mask:
		camera.cull_mask = mask

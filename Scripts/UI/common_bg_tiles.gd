@tool
extends Node2D
## Shared menu background (CommonBGTiles.tscn). The designed tiles cover the
## 1920x1080 design area; on screens of another shape the `background` layer is
## extended with its own base tile over the whole visible area, so the ground
## continues edge to edge. The decoration layers (blocks, vehicles) stay as designed.
## Each of the three layers can be shown or hidden per instance (Inspector → Layers);
## the toggles also apply live in the editor.

const LAYER_BACKGROUND := "background"
const LAYER_BLOCKS := "blocks"
const LAYER_VEHICLES := "vehicles"

@export_group("Layers")
## Shows the `background` layer (the ground tiles).
@export var show_background := true:
	set(value):
		show_background = value
		_apply_layer_visibility()
## Shows the `blocks` layer.
@export var show_blocks := true:
	set(value):
		show_blocks = value
		_apply_layer_visibility()
## Shows the `vehicles` layer.
@export var show_vehicles := true:
	set(value):
		show_vehicles = value
		_apply_layer_visibility()

@onready var background: TileMapLayer = $background

var _source := -1
var _atlas := Vector2i.ZERO
var _alternative := 0


func _ready() -> void:
	_apply_layer_visibility()
	# The edge fill is runtime only, so the editor never saves the extra cells.
	if Engine.is_editor_hint():
		return
	var used := background.get_used_cells()
	if used.is_empty() or background.tile_set == null:
		return
	var origin: Vector2i = used[0]
	_source = background.get_cell_source_id(origin)
	_atlas = background.get_cell_atlas_coords(origin)
	_alternative = background.get_cell_alternative_tile(origin)
	get_viewport().size_changed.connect(_fill.call_deferred)
	_fill.call_deferred()


## Applies the three toggles to their layers (once the scene's children exist).
func _apply_layer_visibility() -> void:
	if not is_node_ready():
		return
	for layer_visible: Array in [[LAYER_BACKGROUND, show_background], [LAYER_BLOCKS, show_blocks], [LAYER_VEHICLES, show_vehicles]]:
		var layer := get_node_or_null(NodePath(layer_visible[0])) as CanvasItem
		if layer:
			layer.visible = layer_visible[1]


## Paints the base tile on every empty cell of the visible area (+1 tile margin).
func _fill() -> void:
	if _source < 0 or not is_inside_tree():
		return
	var rect := ScreenFit.visible_rect(self)
	var tile := Vector2(background.tile_set.tile_size)
	var top_left := background.local_to_map(background.to_local(rect.position)) - Vector2i.ONE
	var bottom_right := background.local_to_map(background.to_local(rect.end)) + Vector2i.ONE
	for x in range(top_left.x, bottom_right.x + 1):
		for y in range(top_left.y, bottom_right.y + 1):
			var cell := Vector2i(x, y)
			if background.get_cell_source_id(cell) == -1:
				background.set_cell(cell, _source, _atlas, _alternative)

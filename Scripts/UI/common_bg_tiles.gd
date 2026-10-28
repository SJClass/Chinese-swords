@tool
extends Node2D
## Shared menu background (CommonBGTiles.tscn): a grass floor with patches of mud.
##
## The `background` layer uses one small tile sheet (grass_mud_atlas.png, 64 px tiles)
## whose tiles all share the same pixels along their edges, so any tile fits any
## neighbour without seams:
##   row 0, cols 0-3   grass variants
##   row 0, cols 4-6   mud variants
##   rows 1-2          grass/mud edge tiles for the 14 mixed corner patterns, index
##                     (corner bits - 1) row-major, 7 per row; bits TL=1, TR=2, BL=4,
##                     BR=8, a set bit = mud at that corner
## Where the mud lies is decided per map vertex by a seeded noise (same pattern every
## run), and each cell takes the tile matching its four corners. The scene saves the
## floor of the 1920x1080 design area; at runtime the whole visible area (screens of
## any shape) is generated the same way, so the ground continues edge to edge. The
## decoration layers (blocks, vehicles) stay as designed.
## Each of the three layers can be shown or hidden per instance (Inspector → Layers);
## the toggles also apply live in the editor.

const LAYER_BACKGROUND := "background"
const LAYER_BLOCKS := "blocks"
const LAYER_VEHICLES := "vehicles"

## Tile sheet layout (see above).
const GRASS_VARIANTS := 4
const MUD_VARIANTS := 3
const EDGE_TILES_PER_ROW := 7
const ATLAS_SOURCE := 0
## Cells per side sampled to find the noise level that gives `mud_amount`.
const CALIBRATION_SIZE := 96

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

@export_group("Ground")
## Share of the ground covered by mud (0 = all grass, 1 = all mud).
@export_range(0.0, 1.0, 0.01) var mud_amount := 0.25
## Size of the mud patches: higher = smaller, more scattered patches.
@export_range(0.01, 1.0, 0.01) var mud_patch_frequency := 0.2
## Changes the mud pattern (each seed gives another layout).
@export var ground_seed := 7

@onready var background: TileMapLayer = $background

var _noise: FastNoiseLite
var _threshold := 0.0


func _ready() -> void:
	_apply_layer_visibility()
	# Runtime only: the editor shows the floor saved in the scene, and never saves the
	# extra cells of a larger screen.
	if Engine.is_editor_hint() or background == null or background.tile_set == null:
		return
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


## Paints the floor on every cell of the visible area (+1 tile margin).
func _fill() -> void:
	if not is_inside_tree():
		return
	var rect := ScreenFit.visible_rect(self)
	var top_left := background.local_to_map(background.to_local(rect.position)) - Vector2i.ONE
	var bottom_right := background.local_to_map(background.to_local(rect.end)) + Vector2i.ONE
	paint(Rect2i(top_left, bottom_right - top_left + Vector2i.ONE))


## Paints the floor on `cells` (map coordinates) of the background layer.
func paint(cells: Rect2i) -> void:
	_prepare_noise()
	# Corner flags first (one per vertex), shared by the four cells around each.
	var size := cells.size + Vector2i.ONE
	var mud := PackedByteArray()
	mud.resize(size.x * size.y)
	for y in size.y:
		for x in size.x:
			mud[y * size.x + x] = 1 if _is_mud(cells.position + Vector2i(x, y)) else 0
	for y in cells.size.y:
		for x in cells.size.x:
			var bits := mud[y * size.x + x] | mud[y * size.x + x + 1] << 1 \
					| mud[(y + 1) * size.x + x] << 2 | mud[(y + 1) * size.x + x + 1] << 3
			var cell := cells.position + Vector2i(x, y)
			background.set_cell(cell, ATLAS_SOURCE, _tile_for(bits, cell))


func _prepare_noise() -> void:
	if _noise and _noise.seed == ground_seed and is_equal_approx(_noise.frequency, mud_patch_frequency):
		return
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = ground_seed
	_noise.frequency = mud_patch_frequency
	_noise.fractal_octaves = 2
	# The noise level above which a vertex is mud, so that about mud_amount of them are.
	var samples := PackedFloat32Array()
	for y in CALIBRATION_SIZE:
		for x in CALIBRATION_SIZE:
			samples.append(_noise.get_noise_2d(x, y))
	samples.sort()
	var index := clampi(int((1.0 - mud_amount) * samples.size()), 0, samples.size() - 1)
	_threshold = samples[index] if mud_amount > 0.0 else INF


func _is_mud(vertex: Vector2i) -> bool:
	return mud_amount >= 1.0 or _noise.get_noise_2d(vertex.x, vertex.y) > _threshold


## The tile for a cell whose corners are `bits` (see the sheet layout above); plain
## grass and mud cells pick a variant from the cell position, so it never changes.
func _tile_for(bits: int, cell: Vector2i) -> Vector2i:
	if bits == 0:
		return Vector2i(_cell_hash(cell) % GRASS_VARIANTS, 0)
	if bits == 15:
		return Vector2i(GRASS_VARIANTS + _cell_hash(cell) % MUD_VARIANTS, 0)
	var index := bits - 1
	return Vector2i(index % EDGE_TILES_PER_ROW, 1 + index / EDGE_TILES_PER_ROW)


func _cell_hash(cell: Vector2i) -> int:
	var h := (cell.x * 73856093) ^ (cell.y * 19349663) ^ (ground_seed * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))

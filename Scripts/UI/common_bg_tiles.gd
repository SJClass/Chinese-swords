@tool
extends Node2D
## Shared menu background (CommonBGTiles.tscn): a ground floor with patches.
##
## Six ground layers, one shown at a time (`tile_map`). Five share one layout, each with
## its own small tile sheet (64 px tiles, in assets/environment/tiles/Background):
##   background_GreenMud                 green lawn + mud      grass_mud_atlas.png
##   background_yellowishGreenlawn_Mud   yellowish lawn + mud  yellow_lawn_mud_atlas.png
##   Background_green_lawn_withrocks     yellowish lawn + mud + rocks
##                                                             yellow_lawn_rocks_atlas.png
##   background_desert                   sand + packed gravel  desert_atlas.png
##   background_snow                     snow + frozen dirt    snow_atlas.png
## The sixth, Background_plain, is one plain tile on every cell
## (Background_with_stroke(Dark).png); it has no patches.
## Every sheet has the same layout, and its tiles all share the same pixels along their
## edges, so any tile fits any neighbour without seams ("ground" = lawn / sand / snow,
## "patch" = mud / gravel / dirt):
##   row 0, cols 0-3   ground variants
##   row 0, cols 4-6   patch variants
##   rows 1-2          ground/patch edge tiles for the 14 mixed corner patterns, index
##                     (corner bits - 1) row-major, 7 per row; bits TL=1, TR=2, BL=4,
##                     BR=8, a set bit = patch at that corner
## Where the patches lie is decided per map vertex by a seeded noise (same pattern
## every run), and each cell takes the tile matching its four corners; all ground
## layers get the same cells, so switching between them keeps the layout. The scene
## saves the floor of the 1920x1080 design area; at runtime the whole visible area
## (screens of any shape) is generated the same way, so the ground continues edge to
## edge. The decoration layers (blocks, vehicles) stay as designed.
##
## Which ground shows:
##   - in the editor and by default: `tile_map` (Inspector → Layers), background_GreenMud;
##   - at runtime, with `follow_player_setting` on: the player's choice on the Settings
##     screen (Settings "display/tile_map", an index into TILE_MAPS), live;
##   - set_tile_map("background_desert") from another script takes over from the
##     setting (the battle and the mission map pass the Stage's "TileMap" from
##     GameLevels.json); set_tile_map("") gives it back.
## The decoration layers can be shown or hidden per instance (Inspector → Layers).

const LAYER_GREEN_MUD := "background_GreenMud"
const LAYER_YELLOW_LAWN_MUD := "background_yellowishGreenlawn_Mud"
const LAYER_YELLOW_LAWN_ROCKS := "Background_green_lawn_withrocks"
const LAYER_DESERT := "background_desert"
const LAYER_SNOW := "background_snow"
const LAYER_PLAIN := "Background_plain"
const LAYER_BLOCKS := "blocks"
const LAYER_VEHICLES := "vehicles"
## Layers painted by `paint` with the shared ground/patch layout.
const GROUND_LAYERS: Array[String] = [LAYER_GREEN_MUD, LAYER_YELLOW_LAWN_MUD,
		LAYER_YELLOW_LAWN_ROCKS, LAYER_DESERT, LAYER_SNOW]
## Every ground (the layers' node names), in the order of the "Ground" choice on the
## Settings screen: Settings "display/tile_map" is an index into this list, and
## GameLevels.json names one of them in a Stage's "TileMap".
const TILE_MAPS: Array[String] = [LAYER_GREEN_MUD, LAYER_YELLOW_LAWN_MUD,
		LAYER_YELLOW_LAWN_ROCKS, LAYER_DESERT, LAYER_SNOW, LAYER_PLAIN]
const DEFAULT_TILE_MAP := LAYER_GREEN_MUD
const SETTING_KEY := "display/tile_map"
## The plain ground's only tile.
const PLAIN_TILE := Vector2i.ZERO

## Tile sheet layout (see above).
const GRASS_VARIANTS := 4
const MUD_VARIANTS := 3
const EDGE_TILES_PER_ROW := 7
const ATLAS_SOURCE := 0
## Cells per side sampled to find the noise level that gives `mud_amount`.
const CALIBRATION_SIZE := 96

@export_group("Layers")
## The ground shown (one of TILE_MAPS). At runtime the player's setting or a Stage's
## "TileMap" can replace it (see follow_player_setting and set_tile_map()).
@export_enum("background_GreenMud", "background_yellowishGreenlawn_Mud", "Background_green_lawn_withrocks",
		"background_desert", "background_snow", "Background_plain") var tile_map: String = DEFAULT_TILE_MAP:
	set(value):
		tile_map = value if value in TILE_MAPS else DEFAULT_TILE_MAP
		_apply_layer_visibility()
## At runtime, show the ground the player chose on the Settings screen (and change with
## it). Off: `tile_map` above stays, unless a script calls set_tile_map().
@export var follow_player_setting := true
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
## Share of the ground covered by patches (0 = none, 1 = all patch).
@export_range(0.0, 1.0, 0.01) var mud_amount := 0.25
## Size of the patches: higher = smaller, more scattered patches.
@export_range(0.01, 1.0, 0.01) var mud_patch_frequency := 0.2
## Changes the patch pattern (each seed gives another layout).
@export var ground_seed := 7

## Map coordinates of every ground layer (they all share the same transform).
@onready var background: TileMapLayer = get_node(LAYER_GREEN_MUD)

var _noise: FastNoiseLite
var _threshold := 0.0
## `tile_map` as set in the Inspector (what shows when nothing else decides).
var _own_tile_map := DEFAULT_TILE_MAP
## A script chose the ground (set_tile_map): the player's setting no longer applies.
var _held := false


func _ready() -> void:
	_apply_layer_visibility()
	# Runtime only: the editor shows the floor saved in the scene, and never saves the
	# extra cells of a larger screen.
	if Engine.is_editor_hint() or background == null:
		return
	_own_tile_map = tile_map
	var settings := get_node_or_null("/root/Settings")
	if settings and settings.has_signal("changed"):
		settings.connect("changed", _on_setting_changed)
	if not _held:
		tile_map = _fallback_tile_map()
	get_viewport().size_changed.connect(_fill.call_deferred)
	_fill.call_deferred()


## Shows the ground named `map_name` (a TILE_MAPS name; capitals don't matter) and
## keeps it whatever the player's setting is. "" or an unknown name (warned about)
## hands the choice back: the player's setting, or this node's own `tile_map`.
## Returns true when `map_name` was a known ground.
func set_tile_map(map_name: String) -> bool:
	var found := find_tile_map(map_name)
	if found == "" and map_name.strip_edges() != "":
		push_warning("CommonBgTiles: unknown tile map \"%s\"; use one of: %s." % [map_name, ", ".join(TILE_MAPS)])
	_held = found != ""
	tile_map = found if _held else _fallback_tile_map()
	return _held


## The TILE_MAPS name matching `map_name` without regard to capitals, or "".
static func find_tile_map(map_name: String) -> String:
	var wanted := map_name.strip_edges().to_lower()
	for candidate in TILE_MAPS:
		if candidate.to_lower() == wanted:
			return candidate
	return ""


## The ground the player chose on the Settings screen (the default without Settings).
func player_tile_map() -> String:
	var settings := get_node_or_null("/root/Settings") if is_inside_tree() else null
	if settings == null or not settings.has_method("get_value"):
		return DEFAULT_TILE_MAP
	var index: Variant = settings.call("get_value", SETTING_KEY)
	if not (index is int or index is float):
		return DEFAULT_TILE_MAP
	return TILE_MAPS[clampi(int(index), 0, TILE_MAPS.size() - 1)]


## What shows when no script holds a ground.
func _fallback_tile_map() -> String:
	return player_tile_map() if follow_player_setting else _own_tile_map


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == SETTING_KEY and not _held and follow_player_setting:
		tile_map = player_tile_map()


## Shows the chosen ground only, and applies the decoration toggles (once the scene's
## children exist).
func _apply_layer_visibility() -> void:
	if not is_node_ready():
		return
	for layer_name in TILE_MAPS:
		_set_layer_visible(layer_name, layer_name == tile_map)
	_set_layer_visible(LAYER_BLOCKS, show_blocks)
	_set_layer_visible(LAYER_VEHICLES, show_vehicles)


func _set_layer_visible(layer_name: String, on: bool) -> void:
	var layer := get_node_or_null(NodePath(layer_name)) as CanvasItem
	if layer:
		layer.visible = on


## Paints the floor on every cell of the visible area (+1 tile margin).
func _fill() -> void:
	if not is_inside_tree():
		return
	var rect := ScreenFit.visible_rect(self)
	var top_left := background.local_to_map(background.to_local(rect.position)) - Vector2i.ONE
	var bottom_right := background.local_to_map(background.to_local(rect.end)) + Vector2i.ONE
	paint(Rect2i(top_left, bottom_right - top_left + Vector2i.ONE))


## Paints the floor on `cells` (map coordinates) of every ground layer (hidden ones
## too, so a change of ground shows a complete floor at once).
func paint(cells: Rect2i) -> void:
	var layers: Array[TileMapLayer] = []
	for layer_name in GROUND_LAYERS:
		var layer := get_node_or_null(layer_name) as TileMapLayer
		if layer and layer.tile_set:
			layers.append(layer)
	# The plain ground: its one tile on every cell.
	var plain := get_node_or_null(LAYER_PLAIN) as TileMapLayer
	if plain and plain.tile_set:
		for y in cells.size.y:
			for x in cells.size.x:
				plain.set_cell(cells.position + Vector2i(x, y), ATLAS_SOURCE, PLAIN_TILE)
	if layers.is_empty():
		return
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
			var tile := _tile_for(bits, cell)
			for layer in layers:
				layer.set_cell(cell, ATLAS_SOURCE, tile)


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

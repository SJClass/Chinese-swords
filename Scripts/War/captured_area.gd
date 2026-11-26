class_name CapturedArea
extends Node2D
## The ground each side holds: RED tiles for the enemy, BLUE tiles for the defenders
## (every other battlefield tile is neutral). Each tile is drawn as a semi-transparent
## tile with rounded corners, inset by tile_gap so neighbouring tiles stay apart (red
## matches the "invalid" placement tile, TileHighlight).
##
## Start (seed): a mission opens with a red block of columns on the field's left edge
## and a blue block on its right edge (WeaponPlacementManager works out the widths).
##
## Enemies take ground: every tile a ground enemy moves across turns red, neutral or
## blue alike (never a tile under a defender, is_blocked).
## Defenders take ground: WeaponPlacementManager calls release_around() with each
## placed defender, which turns a square around its footprint blue, whose reach comes
## from the defender's Rank (tiles_for_rank, the same rule as the enemies, on every
## side: Rank 1 one tile around it, Rank 2-3 two, Rank 4+ three). The captured-ground
## weapons (WeaponPlacementManager.CAPTURED_GROUND_DEFENDERS) take nothing.
## Most defenders may only be placed on blue tiles (is_held).
##
## WeaponPlacementManager creates it inside WarGround, right after GroundMarks, at the
## default z_index: WarGround's own tiles are drawn first and every unit (a later child)
## after it, so it lies above the map tiles and the tyre / track marks and under every
## unit. Ground
## enemies are found the same way GroundMarks finds them: group "player", minus the
## "air_enemy" group and units with is_air_unit = true. An enemy's tile (the one its
## centre is on) is the centre of the area it captures: tiles_for_rank(Rank) on both
## sides and behind (Rank 1: 1 tile, Rank 2-3: 2, Rank 4+: 3; Rank from GameLevels.json
## "enemies"); ahead, in its direction of travel, always front_tiles (1) row. Only
## ground enemies capture: an enemy whose JSON "type" is Air never does. Tiles outside the battlefield (is_inside) and tiles that already hold
## a defender (is_blocked) are never marked.

## Tiles changed hands; `count` = red (enemy) tiles now.
signal captured_changed(count: int)
## Any red or blue tile changed (the star rating follows the blue share).
signal ground_changed
## An air-dropped soldier (meta "air_dropped") died; `tiles` = the tiles it captured.
## WeaponPlacementManager lets the defenders whose clearing area touches them take
## their whole clearing area back.
signal dropped_soldier_died(tiles: Array[Vector2i])

const ENEMY_GROUP := &"player"
const AIR_GROUP := &"air_enemy"

@export var tile_color := Color(1.0, 0.35, 0.3)
## The defenders' ground (blue).
@export var held_color := Color(0.3, 0.6, 1.0)
@export_range(0.0, 1.0, 0.01) var fill_alpha := 0.18
@export_range(0.0, 1.0, 0.01) var outline_alpha := 0.55
@export_range(0, 10, 1, "suffix:px") var outline_width := 3
## Empty space between two neighbouring captured tiles.
@export_range(0.0, 20.0, 0.5, "suffix:px") var tile_gap := 6.0
@export_range(0, 30, 1, "suffix:px") var corner_radius := 8
## Rows of tiles marked ahead of an enemy, in its direction of travel, whatever its
## Rank (each as wide as its side reach).
@export_range(0, 3, 1) var front_tiles := 1
## Reach by Rank, the same for enemies (sides and behind) and defenders (clearing on
## every side): index = Rank - 1, the last value for higher Ranks. Rank 1: 1 tile,
## Rank 2 and 3: 2 tiles, Rank 4 and above: 3 tiles.
const RANK_TILES: Array[int] = [1, 2, 2, 3]
## Reach used when a Rank is missing or not a number.
const DEFAULT_TILES := 1

## The battlefield grid (WarScene's Background layer).
var grid_layer: TileMapLayer
## Returns true for a tile (Vector2i) that already has a defender on it.
var is_blocked: Callable
## Returns true for a tile (Vector2i) inside the battlefield. Unset: any tile painted
## in grid_layer.
var is_inside: Callable

## Red tiles: tile (Vector2i) -> true.
var _captured := {}
## Blue tiles: tile (Vector2i) -> true. A tile is never in both.
var _held := {}
## Red tiles right after seed(): what the enemy held before the battle began.
var start_captured_count := 0
## The game area seed() painted (first tile, size): blue is only ever gained inside it.
var field := Rect2i()
## Per unit (instance id): {"tile": last tile, "dir": direction it left it in
## (Vector2i), "radius": side / back reach from its Rank}.
var _trails := {}


func _physics_process(_delta: float) -> void:
	if grid_layer == null or not is_instance_valid(grid_layer):
		return
	var added := false
	var seen := {}
	for unit in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if not unit is Node2D or not unit.is_inside_tree() or unit.is_in_group(AIR_GROUP) \
				or unit.get("is_air_unit") == true:
			continue
		var id_check: int = unit.get_instance_id()
		if not _trails.has(id_check) and _is_air_by_json(unit):
			continue
		var id: int = unit.get_instance_id()
		seen[id] = true
		var tile := grid_layer.local_to_map(grid_layer.to_local((unit as Node2D).global_position))
		if not _trails.has(id):
			_trails[id] = {"tile": tile, "dir": Vector2i.RIGHT, "radius": _radius_of(unit), "marked": false}
			if unit.has_meta(&"air_dropped"):
				_trails[id].captured = {}
				if unit.has_signal("enemy_destroyed"):
					unit.connect("enemy_destroyed", _on_dropped_soldier_destroyed.bind(_trails[id].captured), CONNECT_ONE_SHOT)
		var trail: Dictionary = _trails[id]
		var step: Vector2i = tile - (trail.tile as Vector2i)
		if step != Vector2i.ZERO:
			# Mostly sideways or mostly up/down; the sides are across that direction.
			trail.dir = Vector2i(signi(step.x), 0) if absi(step.x) >= absi(step.y) else Vector2i(0, signi(step.y))
			trail.tile = tile
		elif trail.marked:
			continue  # same tile as last frame: its area is already marked
		trail.marked = true
		var radius: int = trail.radius
		var across := Vector2i(trail.dir.y, trail.dir.x)
		var own: Variant = trail.get("captured")
		for along in range(-radius, front_tiles + 1):
			for offset in range(-radius, radius + 1):
				var t: Vector2i = tile + trail.dir * along + across * offset
				if _capture(t):
					added = true
					if own != null:
						(own as Dictionary)[t] = true
	for id in _trails.keys():
		if not seen.has(id):
			_trails.erase(id)
	if added:
		queue_redraw()
		captured_changed.emit(_captured.size())
		ground_changed.emit()


func _on_dropped_soldier_destroyed(_enemy: Variant, own: Dictionary) -> void:
	var tiles: Array[Vector2i] = []
	for t in own:
		tiles.append(t)
	dropped_soldier_died.emit(tiles)


## Reach of `unit` (an enemy's sides / back, a defender's clearing on every side):
## tiles_for_rank of its Rank in GameLevels.json ("enemies" / "Defenders", by scene
## file name).
func _radius_of(unit: Node) -> int:
	return tiles_for_rank(_entry_of(unit).get("Rank"))


## Tiles for a Rank: 1 -> 1, 2 and 3 -> 2, 4 and above -> 3 (RANK_TILES); a missing or
## non-number Rank -> DEFAULT_TILES.
static func tiles_for_rank(rank: Variant) -> int:
	if not ((rank is int or rank is float) and is_finite(float(rank))) or int(rank) < 1:
		return DEFAULT_TILES
	return RANK_TILES[mini(int(rank), RANK_TILES.size()) - 1]


## An enemy listed as an air unit in GameLevels.json ("type": "Air"); air units never
## capture ground.
func _is_air_by_json(unit: Node) -> bool:
	return str(_entry_of(unit).get("type", "")).strip_edges().to_lower() == "air"


func _entry_of(unit: Node) -> Dictionary:
	var manager := get_node_or_null("/root/GameManager")
	if manager == null or not manager.has_method("get_unit_entry"):
		return {}
	return manager.get_unit_entry(unit.scene_file_path.get_file())


## Marks `tile` captured if it is a free battlefield tile; true when it is new.
func _capture(tile: Vector2i) -> bool:
	if _captured.has(tile) or not _inside(tile):
		return false
	if is_blocked.is_valid() and is_blocked.call(tile):
		return false
	_captured[tile] = true
	_held.erase(tile)
	return true


func _inside(tile: Vector2i) -> bool:
	if is_inside.is_valid():
		return is_inside.call(tile)
	return grid_layer.get_cell_source_id(tile) != -1


## A defender placed on `tiles` (its footprint) takes back the ground around it: the
## footprint plus its Rank reach (_radius_of) on every side, front included.
func release_around(tiles: Array[Vector2i], defender: Node) -> void:
	var radius := _radius_of(defender) if defender else 0
	var area: Array[Vector2i] = []
	var seen := {}
	for tile in tiles:
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				var t := tile + Vector2i(dx, dy)
				if not seen.has(t):
					seen[t] = true
					area.append(t)
	release_tiles(area)


## These tiles (the battlefield ones) become the defenders' ground (blue).
func release_tiles(tiles: Array[Vector2i]) -> void:
	var changed := false
	var red_changed := false
	for tile in tiles:
		if _held.has(tile) or not _inside(tile) or (field.has_area() and not field.has_point(tile)):
			continue
		red_changed = _captured.erase(tile) or red_changed
		_held[tile] = true
		changed = true
	if changed:
		queue_redraw()
		ground_changed.emit()
	if red_changed:
		captured_changed.emit(_captured.size())


## The start of a mission: `enemy_columns` columns from the left edge of `field`
## (first / last tile, inclusive) red, `defender_columns` from its right edge blue,
## full height. Clears whatever was there; start_captured_count = the red tiles.
func seed(area: Rect2i, enemy_columns: int, defender_columns: int) -> void:
	_captured.clear()
	_held.clear()
	field = area
	var left := field.position.x
	var right := field.end.x - 1
	for y in range(field.position.y, field.end.y):
		for i in mini(enemy_columns, field.size.x):
			var t := Vector2i(left + i, y)
			if _inside(t):
				_captured[t] = true
		for i in mini(defender_columns, field.size.x):
			var t := Vector2i(right - i, y)
			if _inside(t) and not _captured.has(t):
				_held[t] = true
	start_captured_count = _captured.size()
	queue_redraw()
	captured_changed.emit(_captured.size())
	ground_changed.emit()


func is_captured(tile: Vector2i) -> bool:
	return _captured.has(tile)


## A blue tile: the defenders' ground, where most defenders may be placed.
func is_held(tile: Vector2i) -> bool:
	return _held.has(tile)


func get_held_tiles() -> Array:
	return _held.keys()


## Tiles of the game area seed() painted (0 before it).
func get_field_tile_count() -> int:
	var count := 0
	for x in range(field.position.x, field.end.x):
		for y in range(field.position.y, field.end.y):
			if _inside(Vector2i(x, y)):
				count += 1
	return count


func get_captured_tiles() -> Array:
	return _captured.keys()


func _draw() -> void:
	if grid_layer == null or not is_instance_valid(grid_layer) or (_captured.is_empty() and _held.is_empty()):
		return
	_draw_tiles(_held, _tile_style(held_color))
	_draw_tiles(_captured, _tile_style(tile_color))


func _draw_tiles(tiles: Dictionary, style: StyleBoxFlat) -> void:
	# Grid space -> this node's space (the layers need not share a transform).
	var to_here := get_global_transform().affine_inverse() * grid_layer.get_global_transform()
	var half := Vector2(grid_layer.tile_set.tile_size) * 0.5
	for tile: Vector2i in tiles:
		var center := grid_layer.map_to_local(tile)
		var top_left := to_here * (center - half)
		var rect := Rect2(top_left, to_here * (center + half) - top_left).abs().grow(-tile_gap * 0.5)
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			style.draw(get_canvas_item(), rect)


## One rounded tile style per colour (red, blue).
var _styles := {}

func _tile_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = _styles.get(color)
	if style == null:
		style = StyleBoxFlat.new()
		style.anti_aliasing = true
		_styles[color] = style
	style.bg_color = Color(color, fill_alpha)
	style.border_color = Color(color, outline_alpha)
	style.set_border_width_all(outline_width)
	style.set_corner_radius_all(corner_radius)
	return style

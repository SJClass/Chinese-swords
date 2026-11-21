class_name BattlefieldLayout
## Battlefield size (Settings > Display > "Battlefield size"): the same play area with
## fewer rows and columns, so tiles, units and everything on the field are bigger on
## small screens.
##
## One reference size, the BASE battlefield, is what every value in GameLevels.json is
## written for (unit ranges, health, missions). It is declared once in GameLevels.json:
##   "BattlefieldBase": {"Rows": 14, "Columns": 30}      (default when missing)
## Every other size is derived from it by ratio, never from per-size tables, so a value
## changed in the JSON (or a new base) carries over to every size automatically:
##   display_scale  = base rows / rows        the battlefield layer is drawn this much
##                                            bigger (tiles, units, ranges, effects);
##                                            the world keeps its 64 px tiles, so JSON
##                                            ranges and footprints mean the same tiles
##   speed_factor   = crossing / base crossing ground enemies' travel speeds (UnitStats),
##                                            so a mission takes about as long
##   capture_scale  = field area / base area  ground captured is measured against the
##                                            base field area, so the same push gives
##                                            the same % and stars
##
## WarScene (in the game) calls apply(self) first thing in _ready: it rebuilds the map for
## the chosen size (staging columns and HQ kept, interior columns / rows removed) and
## moves the HQ to the new right edge. reset() goes back to the base (other scenes).

## Sizes offered in Settings (columns x rows), first = the base / standard.
const SIZES: Array[Vector2i] = [Vector2i(30, 14), Vector2i(25, 12), Vector2i(23, 11)]
const SETTING_KEY := "display/battlefield_size"
## Default choice on phones and tablets (index into SIZES), until the player picks one.
const MOBILE_DEFAULT := 2
const DEFAULT_BASE := Vector2i(30, 14)
## Kept on the left: the two staging columns (enemies enter there).
const LEFT_COLUMNS := 2
## Kept on the right: the HQ strip and the HQ itself (from base columns - 2 on).
const RIGHT_COLUMNS := 2
const LAYERS := ["Background", "WarGround", "Path", "GroundSurround", "GroundSurroundPath"]

## The size in play (columns, rows); ZERO = base (nothing applied).
static var active := Vector2i.ZERO
static var _base := Vector2i.ZERO


## The base battlefield from GameLevels.json ("BattlefieldBase"), or 30 x 14.
static func base_size() -> Vector2i:
	if _base != Vector2i.ZERO:
		return _base
	_base = DEFAULT_BASE
	var data := GameLevelData.get_shared()
	var raw: Variant = data.raw if data else null
	var spec: Variant = (raw as Dictionary).get("BattlefieldBase") if raw is Dictionary else null
	if spec is Dictionary:
		var cols: Variant = spec.get("Columns")
		var rows: Variant = spec.get("Rows")
		if (cols is int or cols is float) and (rows is int or rows is float) and int(cols) > LEFT_COLUMNS + RIGHT_COLUMNS and int(rows) > 1:
			_base = Vector2i(int(cols), int(rows))
	return _base


## The size chosen in Settings (columns, rows).
static func chosen_size() -> Vector2i:
	var tree := Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null(^"Settings") if tree else null
	var index := int(settings.call("get_value", SETTING_KEY)) if settings else 0
	var size := SIZES[clampi(index, 0, SIZES.size() - 1)]
	# Sizes are written for the default base; keep the same rows / columns shape for
	# another base (scaled by its row count).
	var base := base_size()
	if base == DEFAULT_BASE or index == 0:
		return base if index == 0 else size
	var rows := maxi(2, roundi(float(size.y) / DEFAULT_BASE.y * base.y))
	var cols := maxi(LEFT_COLUMNS + RIGHT_COLUMNS + 1, roundi(float(size.x) / DEFAULT_BASE.x * base.x))
	return Vector2i(cols, rows)


static func current() -> Vector2i:
	return active if active != Vector2i.ZERO else base_size()


## How much bigger the battlefield is drawn than the base (1 = base).
static func display_scale() -> float:
	return float(base_size().y) / float(current().y)


## Ground enemies' travel speed multiplier: the crossing (columns between the staging
## columns and the HQ) relative to the base crossing.
static func speed_factor() -> float:
	var base := base_size().x - LEFT_COLUMNS - RIGHT_COLUMNS
	var now := current().x - LEFT_COLUMNS - RIGHT_COLUMNS
	return float(now) / float(maxi(base, 1))


## Field area relative to the base field area (ground captured is measured against
## the base area: captured tiles / (battlefield tiles / capture_scale)).
static func capture_scale() -> float:
	var base := base_size()
	var now := current()
	return float(now.x * now.y) / float(maxi(base.x * base.y, 1))


## Back to the base size (a scene without the setting, e.g. the teaser).
static func reset() -> void:
	active = Vector2i.ZERO


## Rebuilds `war_scene`'s map for the chosen size (before any enemy spawns).
static func apply(war_scene: Node) -> void:
	var base := base_size()
	var size := chosen_size()
	active = size
	if size == base:
		return
	var remove := base - size  # columns, rows taken out of the interior
	var right_start := base.x - RIGHT_COLUMNS
	for layer_name in LAYERS:
		var layer := war_scene.get_node_or_null(layer_name) as TileMapLayer
		if layer:
			_rebuild_layer(layer, right_start, base.y, remove)
	# The HQ (under WarGround) to the new right edge, scaled so it still fills the
	# field's height (it is drawn display_scale bigger, so its screen size is the same).
	var sector := war_scene.find_child("Area2D_sector", true, false) as Node2D
	if sector:
		var tile := 64.0
		var ground := sector.get_parent() as TileMapLayer
		if ground and ground.tile_set:
			tile = float(ground.tile_set.tile_size.x)
		var s := float(size.y) / float(base.y)
		var right_gap := base.x * tile - sector.position.x  # base: HQ origin to the field's right edge
		sector.scale *= s
		sector.position.x = size.x * tile - right_gap * s


## Cells left of `right_start` and above `bottom_start` stay where they are; cells from
## `right_start` / `bottom_start` on shift left / up by `remove`; interior cells that no
## longer fit are dropped. Cells outside the field (negative rows, the left edge) stay.
static func _rebuild_layer(layer: TileMapLayer, right_start: int, bottom_start: int, remove: Vector2i) -> void:
	var cells: Array[Array] = []
	for cell in layer.get_used_cells():
		var target := cell
		if cell.x >= right_start:
			target.x -= remove.x
		elif cell.x >= LEFT_COLUMNS and cell.x >= right_start - remove.x:
			continue  # interior column that no longer fits
		if cell.y >= bottom_start:
			target.y -= remove.y
		elif cell.y >= 0 and cell.y >= bottom_start - remove.y:
			continue  # interior row that no longer fits
		cells.append([target, layer.get_cell_source_id(cell), layer.get_cell_atlas_coords(cell), layer.get_cell_alternative_tile(cell)])
	layer.clear()
	for c in cells:
		layer.set_cell(c[0], c[1], c[2], c[3])

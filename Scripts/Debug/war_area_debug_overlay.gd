extends Node2D
## Debug overlay for the war areas. F3 (fn+F3 on a Mac) shows / hides it together with
## the defender overlay; Ctrl+F3 or Shift+F3 toggles it alone (macOS keeps Ctrl+F3 for
## "Move focus to the Dock"). Off by default, no gameplay effect. Draws, live, the
## rectangles the game works with:
##   BATTLEFIELD   where ground enemies move and are kept (WarGround.get_battlefield_rect)
##   SPAWN / ENTRY the rows enemies spawn in, the entry edge, and the off-screen strip
##                 left of it they drive in from (WarGround spawn area / entry depth)
##   PLACEMENT     where defenders can be placed (WeaponPlacementManager.get_placement_rect),
##                 with the road (Path) tiles in it most weapons can't be placed on
##   SKY           where aircraft fly; the dashed line is where they wrap around
##   SECTOR        the base enemies attack (the sector's collision shape)
## Each has a fill, an outline and a label with its position and size (global px).
## Works next to the F3 defender overlay (which ignores Ctrl+F3 / Shift+F3).
## (The overlay node sits in WarScene, next to WarGround; see war_scene.gd.)

const TOGGLE_KEY := KEY_F3
## Aircraft wrap this far outside the visible sky (helicopter_gunship._wrap_around).
const SKY_WRAP_MARGIN := 64.0

const BATTLEFIELD_COLOR := Color(0.2, 0.95, 0.35)
const SPAWN_COLOR := Color(1.0, 0.6, 0.1)
const PLACEMENT_COLOR := Color(0.25, 0.6, 1.0)
const PATH_COLOR := Color(0.9, 0.3, 0.5)
const SKY_COLOR := Color(0.75, 0.4, 1.0)
const SECTOR_COLOR := Color(1.0, 0.2, 0.2)


func _ready() -> void:
	z_index = 99
	visible = false
	set_process(false)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TOGGLE_KEY:
		if event.ctrl_pressed or event.shift_pressed:
			visible = not visible  # the areas alone
		else:
			visible = not _defender_overlay_visible()  # F3: together with the defender overlay
		set_process(visible)
		queue_redraw()
		print("[WarAreaDebug] overlay %s" % ("ON" if visible else "OFF"))


## The F3 defender overlay's state before this F3 press is handled by it (siblings get the
## event in either order, so its current state is read and the new one derived).
func _defender_overlay_visible() -> bool:
	var other := get_parent().get_node_or_null("DefenderDebugOverlay") if get_parent() else null
	if other == null:
		return visible
	# If it already handled this press it shows the new state: follow it directly.
	return not other.visible if other.get_meta("handled_frame", -1) == Engine.get_process_frames() else other.visible


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var war_scene := get_parent()
	var ground := war_scene.get("war_ground") as TileMapLayer if war_scene else null
	if ground == null:
		return
	var legend: PackedStringArray = []
	# Sky first (largest, underneath the others).
	var sky := get_sky_rect()
	_area(sky, SKY_COLOR, "", 0.04)
	_dashed_rect(_local(sky.grow(SKY_WRAP_MARGIN)), SKY_COLOR)
	# (its label goes bottom-right: the top-left corner is shared with the placement grid)
	var sky_local: Rect2 = _local(sky)
	_label(sky_local.end - Vector2(420, 40), "SKY (aircraft; dashed = wrap edge)  %s" % _describe(sky), SKY_COLOR)
	legend.append("SKY")
	# Where defenders can be placed (as the placement manager decides), road tiles in it marked.
	var placement := get_placement_rect(ground)
	if placement.has_area():
		var path := war_scene.find_child("Path", true, false) as TileMapLayer
		if path and path.tile_set:
			var size := Vector2(path.tile_set.tile_size)
			for cell in path.get_used_cells():
				var rect := path.global_transform * Rect2(Vector2(cell) * size, size)
				if placement.intersects(rect):
					draw_rect(_local(rect), Color(PATH_COLOR, 0.25), true)
		_dashed_rect(_local(placement.grow(-4.0)), PLACEMENT_COLOR)
		_label(_local(placement).position + Vector2(6, 86), "PLACEMENT (defenders, dashed blue)  %s" % _describe(placement), PLACEMENT_COLOR)
		legend.append("PLACEMENT")
	# Battlefield: where ground enemies move.
	_area(ground.get_battlefield_rect(), BATTLEFIELD_COLOR, "BATTLEFIELD (enemies move)", 0.07)
	legend.append("BATTLEFIELD")
	# Spawn rows, entry edge and the off-screen entry strip.
	var spawn := get_spawn_rect(ground)
	_outline(_local(spawn), SPAWN_COLOR, 3.0)
	var edge_x := spawn.position.x
	if ground.has_method("_entry_edge_x"):
		edge_x = ground.to_global(Vector2(ground._entry_edge_x(ground._get_spawn_area()), 0.0)).x
	var depth: float = maxf(ground.get_entry_depth(), 64.0) if ground.has_method("get_entry_depth") else 64.0
	var entry := Rect2(edge_x - depth, spawn.position.y, depth, spawn.size.y)
	_hatch(_local(entry), SPAWN_COLOR)
	draw_line(_local(Vector2(edge_x, spawn.position.y)), _local(Vector2(edge_x, spawn.end.y)), SPAWN_COLOR, 3.0)
	_label(_local(entry).position + Vector2(4, -6), "SPAWN / ENTRY  %s" % _describe(entry), SPAWN_COLOR)
	_label(_local(spawn).position + Vector2(6, 64), "SPAWN ROWS  %s" % _describe(spawn), SPAWN_COLOR)
	legend.append("SPAWN/ENTRY")
	# The sector (the base enemies attack).
	var sector := get_sector_rect(war_scene.get("sector"))
	if sector.has_area():
		_area(sector, SECTOR_COLOR, "SECTOR (base)", 0.18)
		legend.append("SECTOR")
	var font := ThemeDB.fallback_font
	var screen: Rect2 = _local(sky)
	var corner := Vector2(screen.position.x + 12, screen.end.y - 70)
	draw_string_outline(font, corner, "WAR AREA DEBUG (Ctrl/Shift+F3)  " + "  ".join(legend), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.85))
	draw_string(font, corner, "WAR AREA DEBUG (Ctrl/Shift+F3)  " + "  ".join(legend), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.YELLOW)


# --- The areas (global rects) --------------------------------------------------------

## The visible area aircraft fly in (as helicopter_gunship._sky_rect computes it).
func get_sky_rect() -> Rect2:
	var viewport := get_viewport()
	return viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()


## Where defenders can be placed: the placement manager's area (the battlefield).
func get_placement_rect(ground: TileMapLayer) -> Rect2:
	var manager := get_tree().get_first_node_in_group(&"weapon_placement_manager")
	if manager and manager.has_method("get_placement_rect"):
		var rect: Rect2 = manager.get_placement_rect()
		if rect.has_area():
			return rect
	return ground.get_battlefield_rect()


## A TileMapLayer's painted cells as a global rect.
func get_layer_rect(layer: TileMapLayer) -> Rect2:
	var cells := layer.get_used_rect()
	var size := Vector2(layer.tile_set.tile_size) if layer.tile_set else Vector2(64, 64)
	return layer.global_transform * Rect2(Vector2(cells.position) * size, Vector2(cells.size) * size)


## The rows new enemies spawn in, as a global rect.
func get_spawn_rect(ground: TileMapLayer) -> Rect2:
	var cells: Rect2i = ground._get_spawn_area() if ground.has_method("_get_spawn_area") else ground.get_used_rect()
	var size := Vector2(ground.tile_set.tile_size) if ground.tile_set else Vector2(64, 64)
	return ground.global_transform * Rect2(Vector2(cells.position) * size, Vector2(cells.size) * size)


## The sector's collision shape as a global rect (empty without a rectangle shape).
func get_sector_rect(sector: Node) -> Rect2:
	if not sector is Node2D:
		return Rect2()
	for child in sector.get_children():
		if child is CollisionShape2D and child.shape is RectangleShape2D:
			var half: Vector2 = (child.shape as RectangleShape2D).size * 0.5
			return child.global_transform * Rect2(-half, half * 2.0)
	return Rect2()


# --- Drawing ---------------------------------------------------------------------------

func _local(value: Variant) -> Variant:
	if value is Rect2:
		var rect := value as Rect2
		return Rect2(to_local(rect.position), to_local(rect.end) - to_local(rect.position)).abs()
	return to_local(value)


func _area(rect: Rect2, color: Color, title: String, fill: float) -> void:
	var local: Rect2 = _local(rect)
	draw_rect(local, Color(color, fill), true)
	_outline(local, color, 2.0)
	if title != "":
		_label(local.position + Vector2(6, 42), "%s  %s" % [title, _describe(rect)], color)  # below the F3 header


func _outline(rect: Rect2, color: Color, width: float) -> void:
	draw_rect(rect, Color(color, 0.95), false, width)


func _dashed_rect(rect: Rect2, color: Color) -> void:
	var corners := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	for i in 4:
		draw_dashed_line(corners[i], corners[(i + 1) % 4], Color(color, 0.8), 2.0, 12.0)


func _hatch(rect: Rect2, color: Color) -> void:
	draw_rect(rect, Color(color, 0.12), true)
	_outline(rect, color, 2.0)
	var step := 18.0
	var x := rect.position.x - rect.size.y
	while x < rect.end.x:
		var a := Vector2(maxf(x, rect.position.x), rect.position.y + maxf(0.0, rect.position.x - x))
		var b := Vector2(minf(x + rect.size.y, rect.end.x), rect.end.y - maxf(0.0, x + rect.size.y - rect.end.x))
		if a.x < b.x:
			draw_line(a, b, Color(color, 0.35), 1.5)
		x += step


## Kept inside the visible screen, so labels of areas that start off-screen still show.
func _label(at: Vector2, text: String, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var screen: Rect2 = _local(get_sky_rect())
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	at.x = clampf(at.x, screen.position.x + 6.0, maxf(screen.position.x + 6.0, screen.end.x - width - 6.0))
	at.y = clampf(at.y, screen.position.y + 18.0, screen.end.y - 6.0)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.85))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


func _describe(rect: Rect2) -> String:
	return "(%d, %d)  %d×%d px" % [rect.position.x, rect.position.y, rect.size.x, rect.size.y]

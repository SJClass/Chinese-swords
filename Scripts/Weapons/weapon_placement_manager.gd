class_name WeaponPlacementManager
extends Node
## Weapon menu + drag-and-drop placement onto the battlefield grid.
##
## Flow: press a weapon in the menu -> ghost follows the pointer -> over the
## battlefield it snaps to the tile under the pointer, which is highlighted green
## (valid) or red (invalid) -> release on a valid tile to place the real weapon.
## Releasing somewhere invalid keeps the weapon on the pointer to try again (click or
## tap another tile); right-click, Esc, or pressing the weapon's card again cancels.
## Only a successful placement uses the weapon up and restarts its card's preparation.
##
## Which weapons the menu lists comes from GameLevels.json -> "Defenders"
## (GameManager.get_defenders()): every entry with isEnabled and isSelected both
## true, in file order, named by its WeaponName, ready after its creationTime
## (seconds; the card's preparation). Its SceneName (e.g. "SGun.tscn") picks the
## catalog's WeaponData whose weapon_scene has that file name; that WeaponData
## supplies the scene, icon and placement rules as before.
##
## Defender budget: a card only starts preparing once WarScene's
## Total_destroyed_enemy_health covers the defender's creation cost: the entry's
## CreationHealth in GameLevels.json (when it is a number >= 0), otherwise its health
## (WeaponData.get_health_cost(), its max_health) x creation_health_multiplier, used
## for eligibility, the "Need N" text and the claim alike; cards are re-checked whenever the
## budget changes (never rebuilt). Picking a ready card claims the cost (atomic
## check-and-deduct, WarScene.try_claim_defender); a cancelled pick refunds it and the
## card is READY again (nothing is used up until a placement succeeds). Without a
## budget owner (no WarScene above the battlefield) everything is affordable.
##
## Works the same for every weapon: only the WeaponData differs. Mouse and touch
## share the same path (emulated mouse events from touch are ignored so nothing is
## handled twice). The battlefield may sit inside nested SubViewports; pointer
## positions are converted through them automatically.

signal weapon_selected(data: WeaponData)
signal placement_started(data: WeaponData)
signal placement_confirmed(weapon: Node2D, data: WeaponData, tile: Vector2i)
signal placement_cancelled(data: WeaponData, reason: String)
## A drop was refused; placement continues and nothing was used up.
signal placement_invalid(data: WeaponData, reason: String)
## A placed (or pre-placed) weapon left the battlefield and freed its tiles.
signal weapon_removed(weapon: Node2D, tiles: Array[Vector2i])
## The share of the battlefield the enemy holds changed (get_captured_ratio(), 0..1).
signal captured_ratio_changed(ratio: float)
## The defenders' share of the game area changed (get_held_ratio(), 0..1): the stars.
signal held_ratio_changed(ratio: float)
## A card was pressed while the defender budget can't pay for it (cost = its creation cost).
signal weapon_unaffordable(data: WeaponData, cost: float)
## The shovel (RemoveButton) was picked up: a tap or release on a defender removes it.
signal removal_started
## The shovel was put down without removing anything.
signal removal_cancelled
## The player removed a defender; `refund` (its cost x the share of health it had left)
## went back to the budget. weapon_removed follows when it leaves the battlefield.
signal defender_removed(weapon: Node2D, refund: float)
## Whether any player-placed defender could be removed now (the shovel greys out when not).
signal removable_changed(any: bool)

## GameLevels.json -> Defenders entry keys.
const KEY_WEAPON_NAME := "WeaponName"
const KEY_SCENE_NAME := "SceneName"
const KEY_ENABLED := "isEnabled"
const KEY_SELECTED := "isSelected"
const KEY_CREATION_TIME := "creationTime"
const KEY_CREATION_HEALTH := "CreationHealth"
## The card picture: Defenders[].imageName, a file in ICON_DIR.
const KEY_IMAGE_NAME := "imageName"
const ICON_DIR := "res://assets/Icons-weapons/"
## The debug overlay (Ctrl/Shift+F3) finds the manager through this group.
const GROUP := &"weapon_placement_manager"

## Every weapon's settings. The JSON's Defenders choose which of them are listed.
@export var catalog: WeaponCatalog
## Level whose weapons are listed. Changing it refreshes the menu.
@export_range(1, 99) var current_level := 1:
	set(value):
		current_level = value
		if is_node_ready():
			refresh_weapon_list()

@export_group("Scene References")
## Container the weapon menu items are created in (HBoxContainer_wepons).
@export var weapon_list: Container
## Where the placement preview and tile highlight are drawn (the battlefield's world).
@export var placement_parent: Node
## Every successfully placed defender becomes a direct child of this node
## (WarGround), so it owns all battlefield defenders. Empty = placement_parent.
@export var defender_parent: Node
## Layer defining the grid and the battlefield's extent (must cover the whole map).
@export var grid_layer: TileMapLayer
## Road/path tiles; weapons whose rules don't allow_on_path can't go here.
@export var path_layer: TileMapLayer

@export_group("Behaviour")
## After an invalid release (bad tile, or outside the battlefield), keep the weapon
## on the pointer so another spot can be tried; nothing is used up. Off = an invalid
## release cancels placement instead (the card still returns to READY).
@export var keep_placing_after_invalid_release := true
## Card used for each weapon in the menu.
@export var menu_item_scene: PackedScene = preload("res://scenes/UI/weapon_menu_item.tscn")
## Also list weapons that unlock at later levels, shown locked.
@export var show_locked_weapons := true
## Creation cost = the defender's health x this (eligibility and the budget deducted
## when a ready card is picked). The defender's own health is not changed.
@export_range(0.0, 10.0, 0.1) var creation_health_multiplier := 2.0

@export_group("Look")
@export var valid_color := Color(0.45, 1.0, 0.45)
@export var invalid_color := Color(1.0, 0.35, 0.3)
@export_range(0.1, 1.0, 0.05) var preview_opacity := 0.7
## Show the ground each side holds (CapturedArea): red where the enemy holds it, blue
## where the defenders do (most defenders may only be placed on blue). Off = no
## ground rule at all.
@export var show_captured_area := true

var _selected: WeaponData
var _placing := false
var _preview: Node2D
## Firing range under the drag preview, and the ring shown for a tapped defender.
var _range_ring: RangeRing
var _tap_ring: RangeRing
## Seconds a tapped defender shows its range.
const TAP_RING_TIME := 2.0
var _drag_icon: Node2D
var _drag_layer: CanvasLayer
var _highlight: TileHighlight
var _captured_area: CapturedArea
var _has_tile := false
var _current_tile := Vector2i.ZERO
var _validation := {"ok": false, "reason": ""}
## tile (Vector2i) -> weapon occupying it
var _occupied := {}
## weapon_id -> remaining placements this level (-1 = unlimited)
var _remaining := {}
var _items := {}
## weapon_id -> WeaponName from the JSON (shown on the card).
var _menu_names := {}
## weapon_id -> creationTime from the JSON (seconds), or -1 when it is unusable.
var _creation_times := {}
## weapon_id -> CreationHealth from the JSON (the placement cost), when it is usable.
var _creation_costs := {}
## weapon_id -> card icon from the JSON imageName (absent when it can't be loaded).
var _menu_icons := {}
## Owner of the defender budget (WarScene), found above the battlefield nodes.
var _budget: Node
## Cost claimed for the weapon being placed (refunded if the pick is cancelled).
var _claimed_cost := 0.0
var _claimed_id: StringName
## SubViewportContainers between the root viewport and the battlefield, outermost first.
var _viewport_chain: Array[SubViewportContainer] = []
## Validation rules, run in order; each returns "" (pass) or a reason (fail).
var _placement_rules: Array[Callable] = []

## Removing defenders (the shovel): see "Removing defenders" below.
var _removing := false
## Defenders the player placed: weapon -> its WeaponData / its tiles. Only these can be
## removed (a defender built into the level by hand cost nothing).
var _placed_data := {}
var _placed_tiles := {}
## Instance ids of defenders the player is removing (BattleVoice: not "defender lost").
var _player_removed := {}
var _remove_target: Node2D
var _remove_cursor: Sprite2D
var _remove_label: Label


func _ready() -> void:
	add_to_group(GROUP)
	_placement_rules = [
		_rule_inside_battlefield,
		_rule_allowed_tile_type,
		_rule_not_occupied,
		_rule_not_blocked,
		_rule_not_captured,
		_rule_not_burning,
	]
	var has_grid := _resolve_scene_references()
	_connect_budget()
	refresh_weapon_list()
	if not has_grid:
		# The menu still shows; only placing on the field is off.
		set_process_input(false)
		return
	_viewport_chain = _build_viewport_chain()
	_create_highlight()
	_create_captured_area()
	_create_drag_layer()
	# Weapons already in the level join the "defender" group in their own _ready.
	_register_existing_weapons.call_deferred()


# --- Menu ------------------------------------------------------------------

## Rebuilds the menu for current_level (e.g. after unlocking a weapon).
func refresh_weapon_list() -> void:
	if _placing:
		_cancel_placement("menu refreshed")
	_create_weapon_list(_load_available_weapons())


## Weapons to list: the JSON Defenders entries with isEnabled and isSelected both
## true (in JSON order), as catalog WeaponData; of those, the ones available at
## current_level, plus locked ones when show_locked_weapons is on.
func _load_available_weapons() -> Array[WeaponData]:
	_menu_names.clear()
	_creation_times.clear()
	_creation_costs.clear()
	_menu_icons.clear()
	if catalog == null:
		push_warning("WeaponPlacementManager: no catalog assigned.")
		return []
	var listed: Array[WeaponData] = []
	for entry in GameManager.get_defenders():
		var data := _weapon_for_defender(entry)
		if data == null or _menu_names.has(data.weapon_id):
			continue
		if show_locked_weapons or data.is_available_at(current_level):
			listed.append(data)
			_menu_names[data.weapon_id] = entry[KEY_WEAPON_NAME]
			_creation_times[data.weapon_id] = _creation_time_of(entry)
			var cost: Variant = entry.get(KEY_CREATION_HEALTH)
			if (cost is int or cost is float) and is_finite(cost) and cost >= 0:
				_creation_costs[data.weapon_id] = float(cost)
			var icon := _icon_of(entry)
			if icon:
				_menu_icons[data.weapon_id] = icon
			if not _remaining.has(data.weapon_id):
				_remaining[data.weapon_id] = data.quantity
	return listed


## The entry's creationTime in seconds (0 = ready at once), or -1 with a warning
## when it is missing or not a number >= 0 (the card then keeps its fallback).
func _creation_time_of(entry: Dictionary) -> float:
	var value: Variant = entry.get(KEY_CREATION_TIME)
	if (value is int or value is float) and is_finite(value) and value >= 0:
		return float(value)
	push_warning("WeaponPlacementManager: Defenders entry \"%s\" (DefenderId %s) has no valid %s (%s); its card uses the fallback preparation time." \
		% [entry.get(KEY_WEAPON_NAME, "?"), entry.get("DefenderId", "?"), KEY_CREATION_TIME, JSON.stringify(value)])
	return -1.0


## The entry's card icon: ICON_DIR + imageName. Null (with a warning) when the key is
## missing or the file isn't there; the card then draws the defender's own sprites.
func _icon_of(entry: Dictionary) -> Texture2D:
	var image_name: Variant = entry.get(KEY_IMAGE_NAME)
	if not image_name is String or (image_name as String).strip_edges() == "":
		push_warning("WeaponPlacementManager: Defenders entry \"%s\" has no %s; its card shows the defender's sprites." \
			% [entry.get(KEY_WEAPON_NAME, "?"), KEY_IMAGE_NAME])
		return null
	var path := ICON_DIR.path_join((image_name as String).strip_edges())
	var texture: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	if texture == null:
		push_warning("WeaponPlacementManager: Defenders entry \"%s\": %s \"%s\" not found at %s; its card shows the defender's sprites." \
			% [entry.get(KEY_WEAPON_NAME, "?"), KEY_IMAGE_NAME, image_name, path])
	return texture


## The catalog weapon for one JSON Defenders entry, or null when it isn't listed
## (isEnabled / isSelected not both true) or can't be used (reported, then skipped).
func _weapon_for_defender(entry: Variant) -> WeaponData:
	if not entry is Dictionary:
		push_warning("WeaponPlacementManager: a Defenders entry isn't an object; skipped.")
		return null
	# Real JSON booleans only: "false" (a string) or 1 never count as true.
	if not (entry.get(KEY_ENABLED) is bool and entry.get(KEY_SELECTED) is bool):
		push_warning("WeaponPlacementManager: Defenders entry %s needs boolean %s and %s; skipped." % [entry.get(KEY_SCENE_NAME, "?"), KEY_ENABLED, KEY_SELECTED])
		return null
	if not (entry[KEY_ENABLED] and entry[KEY_SELECTED]):
		return null
	var weapon_name: Variant = entry.get(KEY_WEAPON_NAME)
	var scene_name: Variant = entry.get(KEY_SCENE_NAME)
	if not weapon_name is String or (weapon_name as String).strip_edges() == "" or not scene_name is String:
		push_warning("WeaponPlacementManager: Defenders entry %s needs %s and %s; skipped." % [entry, KEY_WEAPON_NAME, KEY_SCENE_NAME])
		return null
	for data in catalog.weapons:
		if data and data.weapon_scene and data.weapon_scene.resource_path.get_file() == scene_name:
			return data
	push_warning("WeaponPlacementManager: no catalog weapon uses scene \"%s\" (Defenders entry \"%s\"); skipped." % [scene_name, weapon_name])
	return null


func _create_weapon_list(weapons: Array[WeaponData]) -> void:
	if weapon_list == null:
		return
	for child in weapon_list.get_children():
		weapon_list.remove_child(child)
		child.queue_free()
	_items.clear()
	for data in weapons:
		var item := menu_item_scene.instantiate() as WeaponMenuItem
		# Set up before entering the tree so preparation starts with this weapon's time.
		item.setup(data, _remaining.get(data.weapon_id, -1), not data.is_available_at(current_level), _creation_times.get(data.weapon_id, -1.0))
		item.weapon_name = _menu_names.get(data.weapon_id, "")
		item.weapon_icon = _menu_icons.get(data.weapon_id)
		item.health_cost = _creation_cost(data)
		item.set_affordable(_can_afford(data))
		item.weapon_selected.connect(_select_weapon)
		item.placement_cancel_requested.connect(func(_d): _cancel_placement("cancelled by player"))
		item.unaffordable_pressed.connect(func(d, cost): weapon_unaffordable.emit(d, cost))
		weapon_list.add_child(item)
		_items[data.weapon_id] = item


# --- Defender budget -------------------------------------------------------

## The WarScene (or anything with try_claim_defender) above the battlefield nodes.
func _connect_budget() -> void:
	for start in [defender_parent, placement_parent, grid_layer]:
		var node: Node = start
		while node and _budget == null:
			if node.has_method("try_claim_defender") and node.has_signal("destroyed_enemy_health_changed"):
				_budget = node
			node = node.get_parent()
	if _budget:
		_budget.destroyed_enemy_health_changed.connect(_on_budget_changed.unbind(1))


## What a defender costs from the budget: its JSON CreationHealth, or (without one)
## its health x creation_health_multiplier.
func _creation_cost(data: WeaponData) -> float:
	if _creation_costs.has(data.weapon_id):
		return _creation_costs[data.weapon_id]
	return data.get_health_cost() * creation_health_multiplier


func _can_afford(data: WeaponData) -> bool:
	return _budget == null or _budget.can_afford_defender(_creation_cost(data))


## Every card is told whether it is affordable now (cards and timers are kept).
func _on_budget_changed() -> void:
	for item in _items.values():
		if is_instance_valid(item):
			item.set_affordable(_can_afford(item.weapon_data))


## Deducts the weapon's cost once, when a ready card is picked. False = too poor.
func _claim(data: WeaponData) -> bool:
	_claimed_cost = 0.0
	if _budget == null:
		return true
	var cost := _creation_cost(data)
	if not _budget.try_claim_defender(data.weapon_id, cost):
		return false
	_claimed_cost = cost
	_claimed_id = data.weapon_id
	return true


## Adds a validation rule: a Callable(data: WeaponData, tiles: Array[Vector2i]) -> String
## returning "" when placement is allowed, or the reason it isn't.
func add_placement_rule(rule: Callable) -> void:
	_placement_rules.append(rule)


# --- Selection & preview ---------------------------------------------------

## Called when a menu card reports it was picked (cards only report when ready).
func _select_weapon(data: WeaponData) -> void:
	cancel_removal()
	if _placing:
		_cancel_placement("another weapon selected")
	var item: WeaponMenuItem = _items.get(data.weapon_id)
	if not data.is_available_at(current_level) or _remaining.get(data.weapon_id, -1) == 0 or not _claim(data):
		if item:
			item.cancel_placement()
		return
	_selected = data
	# The card locks and restarts its preparation now that the weapon has been taken.
	if item:
		item.start_placement()
	weapon_selected.emit(data)
	_start_weapon_placement(data)


func _start_weapon_placement(data: WeaponData) -> void:
	_placing = true
	_has_tile = false
	_create_placement_preview(data)
	placement_started.emit(data)
	_update_placement_position(get_viewport().get_mouse_position())


## Two inert copies of the weapon: one in the battlefield that snaps to tiles, and
## one on an overlay that follows the pointer while it's off the battlefield.
func _create_placement_preview(data: WeaponData) -> void:
	_remove_placement_preview()
	_preview = WeaponVisuals.build_visual_copy(data.weapon_scene)
	_preview.name = "PlacementPreview"
	_preview.z_index = 60
	_preview.visible = false
	placement_parent.add_child(_preview)
	# Its firing range (GameLevels.json), under the preview while it is on the field.
	var reach := RangeRing.range_of_scene(data.weapon_scene.resource_path) if data.weapon_scene else Vector2.ZERO
	if reach.x > 0.0:
		_range_ring = RangeRing.new()
		_range_ring.name = "PlacementRange"
		_range_ring.top_level = true
		_range_ring.z_index = 59
		_range_ring.radius = reach.x
		_range_ring.min_radius = reach.y
		_range_ring.visible = false
		placement_parent.add_child(_range_ring)

	_drag_icon = WeaponVisuals.build_visual_copy(data.weapon_scene)
	_drag_icon.name = "DragIcon"
	_drag_icon.modulate.a = preview_opacity
	# Same size as the battlefield draws it (BattlefieldLayer may be scaled up).
	_drag_icon.scale *= grid_layer.get_canvas_transform().get_scale().x if grid_layer else 1.0
	_drag_layer.add_child(_drag_icon)


func _remove_placement_preview() -> void:
	for node in [_preview, _drag_icon, _range_ring]:
		if is_instance_valid(node):
			node.queue_free()
	_preview = null
	_drag_icon = null
	_range_ring = null


# --- Pointer input ---------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _removing:
		_removal_input(event)
		return
	if not _placing:
		if _is_pointer_release(event):
			_show_range_of_tapped(event.position)
		return

	if _is_pointer_motion(event):
		_update_placement_position(event.position)
	elif _is_pointer_release(event):
		# Not marked as handled: the menu button that started the drag must also see
		# the release, or it stays "held" and won't respond to the next press.
		_update_placement_position(event.position)
		_confirm_placement()
	elif _is_cancel(event):
		_cancel_placement("cancelled by player")
		get_viewport().set_input_as_handled()


## A tap on a placed defender shows its range for TAP_RING_TIME (the tap still goes on
## to whatever else handles it).
func _show_range_of_tapped(screen_position: Vector2) -> void:
	if grid_layer == null:
		return
	var world: Variant = _screen_to_world(screen_position)
	if world == null:
		return
	var weapon: Variant = _occupied.get(_get_tile_under_pointer(world))
	if not (is_instance_valid(weapon) and weapon is Node2D):
		return
	var reach := RangeRing.range_of_defender(weapon)
	if reach.x <= 0.0:
		return
	if not is_instance_valid(_tap_ring):
		_tap_ring = RangeRing.new()
		_tap_ring.name = "DefenderRange"
		_tap_ring.top_level = true
		_tap_ring.z_index = 59
		placement_parent.add_child(_tap_ring)
	_tap_ring.radius = reach.x
	_tap_ring.min_radius = reach.y
	_tap_ring.global_position = (weapon as Node2D).global_position
	_tap_ring.flash_for(TAP_RING_TIME)


func _is_pointer_motion(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		return event.device != InputEvent.DEVICE_ID_EMULATION
	return event is InputEventScreenDrag and event.index == 0


func _is_pointer_release(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.device != InputEvent.DEVICE_ID_EMULATION \
			and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	return event is InputEventScreenTouch and event.index == 0 and not event.pressed


func _is_cancel(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		return true
	return event.is_action_pressed("ui_cancel")


## `screen_position` is in the root viewport's coordinates (as in _input events).
func _update_placement_position(screen_position: Vector2) -> void:
	if _drag_icon:
		_drag_icon.position = screen_position

	var world: Variant = _screen_to_world(screen_position)
	if world == null:
		_has_tile = false
		_clear_tile_highlight()
	else:
		_current_tile = _get_tile_under_pointer(world)
		_has_tile = true
		_validation = _validate_placement(_selected, _current_tile)
		_highlight_tile(_current_tile)
	_update_preview_state()


## Converts a root-viewport position into battlefield world coordinates through every
## SubViewportContainer in between. Returns null when the pointer isn't over it.
func _screen_to_world(screen_position: Vector2) -> Variant:
	var point := screen_position
	for container in _viewport_chain:
		var local := container.get_global_transform_with_canvas().affine_inverse() * point
		if not Rect2(Vector2.ZERO, container.size).has_point(local):
			return null
		if container.stretch:
			local /= float(container.stretch_shrink)
		point = local
	# Screen -> world through the grid's own canvas (BattlefieldLayer's scale included).
	var world := grid_layer.get_canvas_transform().affine_inverse() * point
	if not _visible_world_rect().has_point(world):
		return null
	return world


## Fills Scene References left empty in the Inspector (they can get dropped when
## game.tscn is re-saved or the battlefield is restructured) with the battlefield's
## usual layers: Background (grid), WarGround (defenders), Path. Each is looked up by
## name under placement_parent, then anywhere in the WarScene above it. Returns false
## when there is still no grid, so placement stays off instead of failing.
func _resolve_scene_references() -> bool:
	if grid_layer == null:
		grid_layer = _find_battlefield_node("Background") as TileMapLayer
	if defender_parent == null:
		defender_parent = _find_battlefield_node("WarGround")
	if path_layer == null:
		path_layer = _find_battlefield_node("Path") as TileMapLayer
	if grid_layer == null:
		push_error("WeaponPlacementManager: grid_layer is not set and no Background layer was found; placement is disabled.")
		return false
	return true


func _find_battlefield_node(node_name: String) -> Node:
	if placement_parent == null:
		return null
	var found := placement_parent.find_child(node_name, true, false)
	if found:
		return found
	# The WarScene (owner of the defender budget) holding placement_parent.
	var node: Node = placement_parent
	while node and not node.has_method("try_claim_defender"):
		node = node.get_parent()
	return node.find_child(node_name, true, false) if node else null


func _build_viewport_chain() -> Array[SubViewportContainer]:
	var chain: Array[SubViewportContainer] = []
	var viewport := grid_layer.get_viewport()
	var root := get_tree().root
	while viewport and viewport != root:
		var container := viewport.get_parent() as SubViewportContainer
		if container == null:
			push_warning("WeaponPlacementManager: battlefield viewport isn't inside a SubViewportContainer.")
			break
		chain.push_front(container)
		viewport = container.get_viewport()
	return chain


func _visible_world_rect() -> Rect2:
	return grid_layer.get_canvas_transform().affine_inverse() * grid_layer.get_viewport().get_visible_rect()


# --- Grid ------------------------------------------------------------------

func _get_tile_under_pointer(world_position: Vector2) -> Vector2i:
	return grid_layer.local_to_map(grid_layer.to_local(world_position))


func _tile_size() -> Vector2:
	return Vector2(grid_layer.tile_set.tile_size) * grid_layer.global_scale


func _footprint_tiles(data: WeaponData, tile: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	var footprint := data.get_rules().footprint
	for x in maxi(footprint.x, 1):
		for y in maxi(footprint.y, 1):
			tiles.append(tile + Vector2i(x, y))
	return tiles


## World rectangle covered by the weapon's footprint at `tile`.
func _footprint_rect(data: WeaponData, tile: Vector2i) -> Rect2:
	var size := _tile_size()
	var top_left := grid_layer.to_global(grid_layer.map_to_local(tile)) - size * 0.5
	return Rect2(top_left, size * Vector2(data.get_rules().footprint.max(Vector2i.ONE)))


func _highlight_tile(tile: Vector2i) -> void:
	var color := valid_color if _validation.ok else invalid_color
	# The footprint is global; the highlight draws in its own space (the battlefield
	# need not sit at the origin, e.g. WarScene inside the game layout).
	_highlight.show_rect(_highlight.get_global_transform().affine_inverse() * _footprint_rect(_selected, tile), color)


func _clear_tile_highlight() -> void:
	if _highlight:
		_highlight.clear()


func _create_highlight() -> void:
	_highlight = TileHighlight.new()
	_highlight.name = "PlacementHighlight"
	_highlight.z_index = 55
	_highlight.visible = false
	placement_parent.add_child.call_deferred(_highlight)


## Red tiles of the ground the enemy has crossed, inside WarGround right after its
## GroundMarks (same z as the units, earlier in the draw order): above the map tiles
## and the tracks, under every unit and defender.
func _create_captured_area() -> void:
	var container := _defender_container()
	if not show_captured_area or container == null:
		return
	_captured_area = CapturedArea.new()
	_captured_area.name = "CapturedArea"
	_captured_area.grid_layer = grid_layer
	_captured_area.tile_color = invalid_color
	_captured_area.is_blocked = func(tile: Vector2i) -> bool:
		return _occupied.has(tile) and is_instance_valid(_occupied[tile])
	_captured_area.is_inside = _is_battlefield_tile
	_captured_area.dropped_soldier_died.connect(_on_dropped_soldier_died)
	_captured_area.captured_changed.connect(func(_count: int) -> void:
		captured_ratio_changed.emit(get_captured_ratio()))
	_captured_area.ground_changed.connect(func() -> void:
		held_ratio_changed.emit(get_held_ratio()))
	_add_captured_area.call_deferred(container)


## Same area as _rule_inside_battlefield: the tile centre inside the battlefield
## (WarGround.get_battlefield_rect), else a painted grid tile.
func _is_battlefield_tile(tile: Vector2i) -> bool:
	var area := get_placement_rect()
	if area.has_area():
		return area.has_point(grid_layer.to_global(grid_layer.map_to_local(tile)))
	return grid_layer.get_cell_source_id(tile) != -1


func _add_captured_area(container: Node) -> void:
	if not is_instance_valid(container) or not is_instance_valid(_captured_area):
		return
	container.add_child(_captured_area)
	var marks := container.get_node_or_null("GroundMarks")
	container.move_child(_captured_area, marks.get_index() + 1 if marks else 0)
	_seed_ground()


# --- Starting ground (red / blue) -------------------------------------------------

## Columns each side holds when the campaign starts (mission 1-1: half the base field
## each), one fewer every mission after that (campaign order), never below
## START_GROUND_MIN: 1-1 = 14, 1-2 = 13 ... 1-13 and every later mission = 2.
const START_GROUND_FIRST := 14
const START_GROUND_MIN := 2


## Columns of the BASE field each side starts with in the active mission: its
## GameLevels.json "StartGround" when set, else the campaign rule above.
func start_ground_columns() -> int:
	var active := GameLevelData.get_active_sub_level()
	if not active.is_empty() and int(active.get("start_ground", -1)) >= 1:
		return int(active.start_ground)
	var index := _campaign_index(active)
	if index < 1:
		return START_GROUND_MIN
	return maxi(START_GROUND_MIN, START_GROUND_FIRST + 1 - index)


## 1 for the first mission of the campaign (GameLevels.json order: stages, then their
## missions), 2 for the next ...; 0 when the mission isn't found.
static func _campaign_index(active: Dictionary) -> int:
	var data := GameLevelData.get_shared()
	if active.is_empty() or data == null:
		return 0
	var index := 0
	for level in data.levels:
		for sub in level.get("sub_levels", []):
			index += 1
			if int(sub.id) == int(active.id) and int(level.id) == int(active.level_id):
				return index
	return 0


## The battlefield's tiles as a rect (first tile, size); empty when there is none.
func _field_tile_rect() -> Rect2i:
	var area := get_placement_rect()
	if not area.has_area() or grid_layer == null:
		return Rect2i()
	var half := _tile_size() * 0.5
	var first := grid_layer.local_to_map(grid_layer.to_local(area.position + half))
	var last := grid_layer.local_to_map(grid_layer.to_local(area.end - half))
	var top_left := Vector2i(mini(first.x, last.x), mini(first.y, last.y))
	return Rect2i(top_left, (first - last).abs() + Vector2i.ONE)


## Paints the mission's starting ground: red columns from the game area's left edge
## (the enemy staging columns included), blue from its right edge (the HQ strip's
## edge; base field: 28 columns). The widths are written
## for the base field (BattlefieldLayout.base_size) and scaled to the size in play;
## when both sides meet (1-1) they split the field between them.
func _seed_ground(attempt := 0) -> void:
	if not is_instance_valid(_captured_area):
		return
	var field := _field_tile_rect()
	if field.size.x < 2:
		if attempt < 30:  # the battlefield isn't laid out yet
			get_tree().process_frame.connect(_seed_ground.bind(attempt + 1), CONNECT_ONE_SHOT)
		return
	# Smaller battlefield sizes keep the same share of the field.
	var base := BattlefieldLayout.base_size()
	var played := BattlefieldLayout.active if BattlefieldLayout.active != Vector2i.ZERO else base
	# The game area stops at the HQ strip (BattlefieldLayout.RIGHT_COLUMNS from the map's
	# right edge): the field's column under the barbed wire belongs to neither side.
	field.size.x = mini(field.size.x, played.x - BattlefieldLayout.RIGHT_COLUMNS - field.position.x)
	var columns := start_ground_columns()
	var scaled := maxi(START_GROUND_MIN, roundi(float(columns) * played.x / maxf(1.0, base.x)))
	var enemy := scaled
	var defender := scaled
	if enemy + defender >= field.size.x or columns >= START_GROUND_FIRST:
		enemy = field.size.x / 2
		defender = field.size.x - enemy
	_captured_area.seed(field, enemy, defender)
	print_verbose("Ground: field %d x %d tiles, start %d red / %d blue columns" % [field.size.x, field.size.y, enemy, defender])


func _create_drag_layer() -> void:
	_drag_layer = CanvasLayer.new()
	_drag_layer.name = "DragLayer"
	_drag_layer.layer = 100
	add_child(_drag_layer)


func _update_preview_state() -> void:
	if _preview:
		_preview.visible = _has_tile
		if _has_tile:
			_preview.global_position = _footprint_rect(_selected, _current_tile).get_center()
			var tint := valid_color if _validation.ok else invalid_color
			_preview.modulate = Color(tint, preview_opacity)
	if is_instance_valid(_range_ring):
		_range_ring.visible = _preview != null and _has_tile
		if _range_ring.visible:
			_range_ring.global_position = _preview.global_position
	if _drag_icon:
		# Off the battlefield the pointer carries the weapon; on it, the snapped ghost does.
		_drag_icon.visible = not _has_tile


# --- Validation ------------------------------------------------------------

## Runs every placement rule for the weapon's footprint at `tile`.
## Returns {"ok": bool, "reason": String}.
func _validate_placement(data: WeaponData, tile: Vector2i) -> Dictionary:
	var tiles := _footprint_tiles(data, tile)
	for rule in _placement_rules:
		var reason: String = rule.call(data, tiles)
		if reason != "":
			return {"ok": false, "reason": reason}
	return {"ok": true, "reason": ""}


## A tile is placeable when its centre lies inside the placement area (the battlefield
## enemies move in) and on screen. The grid layer only provides the tile size and
## coordinates, so how the map is painted (which layer holds the ground tiles) doesn't
## matter.
func _rule_inside_battlefield(_data: WeaponData, tiles: Array[Vector2i]) -> String:
	var visible_rect := _visible_world_rect()
	var area := get_placement_rect()
	for tile in tiles:
		var center := grid_layer.to_global(grid_layer.map_to_local(tile))
		if area.has_area():
			if not area.has_point(center):
				return "outside the battlefield"
		elif grid_layer.get_cell_source_id(tile) == -1:
			return "outside the battlefield"  # no battlefield to go by: painted grid tiles only
		if not visible_rect.has_point(center):
			return "outside the visible battlefield"
	return ""


## Where defenders can be placed (global): the battlefield enemies move in
## (WarGround.get_battlefield_rect). Empty when there is no battlefield; placement then
## falls back to the grid layer's painted tiles.
func get_placement_rect() -> Rect2:
	var ground := defender_parent if is_instance_valid(defender_parent) else null
	if ground and ground.has_method("get_battlefield_rect"):
		return ground.get_battlefield_rect()
	return Rect2()


## Share (0..1) of the game area the defenders hold (blue tiles / the game area's
## tiles, CapturedArea.field): what victory stars are rated on. 0 before the start
## ground is painted.
func get_held_ratio() -> float:
	if not is_instance_valid(_captured_area):
		return 0.0
	var total := _captured_area.get_field_tile_count()
	if total <= 0:
		return 0.0
	return clampf(float(_captured_area.get_held_tiles().size()) / total, 0.0, 1.0)


## Share (0..1) of the ground the enemy did NOT hold at the start that it holds now:
## (red tiles now - red tiles at the start) / (battlefield tiles - red tiles at the
## start), never below 0. Every mission starts at 0; saved with a victory as its
## GroundCaptured debrief value. Both counts come from the field in play, so the same push gives
## the same share on every battlefield size.
func get_captured_ratio() -> float:
	if not is_instance_valid(_captured_area) or grid_layer == null:
		return 0.0
	var total := _battlefield_tile_count()
	var start := _captured_area.start_captured_count
	if total - start <= 0:
		return 0.0
	var gained := _captured_area.get_captured_tiles().size() - start
	return clampf(float(gained) / float(total - start), 0.0, 1.0)


var _tile_count_rect := Rect2()
var _tile_count := 0


## Tiles inside the battlefield; counted again only when the battlefield rect changes.
func _battlefield_tile_count() -> int:
	var area := get_placement_rect()
	if not area.has_area():
		return 0
	if area == _tile_count_rect:
		return _tile_count
	var half := _tile_size() * 0.5
	var first := grid_layer.local_to_map(grid_layer.to_local(area.position + half))
	var last := grid_layer.local_to_map(grid_layer.to_local(area.end - half))
	var total := 0
	for x in range(mini(first.x, last.x), maxi(first.x, last.x) + 1):
		for y in range(mini(first.y, last.y), maxi(first.y, last.y) + 1):
			if _is_battlefield_tile(Vector2i(x, y)):
				total += 1
	_tile_count_rect = area
	_tile_count = total
	return total


func _rule_allowed_tile_type(data: WeaponData, tiles: Array[Vector2i]) -> String:
	if data.get_rules().allow_on_path or path_layer == null:
		return ""
	for tile in tiles:
		# Same grid assumed; convert through world space in case the layers differ.
		var path_tile := path_layer.local_to_map(path_layer.to_local(grid_layer.to_global(grid_layer.map_to_local(tile))))
		if path_layer.get_cell_source_id(path_tile) != -1:
			return "can't build on the road"
	return ""


func _rule_not_occupied(data: WeaponData, tiles: Array[Vector2i]) -> String:
	if data.get_rules().ignore_occupancy:
		return ""
	for tile in tiles:
		if _occupied.has(tile) and is_instance_valid(_occupied[tile]):
			return "tile already has a weapon"
	return ""


## Defenders that may be placed anywhere, captured ground included (and that take no
## ground).
const CAPTURED_GROUND_DEFENDERS := ["Mine.tscn", "TankTrap.tscn", "GroundMissile.tscn", "GroundMissileHeavy.tscn"]


## An air-dropped soldier died: every defender whose clearing area (footprint + Rank
## reach) touches a tile it captured clears its whole clearing area again. The
## captured-ground weapons (Mine, TankTrap, GroundMissile, GroundMissileHeavy) never clear.
func _on_dropped_soldier_died(tiles: Array[Vector2i]) -> void:
	if tiles.is_empty() or not is_instance_valid(_captured_area):
		return
	var soldier_tiles := {}
	for t in tiles:
		soldier_tiles[t] = true
	var footprints := {}  # weapon -> its tiles
	for tile in _occupied:
		var weapon: Variant = _occupied[tile]
		if is_instance_valid(weapon):
			if not footprints.has(weapon):
				footprints[weapon] = [] as Array[Vector2i]
			(footprints[weapon] as Array[Vector2i]).append(tile)
	for weapon in footprints:
		if String((weapon as Node).scene_file_path).get_file() in CAPTURED_GROUND_DEFENDERS:
			continue
		var footprint: Array[Vector2i] = footprints[weapon]
		var reach := CapturedArea.tiles_for_rank(GameManager.get_unit_entry(String((weapon as Node).scene_file_path).get_file()).get("Rank"))
		if _area_touches(footprint, reach, soldier_tiles):
			_captured_area.release_around(footprint, weapon)


static func _area_touches(footprint: Array[Vector2i], reach: int, tiles: Dictionary) -> bool:
	for tile in footprint:
		for dx in range(-reach, reach + 1):
			for dy in range(-reach, reach + 1):
				if tiles.has(tile + Vector2i(dx, dy)):
					return true
	return false


## Mine, TankTrap, GroundMissile and GroundMissileHeavy work on captured ground (by scene file).
func _works_on_captured_ground(data: WeaponData) -> bool:
	return data != null and data.weapon_scene != null \
		and String(data.weapon_scene.resource_path).get_file() in CAPTURED_GROUND_DEFENDERS


## Every other defender needs the defenders' own ground: all of its footprint tiles
## blue (CapturedArea.is_held). The captured-ground weapons (CAPTURED_GROUND_DEFENDERS:
## mines, ground missiles) may go anywhere (red, blue or neutral).
func _rule_not_captured(data: WeaponData, tiles: Array[Vector2i]) -> String:
	if not is_instance_valid(_captured_area) or _works_on_captured_ground(data):
		return ""
	for tile in tiles:
		if not _captured_area.is_held(tile):
			return "captured ground" if _captured_area.is_captured(tile) else "not your ground"
	return ""


## Burning ground left by the FlameTank (burn_patch.gd, group "burning_ground") can't be
## built on until the fire goes out.
func _rule_not_burning(data: WeaponData, tiles: Array[Vector2i]) -> String:
	var rect := _footprint_rect(data, tiles[0])
	for patch in get_tree().get_nodes_in_group(&"burning_ground"):
		if is_instance_valid(patch) and patch.has_method("blocks_rect") and patch.blocks_rect(rect):
			return "ground on fire"
	return ""


func _rule_not_blocked(data: WeaponData, tiles: Array[Vector2i]) -> String:
	var rules := data.get_rules()
	if not rules.check_physics_blockers or rules.ignore_occupancy:
		return ""
	var rect := _footprint_rect(data, tiles[0])
	var shape := RectangleShape2D.new()
	shape.size = rect.size - Vector2(8, 8)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, rect.get_center())
	query.collision_mask = rules.blocker_mask
	query.collide_with_areas = true
	query.collide_with_bodies = true
	var hits := grid_layer.get_world_2d().direct_space_state.intersect_shape(query, 1)
	return "blocked by %s" % hits[0].collider.name if not hits.is_empty() else ""


# --- Confirm / cancel ------------------------------------------------------

## Pointer released: place the weapon if the spot is valid, otherwise keep placing.
func _confirm_placement() -> void:
	_try_place_weapon()


func _try_place_weapon() -> void:
	if not _placing:
		return
	if not _has_tile:
		_on_invalid_placement("released outside the battlefield")
		return
	# Things may have moved onto the tile since the last pointer move.
	_validation = _validate_placement(_selected, _current_tile)
	if not _validation.ok:
		_on_invalid_placement(_validation.reason)
		return
	_on_successful_placement()


## Refused drop: no weapon is created and the card is not reset; the ghost stays
## on the pointer so the player can try another spot.
func _on_invalid_placement(reason: String) -> void:
	if not keep_placing_after_invalid_release:
		_cancel_placement(reason)
		return
	var item := _item_for(_selected)
	if item:
		item.on_invalid_placement(reason)
	if _has_tile:
		_highlight_tile(_current_tile)
	_update_preview_state()
	placement_invalid.emit(_selected, reason)


## Valid drop: the real weapon goes in, and only now does the card use it up and
## restart its preparation.
func _on_successful_placement() -> void:
	var data := _selected
	var tile := _current_tile
	var weapon := _place_weapon(data, tile)
	_end_placement(true)
	placement_confirmed.emit(weapon, data, tile)


func _cancel_placement(reason: String) -> void:
	if not _placing:
		return
	var data := _selected
	_end_placement(false)
	placement_cancelled.emit(data, reason)


func _end_placement(placed: bool) -> void:
	# A pick that didn't end in a placement gives its cost back (exactly once).
	if not placed and _claimed_cost > 0.0 and _budget:
		_budget.refund_defender(_claimed_id, _claimed_cost)
	_claimed_cost = 0.0
	_placing = false
	_has_tile = false
	_remove_placement_preview()
	_clear_tile_highlight()
	var item := _item_for(_selected)
	if item:
		if placed:
			item.finish_placement()
		else:
			item.cancel_placement()
	_selected = null


# --- Placing real weapons --------------------------------------------------

## Instantiates the real defender on the snapped tile (the same point the preview
## used) and adds it as a direct child of defender_parent (WarGround).
func _place_weapon(data: WeaponData, tile: Vector2i) -> Node2D:
	var container := _defender_container()
	var weapon := data.weapon_scene.instantiate() as Node2D
	var center := _footprint_rect(data, tile).get_center()
	# Global (battlefield) point -> the container's own space, set before entering the
	# tree so it never detects from the wrong spot.
	weapon.position = (container as Node2D).to_local(center) if container is Node2D else center
	container.add_child(weapon)
	if data.get_rules().occupies_tiles:
		_register_occupied_tile(_footprint_tiles(data, tile), weapon)
		_placed_data[weapon] = data
		_placed_tiles[weapon] = _footprint_tiles(data, tile)
		removable_changed.emit.call_deferred(has_removable_defender())
	# Takes the ground around it (Rank reach: red and neutral turn blue); the
	# captured-ground weapons don't.
	if is_instance_valid(_captured_area) and not _works_on_captured_ground(data):
		_captured_area.release_around(_footprint_tiles(data, tile), weapon)
	_consume_weapon(data)
	_activate_weapon(weapon)
	return weapon


func _register_occupied_tile(tiles: Array[Vector2i], weapon: Node2D) -> void:
	for tile in tiles:
		_occupied[tile] = weapon
	weapon.tree_exiting.connect(_on_weapon_removed.bind(weapon, tiles), CONNECT_ONE_SHOT)


func _on_weapon_removed(weapon: Node2D, tiles: Array[Vector2i]) -> void:
	for tile in tiles:
		if _occupied.get(tile) == weapon:
			_occupied.erase(tile)
	var was_placed := _placed_data.has(weapon)
	_placed_data.erase(weapon)
	_placed_tiles.erase(weapon)
	if weapon == _remove_target:
		_remove_target = null
	weapon_removed.emit(weapon, tiles)
	_player_removed.erase(weapon.get_instance_id())
	if was_placed and is_inside_tree():
		removable_changed.emit(has_removable_defender())


## Weapons run their own detection/attack logic from _ready; this just makes sure a
## placed weapon is switched on.
func _activate_weapon(weapon: Node2D) -> void:
	weapon.process_mode = Node.PROCESS_MODE_INHERIT
	if "enabled" in weapon:
		weapon.set("enabled", true)


func _consume_weapon(data: WeaponData) -> void:
	var remaining: int = _remaining.get(data.weapon_id, -1)
	if remaining > 0:
		_remaining[data.weapon_id] = remaining - 1
		if _items.has(data.weapon_id):
			_items[data.weapon_id].set_remaining(remaining - 1)


func _defender_container() -> Node:
	return defender_parent if is_instance_valid(defender_parent) else placement_parent


func _item_for(data: WeaponData) -> WeaponMenuItem:
	if data == null:
		return null
	var item: Variant = _items.get(data.weapon_id)
	return item if is_instance_valid(item) else null


## Weapons placed in the level by hand also occupy their tile.
func _register_existing_weapons() -> void:
	for node in get_tree().get_nodes_in_group("defender"):
		if node is Node2D and node.get_viewport() == grid_layer.get_viewport():
			var tile := _get_tile_under_pointer(node.global_position)
			if not _occupied.has(tile):
				var tiles: Array[Vector2i] = [tile]
				_register_occupied_tile(tiles, node)


# --- Removing defenders (the shovel) --------------------------------------------

## The shovel (RemoveButton) calls start_removal(); then the defender under a release
## (dragging the shovel) or under the next tap (tapping the shovel first) is dug out:
## remove_defender() gives refund_for() back to the budget (its creation cost x the
## share of health it has left), sinks and fades it, and frees its tiles. The ground
## it turned blue stays blue. A release or tap on empty battlefield ground, a
## right-click or Esc puts the shovel down; a release off the battlefield (on the
## shovel button itself) keeps it in hand. Only defenders the player placed can be
## removed, and not while they are being destroyed.

const SHOVEL_TEXTURE := preload("res://assets/UI/HUD/shovel.svg")
const REMOVE_FONT := preload("res://Fonts/BlackOpsOne-Regular.ttf")
@export_group("Removing (shovel)")
## Outline of the defender the shovel is over (red when it can't be removed).
@export var remove_color := Color(1.0, 0.62, 0.15)
## The "+N" refund shown above the shovel.
@export var refund_text_color := Color(0.5, 0.86, 0.35)
@export_range(8, 64, 1) var refund_font_size := 26
## Seconds a removed defender takes to sink and fade out.
@export_range(0.05, 2.0, 0.05) var remove_fade_time := 0.35
## The shovel cursor's size (shovel.svg is 96 px).
@export_range(0.2, 2.0, 0.05) var shovel_scale := 0.75
## The shovel's blade tip in shovel.svg (pixels): this point sits on the pointer.
@export var shovel_tip := Vector2(16.0, 90.0)


func is_removing() -> bool:
	return _removing


## True while at least one player-placed defender can be removed.
func has_removable_defender() -> bool:
	for weapon in _placed_data:
		if _can_remove(weapon):
			return true
	return false


## True when `weapon` is leaving because the player removed it (not destroyed).
func is_player_removal(weapon: Node) -> bool:
	return is_instance_valid(weapon) and _player_removed.has(weapon.get_instance_id())


func start_removal() -> void:
	if _removing or grid_layer == null or _drag_layer == null:
		return
	if _placing:
		_cancel_placement("shovel picked up")
	_removing = true
	_remove_target = null
	_create_remove_cursor()
	removal_started.emit()
	_update_removal(get_viewport().get_mouse_position())


func cancel_removal() -> void:
	if not _removing:
		return
	_end_removal()
	removal_cancelled.emit()


## What removing `weapon` now gives back: its creation cost x health left / max health
## (rounded). A defender without health (the Mine) counts as whole. 0 when it isn't
## a player-placed defender.
func refund_for(weapon: Node) -> float:
	var data: WeaponData = _placed_data.get(weapon) if is_instance_valid(weapon) else null
	if data == null:
		return 0.0
	return float(roundi(_creation_cost(data) * _health_share(weapon)))


## Removes a player-placed defender and refunds it. Returns the refund, or -1 when it
## can't be removed (nothing changes then).
func remove_defender(weapon: Node2D) -> float:
	if not _can_remove(weapon):
		return -1.0
	var data: WeaponData = _placed_data[weapon]
	var refund := refund_for(weapon)
	_player_removed[weapon.get_instance_id()] = true
	if _budget and refund > 0.0:
		_budget.refund_defender(data.weapon_id, refund)
	_give_back_use(data)
	defender_removed.emit(weapon, refund)
	_dig_out(weapon)
	removable_changed.emit(has_removable_defender())
	return refund


func _can_remove(weapon: Variant) -> bool:
	if not is_instance_valid(weapon) or not _placed_data.has(weapon):
		return false
	var node := weapon as Node
	if _player_removed.has(node.get_instance_id()) or not node.is_in_group(&"defender"):
		return false  # already going, or being destroyed (it left the group)
	return not ("health" in node) or float(node.get("health")) > 0.0


static func _health_share(weapon: Node) -> float:
	if "health" in weapon and "max_health" in weapon and float(weapon.get("max_health")) > 0.0:
		return clampf(float(weapon.get("health")) / float(weapon.get("max_health")), 0.0, 1.0)
	return 1.0


## A card with a limited count gets the use back (all defenders are unlimited today).
func _give_back_use(data: WeaponData) -> void:
	var remaining: int = _remaining.get(data.weapon_id, -1)
	if remaining < 0:
		return
	_remaining[data.weapon_id] = remaining + 1
	if _items.has(data.weapon_id) and is_instance_valid(_items[data.weapon_id]):
		_items[data.weapon_id].set_remaining(remaining + 1)


func _removal_input(event: InputEvent) -> void:
	if _is_pointer_motion(event):
		_update_removal(event.position)
	elif _is_pointer_release(event):
		_update_removal(event.position)
		if not _is_on_game_area(event.position):
			return  # off the game area (the shovel button, the HUD strips): keep the shovel
		var weapon := _remove_target
		if _can_remove(weapon):
			_end_removal()
			remove_defender(weapon)
		else:
			cancel_removal()
	elif _is_cancel(event):
		cancel_removal()
		get_viewport().set_input_as_handled()


## Moves the shovel to the pointer and outlines the defender under it: orange with
## "+N" when it can be removed, red with "CAN'T REMOVE" when not.
func _update_removal(screen_position: Vector2) -> void:
	if is_instance_valid(_remove_cursor):
		_remove_cursor.position = screen_position
	var world: Variant = _screen_to_world(screen_position)
	var tile := _get_tile_under_pointer(world) if world != null else Vector2i.ZERO
	var weapon: Variant = _occupied.get(tile) if world != null else null
	_remove_target = weapon as Node2D if is_instance_valid(weapon) and weapon is Node2D else null
	if _remove_target == null:
		_clear_tile_highlight()
		if is_instance_valid(_remove_label):
			_remove_label.visible = false
		return
	var ok := _can_remove(_remove_target)
	var tiles: Array = _placed_tiles.get(_remove_target, [tile])
	_highlight.show_rect(_highlight.get_global_transform().affine_inverse() * _tiles_rect(tiles),
		remove_color if ok else invalid_color)
	if is_instance_valid(_remove_label):
		_remove_label.visible = true
		_remove_label.text = ("+%d" % roundi(refund_for(_remove_target))) if ok else "CAN'T REMOVE"
		_remove_label.label_settings.font_color = refund_text_color if ok else invalid_color
		_remove_label.reset_size()
		# Above the shovel; below the pointer near the top bar so it stays on the field.
		var above := screen_position.y - 96.0 > 150.0
		_remove_label.position = screen_position + Vector2(-_remove_label.size.x * 0.5, -96.0 if above else 34.0)


## Over a tile of the game area (not the walls, the HQ strip or the HUD around it).
func _is_on_game_area(screen_position: Vector2) -> bool:
	var world: Variant = _screen_to_world(screen_position)
	return world != null and _is_battlefield_tile(_get_tile_under_pointer(world))


## World rectangle covering `tiles`.
func _tiles_rect(tiles: Array) -> Rect2:
	var size := _tile_size()
	var rect := Rect2()
	for i in tiles.size():
		var cell := Rect2(grid_layer.to_global(grid_layer.map_to_local(tiles[i])) - size * 0.5, size)
		rect = cell if i == 0 else rect.merge(cell)
	return rect


func _create_remove_cursor() -> void:
	_remove_cursor = Sprite2D.new()
	_remove_cursor.name = "ShovelCursor"
	_remove_cursor.texture = SHOVEL_TEXTURE
	_remove_cursor.centered = false
	_remove_cursor.offset = -shovel_tip
	_remove_cursor.scale = Vector2.ONE * shovel_scale
	_drag_layer.add_child(_remove_cursor)
	_remove_label = Label.new()
	_remove_label.name = "RefundLabel"
	_remove_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var settings := LabelSettings.new()
	settings.font = REMOVE_FONT
	settings.font_size = refund_font_size
	settings.outline_size = 6
	settings.outline_color = Color(0.08, 0.07, 0.03, 0.95)
	_remove_label.label_settings = settings
	_remove_label.visible = false
	_drag_layer.add_child(_remove_label)


func _end_removal() -> void:
	_removing = false
	_remove_target = null
	_clear_tile_highlight()
	for node in [_remove_cursor, _remove_label]:
		if is_instance_valid(node):
			node.queue_free()
	_remove_cursor = null
	_remove_label = null


## The defender stops at once (no more shots, nothing aims at or hits it), puffs
## dust, sinks a little and fades; freeing it frees its tiles (_on_weapon_removed).
func _dig_out(weapon: Node2D) -> void:
	weapon.remove_from_group(&"defender")
	weapon.remove_from_group(&"ground_obstacle")
	weapon.process_mode = Node.PROCESS_MODE_DISABLED
	var bodies := weapon.find_children("*", "CollisionObject2D", true, false)
	if weapon is CollisionObject2D:
		bodies.append(weapon)
	for body in bodies:
		body.set_deferred("collision_layer", 0)
		body.set_deferred("collision_mask", 0)
	_spawn_dust(weapon.global_position)
	var tween := create_tween().set_parallel()
	tween.tween_property(weapon, "modulate:a", 0.0, remove_fade_time)
	tween.tween_property(weapon, "position:y", weapon.position.y + _tile_size().y * 0.25, remove_fade_time) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(weapon, "scale", weapon.scale * 0.85, remove_fade_time)
	tween.chain().tween_callback(weapon.queue_free)


func _spawn_dust(at: Vector2) -> void:
	var container := _defender_container()
	if container == null:
		return
	var puff := GradientTexture2D.new()
	puff.width = 24
	puff.height = 24
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1.0, 0.5)
	puff.gradient = Gradient.new()
	puff.gradient.set_color(0, Color(1, 1, 1, 1))
	puff.gradient.set_color(1, Color(1, 1, 1, 0))
	var fade := Gradient.new()
	fade.set_color(0, Color(0.62, 0.52, 0.38, 0.85))
	fade.set_color(1, Color(0.55, 0.47, 0.36, 0.0))
	var dust := CPUParticles2D.new()
	dust.name = "DigDust"
	dust.texture = puff
	dust.one_shot = true
	dust.emitting = false
	dust.amount = 16
	dust.lifetime = 0.7
	dust.explosiveness = 0.9
	dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	dust.emission_sphere_radius = _tile_size().x * 0.3
	dust.direction = Vector2.UP
	dust.spread = 85.0
	dust.initial_velocity_min = 25.0
	dust.initial_velocity_max = 70.0
	dust.gravity = Vector2(0, 50)
	dust.damping_min = 30.0
	dust.damping_max = 60.0
	dust.scale_amount_min = 0.8
	dust.scale_amount_max = 1.6
	dust.color_ramp = fade
	dust.z_index = 54
	container.add_child(dust)
	dust.global_position = at
	dust.emitting = true
	get_tree().create_timer(dust.lifetime + 0.5).timeout.connect(dust.queue_free)

class_name UnstickMover
extends Node
## Frees a ground enemy that is held up by another unit. Added as a child to every
## ground enemy (UnstickMover.attach(self) in the movers' _ready); its tunables are
## WarGround's "Stuck Units" exports.
##
## Stuck: the unit wants to advance (its wants_to_advance() says so: not stopped to
## fight, deploy or wait on purpose) but hasn't moved MOVE_THRESHOLD in unstick_after
## seconds (vehicles: 1.5x as long, so soldiers and lighter units give way first).
##
## Then it looks for a free spot in the rows beside it (1..unstick_max_rows away,
## nearest first, at its position along the road or a quarter tile ahead). A spot is
## only taken when the unit's own body fits there and along the whole way there
## without touching another unit, a defender or a wall, it is on the battlefield, and
## no other unit has reserved it. No free spot: it stays put and looks again every
## unstick_retry seconds, until a neighbour has moved away.
##
## The move eases in and out (smoothstep) at unstick_speed. Each step is checked
## before it is taken; if something comes into the way, the unit eases to a halt and
## waits there (it never pushes into or over anything), then carries on, or gives up
## after GIVE_UP_TIME and looks again. While it moves the unit's own marching is paused
## (its `unsticking` flag).

const MOVE_THRESHOLD := 6.0
const VEHICLE_FACTOR := 1.5
## Path checks along the way, one per this many pixels.
const PATH_SAMPLE_STEP := 8.0
## Waiting mid-move for longer than this ends the move where the unit is.
const GIVE_UP_TIME := 2.0
const DEFENDER_GROUP := &"defender"
const WALL_GROUP := &"ground_obstacle"
const ENEMY_GROUP := &"player"

## Reserved destination tiles: Vector2i tile -> the UnstickMover that took it.
static var _reserved := {}

var unit: CharacterBody2D
var ground: TileMapLayer
var _shape_node: CollisionShape2D
var _exclude: Array[RID] = []

var _anchor := Vector2.ZERO
var _still_time := 0.0
var _retry := 0.0

var _moving := false
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _t := 0.0
var _duration := 1.0
var _blocked_time := 0.0
var _tile := Vector2i.ZERO
## Whatever already overlaps the unit when a move starts (units spawned or dropped onto
## each other): it may move out through them, never into anything else; the spot it
## moves to must be clear of them too.
var _escaping: Array[Node] = []


## Adds an UnstickMover to `ground_unit` (once).
static func attach(ground_unit: CharacterBody2D) -> void:
	if ground_unit.get_node_or_null(^"UnstickMover") == null:
		var mover: Node = load("res://Scripts/War/unstick_mover.gd").new()
		mover.name = "UnstickMover"
		ground_unit.add_child(mover)


func _ready() -> void:
	unit = get_parent() as CharacterBody2D
	_shape_node = unit.get_node_or_null(^"CollisionShape2D") as CollisionShape2D if unit else null
	ground = unit.get_parent() as TileMapLayer if unit else null
	process_physics_priority = 10  # after the unit's own movement
	if unit == null or _shape_node == null or ground == null or ground.tile_set == null:
		set_physics_process(false)
		return
	_anchor = unit.global_position
	# The unit's own body and areas never count as "in the way".
	_exclude.append(unit.get_rid())
	for node in unit.find_children("*", "CollisionObject2D", true, false):
		_exclude.append((node as CollisionObject2D).get_rid())


func _exit_tree() -> void:
	_release()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(unit) or not unit.has_method("wants_to_advance"):
		return
	if _moving:
		_step_move(delta)
		return
	if not unit.call("wants_to_advance"):
		_reset_watch()
		return
	if unit.global_position.distance_to(_anchor) > MOVE_THRESHOLD:
		_reset_watch()
		return
	_still_time += delta
	if _still_time < _patience():
		return
	_retry -= delta
	if _retry > 0.0:
		return
	_retry = _setting("unstick_retry", 0.5)
	var spot: Variant = _find_spot()
	if spot != null:
		_begin_move(spot)


func _reset_watch() -> void:
	_anchor = unit.global_position
	_still_time = 0.0
	_retry = 0.0


func _patience() -> float:
	var wait: float = _setting("unstick_after", 2.5)
	return wait * VEHICLE_FACTOR if unit.get("obstacle_cast") is ShapeCast2D else wait


func _setting(property: String, fallback: float) -> float:
	var value: Variant = ground.get(property)
	return float(value) if value is float or value is int else fallback


# --- Choosing a spot ---------------------------------------------------------------

## The nearest free spot beside the unit (see the class notes), or null.
func _find_spot() -> Variant:
	var forward := -unit.global_transform.y.normalized()
	var horizontal := absf(forward.x) >= absf(forward.y)
	var across := Vector2(0, 1) if horizontal else Vector2(1, 0)
	var row_step := Vector2i(0, 1) if horizontal else Vector2i(1, 0)
	var tile_size := Vector2(ground.tile_set.tile_size) * ground.global_scale.abs()
	var tile_along := tile_size.x if horizontal else tile_size.y
	var cell := ground.local_to_map(ground.to_local(unit.global_position))
	var field: Rect2 = ground.get_battlefield_rect() if ground.has_method("get_battlefield_rect") else Rect2()
	var max_rows := int(_setting("unstick_max_rows", 2))
	_escaping = _overlaps_at(unit.global_position)
	var first := 1 if randf() < 0.5 else -1
	for distance in range(1, max_rows + 1):
		for side: int in [first, -first]:
			var row_cell: Vector2i = cell + row_step * (distance * side)
			var centre := ground.to_global(ground.map_to_local(row_cell))
			for ahead: float in [0.0, tile_along * 0.25]:
				var point: Vector2 = unit.global_position + across * (centre - unit.global_position).dot(across) + forward * ahead
				if field.has_area() and not field.has_point(point):
					continue
				var tile := ground.local_to_map(ground.to_local(point))
				if _reserved.has(tile) and _reserved[tile] != self:
					continue
				if _is_path_clear(unit.global_position, point):
					return point
	return null


## The unit's body fits at every sample from `from` to `to`, and at `to` it touches
## nothing at all (not even what it is escaping from).
func _is_path_clear(from: Vector2, to: Vector2) -> bool:
	var length := from.distance_to(to)
	var samples := maxi(ceili(length / PATH_SAMPLE_STEP), 1)
	for i in range(1, samples):
		if not _fits_at(from.lerp(to, float(i) / samples)):
			return false
	return _overlaps_at(to).is_empty()


## Nothing that counts (another unit, a defender, a wall) overlaps the unit's body
## if it stood at `point`, apart from what it is escaping from.
func _fits_at(point: Vector2) -> bool:
	for node in _overlaps_at(point):
		if not node in _escaping:
			return false
	return true


## Everything that counts overlapping the unit's body if it stood at `point`.
func _overlaps_at(point: Vector2) -> Array[Node]:
	var found: Array[Node] = []
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _shape_node.shape
	query.transform = _shape_node.global_transform
	query.transform.origin += point - unit.global_position
	query.collision_mask = 1 | 2
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = _exclude
	for hit in unit.get_world_2d().direct_space_state.intersect_shape(query, 16):
		var node := hit.collider as Node
		if _counts(node) and not node in found:
			found.append(node)
	return found


func _counts(node: Node) -> bool:
	if node == null or not is_instance_valid(node) or node == unit or unit.is_ancestor_of(node):
		return false
	if node.get("is_air_unit") == true:
		return false
	if node is PhysicsBody2D:
		return node.is_in_group(ENEMY_GROUP) and (not node.has_method("is_alive") or node.is_alive()) \
			and not node.is_queued_for_deletion()
	if node is Area2D:
		if node.is_in_group(DEFENDER_GROUP) or node.is_in_group(WALL_GROUP):
			return true
		var owner_node := node.get_parent()
		return owner_node != null and (owner_node.is_in_group(DEFENDER_GROUP) or owner_node.is_in_group(WALL_GROUP))
	return false


# --- Moving ------------------------------------------------------------------------

func _begin_move(point: Vector2) -> void:
	_release()
	_tile = ground.local_to_map(ground.to_local(point))
	_reserved[_tile] = self
	_from = unit.global_position
	_to = point
	_t = 0.0
	# smoothstep's top speed is 1.5x its average: keep the peak at unstick_speed.
	_duration = maxf(_from.distance_to(_to) * 1.5 / maxf(_setting("unstick_speed", 70.0), 1.0), 0.2)
	_blocked_time = 0.0
	_moving = true
	unit.set("unsticking", true)
	unit.velocity = Vector2.ZERO


func _step_move(delta: float) -> void:
	var next_t := minf(_t + delta / _duration, 1.0)
	var next := _from.lerp(_to, smoothstep(0.0, 1.0, next_t))
	if _fits_at(next):
		_t = next_t
		_blocked_time = 0.0
		unit.global_position = next
		if _t >= 1.0:
			_end_move()
		return
	# Something came into the way: hold here (no push, no jump) until it moves on, then
	# ease off again from rest over the rest of the way.
	if _blocked_time == 0.0:
		_from = unit.global_position
		_t = 0.0
		_duration = maxf(_from.distance_to(_to) * 1.5 / maxf(_setting("unstick_speed", 70.0), 1.0), 0.2)
	_blocked_time += delta
	if _blocked_time >= GIVE_UP_TIME:
		_end_move()


func _end_move() -> void:
	_moving = false
	_escaping.clear()
	unit.set("unsticking", false)
	_release()
	_reset_watch()


func _release() -> void:
	if _reserved.get(_tile) == self:
		_reserved.erase(_tile)

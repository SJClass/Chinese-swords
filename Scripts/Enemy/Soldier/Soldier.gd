extends CharacterBody2D

## Lifecycle of a soldier. Anything past ALIVE ignores damage, movement and targeting.
enum State { ALIVE, DYING, DEATH_ANIMATION, CLEANUP, REMOVED }

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, source: Node)
## Emitted once, as soon as health reaches zero (before the death animation).
signal died(player: Node2D)
## Common enemy-death notification (every enemy type has it): emitted exactly once,
## when health reaches zero and before the death animation/removal. The level
## (WarScene) counts these to decide victory.
signal enemy_destroyed(enemy: Node2D)
signal target_acquired(target: Node2D)
signal target_lost
## Emitted for every rifle shot.
signal fired(muzzle_position: Vector2, direction: Vector2)
signal firing_stopped

const DEFAULT_PROJECTILE := preload("res://scenes/Enemy/Soldier/rifle_bullet.tscn")

## Walking speed in pixels per second.
@export var walk_speed := 40.0
## When the soldier leaves the hosting scene's area, re-enter from the opposite side.
@export var loop_across_screen := true
## Side-to-side body sway (degrees) and how many sways per second, for a marching feel.
@export var sway_degrees := 3.0
@export var steps_per_second := 1.6
## Small forward/back bob of the sprite along the walking direction (pixels).
@export var bob_pixels := 1.5
## Played on the AnimationPlayer while the soldier isn't firing.
@export var run_animation: StringName = &"run"
## Ground speed (px/s) at which the walk animation's planted foot stays still on the
## floor when the animation plays at normal speed (its stride / cycle length). The
## walk animation then follows how fast the soldier really covers ground (walking,
## held up, stepping aside, any walk_speed from the battlefield size or the JSON), and
## the body sway, bob and footsteps follow the animation. 0 = normal speed, own pace.
@export_range(0.0, 200.0, 0.5, "suffix:px/s") var stride_ground_speed := 0.0

@export_group("Weapon")
## Opponents inside this radius (world pixels) are engaged. Keep it smaller than the
## turrets' detection reach (MG radius, SG forward distance) so they can open fire first.
@export_range(16.0, 2000.0, 1.0, "suffix:px") var fire_range := 220.0:
	set(value):
		fire_range = value
		_apply_fire_range()
## Areas in this group are treated as opponents. MG turrets join "defender".
@export var target_group: StringName = &"defender"
## Shots per second. The firing animation is stretched to one cycle per shot.
@export_range(0.1, 15.0, 0.1, "suffix:shots/s") var fire_rate := 2.0
@export_range(0.0, 500.0, 0.5) var bullet_damage := 9.0
@export_range(50.0, 3000.0, 10.0, "suffix:px/s") var projectile_speed := 700.0
@export var projectile_scene: PackedScene = DEFAULT_PROJECTILE
## Random bullet spread either side of the barrel.
@export_range(0.0, 15.0, 0.1, "suffix:°") var spread_degrees := 3.0
## Extra distance bullets may fly past fire_range, so they can reach the far side of
## a target whose hit box only partly overlaps the range.
@export_range(0.0, 500.0, 1.0, "suffix:px") var bullet_range_margin := 60.0
## How fast the soldier swings the rifle toward the target.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var aim_speed_degrees := 360.0
## Only fire once the rifle points within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var max_aim_error_degrees := 8.0
## Halt while engaging a target, then keep marching once it's gone.
@export var stop_to_fire := true
@export var fire_animation: StringName = &"Firing"
## Time in fire_animation where the sprite sheet shows the muzzle flash. Each shot
## starts the animation there, so the drawn flash, the bullet, the muzzle flash
## effect and the sound all happen together.
@export_range(0.0, 2.0, 0.01, "suffix:s") var fire_animation_shot_time := 0.1
## Bullets and the muzzle flash come from here. Child of the sprite so it follows the rifle.
@export var firing_point: Marker2D
@export var muzzle_flash: Sprite2D
@export_range(0.01, 0.2, 0.005, "suffix:s") var muzzle_flash_duration := 0.06
## How far the body is pushed back along the rifle per shot, in pixels.
@export_range(0.0, 10.0, 0.1, "suffix:px") var recoil_distance := 2.0
@export_range(1.0, 60.0, 0.5) var recoil_recovery_speed := 14.0
## Where bullets are added. Leave empty to use this soldier's parent.
@export var projectile_container: Node

@export_group("Make Way For Vehicles")
## Step aside to a free tile row when blocking a vehicle (standing in the path its
## obstacle check stops for) or bumping into one, then march on.
@export var make_way_for_vehicles := true
## How fast the soldier sidesteps into the new row.
@export_range(20.0, 2000.0, 10.0, "suffix:px/s") var lane_change_speed := 220.0
## Least time between two row changes (no jitter between rows).
@export_range(0.0, 5.0, 0.05, "suffix:s") var lane_change_cooldown := 0.6
## Rows to either side the soldier may move to.
@export_range(1, 6, 1) var lane_change_max_rows := 3
## How far (in rows) making way may take it from the row it travels in (its home
## row). Without this limit a soldier standing still (stopped to shoot) was pushed one
## more row aside by every vehicle arriving behind it and walked straight up or down
## the battlefield.
@export_range(0, 3, 1) var max_rows_from_home := 1
## Off its home row with no vehicle to make way for, it steps back once that row is free.
@export var return_to_home_row := true

@export_group("Walls")
## Ground obstacles (group "ground_obstacle", e.g. the SandBagWall) are never attacked
## and don't stop a soldier: walking into one, it jumps sideways into the nearest free
## row beside it (up to wall_bypass_max_rows away) and marches on; while that tile is
## taken (a unit, a defender) it waits and checks again every wall_check_interval.
@export_range(0.0, 64.0, 1.0, "suffix:px") var wall_lookahead := 8.0
@export_range(1, 4, 1) var wall_bypass_max_rows := 2
@export_range(0.05, 2.0, 0.05, "suffix:s") var wall_check_interval := 0.2
## How much bigger the soldier looks at the top of its jump.
@export_range(0.0, 1.0, 0.05) var wall_jump_hop := 0.25

@export_group("Health")
@export_range(1.0, 1000.0, 1.0) var max_health := 100.0
@export var health_bar: ProgressBar
## Keep the health bar horizontal even though the soldier is rotated.
@export var keep_health_bar_upright := true

@export_group("Hit Reaction")
@export var hit_flash_color := Color(1.0, 0.35, 0.3)
@export_range(0.02, 0.5, 0.01, "suffix:s") var hit_reaction_duration := 0.12
## How far the body is jolted away from the shot, in pixels.
@export_range(0.0, 10.0, 0.5, "suffix:px") var hit_knockback := 2.5
@export var hit_blood: CPUParticles2D

@export_group("Audio")
@export var enable_fire_audio := true
## Played on every shot (the rocket soldier uses its launch sound here).
@export var fire_sound_effect: SoundEffect
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var fire_volume_db := 0.0
## Played once when the soldier dies.
@export var death_sound_effect: SoundEffect
## Boots: played on every step. Each soldier keeps its own pace, so a group sounds
## like men advancing over rough ground, not a parade.
@export var footstep_sound_effect: SoundEffect = preload("res://audio/effects/soldier_footstep.tres")
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var footstep_volume_db := 0.0
## How much each soldier's pace differs from steps_per_second (0.15 = +/-15 %), and how
## uneven its own steps are from one to the next.
@export_range(0.0, 0.5, 0.01) var pace_variation := 0.15
@export_range(0.0, 0.5, 0.01) var step_irregularity := 0.12

@export_group("Death")
@export var death_animation: StringName = &"Death"
@export var death_blood: CPUParticles2D
@export var blood_pool: Sprite2D
@export_range(0.0, 3.0, 0.05, "suffix:s") var blood_pool_grow_time := 0.9
## How long the body stays on the ground after the death animation, before fading.
@export_range(0.0, 10.0, 0.1, "suffix:s") var corpse_linger_time := 1.5
@export_range(0.0, 3.0, 0.05, "suffix:s") var corpse_fade_time := 0.6

@onready var sprite: Sprite2D = $Sprite2D
@onready var sprite_base_pos := sprite.position
@onready var _sprite_rest_scale := sprite.scale
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var animation_player: AnimationPlayer = _find_animation_player()
## Optional: scenes that still blend run/firing with an AnimationTree (SoldierWithRocket).
## Without one, the script plays run_animation / fire_animation / death_animation itself.
@onready var animation_tree: AnimationTree = get_node_or_null("AnimationTree") as AnimationTree
@onready var fire_range_area: Area2D = $FireRangeArea

var health := 0.0
var state := State.ALIVE

var _step_time := 0.0
var _last_step := -1
## This soldier's own pace (steps per second) and the pace of its current step.
var _pace := 0.0
var _step_pace := 0.0
## Ground actually covered per second (smoothed), for the walk animation's speed;
## negative until measured.
var _ground_speed := -1.0
var _last_walk_pos := Vector2.ZERO
## This soldier's footsteps: a little louder or softer than the others' (weight, boots).
var _footstep_level_db := 0.0
var _bounds := Rect2()
var _hit_offset := Vector2.ZERO
var _hit_tween: Tween
var _death_tween: Tween
## Guards enemy_destroyed so a soldier is only ever counted once.
var death_processed := false

## Current opponent while one is inside fire_range.
var target: Node2D
var _opponents_in_range: Array[Area2D] = []
var _aim_rotation := 0.0
var _fire_cooldown := 0.0
var _is_firing := false
var _recoil_offset := 0.0
var _flash_tween: Tween
var _warned_about_range := false

## Making way for vehicles: the point being sidestepped to (null = none), the vehicle
## bumped into by the last move, and the timers between checks / row changes.
var _lane_target: Variant = null
var _bumped_vehicle: Node2D
var _make_way_check := 0.0
var _make_way_cooldown := 0.0
## The tile row it travels in (across its direction of travel); set shortly after it
## enters (after an APC's deploy step), moved only by a wall bypass.
var _home_row := 0
var _has_home_row := false
var _alive_time := 0.0
const HOME_ROW_DELAY := 0.4
## Walls: the next check for a free row beside the wall, and the jump's hop.
var _wall_check := 0.0
## Set by UnstickMover while it eases this soldier into a free spot: marching pauses.
var unsticking := false
var _hop_tween: Tween
## Soldiers neither attack nor stop at members of this group; they jump round them.
const GROUND_OBSTACLE_GROUP := &"ground_obstacle"
## Vehicles only start checking their path this far behind the soldier.
const MAKE_WAY_LOOK_BEHIND := 200.0
const MAKE_WAY_CHECK_INTERVAL := 0.1


func _ready() -> void:
	# Lets turrets and other defenders recognise this body as a target.
	add_to_group("player")
	# Top-down movement. The default (grounded/platformer) mode treats "up" as the
	# way out of an overlap, so two overlapping soldiers shoved each other upward,
	# off the battlefield, for ever.
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	health = max_health
	_update_health_bar()
	_setup_weapon()
	if animation_tree == null:
		_play_run_animation()
	# Every soldier walks to its own rhythm, starting on a different foot.
	_pace = steps_per_second * (1.0 + randf_range(-pace_variation, pace_variation))
	_step_pace = _pace
	_step_time = randf() * TAU * 2.0
	_footstep_level_db = randf_range(-3.0, 2.0)
	# Wait one frame so the hosting scene's tile layers are fully set up.
	await get_tree().process_frame
	_bounds = _compute_scene_bounds()


func _physics_process(delta: float) -> void:
	if state != State.ALIVE:
		return
	_update_weapon(delta)

	var marching := not (stop_to_fire and target != null)
	if unsticking:
		velocity = Vector2.ZERO  # UnstickMover moves it; legs keep walking
	elif marching:
		_move_forward()
	else:
		velocity = Vector2.ZERO  # standing to shoot: report it (defenders lead by it)
	if not unsticking:
		_update_make_way(delta)
	_keep_inside_battlefield()
	_animate_body(delta, marching or unsticking)


## For UnstickMover: the soldier means to march on (not standing to shoot, not already
## stepping aside), so standing still for a while means something holds it up.
func wants_to_advance() -> bool:
	return state == State.ALIVE and not (stop_to_fire and target != null) and _lane_target == null


## Collisions may push a soldier sideways; across its direction of travel it always
## stays on the battlefield (along it, it wraps). Never ends up somewhere no
## defender can reach.
func _keep_inside_battlefield() -> void:
	if not _bounds.has_area():
		return
	var forward := -global_transform.y.normalized()
	var pos := global_position
	if absf(forward.x) >= absf(forward.y):
		pos.y = clampf(pos.y, _bounds.position.y, _bounds.end.y)
	else:
		pos.x = clampf(pos.x, _bounds.position.x, _bounds.end.x)
	global_position = pos


func _move_forward() -> void:
	# The soldier sprite faces up (-Y), so forward is the node's local up axis.
	# Rotate the Player node in the scene to choose which way it walks.
	var forward := -global_transform.y.normalized()
	if _is_wall_at(global_position, forward):
		# A wall ahead: jump round it, or wait for the tile beside it.
		velocity = Vector2.ZERO
		_try_wall_jump(forward)
		return
	velocity = forward * walk_speed
	move_and_slide()
	_bumped_vehicle = null
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider() as Node2D
		if _is_vehicle(other):
			_bumped_vehicle = other

	if loop_across_screen and _bounds.has_area():
		_wrap_around_screen(forward)


# --- Walls (ground obstacles) -------------------------------------------------

## A live ground obstacle where the soldier would be wall_lookahead further on from
## `point`.
func _is_wall_at(point: Vector2, forward: Vector2) -> bool:
	for hit in _areas_at(point + forward * wall_lookahead):
		var node: Node = hit.collider
		if node and node.is_in_group(GROUND_OBSTACLE_GROUP) and (not node.has_method("is_alive") or node.is_alive()):
			return true
	return false


## Defender-layer areas (layer 2) the soldier's body would overlap at `point`.
func _areas_at(point: Vector2) -> Array[Dictionary]:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collision_shape.shape
	query.transform = collision_shape.global_transform
	query.transform.origin += point - global_position
	query.collision_mask = 2
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return get_world_2d().direct_space_state.intersect_shape(query, 8)


func _try_wall_jump(forward: Vector2) -> void:
	_wall_check -= get_physics_process_delta_time()
	if _lane_target != null or _wall_check > 0.0:
		return
	_wall_check = wall_check_interval
	var point: Variant = _find_wall_bypass(forward)
	if point != null:
		_lane_target = point
		_make_way_cooldown = lane_change_cooldown
		_set_home_row_at(point)  # past the wall it travels in this row
		_play_jump_hop((point as Vector2).distance_to(global_position) / maxf(lane_change_speed, 1.0))


## The centre of the nearest row beside the wall (either side, the nearer wall edge
## first) that is clear of the wall, on the battlefield and free; null = wait. If the
## first wall-free row on a side is taken, that side waits rather than jumping over
## whatever stands there (UnstickMover takes over if it never clears).
func _find_wall_bypass(forward: Vector2) -> Variant:
	var ground := get_parent() as TileMapLayer
	if ground == null or ground.tile_set == null:
		return null
	var horizontal := absf(forward.x) >= absf(forward.y)
	var across := Vector2(0, 1) if horizontal else Vector2(1, 0)
	var row_step := Vector2i(0, 1) if horizontal else Vector2i(1, 0)
	var cell := ground.local_to_map(ground.to_local(global_position))
	var first := 1 if _wall_edge_side(forward, across) >= 0.0 else -1
	for side in [first, -first]:
		for distance in range(1, wall_bypass_max_rows + 1):
			var centre := ground.to_global(ground.map_to_local(cell + row_step * distance * side))
			var point := global_position + across * (centre - global_position).dot(across)
			if _is_wall_at(point, forward):
				continue  # still in front of the wall: one row further out
			if _is_free_row_point(point, across, forward) and _is_bypass_clear(point, forward, ground):
				return point
			break  # the tile beside the wall is taken: wait on this side
	return null


## The stretch of the row beside the wall the soldier has to walk through (from `point`
## to one tile past the wall's front): nothing on it, no unit (layer 1) and no defender
## (layer 2) - so it doesn't jump into a tile someone is standing in.
func _is_bypass_clear(point: Vector2, forward: Vector2, ground: TileMapLayer) -> bool:
	var tile := Vector2(ground.tile_set.tile_size) * ground.global_scale.abs()
	var span := (tile.x if absf(forward.x) >= absf(forward.y) else tile.y) + wall_lookahead * 2.0
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collision_shape.shape
	query.collision_mask = 1 | 2
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = [get_rid()]
	for k in 5:
		query.transform = collision_shape.global_transform
		query.transform.origin += point - global_position + forward * span * (k / 4.0)
		for hit in get_world_2d().direct_space_state.intersect_shape(query, 4):
			var other := hit.collider as CollisionObject2D
			if other and other != self and other.collision_layer & (1 | 2) != 0:
				return false
	return true


## Which way across (+1 / -1) the soldier is from the centre of the wall in front of it.
func _wall_edge_side(forward: Vector2, across: Vector2) -> float:
	for hit in _areas_at(global_position + forward * wall_lookahead):
		var node := hit.collider as Node2D
		if node and node.is_in_group(GROUND_OBSTACLE_GROUP):
			var offset := (global_position - node.global_position).dot(across)
			return 1.0 if offset > 0.0 else (-1.0 if offset < 0.0 else (1.0 if randf() < 0.5 else -1.0))
	return 1.0


## The sidestep looks like a jump: the soldier grows a little and lands again.
func _play_jump_hop(duration: float) -> void:
	if wall_jump_hop <= 0.0 or sprite == null:
		return
	if _hop_tween:
		_hop_tween.kill()
	var base := _sprite_rest_scale
	_hop_tween = create_tween()
	var half := maxf(duration, 0.1) * 0.5
	_hop_tween.tween_property(sprite, "scale", base * (1.0 + wall_jump_hop), half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hop_tween.tween_property(sprite, "scale", base, half).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


# --- Making way for vehicles ------------------------------------------------

## Sidesteps into a free row while one is chosen; otherwise, now and then, checks whether
## a vehicle is held up by (or ran into) this soldier and picks a row out of its way.
func _update_make_way(delta: float) -> void:
	if not _has_home_row:
		_alive_time += delta
		if _alive_time >= HOME_ROW_DELAY and _lane_target == null:
			_set_home_row_at(global_position)
	if _lane_target != null:
		# Only across: the soldier keeps marching on meanwhile, so the row point's
		# position along the road (fixed when it was chosen) must not pull it back.
		var forward := -global_transform.y.normalized()
		var across := forward.orthogonal()
		var offset: float = (_lane_target - global_position).dot(across)
		var step := lane_change_speed * delta
		if absf(offset) <= step:
			global_position += across * offset
			_lane_target = null
		else:
			global_position += across * signf(offset) * step
		return
	_make_way_cooldown = maxf(_make_way_cooldown - delta, 0.0)
	_make_way_check -= delta
	if not make_way_for_vehicles or _make_way_cooldown > 0.0 or _make_way_check > 0.0:
		return
	_make_way_check = MAKE_WAY_CHECK_INTERVAL
	var vehicle := _find_blocked_vehicle()
	if vehicle == null:
		_try_return_home()
		return
	var target: Variant = _find_free_row(vehicle)
	if target != null:
		_lane_target = target
		_make_way_cooldown = lane_change_cooldown


## Vehicles have an obstacle check in front of the hull (they stop while it's hit).
## (Untyped: the vehicle last bumped into may have been destroyed since; a freed
## object can't be passed as a Node, it just isn't a vehicle any more.)
func _is_vehicle(node: Variant) -> bool:
	return is_instance_valid(node) and node != self and node.is_in_group(&"player") \
		and not node.is_queued_for_deletion() and node.get("obstacle_cast") is ShapeCast2D


## A vehicle this soldier holds up (it's in the vehicle's obstacle check) or bumped into.
func _find_blocked_vehicle() -> Node2D:
	if _is_vehicle(_bumped_vehicle):
		return _bumped_vehicle
	for node in get_tree().get_nodes_in_group(&"player"):
		if not _is_vehicle(node):
			continue
		var cast: ShapeCast2D = node.get("obstacle_cast")
		for i in cast.get_collision_count():
			if cast.get_collider(i) == self:
				return node
	return null


## The centre of the nearest tile row (to either side, away from `vehicle` first) that is
## on the battlefield, out of every vehicle's path and free of other bodies; null if none.
func _find_free_row(vehicle: Node2D) -> Variant:
	var ground := get_parent() as TileMapLayer
	if ground == null or ground.tile_set == null:
		return null
	var forward := -global_transform.y.normalized()
	var horizontal := absf(forward.x) >= absf(forward.y)
	var across := Vector2(0, 1) if horizontal else Vector2(1, 0)
	var row_step := Vector2i(0, 1) if horizontal else Vector2i(1, 0)
	var cell := ground.local_to_map(ground.to_local(global_position))
	var row := cell.y if horizontal else cell.x
	# The side away from the vehicle first (below it when level with it); off its home
	# row, the side back towards it first.
	var away := 1 if (global_position - vehicle.global_position).dot(across) >= 0.0 else -1
	if _has_home_row and row != _home_row:
		away = signi(_home_row - row)
	for distance in range(1, lane_change_max_rows + 1):
		for side in [away, -away]:
			# Never further than max_rows_from_home from the row it travels in.
			if _has_home_row and absi(row + distance * side - _home_row) > max_rows_from_home:
				continue
			var centre := ground.to_global(ground.map_to_local(cell + row_step * distance * side))
			# Only move across: keep the current position along the direction of travel.
			var point := global_position + across * (centre - global_position).dot(across)
			if _is_free_row_point(point, across, forward):
				return point
	return null


func _is_free_row_point(point: Vector2, across: Vector2, forward: Vector2) -> bool:
	if _bounds.has_area():
		var lo := _bounds.position.dot(across)
		var hi := _bounds.end.dot(across)
		if point.dot(across) < lo or point.dot(across) > hi:
			return false
	var half := _half_size_across()
	for node in get_tree().get_nodes_in_group(&"player"):
		if not _is_vehicle(node):
			continue
		var vehicle := node as Node2D
		# Only vehicles behind or level with the soldier can drive into it.
		var behind := (global_position - vehicle.global_position).dot(forward)
		if behind < -MAKE_WAY_LOOK_BEHIND * 0.25 or behind > MAKE_WAY_LOOK_BEHIND:
			continue
		var width: float = vehicle.get("obstacle_detection_width") if "obstacle_detection_width" in vehicle else 64.0
		var lane_half := width * 0.5 * absf(vehicle.global_scale.x)
		if absf((point - vehicle.global_position).dot(across)) < lane_half + half:
			return false
	# Nothing else standing there.
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collision_shape.shape
	query.transform = collision_shape.global_transform
	query.transform.origin += point - global_position
	query.collision_mask = 1
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


## Off its home row, nothing to make way for: steps back into the home row once it
## is free (on the field, out of every vehicle's path, nobody standing there).
func _try_return_home() -> void:
	if not return_to_home_row or not _has_home_row:
		return
	var ground := get_parent() as TileMapLayer
	if ground == null or ground.tile_set == null:
		return
	var forward := -global_transform.y.normalized()
	var horizontal := absf(forward.x) >= absf(forward.y)
	var across := Vector2(0, 1) if horizontal else Vector2(1, 0)
	var cell := ground.local_to_map(ground.to_local(global_position))
	var row := cell.y if horizontal else cell.x
	if row == _home_row:
		return
	var home_cell := Vector2i(cell.x, _home_row) if horizontal else Vector2i(_home_row, cell.y)
	var centre := ground.to_global(ground.map_to_local(home_cell))
	var point := global_position + across * (centre - global_position).dot(across)
	if _is_free_row_point(point, across, forward):
		_lane_target = point
		_make_way_cooldown = lane_change_cooldown


## Remembers the tile row of `point` (across the direction of travel) as the home row.
func _set_home_row_at(point: Vector2) -> void:
	var ground := get_parent() as TileMapLayer
	if ground == null or ground.tile_set == null:
		return
	var forward := -global_transform.y.normalized()
	var cell := ground.local_to_map(ground.to_local(point))
	_home_row = cell.y if absf(forward.x) >= absf(forward.y) else cell.x
	_has_home_row = true


## Half the soldier's collision size across its direction of travel (global px).
func _half_size_across() -> float:
	var shape := collision_shape.shape
	var scale_x := absf(collision_shape.global_scale.x)
	if shape is CapsuleShape2D:
		return (shape as CapsuleShape2D).radius * scale_x
	if shape is CircleShape2D:
		return (shape as CircleShape2D).radius * scale_x
	if shape is RectangleShape2D:
		return (shape as RectangleShape2D).size.x * 0.5 * scale_x
	return 24.0


## Combines marching sway/bob, rifle aim, hit jolt and recoil into the sprite pose.
func _animate_body(delta: float, marching: bool) -> void:
	var sway := 0.0
	var bob := 0.0
	var synced := _sync_walk_animation(delta)
	if marching:
		if synced:
			# One stride (two steps) per walk animation cycle, a footfall at its start
			# and half-way, exactly when the frames plant a foot.
			var length := maxf(animation_player.current_animation_length, 0.001)
			_step_time = animation_player.current_animation_position / length * TAU * 2.0
		else:
			_step_time += delta * _step_pace * TAU
		# Shoulders roll left/right once per step pair; body bobs once per step (not
		# when synced: a bob along the way would slide the planted foot).
		sway = deg_to_rad(sway_degrees) * sin(_step_time * 0.5)
		bob = 0.0 if synced else -bob_pixels * abs(sin(_step_time * 0.5))
		# A foot comes down each time the bob returns to the ground.
		var step := floori(_step_time * 0.5 / PI)
		if step != _last_step:
			if _last_step >= 0:
				_play_footstep()
			_last_step = step
			# Uneven ground, a glance to the side: no two steps quite alike.
			_step_pace = _pace * (1.0 + randf_range(-step_irregularity, step_irregularity))
	else:
		_last_step = -1

	sprite.rotation = _aim_rotation + sway
	var recoil := Vector2(0.0, _recoil_offset).rotated(sprite.rotation)
	sprite.position = sprite_base_pos + _hit_offset + recoil + Vector2(0, bob)


## Name of the animation that shows the soldier walking.
func _walk_animation_name() -> StringName:
	return run_animation


## While the walk animation plays (and stride_ground_speed is set), runs it as fast as
## the soldier really covers ground, so a planted foot stays put on the floor: full
## pace while walking, slowing to a stop when held up, faster while stepping aside.
## Returns whether it did.
func _sync_walk_animation(delta: float) -> bool:
	var moved := global_position.distance_to(_last_walk_pos) / maxf(delta, 0.0001)
	_last_walk_pos = global_position
	if stride_ground_speed <= 0.0 or animation_player == null \
			or animation_player.current_animation != _walk_animation_name():
		_ground_speed = -1.0
		return false
	# Re-entering on the far side is a jump, not a step.
	if moved < 400.0:
		_ground_speed = moved if _ground_speed < 0.0 else lerpf(_ground_speed, moved, 1.0 - exp(-delta * 10.0))
	animation_player.speed_scale = _walk_speed_scale(maxf(_ground_speed, 0.0))
	return true


## Walk animation speed for a ground speed (px/s); see stride_ground_speed.
func _walk_speed_scale(ground_speed: float) -> float:
	if stride_ground_speed <= 0.0:
		return 1.0
	return clampf(ground_speed / stride_ground_speed, 0.0, 4.0)


## Starts the walk animation from a random point of the stride (soldiers don't march
## in step), at the speed of walk_speed until _sync_walk_animation measures it.
func _start_walk_animation(anim_name: StringName) -> void:
	animation_player.speed_scale = _walk_speed_scale(walk_speed)
	animation_player.play(anim_name)
	if stride_ground_speed > 0.0:
		animation_player.seek(randf() * animation_player.get_animation(anim_name).length, true)


func _play_footstep() -> void:
	if footstep_sound_effect:
		BattleAudio.play(footstep_sound_effect, self, global_position, footstep_volume_db + _footstep_level_db)


func _wrap_around_screen(forward: Vector2) -> void:
	# Off the far (right) edge: it got past the defences (EnemyEscape), no wrap.
	if forward.x > 0.0 and global_position.x > _bounds.end.x:
		EnemyEscape.escape(self)
		return
	var rect := _bounds
	var pos := global_position

	if forward.x > 0.0 and pos.x > rect.end.x:
		pos.x = rect.position.x
	elif forward.x < 0.0 and pos.x < rect.position.x:
		pos.x = rect.end.x

	if forward.y > 0.0 and pos.y > rect.end.y:
		pos.y = rect.position.y
	elif forward.y < 0.0 and pos.y < rect.position.y:
		pos.y = rect.end.y

	# Re-entering on the far side: only where nothing stands, else hold at the edge.
	if pos.distance_to(global_position) > 8.0 and not _wrap_entry_clear(pos):
		global_position = global_position.clamp(rect.position, rect.end)
		return
	global_position = pos


## The far-side entry spot `point` is free (WarGround checks the row); true when there
## is no WarGround to ask.
func _wrap_entry_clear(point: Vector2) -> bool:
	var ground := get_parent()
	return ground == null or not ground.has_method("is_wrap_entry_clear") or ground.is_wrap_entry_clear(self, point)


## Bounds of the scene hosting this player, in global coordinates: the union of
## every TileMapLayer's painted area. Falls back to the viewport if there are none.
func _compute_scene_bounds() -> Rect2:
	# The battlefield says which part of it enemies may use (the on-screen rows).
	if get_parent() and get_parent().has_method("get_battlefield_rect"):
		var rect: Rect2 = get_parent().get_battlefield_rect()
		if rect.has_area():
			return rect
	var host: Node = owner if owner else get_parent()
	var bounds := Rect2()
	var found := false

	if host:
		var layers := host.find_children("*", "TileMapLayer", true, false)
		if host is TileMapLayer:
			layers.append(host)
		for layer in layers:
			var used: Rect2i = layer.get_used_rect()
			if used.size == Vector2i.ZERO or layer.tile_set == null:
				continue
			var tile_size := Vector2(layer.tile_set.tile_size)
			var local_rect := Rect2(Vector2(used.position) * tile_size, Vector2(used.size) * tile_size)
			var global_rect: Rect2 = layer.global_transform * local_rect
			bounds = global_rect if not found else bounds.merge(global_rect)
			found = true

	if not found:
		bounds = get_canvas_transform().affine_inverse() * get_viewport_rect()
	return bounds


# --- Weapon: detection ------------------------------------------------------

func _setup_weapon() -> void:
	_apply_fire_range()
	fire_range_area.area_entered.connect(_on_opponent_entered)
	fire_range_area.area_exited.connect(_on_opponent_exited)
	if muzzle_flash:
		muzzle_flash.hide()


func _apply_fire_range() -> void:
	var shape_node := get_node_or_null("FireRangeArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	circle.radius = fire_range


func _on_opponent_entered(area: Area2D) -> void:
	if area.is_in_group(target_group) and area not in _opponents_in_range:
		_opponents_in_range.append(area)


func _on_opponent_exited(area: Area2D) -> void:
	_opponents_in_range.erase(area)


## Keeps the current target while it's valid and in range; otherwise picks the closest.
func _update_target() -> void:
	if _is_valid_target(target) and target in _opponents_in_range:
		return
	var had_target := target != null
	target = _find_target()
	if target:
		_check_range_against(target)
		target_acquired.emit(target)
	elif had_target:
		target_lost.emit()


## Closest valid opponent inside fire_range. Drops destroyed/freed entries.
func _find_target() -> Node2D:
	for i in range(_opponents_in_range.size() - 1, -1, -1):
		if not _is_valid_target(_opponents_in_range[i]):
			_opponents_in_range.remove_at(i)
	var best: Node2D = null
	var best_dist := INF
	for opponent in _opponents_in_range:
		var dist := global_position.distance_squared_to(opponent.global_position)
		if dist < best_dist:
			best_dist = dist
			best = opponent
	return best


## Ground obstacles (the SandBagWall) are never attacked: soldiers jump round them.
func _is_valid_target(node: Variant) -> bool:
	return is_instance_valid(node) and node.is_in_group(target_group) and not node.is_in_group(GROUND_OBSTACLE_GROUP)


## Design check: soldiers should be out-ranged by the defences they attack.
func _check_range_against(opponent: Node2D) -> void:
	if _warned_about_range or not opponent.has_method("get_detection_reach"):
		return
	var reach: float = opponent.get_detection_reach()
	if fire_range >= reach:
		_warned_about_range = true
		push_warning("%s: fire_range (%.0f) should be smaller than %s's detection reach (%.0f)." \
			% [name, fire_range, opponent.name, reach])


# --- Weapon: aiming & firing ------------------------------------------------

func _update_weapon(delta: float) -> void:
	_update_target()
	_aim_at_target(delta)
	_update_firing(delta)
	_recover_recoil(delta)


## Swings the rifle toward the target, or back to the marching direction when idle.
func _aim_at_target(delta: float) -> void:
	var desired := _desired_aim_rotation() if target else 0.0
	_aim_rotation = rotate_toward(_aim_rotation, desired, deg_to_rad(aim_speed_degrees) * delta)
	_aim_rotation = wrapf(_aim_rotation, -PI, PI)


## Sprite rotation (relative to this body) that points the rifle at the target.
func _desired_aim_rotation() -> float:
	var aim_point: Vector2 = target.get_aim_point_for(sprite.global_position) \
		if target.has_method("get_aim_point_for") else target.global_position
	var to_target := aim_point - sprite.global_position
	# The rifle points up (-Y) in the sprite, hence +90°.
	return to_target.angle() - global_rotation + PI * 0.5


func _can_fire() -> bool:
	return target != null \
		and projectile_scene != null \
		and firing_point != null \
		and absf(angle_difference(_aim_rotation, _desired_aim_rotation())) <= deg_to_rad(max_aim_error_degrees)


func _update_firing(delta: float) -> void:
	if not _can_fire():
		if _is_firing:
			_stop_firing()
		_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
		return

	_is_firing = true
	_fire_cooldown -= delta
	while _fire_cooldown <= 0.0:
		_fire()
		_fire_cooldown += 1.0 / fire_rate


func _fire() -> void:
	var direction := _spawn_projectile()
	_play_fire_animation()
	_play_muzzle_flash()
	_apply_recoil()
	_play_fire_sound()
	fired.emit(firing_point.global_position, direction)


func _play_fire_sound() -> void:
	if enable_fire_audio:
		BattleAudio.play(fire_sound_effect, self, firing_point.global_position, fire_volume_db)


func _stop_firing() -> void:
	_is_firing = false
	_stop_fire_animation()
	firing_stopped.emit()


## Spawns one bullet at the rifle muzzle. Returns its direction.
func _spawn_projectile() -> Vector2:
	var angle := sprite.global_rotation - PI * 0.5 + deg_to_rad(randf_range(-spread_degrees, spread_degrees))
	var bullet := projectile_scene.instantiate() as Node2D
	if "damage" in bullet:
		bullet.set("damage", bullet_damage)
	if "speed" in bullet:
		bullet.set("speed", projectile_speed)
	if "shooter_group" in bullet:
		bullet.set("shooter_group", &"player")
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(bullet)
	bullet.global_position = firing_point.global_position
	bullet.global_rotation = angle
	if bullet.has_method("set_range_limit"):
		bullet.set_range_limit(global_position, fire_range + bullet_range_margin)
	return Vector2.from_angle(angle)


# --- Weapon: animation & effects -------------------------------------------

func _find_animation_player() -> AnimationPlayer:
	var player := get_node_or_null("AnimationPlayer_soldier") as AnimationPlayer
	return player if player else get_node_or_null("AnimationPlayer") as AnimationPlayer


## Loops the run animation (from wherever it is) unless it's already playing.
func _play_run_animation() -> void:
	if animation_player == null or not animation_player.has_animation(run_animation):
		return
	if animation_player.current_animation != run_animation:
		_start_walk_animation(run_animation)


## Restarts the rifle animation on its muzzle-flash frame for each shot, stretched so
## one cycle = one shot.
func _play_fire_animation() -> void:
	if animation_player == null or not animation_player.has_animation(fire_animation):
		return
	if animation_tree:
		animation_tree.active = false
	var length := animation_player.get_animation(fire_animation).length
	animation_player.speed_scale = length * fire_rate
	animation_player.play(fire_animation)
	animation_player.seek(minf(fire_animation_shot_time, length), true)


## Hands the sprite back to the walking animation.
func _stop_fire_animation() -> void:
	if animation_player == null:
		return
	if animation_player.current_animation == fire_animation:
		animation_player.stop()
	animation_player.speed_scale = 1.0
	if not is_alive():
		return
	if animation_tree:
		animation_tree.active = true
	else:
		_play_run_animation()


func _play_muzzle_flash() -> void:
	if muzzle_flash == null:
		return
	if _flash_tween:
		_flash_tween.kill()
	muzzle_flash.show()
	muzzle_flash.modulate.a = 1.0
	muzzle_flash.flip_h = randf() < 0.5
	muzzle_flash.scale = Vector2.ONE * randf_range(0.8, 1.2)
	_flash_tween = create_tween()
	_flash_tween.tween_property(muzzle_flash, "modulate:a", 0.0, muzzle_flash_duration)
	_flash_tween.tween_callback(muzzle_flash.hide)


func _apply_recoil() -> void:
	_recoil_offset = recoil_distance


func _recover_recoil(delta: float) -> void:
	_recoil_offset = lerpf(_recoil_offset, 0.0, 1.0 - exp(-recoil_recovery_speed * delta))


## Stops all weapon activity and forgets the target (used when dying).
func _disable_weapon() -> void:
	if _is_firing:
		_stop_firing()
	if _flash_tween:
		_flash_tween.kill()
	if muzzle_flash:
		muzzle_flash.hide()
	target = null
	_opponents_in_range.clear()
	fire_range_area.set_deferred("monitoring", false)


# --- Health & damage -------------------------------------------------------

func is_alive() -> bool:
	return state == State.ALIVE


## Entry point for every damage source (bullets, explosions, traps, melee...).
## `source` is optional; when it's a Node2D the hit reaction points away from it.
func take_damage(amount: float, source: Node = null) -> void:
	if not is_alive() or amount <= 0.0:
		return

	health = maxf(health - amount, 0.0)
	_update_health_bar()
	damaged.emit(amount, source)

	if health <= 0.0:
		_die()
	else:
		_play_hit_reaction(source)


func _update_health_bar() -> void:
	health_changed.emit(health, max_health)
	if health_bar == null:
		return
	health_bar.max_value = max_health
	health_bar.value = health
	if keep_health_bar_upright:
		health_bar.pivot_offset = health_bar.size * 0.5
		health_bar.rotation = -global_rotation


func _play_hit_reaction(source: Node) -> void:
	var away := _direction_from(source)

	# Restart rather than stack: one flash/jolt tween per soldier at a time.
	if _hit_tween:
		_hit_tween.kill()
	sprite.modulate = hit_flash_color
	_hit_offset = away.rotated(-global_rotation) * hit_knockback
	_hit_tween = create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hit_tween.tween_property(sprite, "modulate", Color.WHITE, hit_reaction_duration)
	_hit_tween.tween_property(self, "_hit_offset", Vector2.ZERO, hit_reaction_duration)

	if hit_blood:
		hit_blood.global_rotation = away.angle()
		hit_blood.restart()


## Unit vector pointing from the damage source to this soldier (random if unknown).
func _direction_from(source: Node) -> Vector2:
	if source is Node2D and source.global_position != global_position:
		return (global_position - source.global_position).normalized()
	return Vector2.from_angle(randf() * TAU)


# --- Death -----------------------------------------------------------------

func _die() -> void:
	if state != State.ALIVE:
		return
	state = State.DYING
	_disable_player()
	died.emit(self)
	_notify_enemy_destroyed()
	BattleAudio.play(death_sound_effect, self, global_position)

	state = State.DEATH_ANIMATION
	var animation_time := _play_death_animation()
	var effect_time := _play_death_effect()

	# Everything after this is driven by one tween owned by this node, so nothing
	# can fire after the soldier is freed.
	_death_tween = create_tween()
	_death_tween.tween_interval(maxf(animation_time, effect_time) + corpse_linger_time)
	_death_tween.tween_property(self, "modulate:a", 0.0, corpse_fade_time)
	_death_tween.tween_callback(_cleanup_player)
	_death_tween.tween_callback(_remove_player)


func _notify_enemy_destroyed() -> void:
	if death_processed:
		return
	death_processed = true
	enemy_destroyed.emit(self)


## Takes the soldier out of play: no movement, no collisions, no longer a target.
func _disable_player() -> void:
	velocity = Vector2.ZERO
	_lane_target = null
	_disable_weapon()
	remove_from_group("player")
	# Deferred: damage usually arrives from a physics callback.
	collision_shape.set_deferred("disabled", true)

	if _hit_tween:
		_hit_tween.kill()
	sprite.modulate = Color.WHITE
	sprite.rotation = 0.0
	sprite.position = sprite_base_pos
	_hit_offset = Vector2.ZERO
	_recoil_offset = 0.0
	_aim_rotation = 0.0

	if health_bar:
		health_bar.hide()


## Returns how long the animation runs.
func _play_death_animation() -> float:
	if animation_tree:
		animation_tree.active = false
	if animation_player == null:
		return 0.0
	animation_player.speed_scale = 1.0
	if not animation_player.has_animation(death_animation):
		return 0.0
	animation_player.play(death_animation)
	return animation_player.get_animation(death_animation).length


## Returns how long the effect needs to finish.
func _play_death_effect() -> float:
	var duration := 0.0
	if death_blood:
		death_blood.restart()
		duration = death_blood.lifetime
	if blood_pool:
		blood_pool.scale = Vector2.ZERO
		blood_pool.show()
		var target_scale := Vector2.ONE * randf_range(0.85, 1.15)
		var grow := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		grow.tween_property(blood_pool, "scale", target_scale, blood_pool_grow_time)
		duration = maxf(duration, blood_pool_grow_time)
	return duration


func _cleanup_player() -> void:
	if state == State.CLEANUP or state == State.REMOVED:
		return
	state = State.CLEANUP
	set_physics_process(false)
	if _hit_tween:
		_hit_tween.kill()
	if _flash_tween:
		_flash_tween.kill()
	if animation_player:
		animation_player.stop()
	for particles: CPUParticles2D in [hit_blood, death_blood]:
		if particles:
			particles.emitting = false
	collision_shape.set_deferred("disabled", true)
	if is_in_group("player"):
		remove_from_group("player")


func _remove_player() -> void:
	if state == State.REMOVED:
		return
	state = State.REMOVED
	queue_free()

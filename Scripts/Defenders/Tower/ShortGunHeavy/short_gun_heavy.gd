@tool
extends "res://Scripts/Defenders/Tower/turret.gd"
## Short Gun Heavy: a dual-barrel sentry gun with a limited traverse, like the SGun.
## SG_Base stays put; the SG gun on it turns to aim, but only within ±aim_angle/2 of
## the direction it was placed with in the scene, and only engages enemies inside that
## same arc out to detection_distance.
##
## Two barrels fire alternately: barrel one, barrel two, barrel one, ... Each shot
## leaves from its own barrel's firing point along the gun's barrel direction, plays
## that barrel's half of the "firing" animation (the sheet has the recoil of the left
## barrel in frames 1-2 and of the right one in frames 3-4) and gives the base a
## short shake that always settles back on its rest position.
##
## Enemies come from WarGround: every enemy it holds is a candidate, with no list of
## enemy scenes. Without a WarGround (e.g. a test scene) the SensingZone's bodies are
## used instead.
##
## Firing, projectiles, health, destruction and cleanup live in Turret (shared with
## the MG and the SGun).

signal barrel_fired(barrel: int, muzzle_position: Vector2, direction: Vector2)

## How to choose between several targets inside the arc.
enum TargetPriority {
	## Nearest to the gun.
	CLOSEST,
	## Closest to the initial barrel direction (least traverse needed).
	MOST_CENTERED,
}
enum Barrel { ONE, TWO }

@export_group("Detection")
## How far the arc reaches from the gun, in world pixels.
@export_range(16.0, 3000.0, 1.0, "suffix:px") var detection_distance := 380.0:
	set(value):
		detection_distance = value
		_configure_detection()
@export var target_priority := TargetPriority.CLOSEST
## How often a new target is searched for while none is locked.
@export_range(0.0, 2.0, 0.05, "suffix:s") var target_search_interval := 0.1
## The battlefield whose enemies are engaged. Empty = the WarGround this gun is
## placed in (found automatically).
@export var war_ground: Node
## Number of straight edges used to draw the curved end of the arc.
@export_range(4, 64, 1) var arc_segments := 24:
	set(value):
		arc_segments = value
		_configure_detection()

@export_group("Aiming")
## Total traverse of the gun, centred on its initial direction (120 = ±60°).
## Also the width of the detection arc.
@export_range(1.0, 360.0, 1.0, "suffix:°") var aim_angle := 120.0:
	set(value):
		aim_angle = value
		_configure_detection()
## How fast the gun turns.
@export_range(10.0, 1080.0, 1.0, "suffix:°/s") var aim_speed := 130.0
## Only fire once the barrels are within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var aim_tolerance := 5.0
## Swing back to the initial direction when there's nothing to shoot.
@export var return_to_initial_rotation := true

@export_group("Barrels")
@export var barrel_one_firing_point: Marker2D
@export var barrel_two_firing_point: Marker2D

@export_group("Firing Animation")
## Plays the "firing" animation; each barrel uses its own part of it.
@export var firing_animation_player: AnimationPlayer
@export var firing_animation_name: StringName = &"firing"
## Where barrel one's recoil starts in the animation.
@export_range(0.0, 5.0, 0.01, "suffix:s") var barrel_one_animation_start := 0.1
## Where barrel two's recoil starts in the animation.
@export_range(0.0, 5.0, 0.01, "suffix:s") var barrel_two_animation_start := 0.3
## How much of the animation one shot plays before the gun returns to its rest frame.
@export_range(0.01, 5.0, 0.01, "suffix:s") var barrel_animation_length := 0.2
## The frame the gun rests on between shots.
@export var rest_frame := 0

@export_group("Base Vibration")
@export var base_vibration_enabled := true
## Largest jolt of the base, in world pixels (kept small: it must not spoil the aim).
@export_range(0.0, 10.0, 0.1, "suffix:px") var base_vibration_amplitude := 1.6
@export_range(0.01, 1.0, 0.01, "suffix:s") var base_vibration_duration := 0.09
## Jolts per second while it vibrates.
@export_range(10.0, 120.0, 1.0, "suffix:Hz") var base_vibration_frequency := 55.0

## Arc origin (the gun's pivot) and initial barrel direction, in this node's local space.
var _origin_local := Vector2.ZERO
var _forward_local := Vector2.RIGHT
var next_barrel := Barrel.ONE
var _next_search_msec := 0
var _gun_sprite: Sprite2D
var _animation_end := -1.0
var _base_rest_position := Vector2.ZERO
var _vibration_left := 0.0
var _vibration_step := 0.0


func _bind_nodes() -> void:
	gun = $SG_Base/SG
	base = $SG_Base
	detection_area = $SensingZone
	hurtbox_shape = $CollisionShape2D


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	_gun_sprite = gun
	if firing_animation_player == null:
		firing_animation_player = get_node_or_null("AnimationPlayer_SG") as AnimationPlayer
	if war_ground == null:
		war_ground = _find_war_ground()
	_select_barrel(Barrel.ONE)
	_show_rest_frame()
	for point in [barrel_one_firing_point, barrel_two_firing_point]:
		if point == null:
			push_warning("%s: a barrel firing point is not assigned." % name)


## The base's rest position too: the vibration always settles back on it.
func _capture_rest_pose() -> void:
	super()
	_base_rest_position = base.position


## The WarGround this gun stands in: the nearest ancestor that spawns enemies.
func _find_war_ground() -> Node:
	var node := get_parent()
	while node:
		if node.has_signal(&"enemy_spawned"):
			return node
		node = node.get_parent()
	return null


## Builds the arc-shaped sensing polygon from the gun's initial pose in the scene.
## Also runs in the editor, so the arc previews live while tweaking the values.
func _configure_detection() -> void:
	var base_node := get_node_or_null("SG_Base") as Node2D
	var gun_node := get_node_or_null("SG_Base/SG") as Node2D
	var polygon_node := get_node_or_null("SensingZone/ArcShape") as CollisionPolygon2D
	if base_node == null or gun_node == null or polygon_node == null:
		return
	# At runtime the gun may already be turned; the arc always uses the initial pose.
	var initial_rotation := _gun_rest_rotation if _rest_pose_captured else gun_node.rotation
	var initial_position := _gun_rest_position if _rest_pose_captured else gun_node.position
	var base_position := _base_rest_position if _rest_pose_captured else base_node.position
	var base_transform := Transform2D(base_node.rotation, base_node.scale, base_node.skew, base_position)

	# The gun sits on the base: bring its pivot and direction into this node's space.
	_origin_local = base_transform * initial_position
	_forward_local = base_transform.basis_xform(Vector2.from_angle(initial_rotation + deg_to_rad(barrel_direction_degrees))).normalized()

	# Sizes are in world pixels, so undo this node's scale.
	var node_scale := maxf(absf(global_scale.x if is_inside_tree() else scale.x), 0.001)
	var radius := detection_distance / node_scale
	var half := _half_aim_angle()
	var start := _forward_local.angle() - half

	var points := PackedVector2Array()
	var full_circle := aim_angle >= 360.0
	if not full_circle:
		points.append(_origin_local)
	var steps := arc_segments if not full_circle else arc_segments - 1
	for i in steps + 1:
		var angle := start + (2.0 * half) * float(i) / float(arc_segments)
		points.append(_origin_local + Vector2.from_angle(angle) * radius)
	polygon_node.position = Vector2.ZERO
	polygon_node.rotation = 0.0
	polygon_node.polygon = points


func get_detection_reach() -> float:
	return detection_distance


func _half_aim_angle() -> float:
	return deg_to_rad(clampf(aim_angle, 1.0, 360.0)) * 0.5


# --- Geometry --------------------------------------------------------------

## World-space unit vector of the gun's initial barrel direction (centre of the arc).
func _get_initial_forward() -> Vector2:
	return global_transform.basis_xform(_forward_local).normalized()


## World position of the arc's origin (the gun's pivot).
func _arc_origin() -> Vector2:
	return global_transform * _origin_local


## The point on a body that's checked and aimed at: its aim point / hit box center.
func _target_point(body: Node2D) -> Vector2:
	return _find_aim_node(body).global_position


## Signed angle (radians) from the initial barrel direction to the target, as seen
## from the gun. 0 = dead ahead of the initial direction.
func _get_target_angle(body: Node2D) -> float:
	var to_target := _target_point(body) - _arc_origin()
	return angle_difference(_get_initial_forward().angle(), to_target.angle())


func _target_reference_point() -> Vector2:
	return _arc_origin()


func _range_center() -> Vector2:
	return _arc_origin()


# --- Targeting (enemies on WarGround) --------------------------------------

## Keeps the locked target while it stays valid; otherwise releases it and, at most
## every target_search_interval, picks the best enemy in the arc.
func _update_target() -> void:
	if target and _is_valid_target(target):
		return
	if target:
		_set_target(null)
		target_lost.emit()
	var now := Time.get_ticks_msec()
	if now < _next_search_msec:
		return
	_next_search_msec = now + int(target_search_interval * 1000.0)
	var found := _find_target()
	if found:
		_set_target(found)
		target_acquired.emit(found)


## Every enemy on WarGround (any type, as long as it's in target_group and alive),
## or the SensingZone's bodies when there is no WarGround.
func _get_candidates() -> Array[Node2D]:
	var candidates: Array[Node2D] = []
	if war_ground and is_instance_valid(war_ground):
		for child in war_ground.get_children():
			if child is Node2D and child.is_in_group(target_group):
				candidates.append(child)
		return candidates
	for i in range(_bodies_in_range.size() - 1, -1, -1):
		if not is_instance_valid(_bodies_in_range[i]):
			_bodies_in_range.remove_at(i)
	candidates.assign(_bodies_in_range)
	return candidates


## Alive, in the target group, never a defender, within detection_distance and
## inside the aim arc.
func _is_valid_target(body: Variant) -> bool:
	return super(body) \
		and not body.is_in_group(DEFENDER_GROUP) \
		and _is_target_in_range(body) \
		and _is_target_within_aim_arc(body)


func _is_target_in_range(body: Node2D) -> bool:
	return _arc_origin().distance_to(_target_point(body)) <= detection_distance


func _is_target_within_aim_arc(body: Node2D) -> bool:
	return absf(_get_target_angle(body)) <= _half_aim_angle()


## Best enemy in the arc according to target_priority (lowest score wins).
func _find_target() -> Node2D:
	var best: Node2D = null
	var best_score := INF
	for body in _get_candidates():
		if not _is_valid_target(body):
			continue
		var score := _target_score(body)
		if score < best_score:
			best_score = score
			best = body
	return best


func _target_score(body: Node2D) -> float:
	match target_priority:
		TargetPriority.MOST_CENTERED:
			return absf(_get_target_angle(body))
		_:
			return _arc_origin().distance_squared_to(_target_point(body))


## The SensingZone only matters without a WarGround; there a body leaving it is
## handled by the base class.
func _on_body_exited(body: Node2D) -> void:
	if war_ground:
		_bodies_in_range.erase(body)
		return
	super(body)


# --- Aiming (traverse limited to the arc) ----------------------------------

func _update_aim(delta: float) -> void:
	if target:
		_turn_toward(_get_clamped_target_rotation(target), delta)
	elif return_to_initial_rotation:
		_turn_toward(_gun_rest_rotation, delta)


## SG local rotation that points the barrels at the target, clamped to the arc.
func _get_clamped_target_rotation(body: Node2D) -> float:
	var half := _half_aim_angle()
	return _gun_rest_rotation + clampf(_get_target_angle(body), -half, half)


## Turns within the arc only: works on the offset from the initial rotation, so the
## gun can never swing the "short way" round through the forbidden side.
func _turn_toward(desired_rotation: float, delta: float) -> void:
	var half := _half_aim_angle()
	var current_offset := angle_difference(_gun_rest_rotation, _aim_rotation)
	var desired_offset := clampf(angle_difference(_gun_rest_rotation, desired_rotation), -half, half)
	var new_offset := move_toward(current_offset, desired_offset, deg_to_rad(aim_speed) * delta)
	_aim_rotation = _gun_rest_rotation + clampf(new_offset, -half, half)


func _is_aimed() -> bool:
	if target == null:
		return false
	return absf(angle_difference(_aim_rotation, _get_clamped_target_rotation(target))) <= deg_to_rad(aim_tolerance)


# --- Dual-barrel firing ----------------------------------------------------

func _can_fire() -> bool:
	return super() and is_alive() and is_instance_valid(target) and _is_valid_target(target)


## One shot from the barrel whose turn it is, then the other barrel is next.
func _fire() -> void:
	# Validate the enemy right before the shot: it may have died this frame.
	if not is_instance_valid(target) or not _is_valid_target(target):
		return
	var barrel := next_barrel
	_select_barrel(barrel)
	super()
	barrel_fired.emit(barrel, _muzzle_position(), Vector2.from_angle(_shot_angle()))
	_start_base_vibration()
	next_barrel = Barrel.TWO if barrel == Barrel.ONE else Barrel.ONE


## Points the Turret's firing point and muzzle effects at one barrel.
func _select_barrel(barrel: Barrel) -> void:
	var point := barrel_one_firing_point if barrel == Barrel.ONE else barrel_two_firing_point
	if point == null:
		return
	firing_point = point
	muzzle_flash = point.get_node_or_null("MuzzleFlash") as Sprite2D
	muzzle_light = point.get_node_or_null("MuzzleLight") as PointLight2D


## Both barrels smoke while the gun keeps firing.
func _set_continuous_effects(active: bool) -> void:
	super(active)
	for point in [barrel_one_firing_point, barrel_two_firing_point]:
		if point == null:
			continue
		var smoke := point.get_node_or_null("MuzzleSmoke") as CPUParticles2D
		if smoke and smoke != muzzle_smoke:
			smoke.emitting = active


## The barrel's own part of "firing" (its recoil), restarted on every shot so
## consecutive shots never stack.
func _play_fire_animation() -> void:
	if firing_animation_player == null or not firing_animation_player.has_animation(firing_animation_name):
		return
	var start := barrel_one_animation_start if next_barrel == Barrel.ONE else barrel_two_animation_start
	firing_animation_player.stop()
	firing_animation_player.play(firing_animation_name)
	firing_animation_player.seek(start, true)
	_animation_end = start + barrel_animation_length


func _stop_firing() -> void:
	super()
	_finish_fire_animation()


func _finish_fire_animation() -> void:
	_animation_end = -1.0
	if firing_animation_player and firing_animation_player.current_animation == firing_animation_name:
		firing_animation_player.stop()
	_show_rest_frame()


func _show_rest_frame() -> void:
	if _gun_sprite:
		_gun_sprite.frame = clampi(rest_frame, 0, _gun_sprite.hframes * _gun_sprite.vframes - 1)


# --- Base vibration --------------------------------------------------------

## A short jolt; each shot restarts it, so shots never add up.
func _start_base_vibration() -> void:
	if not base_vibration_enabled or base_vibration_amplitude <= 0.0:
		return
	_vibration_left = base_vibration_duration
	_vibration_step = 0.0


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or state != State.ACTIVE:
		return
	_update_fire_animation()
	_update_base_vibration(delta)


## Ends the barrel's part of the animation, back on the rest frame.
func _update_fire_animation() -> void:
	if _animation_end < 0.0 or firing_animation_player == null:
		return
	if not firing_animation_player.is_playing() or firing_animation_player.current_animation_position >= _animation_end:
		_finish_fire_animation()


## Jitters the base around its rest position, fading out, then puts it back exactly.
func _update_base_vibration(delta: float) -> void:
	if _vibration_left <= 0.0:
		return
	_vibration_left -= delta
	if _vibration_left <= 0.0:
		_reset_base_position()
		return
	_vibration_step -= delta
	if _vibration_step > 0.0:
		return
	_vibration_step = 1.0 / base_vibration_frequency
	var strength := base_vibration_amplitude * (_vibration_left / base_vibration_duration)
	var local_strength := strength / maxf(absf(global_scale.x), 0.001)
	base.position = _base_rest_position + Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * local_strength


func _reset_base_position() -> void:
	_vibration_left = 0.0
	base.position = _base_rest_position


# --- Destruction -----------------------------------------------------------

func _stop_all_activity() -> void:
	_reset_base_position()
	_finish_fire_animation()
	super()

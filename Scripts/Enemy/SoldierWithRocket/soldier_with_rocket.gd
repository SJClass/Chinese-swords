extends "res://Scripts/Enemy/Soldier/Soldier.gd"
## Soldier armed with an RPG. Everything soldier-like (walking, enemy group, target
## detection and validation, aiming, health bar, hit reaction, death) comes from
## Soldier.gd; this script only replaces the rifle with a rocket attack cycle:
##
##   WALKING ("walking") -> target found -> AIMING (stops) -> aimed -> SHOOTING
##   (one cycle of "ShootOrFire", rocket leaves on the launch frame) -> REFILLING
##   (refill_animation, or holding the ready pose) -> WALKING
##   Any state -> DEAD ("Death") when health reaches zero.
##
## Animations play on AnimationPlayer_soldier (found by Soldier.gd); no AnimationTree.
##
## Movement is only allowed in WALKING, so the soldier stays exactly where it
## stopped for the whole shoot-and-refill cycle.

enum SoldierRocketState { WALKING, AIMING, SHOOTING, REFILLING, DEAD }

## Defenders join this group; only their projectiles can hurt this soldier.
const DEFENDER_GROUP := &"defender"
const ENEMY_GROUP := &"player"
const DEFAULT_RPG_ROCKET := preload("res://scenes/Enemy/SoldierWithRocket/rpg_rocket.tscn")
const RPG_ROCKET_TEXTURE := preload("res://assets/Enemy/SoldierWithRocket/rpg_rocket_fire.png")

@export_category("Rocket")
@export var rocket_scene: PackedScene = DEFAULT_RPG_ROCKET
@export var rocket_texture: Texture2D = RPG_ROCKET_TEXTURE
## Size of the flying rocket relative to its texture.
@export var rocket_sprite_scale := Vector2(0.25, 0.25)
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var rocket_speed := 300.0
@export_range(0.0, 5000.0, 1.0) var rocket_damage := 30.0
## Minimum refill time. The refill lasts the "Refilling" animation or this long,
## whichever is longer; no rocket can be fired until it ends.
@export_range(0.0, 60.0, 0.1, "suffix:s") var rocket_refill_time := 2.0
## Rockets fly a little past fire_range before giving up.
@export_range(0.0, 1000.0, 1.0, "suffix:px") var rocket_range_margin := 80.0

@export_category("Animations")
@export var walk_animation: StringName = &"walking"
@export var shoot_animation: StringName = &"ShootOrFire"
## Time in shoot_animation where the sprite sheet shows the launch flash; the rocket,
## launch smoke and sound go off then. (A "_on_rocket_launch_frame" key in the
## animation still works too; whichever comes first launches, only once.)
@export_range(0.0, 5.0, 0.01, "suffix:s") var rocket_launch_time := 0.1
## Optional. Empty = hold the ready pose (RESET) while refilling. The scene's old
## "Refilling" track points at frames of the previous sprite sheet.
@export var refill_animation: StringName = &""

@export_category("Effects")
@export var rocket_launch_effect_enabled := true
@export var rocket_trail_enabled := true
@export var rocket_impact_effect_enabled := true
## Flash + back-blast smoke at the tube when the rocket leaves.
@export var launch_smoke: CPUParticles2D

@export_category("Health")
## Accept damage from sources that don't say who fired them (e.g. future traps).
## Off = only defender projectiles/nodes can hurt the soldier.
@export var accept_unowned_damage := false

var rocket_state := SoldierRocketState.WALKING
## Movement is allowed only while walking.
var can_move := true

var _refill_timer: Timer
## Ends the shot after one cycle of the shoot animation (it may loop, so
## animation_finished can't be relied on).
var _shot_timer: Timer
var _rocket_fired_this_cycle := false


func _ready() -> void:
	_initialize_soldier()
	super()


func _initialize_soldier() -> void:
	_refill_timer = Timer.new()
	_refill_timer.one_shot = true
	_refill_timer.timeout.connect(_finish_refilling)
	add_child(_refill_timer)
	_shot_timer = Timer.new()
	_shot_timer.one_shot = true
	_shot_timer.timeout.connect(_finish_shot)
	add_child(_shot_timer)
	# Animations are driven directly so they follow the attack cycle exactly.
	if animation_tree:
		animation_tree.active = false
	animation_player.animation_finished.connect(_on_animation_finished)
	if launch_smoke:
		launch_smoke.emitting = false
	_play_animation(walk_animation)


# --- Frame update ----------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state != State.ALIVE:
		return
	match rocket_state:
		SoldierRocketState.WALKING:
			_update_target()
			_aim_at_target(delta)
			if target:
				_lock_target()
		SoldierRocketState.AIMING:
			if not _is_locked_target_valid():
				_release_target()
			else:
				_aim_at_target(delta)
				if _is_target_within_firing_angle():
					_start_rocket_attack()
		SoldierRocketState.SHOOTING:
			# Keep the tube on the locked target until the rocket has left.
			if not _rocket_fired_this_cycle:
				if _is_locked_target_valid():
					_aim_at_target(delta)
					if _is_launch_frame_reached():
						_on_rocket_launch_frame()
				else:
					_cancel_rocket_attack()
		SoldierRocketState.REFILLING:
			pass
	_update_movement(delta)


## Walks only when the combat state allows it; stationary otherwise.
func _update_movement(delta: float) -> void:
	var marching := can_move and rocket_state == SoldierRocketState.WALKING
	if unsticking:
		velocity = Vector2.ZERO  # UnstickMover moves it; legs keep walking
	elif marching:
		_move_forward()
	else:
		velocity = Vector2.ZERO
	if not unsticking:
		_update_make_way(delta)
	_keep_inside_battlefield()
	_animate_body(delta, marching or unsticking)


## Only while walking (aiming, firing and reloading are standing still on purpose).
func wants_to_advance() -> bool:
	return state == State.ALIVE and can_move and rocket_state == SoldierRocketState.WALKING and _lane_target == null


# --- Targeting -------------------------------------------------------------

## A defender that still exists, is alive and is still inside fire_range.
func _is_locked_target_valid() -> bool:
	if not _is_valid_target(target) or target not in _opponents_in_range:
		return false
	return not target.has_method("is_alive") or target.is_alive()


func _is_target_in_range() -> bool:
	return _is_locked_target_valid()


## Same aiming rule as the rifle soldier: the weapon must point within
## max_aim_error_degrees of the target.
func _is_target_within_firing_angle() -> bool:
	return target != null \
		and absf(angle_difference(_aim_rotation, _desired_aim_rotation())) <= deg_to_rad(max_aim_error_degrees)


## Target found while walking: stop and aim.
func _lock_target() -> void:
	_stop_movement_for_attack()
	_set_rocket_state(SoldierRocketState.AIMING)


func _release_target() -> void:
	target = null
	target_lost.emit()
	_resume_walking()


# --- Rocket attack cycle ---------------------------------------------------

func _stop_movement_for_attack() -> void:
	can_move = false
	velocity = Vector2.ZERO
	# Hold the ready pose (rocket loaded) while aiming.
	if not _play_animation(&"RESET"):
		animation_player.stop()


func _start_rocket_attack() -> void:
	_set_rocket_state(SoldierRocketState.SHOOTING)
	_rocket_fired_this_cycle = false
	_play_shoot_animation()


func _play_shoot_animation() -> void:
	if not _play_animation(shoot_animation):
		# No animation: fire straight away and go on to refilling.
		_on_rocket_launch_frame()
		_start_refilling()
		return
	_shot_timer.start(maxf(animation_player.get_animation(shoot_animation).length, 0.01))


func _is_launch_frame_reached() -> bool:
	return animation_player.current_animation == shoot_animation \
		and animation_player.current_animation_position >= rocket_launch_time


## Fires the rocket on the frame where it leaves the tube (rocket_launch_time, or an
## animation key), so the projectile and the picture are in sync.
func _on_rocket_launch_frame() -> void:
	if state != State.ALIVE or rocket_state != SoldierRocketState.SHOOTING or _rocket_fired_this_cycle:
		return
	if not _is_locked_target_valid():
		_cancel_rocket_attack()
		return
	_fire_rocket()


func _fire_rocket() -> void:
	_rocket_fired_this_cycle = true
	var from := firing_point.global_position
	var direction := (_find_aim_point(target) - from).normalized()
	_create_rocket_projectile(from, direction)
	if rocket_launch_effect_enabled:
		_play_launch_effect(from, direction)
	_play_fire_sound()
	fired.emit(from, direction)


func _create_rocket_projectile(from: Vector2, direction: Vector2) -> Node2D:
	var rocket := rocket_scene.instantiate() as Node2D
	if "speed" in rocket:
		rocket.set("speed", rocket_speed)
	if "damage" in rocket:
		rocket.set("damage", rocket_damage)
	if "shooter_group" in rocket:
		rocket.set("shooter_group", ENEMY_GROUP)
	if "target_group" in rocket:
		rocket.set("target_group", DEFENDER_GROUP)
	if "trail_enabled" in rocket:
		rocket.set("trail_enabled", rocket_trail_enabled)
	if not rocket_impact_effect_enabled:
		var impact := rocket.get_node_or_null("Impact")
		if impact:
			impact.queue_free()
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(rocket)
	if rocket.has_method("launch_with_texture"):
		rocket.launch_with_texture(rocket_texture, rocket_sprite_scale, from, direction,
			fire_range + rocket_range_margin, target)
	return rocket


## Trail is part of the rocket scene; this keeps the recommended entry point.
func _create_rocket_trail() -> void:
	pass


func _play_launch_effect(at: Vector2, direction: Vector2) -> void:
	_play_muzzle_flash()
	if launch_smoke:
		launch_smoke.global_position = at
		# Blast comes out of the back of the tube as well as the front.
		launch_smoke.global_rotation = direction.angle() - PI * 0.5
		launch_smoke.restart()


## Target died or left before the rocket was launched: abandon the shot.
func _cancel_rocket_attack() -> void:
	_shot_timer.stop()
	target = null
	target_lost.emit()
	_resume_walking()


func _on_animation_finished(anim_name: StringName) -> void:
	if state != State.ALIVE:
		return
	if anim_name == shoot_animation:
		_finish_shot()


## One cycle of the shoot animation is over: refill, or give up if the rocket
## never left (target lost).
func _finish_shot() -> void:
	if state != State.ALIVE or rocket_state != SoldierRocketState.SHOOTING:
		return
	_shot_timer.stop()
	if _rocket_fired_this_cycle:
		_start_refilling()
	else:
		_cancel_rocket_attack()


func _start_refilling() -> void:
	_set_rocket_state(SoldierRocketState.REFILLING)
	target = null
	var duration := rocket_refill_time
	if _play_animation(refill_animation):
		duration = maxf(duration, animation_player.get_animation(refill_animation).length)
	elif not _play_animation(&"RESET"):
		animation_player.stop()
	_refill_timer.start(maxf(duration, 0.01))


func _finish_refilling() -> void:
	if state != State.ALIVE or rocket_state != SoldierRocketState.REFILLING:
		return
	_resume_walking()


func _resume_walking() -> void:
	_rocket_fired_this_cycle = false
	can_move = true
	_set_rocket_state(SoldierRocketState.WALKING)
	_play_animation(walk_animation)


func _set_rocket_state(new_state: SoldierRocketState) -> void:
	rocket_state = new_state


## Plays an animation from the start. Returns false if it doesn't exist.
func _play_animation(anim_name: StringName) -> bool:
	if not animation_player.has_animation(anim_name):
		return false
	if anim_name == walk_animation:
		_start_walk_animation(anim_name)  # Soldier.gd: speed follows the ground covered
		return true
	animation_player.speed_scale = 1.0
	animation_player.play(anim_name)
	animation_player.seek(0.0, true)
	return true


func _walk_animation_name() -> StringName:
	return walk_animation


## Aim point on a target: its hit box centre when it has one.
func _find_aim_point(node: Node2D) -> Vector2:
	# Large targets (e.g. the sector) say where to aim from here.
	if node.has_method("get_aim_point_for"):
		return node.get_aim_point_for(global_position)
	for child in node.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			return child.global_position
	return node.global_position


## Rocket soldiers don't use the rifle loop.
func _update_weapon(_delta: float) -> void:
	pass


# --- Damage ----------------------------------------------------------------

## Projectiles call this. Only defender damage counts; health, bar, hit reaction
## and death are the soldier's own.
func take_damage(amount: float, source: Node = null) -> void:
	_take_damage(amount, source)


func _take_damage(amount: float, source: Node) -> void:
	if not _is_valid_damage_source(source):
		return
	super.take_damage(amount, source)


func _is_valid_damage_source(source: Node) -> bool:
	if source == null or not is_instance_valid(source):
		return accept_unowned_damage
	var shooter_group: StringName = source.get("shooter_group") if "shooter_group" in source else &""
	if shooter_group != &"":
		return shooter_group == DEFENDER_GROUP
	if source.is_in_group(ENEMY_GROUP):
		return false
	if source.is_in_group(DEFENDER_GROUP):
		return true
	return accept_unowned_damage


# --- Death -----------------------------------------------------------------

## Soldier's shutdown plus the rocket cycle: no more moving, aiming or refilling.
func _disable_weapon() -> void:
	super()
	_set_rocket_state(SoldierRocketState.DEAD)
	can_move = false
	_rocket_fired_this_cycle = true
	if _refill_timer:
		_refill_timer.stop()
	if _shot_timer:
		_shot_timer.stop()
	if launch_smoke:
		launch_smoke.emitting = false


func _cleanup() -> void:
	_cleanup_player()


func _cleanup_player() -> void:
	super()
	if _refill_timer:
		_refill_timer.stop()
	if _shot_timer:
		_shot_timer.stop()
	if animation_player.animation_finished.is_connected(_on_animation_finished):
		animation_player.animation_finished.disconnect(_on_animation_finished)

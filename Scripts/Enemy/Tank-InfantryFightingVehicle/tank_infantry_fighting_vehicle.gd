extends CharacterBody2D
## Enemy infantry fighting vehicle.
##
## Drives forward (the node's local up, -Y, like the soldiers) and only stops when
## something blocks the path ahead; firing never stops it. Its gun turret turns
## independently within ±aim_angle/2 of its initial direction and fires shells at
## defenders (MG, SG, ...) in range. Only defender-owned projectiles can hurt it.
##
## Movement and combat run side by side: MOVING/STOPPED is independent of
## IDLE/FIRING. Once health reaches zero the life state takes over:
## ALIVE -> DYING (everything stops, explosion plays) -> DESTROYED (removed).

enum MoveState { MOVING, STOPPED }
enum CombatState { IDLE, FIRING }
enum LifeState { ALIVE, DYING, DESTROYED }

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, source: Node)
signal destroyed(vehicle: Node2D)
## Common enemy-death notification (every enemy type has it): emitted exactly once,
## when health reaches zero and before the explosion/removal. The level (WarScene)
## counts these to decide victory.
signal enemy_destroyed(enemy: Node2D)
signal target_acquired(target: Node2D)
signal target_lost
signal fired(muzzle_position: Vector2, direction: Vector2)

## The enemy/opponent group. Historically named "player": soldiers join it and the
## defender turrets target it.
const ENEMY_GROUP := &"player"
## Extra group for vehicles, so weapons can single them out (e.g. rocket launchers).
const VEHICLE_GROUP := &"vehicle"
## Group of the defenders (MG, SG, ...). Only their projectiles damage the vehicle.
const DEFENDER_GROUP := &"defender"
const DEFAULT_SHELL := preload("res://scenes/Enemy/Tank-InfantryFightingVehicle/tank_shell.tscn")
const SILENT_DB := -60.0

@export_category("Movement")
@export_range(0.0, 400.0, 1.0, "suffix:px/s") var movement_speed := 50.0
## How far ahead of the hull the path is checked for obstacles.
@export_range(1.0, 300.0, 1.0, "suffix:px") var obstacle_detection_distance := 30.0
## Width of the checked path (roughly the hull width).
@export_range(4.0, 300.0, 1.0, "suffix:px") var obstacle_detection_width := 64.0
## Distance from the vehicle's centre to the front of the hull.
@export_range(0.0, 200.0, 1.0, "suffix:px") var hull_front_offset := 36.0
## Physics layers that block the vehicle (1 = soldiers/vehicles, 2 = defenders).
@export_flags_2d_physics var obstacle_mask := 3
## Re-enter from the opposite side after leaving the battlefield (like the soldiers).
@export var loop_across_battlefield := true
@export var movement_animation: StringName = &"Run"

@export_category("Combat")
## Defenders inside this radius (world pixels) are engaged.
@export_range(16.0, 2000.0, 1.0, "suffix:px") var firing_range := 250.0:
	set(value):
		firing_range = value
		_apply_firing_range()
## Shots per second.
@export_range(0.05, 10.0, 0.05, "suffix:shots/s") var firing_rate := 1.5
## Damage per shell.
@export_range(0.0, 1000.0, 0.5) var damage := 10.0
## Total turret traverse, centred on its initial direction (120 = ±60°).
@export_range(1.0, 360.0, 1.0, "suffix:°") var aim_angle := 120.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var projectile_speed := 400.0
@export var projectile_scene: PackedScene = DEFAULT_SHELL
## How fast the turret turns.
@export_range(10.0, 720.0, 1.0, "suffix:°/s") var aim_speed := 90.0
## Fire once the barrel is within this angle of the target.
@export_range(0.5, 30.0, 0.5, "suffix:°") var aim_tolerance := 4.0
@export_range(0.0, 15.0, 0.1, "suffix:°") var spread_degrees := 1.0
## Swing the turret back to its initial direction when there's nothing to shoot.
@export var return_to_initial_rotation := true

@export_category("Health")
@export_range(1.0, 10000.0, 1.0) var max_health := 100.0
## Accept damage from sources that don't say who fired them (e.g. future traps).
## Off = only projectiles/nodes that belong to the defender group can hurt the vehicle.
@export var accept_unowned_damage := false

@export_category("Audio")
@export var enable_fire_audio := true
## Played on every cannon shot.
@export var fire_sound_effect: SoundEffect
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var fire_volume_db := 0.0
## Played once when the vehicle explodes.
@export var destroyed_sound_effect: SoundEffect
## Engine/tracks loop, heard only while the vehicle drives (none = silent).
@export var engine_sound: AudioStream
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var engine_volume_db := -12.0
## Distance (world pixels) at which the engine fades out completely.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var engine_max_distance := 1400.0
@export_range(0.0, 3.0, 0.05, "suffix:s") var engine_fade_time := 0.4

@export_category("Effects")
@export var muzzle_flash_enabled := true
@export var recoil_enabled := true
@export var explosion_enabled := true
@export_range(0.0, 20.0, 0.5, "suffix:px") var recoil_distance := 5.0
@export_range(0.01, 0.5, 0.01, "suffix:s") var recoil_duration := 0.08
@export_range(0.01, 0.3, 0.005, "suffix:s") var muzzle_flash_duration := 0.09
@export var hit_flash_color := Color(1.0, 0.6, 0.5)
@export var destroyed_tint := Color(0.3, 0.27, 0.24)
## Brightness of the explosion's light flash on the ground around the vehicle.
@export_range(0.0, 8.0, 0.1) var explosion_light_energy := 1.2
## Minimum time the wreck stays before fading, even if the particles finish sooner.
@export_range(0.0, 10.0, 0.1, "suffix:s") var explosion_duration := 1.8
@export_range(0.0, 3.0, 0.05, "suffix:s") var wreck_fade_time := 0.5

# Vehicles built on this script with other node names (e.g. the APC) override the
# _find_* functions; the muzzle flash/smoke and the explosion node are optional.
@onready var base_sprite: Sprite2D = _find_base_sprite()
@onready var gun: Sprite2D = _find_gun()
@onready var firing_point: Marker2D = gun.get_node_or_null("FiringPoint") as Marker2D
@onready var muzzle_flash: Sprite2D = gun.get_node_or_null("FiringPoint/MuzzleFlash") as Sprite2D
@onready var muzzle_smoke: CPUParticles2D = gun.get_node_or_null("FiringPoint/MuzzleSmoke") as CPUParticles2D
@onready var health_bar: ProgressBar = $ProgressBar
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
@onready var detection_area: Area2D = $DetectionArea
@onready var obstacle_cast: ShapeCast2D = $ObstacleCast
@onready var animation_player: AnimationPlayer = _find_animation_player()
@onready var explosion: Node2D = get_node_or_null("Effects/ExplosionEffect") as Node2D

var move_state := MoveState.MOVING
var combat_state := CombatState.IDLE
var life_state := LifeState.ALIVE
var current_health := 0.0
## Defender currently being engaged.
var target: Node2D

var _candidates: Array[Node2D] = []
var _gun_rest_rotation := 0.0
var _gun_rest_position := Vector2.ZERO
var _aim_rotation := 0.0
var _cooldown := 0.0
## Movement slow-downs by their source (e.g. each TankTrap it is inside), as
## multipliers of movement_speed; the strongest one applies. movement_speed itself
## is never changed, so removing one source can't undo another.
var _speed_modifiers := {}
var _bounds := Rect2()
var _active_projectiles: Array[Node] = []
var _recoil_tween: Tween
var _flash_tween: Tween
var _hit_tween: Tween
var _destroy_tween: Tween
var _engine_player: AudioStreamPlayer2D
var _engine_tween: Tween
## Guards enemy_destroyed so a vehicle is only ever counted once.
var death_processed := false


func _find_base_sprite() -> Sprite2D:
	return get_node_or_null("Sprite2D_Base") as Sprite2D


func _find_gun() -> Sprite2D:
	return get_node_or_null("Sprite2D_Gun") as Sprite2D


func _find_animation_player() -> AnimationPlayer:
	return get_node_or_null("AnimationPlayer") as AnimationPlayer


func _ready() -> void:
	_initialize_vehicle()
	# Tile layers must be ready before the battlefield bounds can be measured.
	await get_tree().process_frame
	if is_instance_valid(self) and life_state == LifeState.ALIVE:
		_bounds = _compute_battlefield_bounds()


func _initialize_vehicle() -> void:
	add_to_group(ENEMY_GROUP)
	add_to_group(VEHICLE_GROUP)
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

	current_health = max_health
	_update_health_bar()

	_gun_rest_rotation = gun.rotation
	_gun_rest_position = gun.position
	_aim_rotation = gun.rotation

	_apply_firing_range()
	detection_area.area_entered.connect(_on_candidate_entered)
	detection_area.area_exited.connect(_on_candidate_exited)
	detection_area.body_entered.connect(_on_candidate_entered)
	detection_area.body_exited.connect(_on_candidate_exited)

	_configure_obstacle_cast()
	if muzzle_flash:
		muzzle_flash.hide()
	if muzzle_smoke:
		muzzle_smoke.emitting = false
	_set_explosion_emitting(false)
	_create_engine_player()

	# The movement animation is driven here so it can follow the actual movement.
	var tree := get_node_or_null("AnimationTree") as AnimationTree
	if tree:
		tree.active = false
	_start_movement()


func _physics_process(delta: float) -> void:
	if life_state != LifeState.ALIVE:
		return
	_update_movement(delta)
	_update_combat(delta)


# --- Movement --------------------------------------------------------------

## Set by UnstickMover while it eases this vehicle into a free row: driving pauses.
var unsticking := false


## For UnstickMover: stopped only because another enemy unit is in the way (not to
## fight, see _is_holding_on_purpose, nor at a defender or wall).
func wants_to_advance() -> bool:
	return life_state == LifeState.ALIVE and move_state == MoveState.STOPPED \
		and not _is_holding_on_purpose() and _held_by_unit()


## Subclasses that stand still to fight return true while they do.
func _is_holding_on_purpose() -> bool:
	return false


## For UnstickMover: something in the path check is another enemy unit, and nothing in
## it is a defender, a wall or the sector (those are reasons to stop and fight).
func _held_by_unit() -> bool:
	var unit_ahead := false
	for i in obstacle_cast.get_collision_count():
		var other := obstacle_cast.get_collider(i) as Node
		if other == null or other == self:
			continue
		if other is PhysicsBody2D and other.is_in_group(&"player"):
			unit_ahead = true
		else:
			return false
	return unit_ahead


## Forward along the node's local up. Only an obstacle ahead stops it.
func _update_movement(_delta: float) -> void:
	if unsticking:
		velocity = Vector2.ZERO
		return
	var blocked := _check_forward_obstacle()
	if blocked and move_state == MoveState.MOVING:
		_stop_movement()
	elif not blocked and move_state == MoveState.STOPPED:
		_start_movement()

	if move_state == MoveState.MOVING:
		velocity = _forward() * movement_speed * get_speed_multiplier()
		move_and_slide()
		if loop_across_battlefield and _bounds.has_area():
			_wrap_around_battlefield()


## Applies (or updates) the slow-down of one source, e.g. a TankTrap's instance id.
func set_speed_modifier(source_id: int, multiplier: float) -> void:
	_speed_modifiers[source_id] = clampf(multiplier, 0.0, 1.0)


func clear_speed_modifier(source_id: int) -> void:
	_speed_modifiers.erase(source_id)


## 1.0 without modifiers, otherwise the strongest (lowest) one.
func get_speed_multiplier() -> float:
	var multiplier := 1.0
	for value in _speed_modifiers.values():
		multiplier = minf(multiplier, value)
	return multiplier


func _forward() -> Vector2:
	return -global_transform.y.normalized()


func _configure_obstacle_cast() -> void:
	var shape := RectangleShape2D.new()
	shape.size = Vector2(obstacle_detection_width, 4.0)
	obstacle_cast.shape = shape
	obstacle_cast.position = Vector2(0.0, -hull_front_offset)
	obstacle_cast.target_position = Vector2(0.0, -obstacle_detection_distance)
	obstacle_cast.collision_mask = obstacle_mask
	obstacle_cast.collide_with_areas = true
	obstacle_cast.collide_with_bodies = true
	obstacle_cast.add_exception(self)


func _check_forward_obstacle() -> bool:
	obstacle_cast.force_shapecast_update()
	return obstacle_cast.is_colliding()


func _start_movement() -> void:
	move_state = MoveState.MOVING
	_update_movement_animation()
	_update_engine_sound()


func _stop_movement() -> void:
	move_state = MoveState.STOPPED
	velocity = Vector2.ZERO
	_update_movement_animation()
	_update_engine_sound()


## The tracks animate only while the vehicle actually moves.
func _update_movement_animation() -> void:
	if not animation_player.has_animation(movement_animation):
		return
	if move_state == MoveState.MOVING and life_state == LifeState.ALIVE:
		if animation_player.current_animation == movement_animation:
			animation_player.play()  # resume from where it paused
		else:
			animation_player.play(movement_animation)
	else:
		animation_player.pause()


# --- Engine sound ----------------------------------------------------------

func _create_engine_player() -> void:
	if engine_sound == null:
		return
	_engine_player = AudioStreamPlayer2D.new()
	_engine_player.name = "EngineSound"
	_engine_player.stream = engine_sound
	_engine_player.max_distance = engine_max_distance
	_engine_player.volume_db = SILENT_DB
	# Every vehicle sounds a little different and none run in step with another.
	_engine_player.pitch_scale = randf_range(0.94, 1.06)
	add_child(_engine_player)


## The engine is heard while the vehicle drives: fades in on moving, out on stopping.
func _update_engine_sound() -> void:
	if _engine_player == null:
		return
	var running := move_state == MoveState.MOVING and life_state == LifeState.ALIVE
	if running and not _engine_player.playing:
		_engine_player.play(randf() * engine_sound.get_length())
	_fade_engine(engine_volume_db if running else SILENT_DB, not running)


func _fade_engine(volume_db: float, stop_after: bool) -> void:
	if _engine_tween:
		_engine_tween.kill()
	_engine_tween = create_tween()
	_engine_tween.tween_property(_engine_player, "volume_db", volume_db, maxf(engine_fade_time, 0.01))
	if stop_after:
		_engine_tween.tween_callback(_engine_player.stop)


func _wrap_around_battlefield() -> void:
	# Off the far (right) edge: it got past the defences (EnemyEscape), no wrap.
	if _forward().x > 0.0 and global_position.x > _bounds.end.x:
		EnemyEscape.escape(self)
		return
	var forward := _forward()
	var pos := global_position
	if forward.x > 0.0 and pos.x > _bounds.end.x:
		pos.x = _bounds.position.x
	elif forward.x < 0.0 and pos.x < _bounds.position.x:
		pos.x = _bounds.end.x
	if forward.y > 0.0 and pos.y > _bounds.end.y:
		pos.y = _bounds.position.y
	elif forward.y < 0.0 and pos.y < _bounds.position.y:
		pos.y = _bounds.end.y
	# Across the direction of travel the vehicle always stays on the battlefield.
	if absf(forward.x) >= absf(forward.y):
		pos.y = clampf(pos.y, _bounds.position.y, _bounds.end.y)
	else:
		pos.x = clampf(pos.x, _bounds.position.x, _bounds.end.x)
	# Re-entering on the far side: only where nothing stands, else hold at the edge.
	if pos.distance_to(global_position) > 8.0 and not _wrap_entry_clear(pos):
		global_position = global_position.clamp(_bounds.position, _bounds.end)
		return
	global_position = pos


## The far-side entry spot `point` is free (WarGround checks the row); true when there
## is no WarGround to ask.
func _wrap_entry_clear(point: Vector2) -> bool:
	var ground := get_parent()
	return ground == null or not ground.has_method("is_wrap_entry_clear") or ground.is_wrap_entry_clear(self, point)


## Union of the painted area of every TileMapLayer in the hosting scene.
func _compute_battlefield_bounds() -> Rect2:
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
	return bounds


# --- Targeting -------------------------------------------------------------

func _apply_firing_range() -> void:
	var shape_node := get_node_or_null("DetectionArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	circle.radius = firing_range


func _on_candidate_entered(node: Node2D) -> void:
	if node.is_in_group(DEFENDER_GROUP) and node not in _candidates:
		_candidates.append(node)


func _on_candidate_exited(node: Node2D) -> void:
	_candidates.erase(node)
	if node == target:
		_set_target(null)


func _update_target() -> void:
	if _is_valid_target(target):
		return
	var had_target := target != null
	_set_target(_find_target())
	if target:
		target_acquired.emit(target)
	elif had_target:
		target_lost.emit()


## Nearest valid defender inside range and the turret's arc.
func _find_target() -> Node2D:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var best: Node2D = null
	var best_dist := INF
	for node in _candidates:
		if not _is_valid_target(node):
			continue
		var dist := gun.global_position.distance_squared_to(_target_point(node))
		if dist < best_dist:
			best_dist = dist
			best = node
	return best


## A defender (never another enemy), still active, in range and inside the arc.
func _is_valid_target(node: Variant) -> bool:
	if not is_instance_valid(node) or not node.is_in_group(DEFENDER_GROUP) or node.is_in_group(ENEMY_GROUP):
		return false
	if node.has_method("is_alive") and not node.is_alive():
		return false
	return _is_target_in_range(node) and _is_target_within_aim_arc(node)


func _is_target_in_range(node: Node2D) -> bool:
	return gun.global_position.distance_to(_target_point(node)) <= firing_range


func _is_target_within_aim_arc(node: Node2D) -> bool:
	return absf(_get_target_angle(node)) <= _half_aim_angle()


## Signed angle from the turret's initial direction (which turns with the hull) to
## the target. 0 = straight ahead of the initial direction.
func _get_target_angle(node: Node2D) -> float:
	var to_target := _target_point(node) - gun.global_position
	return angle_difference(_initial_gun_direction().angle(), to_target.angle())


func _initial_gun_direction() -> Vector2:
	# The barrel points up (-Y) in the gun texture.
	return Vector2.UP.rotated(global_rotation + _gun_rest_rotation)


func _half_aim_angle() -> float:
	return deg_to_rad(clampf(aim_angle, 1.0, 360.0)) * 0.5


## Aim at the target's hit box centre when it has one.
func _target_point(node: Node2D) -> Vector2:
	# Large targets (e.g. the sector) say where to aim from here.
	if node.has_method("get_aim_point_for"):
		return node.get_aim_point_for(gun.global_position)
	for child in node.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			return child.global_position
	return node.global_position


func _set_target(node: Node2D) -> void:
	target = node


# --- Aiming & firing -------------------------------------------------------

## Runs every frame alongside movement; never touches velocity.
func _update_combat(delta: float) -> void:
	_update_target()
	if target:
		_aim_at_target(delta)
	elif return_to_initial_rotation:
		_turn_gun_toward(_gun_rest_rotation, delta)

	if _can_fire():
		if combat_state != CombatState.FIRING:
			_start_firing()
		_cooldown -= delta
		while _cooldown <= 0.0:
			_fire()
			_cooldown += 1.0 / firing_rate
	else:
		if combat_state == CombatState.FIRING:
			_stop_firing()
		_cooldown = maxf(_cooldown - delta, 0.0)


func _aim_at_target(delta: float) -> void:
	var half := _half_aim_angle()
	_turn_gun_toward(_gun_rest_rotation + clampf(_get_target_angle(target), -half, half), delta)


## Turns within the arc only, working on the offset from the initial rotation so the
## turret never swings round through the forbidden side.
func _turn_gun_toward(desired_rotation: float, delta: float) -> void:
	var half := _half_aim_angle()
	var current := angle_difference(_gun_rest_rotation, _aim_rotation)
	var desired := clampf(angle_difference(_gun_rest_rotation, desired_rotation), -half, half)
	_aim_rotation = _gun_rest_rotation + clampf(move_toward(current, desired, deg_to_rad(aim_speed) * delta), -half, half)
	gun.rotation = _aim_rotation


func _is_aim_aligned() -> bool:
	var half := _half_aim_angle()
	var desired := _gun_rest_rotation + clampf(_get_target_angle(target), -half, half)
	return absf(angle_difference(_aim_rotation, desired)) <= deg_to_rad(aim_tolerance)


func _can_fire() -> bool:
	return target != null and projectile_scene != null and _is_aim_aligned()


func _start_firing() -> void:
	combat_state = CombatState.FIRING


func _stop_firing() -> void:
	combat_state = CombatState.IDLE


func _fire() -> void:
	var direction := _spawn_projectile()
	if muzzle_flash_enabled:
		_play_muzzle_flash()
	if recoil_enabled:
		_apply_recoil()
	if enable_fire_audio:
		BattleAudio.play(fire_sound_effect, self, firing_point.global_position, fire_volume_db)
	fired.emit(firing_point.global_position, direction)


## One shell from the barrel tip, along the barrel's actual direction.
func _spawn_projectile() -> Vector2:
	var angle := gun.global_rotation - PI * 0.5 + deg_to_rad(randf_range(-spread_degrees, spread_degrees))
	var shell := projectile_scene.instantiate() as Node2D
	if "damage" in shell:
		shell.set("damage", damage)
	if "speed" in shell:
		shell.set("speed", projectile_speed)
	if "shooter_group" in shell:
		shell.set("shooter_group", ENEMY_GROUP)
	get_parent().add_child(shell)
	shell.global_position = firing_point.global_position
	shell.global_rotation = angle
	if shell.has_method("set_range_limit"):
		# A little past firing_range so shells reach the far side of a target's hit box.
		shell.set_range_limit(gun.global_position, firing_range + 40.0)
	_active_projectiles.append(shell)
	shell.tree_exiting.connect(_forget_projectile.bind(shell))
	return Vector2.from_angle(angle)


func _forget_projectile(shell: Node) -> void:
	_active_projectiles.erase(shell)


func _play_muzzle_flash() -> void:
	if muzzle_flash == null:
		return
	if _flash_tween:
		_flash_tween.kill()
	muzzle_flash.show()
	muzzle_flash.modulate.a = 1.0
	muzzle_flash.flip_h = randf() < 0.5
	muzzle_flash.scale = Vector2.ONE * randf_range(0.9, 1.2)
	_flash_tween = create_tween()
	_flash_tween.tween_property(muzzle_flash, "modulate:a", 0.0, muzzle_flash_duration)
	_flash_tween.tween_callback(muzzle_flash.hide)
	if muzzle_smoke:
		muzzle_smoke.restart()


## Kicks the gun back along the barrel and eases it home. Only the gun moves.
func _apply_recoil() -> void:
	if _recoil_tween:
		_recoil_tween.kill()
	var back := Vector2.DOWN.rotated(gun.rotation) * recoil_distance
	gun.position = _gun_rest_position
	_recoil_tween = create_tween()
	_recoil_tween.tween_property(gun, "position", _gun_rest_position + back, recoil_duration * 0.35) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(gun, "position", _gun_rest_position, recoil_duration * 0.65) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


# --- Health & damage -------------------------------------------------------

func is_alive() -> bool:
	return life_state == LifeState.ALIVE


## Entry point used by projectiles (and future damage sources).
func take_damage(amount: float, source: Node = null) -> void:
	_take_damage(amount, source)


func _take_damage(amount: float, source: Node) -> void:
	if not is_alive() or amount <= 0.0:
		return
	if not _is_valid_damage_source(source):
		return
	current_health = maxf(current_health - amount, 0.0)
	_update_health_bar()
	damaged.emit(amount, source)
	if not _check_vehicle_destroyed():
		_play_hit_flash()


## Only defenders may hurt the vehicle. A projectile says who fired it through its
## shooter_group; a node source counts by its own group.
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


func _update_health_bar() -> void:
	health_changed.emit(current_health, max_health)
	if health_bar:
		health_bar.max_value = 100.0
		health_bar.value = current_health / max_health * 100.0


func _play_hit_flash() -> void:
	if _hit_tween:
		_hit_tween.kill()
	base_sprite.modulate = hit_flash_color
	gun.modulate = hit_flash_color
	_hit_tween = create_tween().set_parallel()
	_hit_tween.tween_property(base_sprite, "modulate", Color.WHITE, 0.1)
	_hit_tween.tween_property(gun, "modulate", Color.WHITE, 0.1)


## Returns true (and starts the destruction) when health has run out.
func _check_vehicle_destroyed() -> bool:
	if current_health > 0.0 and health_bar.value > 0.0:
		return false
	_destroy_vehicle()
	return true


# --- Destruction -----------------------------------------------------------

func _destroy_vehicle() -> void:
	if life_state != LifeState.ALIVE:
		return
	life_state = LifeState.DYING
	_stop_everything()
	destroyed.emit(self)
	_notify_enemy_destroyed()
	BattleAudio.play(destroyed_sound_effect, self, global_position)

	var effect_time := _play_explosion() if explosion_enabled else 0.0
	# The rest of the sequence belongs to this node's tween, so nothing runs after it's freed.
	_destroy_tween = create_tween()
	_destroy_tween.tween_interval(effect_time)
	_destroy_tween.tween_property(self, "modulate:a", 0.0, wreck_fade_time)
	_destroy_tween.tween_callback(_cleanup_vehicle)
	_destroy_tween.tween_callback(_remove_vehicle)


func _notify_enemy_destroyed() -> void:
	if death_processed:
		return
	death_processed = true
	enemy_destroyed.emit(self)


## Stops movement, firing, targeting, gun rotation and animation; the wreck can no
## longer be targeted, hit or block anything.
func _stop_everything() -> void:
	remove_from_group(ENEMY_GROUP)
	remove_from_group(VEHICLE_GROUP)
	velocity = Vector2.ZERO
	move_state = MoveState.STOPPED
	combat_state = CombatState.IDLE
	animation_player.pause()
	_update_engine_sound()
	_set_target(null)
	_candidates.clear()
	for tween in [_recoil_tween, _flash_tween, _hit_tween]:
		if tween:
			tween.kill()
	if muzzle_flash:
		muzzle_flash.hide()
	if muzzle_smoke:
		muzzle_smoke.emitting = false
	health_bar.hide()

	for signal_callable in [[detection_area.area_entered, _on_candidate_entered], [detection_area.area_exited, _on_candidate_exited], [detection_area.body_entered, _on_candidate_entered], [detection_area.body_exited, _on_candidate_exited]]:
		if signal_callable[0].is_connected(signal_callable[1]):
			signal_callable[0].disconnect(signal_callable[1])
	# Deferred: damage usually arrives from a physics callback.
	detection_area.set_deferred("monitoring", false)
	collision_shape.set_deferred("disabled", true)
	obstacle_cast.enabled = false


## Fireball, sparks, debris, smoke and a flash; the hull is charred and the turret
## knocked askew. Returns how long the wreck should stay before fading.
func _play_explosion() -> float:
	var duration := explosion_duration
	if explosion == null:
		# No explosion node in the scene: the shared big-blast effect, vehicle-sized.
		BallisticEffects.play_explosion(get_parent(), global_position, 70.0, 3.0)
	for particles in (explosion.get_children() if explosion else []):
		if particles is CPUParticles2D:
			particles.restart()
			duration = maxf(duration, particles.lifetime)
	var light := explosion.get_node_or_null("BlastLight") as PointLight2D if explosion else null
	var wreck := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if light:
		light.energy = explosion_light_energy
		wreck.tween_property(light, "energy", 0.0, 0.6)
	base_sprite.modulate = Color.WHITE
	gun.modulate = Color.WHITE
	wreck.tween_property(base_sprite, "modulate", destroyed_tint, 0.3)
	wreck.tween_property(gun, "modulate", destroyed_tint * Color(0.8, 0.8, 0.8), 0.3)
	wreck.tween_property(gun, "rotation", gun.rotation + deg_to_rad(randf_range(20.0, 40.0) * signf(randf() - 0.5)), 0.35)
	return duration


func _set_explosion_emitting(active: bool) -> void:
	if explosion == null:
		return
	for particles in explosion.get_children():
		if particles is CPUParticles2D:
			particles.emitting = active
	var light := explosion.get_node_or_null("BlastLight") as PointLight2D
	if light:
		light.energy = 0.0


func _cleanup_vehicle() -> void:
	if life_state == LifeState.DESTROYED:
		return
	life_state = LifeState.DESTROYED
	set_physics_process(false)
	for tween in [_recoil_tween, _flash_tween, _hit_tween]:
		if tween:
			tween.kill()
	animation_player.stop()
	if _engine_tween:
		_engine_tween.kill()
	if _engine_player:
		_engine_player.stop()
	_set_explosion_emitting(false)
	_set_target(null)
	_candidates.clear()
	# Shells already fired carry on on their own; just drop our references. Their
	# tree_exiting connections are bound to this vehicle and vanish when it's freed.
	_active_projectiles.clear()


func _remove_vehicle() -> void:
	if not is_queued_for_deletion():
		queue_free()

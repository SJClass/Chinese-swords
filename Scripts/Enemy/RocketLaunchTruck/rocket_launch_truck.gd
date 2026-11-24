extends CharacterBody2D
## Enemy mini rocket launcher truck (RocketLaunchTruck.tscn): a ground enemy in
## WarGround, spawned, damaged, counted and removed like the other vehicles ("player"
## + "vehicle" groups, the same health bar, signals and damage rules).
##
## It never stops: it drives forward (local up, -Y, like the other enemies) the whole
## time, firing and reloading included. It doesn't drive over other ground vehicles
## either: one in its path (its obstacle check) makes it steer into a free row beside
## it (1..lane_change_max_rows away) and carry on. While that vehicle is still in its
## path (also during the row change, until it is clear) the truck never goes faster than
## it; with no free row it just follows it. Soldiers step out of its way themselves.
## Its launcher is fixed facing forward: it only
## fires at a defender (any "defender" node, the sector included, as for the other
## enemies) that is within firing_range AND inside the forward cone (±fire_cone_degrees/2).
##
## Salvo: 20 separate rockets (the IFV/RPG rocket, rocket.gd, with TruckRocket.png),
## one from each tube of the 4 x 5 pod in quick succession, each aimed at the target
## within the forward cone plus a little random spread, each flying, trailing smoke,
## hitting (damage once to what it hits, plus a small splash) and exploding on its own.
## Animations (AnimationPlayer, names as in the scene):
##   idle                  standing still (e.g. held by a tank trap)
##   movement              driving, launcher loaded
##   movementAndFiring     driving while the salvo goes off (the rockets leave during it)
##   movementAndReloading  driving while it reloads; only when this animation has
##                         finished can it fire again
## A target that leaves or dies during a salvo doesn't stop it: the remaining rockets
## go forward along the last aim, and rockets already in the air carry on.

enum CombatState { READY, FIRING, RELOADING }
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
signal salvo_finished
signal reloaded

const ENEMY_GROUP := &"player"
const VEHICLE_GROUP := &"vehicle"
const DEFENDER_GROUP := &"defender"
const DEFAULT_ROCKET := preload("res://scenes/Enemy/SoldierWithRocket/rpg_rocket.tscn")
## Ground obstacles (e.g. the SandBagWall, on the defenders' layer 2): the truck stops
## in front of one until it is destroyed (it never steers round one).
const GROUND_OBSTACLE_GROUP := &"ground_obstacle"
const TUBE_COLUMNS := 4
const TUBE_ROWS := 5

@export_category("Movement")
@export_range(0.0, 400.0, 1.0, "suffix:px/s") var movement_speed := 45.0
@export var loop_across_battlefield := true
## Path check in front of the hull, in the truck's own (unscaled) units like the tanks'.
## A ground vehicle in it makes the truck change rows (soldiers read it to step aside).
@export_range(1.0, 600.0, 1.0, "suffix:px") var obstacle_detection_distance := 90.0
@export_range(4.0, 600.0, 1.0, "suffix:px") var obstacle_detection_width := 260.0
@export_range(0.0, 600.0, 1.0, "suffix:px") var hull_front_offset := 210.0
## Sideways speed while changing rows, and how many rows it may move over.
@export_range(10.0, 1000.0, 5.0, "suffix:px/s") var lane_change_speed := 90.0
@export_range(1, 6, 1) var lane_change_max_rows := 2

@export_category("Animations")
@export var idle_animation: StringName = &"idle"
@export var movement_animation: StringName = &"movement"
@export var firing_animation: StringName = &"movementAndFiring"
@export var reloading_animation: StringName = &"movementAndReloading"
## Reload playback speed (the truck can fire again only once the animation is done).
@export_range(0.25, 4.0, 0.05) var reload_speed_scale := 1.5

@export_category("Combat")
## Defenders this close (to their nearest point) are fired on.
@export_range(16.0, 2000.0, 1.0, "suffix:px") var firing_range := 340.0
## Width of the forward firing cone (40 = ±20° from straight ahead).
@export_range(0.0, 120.0, 1.0, "suffix:°") var fire_cone_degrees := 40.0
## Random spread of each rocket around its aim.
@export_range(0.0, 30.0, 0.5, "suffix:°") var spread_degrees := 5.0
@export_range(1, 40, 1) var rockets_per_salvo := 20
## Time into the firing animation of the first and of the last launch (the pod's flash frames).
@export_range(0.0, 10.0, 0.05, "suffix:s") var salvo_start_time := 0.55
@export_range(0.0, 10.0, 0.05, "suffix:s") var salvo_end_time := 1.95
@export_range(0.0, 1000.0, 0.5) var rocket_damage := 12.0
## Splash around each rocket's explosion (others than the one it hit).
@export_range(0.0, 500.0, 1.0, "suffix:px") var rocket_blast_radius := 30.0
@export_range(0.0, 1000.0, 0.5) var rocket_blast_damage := 4.0
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var rocket_speed := 420.0
## Rockets fly a little past the target before giving up (and scatter around it).
@export_range(0.0, 500.0, 1.0, "suffix:px") var rocket_range_margin := 40.0
@export var rocket_scene: PackedScene = DEFAULT_ROCKET
@export var rocket_texture: Texture2D = preload("res://assets/Enemy/RocketLaunchTruck/TruckRocket.png")
## Size of a flying rocket relative to its texture.
@export var rocket_sprite_scale := Vector2(0.12, 0.12)

@export_category("Health")
@export_range(1.0, 10000.0, 1.0) var max_health := 260.0
## Accept damage from sources that don't say who fired them.
@export var accept_unowned_damage := false

@export_category("Audio")
@export var fire_sound_effect: SoundEffect = preload("res://audio/effects/rpg_launch.tres")
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var fire_volume_db := -6.0
@export var rocket_explosion_sound_effect: SoundEffect = preload("res://audio/effects/rocket_explosion.tres")
@export var destroyed_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")
## Diesel engine loop, heard only while the truck actually drives (none = silent).
@export var engine_sound: AudioStream = preload("res://audio/vehicles/rocket_truck_engine_loop.wav")
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var engine_volume_db := -6.0
## Distance (world pixels) at which the engine fades out completely.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var engine_max_distance := 1400.0
@export_range(0.0, 3.0, 0.05, "suffix:s") var engine_fade_time := 0.4

@export_category("Effects")
@export var hit_flash_color := Color(1.0, 0.6, 0.5)
@export var destroyed_tint := Color(0.3, 0.27, 0.24)
@export_range(0.0, 10.0, 0.1, "suffix:s") var explosion_duration := 1.6
@export_range(0.0, 3.0, 0.05, "suffix:s") var wreck_fade_time := 0.5

var combat_state := CombatState.READY
var life_state := LifeState.ALIVE
var current_health := 0.0
var target: Node2D

var sprite: Sprite2D
var health_bar: ProgressBar
var animation_player: AnimationPlayer
var collision_shape: CollisionShape2D
## Read by soldiers (they step out of a vehicle's path); the truck itself never stops.
var obstacle_cast: ShapeCast2D

var _rockets_fired := 0
var _salvo_time := 0.0
var _aim_direction := Vector2.UP
var _scan_left := 0.0
var _speed_modifiers := {}
var _bounds := Rect2()
## Changing rows: the across-track coordinate being steered to (NAN = none).
var _lane_target := NAN
var _lane_check := 0.0
var _hit_tween: Tween
var _destroy_tween: Tween
var _engine_player: AudioStreamPlayer2D
var _engine_tween: Tween
var _engine_running := false

const SILENT_DB := -60.0
## Tube positions (in Sprite2D's space), in firing order.
var _tubes: Array[Vector2] = []
var death_processed := false


func _ready() -> void:
	add_to_group(ENEMY_GROUP)
	add_to_group(VEHICLE_GROUP)
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_mask = 0
	sprite = get_node_or_null("Sprite2D") as Sprite2D
	health_bar = find_child("ProgressBar", false, false) as ProgressBar
	animation_player = find_child("AnimationPlayer", false, false) as AnimationPlayer
	collision_shape = find_child("CollisionShape2D", false, false) as CollisionShape2D
	# The rocket picture placed on the truck in the scene only supplies the rocket's
	# look; the flying rockets are separate nodes.
	for child in sprite.get_children():
		if child is Sprite2D:
			if rocket_texture == null:
				rocket_texture = child.texture
			child.visible = false
	for anim in [idle_animation, movement_animation]:
		if animation_player.has_animation(anim):
			animation_player.get_animation(anim).loop_mode = Animation.LOOP_LINEAR
	animation_player.animation_finished.connect(_on_animation_finished)
	_build_tubes()
	if health_bar and health_bar.size.y > health_bar.size.x:
		health_bar.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP  # vertical on the truck = left-to-right on screen
	current_health = max_health
	_update_health_bar()
	_create_obstacle_cast()
	_create_engine_player()
	_update_animation()
	await get_tree().process_frame
	if is_instance_valid(self) and life_state == LifeState.ALIVE:
		_bounds = _compute_battlefield_bounds()


func _physics_process(delta: float) -> void:
	if life_state != LifeState.ALIVE:
		return
	_update_movement()
	match combat_state:
		CombatState.READY:
			_scan_left -= delta
			if _scan_left <= 0.0:
				_scan_left = 0.15
				var found := _find_target()
				if found:
					_start_salvo(found)
		CombatState.FIRING:
			_update_salvo(delta)
	_update_animation()
	_update_engine_sound()


# --- Movement (never stops) --------------------------------------------------------

func _forward() -> Vector2:
	return -global_transform.y.normalized()


## Actually moving (held by a tank trap, or behind a stopped vehicle with no free row: not).
func is_moving() -> bool:
	return velocity.length() > 0.5


## Set by UnstickMover while it eases this truck into a free row: driving pauses.
var unsticking := false


## For UnstickMover: standing behind another vehicle (no wall ahead, no lane change
## running), so not moving means it is held up.
func wants_to_advance() -> bool:
	return life_state == LifeState.ALIVE and velocity.length() < 0.5 and is_nan(_lane_target) \
		and _vehicle_ahead() != null and not _ground_obstacle_ahead()


func _update_movement() -> void:
	if unsticking:
		velocity = Vector2.ZERO
		return
	var delta := get_physics_process_delta_time()
	var forward := _forward()
	var across := forward.orthogonal()
	var speed := movement_speed * get_speed_multiplier()
	obstacle_cast.force_shapecast_update()
	if _ground_obstacle_ahead():
		# A wall across the road: stand until it is gone (its salvos break it down).
		velocity = Vector2.ZERO
		_lane_target = NAN
		return
	var blocker := _vehicle_ahead()
	if is_nan(_lane_target) and blocker:
		_lane_check -= delta
		if _lane_check <= 0.0:
			_lane_check = 0.25
			_lane_target = _free_lane_across(blocker)
	if blocker:
		# A vehicle still in the path check (also while steering out from behind it):
		# never go faster than it, so the truck can't drive over it.
		var ahead_speed := maxf(blocker.get("velocity").dot(forward) if "velocity" in blocker else 0.0, 0.0)
		speed = minf(speed, ahead_speed)
	var lateral := 0.0
	if not is_nan(_lane_target):
		# Steer into the new row as part of the motion (not a jump in position).
		var offset := _lane_target - global_position.dot(across)
		if absf(offset) <= lane_change_speed * delta:
			lateral = offset / delta
			_lane_target = NAN
		else:
			lateral = signf(offset) * lane_change_speed
	velocity = forward * speed + across * lateral
	move_and_slide()
	if loop_across_battlefield and _bounds.has_area():
		_wrap_around_battlefield()


## Applies (or updates) the slow-down of one source, e.g. a TankTrap's instance id.
func set_speed_modifier(source_id: int, multiplier: float) -> void:
	_speed_modifiers[source_id] = clampf(multiplier, 0.0, 1.0)


func clear_speed_modifier(source_id: int) -> void:
	_speed_modifiers.erase(source_id)


func get_speed_multiplier() -> float:
	var multiplier := 1.0
	for value in _speed_modifiers.values():
		multiplier = minf(multiplier, value)
	return multiplier


## A live ground obstacle (group GROUND_OBSTACLE_GROUP) in the path check.
func _ground_obstacle_ahead() -> bool:
	for i in obstacle_cast.get_collision_count():
		var other := obstacle_cast.get_collider(i) as Node
		if other and other.is_in_group(GROUND_OBSTACLE_GROUP) and (not other.has_method("is_alive") or other.is_alive()):
			return true
	return false


## The nearest ground vehicle (another enemy vehicle) in the path check, or null.
func _vehicle_ahead() -> Node2D:
	for i in obstacle_cast.get_collision_count():
		var other := obstacle_cast.get_collider(i) as Node2D
		if other and other != self and other.is_in_group(VEHICLE_GROUP) \
				and (not other.has_method("is_alive") or other.is_alive()):
			return other
	return null


## The across-track coordinate of the nearest free row beside `blocker` (away from
## it first), or NAN. A row is free when it is on the battlefield and nothing stands
## where the truck would be in it, nor a little ahead of that.
func _free_lane_across(blocker: Node2D) -> float:
	var forward := _forward()
	var across := forward.orthogonal()
	var row := 64.0
	var ground := get_parent() as TileMapLayer
	if ground and ground.tile_set:
		row = ground.tile_set.tile_size.y * absf(ground.global_scale.y)
	var away := 1.0 if (global_position - blocker.global_position).dot(across) >= 0.0 else -1.0
	for rows in range(1, lane_change_max_rows + 1):
		for side in [away, -away]:
			var point: Vector2 = global_position + across * side * row * rows
			if _bounds.has_area() and not _bounds.has_point(point):
				continue
			if _is_lane_clear(point, forward):
				return point.dot(across)
	return NAN


func _is_lane_clear(point: Vector2, forward: Vector2) -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = collision_shape.shape
	query.collision_mask = 1  # ground units
	query.exclude = [get_rid()]
	for ahead in [0.0, 60.0]:
		query.transform = collision_shape.global_transform
		query.transform.origin += point - global_position + forward * ahead
		for hit in get_world_2d().direct_space_state.intersect_shape(query, 4):
			if hit.collider is Node and hit.collider.is_in_group(VEHICLE_GROUP):
				return false
	return true


func _create_obstacle_cast() -> void:
	obstacle_cast = ShapeCast2D.new()
	obstacle_cast.name = "ObstacleCast"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(obstacle_detection_width, 4.0)
	obstacle_cast.shape = shape
	obstacle_cast.position = Vector2(0.0, -hull_front_offset)
	obstacle_cast.target_position = Vector2(0.0, -obstacle_detection_distance)
	# Ground units (1) and, for walls only, the defenders' layer (2).
	obstacle_cast.collision_mask = 1 | 2
	obstacle_cast.collide_with_areas = true
	obstacle_cast.add_exception(self)
	add_child(obstacle_cast)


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


func _compute_battlefield_bounds() -> Rect2:
	if get_parent() and get_parent().has_method("get_battlefield_rect"):
		var rect: Rect2 = get_parent().get_battlefield_rect()
		if rect.has_area():
			return rect
	return Rect2()


# --- Animation ---------------------------------------------------------------------

## The animation for the current state; firing and reloading run to their end.
# --- Engine sound ------------------------------------------------------------------

func _create_engine_player() -> void:
	if engine_sound == null:
		return
	_engine_player = AudioStreamPlayer2D.new()
	_engine_player.name = "EngineSound"
	_engine_player.stream = engine_sound
	_engine_player.max_distance = engine_max_distance
	_engine_player.volume_db = SILENT_DB
	# Every truck sounds a little different and none run in step with another.
	_engine_player.pitch_scale = randf_range(0.95, 1.07)
	add_child(_engine_player)


## The engine is heard while the truck drives: fades in on moving, out when it is held
## (tank trap, stuck behind a stopped vehicle) or destroyed.
func _update_engine_sound() -> void:
	if _engine_player == null:
		return
	var running := is_moving() and life_state == LifeState.ALIVE
	if running == _engine_running:
		return
	_engine_running = running
	if running and not _engine_player.playing:
		_engine_player.play(randf() * engine_sound.get_length())
	if _engine_tween:
		_engine_tween.kill()
	_engine_tween = create_tween()
	_engine_tween.tween_property(_engine_player, "volume_db", engine_volume_db if running else SILENT_DB, maxf(engine_fade_time, 0.01))
	if not running:
		_engine_tween.tween_callback(_engine_player.stop)


func _update_animation() -> void:
	var wanted: StringName
	match combat_state:
		CombatState.FIRING:
			wanted = firing_animation
		CombatState.RELOADING:
			wanted = reloading_animation
		_:
			wanted = movement_animation if is_moving() else idle_animation
	if animation_player.current_animation != wanted and animation_player.has_animation(wanted):
		animation_player.speed_scale = reload_speed_scale if wanted == reloading_animation else 1.0
		animation_player.play(wanted)


func _on_animation_finished(anim_name: StringName) -> void:
	if life_state != LifeState.ALIVE:
		return
	if anim_name == firing_animation and combat_state == CombatState.FIRING:
		_finish_salvo()
	elif anim_name == reloading_animation and combat_state == CombatState.RELOADING:
		combat_state = CombatState.READY
		_scan_left = 0.0
		reloaded.emit()
	# Straight into the next animation (no frame without one).
	_update_animation()


# --- Targeting ---------------------------------------------------------------------

## The nearest defender in range and inside the forward cone, or null.
func _find_target() -> Node2D:
	var best: Node2D = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group(DEFENDER_GROUP):
		if not _is_valid_target(node):
			continue
		var distance := global_position.distance_to(_aim_point(node))
		if distance < best_distance:
			best_distance = distance
			best = node
	return best


## A defender (never another enemy), still alive, in range and ahead.
func _is_valid_target(node: Variant) -> bool:
	if not is_instance_valid(node) or not node is Node2D or not node.is_in_group(DEFENDER_GROUP) or node.is_in_group(ENEMY_GROUP):
		return false
	if node.has_method("is_alive") and not node.is_alive():
		return false
	var point := _aim_point(node)
	if global_position.distance_to(point) > firing_range:
		return false
	return absf(_forward().angle_to(point - global_position)) <= deg_to_rad(fire_cone_degrees) * 0.5


## Large targets (the sector) say where to aim from here; otherwise the hit box centre.
func _aim_point(node: Node2D) -> Vector2:
	if node.has_method("get_aim_point_for"):
		return node.get_aim_point_for(global_position)
	for child in node.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			return child.global_position
	return node.global_position


# --- Salvo -------------------------------------------------------------------------

func _start_salvo(found: Node2D) -> void:
	target = found
	target_acquired.emit(target)
	combat_state = CombatState.FIRING
	_rockets_fired = 0
	_salvo_time = 0.0
	_aim_direction = _forward()
	_tubes.shuffle()


## Launches the rockets due by now (evenly spread over the pod's flash frames).
func _update_salvo(delta: float) -> void:
	_salvo_time += delta
	if target != null and not _is_valid_target(target):
		target = null
		target_lost.emit()
	var count := maxi(rockets_per_salvo, 1)
	while _rockets_fired < count:
		var due := salvo_start_time + (salvo_end_time - salvo_start_time) * (float(_rockets_fired) / maxf(count - 1, 1))
		if _salvo_time < due:
			break
		_fire_rocket(_rockets_fired)
		_rockets_fired += 1


## One rocket from the next tube, toward the target within the forward cone (or along
## the last aim once the target is gone), with a little random spread.
func _fire_rocket(index: int) -> void:
	var from := sprite.to_global(_tubes[index % _tubes.size()]) if not _tubes.is_empty() else global_position
	var reach := firing_range
	if target:
		var to_target := _aim_point(target) - from
		var half_cone := deg_to_rad(fire_cone_degrees) * 0.5
		_aim_direction = _forward().rotated(clampf(_forward().angle_to(to_target), -half_cone, half_cone))
		reach = to_target.length()
	var direction := _aim_direction.rotated(deg_to_rad(randf_range(-spread_degrees, spread_degrees)))
	var rocket := rocket_scene.instantiate() as Node2D
	rocket.set("speed", rocket_speed * randf_range(0.92, 1.08))
	rocket.set("damage", rocket_damage)
	rocket.set("shooter_group", ENEMY_GROUP)
	rocket.set("target_group", DEFENDER_GROUP)
	rocket.set("blast_radius", rocket_blast_radius)
	rocket.set("blast_damage", rocket_blast_damage)
	# Every 4th rocket is heard (bang and whoosh), not 20 at once.
	rocket.set("explosion_sound_effect", rocket_explosion_sound_effect if index % 4 == 0 else null)
	if index % 4 != 0:
		rocket.set("flight_sound_effect", null)
	get_parent().add_child(rocket)
	# Each lands a little before or past the target, so the salvo scatters around it.
	var max_range := minf(reach + randf_range(-20.0, rocket_range_margin), firing_range + rocket_range_margin)
	rocket.launch_with_texture(rocket_texture, rocket_sprite_scale, from, direction, maxf(max_range, 40.0), null)
	_play_launch_flash(from, direction)
	if index % 3 == 0:
		BattleAudio.play(fire_sound_effect, self, from, fire_volume_db)
	fired.emit(from, direction)


## A small flash and puff at the tube.
func _play_launch_flash(at: Vector2, direction: Vector2) -> void:
	var puff := BallisticEffects.particles(get_parent(), {
		"amount": 8, "lifetime": 0.5, "one_shot": true, "explosiveness": 0.9,
		"direction": -direction, "spread": 50.0,
		"initial_velocity_min": 20.0, "initial_velocity_max": 60.0,
		"damping_min": 40.0, "damping_max": 80.0,
		"scale_amount_min": 0.18, "scale_amount_max": 0.32,
		"color_ramp": BallisticEffects.ramp([0.0, 0.25, 1.0], [Color(1, 0.85, 0.45, 0.95), Color(0.75, 0.72, 0.68, 0.6), Color(0.6, 0.6, 0.6, 0)]),
	})
	puff.z_index = 36
	puff.global_position = at
	puff.emitting = true
	var tween := puff.create_tween()
	tween.tween_interval(0.6)
	tween.tween_callback(puff.queue_free)


## The firing animation has ended: anything not yet launched goes now, then reload.
func _finish_salvo() -> void:
	while _rockets_fired < rockets_per_salvo:
		_fire_rocket(_rockets_fired)
		_rockets_fired += 1
	target = null
	combat_state = CombatState.RELOADING
	salvo_finished.emit()


## The 20 tubes of the pod (4 columns x 5 rows) in Sprite2D's space.
func _build_tubes() -> void:
	_tubes.clear()
	for row in TUBE_ROWS:
		for column in TUBE_COLUMNS:
			_tubes.append(Vector2(-51.0 + 34.0 * column, -71.0 + 38.0 * row))


# --- Health & damage ---------------------------------------------------------------

func is_alive() -> bool:
	return life_state == LifeState.ALIVE


func take_damage(amount: float, source: Node = null) -> void:
	if not is_alive() or amount <= 0.0 or not _is_valid_damage_source(source):
		return
	current_health = maxf(current_health - amount, 0.0)
	_update_health_bar()
	damaged.emit(amount, source)
	if current_health <= 0.0:
		_destroy_vehicle()
	else:
		_play_hit_flash()


## Only defenders may hurt the truck (as for the tanks).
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
	sprite.modulate = hit_flash_color
	_hit_tween = create_tween()
	_hit_tween.tween_property(sprite, "modulate", Color.WHITE, 0.1)


# --- Destruction -------------------------------------------------------------------

func _destroy_vehicle() -> void:
	if life_state != LifeState.ALIVE:
		return
	life_state = LifeState.DYING
	remove_from_group(ENEMY_GROUP)
	remove_from_group(VEHICLE_GROUP)
	velocity = Vector2.ZERO
	target = null
	if _hit_tween:
		_hit_tween.kill()
	_update_engine_sound()
	animation_player.pause()
	if health_bar:
		health_bar.hide()
	collision_shape.set_deferred("disabled", true)
	obstacle_cast.enabled = false
	destroyed.emit(self)
	if not death_processed:
		death_processed = true
		enemy_destroyed.emit(self)
	BattleAudio.play(destroyed_sound_effect, self, global_position)
	BallisticEffects.play_explosion(get_parent(), global_position, 70.0, 3.0)
	var wreck := create_tween()
	wreck.tween_property(sprite, "modulate", destroyed_tint, 0.3)
	_destroy_tween = create_tween()
	_destroy_tween.tween_interval(explosion_duration)
	_destroy_tween.tween_property(self, "modulate:a", 0.0, wreck_fade_time)
	_destroy_tween.tween_callback(_remove_vehicle)


func _remove_vehicle() -> void:
	life_state = LifeState.DESTROYED
	if not is_queued_for_deletion():
		queue_free()

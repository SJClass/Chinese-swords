extends CharacterBody2D
## Enemy ballistic missile vehicle (BallisticMissiles.tscn): a ground enemy in WarGround,
## spawned and counted like the other vehicles ("player" + "vehicle" groups, the same
## health bar, signals, damage rules and destruction).
##
## It drives forward (the node's local up, -Y, like the other enemies; its art faces
## right, so Sprite2D is turned -90° in the scene) and stops for anything blocking its
## path, like the tanks. It only attacks two kinds of target, at long range:
## AntiAirDefenceSystem defenders and the sector (Area2D_sector).
##
## Attack cycle (two missiles, Sprite2D_missile_1 and _2, each launched once a cycle):
##   MOVING      "movement_forward" plays while it drives; a valid target in
##               firing_range locks it, stops the vehicle and the animation
##   DEPLOYING   "Movement_deploy" raises the launcher
##   LAUNCHING   the next missile shows on the rail, ignites (launch blast), and lifts
##               off as an independent flight (ballistic_missile_flight.gd) toward the
##               locked target; at lift-off the launcher starts to retract
##   RETRACTING  "movement_retract"; then, with a missile left and a valid target (the
##               same one while it lasts), it deploys again for the second missile
##   then MOVING again: spent missiles reload after reload_time while it drives on.
## A target lost during the cycle is replaced by another valid one in range, or the
## launcher retracts and the vehicle drives on keeping its unfired missile.
## Every missile in the air flies, trails and explodes on its own (big blast with
## distance-scaled area damage: see ballistic_missile_flight.gd), whatever happens to
## the vehicle afterwards.

enum MoveState { MOVING, STOPPED }
enum AttackState { MOVING, DEPLOYING, LAUNCHING, RETRACTING }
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
## A missile left the launcher toward `target`.
signal missile_launched(missile: Node2D, target: Node2D)

const ENEMY_GROUP := &"player"
const VEHICLE_GROUP := &"vehicle"
const DEFENDER_GROUP := &"defender"
const FLIGHT_SCRIPT := preload("res://Scripts/Enemy/BallisticMissile/ballistic_missile_flight.gd")
## What it may attack: these scripts' nodes only (the anti-air defence system and
## the sector), so it ignores every other defender.
const TARGET_SCRIPTS: Array[String] = [
	"res://Scripts/Defenders/Tower/AntiAirDefenceSystem/anti_air_defence_system.gd",
	"res://Scripts/War/sector.gd",
]

@export_category("Movement")
@export_range(0.0, 400.0, 1.0, "suffix:px/s") var movement_speed := 26.0
## Path check in front of the hull, in the vehicle's own (unscaled) units like the
## tanks' (soldiers read obstacle_detection_width to step out of its way).
@export_range(1.0, 600.0, 1.0, "suffix:px") var obstacle_detection_distance := 70.0
@export_range(4.0, 600.0, 1.0, "suffix:px") var obstacle_detection_width := 110.0
@export_range(0.0, 600.0, 1.0, "suffix:px") var hull_front_offset := 185.0
## Physics layers that block the vehicle (1 = soldiers/vehicles, 2 = defenders).
@export_flags_2d_physics var obstacle_mask := 3
@export var loop_across_battlefield := true

@export_category("Animations")
@export var forward_animation: StringName = &"Movement_forward"
@export var deploy_animation: StringName = &"Movement_deploy"
@export var retract_animation: StringName = &"Movement_retract"

@export_category("Attack")
## Targets this close (to their nearest point) are detected, aimed at and fired on.
@export_range(100.0, 4000.0, 10.0, "suffix:px") var firing_range := 950.0
## Damage at the centre of each blast (scaled down with distance), to defenders and to
## the HQ alike (GameLevels.json "Damage"). A hit bigger than what the HQ has left
## destroys it (defeat).
@export_range(0.0, 5000.0, 1.0) var missile_damage := 260.0
@export_range(20.0, 800.0, 1.0, "suffix:px") var blast_radius := 200.0
## Share of the damage dealt at the very edge of the blast.
@export_range(0.0, 1.0, 0.01) var min_blast_damage_ratio := 0.25
@export_range(50.0, 2000.0, 10.0, "suffix:px/s") var missile_speed := 340.0
@export_range(20.0, 1000.0, 5.0, "suffix:px") var missile_apex_height := 260.0
## Time the missile burns on the rail before it lifts off.
@export_range(0.0, 2.0, 0.05, "suffix:s") var ignition_time := 0.3
## Time to reload both missiles after the second one has left.
@export_range(0.0, 120.0, 0.5, "suffix:s") var reload_time := 9.0
@export_range(0.0, 40.0, 0.5, "suffix:px") var impact_screen_shake := 12.0

@export_category("Health")
@export_range(1.0, 10000.0, 1.0) var max_health := 650.0
## Accept damage from sources that don't say who fired them.
@export var accept_unowned_damage := false

@export_category("Audio")
@export var launch_sound_effect: SoundEffect = preload("res://audio/effects/launcher_launch.tres")
@export var explosion_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")
@export var destroyed_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")
## Engine loop heard while the launcher drives (none = silent).
@export var engine_sound: AudioStream = preload("res://audio/vehicles/ballistic_launcher_engine_loop.wav")
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var engine_volume_db := -6.0
## Distance (world pixels) at which the engine can no longer be heard.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var engine_max_distance := 1400.0
@export_range(0.0, 3.0, 0.05, "suffix:s") var engine_fade_time := 0.4

@export_category("Effects")
@export var hit_flash_color := Color(1.0, 0.6, 0.5)
@export var destroyed_tint := Color(0.3, 0.27, 0.24)
@export_range(0.0, 10.0, 0.1, "suffix:s") var explosion_duration := 1.8
@export_range(0.0, 3.0, 0.05, "suffix:s") var wreck_fade_time := 0.5
## The rocket launch blast at the launcher (flash, burst of fire, exhaust cloud, small
## screen shake). Off for the trebuchet: nothing burns on the wagon when it throws.
@export var launch_blast_enabled := false
## The rocket's jet flame and thick exhaust behind the shot in flight. Off: the fire
## ball keeps its own painted flames and trails only a thin dark smoke.
@export var rocket_trail_enabled := false

var move_state := MoveState.MOVING
var attack_state := AttackState.MOVING
var life_state := LifeState.ALIVE
var current_health := 0.0
## The target of the current attack cycle (both missiles go to it while it lasts).
var target: Node2D

var sprite: Sprite2D
var health_bar: ProgressBar
var animation_player: AnimationPlayer
var collision_shape: CollisionShape2D
## Read by soldiers (they step out of a vehicle's path) and checked like the tanks'.
var obstacle_cast: ShapeCast2D

## The two missiles on the launcher, in launch order.
var _missiles: Array[Sprite2D] = []
## Missiles not fired yet in this cycle (reloaded together).
var _missiles_ready: Array[Sprite2D] = []
var _reload_left := 0.0
var _scan_left := 0.0
var _speed_modifiers := {}
var _bounds := Rect2()
var _hit_tween: Tween
var _destroy_tween: Tween
var _ignition_tween: Tween
## Animation names resolved against the AnimationPlayer (case-insensitively).
var _anims := {}
var death_processed := false
var _engine_player: AudioStreamPlayer2D
var _engine_tween: Tween
var _engine_running := false

const SILENT_DB := -60.0


func _ready() -> void:
	add_to_group(ENEMY_GROUP)
	add_to_group(VEHICLE_GROUP)
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	collision_mask = 0
	sprite = get_node_or_null("Sprite2D") as Sprite2D
	health_bar = find_child("ProgressBar", false, false) as ProgressBar
	animation_player = find_child("AnimationPlayer", false, false) as AnimationPlayer
	collision_shape = find_child("CollisionShape2D", false, false) as CollisionShape2D
	for node in sprite.find_children("Sprite2D_missile_*", "Sprite2D", false, false):
		_missiles.append(node)
	_missiles.sort_custom(func(a: Node, b: Node): return a.name.naturalnocasecmp_to(b.name) < 0)
	_reset_missiles()
	_resolve_animations()
	animation_player.animation_finished.connect(_on_animation_finished)
	_keep_health_bar_over_art()
	current_health = max_health
	_update_health_bar()
	_create_obstacle_cast()
	_create_engine_player()
	_start_moving()
	# Tile layers must be ready before the battlefield bounds can be measured.
	await get_tree().process_frame
	if is_instance_valid(self) and life_state == LifeState.ALIVE:
		_bounds = _compute_battlefield_bounds()


func _physics_process(delta: float) -> void:
	if life_state != LifeState.ALIVE:
		return
	_update_engine_sound()
	if _missiles_ready.is_empty():
		_reload_left -= delta
		if _reload_left <= 0.0:
			_reset_missiles()
	match attack_state:
		AttackState.MOVING:
			_scan_left -= delta
			if _scan_left <= 0.0:
				_scan_left = 0.2
				if not _missiles_ready.is_empty():
					var found := _find_target()
					if found:
						_begin_attack(found)
						return
			_update_movement()
		AttackState.DEPLOYING, AttackState.LAUNCHING, AttackState.RETRACTING:
			velocity = Vector2.ZERO


# --- Movement ----------------------------------------------------------------------

func _forward() -> Vector2:
	return -global_transform.y.normalized()


## Set by UnstickMover while it eases this launcher into a free row: driving pauses.
var unsticking := false


## For UnstickMover: driving (not deploying or launching) but stopped by another enemy
## unit only.
func wants_to_advance() -> bool:
	return life_state == LifeState.ALIVE and attack_state == AttackState.MOVING \
		and move_state == MoveState.STOPPED and _held_by_unit()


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


func _update_movement() -> void:
	if unsticking:
		velocity = Vector2.ZERO
		return
	var blocked := _is_path_blocked()
	if blocked and move_state == MoveState.MOVING:
		_stop_moving()
	elif not blocked and move_state == MoveState.STOPPED:
		_start_moving()
	if move_state == MoveState.MOVING:
		velocity = _forward() * movement_speed * get_speed_multiplier()
		move_and_slide()
		if loop_across_battlefield and _bounds.has_area():
			_wrap_around_battlefield()


func _start_moving() -> void:
	move_state = MoveState.MOVING
	var anim: StringName = _anims.get(&"forward", &"")
	if anim != &"" and life_state == LifeState.ALIVE:
		if animation_player.current_animation == anim:
			animation_player.play()
		else:
			animation_player.play(anim)


func _stop_moving() -> void:
	move_state = MoveState.STOPPED
	velocity = Vector2.ZERO
	if animation_player.current_animation == _anims.get(&"forward", &""):
		animation_player.pause()


# --- Engine sound ------------------------------------------------------------------

func _create_engine_player() -> void:
	if engine_sound == null:
		return
	_engine_player = AudioStreamPlayer2D.new()
	_engine_player.name = "EngineSound"
	_engine_player.stream = engine_sound
	_engine_player.max_distance = engine_max_distance
	_engine_player.volume_db = SILENT_DB
	# Every launcher sounds a little different and none run in step with another.
	_engine_player.pitch_scale = randf_range(0.95, 1.07)
	add_child(_engine_player)


## The engine is heard while the launcher drives: fades in on moving, out when it
## stops for an attack (deploy, launch, retract), is held (blocked path, tank trap)
## or is destroyed.
func _update_engine_sound() -> void:
	if _engine_player == null:
		return
	var running := life_state == LifeState.ALIVE and attack_state == AttackState.MOVING \
		and move_state == MoveState.MOVING and get_speed_multiplier() > 0.0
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


func _create_obstacle_cast() -> void:
	obstacle_cast = ShapeCast2D.new()
	obstacle_cast.name = "ObstacleCast"
	var shape := RectangleShape2D.new()
	shape.size = Vector2(obstacle_detection_width, 4.0)
	obstacle_cast.shape = shape
	obstacle_cast.position = Vector2(0.0, -hull_front_offset)
	obstacle_cast.target_position = Vector2(0.0, -obstacle_detection_distance)
	obstacle_cast.collision_mask = obstacle_mask
	obstacle_cast.collide_with_areas = true
	obstacle_cast.collide_with_bodies = true
	obstacle_cast.add_exception(self)
	add_child(obstacle_cast)


func _is_path_blocked() -> bool:
	obstacle_cast.force_shapecast_update()
	return obstacle_cast.is_colliding()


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
	return get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()


# --- Targeting ---------------------------------------------------------------------

## The nearest valid target in range (by its nearest point), or null.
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


## An anti-air defence system or the sector: alive and within firing_range.
func is_valid_target(node: Variant) -> bool:
	return _is_valid_target(node)


func _is_valid_target(node: Variant) -> bool:
	if not is_instance_valid(node) or not node is Node2D or node.is_in_group(ENEMY_GROUP):
		return false
	var script: Script = node.get_script()
	if script == null or script.resource_path not in TARGET_SCRIPTS:
		return false
	if node.has_method("is_alive") and not node.is_alive():
		return false
	return global_position.distance_to(_aim_point(node)) <= firing_range


## Where to aim on `node`: its nearest point for a large target (the sector),
## otherwise its hit box centre.
func _aim_point(node: Node2D) -> Vector2:
	var from := _launch_point()
	if node.has_method("get_aim_point_for"):
		return node.get_aim_point_for(from)
	for child in node.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			return child.global_position
	return node.global_position


func _launch_point() -> Vector2:
	return _missiles_ready[0].global_position if not _missiles_ready.is_empty() else global_position


# --- Attack cycle ------------------------------------------------------------------

func _begin_attack(found: Node2D) -> void:
	target = found
	target_acquired.emit(target)
	_stop_moving()
	_deploy()


func _deploy() -> void:
	attack_state = AttackState.DEPLOYING
	if not _play(&"deploy"):
		_launch_next_missile()


## The target is gone: take another valid one in range if there is one.
func _keep_or_replace_target() -> bool:
	if _is_valid_target(target):
		return true
	var replacement := _find_target()
	if replacement == null:
		if target != null:
			target_lost.emit()
		target = null
		return false
	target = replacement
	target_acquired.emit(target)
	return true


## The launcher is up: the next missile shows on the rail and ignites, then lifts off.
func _launch_next_missile() -> void:
	if _missiles_ready.is_empty() or not _keep_or_replace_target():
		_retract()
		return
	attack_state = AttackState.LAUNCHING
	var missile := _missiles_ready[0]
	missile.visible = true
	BattleAudio.play(launch_sound_effect, self, missile.global_position, 3.0)
	if launch_blast_enabled:
		BallisticEffects.play_launch(get_parent(), missile.global_position, 1.2)
	_ignition_tween = create_tween()
	_ignition_tween.tween_interval(ignition_time)
	_ignition_tween.tween_callback(_lift_off.bind(missile))


## Turns the flight's rocket trail ([smoke, jet flame], made by the shared flight script)
## into a fire ball's: no jet flame, and a thin dark smoke instead of the exhaust.
func _soften_trail(flight: Node) -> void:
	var trail: Array = flight.get("_trail")
	if trail == null or trail.size() < 2:
		return
	var smoke := trail[0] as CPUParticles2D
	var jet := trail[1] as CPUParticles2D
	if jet:
		jet.emitting = false
	if smoke:
		smoke.amount = 70
		smoke.lifetime = 1.4
		smoke.scale_amount_min *= 0.45
		smoke.scale_amount_max *= 0.45
		smoke.color_ramp = BallisticEffects.ramp([0.0, 0.15, 1.0],
			[Color(1.0, 0.6, 0.2, 0.7), Color(0.25, 0.22, 0.2, 0.45), Color(0.2, 0.2, 0.2, 0.0)])


## The missile leaves the rail as its own flight; the launcher retracts meanwhile.
func _lift_off(missile: Sprite2D) -> void:
	if life_state != LifeState.ALIVE:
		return
	if not _keep_or_replace_target():
		missile.visible = false  # nothing to fire at: it stays on the launcher
		_retract()
		return
	_missiles_ready.erase(missile)
	var flight := Node2D.new()
	flight.set_script(FLIGHT_SCRIPT)
	flight.name = "BallisticMissile"
	flight.damage = missile_damage
	flight.blast_radius = blast_radius
	flight.min_damage_ratio = min_blast_damage_ratio
	flight.flight_speed = missile_speed
	flight.apex_height = missile_apex_height
	flight.shooter_group = ENEMY_GROUP
	flight.target_group = DEFENDER_GROUP
	flight.explosion_sound_effect = explosion_sound_effect
	flight.screen_shake = impact_screen_shake
	get_parent().add_child(flight)
	flight.launch(missile, target, _aim_point(target))
	if not rocket_trail_enabled:
		_soften_trail(flight)
	missile.visible = false
	missile_launched.emit(flight, target)
	if _missiles_ready.is_empty():
		_reload_left = reload_time
	_retract()


func _retract() -> void:
	attack_state = AttackState.RETRACTING
	if not _play(&"retract"):
		_after_retract()


## Launcher down: the next missile for the same target, or back to driving.
func _after_retract() -> void:
	for missile in _missiles:
		if missile in _missiles_ready:
			missile.visible = false
	if not _missiles_ready.is_empty() and _keep_or_replace_target():
		_deploy()
		return
	target = null
	attack_state = AttackState.MOVING
	_scan_left = 0.5
	_start_moving()


func _on_animation_finished(anim_name: StringName) -> void:
	if life_state != LifeState.ALIVE:
		return
	if anim_name == _anims.get(&"deploy") and attack_state == AttackState.DEPLOYING:
		_launch_next_missile()
	elif anim_name == _anims.get(&"retract") and attack_state == AttackState.RETRACTING:
		_after_retract()


## Both missiles back on the launcher (hidden until their launch).
func _reset_missiles() -> void:
	_missiles_ready = _missiles.duplicate()
	for missile in _missiles:
		missile.visible = false
	_reload_left = 0.0


func _play(key: StringName) -> bool:
	var anim: StringName = _anims.get(key, &"")
	if anim == &"":
		return false
	animation_player.play(anim)
	return true


## The exported animation names, matched to the player's ones ignoring case (the scene
## has e.g. "movement_forward" for Movement_forward).
func _resolve_animations() -> void:
	var wanted := {&"forward": forward_animation, &"deploy": deploy_animation, &"retract": retract_animation}
	for key: StringName in wanted:
		var match_name := &""
		for anim in animation_player.get_animation_list():
			if anim == wanted[key] or String(anim).to_lower() == String(wanted[key]).to_lower():
				match_name = anim
				break
		if match_name == &"":
			push_warning("%s: no animation \"%s\"." % [name, wanted[key]])
		_anims[key] = match_name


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


## Only defenders may hurt the vehicle (as for the tanks).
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


## The bar was laid out over the art when it faced right; the art is turned with
## Sprite2D, so the bar is turned the same way to stay above it on screen.
func _keep_health_bar_over_art() -> void:
	if health_bar == null or sprite == null:
		return
	var centre := health_bar.position + health_bar.size * 0.5
	health_bar.pivot_offset = health_bar.size * 0.5
	health_bar.position = centre.rotated(sprite.rotation) - health_bar.size * 0.5
	health_bar.rotation = sprite.rotation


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
	_stop_everything()
	_update_engine_sound()
	destroyed.emit(self)
	if not death_processed:
		death_processed = true
		enemy_destroyed.emit(self)
	BattleAudio.play(destroyed_sound_effect, self, global_position)
	# A missile still on the rail goes up with the vehicle (no damage, effects only).
	BallisticEffects.play_explosion(get_parent(), global_position, 110.0, 5.0)
	var wreck := create_tween()
	wreck.tween_property(sprite, "modulate", destroyed_tint, 0.3)
	_destroy_tween = create_tween()
	_destroy_tween.tween_interval(explosion_duration)
	_destroy_tween.tween_property(self, "modulate:a", 0.0, wreck_fade_time)
	_destroy_tween.tween_callback(_remove_vehicle)


## Stops movement, the attack cycle and animations; the wreck can't be targeted, hit
## or block anything. Missiles already in the air fly on by themselves.
func _stop_everything() -> void:
	remove_from_group(ENEMY_GROUP)
	remove_from_group(VEHICLE_GROUP)
	velocity = Vector2.ZERO
	move_state = MoveState.STOPPED
	attack_state = AttackState.MOVING
	target = null
	for tween in [_hit_tween, _ignition_tween]:
		if tween:
			tween.kill()
	animation_player.pause()
	for missile in _missiles:
		missile.visible = false
	if health_bar:
		health_bar.hide()
	collision_shape.set_deferred("disabled", true)
	obstacle_cast.enabled = false


func _remove_vehicle() -> void:
	life_state = LifeState.DESTROYED
	if not is_queued_for_deletion():
		queue_free()

@tool
class_name Turret
extends Area2D
## Shared behaviour for automated defensive guns (MG, SG, ...): target bookkeeping,
## the firing loop, projectiles, muzzle effects, recoil, health and destruction.
##
## Subclasses decide how targets are detected and where the gun points by
## overriding the "Subclass hooks" below. The base sprite is never moved.
##
## Lifecycle: ACTIVE (taking damage flashes the gun) -> DESTROYED (stops everything)
## -> BLAST_EFFECT (explosion plays, gun stays visible) -> CLEANUP -> REMOVED.

enum State { ACTIVE, DESTROYED, BLAST_EFFECT, CLEANUP, REMOVED }

signal target_acquired(target: Node2D)
signal target_lost
## Emitted for every shot. Hook sounds/camera shake/etc. here.
signal fired(muzzle_position: Vector2, direction: Vector2)
signal firing_stopped
signal health_changed(current: float, maximum: float)
signal damaged(amount: float, source: Node)
## Emitted once, when health reaches zero (before the blast effect).
signal destroyed(turret: Node2D)

## Soldiers look for opponents in this group.
const DEFENDER_GROUP := &"defender"
const DEFAULT_BULLET := preload("res://scenes/Defenders/Tower/MG/mg_bullet.tscn")
const TARGET_GROUND := 1
const TARGET_AIR := 2
const AIR_ENEMY_GROUP := &"air_enemy"
const LAYER_GROUND := "Ground"
const SKY_LEVEL_PREFIX := "SkyLevel_"

## Switch the gun off (it stays targetable and can still be destroyed).
@export var enabled := true

@export_group("Targeting")
## Only bodies in this group are treated as targets. Soldiers from player.tscn join "player".
@export var target_group: StringName = &"player"
## What this weapon can engage. Current defenders are Ground only; aircraft (group
## "air_enemy", hurtbox on physics layer 3) need Air here AND layer 3 in the
## DetectionArea's mask.
@export_flags("Ground", "Air") var target_domains := TARGET_GROUND
## Which battlefield layers this weapon may attack, as LAYER_GROUND ("Ground") and the
## WarSky layer names ("SkyLevel_1".."SkyLevel_4"); an aircraft's layer is the WarSky
## child it was spawned in (WarGround's AIR_SKY_LEVELS). Empty = no layer rule.
@export var target_layers: PackedStringArray = []
## On: target_layers is also the priority order (earlier layers first, closest first
## within a layer, and a higher-priority enemy takes over). Off: closest first.
@export var prioritize_target_layers := false
## Enemy priority by scene file name ("Soldier.tscn"), highest tier first: a closer
## enemy of a lower tier never wins over one of a higher tier, and a higher-tier
## enemy takes over when it shows up. "*" in a tier = every enemy not listed in
## another tier; with no "*" tier, unlisted enemies come last. It only orders the
## targets (it never excludes one). Empty = closest first.
@export var target_priority_tiers: Array[PackedStringArray] = []
## Which way the barrel points in the gun texture: 0 = right, -90 = up.
@export_range(-180.0, 180.0, 1.0, "suffix:°") var barrel_direction_degrees := 0.0

@export_group("Firing")
## Shots per second.
@export_range(0.5, 30.0, 0.1, "suffix:shots/s") var fire_rate := 8.0
@export var bullet_scene: PackedScene = DEFAULT_BULLET
## Damage per bullet (overrides the bullet scene's own value).
@export_range(0.0, 500.0, 0.5) var bullet_damage := 10.0
## Bullet speed. 0 = keep the bullet scene's own speed.
@export_range(0.0, 3000.0, 10.0, "suffix:px/s") var projectile_speed := 0.0
## Random bullet spread either side of the barrel.
@export_range(0.0, 15.0, 0.1, "suffix:°") var spread_degrees := 2.5
## Bullets are removed once they travel farther than this. 0 = the gun's detection reach.
@export_range(0.0, 3000.0, 1.0, "suffix:px") var effective_range := 0.0
## Where bullets and muzzle effects come from. Must be a child of the gun sprite.
@export var firing_point: Marker2D
## Where bullets are added. Leave empty to use this turret's parent.
@export var projectile_container: Node
## Optional animation played on every shot.
@export var fire_animation_player: AnimationPlayer
@export var fire_animation: StringName

@export_group("Sound")
@export var enable_fire_audio := true
## Played (positionally, through BattleAudio) on every shot.
@export var fire_sound_effect: SoundEffect
## Loudness offset for this weapon's shots.
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var fire_volume_db := 0.0
## Played once when the weapon is destroyed.
@export var destroyed_sound_effect: SoundEffect
## Legacy single-stream sound (used only if no fire_sound_effect is set).
@export var fire_sound: AudioStream
@export var fire_sound_player: AudioStreamPlayer2D
@export_range(0.0, 0.5, 0.01) var fire_sound_pitch_variation := 0.08

@export_group("Recoil")
## How far the gun is pushed back along the barrel per shot, in world pixels.
@export_range(0.0, 40.0, 0.5, "suffix:px") var recoil_amount := 5.0
## Random sideways barrel kick per shot (visual only).
@export_range(0.0, 10.0, 0.1, "suffix:°") var recoil_kick_degrees := 1.5
## How quickly the gun settles back after each shot. Higher = snappier.
@export_range(1.0, 60.0, 0.5) var recoil_recovery_speed := 18.0

@export_group("Health")
@export_range(1.0, 5000.0, 1.0) var max_health := 200.0
@export var health_bar: ProgressBar
@export var hit_flash_color := Color(1.0, 0.6, 0.5)
@export_range(0.02, 0.5, 0.01, "suffix:s") var hit_flash_duration := 0.1

@export_group("Destruction")
@export var blast_particles: CPUParticles2D
@export var spark_particles: CPUParticles2D
@export var debris_particles: CPUParticles2D
@export var smoke_particles: CPUParticles2D
@export var blast_light: PointLight2D
@export_range(0.0, 8.0, 0.1) var blast_light_energy := 2.5
## Colour the wreck is tinted to.
@export var destroyed_tint := Color(0.4, 0.36, 0.32)
## Minimum time the wreck stays before fading, even if particles finish sooner.
@export_range(0.0, 10.0, 0.1, "suffix:s") var destruction_duration := 1.6
@export_range(0.0, 3.0, 0.05, "suffix:s") var wreck_fade_time := 0.4
## Also remove this gun's bullets that are still in flight when it's destroyed.
@export var remove_bullets_on_destroy := false

@export_group("Effects")
@export var muzzle_flash: Sprite2D
@export_range(0.01, 0.2, 0.005, "suffix:s") var muzzle_flash_duration := 0.05
@export var muzzle_light: PointLight2D
@export_range(0.0, 4.0, 0.05) var muzzle_light_energy := 1.2
@export var muzzle_smoke: CPUParticles2D
@export var shell_ejector: CPUParticles2D

## Assigned by the subclass in _bind_nodes().
var gun: Sprite2D
var base: Sprite2D
var detection_area: Area2D
var hurtbox_shape: CollisionShape2D

var state := State.ACTIVE
var health := 0.0
## Current target while one is detected.
var target: Node2D

var _bodies_in_range: Array[Node2D] = []
var _target_aim_node: Node2D
var _projectile_speed := 0.0
var _gun_rest_position := Vector2.ZERO
var _gun_rest_rotation := 0.0
## True once the gun's rest pose from the scene has been recorded (never in the editor).
var _rest_pose_captured := false
var _aim_rotation := 0.0
var _recoil_offset := 0.0
var _kick_rotation := 0.0
var _cooldown := 0.0
var _is_firing := false
var _flash_tween: Tween
var _hit_tween: Tween
var _destroy_tween: Tween
var _active_projectiles: Array[Node] = []


func _ready() -> void:
	_bind_nodes()
	if not Engine.is_editor_hint():
		_capture_rest_pose()
	_configure_detection()
	if Engine.is_editor_hint():
		return

	add_to_group(DEFENDER_GROUP)
	health = max_health
	_update_health_bar()
	_reset_destruction_effects()

	_projectile_speed = projectile_speed if projectile_speed > 0.0 else _read_projectile_speed()

	detection_area.body_entered.connect(_on_body_entered)
	detection_area.body_exited.connect(_on_body_exited)

	if fire_sound_player and fire_sound:
		fire_sound_player.stream = fire_sound
	if muzzle_flash:
		muzzle_flash.visible = false
	if muzzle_light:
		muzzle_light.energy = 0.0
	_set_continuous_effects(false)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or state != State.ACTIVE:
		return
	if not enabled:
		if _is_firing:
			_stop_firing()
		_recover_recoil(delta)
		return
	_update_target()
	_update_aim(delta)
	_update_firing(delta)
	_recover_recoil(delta)


## Records the gun's pose from the scene; aiming and recoil are relative to it.
func _capture_rest_pose() -> void:
	_gun_rest_position = gun.position
	_gun_rest_rotation = gun.rotation
	_aim_rotation = gun.rotation
	_rest_pose_captured = true


# --- Subclass hooks --------------------------------------------------------

## Assign gun, base, detection_area and hurtbox_shape.
func _bind_nodes() -> void:
	pass


## Size/position the detection shape. Also runs in the editor for a live preview.
func _configure_detection() -> void:
	pass


## Turn the gun toward the target (or not, for fixed guns).
func _update_aim(_delta: float) -> void:
	pass


## Whether the gun currently points at the target closely enough to shoot.
func _is_aimed() -> bool:
	return true


## World angle bullets are fired along (before spread).
func _shot_angle() -> float:
	return gun.global_rotation + deg_to_rad(barrel_direction_degrees)


## Point used to pick the closest target.
func _target_reference_point() -> Vector2:
	return global_position


## Point bullet range is measured from.
func _range_center() -> Vector2:
	return gun.global_position


## How far this gun can detect targets (used for effective_range = 0 and by soldiers
## to check they're out-ranged).
func get_detection_reach() -> float:
	return 0.0


# --- Detection -------------------------------------------------------------

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(target_group) and body not in _bodies_in_range:
		_bodies_in_range.append(body)


func _on_body_exited(body: Node2D) -> void:
	_bodies_in_range.erase(body)
	if body == target:
		_set_target(null)
		target_lost.emit()


## Keeps the current target while it's detected, valid and not outranked (see
## prioritize_target_layers); otherwise switches to the best one. A body stops being valid when it leaves [member target_group]
## (e.g. a soldier that has started dying) or is freed.
func _update_target() -> void:
	if _is_valid_target(target) and target in _bodies_in_range and not _outranked(target):
		return
	var had_target := target != null
	var new_target := _find_target()
	_set_target(new_target)
	if new_target:
		target_acquired.emit(new_target)
	elif had_target:
		target_lost.emit()


## Closest valid detected body. Drops freed entries.
func _find_target() -> Node2D:
	for i in range(_bodies_in_range.size() - 1, -1, -1):
		if not is_instance_valid(_bodies_in_range[i]):
			_bodies_in_range.remove_at(i)
	var reference := _target_reference_point()
	var best: Node2D = null
	var best_dist := INF
	var best_rank := 1 << 30
	for body in _bodies_in_range:
		if not _is_valid_target(body):
			continue
		var rank := _target_rank(body)
		var dist := reference.distance_squared_to(body.global_position)
		if rank < best_rank or (rank == best_rank and dist < best_dist):
			best_rank = rank
			best_dist = dist
			best = body
	return best


func _is_valid_target(body: Variant) -> bool:
	if not is_instance_valid(body) or not body.is_in_group(target_group):
		return false
	var domain := TARGET_AIR if body.is_in_group(AIR_ENEMY_GROUP) else TARGET_GROUND
	if not (target_domains & domain):
		return false
	if not target_layers.is_empty() and not target_layer_of(body) in target_layers:
		return false
	return not body.has_method("is_alive") or body.is_alive()


## The layer an enemy is on: "Ground", the WarSky child it flies in ("SkyLevel_2"),
## or "Sky" for an aircraft placed straight in WarSky.
static func target_layer_of(body: Node) -> String:
	if not body.is_in_group(AIR_ENEMY_GROUP):
		return LAYER_GROUND
	var node := body.get_parent()
	while node:
		if String(node.name).begins_with(SKY_LEVEL_PREFIX):
			return String(node.name)
		node = node.get_parent()
	return "Sky"


## Lower = more important: the layer rank (target_layers order, when
## prioritize_target_layers is on) first, then the target_priority_tiers rank.
## 0 for everything when neither is used.
func _target_rank(body: Node) -> int:
	return _layer_rank(body) * 100 + _tier_rank(body)


func _layer_rank(body: Node) -> int:
	if not prioritize_target_layers or target_layers.is_empty():
		return 0
	var index := target_layers.find(target_layer_of(body))
	return index if index >= 0 else target_layers.size()


func _tier_rank(body: Node) -> int:
	if target_priority_tiers.is_empty():
		return 0
	var scene := String(body.scene_file_path).get_file()
	var wildcard := -1
	for i in target_priority_tiers.size():
		var tier: PackedStringArray = target_priority_tiers[i]
		if scene in tier:
			return i
		if wildcard < 0 and "*" in tier:
			wildcard = i
	return wildcard if wildcard >= 0 else target_priority_tiers.size()


## True when a valid detected enemy of higher priority (layer or tier) than `current`
## exists.
func _outranked(current: Node) -> bool:
	var rank := _target_rank(current)
	if rank == 0:
		return false
	for body in _bodies_in_range:
		if is_instance_valid(body) and body != current and _target_rank(body) < rank and _is_valid_target(body):
			return true
	return false


func _set_target(new_target: Node2D) -> void:
	target = new_target
	_target_aim_node = _find_aim_node(new_target) if new_target else null


## Aim at an "AimPoint" child if the target has one, else its collision shape's center.
func _find_aim_node(body: Node2D) -> Node2D:
	var aim_point := body.get_node_or_null("AimPoint") as Node2D
	if aim_point:
		return aim_point
	for child in body.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			return child
	return body


# --- Firing ----------------------------------------------------------------

func _can_fire() -> bool:
	return enabled \
		and target != null \
		and bullet_scene != null \
		and firing_point != null \
		and _is_aimed()


func _update_firing(delta: float) -> void:
	if not _can_fire():
		if _is_firing:
			_stop_firing()
		_cooldown = maxf(_cooldown - delta, 0.0)
		return

	if not _is_firing:
		_start_firing()

	_cooldown -= delta
	while _cooldown <= 0.0:
		_fire()
		_cooldown += 1.0 / fire_rate


func _start_firing() -> void:
	_is_firing = true
	_set_continuous_effects(true)


func _stop_firing() -> void:
	_is_firing = false
	_set_continuous_effects(false)
	if fire_animation_player and fire_animation_player.current_animation == fire_animation:
		fire_animation_player.stop()
	firing_stopped.emit()


func _fire() -> void:
	var direction := _spawn_projectile()
	_play_fire_animation()
	_play_muzzle_flash()
	_play_fire_sound()
	_apply_recoil()
	fired.emit(_muzzle_position(), direction)


## Spawns one bullet at the firing point along _shot_angle() plus spread.
## Returns the bullet's direction.
func _spawn_projectile() -> Vector2:
	var angle := _shot_angle() + deg_to_rad(randf_range(-spread_degrees, spread_degrees))
	var bullet := bullet_scene.instantiate() as Node2D
	if "damage" in bullet:
		bullet.set("damage", bullet_damage)
	if projectile_speed > 0.0 and "speed" in bullet:
		bullet.set("speed", projectile_speed)
	if "shooter_group" in bullet:
		bullet.set("shooter_group", DEFENDER_GROUP)
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(bullet)
	_track_projectile(bullet)
	bullet.global_position = _muzzle_position()
	bullet.global_rotation = angle
	if bullet.has_method("set_range_limit"):
		bullet.set_range_limit(_range_center(), get_effective_range())
	return Vector2.from_angle(angle)


func get_effective_range() -> float:
	return effective_range if effective_range > 0.0 else get_detection_reach()


func _track_projectile(bullet: Node) -> void:
	_active_projectiles.append(bullet)
	# Bound to this turret, so the connection disappears if the turret is freed first.
	bullet.tree_exiting.connect(_forget_projectile.bind(bullet))


func _forget_projectile(bullet: Node) -> void:
	_active_projectiles.erase(bullet)


func _muzzle_position() -> Vector2:
	return firing_point.global_position if firing_point else gun.global_position


func _read_projectile_speed() -> float:
	if bullet_scene == null:
		return 0.0
	var probe := bullet_scene.instantiate()
	var speed: float = probe.get("speed") if "speed" in probe else 0.0
	probe.free()
	return speed


# --- Effects ---------------------------------------------------------------

func _play_fire_animation() -> void:
	if fire_animation_player and fire_animation_player.has_animation(fire_animation):
		fire_animation_player.stop()
		fire_animation_player.play(fire_animation)


func _play_muzzle_flash() -> void:
	if _flash_tween:
		_flash_tween.kill()
	_flash_tween = create_tween().set_parallel()

	if muzzle_flash:
		muzzle_flash.visible = true
		muzzle_flash.modulate.a = 1.0
		# Vary each flash so rapid fire doesn't look like a stamped sprite.
		muzzle_flash.flip_h = randf() < 0.5
		muzzle_flash.scale = Vector2.ONE * randf_range(0.8, 1.2)
		_flash_tween.tween_property(muzzle_flash, "modulate:a", 0.0, muzzle_flash_duration)
		_flash_tween.chain().tween_callback(muzzle_flash.hide)

	if muzzle_light:
		muzzle_light.energy = muzzle_light_energy
		_flash_tween.tween_property(muzzle_light, "energy", 0.0, muzzle_flash_duration * 1.5)


## Smoke and shell casings stream while the gun is firing and trail off afterwards.
func _set_continuous_effects(active: bool) -> void:
	if muzzle_smoke:
		muzzle_smoke.emitting = active
	if shell_ejector:
		if active:
			# One casing per shot.
			shell_ejector.amount = maxi(1, ceili(fire_rate * shell_ejector.lifetime))
		shell_ejector.emitting = active


func _play_fire_sound() -> void:
	if not enable_fire_audio:
		return
	if fire_sound_effect:
		BattleAudio.play(fire_sound_effect, self, _muzzle_position(), fire_volume_db)
		return
	if fire_sound_player == null or fire_sound_player.stream == null:
		return
	fire_sound_player.pitch_scale = 1.0 + randf_range(-fire_sound_pitch_variation, fire_sound_pitch_variation)
	fire_sound_player.play()


# --- Recoil ----------------------------------------------------------------

func _apply_recoil() -> void:
	# recoil_amount is in world pixels; the gun lives in this node's scaled space.
	_recoil_offset = recoil_amount / maxf(absf(global_scale.x), 0.001)
	_kick_rotation = deg_to_rad(randf_range(-recoil_kick_degrees, recoil_kick_degrees))


## Eases the gun back to its aim pose. Recoil only ever moves the sprite; it never
## changes where bullets go.
func _recover_recoil(delta: float) -> void:
	var t := 1.0 - exp(-recoil_recovery_speed * delta)
	_recoil_offset = lerpf(_recoil_offset, 0.0, t)
	_kick_rotation = lerpf(_kick_rotation, 0.0, t)

	gun.rotation = _aim_rotation + _kick_rotation
	var barrel_dir := Vector2.from_angle(_aim_rotation + deg_to_rad(barrel_direction_degrees))
	gun.position = _gun_rest_position - barrel_dir * _recoil_offset


# --- Health ----------------------------------------------------------------

func is_alive() -> bool:
	return state == State.ACTIVE


## Entry point for every damage source (rifle bullets, explosions, ...).
func take_damage(amount: float, source: Node = null) -> void:
	if not is_alive() or amount <= 0.0:
		return
	health = maxf(health - amount, 0.0)
	_update_health_bar()
	damaged.emit(amount, source)

	if health <= 0.0:
		_destroy()
	else:
		_play_hit_flash()


func _update_health_bar() -> void:
	health_changed.emit(health, max_health)
	if health_bar:
		health_bar.max_value = max_health
		health_bar.value = health


func _play_hit_flash() -> void:
	if _hit_tween:
		_hit_tween.kill()
	base.modulate = hit_flash_color
	gun.modulate = hit_flash_color
	_hit_tween = create_tween().set_parallel()
	_hit_tween.tween_property(base, "modulate", Color.WHITE, hit_flash_duration)
	_hit_tween.tween_property(gun, "modulate", Color.WHITE, hit_flash_duration)


# --- Destruction -----------------------------------------------------------

func _destroy() -> void:
	if state != State.ACTIVE:
		return
	state = State.DESTROYED
	_stop_all_activity()
	destroyed.emit(self)
	BattleAudio.play(destroyed_sound_effect, self, global_position)

	state = State.BLAST_EFFECT
	var effect_time := _play_destruction_effect()

	# The rest of the sequence belongs to this node's tween, so nothing runs after it's freed.
	_destroy_tween = create_tween()
	_destroy_tween.tween_interval(effect_time)
	_destroy_tween.tween_property(self, "modulate:a", 0.0, wreck_fade_time)
	_destroy_tween.tween_callback(_cleanup_and_remove)


## Stops detection, targeting, firing and effects, and makes the gun untargetable.
func _stop_all_activity() -> void:
	remove_from_group(DEFENDER_GROUP)
	if _is_firing:
		_stop_firing()
	_set_continuous_effects(false)
	for tween in [_flash_tween, _hit_tween]:
		if tween:
			tween.kill()
	if muzzle_flash:
		muzzle_flash.hide()
	if muzzle_light:
		muzzle_light.energy = 0.0
	if fire_sound_player:
		fire_sound_player.stop()

	_set_target(null)
	_bodies_in_range.clear()
	if detection_area.body_entered.is_connected(_on_body_entered):
		detection_area.body_entered.disconnect(_on_body_entered)
		detection_area.body_exited.disconnect(_on_body_exited)

	# Deferred: damage usually arrives from a physics callback.
	detection_area.set_deferred("monitoring", false)
	set_deferred("monitorable", false)
	hurtbox_shape.set_deferred("disabled", true)
	for shape in detection_area.get_children():
		if shape is CollisionShape2D or shape is CollisionPolygon2D:
			shape.set_deferred("disabled", true)

	if health_bar:
		health_bar.hide()


## Explosion, sparks, debris and smoke; the gun is charred and knocked askew.
## Returns how long the effect needs before the wreck can fade.
func _play_destruction_effect() -> float:
	var duration := destruction_duration
	for particles: CPUParticles2D in [blast_particles, spark_particles, debris_particles, smoke_particles]:
		if particles:
			particles.restart()
			duration = maxf(duration, particles.lifetime)

	var wreck := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	base.modulate = Color.WHITE
	gun.modulate = Color.WHITE
	wreck.tween_property(base, "modulate", destroyed_tint, 0.25)
	wreck.tween_property(gun, "modulate", destroyed_tint * Color(0.8, 0.8, 0.8), 0.25)
	wreck.tween_property(gun, "rotation", gun.rotation + deg_to_rad(randf_range(25.0, 45.0) * signf(randf() - 0.5)), 0.3)
	wreck.tween_property(gun, "position", _gun_rest_position + Vector2(randf_range(-10, 10), randf_range(4, 12)), 0.3)

	if blast_light:
		blast_light.energy = blast_light_energy
		wreck.tween_property(blast_light, "energy", 0.0, 0.5)
	return duration


func _reset_destruction_effects() -> void:
	for particles: CPUParticles2D in [blast_particles, spark_particles, debris_particles, smoke_particles]:
		if particles:
			particles.emitting = false
	if blast_light:
		blast_light.energy = 0.0


func _cleanup_and_remove() -> void:
	if state == State.CLEANUP or state == State.REMOVED:
		return
	state = State.CLEANUP
	set_physics_process(false)
	for tween in [_flash_tween, _hit_tween]:
		if tween:
			tween.kill()
	_reset_destruction_effects()
	_set_continuous_effects(false)
	_set_target(null)
	_bodies_in_range.clear()

	for bullet in _active_projectiles:
		if remove_bullets_on_destroy and is_instance_valid(bullet):
			bullet.queue_free()
	_active_projectiles.clear()

	state = State.REMOVED
	queue_free()

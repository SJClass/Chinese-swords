extends Node2D
## Helicopter gunship: an AIR enemy. It lives in WarScene's WarSky (above WarGround),
## keeps flying across the battlefield at all times and attacks ground defenders
## (defender group, including the sector) ahead of it with its three guns.
##
## Enemy conventions it shares with the ground enemies: the enemy group "player",
## take_damage(amount, source) with defender-only damage, enemy_destroyed once on
## death (WarScene's counters and the wave system listen to it), is_alive().
##
## Air vs ground: its hurtbox is on physics layer 3 (AIR_LAYER) and it joins the
## "air_enemy" group. Every current defender only looks at layer 1 (ground enemy
## bodies), so none of them can see, target or hit it. A future air-defence weapon
## sets its detection mask to include layer 3 (and turret target_domains to Air).
##
## States (attacking never stops the flight, it only slows it down):
##   FLYING     no target                       flying_speed
##   AIMING     forward target detected         attack_flying_speed, guns turn to it
##   ATTACKING  target inside firing_range      attack_flying_speed, guns fire in turn
##   DESTROYED  health 0: everything stops, explosion, removed
## A target that dies, becomes invalid, leaves firing_range (or falls behind the gun
## arc because the helicopter flew past it) is dropped; the gunship speeds back up
## and looks for the next target ahead.

signal health_changed(current: float, maximum: float)
signal damaged(amount: float, source: Node)
signal enemy_destroyed(enemy: Node2D)
signal target_acquired(target: Node2D)
signal target_lost
signal fired(muzzle_position: Vector2, direction: Vector2)

enum State { FLYING, AIMING, ATTACKING, DESTROYED }

const ENEMY_GROUP := &"player"
const AIR_GROUP := &"air_enemy"
const DEFENDER_GROUP := &"defender"
## Physics layer 3: aircraft hurtboxes. No current defender's mask includes it.
const AIR_LAYER := 1 << 2
const DEFENDER_LAYER := 1 << 1
const DEFAULT_PROJECTILE := preload("res://scenes/Enemy/Soldier/rifle_bullet.tscn")
const FLY_ANIMATION := &"Flying"

## Read by WarGround when a wave spawns it: aircraft are placed in WarSky.
var is_air_unit := true

@export_category("Movement")
## Normal cruising speed.
@export_range(0.0, 600.0, 1.0, "suffix:px/s") var flying_speed := 110.0
## Speed while a target is being aimed at / attacked (never zero: it keeps flying).
@export_range(1.0, 600.0, 1.0, "suffix:px/s") var attack_flying_speed := 35.0
## How quickly the speed changes between the two.
@export_range(1.0, 1000.0, 1.0, "suffix:px/s²") var speed_change_rate := 80.0
## How fast the helicopter can change its heading.
@export_range(1.0, 360.0, 1.0, "suffix:°/s") var turn_speed := 35.0
## Gentle weaving left and right of its course while cruising.
@export_range(0.0, 45.0, 0.5, "suffix:°") var weave_degrees := 10.0
@export_range(0.5, 30.0, 0.1, "suffix:s") var weave_period := 7.0
## How far it may steer off its course towards a target.
@export_range(0.0, 60.0, 0.5, "suffix:°") var max_heading_deviation := 20.0
## Visual lean into turns.
@export_range(0.0, 30.0, 0.5, "suffix:°") var bank_degrees := 8.0
## Hovering bob of the airframe.
@export_range(0.0, 12.0, 0.1, "suffix:px") var hover_bob_pixels := 2.5
## After crossing the far edge it comes back in on the other side (like soldiers).
@export var loop_across_screen := true

@export_category("Targeting")
## Radius of the DetectionArea (targets are noticed from this far away).
@export_range(32.0, 2000.0, 1.0, "suffix:px") var detection_range := 420.0:
	set(value):
		detection_range = value
		_apply_detection_range()
## The guns only fire at targets this close (smaller than detection_range).
@export_range(16.0, 2000.0, 1.0, "suffix:px") var firing_range := 300.0
## Half-angle of the forward cone in which new targets are picked.
@export_range(5.0, 90.0, 1.0, "suffix:°") var forward_detection_angle := 40.0
## How fast the guns turn towards the target.
@export_range(1.0, 1080.0, 1.0, "suffix:°/s") var aiming_speed := 90.0
## How far each gun can turn from straight ahead (also how long a passed target is kept).
@export_range(5.0, 90.0, 1.0, "suffix:°") var gun_traverse_degrees := 55.0
## A gun only fires when it points within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var max_aim_error_degrees := 8.0

@export_category("Combat")
## Time between two shots; the guns take turns (Gun 1 -> Gun 2 -> Gun 3 -> ...).
@export_range(0.03, 2.0, 0.01, "suffix:s") var fire_interval := 0.15
@export var projectile_scene: PackedScene = DEFAULT_PROJECTILE
@export_range(0.0, 200.0, 0.5) var bullet_damage := 4.0
@export_range(50.0, 3000.0, 10.0, "suffix:px/s") var projectile_speed := 750.0
@export_range(0.0, 15.0, 0.1, "suffix:°") var spread_degrees := 3.0
## How far back a gun kicks per shot (visual only).
@export_range(0.0, 20.0, 0.5, "suffix:px") var gun_recoil := 4.0
@export_range(0.01, 0.2, 0.005, "suffix:s") var muzzle_flash_duration := 0.05
@export var fire_sound_effect: SoundEffect = preload("res://audio/effects/mg_fire.tres")
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var fire_volume_db := -6.0

@export_category("Health")
@export_range(1.0, 10000.0, 1.0) var max_health := 300.0
@export var health_bar: ProgressBar
@export var hit_flash_color := Color(1.0, 0.55, 0.45)
@export var death_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")
## How long the crash/explosion plays before the wreck is removed.
@export_range(0.2, 5.0, 0.1, "suffix:s") var death_duration := 1.4

@export_category("Rotor Sound")
## Rotor sound heard the whole time the aircraft flies (none = silent). Set in the
## HelicopterGunship scene; aircraft built on this script have their own flight sound.
@export var rotor_sound: AudioStream
@export_range(-40.0, 12.0, 0.5, "suffix:dB") var rotor_volume_db := -8.0
## Distance (world pixels) at which the rotor can no longer be heard.
@export_range(100.0, 10000.0, 10.0, "suffix:px") var rotor_sound_max_distance := 1800.0

const _ROTOR_SILENT_DB := -60.0

var state := State.FLYING
var health := 0.0
var target: Node2D
## Heading of travel (world angle; 0 = right).
var heading := 0.0
var speed := 0.0
## Current movement (px/s); weapons use it to aim ahead of the aircraft.
var velocity := Vector2.ZERO
var death_processed := false

@onready var sprite: Sprite2D = _find_body_sprite()
@onready var shadow: Sprite2D = get_node_or_null("Sprite2D_Shadow")
## Aircraft whose player has another name set it before super._ready().
@onready var animation_player: AnimationPlayer = get_node_or_null("AnimationPlayer") as AnimationPlayer
@onready var detection_area: Area2D = $DetectionArea
@onready var hurtbox: Area2D = $Hurtbox
@onready var explosion: Node2D = get_node_or_null("Explosion")

var guns: Array[Sprite2D] = []
var _gun_flashes: Array[Sprite2D] = []
var _gun_rest: Array[Vector2] = []
var _gun_recoil: Array[float] = []
var _flash_tweens: Array = [null, null, null]
var _candidates: Array[Node2D] = []
## instance id -> seconds left: targets dropped after flying past them.
var _ignored := {}
var _course := 0.0
var _time := 0.0
var _fire_timer := 0.0
var _next_gun := 0
var _shadow_offset := Vector2.ZERO
var _sprite_rest := Vector2.ZERO
## How far beyond the screen edge the airframe goes before wrapping (its visual reach).
var _offscreen_margin := 0.0
var _was_in_firing_range := false
var _hit_tween: Tween
var _rotor_player: AudioStreamPlayer2D
var _rotor_tween: Tween


func _ready() -> void:
	add_to_group(ENEMY_GROUP)
	add_to_group(AIR_GROUP)
	health = max_health
	_update_health_bar()
	_find_guns()
	# The scene's rotation is the direction of travel (the airframe's nose is up, -Y).
	_course = rotation - PI * 0.5
	heading = _course
	speed = flying_speed
	_time = randf() * weave_period
	_sprite_rest = sprite.position
	_offscreen_margin = _visual_reach()
	if shadow:
		_shadow_offset = shadow.position
	_setup_areas()
	if explosion:
		explosion.hide()
	if animation_player.has_animation(FLY_ANIMATION):
		animation_player.play(FLY_ANIMATION)
	_start_rotor_sound()


## The airframe sprite (rotor sheet); aircraft with another node name override it.
func _find_body_sprite() -> Sprite2D:
	return get_node_or_null("Sprite2D") as Sprite2D


func _find_guns() -> void:
	for gun_name in ["Sprite2D_Gun_1", "Sprite2D_Gun_2", "Sprite2D_Gun_3"]:
		var gun := find_child(gun_name, true, false) as Sprite2D
		if gun == null and gun_name == "Sprite2D_Gun_3":
			gun = find_child("Sprite2D2_Gun_3", true, false) as Sprite2D
		if gun == null:
			push_warning("%s: gun point %s is missing." % [name, gun_name])
			continue
		guns.append(gun)
		_gun_rest.append(gun.position)
		_gun_recoil.append(0.0)
		var flash := gun.get_node_or_null("MuzzleFlash") as Sprite2D
		if flash:
			flash.hide()
		_gun_flashes.append(flash)


func _setup_areas() -> void:
	# Detects defender areas (layer 2) only; nothing detects it through this area.
	detection_area.collision_layer = 0
	detection_area.collision_mask = DEFENDER_LAYER
	detection_area.monitorable = false
	detection_area.area_entered.connect(_on_area_entered)
	detection_area.area_exited.connect(_on_area_exited)
	_apply_detection_range()
	# Hurtbox on the air layer: hittable only by weapons that look at layer 3.
	hurtbox.collision_layer = AIR_LAYER
	hurtbox.collision_mask = 0
	hurtbox.monitoring = false


func _apply_detection_range() -> void:
	var shape_node := get_node_or_null("DetectionArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	circle.radius = detection_range / maxf(absf(scale.x), 0.001)


func _physics_process(delta: float) -> void:
	if state == State.DESTROYED:
		return
	_time += delta
	_tick_ignored(delta)
	_update_target()
	_update_state()
	_update_flight(delta)
	_update_guns(delta)
	_update_firing(delta)


# --- Flight ----------------------------------------------------------------------

func _update_flight(delta: float) -> void:
	var desired := _course + deg_to_rad(weave_degrees) * sin(_time * TAU / weave_period)
	var focus: Variant = _flight_focus()
	if focus != null:
		var toward := ((focus as Vector2) - global_position).angle()
		var off_course := clampf(angle_difference(_course, toward), -deg_to_rad(max_heading_deviation), deg_to_rad(max_heading_deviation))
		desired = _course + off_course
	desired += _stay_inside_bounds()
	var previous := heading
	heading = rotate_toward(heading, desired, deg_to_rad(_turn_rate()) * delta)
	var target_speed := flying_speed if state == State.FLYING else attack_flying_speed
	speed = move_toward(speed, target_speed, speed_change_rate * delta)
	velocity = Vector2.from_angle(heading) * speed
	global_position += velocity * delta
	rotation = heading + PI * 0.5
	_animate_airframe(angle_difference(previous, heading) / maxf(delta, 0.0001))
	if loop_across_screen:
		_wrap_around()


## Point the flight leans towards (within max_heading_deviation), or null: the
## current target. Other aircraft built on this script override it.
func _flight_focus() -> Variant:
	return _aim_point(target) if is_instance_valid(target) else null


## Heading change rate (°/s).
func _turn_rate() -> float:
	return turn_speed


## Steers back when close to the top or bottom of the battlefield.
func _stay_inside_bounds() -> float:
	var rect := _sky_rect()
	var margin := 96.0
	var push := 0.0
	if global_position.y < rect.position.y + margin:
		push = 1.0
	elif global_position.y > rect.end.y - margin:
		push = -1.0
	# +y is down; turning towards +y from a rightward course is a positive angle.
	var side := signf(cos(_course)) if absf(cos(_course)) > 0.1 else 1.0
	return push * side * deg_to_rad(max_heading_deviation)


## Farthest visible pixel of the airframe from its origin, in any direction.
func _visual_reach() -> float:
	var bounds := WeaponVisuals.get_visual_bounds(self, true)
	if not bounds.has_area():
		return 0.0
	return maxf(maxf(absf(bounds.position.x), absf(bounds.end.x)), maxf(absf(bounds.position.y), absf(bounds.end.y)))


## Leaving one edge, it comes back in at the opposite one, from fully off-screen.
func _wrap_around() -> void:
	var rect := _sky_rect().grow(maxf(64.0, _offscreen_margin + 16.0))
	var forward := Vector2.from_angle(_course)
	var pos := global_position
	if forward.x > 0.1 and pos.x > rect.end.x:
		pos.x = rect.position.x
	elif forward.x < -0.1 and pos.x < rect.position.x:
		pos.x = rect.end.x
	if forward.y > 0.1 and pos.y > rect.end.y:
		pos.y = rect.position.y
	elif forward.y < -0.1 and pos.y < rect.position.y:
		pos.y = rect.end.y
	if pos != global_position:
		global_position = pos
		_drop_target()


## The visible battlefield (what the camera shows), in world coordinates.
func _sky_rect() -> Rect2:
	return get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()


## Hover bob, lean into turns, and a shadow that stays below-right of the airframe.
func _animate_airframe(turn_rate: float) -> void:
	var lean := clampf(turn_rate / deg_to_rad(maxf(turn_speed, 1.0)), -1.0, 1.0) * deg_to_rad(bank_degrees)
	sprite.rotation = lerp_angle(sprite.rotation, lean, 0.1)
	sprite.position = _sprite_rest + Vector2(0.0, sin(_time * 2.6) * hover_bob_pixels)
	if shadow:
		shadow.global_position = global_position + _shadow_offset
		shadow.global_rotation = global_rotation


# --- Targeting -------------------------------------------------------------------

func _on_area_entered(area: Area2D) -> void:
	if area.is_in_group(DEFENDER_GROUP) and area not in _candidates:
		_candidates.append(area)


func _on_area_exited(area: Area2D) -> void:
	_candidates.erase(area)
	if area == target:
		_drop_target()


func _update_target() -> void:
	if is_instance_valid(target) and not _keep_target(target):
		# Flown past, out of range, or no longer valid: don't pick it straight back up.
		_ignored[target.get_instance_id()] = 2.0
		_drop_target()
	elif target != null and not is_instance_valid(target):
		_drop_target()
	if target == null:
		var found := _find_target()
		if found:
			target = found
			_was_in_firing_range = false
			target_acquired.emit(target)


## Closest valid defender inside the forward cone.
func _find_target() -> Node2D:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var best: Node2D = null
	var best_dist := INF
	for candidate in _candidates:
		if not _is_valid_target(candidate) or _ignored.has(candidate.get_instance_id()):
			continue
		if _off_nose_angle(candidate) > deg_to_rad(forward_detection_angle):
			continue
		var dist := global_position.distance_squared_to(_aim_point(candidate))
		if dist < best_dist:
			best_dist = dist
			best = candidate
	return best


## The current target stays while the guns can still turn to it and, once it has
## been in firing range, while it stays there.
func _keep_target(node: Node2D) -> bool:
	if not _is_valid_target(node) or node not in _candidates:
		return false
	if _off_nose_angle(node) > deg_to_rad(gun_traverse_degrees):
		return false
	var in_range := _distance_to(node) <= firing_range
	if in_range:
		_was_in_firing_range = true
	return in_range or not _was_in_firing_range


func _is_valid_target(node: Variant) -> bool:
	if not is_instance_valid(node) or not node.is_in_group(DEFENDER_GROUP) or not node.is_inside_tree():
		return false
	return not node.has_method("is_alive") or node.is_alive()


func _drop_target() -> void:
	var had := target != null
	target = null
	_was_in_firing_range = false
	# Dropped mid-frame (e.g. on wrapping to the other edge): no longer aiming or
	# attacking, so nothing later in the frame fires at a target that is gone.
	if state == State.AIMING or state == State.ATTACKING:
		state = State.FLYING
	if had:
		target_lost.emit()


func _tick_ignored(delta: float) -> void:
	for id in _ignored.keys():
		_ignored[id] -= delta
		if _ignored[id] <= 0.0:
			_ignored.erase(id)


## Where to shoot: the nearest point of a big target (the sector strip), else its centre.
func _aim_point(node: Node2D) -> Vector2:
	if node.has_method("get_aim_point_for"):
		return node.get_aim_point_for(global_position)
	return node.global_position


func _distance_to(node: Node2D) -> float:
	return global_position.distance_to(_aim_point(node))


func _off_nose_angle(node: Node2D) -> float:
	return absf(angle_difference(heading, (_aim_point(node) - global_position).angle()))


func _update_state() -> void:
	var next := State.FLYING
	if is_instance_valid(target):
		next = State.ATTACKING if _distance_to(target) <= firing_range else State.AIMING
	state = next


# --- Guns ------------------------------------------------------------------------

## Each gun turns (at aiming_speed, within its traverse) towards the target, or back
## to straight ahead; recoil settles.
func _update_guns(delta: float) -> void:
	var step := deg_to_rad(aiming_speed) * delta
	var limit := deg_to_rad(gun_traverse_degrees)
	for i in guns.size():
		var gun := guns[i]
		var desired := 0.0
		if is_instance_valid(target):
			desired = clampf(_desired_gun_rotation(gun), -limit, limit)
		gun.rotation = rotate_toward(gun.rotation, desired, step)
		_gun_recoil[i] = lerpf(_gun_recoil[i], 0.0, 1.0 - exp(-18.0 * delta))
		var back := Vector2.DOWN.rotated(gun.rotation) * _gun_recoil[i]
		gun.position = _gun_rest[i] + back


## Gun's local rotation that points its barrel (up, -Y) at the target.
func _desired_gun_rotation(gun: Sprite2D) -> float:
	var to_target := _aim_point(target) - gun.global_position
	return angle_difference(gun.get_parent().global_rotation, to_target.angle() + PI * 0.5)


func _gun_aim_error(gun: Sprite2D) -> float:
	return absf(angle_difference(gun.rotation, _desired_gun_rotation(gun)))


## The guns fire one after the other while the target is in firing range; a gun
## that isn't pointing at it yet skips its turn.
func _update_firing(delta: float) -> void:
	if state != State.ATTACKING or not is_instance_valid(target) or guns.is_empty() or projectile_scene == null:
		_fire_timer = 0.0
		return
	_fire_timer -= delta
	while _fire_timer <= 0.0:
		_fire_timer += fire_interval
		var gun_index := _next_gun
		_next_gun = (_next_gun + 1) % guns.size()
		if _gun_aim_error(guns[gun_index]) <= deg_to_rad(max_aim_error_degrees):
			_fire_gun(gun_index)


func _fire_gun(index: int) -> void:
	var gun := guns[index]
	var muzzle := _muzzle_position(index)
	var angle := gun.global_rotation - PI * 0.5 + deg_to_rad(randf_range(-spread_degrees, spread_degrees))
	var bullet := projectile_scene.instantiate() as Node2D
	if "damage" in bullet:
		bullet.set("damage", bullet_damage)
	if "speed" in bullet:
		bullet.set("speed", projectile_speed)
	if "shooter_group" in bullet:
		bullet.set("shooter_group", ENEMY_GROUP)
	get_parent().add_child(bullet)
	bullet.global_position = muzzle
	bullet.global_rotation = angle
	if bullet.has_method("set_range_limit"):
		bullet.set_range_limit(global_position, firing_range + 80.0)
	_play_muzzle_flash(index)
	_gun_recoil[index] = gun_recoil / maxf(absf(gun.global_scale.y), 0.001)
	if fire_sound_effect:
		BattleAudio.play(fire_sound_effect, self, muzzle, fire_volume_db)
	fired.emit(muzzle, Vector2.from_angle(angle))


func _muzzle_position(index: int) -> Vector2:
	var flash := _gun_flashes[index]
	return flash.global_position if flash else guns[index].global_position


func _play_muzzle_flash(index: int) -> void:
	var flash := _gun_flashes[index]
	if flash == null:
		return
	if _flash_tweens[index]:
		_flash_tweens[index].kill()
	flash.show()
	flash.modulate.a = 1.0
	flash.scale = Vector2.ONE * randf_range(0.8, 1.2)
	var tween := create_tween()
	tween.tween_property(flash, "modulate:a", 0.0, muzzle_flash_duration)
	tween.tween_callback(flash.hide)
	_flash_tweens[index] = tween


# --- Health ----------------------------------------------------------------------

func is_alive() -> bool:
	return state != State.DESTROYED


## Damage from defender weapons only (their projectiles carry shooter_group
## "defender"); enemy fire passing through is ignored.
func take_damage(amount: float, source: Node = null) -> void:
	if not is_alive() or amount <= 0.0 or not _is_valid_damage_source(source):
		return
	health = maxf(health - amount, 0.0)
	_update_health_bar()
	damaged.emit(amount, source)
	if health <= 0.0:
		_die()
	else:
		_play_hit_flash()


func _is_valid_damage_source(source: Node) -> bool:
	if source == null or not is_instance_valid(source):
		return false
	var shooter_group: StringName = source.get("shooter_group") if "shooter_group" in source else &""
	if shooter_group != &"":
		return shooter_group == DEFENDER_GROUP
	return source.is_in_group(DEFENDER_GROUP)


func _update_health_bar() -> void:
	health_changed.emit(health, max_health)
	if health_bar:
		health_bar.max_value = max_health
		health_bar.value = health


func _play_hit_flash() -> void:
	if _hit_tween:
		_hit_tween.kill()
	sprite.modulate = hit_flash_color
	_hit_tween = create_tween()
	_hit_tween.tween_property(sprite, "modulate", Color.WHITE, 0.12)


## Stops flying, targeting and firing, leaves the enemy groups, reports the death
## once, plays the explosion and removes itself.
func _die() -> void:
	if state == State.DESTROYED:
		return
	_neutralize()
	BattleAudio.play(death_sound_effect, self, global_position)
	_play_explosion()


## Out of play from now on (health 0, or caught by a DroneCatcher's net): no more
## flying, targeting or firing, out of the enemy groups, death reported once. The
## explosion is played separately.
func _neutralize() -> void:
	state = State.DESTROYED
	velocity = Vector2.ZERO
	_drop_target()
	_candidates.clear()
	remove_from_group(ENEMY_GROUP)
	remove_from_group(AIR_GROUP)
	detection_area.set_deferred("monitoring", false)
	hurtbox.set_deferred("monitorable", false)
	for i in _gun_flashes.size():
		if _flash_tweens[i]:
			_flash_tweens[i].kill()
		if _gun_flashes[i]:
			_gun_flashes[i].hide()
	if health_bar:
		health_bar.hide()
	if not death_processed:
		death_processed = true
		enemy_destroyed.emit(self)
	if _rotor_player:
		_fade_rotor_sound(_ROTOR_SILENT_DB, minf(death_duration, 0.8), _rotor_player.stop)


# --- Rotor sound ---------------------------------------------------------------

func _start_rotor_sound() -> void:
	if rotor_sound == null:
		return
	_rotor_player = AudioStreamPlayer2D.new()
	_rotor_player.name = "RotorSound"
	_rotor_player.stream = rotor_sound
	_rotor_player.max_distance = rotor_sound_max_distance
	_rotor_player.volume_db = _ROTOR_SILENT_DB
	# Two gunships never chop in step.
	_rotor_player.pitch_scale = randf_range(0.93, 1.07)
	add_child(_rotor_player)
	_rotor_player.play(randf() * rotor_sound.get_length())
	_fade_rotor_sound(rotor_volume_db, 0.6)


func _fade_rotor_sound(volume_db: float, duration: float, on_done := Callable()) -> void:
	if _rotor_tween:
		_rotor_tween.kill()
	_rotor_tween = create_tween()
	_rotor_tween.tween_property(_rotor_player, "volume_db", volume_db, duration)
	if on_done.is_valid():
		_rotor_tween.tween_callback(on_done)


func _play_explosion() -> void:
	if explosion:
		explosion.show()
		for child in explosion.get_children():
			if child is CPUParticles2D:
				child.restart()
	var crash := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	crash.tween_property(sprite, "rotation", sprite.rotation + TAU * 0.75, death_duration)
	crash.tween_property(sprite, "scale", sprite.scale * 0.6, death_duration)
	crash.tween_property(sprite, "modulate", Color(0.25, 0.22, 0.2, 0.0), death_duration)
	if shadow:
		crash.tween_property(shadow, "modulate:a", 0.0, death_duration * 0.6)
	crash.tween_property(animation_player, "speed_scale", 0.15, death_duration)
	crash.chain().tween_callback(queue_free)

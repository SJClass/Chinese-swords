extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Drone with gun: a small AIR enemy in WarSky that fights like a Soldier.
##
## Aircraft side, from HelicopterGunship (helicopter_gunship.gd): enemy group
## "player" + "air_enemy", is_air_unit (WarGround puts wave spawns in WarSky),
## air-layer Hurtbox (only anti-air defenders can hit it), DetectionArea sized from
## detection_range, health/ProgressBar, defender-only damage, enemy_destroyed once,
## explosion and removal, wrap-around at the screen edge.
##
## Combat, as Soldier.gd: the closest defender ("defender" group) inside the
## detection range is the target and is kept while it stays valid and detected;
## rifle_bullet.tscn shots (shooter_group "player") at a fixed rate, with a little
## spread, only once aligned within aiming_angle_tolerance and in firing_range.
##
## Unlike the Soldier (who swings his rifle) the gun is FIXED: Sprite2D_gun is never
## rotated by code. The whole drone turns (aiming_speed) towards the target, flies
## the way it faces, and every bullet leaves the Muzzle along the barrel:
##   target direction -> body rotation -> fixed gun follows -> bullet forward.
## It never stops: in firing range it slows to attack_flying_speed. Closer than
## min_attack_distance (the gun would be past the target) it breaks off, turns away
## at flying_speed and, back at the re-attack distance, turns in for the next firing
## pass. Without a target it returns to its course.

const GUN_NAME := "Sprite2D_gun"
## Marks enemies a DroneCatcher may net (this drone and DroneWithRockets).
const CATCHABLE_GROUP := &"catchable_drone"

@export_category("Targeting")
## How fast the whole drone turns towards its target.
@export_range(1.0, 1080.0, 1.0, "suffix:°/s") var drone_aiming_speed := 120.0:
	set(value):
		drone_aiming_speed = value
		aiming_speed = value
## The gun fires only when the barrel points within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var aiming_angle_tolerance := 8.0:
	set(value):
		aiming_angle_tolerance = value
		max_aim_error_degrees = value
## Closer than this the drone breaks off and turns away for a new pass (keep it larger
## than the gun's reach ahead of the drone's centre, about 130 px at scale 1).
@export_range(0.0, 1000.0, 1.0, "suffix:px") var min_attack_distance := 170.0
## Where between min_attack_distance (0) and firing_range (1) it turns back in.
@export_range(0.1, 1.0, 0.05) var reattack_fraction := 0.75

@export_category("Firing")
## Damage of each bullet.
@export_range(0.0, 500.0, 0.5) var firing_damage := 9.0:
	set(value):
		firing_damage = value
		bullet_damage = value
## How far past firing_range a bullet may fly before it is removed.
@export_range(0.0, 500.0, 1.0, "suffix:px") var bullet_range_margin := 80.0

@export_category("Animation")
## Hover bobs per second (the height is hover_bob_pixels).
@export_range(0.05, 5.0, 0.05, "suffix:Hz") var hover_frequency := 0.6
## Propeller animation speed (1 = as authored).
@export_range(0.1, 5.0, 0.1) var propeller_speed_scale := 1.0
## Keep the health bar where it was at spawn while the drone turns to aim.
@export var keep_health_bar_upright := true

var gun: Sprite2D
var muzzle: Node2D

## True while turning away after coming closer than min_attack_distance.
var breaking_off := false
## Caught by a catcher net: out of play, being pulled down.
var is_captured := false
## The net flying at this drone (only one may), by instance id; 0 = none.
var _capture_claim := 0
var _bar_offset := Vector2.ZERO
var _bar_global_rotation := 0.0


func _init() -> void:
	flying_speed = 70.0
	attack_flying_speed = 25.0
	turn_speed = 45.0
	weave_degrees = 6.0
	weave_period = 5.0
	bank_degrees = 6.0
	hover_bob_pixels = 3.0
	detection_range = 420.0
	firing_range = 300.0
	fire_interval = 0.5
	projectile_speed = 700.0
	spread_degrees = 3.0
	gun_recoil = 3.0
	max_health = 120.0
	# The Inspector names above drive these inherited properties.
	aiming_speed = drone_aiming_speed
	max_aim_error_degrees = aiming_angle_tolerance
	bullet_damage = firing_damage


## Inherited properties replaced by the names above, or without meaning for a
## fixed gun, are hidden.
func _validate_property(property: Dictionary) -> void:
	if property.name in [&"aiming_speed", &"max_aim_error_degrees", &"bullet_damage", &"gun_traverse_degrees", &"forward_detection_angle", &"max_heading_deviation"]:
		property.usage = PROPERTY_USAGE_NONE


func _find_body_sprite() -> Sprite2D:
	return get_node_or_null("Sprite2D_base") as Sprite2D


## The one fixed gun and its muzzle (bullets and flash start there).
func _find_guns() -> void:
	gun = find_child(GUN_NAME, true, false) as Sprite2D
	if gun == null:
		push_warning("%s: %s is missing." % [name, GUN_NAME])
		return
	muzzle = gun.get_node_or_null("Muzzle") as Node2D
	guns.append(gun)
	_gun_rest.append(gun.position)
	_gun_recoil.append(0.0)
	var flash := gun.find_child("MuzzleFlash", true, false) as Sprite2D
	if flash:
		flash.hide()
	_gun_flashes.append(flash)


func _ready() -> void:
	super._ready()
	add_to_group(CATCHABLE_GROUP)
	animation_player.speed_scale = propeller_speed_scale
	if health_bar:
		health_bar.pivot_offset = health_bar.size * 0.5
		_bar_offset = health_bar.get_global_transform() * health_bar.pivot_offset - global_position
		_bar_global_rotation = health_bar.get_global_transform().get_rotation()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if state != State.DESTROYED:
		_hold_health_bar()


# --- Flight: forward along the body, the body turns to the target --------------------

func _update_flight(delta: float) -> void:
	var desired: float
	var rate := turn_speed
	if is_instance_valid(target):
		_update_attack_pass()
		var to_target := _aim_point(target) - global_position
		desired = (-to_target if breaking_off else to_target).angle()
		rate = drone_aiming_speed
	else:
		breaking_off = false
		desired = _course + deg_to_rad(weave_degrees) * sin(_time * TAU / weave_period) + _stay_inside_bounds()
	var previous := heading
	heading = wrapf(rotate_toward(heading, desired, deg_to_rad(rate) * delta), -PI, PI)
	var target_speed := attack_flying_speed if state == State.ATTACKING and not breaking_off else flying_speed
	speed = move_toward(speed, target_speed, speed_change_rate * delta)
	velocity = Vector2.from_angle(heading) * speed
	global_position += velocity * delta
	# The body faces where it flies (nose up, -Y, in the scene); the gun goes with it.
	rotation = heading + PI * 0.5
	_animate_airframe(angle_difference(previous, heading) / maxf(delta, 0.0001))
	if loop_across_screen and target == null:
		_wrap_around()


## Hover bob (hover_frequency), a slight lean into turns, shadow below-right.
func _animate_airframe(turn_rate: float) -> void:
	var lean := clampf(turn_rate / deg_to_rad(maxf(drone_aiming_speed, 1.0)), -1.0, 1.0) * deg_to_rad(bank_degrees)
	sprite.rotation = lerp_angle(sprite.rotation, lean, 0.1)
	sprite.position = _sprite_rest + Vector2(0.0, sin(_time * TAU * hover_frequency) * hover_bob_pixels)
	if shadow:
		shadow.global_position = global_position + _shadow_offset
		shadow.global_rotation = global_rotation
		shadow.frame = sprite.frame


## Starts a break-off when too close, ends it at the re-attack distance.
func _update_attack_pass() -> void:
	var distance := _distance_to(target)
	if distance < min_attack_distance:
		breaking_off = true
	elif breaking_off and distance >= lerpf(min_attack_distance, firing_range, reattack_fraction):
		breaking_off = false


# --- Targeting (Soldier rules: closest detected defender, kept while detected) -------

func _find_target() -> Node2D:
	for i in range(_candidates.size() - 1, -1, -1):
		if not is_instance_valid(_candidates[i]):
			_candidates.remove_at(i)
	var best: Node2D = null
	var best_dist := INF
	for candidate in _candidates:
		if not _is_valid_target(candidate) or _ignored.has(candidate.get_instance_id()):
			continue
		var dist := global_position.distance_squared_to(_aim_point(candidate))
		if dist < best_dist:
			best_dist = dist
			best = candidate
	return best


func _drop_target() -> void:
	breaking_off = false
	super._drop_target()


func _keep_target(node: Node2D) -> bool:
	return _is_valid_target(node) and node in _candidates


func _update_state() -> void:
	var next := State.FLYING
	if is_instance_valid(target):
		next = State.ATTACKING if _distance_to(target) <= firing_range else State.AIMING
	state = next


# --- Fixed gun ------------------------------------------------------------------------

## The gun is never turned: only its recoil kick (back along the barrel) settles.
func _update_guns(delta: float) -> void:
	if gun == null:
		return
	_gun_recoil[0] = lerpf(_gun_recoil[0], 0.0, 1.0 - exp(-18.0 * delta))
	gun.position = _gun_rest[0] - Vector2.RIGHT.rotated(gun.rotation) * _gun_recoil[0]


## World direction of the barrel. SG_Gun.png's barrel points right (+X) in the
## texture, so this follows whatever way the drone body faces.
func get_barrel_direction() -> Vector2:
	return gun.global_transform.x.normalized() if gun else Vector2.from_angle(heading)


func _muzzle_position(_index: int) -> Vector2:
	if muzzle:
		return muzzle.global_position
	return gun.global_position if gun else global_position


## Angle between the barrel and the line from the muzzle to the target.
func get_aim_error() -> float:
	if not is_instance_valid(target) or gun == null:
		return INF
	return absf(angle_difference(get_barrel_direction().angle(), (_aim_point(target) - _muzzle_position(0)).angle()))


func is_aligned() -> bool:
	return get_aim_error() <= deg_to_rad(aiming_angle_tolerance)


## A shot every fire_interval while the target is in firing_range and the barrel is
## aligned with it; otherwise no shot (and no backlog).
func _update_firing(delta: float) -> void:
	if state != State.ATTACKING or breaking_off or gun == null or projectile_scene == null or not is_aligned():
		_fire_timer = maxf(_fire_timer - delta, 0.0)
		return
	_fire_timer -= delta
	while _fire_timer <= 0.0:
		_fire_timer += fire_interval
		_fire_gun(0)


## One bullet from the muzzle along the barrel (plus spread).
func _fire_gun(index: int) -> void:
	var start := _muzzle_position(index)
	var angle := get_barrel_direction().angle() + deg_to_rad(randf_range(-spread_degrees, spread_degrees))
	var bullet := projectile_scene.instantiate() as Node2D
	if "damage" in bullet:
		bullet.set("damage", bullet_damage)
	if "speed" in bullet:
		bullet.set("speed", projectile_speed)
	if "shooter_group" in bullet:
		bullet.set("shooter_group", ENEMY_GROUP)
	get_parent().add_child(bullet)
	bullet.global_position = start
	bullet.global_rotation = angle
	if bullet.has_method("set_range_limit"):
		bullet.set_range_limit(global_position, firing_range + bullet_range_margin)
	_play_muzzle_flash(index)
	_gun_recoil[index] = gun_recoil / maxf(absf(gun.global_scale.x), 0.001)
	if fire_sound_effect:
		BattleAudio.play(fire_sound_effect, self, start, fire_volume_db)
	fired.emit(start, Vector2.from_angle(angle))


# --- Health bar -----------------------------------------------------------------------

## The bar keeps its spawn-time place and angle on screen while the drone turns.
func _hold_health_bar() -> void:
	if health_bar == null or not keep_health_bar_upright:
		return
	var parent_inverse := get_global_transform().affine_inverse()
	health_bar.rotation = _bar_global_rotation - global_rotation
	var centre_local := parent_inverse * (global_position + _bar_offset)
	# A Control turns about its pivot, which sits at position + pivot_offset.
	health_bar.position = centre_local - health_bar.pivot_offset


# --- Capture by a DroneCatcher net -------------------------------------------------------
## The net (catcher_net.gd) drives the sequence: claim_capture() at launch,
## begin_capture() when it closes around the drone (the drone is out of play and
## counted as destroyed, exactly once, like health reaching 0), then it pulls the
## drone down to get_ground_point(), sets off its small blast and calls
## finish_capture() (a quick crumple, removal).

## Alive, not caught, and no other net on its way (a net may re-check its own claim).
func can_be_captured(net: Object = null) -> bool:
	if not is_alive() or is_captured:
		return false
	return _capture_claim == 0 or not is_instance_id_valid(_capture_claim) \
		or (net != null and _capture_claim == net.get_instance_id())


## A net was launched at this drone: other nets leave it alone.
func claim_capture(net: Object) -> bool:
	if not can_be_captured(net):
		return false
	_capture_claim = net.get_instance_id()
	return true


func release_capture(net: Object) -> void:
	if net and _capture_claim == net.get_instance_id():
		_capture_claim = 0


## The net closed around it: it stops flying, aiming and firing, leaves the enemy
## groups and reports its destruction (once). Returns false if it can't be caught.
func begin_capture(net: Object = null) -> bool:
	if not can_be_captured(net):
		return false
	is_captured = true
	breaking_off = false
	remove_from_group(CATCHABLE_GROUP)
	_neutralize()
	return true


## Where it lands when pulled down: the ground point under it (its shadow).
func get_ground_point() -> Vector2:
	return shadow.global_position if shadow else global_position + _shadow_offset


## How long a caught drone takes to crumple away once it is on the ground.
const CAPTURE_CRUMPLE_TIME := 0.2


## On the ground (the net's blast is going off): it darkens and shrinks away
## quickly, then is removed. Not the long crash of a drone that is shot down.
func finish_capture() -> void:
	if not is_captured or is_queued_for_deletion():
		return
	var crumple := create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	crumple.tween_property(sprite, "modulate", Color(0.2, 0.18, 0.16, 0.0), CAPTURE_CRUMPLE_TIME)
	crumple.tween_property(self, "scale", scale * 0.2, CAPTURE_CRUMPLE_TIME)
	if shadow:
		crumple.tween_property(shadow, "modulate:a", 0.0, CAPTURE_CRUMPLE_TIME)
	crumple.chain().tween_callback(queue_free)

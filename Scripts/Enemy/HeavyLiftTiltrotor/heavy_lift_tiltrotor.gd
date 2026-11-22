extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Heavy-lift tiltrotor (HeavyLiftTiltrotor.tscn): an unarmed cargo aircraft, an AIR
## enemy in WarSky. Built like AirDropFlight on HelicopterGunship
## (helicopter_gunship.gd), so its flight, enemy + air groups, air-layer hurtbox
## (anti-air defenders can shoot it), health/ProgressBar, death, wrap-around and
## wave/progress integration are the same; it has no weapons and never steers towards
## anything. It flies from the enemy side (left) to the sector side (right).
##
## Instead of paratroopers it brings one ground vehicle (a random one of
## vehicle_scenes) and sets it down on the battlefield, stopping to do so. The drop
## point is picked on the aircraft's track between drop_zone_start and drop_zone_end
## of the battlefield's width from its entry side (by default up to the middle).
##
## Sequence (AnimationPlayer_tiltrotor, names as in the scene):
##   CRUISING      fly_animation ("Flying") at flying_speed
##   DECELERATING  reaching the point where it must start braking to stop on the drop
##                 point: hover_transition_animation ("Stay_hover") plays forwards and
##                 the speed falls with it, from flying_speed to 0 as it ends
##   HOVERING      stopped: hover_animation ("Stay") loops while the vehicle is lowered
##                 (HeavyLiftCargo) onto a free tile under the aircraft
##   ACCELERATING  once the vehicle has landed: "Stay_hover" plays backwards and the
##                 speed rises with it from 0 back to flying_speed, then "Flying"
##   DEPARTING     after its last drop (max_drops): it banks gently to a random side,
##                 departure_turn_degrees off its course (departure_turn_rate), and
##                 flies on, no longer wrapping round, until it is fully outside the
##                 visible game area (camera view, grown by its own visual reach and
##                 shadow), then frees itself (it earns the player nothing).
## Up to max_drops vehicles per aircraft, one at a time (one per pass over the field).
## A vehicle being lowered lands even if the aircraft is shot down.

enum DropState { CRUISING, DECELERATING, HOVERING, ACCELERATING, DEPARTING }

signal drop_state_changed(state: DropState)
signal cargo_released(cargo: Node2D, vehicle_scene: PackedScene, landing_point: Vector2)
signal cargo_landed(vehicle: Node2D)
## Leaving after its last drop: `side` -1 = turning left, 1 = right.
signal departure_started(side: int)

const CARGO_SCRIPT := preload("res://Scripts/Enemy/HeavyLiftTiltrotor/heavy_lift_cargo.gd")
const VEHICLE_SCENES: Array[PackedScene] = [
	preload("res://scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn"),
	preload("res://scenes/Enemy/Para Tank/ParaTank.tscn"),
	preload("res://scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn"),
	preload("res://scenes/Enemy/RocketLaunchTruck/RocketLaunchTruck.tscn"),
	preload("res://scenes/Enemy/RailBotGun/RailBotGun.tscn"),
	preload("res://scenes/Enemy/RailBotHeavyGun/RailBotHeavyGun.tscn"),
	preload("res://scenes/Enemy/ArmoredPersonnelCarrier/ArmoredPersonnelCarrier.tscn"),
]
## The airframe art points right; this node's nose is up (-Y).
const ART_ROTATION := -PI * 0.5
const SKY_LEVEL := "SkyLevel_3"

@export_category("Heavy Lift")
## Vehicles it can bring (one picked at random per drop).
@export var vehicle_scenes: Array[PackedScene] = VEHICLE_SCENES
## Vehicles per aircraft (one per pass over the battlefield).
@export_range(1, 10, 1) var max_drops := 1
## Where it may stop, as shares of the battlefield's width from its entry side.
@export_range(0.0, 1.0, 0.01) var drop_zone_start := 0.1
@export_range(0.0, 1.0, 0.01) var drop_zone_end := 0.5
## How far (tiles) the landing may move from under the aircraft to find a free tile.
@export_range(0, 6, 1) var landing_search_tiles := 2
## Free space kept around the landing point (defenders, ground units).
@export_range(8.0, 200.0, 1.0, "suffix:px") var landing_clearance := 40.0
## Time the vehicle takes to come down.
@export_range(0.3, 15.0, 0.1, "suffix:s") var lower_time := 2.6

@export_category("Departure")
## How far it turns off its course after its last drop (to a random side).
@export_range(5.0, 90.0, 1.0, "suffix:°") var departure_turn_degrees := 30.0
## How fast it turns while doing so.
@export_range(1.0, 90.0, 0.5, "suffix:°/s") var departure_turn_rate := 10.0

@export_category("Animations")
@export var fly_animation: StringName = &"Flying"
@export var hover_transition_animation: StringName = &"Stay_hover"
@export var hover_animation: StringName = &"Stay"

var drop_state := DropState.CRUISING
var war_ground: Node2D
var sky_level: Node

var _drops_done := 0
## Global x where it stops to drop (NAN: none planned).
var _drop_x := NAN
var _previous_x := NAN
var _cargo: Node2D
var _departure_course := 0.0
var _departed := false


func _init() -> void:
	flying_speed = 90.0
	attack_flying_speed = 90.0
	weave_degrees = 1.0
	weave_period = 12.0
	max_heading_deviation = 4.0
	bank_degrees = 2.0
	hover_bob_pixels = 0.0
	turn_speed = 15.0
	detection_range = 64.0
	max_health = 420.0


func _find_body_sprite() -> Sprite2D:
	var body := get_node_or_null("Sprite2D_AirCraft") as Sprite2D
	return body if body else get_node_or_null("Sprite2D") as Sprite2D


func _ready() -> void:
	animation_player = get_node_or_null("AnimationPlayer_tiltrotor") as AnimationPlayer
	if health_bar == null:
		health_bar = find_child("ProgressBar", false, false) as ProgressBar
	super._ready()
	sprite.rotation = ART_ROTATION
	animation_player.animation_finished.connect(_on_animation_finished)
	_play(fly_animation)
	var war_scene := _find_war_scene()
	if war_scene:
		war_ground = war_scene.get("war_ground")
		var sky: Node = war_scene.get("war_sky")
		sky_level = sky.get_node_or_null(SKY_LEVEL) if sky else null
		if sky_level == null:
			sky_level = sky
	if sky_level == null:
		sky_level = get_parent()
	_plan_drop()


func _find_war_scene() -> Node:
	var node := get_parent()
	while node:
		if "war_ground" in node and "war_sky" in node:
			return node
		node = node.get_parent()
	return null


# --- No weapons --------------------------------------------------------------------

func _find_guns() -> void:
	guns.clear()


func _update_target() -> void:
	target = null


func _update_state() -> void:
	state = State.FLYING


func _flight_focus() -> Variant:
	return null


func _update_guns(_delta: float) -> void:
	pass


## The art faces right: the gunship's lean and shadow, turned by ART_ROTATION.
func _animate_airframe(turn_rate: float) -> void:
	var lean := clampf(turn_rate / deg_to_rad(maxf(turn_speed, 1.0)), -1.0, 1.0) * deg_to_rad(bank_degrees)
	sprite.rotation = lerp_angle(sprite.rotation, ART_ROTATION + lean, 0.1)
	if shadow:
		shadow.global_position = global_position + _shadow_offset
		shadow.global_rotation = global_rotation + ART_ROTATION


# --- Flight: the gunship's while cruising, the animation's speed while stopping -----

func _update_flight(delta: float) -> void:
	if drop_state == DropState.CRUISING:
		super._update_flight(delta)
		return
	if drop_state == DropState.DEPARTING:
		_update_departure(delta)
		return
	# Holding its heading; the speed follows the hover transition animation.
	speed = flying_speed * _transition_speed_share()
	velocity = Vector2.from_angle(heading) * speed
	global_position += velocity * delta
	_animate_airframe(0.0)


## Share of flying_speed for the current point of the hover transition: falls from 1
## to 0 while it plays forwards, rises from 0 to 1 while it plays backwards.
func _transition_speed_share() -> float:
	match drop_state:
		DropState.DECELERATING, DropState.ACCELERATING:
			var length := _transition_length()
			var progress := clampf(animation_player.current_animation_position / length, 0.0, 1.0)
			# Forwards: progress 0 -> 1 (slowing); backwards: 1 -> 0 (speeding up).
			return 1.0 - smoothstep(0.0, 1.0, progress)
		_:
			return 0.0


func _transition_length() -> float:
	if animation_player.has_animation(hover_transition_animation):
		return maxf(animation_player.get_animation(hover_transition_animation).length, 0.01)
	return 1.0


## Distance covered while slowing from flying_speed to a stop (the speed curve's area
## is half of the transition at full speed).
func _braking_distance() -> float:
	return flying_speed * _transition_length() * 0.5


# --- Dropping ----------------------------------------------------------------------

## Instead of firing: start braking when it reaches its braking point.
func _update_firing(_delta: float) -> void:
	var x := global_position.x
	var previous := _previous_x
	_previous_x = x
	if drop_state != DropState.CRUISING or is_nan(_drop_x) or is_nan(previous):
		return
	var forward := signf(cos(_course))
	var brake_at := _drop_x - forward * _braking_distance()
	# Crossing the braking point in the direction of travel (not by wrapping round).
	if (previous - brake_at) * forward < 0.0 and (x - brake_at) * forward >= 0.0:
		_begin_stop()


## A drop point between drop_zone_start and drop_zone_end of the battlefield, with
## room to brake inside the battlefield before it.
func _plan_drop() -> void:
	_drop_x = NAN
	if war_ground == null or _drops_done >= max_drops or vehicle_scenes.is_empty():
		return
	var field := _battlefield()
	if not field.has_area():
		return
	var from_right := cos(_course) < 0.0
	var first := minf(drop_zone_start, drop_zone_end)
	var last := maxf(drop_zone_start, drop_zone_end)
	var share := randf_range(first, last)
	var earliest := _braking_distance() + _tile_size().x * 0.5
	var along := clampf(share * field.size.x, minf(earliest, last * field.size.x), last * field.size.x)
	_drop_x = field.end.x - along if from_right else field.position.x + along


func _begin_stop() -> void:
	_set_drop_state(DropState.DECELERATING)
	_play(hover_transition_animation)


## Stopped over the drop point: hover and lower the vehicle (or move on if there is
## no free tile below).
func _start_hover() -> void:
	speed = 0.0
	velocity = Vector2.ZERO
	_set_drop_state(DropState.HOVERING)
	_play(hover_animation)
	var landing: Variant = _find_landing(global_position)
	if landing == null or _cargo != null:
		_depart()
		return
	var scene: PackedScene = vehicle_scenes.pick_random()
	var cargo := CARGO_SCRIPT.new() as Node2D
	cargo.lower_time = lower_time
	cargo.z_index = z_index - 1  # under the aircraft
	sky_level.add_child(cargo)
	var facing: float = war_ground.get("spawn_facing_degrees") if "spawn_facing_degrees" in war_ground else 90.0
	_cargo = cargo
	_drops_done += 1
	cargo.landed.connect(_on_cargo_landed)
	cargo.lower(scene, global_position, landing, war_ground, facing, _shadow_offset)
	cargo_released.emit(cargo, scene, landing)


func _on_cargo_landed(vehicle: Node2D) -> void:
	_cargo = null
	cargo_landed.emit(vehicle)
	if state != State.DESTROYED and drop_state == DropState.HOVERING:
		_depart()


func _depart() -> void:
	_set_drop_state(DropState.ACCELERATING)
	_play(hover_transition_animation, true)


func _resume_cruise() -> void:
	speed = flying_speed
	_set_drop_state(DropState.CRUISING)
	_play(fly_animation)
	if _drops_done >= max_drops:
		_begin_departure()
	else:
		_plan_drop()


# --- Departure ---------------------------------------------------------------------

## Once, after the last drop: a gentle turn to a random side, then off the screen.
func _begin_departure() -> void:
	if _departed:
		return
	_departed = true
	_drop_x = NAN
	var side := -1 if randf() < 0.5 else 1
	_departure_course = _course + side * deg_to_rad(departure_turn_degrees)
	_course = _departure_course
	_set_drop_state(DropState.DEPARTING)
	departure_started.emit(side)


## Full speed, turning smoothly onto the departure course; no weave, no wrap-round.
func _update_departure(delta: float) -> void:
	var previous := heading
	heading = rotate_toward(heading, _departure_course, deg_to_rad(departure_turn_rate) * delta)
	speed = move_toward(speed, flying_speed, speed_change_rate * delta)
	velocity = Vector2.from_angle(heading) * speed
	global_position += velocity * delta
	rotation = heading + PI * 0.5
	_animate_airframe(angle_difference(previous, heading) / maxf(delta, 0.0001))
	if _is_off_screen():
		set_physics_process(false)
		queue_free()


## Fully outside the visible game area: the camera view grown by the airframe's reach
## and its shadow's offset.
func _is_off_screen() -> bool:
	var margin := _offscreen_margin + _shadow_offset.length() + 8.0
	return not _sky_rect().grow(margin).has_point(global_position)


func _on_animation_finished(anim_name: StringName) -> void:
	if state == State.DESTROYED or anim_name != hover_transition_animation:
		return
	if drop_state == DropState.DECELERATING:
		_start_hover()
	elif drop_state == DropState.ACCELERATING:
		_resume_cruise()


func _play(anim_name: StringName, backwards := false) -> void:
	if not animation_player.has_animation(anim_name):
		push_warning("%s: animation %s is missing." % [name, anim_name])
		return
	if backwards:
		animation_player.play_backwards(anim_name)
	else:
		animation_player.play(anim_name)


func _set_drop_state(new_state: DropState) -> void:
	if new_state != drop_state:
		drop_state = new_state
		drop_state_changed.emit(drop_state)


# --- Landing spot ------------------------------------------------------------------

## The free tile centre under `point`, or the nearest free one within
## landing_search_tiles; null when there is none.
func _find_landing(point: Vector2) -> Variant:
	var centre := _tile_centre(point)
	if _is_free_landing(centre):
		return centre
	var tile := _tile_size()
	for ring in range(1, landing_search_tiles + 1):
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) == ring:
					var spot := _tile_centre(centre + Vector2(dx, dy) * tile)
					if _is_free_landing(spot):
						return spot
	return null


## Inside the battlefield and clear of defenders and ground units.
func _is_free_landing(point: Vector2) -> bool:
	var field := _battlefield()
	if field.has_area() and not field.grow(-_tile_size().x * 0.5).has_point(point):
		return false
	var circle := CircleShape2D.new()
	circle.radius = landing_clearance
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1 | DEFENDER_LAYER  # ground units and defenders
	query.collide_with_areas = true
	query.collide_with_bodies = true
	for result in get_world_2d().direct_space_state.intersect_shape(query, 8):
		var collider := result.collider as CollisionObject2D
		if collider and collider.collision_layer & (1 | DEFENDER_LAYER) != 0:
			return false
	return true


## Centre of the WarGround tile under `point` (global).
func _tile_centre(point: Vector2) -> Vector2:
	var layer := war_ground as TileMapLayer
	if layer == null:
		return point
	return layer.to_global(layer.map_to_local(layer.local_to_map(layer.to_local(point))))


func _battlefield() -> Rect2:
	if war_ground and war_ground.has_method("get_battlefield_rect"):
		return war_ground.get_battlefield_rect()
	return _sky_rect()


func _tile_size() -> Vector2:
	var layer := war_ground as TileMapLayer
	if layer and layer.tile_set:
		return Vector2(layer.tile_set.tile_size) * layer.global_scale.abs()
	return Vector2(64, 64)


## The gunship's death plus a blast. A vehicle being lowered still lands.
func _die() -> void:
	if state == State.DESTROYED:
		return
	if get_parent():
		BallisticEffects.play_explosion(get_parent(), global_position, 80.0, 3.0)
	super._die()

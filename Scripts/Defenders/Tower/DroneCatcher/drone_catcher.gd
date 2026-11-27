@tool
extends "res://Scripts/Defenders/Tower/AntiAirCraftGun/anti_air_craft_gun.gd"
## Drone catcher (DronCatcher.tscn): a ground defender (WarGround) that nets enemy
## drones (DroneWithGun, DroneWithRockets) in WarSky and pulls them down.
##
## Reused from AntiAirCraftGun / MG (anti_air_craft_gun.gd -> mg.gd -> turret.gd):
## air-only detection (DetectionArea on the air layer, hurtboxes mapped to their
## aircraft), closest-target choice, keeping a target while it stays valid, smooth
## turning of Sprite2D_gun (aiming_speed, max_aim_error_degrees, leading a moving
## target by the net's speed), detection_range / attack_range, the fire_rate
## cadence, health, ProgressBar and destruction.
##
## Differences:
##   - only drones: targets must be in the "catchable_drone" group (both drone
##     scripts join it) and still catchable (not caught, no other net on the way)
##   - no bullets, no muzzle flash: each shot is a CatcherNet (catcher_net.gd) from
##     NetLaunchPoint at the gun's tip, flying at that one drone; no second net is
##     fired while one is on its way to the target
##   - Active_gun plays (AnimationPlayer) while there is a target, RESET otherwise

const CATCHABLE_GROUP := &"catchable_drone"
const NET_SCENE := preload("res://scenes/Defenders/Tower/DroneCatcher/CatcherNet.tscn")
const ACTIVE_ANIMATION := &"Active_gun"
const IDLE_ANIMATION := &"RESET"

@export_category("Net")
@export var net_scene: PackedScene = NET_SCENE
@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var net_speed := 320.0:
	set(value):
		net_speed = value
		_projectile_speed = value
## World scale of the net leaving the launcher (catcher_net_open.png is 114 px).
@export_range(0.01, 4.0, 0.01) var net_start_scale := 0.25
## Scale reached as it arrives at the drone.
@export_range(0.01, 4.0, 0.01) var net_flight_scale := 0.6
## Scale it opens to around the caught drone.
@export_range(0.05, 6.0, 0.01) var net_catch_scale := 1.2
@export_range(0.01, 3.0, 0.01, "suffix:s") var net_expand_duration := 0.25
## The drone is caught when the net gets this close to it.
@export_range(1.0, 200.0, 1.0, "suffix:px") var capture_radius := 16.0

@export_category("Capture")
## How long the caught drone takes to come down to the ground.
@export_range(0.1, 10.0, 0.05, "suffix:s") var descent_duration := 1.2
## Drone size at the ground, relative to its size when caught.
@export_range(0.1, 1.0, 0.01) var descent_end_scale := 0.75
## Size of the small blast where the drone lands (CaptureBlast.tscn; 1 = a rocket impact).
@export_range(0.1, 3.0, 0.05) var capture_blast_scale := 0.55

@export_category("Animation")
## Plays Active_gun / RESET. Empty = the scene's AnimationPlayer.
@export var gun_animation_player: AnimationPlayer

## Nets fired by this catcher that are still on their way, per drone (instance id).
var _nets_in_flight := {}
var _gun_active := false


func _init() -> void:
	super()  # the AA gun's setup: Air only, Inspector names -> turret properties
	# MG's values (detection 320 px, 220 °/s, 6° aim error).
	detection_range = 320.0
	attack_range = 320.0
	aiming_speed = 220.0
	max_aim_error_degrees = 6.0
	barrel_direction_degrees = -90.0
	fire_rate = 0.8
	recoil_amount = 3.0
	recoil_kick_degrees = 0.0
	# Only drones flying in the lowest sky layer.
	target_layers = ["SkyLevel_1"]
	prioritize_target_layers = false


## Bullet, barrel and muzzle-flash settings of the AA gun / MG mean nothing here.
func _validate_property(property: Dictionary) -> void:
	super(property)
	if property.name in [&"damage", &"bullet_speed", &"recoil_duration", &"recoil_delay", &"barrel_recoil_distance",
			&"bullet_scene", &"spread_degrees", &"muzzle_flash", &"muzzle_flash_duration", &"muzzle_light",
			&"muzzle_light_energy", &"muzzle_smoke", &"shell_ejector", &"remove_bullets_on_destroy"]:
		property.usage = PROPERTY_USAGE_NONE


func _bind_nodes() -> void:
	gun = $Sprite2D_base/Sprite2D_gun
	base = $Sprite2D_base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


## No recoiling barrels.
func _barrel_names() -> Array:
	return []


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	if gun_animation_player == null:
		gun_animation_player = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if firing_point == null:
		firing_point = gun.get_node_or_null("NetLaunchPoint") as Marker2D
	_projectile_speed = net_speed
	_set_gun_active(false)


# --- Targets ---------------------------------------------------------------------------

## The turret's rule (enemy, air, alive) plus: a drone that can still be caught
## (not caught; no net on the way unless it is one of this catcher's).
func _is_valid_target(body: Variant) -> bool:
	if not super(body) or not body.is_in_group(CATCHABLE_GROUP) or not body.has_method("can_be_captured"):
		return false
	var own_net: Object = _own_net_for(body)
	return body.can_be_captured(own_net)


func _own_net_for(drone: Node) -> Object:
	var net: Variant = _nets_in_flight.get(drone.get_instance_id())
	return net if is_instance_valid(net) else null


# --- Firing (a net instead of bullets) -----------------------------------------------

## Aimed (MG rule), target inside attack_range, and no net of ours already on its way.
func _can_fire() -> bool:
	return enabled and target != null and net_scene != null and firing_point != null \
		and _is_aimed() \
		and _target_aim_node.global_position.distance_to(gun.global_position) <= attack_range \
		and _own_net_for(target) == null


func _update_firing(delta: float) -> void:
	super(delta)
	_set_gun_active(target != null)


func _fire() -> void:
	var net := net_scene.instantiate() as Node2D
	net.set("speed", net_speed)
	net.set("start_scale", net_start_scale)
	net.set("flight_scale", net_flight_scale)
	net.set("catch_scale", net_catch_scale)
	net.set("expand_duration", net_expand_duration)
	net.set("capture_radius", capture_radius)
	net.set("descent_duration", descent_duration)
	net.set("descent_end_scale", descent_end_scale)
	net.set("capture_blast_scale", capture_blast_scale)
	var container := projectile_container if projectile_container else get_parent()
	container.add_child(net)
	var from := _muzzle_position()
	if not net.launch(from, target):
		return
	_nets_in_flight[target.get_instance_id()] = net
	net.tree_exiting.connect(_forget_net.bind(target.get_instance_id(), net))
	_track_projectile(net)
	_play_fire_sound()
	_apply_recoil()
	fired.emit(from, (target.global_position - from).normalized())


func _forget_net(drone_id: int, net: Node) -> void:
	if _nets_in_flight.get(drone_id) == net:
		_nets_in_flight.erase(drone_id)


## Nets never get the AA gun's air-layer collision mask (they don't collide).
func _track_projectile(net: Node) -> void:
	_active_projectiles.append(net)
	net.tree_exiting.connect(_forget_projectile.bind(net))


# --- Active_gun ------------------------------------------------------------------------

## Active_gun loops while there is a target; RESET when there is none. Only changes
## with the state, never restarted every frame.
func _set_gun_active(active: bool) -> void:
	if active == _gun_active and (gun_animation_player == null or gun_animation_player.is_playing() == active):
		return
	_gun_active = active
	if gun_animation_player == null:
		return
	if active and gun_animation_player.has_animation(ACTIVE_ANIMATION):
		gun_animation_player.play(ACTIVE_ANIMATION)
	elif not active:
		gun_animation_player.stop()
		if gun_animation_player.has_animation(IDLE_ANIMATION):
			gun_animation_player.play(IDLE_ANIMATION)


func _stop_all_activity() -> void:
	super()
	_set_gun_active(false)

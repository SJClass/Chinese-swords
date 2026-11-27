@tool
extends "res://Scripts/Defenders/Tower/LaserGun/laser_gun.gd"
## Laser Defense Tower: LaserGun's targeting with a rail-gun shot. It finds and turns to
## targets like LaserGun (closest valid target, ground or air) and burns every ground
## enemy LaserGun does, plus the air enemies listed in allowed_target_scenes. Other
## aircraft (jets, bombers, tiltrotor, airdrop, missiles) are never targeted.
##
## Firing cycle (replaces LaserGun's continuous damaging beam):
##   IDLE      no target                   base Idle        gun idle_gun   no beam
##   AIMING    red targeting laser (Laser.tscn, no damage) from the muzzle along the
##             barrel, out to the target's distance, so it sweeps onto the target as
##             the gun turns. Once the gun stays on target for lock_time:
##                                         base ActiveBase  gun aim_gun
##   CHARGING  the laser goes out; the rails charge (blue arcs)
##                                         base ActiveBase  gun rail_fire (frames 3-6)
##   (shot)    at rail_discharge_time (the kick frame, 7): one blue rail flash and
##             muzzle burst (RailgunEffects), rail_damage on the target at once
##   COOLDOWN  the gun vents (frames 8-9) for rail_cooldown, then AIMING again
## A target that dies, leaves range, becomes invalid or is replaced while charging
## cancels the shot; the next target is aimed at with the laser from scratch.
##
## Detection sees both domains (like HeavyArtilleryGunSystem): ground enemy bodies
## (physics layer 1, body_entered, as in LaserGun) and aircraft hurtboxes (layer 3,
## Area2Ds: area_entered, each mapped to its aircraft, the parent in group
## "air_enemy", as in anti_air_craft_gun.gd). Jets and bombers find it as an
## anti-air defender through target_domains.
##
## The laser and the shot end on the first enemy BODY on beam_collision_mask (as in
## LaserGun) when the target is on the ground. An aircraft has no body on any layer
## and flies above the ground units, so then the ray is skipped: laser and shot pass
## over ground units and end on the aircraft's aim point.

enum RailState { IDLE, AIMING, CHARGING, COOLDOWN }

signal rail_state_changed(state: RailState)
## Every rail shot: from the muzzle to where it hit, and what it hit.
signal rail_fired(from: Vector2, to: Vector2, hit: Node2D)

## Physics layer 1: ground enemy bodies.
const GROUND_LAYER := 1 << 0
## Physics layer 3: aircraft hurtboxes (same value as anti_air_craft_gun.gd AIR_LAYER).
const AIR_LAYER := 1 << 2

@export_group("Air Targets")
## Air enemies this tower may shoot (scene file names, as in GameLevels.json); used
## only while target_layers is empty.
## Ground enemies are always valid targets.
@export var allowed_target_scenes: PackedStringArray = [
	"DroneWithGun.tscn",
	"DroneWithRockets.tscn",
	"HelicopterGunship.tscn",
	"SuicideHeavyDrone.tscn",
	"SuicideLightDrone.tscn",
]

@export_group("Targeting Laser")
## The red targeting laser (no damage) shown while aiming and locking.
@export var aim_laser_color := Color(1.0, 0.08, 0.1, 0.85)
@export var aim_laser_core_color := Color(1.0, 0.72, 0.72)
@export_range(1.0, 40.0, 0.5, "suffix:px") var aim_laser_glow_width := 7.0
@export_range(0.5, 10.0, 0.5, "suffix:px") var aim_laser_core_width := 2.0
## The laser must stay on the target this long before the rail shot charges.
@export_range(0.05, 5.0, 0.05, "suffix:s") var lock_time := 0.6
## Gun animation while aiming (red sensor glow).
@export var aim_gun_animation: StringName = &"aim_gun"

@export_group("Rail Shot")
## Damage of one rail shot (hits at once, no projectile).
@export_range(0.0, 2000.0, 0.5) var rail_damage := 45.0
## Gun animation of one shot: charge, kick, vent.
@export var rail_fire_animation: StringName = &"rail_fire"
## Time into rail_fire of the kick frame: the laser is off and the rails charge until
## then, and the shot leaves at that moment.
@export_range(0.0, 5.0, 0.05, "suffix:s") var rail_discharge_time := 0.4
## After the shot: venting time before the targeting laser comes back on.
@export_range(0.0, 10.0, 0.05, "suffix:s") var rail_cooldown := 0.4
## The rail flash (blue).
@export var rail_color := Color(0.25, 0.55, 1.0)
@export_range(1.0, 60.0, 0.5, "suffix:px") var rail_width := 9.0
@export_range(0.02, 1.0, 0.01, "suffix:s") var rail_flash_duration := 0.2

var rail_state := RailState.IDLE
var _state_time := 0.0


func _init() -> void:
	super()
	target_domains = TARGET_GROUND | TARGET_AIR
	# Ground enemies first, then SkyLevel_2, then SkyLevel_1 (allowed_target_scenes is
	# only used when target_layers is empty).
	target_layers = ["Ground", "SkyLevel_2", "SkyLevel_1"]
	prioritize_target_layers = true
	target_priority_tiers = []


## LaserGun's continuous-damage settings don't apply to the rail shot.
func _validate_property(property: Dictionary) -> void:
	super(property)
	if property.name in [&"damage_per_second", &"damage_tick", &"target_switch_delay", &"firing_aim_tolerance_degrees"]:
		property.usage = PROPERTY_USAGE_NONE


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	# Ground bodies (LaserGun's own detection, body_entered) + aircraft hurtboxes
	# (Area2Ds, area_entered).
	detection_area.collision_mask = GROUND_LAYER | AIR_LAYER
	detection_area.area_entered.connect(_on_air_area_entered)
	detection_area.area_exited.connect(_on_air_area_exited)
	_style_aim_laser()
	rail_state = RailState.IDLE


# --- Targets -------------------------------------------------------------------------

func _on_air_area_entered(area: Area2D) -> void:
	var aircraft := _aircraft_of(area)
	if aircraft:
		_on_body_entered(aircraft)


func _on_air_area_exited(area: Area2D) -> void:
	var aircraft := _aircraft_of(area)
	if aircraft:
		_on_body_exited(aircraft)


## The aircraft an air-layer area belongs to (the area itself or a parent in the
## air group), or null.
func _aircraft_of(area: Area2D) -> Node2D:
	var node: Node = area
	while node and node != get_tree().root:
		if node.is_in_group(AIR_ENEMY_GROUP) and node is Node2D:
			return node
		node = node.get_parent()
	return null


## The turret's rules (enemy group, domain, alive); an aircraft must also be one of
## the listed scenes.
func _is_valid_target(body: Variant) -> bool:
	if not super(body):
		return false
	if not (body as Node).is_in_group(AIR_ENEMY_GROUP) or not target_layers.is_empty():
		return true
	return (body as Node).scene_file_path.get_file() in allowed_target_scenes


# --- Firing cycle: replaces LaserGun's continuous beam -----------------------------

func _update_firing(delta: float) -> void:
	_state_time += delta
	var valid := enabled and laser_beam != null and _is_valid_target(target)
	match rail_state:
		RailState.IDLE:
			if valid:
				_set_rail_state(RailState.AIMING)
		RailState.AIMING:
			if not valid:
				_set_rail_state(RailState.IDLE)
				return
			if target != _locked_target:
				# New target (the old one died, left, or a closer one took over).
				_locked_target = target
				_lock_time = 0.0
			_draw_aim_laser()
			_lock_time = _lock_time + delta if _is_aimed() else 0.0
			if _lock_time >= lock_time:
				_set_rail_state(RailState.CHARGING)
		RailState.CHARGING:
			if not valid or target != _locked_target:
				# Lost while charging: no shot, aim again from scratch.
				_set_rail_state(RailState.AIMING if valid else RailState.IDLE)
				return
			if _state_time >= rail_discharge_time:
				_fire_rail()
				_set_rail_state(RailState.COOLDOWN)
		RailState.COOLDOWN:
			if _state_time >= rail_cooldown:
				_set_rail_state(RailState.AIMING if valid else RailState.IDLE)


func _set_rail_state(new_state: RailState) -> void:
	var was_engaged := rail_state == RailState.CHARGING or rail_state == RailState.COOLDOWN
	rail_state = new_state
	_state_time = 0.0
	match new_state:
		RailState.IDLE:
			laser_beam.stop()
			_locked_target = null
			_play(base_animation_player, base_idle_animation)
			_play(gun_animation_player, gun_idle_animation)
			_set_laser_state(LaserState.IDLE)
		RailState.AIMING:
			_lock_time = 0.0
			_play(base_animation_player, base_active_animation)
			_play(gun_animation_player, aim_gun_animation if _has_animation(gun_animation_player, aim_gun_animation) else gun_idle_animation)
			_set_laser_state(LaserState.AIMING)
		RailState.CHARGING:
			laser_beam.stop()
			_play(base_animation_player, base_active_animation)
			_restart(gun_animation_player, rail_fire_animation)
			_set_laser_state(LaserState.FIRING)
		RailState.COOLDOWN:
			laser_beam.stop()
	_is_firing = new_state == RailState.CHARGING or new_state == RailState.COOLDOWN
	if was_engaged and not _is_firing:
		firing_stopped.emit()
	rail_state_changed.emit(new_state)


func _set_laser_state(new_state: LaserState) -> void:
	if laser_state != new_state:
		laser_state = new_state
		laser_state_changed.emit(new_state)


## The red targeting laser: from the muzzle along the barrel, as far as the target
## (or the ground unit in front of it), so it sweeps onto the target as the gun turns.
func _draw_aim_laser() -> void:
	var line := _shot_line()
	var from: Vector2 = line[0]
	var end: Vector2 = line[1]
	var along := from + Vector2.from_angle(_shot_angle()) * from.distance_to(end)
	laser_beam.fire(from, along)


## One rail shot along the line to the target: blue flash, muzzle burst, sound, damage.
func _fire_rail() -> void:
	var line := _shot_line()
	var from: Vector2 = line[0]
	var end: Vector2 = line[1]
	var hit: Node2D = line[2]
	var direction := (end - from).normalized() if end != from else Vector2.from_angle(_shot_angle())
	var container := projectile_container if projectile_container else get_parent()
	RailgunEffects.play_laser(container, from, end, rail_color, rail_width, rail_flash_duration)
	RailgunEffects.play_discharge_burst(container, from, direction, rail_color)
	_play_fire_sound()
	if _is_valid_target(hit) and hit.has_method("take_damage"):
		hit.take_damage(rail_damage, self)
	fired.emit(from, direction)
	rail_fired.emit(from, end, hit)


## [muzzle, end point, body hit] for this frame. Ground target: the first enemy body on
## beam_collision_mask in front of it (as LaserGun's beam). Aircraft: straight to it.
func _shot_line() -> Array:
	# The turret turns the gun sprite after firing each frame; turn it first, so the
	# line starts at this frame's muzzle position, exactly on the barrel tip.
	gun.rotation = _aim_rotation + _kick_rotation
	var from := _muzzle_position()
	var aim: Vector2 = _target_aim_node.global_position if is_instance_valid(_target_aim_node) else target.global_position
	var hit_body: Node2D = target
	var end := aim
	if not target.is_in_group(AIR_ENEMY_GROUP) and beam_collision_mask != 0:
		var query := PhysicsRayQueryParameters2D.create(from, aim + (aim - from).normalized() * 8.0, beam_collision_mask)
		var hit := get_world_2d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and _is_valid_target(hit.collider):
			hit_body = hit.collider
			end = hit.position
	return [from, end, hit_body]


func _style_aim_laser() -> void:
	if laser_beam == null:
		return
	laser_beam.set("beam_color", aim_laser_color)
	laser_beam.set("core_color", aim_laser_core_color)
	laser_beam.set("glow_width", aim_laser_glow_width)
	laser_beam.set("core_width", aim_laser_core_width)
	var glow := laser_beam.get_node_or_null("Glow") as Line2D
	var core := laser_beam.get_node_or_null("Core") as Line2D
	if glow:
		glow.default_color = aim_laser_color
	if core:
		core.default_color = aim_laser_core_color
	for glow_name in ["MuzzleGlow", "ImpactGlow"]:
		var sprite := laser_beam.get_node_or_null(glow_name) as CanvasItem
		if sprite:
			sprite.modulate = Color(aim_laser_color.lightened(0.3), 1.0)
	var light := laser_beam.get_node_or_null("ImpactLight") as PointLight2D
	if light:
		light.color = Color(aim_laser_color, 1.0)


## Called by the turret when it must stop (disabled).
func _stop_firing() -> void:
	if rail_state != RailState.IDLE:
		_set_rail_state(RailState.IDLE)
	_is_firing = false


## Destroyed: the targeting laser is on while aiming too (not only while _is_firing).
func _stop_all_activity() -> void:
	if rail_state != RailState.IDLE and laser_beam:
		_set_rail_state(RailState.IDLE)
	super._stop_all_activity()


func _restart(player: AnimationPlayer, animation: StringName) -> void:
	if player and player.has_animation(animation):
		player.stop()
		player.play(animation)


func _has_animation(player: AnimationPlayer, animation: StringName) -> bool:
	return player != null and player.has_animation(animation)

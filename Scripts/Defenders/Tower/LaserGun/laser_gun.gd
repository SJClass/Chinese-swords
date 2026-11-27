@tool
extends "res://Scripts/Defenders/Tower/MG/mg.gd"
## Laser gun. Detection, target choice (closest valid enemy), range, turning and
## health/destruction are MG's (mg.gd / turret.gd, unchanged). Instead of bullets it
## holds ONE continuous beam (Laser.tscn) on its target and damages it per second.
##
## States (animations only change when the state changes):
##   IDLE    no target                 base Idle        gun idle_gun   no beam
##   AIMING  turning to / locking on   base ActiveBase  gun idle_gun   no beam
##   FIRING  target locked             base ActiveBase  gun ActiveGun  beam + damage
## A target that is destroyed, leaves range, becomes invalid or is replaced ends
## FIRING at once (beam off, gun back to idle_gun); the next target is aimed at and
## locked from scratch before the beam comes back.
##
## Turning uses MG's aiming (rotate_toward at a fixed angular speed, never a snap);
## the Aiming properties below set it: aiming_speed -> MG's rotation_speed_degrees,
## firing_angle_threshold -> MG's max_aim_error_degrees (hidden on this gun so each
## setting appears once).

enum LaserState { IDLE, AIMING, FIRING }

signal laser_state_changed(state: LaserState)

@export_group("Aiming")
## How fast the gun turns to follow a target and to swing to the next one, in degrees
## per second (45 very slow, 180 normal, 720 almost instant).
@export_range(1.0, 1080.0, 1.0, "suffix:°/s") var aiming_speed := 180.0:
	set(value):
		aiming_speed = value
		rotation_speed_degrees = value
## The beam only starts once the gun points within this angle of the target.
@export_range(0.5, 45.0, 0.5, "suffix:°") var firing_angle_threshold := 5.0:
	set(value):
		firing_angle_threshold = value
		max_aim_error_degrees = value
## How long the gun must stay aligned with a new target before the beam starts.
@export_range(0.0, 2.0, 0.05, "suffix:s") var target_switch_delay := 0.1
## Once firing, the beam keeps going while the aim stays within this angle (the gun
## keeps turning after a moving target); beyond it the beam stops and the gun re-aims.
## Kept at least firing_angle_threshold.
@export_range(0.5, 45.0, 0.5, "suffix:°") var firing_aim_tolerance_degrees := 10.0

@export_group("Laser")
## The beam (Laser.tscn instance in this scene).
@export var laser_beam: Node2D
## Damage dealt per second while the beam is on a target.
@export_range(0.0, 1000.0, 0.5, "suffix:/s") var damage_per_second := 15.0
## The per-second damage is handed out in steps this long (time-based, so the total
## doesn't depend on the frame rate, and enemies aren't hit every single frame).
@export_range(0.02, 0.5, 0.01, "suffix:s") var damage_tick := 0.1
## Physics layers the beam ray stops at (1 = enemy bodies).
@export_flags_2d_physics var beam_collision_mask := 1
## Quiet loop while the beam is on (the crack each time it starts is the turret's
## fire_sound_effect). Empty = silent.
@export var beam_hum_sound: AudioStream
@export_range(-40.0, 6.0, 0.5, "suffix:dB") var beam_hum_volume_db := -12.0

@export_group("Animations")
## Plays the base animations (Idle / ActiveBase).
@export var base_animation_player: AnimationPlayer
## Plays the gun animations (idle_gun / ActiveGun) at the same time as the base ones.
@export var gun_animation_player: AnimationPlayer
@export var base_idle_animation: StringName = &"Idle"
@export var base_active_animation: StringName = &"ActiveBase"
## "idleGun" is used too if the scene names it that way.
@export var gun_idle_animation: StringName = &"idle_gun"
@export var gun_active_animation: StringName = &"ActiveGun"

var laser_state := LaserState.IDLE
## Tagged on the damage so enemies treat the beam as defender fire.
var shooter_group: StringName = DEFENDER_GROUP

## The target being locked / fired at (a different target means locking again).
var _locked_target: Node2D
var _lock_time := 0.0
var _damage_time := 0.0
var _hum_player: AudioStreamPlayer2D


func _init() -> void:
	# Infantry and light vehicles first, then every other ground enemy.
	target_priority_tiers = [LIGHT_TARGETS, PackedStringArray(["*"])]
	# Defaults go to MG's aiming too (scene values arrive through the setters).
	rotation_speed_degrees = aiming_speed
	max_aim_error_degrees = firing_angle_threshold


## MG's own aiming properties are driven by aiming_speed / firing_angle_threshold here.
func _validate_property(property: Dictionary) -> void:
	if property.name in [&"rotation_speed_degrees", &"max_aim_error_degrees"]:
		property.usage = PROPERTY_USAGE_NONE


func _bind_nodes() -> void:
	gun = $Sprite2D_Base/Sprite2D_Gun
	base = $Sprite2D_Base
	detection_area = $DetectionArea
	hurtbox_shape = $CollisionShape2D


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	# The beam arrives instantly: aim straight at the target, never ahead of it
	# (MG's lead aiming would use projectile_speed, which means nothing for a laser).
	_projectile_speed = 0.0
	if gun_animation_player and not gun_animation_player.has_animation(gun_idle_animation) \
			and gun_animation_player.has_animation(&"idleGun"):
		gun_animation_player.play(&"idleGun")
		gun_idle_animation = &"idleGun"
	if laser_beam == null:
		push_warning("%s: no laser_beam assigned; the laser can't fire." % name)
	if beam_hum_sound:
		_hum_player = AudioStreamPlayer2D.new()
		_hum_player.name = "BeamHum"
		# The hum is written as a seamless loop: loop the whole of it.
		if beam_hum_sound is AudioStreamWAV and beam_hum_sound.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			beam_hum_sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
			beam_hum_sound.loop_begin = 0
			beam_hum_sound.loop_end = int(beam_hum_sound.get_length() * beam_hum_sound.mix_rate)
		_hum_player.stream = beam_hum_sound
		_hum_player.volume_db = beam_hum_volume_db
		_hum_player.max_distance = 2000.0
		_hum_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
		add_child(_hum_player)
	_enter_state(LaserState.IDLE)


# --- Firing: replaces the turret's bullet loop ------------------------------------

func _update_firing(delta: float) -> void:
	var next := _next_state(delta)
	if next != laser_state:
		_enter_state(next)
	if laser_state == LaserState.FIRING:
		_update_beam(delta)


func _next_state(delta: float) -> LaserState:
	if not enabled or laser_beam == null or not _is_valid_target(target):
		_locked_target = null
		return LaserState.IDLE
	if target != _locked_target:
		# New target (the old one died, left, or a closer one took over): lock again.
		_locked_target = target
		_lock_time = 0.0
		return LaserState.AIMING
	if laser_state == LaserState.FIRING:
		var tolerance := maxf(firing_aim_tolerance_degrees, firing_angle_threshold)
		return LaserState.FIRING if _aim_error() <= deg_to_rad(tolerance) else LaserState.AIMING
	_lock_time = _lock_time + delta if _is_aimed() else 0.0
	return LaserState.FIRING if _lock_time >= target_switch_delay else LaserState.AIMING


func _enter_state(new_state: LaserState) -> void:
	var was_firing := laser_state == LaserState.FIRING
	laser_state = new_state
	match new_state:
		LaserState.IDLE:
			_play(base_animation_player, base_idle_animation)
			_play(gun_animation_player, gun_idle_animation)
		LaserState.AIMING:
			_play(base_animation_player, base_active_animation)
			_play(gun_animation_player, gun_idle_animation)
		LaserState.FIRING:
			_play(base_animation_player, base_active_animation)
			_play(gun_animation_player, gun_active_animation)
	if new_state == LaserState.FIRING:
		_is_firing = true
		_damage_time = 0.0
		if not was_firing:
			_play_fire_sound()
			if _hum_player and not _hum_player.playing:
				_hum_player.play()
	elif was_firing:
		_is_firing = false
		if _hum_player:
			_hum_player.stop()
		if laser_beam:
			laser_beam.stop()
		firing_stopped.emit()
	laser_state_changed.emit(new_state)


## Called by the turret when it must stop (disabled, destroyed).
func _stop_firing() -> void:
	if laser_state != LaserState.IDLE:
		_enter_state(LaserState.IDLE)
	_is_firing = false


## Beam from the muzzle along the aim to the first enemy body it meets (normally the
## target itself), damage on that body, every physics frame.
func _update_beam(delta: float) -> void:
	# The turret turns the gun sprite after firing each frame; turn it first, so the
	# beam starts at this frame's muzzle position, exactly on the barrel tip.
	gun.rotation = _aim_rotation + _kick_rotation
	var from := _muzzle_position()
	var aim: Vector2 = _target_aim_node.global_position if is_instance_valid(_target_aim_node) else target.global_position
	var hit_body: Node2D = target
	var end := aim
	var query := PhysicsRayQueryParameters2D.create(from, aim + (aim - from).normalized() * 8.0, beam_collision_mask)
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and _is_valid_target(hit.collider):
		hit_body = hit.collider
		end = hit.position
	laser_beam.fire(from, end)
	_damage_time += delta
	while _damage_time >= damage_tick:
		_damage_time -= damage_tick
		if _is_valid_target(hit_body) and hit_body.has_method("take_damage"):
			hit_body.take_damage(damage_per_second * damage_tick, self)
	# Destroyed by this tick: the beam goes out now, not a frame later.
	if not _is_valid_target(target):
		_enter_state(LaserState.IDLE)


## Starts an animation only if it isn't already the one playing.
func _play(player: AnimationPlayer, animation: StringName) -> void:
	if player == null or not player.has_animation(animation):
		return
	if player.current_animation != animation or not player.is_playing():
		player.play(animation)

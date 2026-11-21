extends Node2D
## One paratrooper under canopy (AirDropParachute.tscn), dropped by AirDropFlight into
## WarSky/SkyLevel_3. Seen from above: the canopy opens, drifts down to its landing
## point and collapses once the soldier is on the ground.
##
## drop() starts the sequence (AnimationPlayer, names as in the scene):
##   Paratroop_jump  at the release point, just behind the aircraft (it keeps a little
##                   of the aircraft's speed while the canopy opens)
##   Paratroop_fly   (starts when the jump ends) glides slowly to the landing point,
##                   swinging under the canopy like a pendulum (two out-of-step swings,
##                   so it never looks mechanical): the canopy tilts with the swing and
##                   drifts side to side and a little back and forth, and "breathes"
##                   as it fills; the swing builds up after opening and settles just
##                   before touch-down
##   Paratroop_down  at the landing point, right after the soldier has been added to
##                   WarGround (soldier_scene, facing the enemies' direction of travel)
## then it removes itself. The soldier is reported to WarGround like any other enemy
## (enemy_spawned, not planned), so the level counts it and waits for it.

signal landed(soldier: Node2D)

const JUMP_ANIMATION := &"Paratroop_jump"
const FLY_ANIMATION := &"Paratroop_fly"
const DOWN_ANIMATION := &"Paratroop_down"

## Drift speed under canopy (px/s); the fly time follows from the distance.
@export_range(10.0, 600.0, 1.0, "suffix:px/s") var glide_speed := 65.0
@export_range(0.3, 20.0, 0.1, "suffix:s") var min_glide_time := 4.0
@export_range(0.3, 20.0, 0.1, "suffix:s") var max_glide_time := 8.0
## Swing under the canopy: how far it drifts sideways (screen px) and tilts, and how
## long one full swing takes.
@export_range(0.0, 200.0, 0.5, "suffix:px") var sway_pixels := 14.0
@export_range(0.0, 45.0, 0.5, "suffix:°") var sway_degrees := 16.0
@export_range(0.5, 10.0, 0.1, "suffix:s") var sway_period := 2.2
## How much the canopy swells and relaxes as it fills with air.
@export_range(0.0, 0.3, 0.005) var canopy_breathing := 0.05
## Size of the canopy on screen (its sheet frames are large).
@export_range(0.05, 2.0, 0.01) var canopy_scale := 0.35
## Share of the aircraft's speed kept while the canopy opens.
@export_range(0.0, 1.0, 0.01) var jump_carry := 0.35

@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")

var landing_point := Vector2.ZERO
var soldier_scene: PackedScene
var war_ground: Node2D
## Direction the soldier faces once down (degrees, as WarGround spawns enemies).
var soldier_facing_degrees := 90.0

var _carry := Vector2.ZERO
var _phase := &""
var _glide_from := Vector2.ZERO
var _glide_time := 1.0
var _glide_age := 0.0
var _sway_phase := 0.0


func _ready() -> void:
	set_physics_process(false)
	animation_player.animation_finished.connect(_on_animation_finished)


## Starts the drop at the current position, heading for `land_at` (global), where a
## `scene` soldier is added to `ground`. `carry` is the aircraft's velocity.
func drop(land_at: Vector2, scene: PackedScene, ground: Node2D, carry := Vector2.ZERO, facing_degrees := 90.0) -> void:
	landing_point = land_at
	soldier_scene = scene
	war_ground = ground
	_carry = carry * jump_carry
	soldier_facing_degrees = facing_degrees
	_sway_phase = randf() * TAU
	scale = Vector2.ONE * canopy_scale
	_phase = JUMP_ANIMATION
	animation_player.play(JUMP_ANIMATION)
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	match _phase:
		JUMP_ANIMATION:
			# Still carried along a little by the aircraft while the canopy opens.
			global_position += _carry * delta
			_carry = _carry.move_toward(Vector2.ZERO, _carry.length() * 2.0 * delta + 1.0)
		FLY_ANIMATION:
			_glide_age += delta
			var t := clampf(_glide_age / _glide_time, 0.0, 1.0)
			# A steady descent that slows a little for touch-down.
			var eased := lerpf(t, 1.0 - (1.0 - t) * (1.0 - t), 0.5)
			var path := landing_point - _glide_from
			var along := path.normalized() if path.length() > 1.0 else Vector2.DOWN
			var side := along.orthogonal()
			var sway := _sway(t)
			var w := TAU / maxf(sway_period, 0.1)
			# Pendulum: sideways with the swing, a small dip back and forth twice a swing.
			var offset := side * sway * sway_pixels + along * cos(_glide_age * w * 2.0 + _sway_phase) * absf(sway) * sway_pixels * 0.15
			global_position = _glide_from.lerp(landing_point, eased) + offset
			if sprite:
				sprite.rotation = deg_to_rad(sway_degrees) * sway
				var breath := sin(_glide_age * 3.3 + _sway_phase) * canopy_breathing
				sprite.scale = Vector2(1.0 + breath, 1.0 - breath * 0.7)
			if t >= 1.0:
				_land()


## Swing at glide progress `t` (-1..1): a main swing with a faster, smaller one out of
## step with it; it builds up over the first second under canopy and settles over the
## last fifth of the descent.
func _sway(t: float) -> float:
	var w := TAU / maxf(sway_period, 0.1)
	var swing := sin(_glide_age * w + _sway_phase) * 0.78 + sin(_glide_age * w * 2.3 + _sway_phase * 1.7) * 0.22
	var build := smoothstep(0.0, 1.0, _glide_age)
	var settle := 1.0 - smoothstep(0.8, 1.0, t) * 0.85
	return swing * build * settle


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == JUMP_ANIMATION and _phase == JUMP_ANIMATION:
		_start_glide()
	elif anim_name == DOWN_ANIMATION and _phase == DOWN_ANIMATION:
		queue_free()


func _start_glide() -> void:
	_phase = FLY_ANIMATION
	_glide_from = global_position
	_glide_age = 0.0
	_glide_time = clampf(_glide_from.distance_to(landing_point) / maxf(glide_speed, 1.0), min_glide_time, max_glide_time)
	animation_player.play(FLY_ANIMATION)


## On the ground: the soldier first, then the canopy collapses.
func _land() -> void:
	_phase = DOWN_ANIMATION
	set_physics_process(false)
	global_position = landing_point
	if sprite:
		sprite.rotation = 0.0
		sprite.scale = Vector2.ONE
	var soldier := _spawn_soldier()
	landed.emit(soldier)
	animation_player.play(DOWN_ANIMATION)


func _spawn_soldier() -> Node2D:
	if soldier_scene == null or not is_instance_valid(war_ground):
		return null
	var soldier := soldier_scene.instantiate() as Node2D
	soldier.rotation_degrees = soldier_facing_degrees
	soldier.position = war_ground.to_local(landing_point)
	# CapturedArea: when it dies, nearby defenders take back the ground it captured.
	soldier.set_meta(&"air_dropped", true)
	war_ground.add_child(soldier)
	# Counted like any other enemy (an extra one, outside the spawn plan).
	if war_ground.has_signal("enemy_spawned"):
		war_ground.emit_signal("enemy_spawned", soldier, false)
	return soldier

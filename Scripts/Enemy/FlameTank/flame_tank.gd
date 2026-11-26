extends "res://Scripts/Enemy/Tank-Heavy/tank_heavy_vehicle.gd"
## Flame tank: a heavy, short-range tank with a flame projector on its turret.
## Reuses the heavy tank's behaviour (stops to fight, slow full-circle turret, aim
## lock, cooldown); only the weapon differs:
##  - FIRING lasts `flame_duration` seconds: a flame stream (FiringPoint/FlameStream, a
##    flickering 4-frame sheet) grows out to the target while the turret keeps
##    tracking it;
##  - every `flame_tick` seconds every defender inside the stream's cone and reach
##    takes `damage` * flame_tick (`damage` is damage per second, so GameLevels.json's
##    firingDamage sets it);
##  - once the stream reaches its end it leaves a burning patch there (burn_patch.gd)
##    that keeps damaging defenders and blocks building on it for `burn_duration`.
##
##   MOVING --defender found--> AIMING --aim held--> FIRING (flame) --burst over-->
##   COOLDOWN --target still valid / new one--> AIMING, --none left--> MOVING

const BurnPatch := preload("res://Scripts/Enemy/FlameTank/burn_patch.gd")
const BURN_PATCH_TEXTURE := preload("res://assets/Enemy/FlameTank/flame_tank_burn_patch_sheet.png")

@export_category("Flame Tank")
## Seconds the flame burns in one burst.
@export_range(0.2, 10.0, 0.1, "suffix:s") var flame_duration := 2.0
## Width of the flame cone; defenders inside it and the stream's reach are hit.
@export_range(1.0, 120.0, 1.0, "suffix:°") var flame_cone_angle := 30.0
## Damage is applied in steps this long (damage * flame_tick each step).
@export_range(0.05, 1.0, 0.05, "suffix:s") var flame_tick := 0.25
## How fast the stream grows out to its full reach.
@export_range(50.0, 2000.0, 10.0, "suffix:px/s") var flame_growth_speed := 420.0
## Flame sheet frames per second.
@export_range(1.0, 30.0, 1.0) var flame_frames_per_second := 14.0
@export_group("Burning Patch")
@export var burn_patch_enabled := true
@export_range(8.0, 200.0, 1.0, "suffix:px") var burn_radius := 40.0
@export_range(0.5, 30.0, 0.5, "suffix:s") var burn_duration := 6.0
@export_range(0.0, 200.0, 0.5, "suffix:/s") var burn_damage_per_second := 8.0
@export var burn_texture: Texture2D = BURN_PATCH_TEXTURE

@onready var flame_stream: Sprite2D = get_node_or_null("Sprite2D_Gun/FiringPoint/FlameStream") as Sprite2D
@onready var flame_smoke: CPUParticles2D = get_node_or_null("Sprite2D_Gun/FiringPoint/FlameSmoke") as CPUParticles2D
@onready var flame_light: PointLight2D = get_node_or_null("Sprite2D_Gun/FiringPoint/FlameLight") as PointLight2D

var _flame_left := 0.0
var _flame_tick_left := 0.0
var _flame_reach := 0.0
var _flame_frame_time := 0.0
var _patch_dropped := false


## No separate barrel: the projector is part of the turret texture.
func _find_barrel() -> Sprite2D:
	return null


func _initialize_vehicle() -> void:
	super._initialize_vehicle()
	_show_flame(false)


func _apply_recoil() -> void:
	pass


# --- Combat ------------------------------------------------------------------

func _update_combat(delta: float) -> void:
	if heavy_state != HeavyState.FIRING:
		super._update_combat(delta)
		return
	_update_target()
	if target:
		_aim_at_target(delta)
	_update_flame(delta)


## Starts a flame burst instead of firing a projectile.
func _fire_sequence() -> void:
	if not _is_target_valid(target):
		_start_aiming()
		return
	_set_heavy_state(HeavyState.FIRING)
	_flame_left = flame_duration
	_flame_tick_left = flame_tick * 0.5
	_flame_reach = 0.0
	_patch_dropped = false
	_show_flame(true)
	if enable_fire_audio:
		BattleAudio.play(fire_sound_effect, self, firing_point.global_position, fire_volume_db)
	fired.emit(firing_point.global_position, _flame_direction())


func _update_flame(delta: float) -> void:
	var full := _flame_full_length()
	_flame_reach = move_toward(_flame_reach, full, flame_growth_speed * delta)
	_draw_flame(delta)

	_flame_tick_left -= delta
	while _flame_tick_left <= 0.0:
		_flame_tick_left += flame_tick
		_burn_cone(damage * flame_tick)

	if burn_patch_enabled and not _patch_dropped and _flame_reach >= full - 1.0:
		_patch_dropped = true
		_drop_burn_patch(firing_point.global_position + _flame_direction() * _flame_reach)

	_flame_left -= delta
	if _flame_left <= 0.0:
		_show_flame(false)
		_start_cooldown()


## To the target (a little past its centre), never beyond the firing range.
func _flame_full_length() -> float:
	var reach := firing_range
	if _is_valid_target(target):
		reach = firing_point.global_position.distance_to(_target_point(target)) + 10.0
	return clampf(reach, 24.0, firing_range)


func _flame_direction() -> Vector2:
	return Vector2.from_angle(gun.global_rotation - PI * 0.5)


## Every defender inside the cone and the stream's current reach.
func _burn_cone(amount: float) -> void:
	if amount <= 0.0:
		return
	var origin := firing_point.global_position
	var direction := _flame_direction()
	var half := deg_to_rad(flame_cone_angle) * 0.5
	for node in get_tree().get_nodes_in_group(DEFENDER_GROUP):
		if not is_instance_valid(node) or node.is_in_group(ENEMY_GROUP) or not node is Node2D:
			continue
		if node.has_method("is_alive") and not node.is_alive():
			continue
		var to_node := _target_point(node) - origin
		var dist := to_node.length()
		if dist > _flame_reach + 16.0:
			continue
		# Close defenders count even when slightly off-axis (the jet has width).
		if dist > 24.0 and absf(direction.angle_to(to_node)) > half:
			continue
		if node.has_method("take_damage"):
			node.take_damage(amount, self)


func _drop_burn_patch(at: Vector2) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var patch := BurnPatch.new()
	patch.name = "BurnPatch"
	patch.radius = burn_radius
	patch.duration = burn_duration
	patch.damage_per_second = burn_damage_per_second
	patch.texture = burn_texture
	patch.source = self
	parent.add_child(patch)
	patch.global_position = at
	# On the ground: just above the track marks, under every unit.
	var marks := parent.get_node_or_null("GroundMarks")
	if marks:
		parent.move_child(patch, marks.get_index() + 1)


# --- Flame visuals ---------------------------------------------------------

func _show_flame(on: bool) -> void:
	if flame_stream:
		flame_stream.visible = on
		if on:
			_draw_flame(0.0)
	if flame_smoke:
		flame_smoke.emitting = on
	if flame_light:
		flame_light.visible = on


## Stretches the stream sprite (base at FiringPoint, pointing up) to the current reach
## and flickers it.
func _draw_flame(delta: float) -> void:
	if flame_stream == null or flame_stream.texture == null:
		return
	_flame_frame_time += delta
	if _flame_frame_time >= 1.0 / flame_frames_per_second:
		_flame_frame_time = 0.0
		flame_stream.frame = (flame_stream.frame + 1 + randi() % 2) % maxi(flame_stream.hframes, 1)
	var texture_length := float(flame_stream.texture.get_height())
	var parent_scale := absf(firing_point.global_transform.get_scale().y)
	var length := maxf(_flame_reach, 4.0) / maxf(texture_length * parent_scale, 0.001)
	var width := clampf(length * 1.6, 0.24, 0.42) * randf_range(0.9, 1.1)
	flame_stream.scale = Vector2(width, length)
	if flame_light:
		flame_light.energy = randf_range(0.8, 1.1)
		flame_light.position = Vector2(0, -_flame_reach * 0.5 / maxf(parent_scale, 0.001))


# --- Death -----------------------------------------------------------------

func _destroy_vehicle() -> void:
	if life_state != LifeState.ALIVE:
		return
	_show_flame(false)
	super._destroy_vehicle()

extends "res://Scripts/Enemy/Tank-InfantryFightingVehicle/tank_infantry_fighting_vehicle.gd"
## Armored personnel carrier (ArmoredPersonnelCarrier.tscn): the infantry fighting
## vehicle (tank_infantry_fighting_vehicle.gd) with its own art, plus troops on board.
## Movement, obstacle stops, targeting, turret aiming, firing (its shells, damage and
## range), health, damage rules and destruction are all the IFV's; only this differs:
##   - Sprite2D_vehicle is the hull; AnimationPlayer_vehicle plays MovementForward
##     while it actually moves and is paused when it stops (the IFV's movement
##     animation handling, on these names).
##   - Sprite2D_Gun (on the hull) is the turret; AnimationPlayer_gun plays "firing"
##     from its start on every shot (its muzzle flash is the shot), no recoil and no
##     separate muzzle flash; between bursts the gun rests on a frame without flash.
##   - Troops: once its health falls below deploy_health_percent, 5..8 soldiers (a
##     mix of Soldier and SoldierWithRocket) climb out of the rear, one after another,
##     onto free spots behind it (clear of the APC, defenders and other units where
##     possible), facing its direction of travel. They are added to WarGround and
##     reported like any other enemy, then follow their own behaviour. Once per APC
##     (deploy_once); a hit that destroys it from above the threshold still lets the
##     troops bail out.

## The troops are getting out (`count` soldiers); each one is reported by soldier_deployed.
signal troops_deployed(count: int)
signal soldier_deployed(soldier: Node2D)

const SOLDIER_SCENES: Array[PackedScene] = [
	preload("res://scenes/Enemy/Soldier/Soldier.tscn"),
	preload("res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn"),
]

@export_category("Gun Animation")
@export var gun_firing_animation: StringName = &"firing"
## Gun frame shown while it isn't firing (one without muzzle flash).
@export_range(0, 64, 1) var gun_rest_frame := 12

@export_category("Troops")
## The troops deploy once health falls below this share of max_health.
@export_range(0.0, 100.0, 1.0, "suffix:%") var deploy_health_percent := 40.0
@export_range(1, 20, 1) var min_soldiers := 5
@export_range(1, 20, 1) var max_soldiers := 8
## Deploy only once per APC (off: every time health drops below the threshold again
## after being above it, which only matters if something heals it).
@export var deploy_once := true
## Delay between soldiers leaving the rear door.
@export_range(0.0, 2.0, 0.01, "suffix:s") var deploy_interval := 0.15
## Space between deployed soldiers, and the room kept free around each.
@export_range(16.0, 200.0, 1.0, "suffix:px") var soldier_spacing := 34.0

var _deployed := false
var gun_animation_player: AnimationPlayer


func _init() -> void:
	movement_animation = &"MovementForward"
	muzzle_flash_enabled = false
	recoil_enabled = false
	# Path check in the APC's own (unscaled) units, sized to its hull.
	obstacle_detection_distance = 90.0
	obstacle_detection_width = 190.0
	hull_front_offset = 150.0


func _find_base_sprite() -> Sprite2D:
	return get_node_or_null("Sprite2D_vehicle") as Sprite2D


func _find_gun() -> Sprite2D:
	return find_child("Sprite2D_Gun", true, false) as Sprite2D


func _find_animation_player() -> AnimationPlayer:
	return get_node_or_null("AnimationPlayer_vehicle") as AnimationPlayer


func _ready() -> void:
	gun_animation_player = gun.find_child("AnimationPlayer_gun", false, false) as AnimationPlayer
	gun.frame = gun_rest_frame
	if health_bar and health_bar.size.y > health_bar.size.x:
		health_bar.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP  # vertical on the hull = left-to-right on screen
	super._ready()


## firing_range is in world pixels; the detection circle lives in this (scaled) node.
func _apply_firing_range() -> void:
	var shape_node := get_node_or_null("DetectionArea/CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		circle = CircleShape2D.new()
		shape_node.shape = circle
	circle.radius = firing_range / maxf(absf(scale.x), 0.001)


# --- Gun animation -----------------------------------------------------------------

## The IFV's shot (shell, sound, signal), shown by the gun's firing animation.
func _fire() -> void:
	super._fire()
	if gun_animation_player and gun_animation_player.has_animation(gun_firing_animation):
		gun_animation_player.play(gun_firing_animation)
		gun_animation_player.seek(0.0, true)


func _stop_firing() -> void:
	super._stop_firing()
	_rest_gun()


func _rest_gun() -> void:
	if gun_animation_player:
		gun_animation_player.stop()
	gun.frame = gun_rest_frame


# --- Troops ------------------------------------------------------------------------

func _take_damage(amount: float, source: Node) -> void:
	var was_above := current_health >= max_health * deploy_health_percent / 100.0
	super._take_damage(amount, source)
	if current_health < max_health * deploy_health_percent / 100.0:
		if was_above and not (deploy_once and _deployed):
			deploy_troops()


## Puts 5..8 mixed soldiers on free spots behind the APC, one after another.
func deploy_troops() -> void:
	_deployed = true
	var count := randi_range(mini(min_soldiers, max_soldiers), maxi(min_soldiers, max_soldiers))
	var scenes: Array[PackedScene] = []
	for i in count:
		scenes.append(SOLDIER_SCENES[i % SOLDIER_SCENES.size()])  # both kinds
	scenes.shuffle()
	var spots := _deploy_spots(count)
	var ground := get_parent() as Node2D
	var facing := global_rotation
	var door := _rear_point(0.0)
	troops_deployed.emit(spots.size())
	for i in spots.size():
		if i == 0:
			# Deferred: the hit that triggers this arrives inside a physics callback (a
			# bullet's collision), where a new body can't set up its shapes yet.
			_spawn_soldier.call_deferred(scenes[i], spots[i], facing, ground, door)
		else:
			# Paused with the game; the APC's wreck outlasts the last one.
			get_tree().create_timer(i * deploy_interval, false, true).timeout.connect(
				_spawn_soldier.bind(scenes[i], spots[i], facing, ground, door))


## A point `extra` px behind the rear of the hull (global).
func _rear_point(extra: float) -> Vector2:
	var back := -_forward()
	var rear := _hull_half_length()
	return global_position + back * (rear + extra)


## Half the hull's length along the direction of travel (global px).
func _hull_half_length() -> float:
	var rect := collision_shape.shape as RectangleShape2D
	if rect == null:
		return 40.0
	# The shape is offset forward a little in the scene: measure from the centre.
	var offset := -collision_shape.position.y * absf(scale.y)
	return rect.size.y * 0.5 * absf(scale.y) - offset


## Free spots behind the APC in rows of three (centre, then sides), nearest first;
## any that are taken are skipped. If there aren't enough free spots, the remaining
## soldiers still get spots behind it (overlap only as a last resort).
func _deploy_spots(count: int) -> Array[Vector2]:
	var back := -_forward()
	var across := back.orthogonal()
	var candidates: Array[Vector2] = []
	for row in 6:
		for column in [0, -1, 1, -2, 2]:
			candidates.append(_rear_point(soldier_spacing * (0.9 + row)) + across * soldier_spacing * column)
	var spots: Array[Vector2] = []
	for spot in candidates:
		if spots.size() >= count:
			break
		if _is_free_spot(spot, spots):
			spots.append(spot)
	for spot in candidates:
		if spots.size() >= count:
			break
		if spot not in spots and _bounds_contain(spot):
			spots.append(spot)
	return spots


func _bounds_contain(point: Vector2) -> bool:
	return not _bounds.has_area() or _bounds.has_point(point)


## On the battlefield, clear of the other spots, of units (layer 1, the APC itself
## included) and of defenders (layer 2).
func _is_free_spot(point: Vector2, taken: Array[Vector2]) -> bool:
	if not _bounds_contain(point):
		return false
	for other in taken:
		if other.distance_to(point) < soldier_spacing * 0.9:
			return false
	var circle := CircleShape2D.new()
	circle.radius = soldier_spacing * 0.45
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1 | 2
	query.collide_with_areas = true
	query.collide_with_bodies = true
	for result in get_world_2d().direct_space_state.intersect_shape(query, 4):
		var collider := result.collider as CollisionObject2D
		if collider and collider.collision_layer & (1 | 2) != 0:
			return false
	return true


## One soldier: out of the rear door, a quick step to its spot, then on its own. Added
## to WarGround and reported like any other enemy (an extra one, outside the plan).
func _spawn_soldier(scene: PackedScene, spot: Vector2, facing: float, ground: Node2D, door: Vector2) -> void:
	if not is_instance_valid(ground) or not ground.is_inside_tree():
		return
	var soldier := scene.instantiate() as Node2D
	soldier.rotation = facing - ground.global_rotation
	soldier.position = ground.to_local(door)
	ground.add_child(soldier)
	if ground.has_signal("enemy_spawned"):
		ground.emit_signal("enemy_spawned", soldier, false)
	var step := soldier.create_tween()
	step.tween_property(soldier, "global_position", spot, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	soldier_deployed.emit(soldier)

extends Node2D
## One vehicle being lowered by a HeavyLiftTiltrotor (created by it in WarSky's
## SkyLevel_3, under the aircraft). Seen from above: the vehicle hangs under the
## hovering aircraft, a little larger (closer to the camera), and comes down onto its
## landing point, shrinking to its ground size while its shadow closes in on it; it
## settles with a small bounce, then the real vehicle is added to WarGround.
##
## lower() starts the sequence; `landed` is emitted once it is over (the vehicle is on
## the ground and in play), and the node removes itself. The vehicle shown while it
## comes down is a copy of the scene with its scripts and collisions removed, so
## nothing targets, hits or counts it before it lands.

signal landed(vehicle: Node2D)

## Time from release to touch-down.
@export_range(0.3, 15.0, 0.1, "suffix:s") var lower_time := 2.6
## Size of the vehicle while it hangs under the aircraft (1 = on the ground).
@export_range(1.0, 2.0, 0.01) var hang_scale := 1.2
## The settle at touch-down: how far it squashes and how long it takes.
@export_range(0.0, 0.3, 0.01) var settle_squash := 0.06
@export_range(0.05, 2.0, 0.05, "suffix:s") var settle_time := 0.35
## The vehicle's shadow while it comes down.
@export var shadow_color := Color(0, 0, 0, 0.3)

var vehicle_scene: PackedScene
var landing_point := Vector2.ZERO
var war_ground: Node2D
var vehicle_facing_degrees := 90.0

var _preview: Node2D
var _shadow: Node2D
var _from := Vector2.ZERO
var _shadow_from := Vector2.ZERO
var _base_scale := Vector2.ONE


## Starts lowering a `scene` vehicle from `from` (under the aircraft) onto `land_at`
## (both global), where it is added to `ground` facing `facing_degrees`.
## `height_offset` is where the aircraft's shadow falls from it (its height).
func lower(scene: PackedScene, from: Vector2, land_at: Vector2, ground: Node2D, facing_degrees: float, height_offset: Vector2) -> void:
	vehicle_scene = scene
	landing_point = land_at
	war_ground = ground
	vehicle_facing_degrees = facing_degrees
	_from = from
	_shadow_from = height_offset
	global_position = from
	_shadow = _make_preview(scene)
	_shadow.modulate = shadow_color
	add_child(_shadow)
	_preview = _make_preview(scene)
	add_child(_preview)
	_base_scale = _preview.scale
	for copy in [_shadow, _preview]:
		copy.global_rotation_degrees = facing_degrees
	_apply_descent(0.0)
	var descent := create_tween()
	descent.tween_method(_apply_descent, 0.0, 1.0, lower_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	descent.tween_callback(_touch_down)


## `t` 0 (hanging) .. 1 (on the ground).
func _apply_descent(t: float) -> void:
	global_position = _from.lerp(landing_point, t)
	_preview.scale = _base_scale * lerpf(hang_scale, 1.0, t)
	_shadow.scale = _base_scale
	_shadow.position = _shadow_from * (1.0 - t) + Vector2(2.0, 3.0) * t


func _touch_down() -> void:
	global_position = landing_point
	_shadow.hide()
	var settle := create_tween()
	settle.tween_property(_preview, "scale", _base_scale * Vector2(1.0 + settle_squash, 1.0 - settle_squash), settle_time * 0.4)
	settle.tween_property(_preview, "scale", _base_scale, settle_time * 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	settle.tween_callback(_finish)


## The real vehicle replaces the copy, counted like any other enemy (an extra one,
## outside the spawn plan).
func _finish() -> void:
	var vehicle: Node2D = null
	if vehicle_scene and is_instance_valid(war_ground):
		vehicle = vehicle_scene.instantiate() as Node2D
		vehicle.rotation_degrees = vehicle_facing_degrees
		# Something may have moved onto the landing point while it came down: set the
		# vehicle on the nearest free tile instead of on top of it.
		var spot: Variant = landing_point
		if war_ground.has_method("find_free_spot_near"):
			var free: Variant = war_ground.call("find_free_spot_near", landing_point, 48.0, 3)
			if free != null:
				spot = free
		vehicle.position = war_ground.to_local(spot)
		war_ground.add_child(vehicle)
		if war_ground.has_signal("enemy_spawned"):
			war_ground.emit_signal("enemy_spawned", vehicle, false)
	landed.emit(vehicle)
	queue_free()


## A look-alike of `scene`: no scripts, no collisions, no health bars, not processed.
func _make_preview(scene: PackedScene) -> Node2D:
	var copy := scene.instantiate() as Node2D
	_strip(copy)
	copy.process_mode = Node.PROCESS_MODE_DISABLED
	return copy


func _strip(node: Node) -> void:
	node.set_script(null)
	if node is CollisionObject2D:
		node.collision_layer = 0
		node.collision_mask = 0
	if node is Control or node is CPUParticles2D or node is GPUParticles2D:
		node.visible = false
	for child in node.get_children():
		_strip(child)

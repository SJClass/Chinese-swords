extends Node2D
## A catching net (CatcherNet.tscn, catcher_net_open.png) fired by DronCatcher.
##
## FLYING     leaves the launcher small (start_scale) and flies at speed straight at
##            the drone it was launched at (it follows that drone, never another),
##            opening up to flight_scale as it closes in
## CLOSING    within capture_radius: the drone is caught (begin_capture: it stops,
##            leaves play and is counted once); the net attaches to the drone (so
##            the two always move and shrink together) and opens to catch_scale
##            around it
## DESCENDING the net pulls the drone down onto its ground point (its shadow) over
##            descent_duration, the drone shrinking away from the camera
## then a small blast (CaptureBlast.tscn) goes off where it lands, the drone
## crumples away (finish_capture) and the net goes with it.
## A drone lost on the way (destroyed, caught by someone else) is not replaced: the
## net flies on to where it was and fades out.

signal capture_started(drone: Node2D)
signal capture_finished(drone: Node2D)

enum NetState { FLYING, CLOSING, DESCENDING, DONE }

@export_range(10.0, 3000.0, 10.0, "suffix:px/s") var speed := 320.0
## World scale of the net texture leaving the launcher.
@export_range(0.01, 4.0, 0.01) var start_scale := 0.25
## Scale reached on arrival (it grows with the flight).
@export_range(0.01, 4.0, 0.01) var flight_scale := 0.6
## Scale it opens to around the caught drone.
@export_range(0.05, 6.0, 0.01) var catch_scale := 1.2
@export_range(0.01, 3.0, 0.01, "suffix:s") var expand_duration := 0.25
## The drone is caught when the net is this close to it.
@export_range(1.0, 200.0, 1.0, "suffix:px") var capture_radius := 16.0
@export_range(0.1, 10.0, 0.05, "suffix:s") var descent_duration := 1.2
## Drone (and net) size at the ground, relative to their size when caught.
@export_range(0.1, 1.0, 0.01) var descent_end_scale := 0.75
## Safety: a net still flying after this long fades out.
@export_range(0.5, 20.0, 0.1, "suffix:s") var max_flight_time := 4.0
## Turns slowly while flying and while closing (the net is round).
@export_range(0.0, 720.0, 1.0, "suffix:°/s") var spin_speed := 90.0
## The explosion where the caught drone hits the ground, and its size.
@export var capture_blast_scene: PackedScene = preload("res://scenes/Defenders/Tower/DroneCatcher/CaptureBlast.tscn")
@export_range(0.1, 3.0, 0.05) var capture_blast_scale := 0.55

@onready var sprite: Sprite2D = $Sprite2D

var net_state := NetState.FLYING
var _drone: WeakRef
var _last_point := Vector2.ZERO
var _start_distance := 1.0
var _age := 0.0
var _caught: Node2D
var _caught_scale := Vector2.ONE
## Where the net was fired into (WarGround's side); the blast goes there too.
var _container: Node


## Called right after the net is added to the scene. Returns false (and frees the
## net) when the drone can no longer be caught or another net is already on it.
func launch(from: Vector2, drone: Node2D) -> bool:
	global_position = from
	scale = Vector2.ONE * start_scale
	_container = get_parent()
	if drone == null or not drone.has_method("claim_capture") or not drone.claim_capture(self):
		queue_free()
		return false
	_drone = weakref(drone)
	_last_point = drone.global_position
	_start_distance = maxf(from.distance_to(_last_point), 1.0)
	tree_exiting.connect(_release)
	return true


func _physics_process(delta: float) -> void:
	match net_state:
		NetState.FLYING:
			_fly(delta)
	if net_state != NetState.DONE and net_state != NetState.DESCENDING:
		rotation += deg_to_rad(spin_speed) * delta


func _fly(delta: float) -> void:
	_age += delta
	var drone := _live_drone()
	if drone:
		_last_point = drone.global_position
	var to_point := _last_point - global_position
	var step := speed * delta
	var progress := clampf(1.0 - to_point.length() / _start_distance, 0.0, 1.0)
	scale = Vector2.ONE * lerpf(start_scale, flight_scale, progress)
	if to_point.length() <= capture_radius + step:
		global_position = _last_point
		if drone and drone.begin_capture(self):
			_close_around(drone)
		else:
			_fade_out()
		return
	global_position += to_point.normalized() * step
	if _age >= max_flight_time:
		_fade_out()


## The drone it flies at, while it can still be caught by this net.
func _live_drone() -> Node2D:
	var drone: Node2D = _drone.get_ref() if _drone else null
	if drone == null or not drone.is_inside_tree() or not drone.can_be_captured(self):
		return null
	return drone


func _close_around(drone: Node2D) -> void:
	net_state = NetState.CLOSING
	_caught = drone
	_caught_scale = drone.scale
	capture_started.emit(drone)
	# From now on the net is part of the drone: it goes (and shrinks) wherever the
	# drone goes. catch_scale is a world scale, so undo the drone's own scale.
	reparent(drone)
	position = Vector2.ZERO
	var drone_scale := absf(drone.global_scale.x)
	var open := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	open.tween_property(self, "scale", Vector2.ONE * catch_scale / maxf(drone_scale, 0.001), expand_duration)
	open.tween_callback(_start_descent)


## Pulls the caught drone down onto its ground point.
func _start_descent() -> void:
	if not is_instance_valid(_caught):
		_fade_out()
		return
	net_state = NetState.DESCENDING
	var drone := _caught
	var ground: Vector2 = drone.get_ground_point() if drone.has_method("get_ground_point") else drone.global_position
	var shadow: Node2D = drone.get("shadow")
	var fall := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fall.tween_property(drone, "global_position", ground, descent_duration)
	fall.tween_property(drone, "scale", _caught_scale * descent_end_scale, descent_duration)
	fall.tween_property(drone, "rotation", drone.rotation + deg_to_rad(randf_range(-35.0, 35.0)), descent_duration)
	if shadow:
		# The shadow stays on the ground (same size and angle) while the drone comes
		# down onto it.
		var shadow_scale := shadow.global_scale
		var shadow_rotation := shadow.global_rotation
		shadow.top_level = true
		shadow.global_position = ground
		shadow.scale = shadow_scale
		shadow.rotation = shadow_rotation
		fall.tween_property(shadow, "modulate:a", 0.0, descent_duration)
	var propellers: AnimationPlayer = drone.get("animation_player")
	if propellers:
		fall.tween_property(propellers, "speed_scale", 0.25, descent_duration)
	fall.chain().tween_callback(_land)


func _land() -> void:
	var drone := _caught
	if is_instance_valid(drone):
		_play_capture_blast(drone.global_position)
		drone.finish_capture()
		capture_finished.emit(drone)
	_fade_out()


func _play_capture_blast(at: Vector2) -> void:
	if capture_blast_scene == null or not is_instance_valid(_container):
		return
	var blast := capture_blast_scene.instantiate() as Node2D
	blast.set("blast_scale", capture_blast_scale)
	_container.add_child(blast)
	if blast.has_method("play"):
		blast.play(at)


func _fade_out() -> void:
	if net_state == NetState.DONE:
		return
	net_state = NetState.DONE
	set_physics_process(false)
	set_process(false)
	_release()
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.3)
	fade.tween_callback(queue_free)


func _release() -> void:
	var drone: Node2D = _drone.get_ref() if _drone else null
	if drone and drone.has_method("release_capture"):
		drone.release_capture(self)

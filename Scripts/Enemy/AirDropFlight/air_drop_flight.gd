extends "res://Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd"
## Air drop flight (AirDropFlight.tscn): an unarmed cargo aircraft, an AIR enemy in
## WarSky. Built like JetBomber on HelicopterGunship (helicopter_gunship.gd), so its
## flight, enemy + air groups, air-layer hurtbox (anti-air defenders can shoot it),
## health/ProgressBar, death, wrap-around and wave/progress integration are the same;
## it has no weapons and never steers towards anything. It flies from the enemy side
## (left) to the sector side (right) at a constant speed.
##
## Paratroopers, dropped in groups: each group is a random min_paratroopers..
## max_paratroopers (4..8) released together (group_release_spread apart, so they don't
## overlap at the door); the next group follows group_interval seconds later, up to
## max_groups groups per aircraft (0 = no limit).
## Short drops: every paratrooper lands within drop_distance_tiles tiles of the point
## under the aircraft where it jumped. Inside that reach it lands next to a defender with
## max_health > landing_reference_health (249) when there is one (never on it: a free
## tile beside it), otherwise on free tiles under the aircraft. A group waits while
## such a defender is still ahead on the aircraft's track, so it drops over it.
## A landing tile is free when it is inside WarGround's battlefield and clear of
## defenders, ground units and the other parachutes' landing points; one taken by the
## time the paratrooper jumps is swapped for a free one nearby.
## Each paratrooper is an AirDropParachute (in WarSky's SkyLevel_3) that opens, glides
## down to its tile and, just before its landing animation, adds a Soldier or a
## SoldierWithRocket (random, mixed in every group) to WarGround.
## Flight and drops are independent: a parachute in the air lands even if the
## aircraft is shot down.

const PARACHUTE_SCENE := preload("res://scenes/Enemy/AirDropFlight/AirDropParachute.tscn")
const SOLDIER_SCENES: Array[PackedScene] = [
	preload("res://scenes/Enemy/Soldier/Soldier.tscn"),
	preload("res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn"),
]
## The airframe art points right; this node's nose is up (-Y).
const ART_ROTATION := -PI * 0.5
const SKY_LEVEL := "SkyLevel_3"

signal paratrooper_dropped(parachute: Node2D, landing_point: Vector2)

@export_category("Air Drop")
@export var parachute_scene: PackedScene = PARACHUTE_SCENE
## Paratroopers per group (random in this range).
@export_range(1, 30, 1) var min_paratroopers := 4
@export_range(1, 30, 1) var max_paratroopers := 8
## Seconds from one group's drop to the next.
@export_range(0.5, 120.0, 0.5, "suffix:s") var group_interval := 6.0
## Groups per aircraft (0 = keep dropping a group every group_interval).
@export_range(0, 50, 1) var max_groups := 3
## Delay between the paratroopers of one group as they leave the door.
@export_range(0.0, 1.0, 0.01, "suffix:s") var group_release_spread := 0.12
## Farthest a paratrooper lands from the point under the aircraft where it jumped (tiles).
@export_range(1, 10, 1) var drop_distance_tiles := 3
## Defenders above this max_health are the landing references.
@export_range(0.0, 10000.0, 1.0) var landing_reference_health := 249.0
## Free space kept around a landing point (defenders, other landings, ground units).
@export_range(8.0, 200.0, 1.0, "suffix:px") var landing_clearance := 30.0

## Landing points of this aircraft's parachutes still in the air (parachute -> point).
var _landings := {}
var _group_timer := 0.0
var _groups_dropped := 0
var war_ground: Node2D
var sky_level: Node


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
	var body := get_node_or_null("Sprite2D_flight") as Sprite2D
	return body if body else get_node_or_null("Sprite2D") as Sprite2D


func _ready() -> void:
	if health_bar == null:
		health_bar = find_child("ProgressBar", false, false) as ProgressBar
	super._ready()
	# The parachute placed on the aircraft in the scene is only a preview.
	for child in get_children():
		if child != sprite and child.get_script() == preload("res://Scripts/Enemy/AirDropFlight/air_drop_parachute.gd"):
			child.visible = false
			child.process_mode = Node.PROCESS_MODE_DISABLED
	sprite.rotation = ART_ROTATION
	var war_scene := _find_war_scene()
	if war_scene:
		war_ground = war_scene.get("war_ground")
		var sky: Node = war_scene.get("war_sky")
		sky_level = sky.get_node_or_null(SKY_LEVEL) if sky else null
		if sky_level == null:
			sky_level = sky
	if sky_level == null:
		sky_level = get_parent()


func _find_war_scene() -> Node:
	var node := get_parent()
	while node:
		if "war_ground" in node and "war_sky" in node:
			return node
		node = node.get_parent()
	return null


# --- No weapons: straight, constant flight -----------------------------------------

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


## Instead of firing: the paratroopers.
func _update_firing(delta: float) -> void:
	_update_drops(delta)


## The art faces right: the gunship's lean and shadow, turned by ART_ROTATION.
func _animate_airframe(turn_rate: float) -> void:
	var lean := clampf(turn_rate / deg_to_rad(maxf(turn_speed, 1.0)), -1.0, 1.0) * deg_to_rad(bank_degrees)
	sprite.rotation = lerp_angle(sprite.rotation, ART_ROTATION + lean, 0.1)
	if shadow:
		shadow.global_position = global_position + _shadow_offset
		shadow.global_rotation = global_rotation + ART_ROTATION


# --- Paratroopers ------------------------------------------------------------------

func _update_drops(delta: float) -> void:
	_group_timer -= delta
	if war_ground == null or _group_timer > 0.0:
		return
	if max_groups > 0 and _groups_dropped >= max_groups:
		return
	if not _battlefield().grow(-_tile_size().x * 0.5).has_point(global_position):
		return  # only over the battlefield
	var references := _reference_defenders()
	var reach := drop_distance_tiles * _tile_size().x
	var near: Array[Node2D] = []
	for reference in references:
		if reference.global_position.distance_to(global_position) <= reach:
			near.append(reference)
	# Wait to drop over a sturdy defender that is still coming up on the track.
	if near.is_empty() and _reference_ahead(references, reach):
		return
	_drop_group(near)
	_groups_dropped += 1
	_group_timer = group_interval


## A reference defender ahead on the track, within `reach` of it.
func _reference_ahead(references: Array[Node2D], reach: float) -> bool:
	var forward := Vector2.from_angle(_course)
	for reference in references:
		var to := reference.global_position - global_position
		if to.dot(forward) > 0.0 and absf(to.dot(forward.orthogonal())) <= reach:
			return true
	return false


## One group: 4..8 paratroopers (a mix of both soldier types) onto free tiles within
## drop_distance_tiles of the point under the aircraft, next to `near` defenders first.
func _drop_group(near: Array[Node2D]) -> void:
	var count := randi_range(mini(min_paratroopers, max_paratroopers), maxi(min_paratroopers, max_paratroopers))
	var soldiers: Array[PackedScene] = []
	for i in count:
		soldiers.append(SOLDIER_SCENES[i % SOLDIER_SCENES.size()])
	soldiers.shuffle()
	var points := _landing_points(count, near)
	for i in points.size():
		if i == 0:
			_release(points[i], soldiers[i])
		else:
			get_tree().create_timer(group_release_spread * i, false, true).timeout.connect(_release.bind(points[i], soldiers[i]))


## Up to `count` free tile centres within reach of the point under the aircraft:
## nearest to a `near` defender first (beside it, never on it), otherwise nearest to
## the drop point; random among equals.
func _landing_points(count: int, near: Array[Node2D]) -> Array[Vector2]:
	var tile := _tile_size()
	var centre := _tile_centre(global_position)
	var reach := drop_distance_tiles * tile.x
	var scored: Array = []
	for dx in range(-drop_distance_tiles, drop_distance_tiles + 1):
		for dy in range(-drop_distance_tiles, drop_distance_tiles + 1):
			var spot := _tile_centre(centre + Vector2(dx, dy) * tile)
			if spot.distance_to(global_position) > reach + tile.x * 0.5:
				continue
			var score := spot.distance_to(global_position)
			if not near.is_empty():
				score = INF
				for reference in near:
					score = minf(score, spot.distance_to(reference.global_position))
			scored.append([score + randf() * tile.x * 0.6, spot])
	scored.sort_custom(func(a: Array, b: Array): return a[0] < b[0])
	var points: Array[Vector2] = []
	for entry in scored:
		if points.size() >= count:
			break
		var spot: Vector2 = entry[1]
		if _is_free_landing(spot, points):
			points.append(spot)
	return points


## Releases one paratrooper toward `point` (re-checked: a free tile nearby if taken).
func _release(point: Vector2, soldier: PackedScene) -> void:
	if state == State.DESTROYED or not is_inside_tree() or not is_instance_valid(war_ground):
		return
	if not _is_free_landing(point, []):
		var nearby: Variant = _nearby_free_point(point)
		if nearby == null:
			return
		point = nearby
	var parachute := parachute_scene.instantiate() as Node2D
	parachute.z_index = z_index - 1  # under the aircraft
	sky_level.add_child(parachute)
	# Out of the cargo door at the tail, a little apart from the others.
	var back := -Vector2.from_angle(heading)
	parachute.global_position = global_position + back * _offscreen_margin * 0.5 + back.orthogonal() * randf_range(-18.0, 18.0)
	var facing: float = war_ground.get("spawn_facing_degrees") if "spawn_facing_degrees" in war_ground else 90.0
	_landings[parachute] = point
	parachute.tree_exiting.connect(func(): _landings.erase(parachute))
	parachute.drop(point, soldier, war_ground, velocity, facing)
	paratrooper_dropped.emit(parachute, point)


## Defenders with max_health above landing_reference_health (the sector has none).
func _reference_defenders() -> Array[Node2D]:
	var result: Array[Node2D] = []
	for node in get_tree().get_nodes_in_group(DEFENDER_GROUP):
		if node is Node2D and "max_health" in node and float(node.get("max_health")) > landing_reference_health:
			if not node.has_method("is_alive") or node.is_alive():
				result.append(node)
	return result


## Inside the battlefield and clear of defenders, ground units and other landing
## points (this aircraft's parachutes in the air, and `taken`).
func _is_free_landing(point: Vector2, taken: Array[Vector2]) -> bool:
	var field := _battlefield()
	if field.has_area() and not field.grow(-8.0).has_point(point):
		return false
	var spacing := _tile_size().x * 0.75
	for other in taken:
		if other.distance_to(point) < spacing:
			return false
	for parachute in _landings:
		if is_instance_valid(parachute) and (_landings[parachute] as Vector2).distance_to(point) < spacing:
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
		# Bodies (soldiers, vehicles) and areas on those layers (defenders, the sector)
		# stand there; range/detection areas (layer 0) don't count.
		var collider := result.collider as CollisionObject2D
		if collider and collider.collision_layer & (1 | DEFENDER_LAYER) != 0:
			return false
	return true


func _nearby_free_point(point: Vector2) -> Variant:
	var tile := _tile_size()
	for ring in range(1, drop_distance_tiles + 1):
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) == ring:
					var spot := _tile_centre(point + Vector2(dx, dy) * tile)
					if _is_free_landing(spot, []):
						return spot
	return null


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


## The gunship's death plus a blast: paratroopers already in the air land anyway;
## those still on board are lost.
func _die() -> void:
	if state == State.DESTROYED:
		return
	if get_parent():
		BallisticEffects.play_explosion(get_parent(), global_position, 80.0, 3.0)
	super._die()

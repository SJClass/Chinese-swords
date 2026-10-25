extends Node2D
## Ground missile strike (GroundMissile.tscn; GroundMissileHeavy.tscn fires three, see
## missile_count): picked from the weapon menu like any
## defender, but it is a target marker, not a unit. Where it is placed (any battlefield
## tile, even one with a weapon or an enemy on it: its placement rules ignore occupancy
## and leave the tile free) becomes the impact point of one ballistic missile.
##
## Once placed (the placement manager switches it on through `enabled`):
##   - its missile art (Sprite2D) hides and its lock reticle (Sprite2D2) stays on the
##     spot, pulsing, until the missile lands;
##   - a missile (sam_missile.png) launches from off-screen behind the player's sector
##     (outside the visible battlefield, so its start is never seen), with the launch
##     blast there, and flies in on the ballistic arc of the BallisticMissiles vehicle's
##     missiles: smooth path, nose-first, smoke and flame trail the whole way
##     (ballistic_missile_flight.gd, shared with that vehicle);
##   - on impact: the same big explosion, and blast damage to every GROUND enemy within
##     blast_radius, once each, more the closer it is to the centre (full damage at the
##     centre, min_damage_ratio at the edge). Aircraft and the player's own units are
##     never hit. Then the marker removes itself.
## It is not in the "defender" group: enemies never target it and it holds no tile.

const FLIGHT_SCRIPT := preload("res://Scripts/Enemy/BallisticMissile/ballistic_missile_flight.gd")
const ENEMY_GROUP := &"player"
const AIR_ENEMY_GROUP := &"air_enemy"
const DEFENDER_GROUP := &"defender"

## Defender budget: the strike costs this x the placement manager's
## creation_health_multiplier (it has no health of its own to price it by).
@export_range(0.0, 5000.0, 1.0) var strike_cost := 200.0

@export_group("Missile")
@export var missile_texture: Texture2D = preload("res://assets/Defenders/Tower/AntiAirDefenceSystem/sam_missile.png")
## Size of the missile on screen (scale of its texture).
@export_range(0.05, 2.0, 0.01) var missile_scale := 0.32
## Damage at the centre of the blast (scaled down with distance).
@export_range(0.0, 5000.0, 1.0) var damage := 320.0
@export_range(20.0, 800.0, 1.0, "suffix:px") var blast_radius := 170.0
## Share of the damage dealt at the very edge of the blast.
@export_range(0.0, 1.0, 0.01) var min_damage_ratio := 0.25
@export_range(50.0, 3000.0, 10.0, "suffix:px/s") var missile_speed := 650.0
@export_range(20.0, 1000.0, 5.0, "suffix:px") var apex_height := 300.0
## How far beyond the visible battlefield (behind the sector) the missile starts.
@export_range(0.0, 1000.0, 10.0, "suffix:px") var launch_offscreen_distance := 260.0
@export_range(0.0, 40.0, 0.5, "suffix:px") var impact_screen_shake := 10.0
## Missiles in the strike (GroundMissileHeavy: 3). They fly the same path one after
## another, missile_interval apart, and each explodes and damages on its own.
@export_range(1, 10, 1) var missile_count := 1
@export_range(0.05, 3.0, 0.05, "suffix:s") var missile_interval := 0.35
## How much the missiles after the first vary their track (0 = all on one track):
## each starts a little above or below the first, flies a lower or higher arc at a
## slightly different speed and lands a few px off the marked point (well inside the
## blast), so they read as separate missiles.
@export_range(0.0, 2.0, 0.05) var trajectory_variation := 0.0

@export_group("Audio")
@export var launch_sound_effect: SoundEffect = preload("res://audio/effects/launcher_launch.tres")
@export var explosion_sound_effect: SoundEffect = preload("res://audio/effects/vehicle_explosion.tres")

@export_group("Nodes")
## The missile picture the menu and placement ghost show; hidden once placed.
@export var art: CanvasItem
## Lock reticle left on the impact point until the missile lands.
@export var target_marker: Node2D

## Set by the placement manager when the strike is placed: launches the missile once.
var enabled := false:
	set(value):
		enabled = value
		if enabled and not _launched and is_inside_tree():
			_launch_strike.call_deferred()

var _launched := false
var _marker_tween: Tween
var _explosions_left := 0


func _ready() -> void:
	if art == null:
		art = get_node_or_null("Sprite2D") as CanvasItem
	if target_marker == null:
		target_marker = get_node_or_null("Sprite2D2") as Node2D
	if enabled and not _launched:
		_launch_strike.call_deferred()


func _launch_strike() -> void:
	if _launched or not is_inside_tree():
		return
	_launched = true
	z_index = 50
	if art:
		art.visible = false
	_pulse_marker()
	var impact := global_position
	var start := _launch_point(impact)
	_explosions_left = missile_count
	for i in missile_count:
		if i == 0:
			_launch_missile(start, impact, 0)
		else:
			# Same start and target, launched one after another.
			get_tree().create_timer(missile_interval * i, false, true).timeout.connect(_launch_missile.bind(start, impact, i))


## One missile from `start` (off-screen) to `impact`, with its launch blast. Missile
## `index` > 0 varies its track by trajectory_variation.
func _launch_missile(start: Vector2, impact: Vector2, index: int) -> void:
	if not is_inside_tree():
		return
	var parent := get_parent()
	var flight := Node2D.new()
	flight.set_script(FLIGHT_SCRIPT)
	flight.name = "GroundMissileStrike"
	flight.damage = damage
	flight.blast_radius = blast_radius
	flight.min_damage_ratio = min_damage_ratio
	# 1st: the base track; then alternately below/above it, each pair a bit further out.
	var side := 0.0 if index == 0 else (1.0 if index % 2 == 1 else -1.0)
	var step := ceilf(index / 2.0) * trajectory_variation
	start += Vector2(0.0, 50.0 * side * step)
	impact += Vector2(-8.0 * step, 10.0 * side * step)
	flight.flight_speed = missile_speed * (1.0 + 0.06 * side * step)
	flight.apex_height = apex_height * (1.0 - 0.2 * side * step)
	flight.max_flight_time = 5.0
	flight.damage_mask = 1  # ground enemies (soldiers, vehicles); aircraft are on their own layer
	flight.target_group = ENEMY_GROUP
	flight.exclude_group = AIR_ENEMY_GROUP
	flight.shooter_group = DEFENDER_GROUP  # the player's fire: enemies accept the damage
	flight.explosion_sound_effect = explosion_sound_effect
	flight.screen_shake = impact_screen_shake
	parent.add_child(flight)
	flight.launch_from(missile_texture, Vector2.ONE * missile_scale, start, null, impact)
	flight.exploded.connect(_on_missile_exploded)
	BallisticEffects.play_launch(parent, start, 1.4)
	BattleAudio.play(launch_sound_effect, self, start)


## Off-screen, behind the player's sector: beyond the visible battlefield's edge on the
## sector's side, level with the sector (or the impact point without a sector).
func _launch_point(impact: Vector2) -> Vector2:
	# World -> screen through this node's canvas (its canvas layer included).
	var to_screen := get_global_transform_with_canvas() * get_global_transform().affine_inverse()
	var screen_rect := to_screen.affine_inverse() * get_viewport_rect()
	var sector := _find_sector()
	var side := 1.0
	var y := impact.y
	if sector:
		var sector_point: Vector2 = sector.get_aim_point_for(impact) if sector.has_method("get_aim_point_for") else sector.global_position
		side = 1.0 if sector_point.x >= screen_rect.get_center().x else -1.0
		var shape := sector.get_node_or_null("CollisionShape2D") as Node2D
		y = shape.global_position.y if shape else sector_point.y
	var x := screen_rect.end.x + launch_offscreen_distance if side > 0.0 else screen_rect.position.x - launch_offscreen_distance
	return Vector2(x, clampf(y, screen_rect.position.y, screen_rect.end.y))


## The player's sector (Area2D_sector): the defender with the sector's damage meter.
func _find_sector() -> Node2D:
	for node in get_tree().get_nodes_in_group(DEFENDER_GROUP):
		if node is Node2D and "sector_max_damage" in node:
			return node
	return null


func _pulse_marker() -> void:
	if target_marker == null:
		return
	target_marker.visible = true
	var base := target_marker.scale
	_marker_tween = create_tween().set_loops()
	_marker_tween.tween_property(target_marker, "scale", base * 1.25, 0.35).set_trans(Tween.TRANS_SINE)
	_marker_tween.tween_property(target_marker, "scale", base, 0.35).set_trans(Tween.TRANS_SINE)
	var spin := create_tween().set_loops()
	spin.tween_property(target_marker, "rotation", TAU, 2.0).as_relative()


## The marker stays until the strike's last missile has landed.
func _on_missile_exploded(_position: Vector2, _hits: Array[Node]) -> void:
	_explosions_left -= 1
	if _explosions_left <= 0:
		queue_free()

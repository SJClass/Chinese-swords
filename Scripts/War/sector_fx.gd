class_name SectorFx
extends Node2D
## HQ visual effects (WarScene > WarGround > Area2D_sector > SectorFx), on top of the
## buildings' own damage animations (sector.gd DAMAGE_STAGES):
##   Idle life    radar ping rings, blinking antenna beacon, a waving flag, and edge
##                lights chasing along the hazard edge (green, amber from alarm_from %
##                damage, red from danger_from %)
##   Damage FX    smoke / embers per building (Smoke/* SectorSmoke emitters, switched by
##                sector.stage_changed), antenna sparks, rotating alarm beacons from
##                alarm_from %
##   Explosions   a small impact on every enemy hit, a full BallisticEffects explosion
##                when a building blows (sector.building_exploded), and a chain of blasts
##                down the compound when the HQ is destroyed
## Every position is a child Marker2D, and the hit effect (HitEffect, a hidden template
## copied per hit), the antenna sparks (AntennaSparks) and the destroy flash
## (DestroyFlash) are nodes in the scene, so all of it can be edited there. Screen
## shake goes through BallisticEffects.shake_screen (Screen shake / Reduce motion
## settings); flashes are skipped with Reduce flashing. `enabled` = false switches all of it off.

@export var enabled := true

## Soft disc used for the drawn glows (beacon, edge lights); the scene's SoftDisc.
@export var glow_texture: Texture2D

@export_group("Idle life")
@export var ping_period := 2.2
@export var ping_radius := 120.0
@export var ping_color := Color(0.43, 1.0, 0.59, 0.55)
@export var beacon_color := Color(1.0, 0.24, 0.16, 0.95)
@export var flag_color := Color(0.31, 0.42, 0.18)
@export var flag_size := Vector2(40, 24)
@export var light_spacing := 44.0
@export var light_ok := Color(0.35, 0.9, 0.5)
@export var light_warn := Color(1.0, 0.75, 0.2)
@export var light_danger := Color(1.0, 0.27, 0.23)

@export_group("Damage")
## Alarm beacons and amber edge lights from this damage % on.
@export_range(0.0, 100.0) var alarm_from := 50.0
## Red edge lights from this damage % on.
@export_range(0.0, 100.0) var danger_from := 75.0
@export var alarm_color := Color(1.0, 0.2, 0.15, 0.5)
@export var alarm_beam_length := 110.0
## Seconds between antenna spark bursts (from antenna stage 2).
@export var spark_interval := 1.3

@export_group("Explosions")
@export var hit_effects := true
## Screen shake per enemy hit (0 = none).
@export var hit_shake := 0.0
## At most one hit effect per this many seconds.
@export var hit_interval := 0.12
@export var blast_radius := 90.0
@export var blast_shake := 3.0
@export var final_radius := 110.0
## Only the last blast of the destroy chain shakes.
@export var final_shake := 5.0
@export var chain_gap := 0.17
## Where explosion effects and scorch marks go (above the pad, below the buildings).
@export var scorch_layer: Node2D
## The buildings the destroy chain blows up, in order.
@export var chain_targets: Array[Node2D] = []

@onready var _ping1: Node2D = $RadarPing1
@onready var _ping2: Node2D = $RadarPing2
@onready var _beacon: Node2D = $AntennaBeacon
@onready var _flag: Node2D = $Flag
@onready var _lights_from: Node2D = $EdgeLightsTop
@onready var _lights_to: Node2D = $EdgeLightsBottom
@onready var _alarms: Array[Node2D] = [$Alarm1, $Alarm2]
@onready var _smoke_root: Node = $Smoke
## Copied for every enemy hit (hidden template).
@onready var _hit_template: Node2D = get_node_or_null(^"HitEffect") as Node2D
## One-shot burst restarted every spark_interval from antenna stage 2.
@onready var _antenna_sparks: CPUParticles2D = get_node_or_null(^"AntennaSparks") as CPUParticles2D
## Shown when the HQ is destroyed (hidden until then).
@onready var _destroy_flash: Sprite2D = get_node_or_null(^"DestroyFlash") as Sprite2D

var sector: Node
var _percent := 0.0
var _ranks := {}
var _time := 0.0
var _last_hit := -10.0
var _spark_time := 0.0


func _ready() -> void:
	sector = get_parent()
	if not enabled:
		visible = false
		set_process(false)
		return
	if sector == null:
		return
	for sig in ["sector_damaged", "sector_hit", "sector_destroyed", "stage_changed", "building_exploded"]:
		if not sector.has_signal(sig):
			push_warning("SectorFx: the sector has no %s signal." % sig)
	if sector.has_signal("sector_damaged"):
		sector.connect("sector_damaged", _on_damaged)
	if sector.has_signal("sector_hit"):
		sector.connect("sector_hit", _on_hit)
	if sector.has_signal("sector_destroyed"):
		sector.connect("sector_destroyed", _on_destroyed)
	if sector.has_signal("stage_changed"):
		sector.connect("stage_changed", _on_stage_changed)
	if sector.has_signal("building_exploded"):
		sector.connect("building_exploded", _on_building_exploded)
	if scorch_layer == null:
		scorch_layer = self
	if _hit_template:
		_hit_template.visible = false
	if _destroy_flash:
		_destroy_flash.visible = false


func _process(delta: float) -> void:
	_time += delta
	if _rank("AnimationPlayer_antenna") >= 2:
		_spark_time -= delta
		if _spark_time <= 0.0:
			_spark_time = spark_interval * randf_range(0.8, 1.2)
			if _antenna_sparks:
				_antenna_sparks.restart()
	queue_redraw()


func _rank(player_name: String) -> int:
	return int(_ranks.get(player_name, 0))


func _flashing_allowed() -> bool:
	var settings := get_node_or_null(^"/root/Settings")
	return not (settings and settings.has_method("reduce_flashing") and settings.call("reduce_flashing"))


# --- Signals -------------------------------------------------------------------------

func _on_damaged(current: float, max_damage: float) -> void:
	_percent = 100.0 * current / maxf(max_damage, 0.001)


func _on_stage_changed(player_name: String, rank: int) -> void:
	_ranks[player_name] = rank
	for smoke in _smoke_root.get_children():
		if smoke is SectorSmoke and smoke.stage_player == player_name:
			smoke.set_stage(rank)


func _on_building_exploded(_player_name: String, at: Vector2) -> void:
	BallisticEffects.play_explosion(scorch_layer, at, blast_radius, blast_shake)


func _on_hit(point: Vector2, _upper: bool) -> void:
	if not hit_effects or _hit_template == null or _time - _last_hit < hit_interval:
		return
	_last_hit = _time
	# A copy of the HitEffect template (its Sparks / Dust emitters and Glow sprite).
	var hit := _hit_template.duplicate() as Node2D
	hit.name = "HqHit"
	scorch_layer.add_child(hit)
	hit.global_position = point
	hit.visible = true
	for child in hit.get_children():
		if child is CPUParticles2D:
			(child as CPUParticles2D).emitting = true
	var glow := hit.get_node_or_null(^"Glow") as CanvasItem
	if glow:
		if _flashing_allowed():
			var tween := glow.create_tween().set_parallel()
			tween.tween_property(glow, "scale", (glow as Node2D).scale * 1.55, 0.12)
			tween.tween_property(glow, "modulate:a", 0.0, 0.12)
		else:
			glow.visible = false
	if hit_shake > 0.0:
		BallisticEffects.shake_screen(self, hit_shake, 0.15)
	var free := hit.create_tween()
	free.tween_interval(1.4)
	free.tween_callback(hit.queue_free)


## The HQ is destroyed: blasts down the compound, the last one shakes; then a flash.
func _on_destroyed() -> void:
	var targets := chain_targets.filter(func(n: Node2D) -> bool: return is_instance_valid(n))
	for i in targets.size():
		var target: Node2D = targets[i]
		var last := i == targets.size() - 1
		get_tree().create_timer(chain_gap * i, false).timeout.connect(func() -> void:
			if not is_instance_valid(target) or not is_instance_valid(scorch_layer):
				return
			BallisticEffects.play_explosion(scorch_layer, target.global_position, final_radius, final_shake if last else 0.0)
			if last and _flashing_allowed():
				_big_flash())


## DestroyFlash (a Sprite2D laid out in the scene): shown, grows and fades.
func _big_flash() -> void:
	if _destroy_flash == null:
		return
	var base_scale := _destroy_flash.scale
	var base_alpha := _destroy_flash.modulate.a
	_destroy_flash.visible = true
	var tween := _destroy_flash.create_tween().set_parallel()
	tween.tween_property(_destroy_flash, "scale", base_scale * 1.8, 0.5)
	tween.tween_property(_destroy_flash, "modulate:a", 0.0, 0.5)
	tween.chain().tween_callback(func() -> void:
		_destroy_flash.visible = false
		_destroy_flash.scale = base_scale
		_destroy_flash.modulate.a = base_alpha)


# --- Drawing -------------------------------------------------------------------------

func _draw() -> void:
	var soft: Texture2D = glow_texture if glow_texture else BallisticEffects.soft_texture()
	# Radar ping rings (stop once the radar is wrecked).
	for pair in [[_ping1, "AnimationPlayer_radar", 0.0], [_ping2, "AnimationPlayer_radar_2", 1.1]]:
		if _rank(pair[1]) >= 3:
			continue
		var phase := fmod(_time + float(pair[2]), ping_period) / ping_period
		var r := 18.0 + phase * ping_radius
		var c := ping_color
		draw_arc((pair[0] as Node2D).position, r, 0.0, TAU, 64, Color(c, c.a * (1.0 - phase) * 0.45), 6.0, true)
		draw_arc((pair[0] as Node2D).position, r, 0.0, TAU, 64, Color(c, c.a * (1.0 - phase)), 2.2, true)
	# Antenna beacon: 1 Hz blink.
	if _rank("AnimationPlayer_antenna") < 3:
		var on := fmod(_time, 1.0) < 0.5
		var a := beacon_color.a if on else beacon_color.a * 0.2
		draw_texture_rect(soft, Rect2(_beacon.position - Vector2(26, 26), Vector2(52, 52)), false, Color(beacon_color, a))
	# Edge lights along the hazard edge, coloured by HQ health.
	var col := light_danger if _percent >= danger_from else (light_warn if _percent >= alarm_from else light_ok)
	var from := _lights_from.position
	var to := _lights_to.position
	var count := maxi(1, int(from.distance_to(to) / maxf(light_spacing, 4.0)))
	var head := int(_time * 9.0)
	for i in count + 1:
		var p := from.lerp(to, float(i) / count)
		var bright := posmod(i - head, 7) == 0
		draw_circle(p, 2.6, Color(col, 1.0 if bright else 0.3))
		if bright:
			draw_texture_rect(soft, Rect2(p - Vector2(12, 12), Vector2(24, 24)), false, Color(col, 0.6))
	# Flag on its pole, blowing towards the field.
	_draw_flag(_flag.position)
	# Alarm beacons.
	if _percent >= alarm_from:
		for i in _alarms.size():
			_draw_alarm(_alarms[i].position, _time * 5.0 + i * 1.6)


func _draw_flag(at: Vector2) -> void:
	var top: PackedVector2Array = []
	var bottom: PackedVector2Array = []
	for i in 11:
		var t := i / 10.0
		var wave := sin(_time * 6.0 + i * 0.7) * 3.0 * t
		top.append(at + Vector2(-flag_size.x * t, -flag_size.y * 0.5 + wave))
		bottom.append(at + Vector2(-flag_size.x * t, flag_size.y * 0.5 + wave))
	bottom.reverse()
	var cloth := top + bottom
	draw_circle(at + Vector2(3, 4), 4.0, Color(0, 0, 0, 0.3))
	draw_colored_polygon(cloth, flag_color)
	cloth.append(cloth[0])
	draw_polyline(cloth, flag_color.darkened(0.45), 1.0, true)
	var star_at := at + Vector2(-flag_size.x * 0.5, sin(_time * 6.0 + 3.5) * 1.5)
	var star: PackedVector2Array = []
	for i in 10:
		var ang := -PI / 2.0 + i * PI / 5.0
		star.append(star_at + Vector2.from_angle(ang) * (6.5 if i % 2 == 0 else 2.9))
	draw_colored_polygon(star, Color(0.95, 0.94, 0.89))
	draw_circle(at, 3.2, Color(0.85, 0.83, 0.77))


func _draw_alarm(at: Vector2, angle: float) -> void:
	for side: float in [0.0, PI]:
		var pts: PackedVector2Array = [at]
		var cols: PackedColorArray = [alarm_color]
		for k in 9:
			var ang := angle + side - 0.32 + 0.64 * k / 8.0
			pts.append(at + Vector2.from_angle(ang) * alarm_beam_length)
			cols.append(Color(alarm_color, 0.0))
		draw_polygon(pts, cols)
	draw_circle(at, 6.5, Color(0.17, 0.17, 0.17))
	draw_circle(at, 4.2, Color(1.0, 0.24 + 0.16 * sin(_time * 10.0), 0.2))

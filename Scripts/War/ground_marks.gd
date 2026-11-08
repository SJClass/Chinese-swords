class_name GroundMarks
extends Node2D
## Tyre, track and foot marks left on the battlefield by moving ground enemies.
##
## WarGround adds one as its first child, so the marks lie on the ground: above the
## floor tiles, under every unit (the game's battlefield and the Teaser/Splash intro,
## which uses the same WarScene, both get it). No unit script is involved: every
## physics frame it looks at the enemies (group "player", air units excluded) and
## picks a mark style from the unit's scene file (STYLE_BY_SCENE; units not listed
## leave no marks):
##   TRACKS  tanks: two broad strips with tread bars
##   TYRES   wheeled vehicles: two narrow tyre lines
##   FEET    soldiers: small boot prints, left and right in turn
## A mark is dropped each time a unit has moved `spacing` px; standing, fighting and
## destroyed units leave nothing new. Marks fade out over the last `fade_time` of their
## `mark_lifetime` and are then removed (at most `max_marks` are kept).

enum Style { TRACKS, TYRES, FEET }

const ENEMY_GROUP := &"player"
const AIR_GROUP := &"air_enemy"
## Scene file name -> mark style.
const STYLE_BY_SCENE := {
	"TankInfantryFightingVehicle.tscn": Style.TRACKS,
	"ParaTank.tscn": Style.TRACKS,
	"TankHeavyVehicle.tscn": Style.TRACKS,
	"HowitzerGunTanker.tscn": Style.TRACKS,
	"WheeledHowitzer.tscn": Style.TYRES,
	"RailBotGun.tscn": Style.TRACKS,
	"ArmoredPersonnelCarrier.tscn": Style.TYRES,
	"RocketLaunchTruck.tscn": Style.TYRES,
	"BallisticMissiles.tscn": Style.TYRES,
	"Soldier.tscn": Style.FEET,
	"SoldierWithRocket.tscn": Style.FEET,
}
## A jump longer than this between two frames (teleport, lane change by script) starts
## a new trail instead of drawing across.
const MAX_STEP := 120.0

## Seconds a mark stays on the ground.
@export_range(1.0, 60.0, 0.5, "suffix:s") var mark_lifetime := 10.0
## Seconds at the end of its life over which a mark fades out.
@export_range(0.1, 30.0, 0.1, "suffix:s") var fade_time := 3.0
## Colour of the marks (alpha = strength when fresh).
@export var mark_color := Color(0.16, 0.11, 0.06, 0.42)
## Oldest marks are dropped beyond this many.
@export_range(100, 10000, 50) var max_marks := 2500
## Redraws per second (marks change slowly; no need to redraw every frame).
@export_range(5.0, 60.0, 1.0) var redraw_rate := 20.0

@export_group("Tracks")
@export_range(2.0, 40.0, 0.5, "suffix:px") var track_spacing := 8.0
## Distance between the two tracks, as a share of the vehicle's width.
@export_range(0.2, 1.0, 0.01) var track_gauge := 0.72
## Width of one track, as a share of the vehicle's width.
@export_range(0.05, 0.5, 0.01) var track_width := 0.17

@export_group("Tyres")
@export_range(2.0, 40.0, 0.5, "suffix:px") var tyre_spacing := 7.0
@export_range(0.2, 1.0, 0.01) var tyre_gauge := 0.74
@export_range(0.03, 0.4, 0.01) var tyre_width := 0.09

@export_group("Feet")
@export_range(4.0, 60.0, 0.5, "suffix:px") var step_length := 15.0
## Sideways distance of a boot print from the walking line.
@export_range(0.0, 20.0, 0.5, "suffix:px") var step_offset := 5.0
@export var boot_size := Vector2(8.0, 4.5)

## Each mark: [position (local), angle (rad, along the movement), style, size, born
## (s), side (feet: -1 / 1), length (the distance covered since the previous mark)].
var _marks: Array = []
## Per unit (instance id): {"at": last mark position (global), "style", "width", "side"}.
var _trails := {}
var _time := 0.0
var _since_redraw := 0.0


func _physics_process(delta: float) -> void:
	_time += delta
	_follow_units()
	_drop_expired()
	_since_redraw += delta
	if _since_redraw >= 1.0 / redraw_rate:
		_since_redraw = 0.0
		queue_redraw()


func _follow_units() -> void:
	var seen := {}
	for unit in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if not unit is Node2D or unit.is_in_group(AIR_GROUP) or not unit.is_inside_tree():
			continue
		var style: Variant = STYLE_BY_SCENE.get(String(unit.scene_file_path).get_file())
		if style == null:
			continue
		var id: int = unit.get_instance_id()
		seen[id] = true
		var at: Vector2 = unit.global_position
		if not _trails.has(id):
			_trails[id] = {"at": at, "style": style, "width": _unit_width(unit), "side": 1.0}
			continue
		var trail: Dictionary = _trails[id]
		var step := at - (trail.at as Vector2)
		var spacing := _spacing(style)
		if step.length() > MAX_STEP:
			trail.at = at
		elif step.length() >= spacing:
			_add_mark(trail, at, step.angle(), step.length())
			trail.at = at
	for id in _trails.keys():
		if not seen.has(id):
			_trails.erase(id)


func _add_mark(trail: Dictionary, at: Vector2, angle: float, length: float) -> void:
	var style: int = trail.style
	var size := 0.0
	match style:
		Style.TRACKS, Style.TYRES:
			size = trail.width
		Style.FEET:
			trail.side = -trail.side
	_marks.append([to_local(at), angle - global_rotation, style, size, _time, trail.side,
			length / maxf(absf(global_scale.x), 0.001)])
	if _marks.size() > max_marks:
		_marks = _marks.slice(_marks.size() - max_marks)


func _drop_expired() -> void:
	var expired := 0
	while expired < _marks.size() and _time - (_marks[expired][4] as float) >= mark_lifetime:
		expired += 1
	if expired > 0:
		_marks = _marks.slice(expired)


func _spacing(style: int) -> float:
	match style:
		Style.TRACKS:
			return track_spacing
		Style.TYRES:
			return tyre_spacing
	return step_length


## The vehicle's width in this node's space: the shorter side of its body's collision
## rectangle (the hull), else of its largest sprite frame, scaled as drawn.
func _unit_width(unit: Node2D) -> float:
	for shape_node in unit.get_children():
		if shape_node is CollisionShape2D and shape_node.shape is RectangleShape2D:
			var hull: Vector2 = (shape_node.shape as RectangleShape2D).size * (shape_node as Node2D).global_scale.abs()
			return minf(hull.x, hull.y) / maxf(absf(global_scale.x), 0.001)
	var best := 0.0
	var best_area := 0.0
	for sprite: Sprite2D in unit.find_children("*", "Sprite2D", true, false):
		var size := sprite.get_rect().size * sprite.global_scale.abs()
		if size.x * size.y > best_area:
			best_area = size.x * size.y
			best = minf(size.x, size.y)
	return best / maxf(absf(global_scale.x), 0.001) if best > 0.0 else 60.0


func _draw() -> void:
	for mark: Array in _marks:
		var age := _time - (mark[4] as float)
		var alpha := clampf((mark_lifetime - age) / fade_time, 0.0, 1.0)
		if alpha <= 0.0:
			continue
		var color := Color(mark_color, mark_color.a * alpha)
		draw_set_transform(mark[0], mark[1])
		match mark[2] as int:
			Style.TRACKS:
				_draw_tracks(mark[3], mark[6], color)
			Style.TYRES:
				_draw_tyres(mark[3], mark[6], color)
			Style.FEET:
				_draw_boot(mark[5], color)
	draw_set_transform(Vector2.ZERO)


## One piece of the two tracks, back from the mark over `length` (x = along the
## movement, y = across).
func _draw_tracks(width: float, length: float, color: Color) -> void:
	var half_gauge := width * track_gauge * 0.5
	var band := width * track_width
	var bar := Color(color, color.a * 0.9)
	for side in [-1.0, 1.0]:
		var y: float = side * half_gauge
		draw_rect(Rect2(-length, y - band * 0.5, length, band), Color(color, color.a * 0.55))
		# Tread bars across the track.
		draw_line(Vector2(-length * 0.5, y - band * 0.5), Vector2(-length * 0.5, y + band * 0.5), bar, 2.0)


func _draw_tyres(width: float, length: float, color: Color) -> void:
	var half_gauge := width * tyre_gauge * 0.5
	var band := maxf(2.0, width * tyre_width)
	for side in [-1.0, 1.0]:
		var y: float = side * half_gauge
		draw_rect(Rect2(-length, y - band * 0.5, length, band), Color(color, color.a * 0.7))


## A boot print beside the walking line: an oval sole and a smaller heel behind it.
func _draw_boot(side: float, color: Color) -> void:
	var at := Vector2(0.0, side * step_offset)
	draw_colored_polygon(_oval(at + Vector2(boot_size.x * 0.25, 0.0), boot_size * Vector2(0.55, 0.5)), color)
	draw_colored_polygon(_oval(at - Vector2(boot_size.x * 0.5, 0.0), boot_size * Vector2(0.3, 0.42)), color)


static func _oval(center: Vector2, radius: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 10:
		var a := TAU * i / 10.0
		points.append(center + Vector2(cos(a) * radius.x, sin(a) * radius.y))
	return points

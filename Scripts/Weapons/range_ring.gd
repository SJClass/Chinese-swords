class_name RangeRing
extends Node2D
## A defender's firing range (WeaponPlacementManager): a dashed amber circle with a
## faint fill, drawn in world space (not scaled), and an inner ring for a minimum
## range. Shown under the drag preview while placing, and for a moment when a placed
## defender is tapped.

@export var color := Color(0.96, 0.655, 0.102, 0.9)
@export var fill_color := Color(0.96, 0.655, 0.102, 0.1)
@export_range(1.0, 8.0, 0.5, "suffix:px") var width := 3.0
@export_range(8, 128, 1) var dashes := 48

var radius := 0.0:
	set(value):
		radius = maxf(value, 0.0)
		queue_redraw()
var min_radius := 0.0:
	set(value):
		min_radius = maxf(value, 0.0)
		queue_redraw()

var _hide_tween: Tween


## Range of a defender scene from its GameLevels.json entry ("Defenders", by scene file
## name): Vector2(maximum-firing-range, minimum-firing-range), world px; ZERO if unknown.
static func range_of_scene(scene_path: String) -> Vector2:
	var manager := (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"GameManager")
	if manager == null or not manager.has_method("get_unit_entry"):
		return Vector2.ZERO
	var entry: Dictionary = manager.get_unit_entry(scene_path.get_file())
	var reach: Variant = entry.get("maximum-firing-range")
	var inner: Variant = entry.get("minimum-firing-range")
	return Vector2(float(reach) if (reach is int or reach is float) else 0.0,
			float(inner) if (inner is int or inner is float) else 0.0)


## Range of a placed defender: its own reach (get_detection_reach) when it has one,
## else its JSON range.
static func range_of_defender(defender: Node) -> Vector2:
	var from_json := range_of_scene(String(defender.scene_file_path))
	if defender.has_method("get_detection_reach"):
		return Vector2(float(defender.call("get_detection_reach")), from_json.y)
	return from_json


## Shows the ring for `seconds`, then fades it.
func flash_for(seconds: float) -> void:
	if _hide_tween and _hide_tween.is_valid():
		_hide_tween.kill()
	visible = true
	modulate.a = 1.0
	_hide_tween = create_tween()
	_hide_tween.tween_interval(seconds)
	_hide_tween.tween_property(self, "modulate:a", 0.0, 0.3)
	_hide_tween.tween_callback(func() -> void: visible = false)


func _draw() -> void:
	if radius <= 0.0:
		return
	draw_circle(Vector2.ZERO, radius, fill_color)
	_draw_dashed(radius)
	if min_radius > 0.0 and min_radius < radius:
		_draw_dashed(min_radius)


func _draw_dashed(r: float) -> void:
	var step := TAU / dashes
	for i in dashes:
		var a := i * step
		draw_arc(Vector2.ZERO, r, a, a + step * 0.6, 6, color, width, true)

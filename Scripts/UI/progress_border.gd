@tool
class_name ProgressBorder
extends Control
## A rounded-rectangle outline that fills clockwise, starting at the top-left, to
## show progress (0..1). A dim track is drawn underneath the unfilled part.
## The line keeps border_width at any progress.

@export_range(0.0, 1.0, 0.001) var progress := 1.0:
	set(value):
		progress = clampf(value, 0.0, 1.0)
		queue_redraw()
@export_range(1.0, 12.0, 0.5, "suffix:px") var border_width := 3.0:
	set(value):
		border_width = value
		queue_redraw()
## Should match the card's corner radius.
@export_range(0.0, 64.0, 1.0, "suffix:px") var corner_radius := 10.0:
	set(value):
		corner_radius = value
		queue_redraw()
@export var progress_color := Color(0.76, 0.66, 0.42):
	set(value):
		progress_color = value
		queue_redraw()
@export var track_color := Color(0.09, 0.098, 0.059):
	set(value):
		track_color = value
		queue_redraw()
@export_range(2, 16, 1) var corner_segments := 6:
	set(value):
		corner_segments = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var path := _perimeter_path()
	if path.size() < 2:
		return
	draw_polyline(path, track_color, border_width, true)
	if progress <= 0.0:
		return
	var filled := _partial_path(path, progress)
	if filled.size() >= 2:
		draw_polyline(filled, progress_color, border_width, true)


## Closed outline along the middle of the border line, clockwise from the top-left
## end of the top edge.
func _perimeter_path() -> PackedVector2Array:
	var inset := border_width * 0.5
	var rect := Rect2(Vector2.ONE * inset, size - Vector2.ONE * border_width)
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return PackedVector2Array()
	var r := clampf(corner_radius - inset, 0.0, minf(rect.size.x, rect.size.y) * 0.5)
	var left := rect.position.x
	var top := rect.position.y
	var right := rect.end.x
	var bottom := rect.end.y

	var points := PackedVector2Array()
	points.append(Vector2(left + r, top))
	_append_arc(points, Vector2(right - r, top + r), r, -PI * 0.5, 0.0)
	_append_arc(points, Vector2(right - r, bottom - r), r, 0.0, PI * 0.5)
	_append_arc(points, Vector2(left + r, bottom - r), r, PI * 0.5, PI)
	_append_arc(points, Vector2(left + r, top + r), r, PI, PI * 1.5)
	return points


func _append_arc(points: PackedVector2Array, center: Vector2, radius: float, from: float, to: float) -> void:
	for i in corner_segments + 1:
		var angle := lerpf(from, to, float(i) / corner_segments)
		points.append(center + Vector2.from_angle(angle) * radius)


## The first `fraction` of the path's length.
func _partial_path(path: PackedVector2Array, fraction: float) -> PackedVector2Array:
	var total := 0.0
	for i in path.size() - 1:
		total += path[i].distance_to(path[i + 1])
	var remaining := total * fraction
	var result := PackedVector2Array([path[0]])
	for i in path.size() - 1:
		var segment := path[i].distance_to(path[i + 1])
		if segment >= remaining:
			result.append(path[i].lerp(path[i + 1], remaining / maxf(segment, 0.0001)))
			break
		result.append(path[i + 1])
		remaining -= segment
	return result

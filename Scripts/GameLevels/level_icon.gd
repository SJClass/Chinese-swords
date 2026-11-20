extends Control
## Small icon for the levels page (star, lock, check badge). Scripts use it through
##   const LevelIcon := preload("res://Scripts/GameLevels/level_icon.gd")
## (no global class name, so it never depends on the editor's class cache).
## Uses your artwork from
## ART_DIR when it exists (e.g. res://assets/ui/levels/star_filled.svg or .png),
## otherwise draws a crisp vector placeholder of the same size, so the page looks
## finished before the art arrives and swaps automatically when it does.

enum Kind { STAR_FILLED, STAR_EMPTY, LOCK, CHECK }

const SCRIPT_PATH := "res://Scripts/GameLevels/level_icon.gd"
const ART_DIR := "res://assets/ui/levels/"
const ART_NAMES := {
	Kind.STAR_FILLED: "star_filled",
	Kind.STAR_EMPTY: "star_empty",
	Kind.LOCK: "icon_lock",
	Kind.CHECK: "icon_check",
}
const AMBER := Color(0.91, 0.604, 0.035)
const DARK := Color(0.1, 0.09, 0.06)
const GREY := Color(0.55, 0.55, 0.52)

@export var kind := Kind.STAR_FILLED:
	set(value):
		kind = value
		_texture = find_art(ART_NAMES[kind])
		queue_redraw()

var _texture: Texture2D


static func create(icon_kind: Kind, icon_size: float) -> Control:
	var icon: Control = load(SCRIPT_PATH).new()
	icon.kind = icon_kind
	icon.custom_minimum_size = Vector2.ONE * icon_size
	icon.size = icon.custom_minimum_size
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## Your art file `name` (.svg or .png) from ART_DIR, or null.
static func find_art(art_name: String) -> Texture2D:
	for extension in ["svg", "png", "webp"]:
		var path := "%s%s.%s" % [ART_DIR, art_name, extension]
		if ResourceLoader.exists(path):
			return load(path)
	return null


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	if _texture:
		draw_texture_rect(_texture, box, false)
		return
	var center := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	match kind:
		Kind.STAR_FILLED:
			draw_colored_polygon(_star(center, r * 0.95), AMBER)
		Kind.STAR_EMPTY:
			var points := _star(center, r * 0.9)
			points.append(points[0])
			draw_polyline(points, GREY, maxf(1.5, r * 0.1), true)
		Kind.CHECK:
			draw_circle(center, r, AMBER)
			draw_circle(center, r * 0.8, DARK, false, maxf(1.5, r * 0.08), true)
			draw_polyline(PackedVector2Array([center + Vector2(-0.42, 0.02) * r, center + Vector2(-0.12, 0.32) * r,
					center + Vector2(0.45, -0.3) * r]), DARK, maxf(2.0, r * 0.18), true)
		Kind.LOCK:
			draw_circle(center, r, DARK)
			draw_circle(center, r * 0.92, GREY, false, maxf(1.5, r * 0.07), true)
			var body := Rect2(center + Vector2(-0.36, -0.08) * r, Vector2(0.72, 0.56) * r)
			draw_rect(body, GREY)
			draw_arc(center + Vector2(0, -0.1) * r, r * 0.24, PI, TAU, 16, GREY, maxf(2.0, r * 0.11), true)


static func _star(center: Vector2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 10:
		var angle := -PI * 0.5 + i * PI / 5.0
		points.append(center + Vector2.from_angle(angle) * (radius if i % 2 == 0 else radius * 0.42))
	return points

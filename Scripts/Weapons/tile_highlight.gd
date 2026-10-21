class_name TileHighlight
extends Node2D
## Draws the placement tile highlight: a filled, outlined rectangle that turns
## green/red for valid/invalid placement.

@export var fill_alpha := 0.28
@export var outline_width := 3.0

var _rect := Rect2()
var _color := Color.GREEN


## `rect` is in this node's own (local) space.
func show_rect(rect: Rect2, color: Color) -> void:
	_rect = rect
	_color = color
	visible = true
	queue_redraw()


func clear() -> void:
	visible = false


func _draw() -> void:
	draw_rect(_rect, Color(_color, fill_alpha), true)
	draw_rect(_rect, Color(_color, 0.9), false, outline_width)

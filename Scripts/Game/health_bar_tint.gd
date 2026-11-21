extends Node
## Colours every unit health bar by how much health is left (game.gd adds one of
## these): green above good_share, amber above warning_share, red below. A unit health
## bar is a ProgressBar whose parent is a unit (a Node2D with max_health: enemies and
## defenders); HUD bars are left alone. Each bar gets its own copy of its fill style.

@export var good_color := Color("7fbf3f")
@export var warning_color := Color("f5a71a")
@export var danger_color := Color("e24b4a")
@export_range(0.0, 1.0, 0.01) var good_share := 0.6
@export_range(0.0, 1.0, 0.01) var warning_share := 0.3


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)


## Bars already in the tree (units placed before this node).
func tint_existing(root: Node) -> void:
	for bar in root.find_children("*", "ProgressBar", true, false):
		_on_node_added(bar)


func _on_node_added(node: Node) -> void:
	if not node is ProgressBar or node.has_meta(&"health_tint"):
		return
	var unit := node.get_parent()
	if not (unit is Node2D and "max_health" in unit):
		return
	var bar := node as ProgressBar
	bar.set_meta(&"health_tint", true)
	var fill := bar.get_theme_stylebox("fill")
	if not fill is StyleBoxFlat:
		return
	bar.add_theme_stylebox_override("fill", fill.duplicate())
	bar.value_changed.connect(func(_v: float) -> void: _tint(bar))
	bar.changed.connect(func() -> void: _tint(bar))
	_tint.call_deferred(bar)


func _tint(bar: ProgressBar) -> void:
	if not is_instance_valid(bar):
		return
	var style := bar.get_theme_stylebox("fill") as StyleBoxFlat
	if style == null:
		return
	var span := bar.max_value - bar.min_value
	var share := (bar.value - bar.min_value) / span if span > 0.0 else 1.0
	style.bg_color = good_color if share > good_share else (warning_color if share > warning_share else danger_color)

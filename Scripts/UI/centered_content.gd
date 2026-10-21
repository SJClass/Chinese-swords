extends Node2D
## Keeps its children's 1920x1080 design area centred on screens of other shapes
## (ScreenFit), following window and screen changes.


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	position = ScreenFit.design_offset(self)

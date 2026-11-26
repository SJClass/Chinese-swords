extends TextureButton
## The shovel (RemoveButton.tscn), bottom right of the battle screen above the speed
## button: pick it up to remove one of your defenders. Press it and drag onto a
## defender, or tap it and then tap a defender; the defender's creation cost x the
## share of health it has left goes back to the supply (WeaponPlacementManager's
## remove_defender). Tapping it again (or Esc / right-click) puts it down.
## It is placed in game.tscn (Screen/RemoveButton): move or resize it there. game.gd
## calls watch() with the placement manager.

const NORMAL := preload("res://assets/UI/HUD/shovel_button_normal.svg")
const ACTIVE := preload("res://assets/UI/HUD/shovel_button_active.svg")
## The off look (no defender to remove): the normal button, greyed.
const OFF_MODULATE := Color(0.62, 0.62, 0.62, 0.8)

var _manager: Node
## The scale set in the scene (the active look grows it a little).
var _rest_scale := Vector2.ONE


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_rest_scale = scale
	_set_active(false)
	_set_available(false)
	button_down.connect(_on_button_down)


func watch(manager: Node) -> void:
	_manager = manager
	if manager == null:
		return
	manager.connect("removal_started", _set_active.bind(true))
	manager.connect("removal_cancelled", _set_active.bind(false))
	manager.connect("defender_removed", func(_weapon, _refund) -> void: _set_active(false))
	manager.connect("removable_changed", _set_available)
	_set_available(bool(manager.call("has_removable_defender")))


func _on_button_down() -> void:
	if _manager == null:
		return
	if _manager.call("is_removing"):
		_manager.call("cancel_removal")
	else:
		_manager.call("start_removal")


func _set_active(on: bool) -> void:
	texture_normal = ACTIVE if on else NORMAL
	texture_hover = texture_normal
	texture_pressed = texture_normal
	pivot_offset = size * 0.5
	scale = _rest_scale * (1.08 if on else 1.0)


func _set_available(any: bool) -> void:
	disabled = not any
	modulate = Color.WHITE if any else OFF_MODULATE
	if not any and _manager and _manager.call("is_removing"):
		_manager.call("cancel_removal")

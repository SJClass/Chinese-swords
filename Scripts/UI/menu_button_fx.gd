class_name MenuButtonFX
extends RefCounted
## Hover and press feedback for menu Buttons: a slight grow on hover, a squeeze while
## pressed. The Buttons' looks (normal / hover / pressed StyleBoxes, colours, font)
## come from Game_theme.tres or the scene; this only adds the scale motion.
##   MenuButtonFX.attach($Button_Resume)

const HOVER_SCALE := 1.03
const PRESS_SCALE := 0.97
const TIME := 0.08


static func attach(button: BaseButton, hover_scale := HOVER_SCALE, press_scale := PRESS_SCALE) -> void:
	if button == null or button.has_meta(&"menu_button_fx"):
		return
	button.set_meta(&"menu_button_fx", true)
	var centre := func(): button.pivot_offset = button.size * 0.5
	button.resized.connect(centre)
	centre.call()
	button.mouse_entered.connect(func(): _scale_to(button, hover_scale))
	button.mouse_exited.connect(func(): _scale_to(button, 1.0))
	button.button_down.connect(func(): _scale_to(button, press_scale))
	button.button_up.connect(func():
		_scale_to(button, hover_scale if button.is_hovered() else 1.0))


static func _scale_to(button: BaseButton, value: float) -> void:
	if not button.is_inside_tree():
		return
	var tween := button.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(button, "scale", Vector2.ONE * value, TIME)

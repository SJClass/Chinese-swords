extends Button
## Battle speed button (SpeedButton.tscn), bottom-right of the battle screen. game.gd
## owns the speed: a press calls game.cycle_battle_speed() (1x -> 1.5x -> 2x -> 1x),
## which updates this button through set_speed(). SPACE does the same on PC.
## It sits on its own in the Screen layer (outside every container), so the wave bar
## and progress bars never move.

const AMBER := Color(0.96, 0.655, 0.102)
const NORMAL := Color(0.91, 0.894, 0.847)


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	set_speed(1.0)


## Shows `speed` ("1x", "1.5x", "2x"); amber when the battle runs faster than normal.
func set_speed(speed: float) -> void:
	text = ("%dx" % int(speed)) if is_equal_approx(speed, roundf(speed)) else ("%.1fx" % speed)
	var color := AMBER if speed > 1.0 else NORMAL
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		add_theme_color_override(state, color)

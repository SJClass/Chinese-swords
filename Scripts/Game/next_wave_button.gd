extends Button
## "Send next wave" button (NextWaveButton.tscn): an upright strip on the left edge of the
## battle screen, where the waves enter (rotated -90 degrees, so its text reads bottom to
## top; game.gd centres it on the play area). It shows the countdown to the next wave and,
## when the wave may be sent early, the Supply bonus for doing so:
##
##   deployment (before wave 1)        "WAVE 1 IN 20s"     / "START NOW +N"
##   wave still spawning               "NEXT WAVE IN 42s"    (disabled, faded to
##                                     spawning_opacity and click-through, so the enemies
##                                     entering behind it stay visible)
##   wave all out, enemies alive       "NEXT WAVE IN 12s"  / "SEND NOW +N"
##   gap between two waves             "NEXT WAVE IN 5s"   / "SEND NOW +N"
##   last wave, or nothing to wait for  hidden
##
## The WaveDirector owns the countdown (get_countdown()); WarScene pays the bonus
## (send_next_wave_now(), get_early_wave_bonus()). game.gd adds this button to the Screen
## layer, calls watch() and connects `pressed`. Looks (size, place, font) live in the scene.

## Seconds between two refreshes of the text.
const REFRESH_INTERVAL := 0.1
## Seconds the strip takes to fade out or back in.
const FADE_TIME := 0.2

## How opaque the strip is while the running wave is still spawning (it can't be pressed
## then, and enemies are entering behind it). 1 = never fades.
@export_range(0.0, 1.0, 0.05) var spawning_opacity := 0.35

var _war_scene: Node
var _director: Node
var _since_refresh := 0.0
var _shown_text := ""
var _faded := false
var _fade_tween: Tween


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	visible = false
	set_process(false)


## Follows `war_scene` (Scripts/War/war_scene.gd) and its WaveDirector.
func watch(war_scene: Node) -> void:
	_war_scene = war_scene
	_director = war_scene.get("wave_director") if war_scene else null
	set_process(_director != null and _director.has_method("get_countdown"))
	_refresh()


func _process(delta: float) -> void:
	_since_refresh += delta
	if _since_refresh >= REFRESH_INTERVAL:
		_since_refresh = 0.0
		_refresh()


func _refresh() -> void:
	if not is_instance_valid(_director) or not _director.has_method("get_countdown"):
		visible = false
		return
	var countdown: Dictionary = _director.get_countdown()
	var kind: String = countdown.get("kind", "none")
	if kind == "none":
		visible = false
		return
	var seconds := maxi(ceili(float(countdown.get("seconds", 0.0))), 0)
	var can_send: bool = countdown.get("can_send", false)
	var line := ("WAVE %d IN %ds" % [int(countdown.get("next_index", 0)) + 1, seconds]) if kind == "deploy" \
			else "NEXT WAVE IN %ds" % seconds
	if can_send:
		var bonus := 0.0
		if is_instance_valid(_war_scene) and _war_scene.has_method("get_early_wave_bonus"):
			bonus = float(_war_scene.get_early_wave_bonus())
		line += "\n%s +%d" % ["START NOW" if kind == "deploy" else "SEND NOW", roundi(bonus)]
	visible = true
	disabled = not can_send
	_set_faded(not can_send)
	if line != _shown_text:
		_shown_text = line
		text = line


## Faded = see-through and ignoring the mouse (while a wave is spawning); otherwise
## fully opaque and clickable. Fades only when the state changes.
func _set_faded(faded: bool) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE if faded else Control.MOUSE_FILTER_STOP
	if faded == _faded:
		return
	_faded = faded
	if _fade_tween and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "modulate:a", spawning_opacity if faded else 1.0, FADE_TIME)

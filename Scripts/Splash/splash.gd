extends Node2D
## Opening splash (scenes/Splash/Splash.tscn, the project's main scene): plays the
## cinematic intro (scenes/Teaser/Teaser.tscn, the same scene as the teaser
## video, without its "COMING SOON / STAY TUNED" lines), then (or on any tap / click /
## key once its opening title has played: the title itself can't be skipped) opens the
## landing page through SceneManager and clears the back-history, so the splash is
## never returned to.

const NEXT_SCENE := "res://scenes/LandingPage.tscn"
const TEASER_SCENE := preload("res://scenes/Teaser/Teaser.tscn")

var teaser: Node
var _leaving := false


func _ready() -> void:
	teaser = TEASER_SCENE.instantiate()
	teaser.set("quit_at_end", false)  # the splash moves on instead of quitting
	teaser.set("show_coming_soon", false)  # an intro: no "COMING SOON / STAY TUNED"
	add_child(teaser)
	if teaser.has_signal("finished"):
		teaser.connect("finished", _leave.bind(true))


func _unhandled_input(event: InputEvent) -> void:
	# The opening title can't be skipped: only the teaser after it.
	if teaser == null or not teaser.get("intro_done"):
		return
	var tap: bool = (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed
	if tap or (event is InputEventKey and event.pressed and not event.echo):
		get_viewport().set_input_as_handled()
		_leave()


## Opens the landing page (once) and forgets the splash in the back-history. At the
## natural end the intro's last frame already is the landing page, so the change is
## instant (no fade); a skip uses the usual fade.
func _leave(seamless := false) -> void:
	if _leaving:
		return
	_leaving = true
	if seamless:
		SceneManager.transitions_enabled = false
	SceneManager.scene_changed.connect(func(_c, _p):
		SceneManager.transitions_enabled = true
		SceneManager.clear_history(), CONNECT_ONE_SHOT)
	SceneManager.change_scene(NEXT_SCENE)

extends Node2D
## Opening splash (scenes/Splash/Splash.tscn, the project's main scene): plays the
## cinematic intro (scenes/Teaser/Teaser.tscn, the same scene as the teaser
## video, without its "COMING SOON / STAY TUNED" lines), then (or on any tap / click /
## key once its opening title has played: the title itself can't be skipped) opens the
## landing page through SceneManager and clears the back-history, so the splash is
## never returned to.
## Its end card is a picture of the landing page whose menu fades in before the hand-over:
## clicking one of those menu items opens that item's page directly (as the landing page
## would), instead of only skipping to the landing page and needing a second click.

const NEXT_SCENE := "res://scenes/LandingPage.tscn"
## The end card's menu rows (in the landing page copy) and the pages they open: the same
## as Scripts/landing_page.gd.
const MENU := [
	["UI/Panel/VBoxContainer/HBoxContainer/Button_NewGame", "res://scenes/GameLevels/GameLevels.tscn"],
	["UI/Panel/VBoxContainer/HBoxContainer2/Button_UnitsTowers", "res://scenes/Game Admin Panel/GameAdminPanel.tscn"],
	["UI/Panel/VBoxContainer/HBoxContainer3/Button_Levels", "res://scenes/GameLevels/GameLevels.tscn"],
]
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
		var target := _menu_item_at(event.position) if tap else ""
		if target != "":
			if target == "res://scenes/ZGame/game.tscn":
				GameLevelData.select_first_sub_level()  # as the landing page's New Game does
			_go(target)
		else:
			_leave()


## The page of the end card's menu item at `point` (screen), once that menu is showing;
## "" otherwise.
func _menu_item_at(point: Vector2) -> String:
	var landing: Node = teaser.get("landing") if teaser else null
	if landing == null:
		return ""
	for item: Array in MENU:
		var label := landing.get_node_or_null(item[0]) as Control
		if label == null or label.get_parent().modulate.a < 0.5 or not label.is_visible_in_tree():
			continue
		if label.get_global_rect().grow(16.0).has_point(point):
			return item[1]
	return ""


## Opens the landing page (once). At the natural end the intro's last frame already is
## the landing page, so the change is instant (no fade); a skip uses the usual fade.
func _leave(seamless := false) -> void:
	_go(NEXT_SCENE, seamless)


## Opens `scene` (once) and forgets the splash in the back-history (inner pages fall back
## to the landing page). The clean-up is connected to SceneManager itself, not to this
## splash, which is freed by the change before the signal arrives.
func _go(scene: String, seamless := false) -> void:
	if _leaving:
		return
	_leaving = true
	SceneManager.scene_changed.connect(SceneManager.clear_history.unbind(2), CONNECT_ONE_SHOT)
	if seamless:
		SceneManager.transitions_enabled = false
	SceneManager.change_scene(scene)  # an instant change happens right here
	SceneManager.transitions_enabled = true

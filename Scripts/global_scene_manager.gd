extends Node
## Global scene navigation (autoload "SceneManager").
##
## The one place where the game changes scenes. It tracks the current scene, the
## previous scene and a back-history stack, and ignores navigation requests while a
## transition is still running (double clicks, rapid taps, repeated calls).
##
## Navigation only: no gameplay state is kept here.
##
##   SceneManager.change_scene("res://scenes/ZGame/game.tscn")   # forward
##   SceneManager.go_back()                                # back to the previous scene
##   SceneManager.replace_scene("res://scenes/ZGame/game.tscn")  # forward, leaving no way back
##                                                         # to the scene being left
##   SceneManager.restart_current_scene()                  # fresh copy, history untouched
##
## Forward navigation pushes the scene being left onto the history; going back pops
## it, so back-and-forth never piles up duplicate entries:
##   LandingPage -> game -> Levels      history [LandingPage, game]
##   go_back()  -> game                 history [LandingPage]
##   go_back()  -> LandingPage          history []
## Restarting reloads the current scene without touching the history. Replacing goes
## forward without recording the scene being left, so going back skips it:
##   Levels -> WeaponSelector -> replace_scene(game)   history [.., Levels]
##   go_back()  -> Levels
##
## Every change is animated: the screen fades to dark, the scene changes, and the
## new scene fades in. The overlay swallows clicks while it runs.
##
## Navigation works while the game is paused (e.g. from a pause menu): the scene
## being left stays frozen during the fade, and every new scene starts unpaused.

## A transition finished; the new scene is current.
signal scene_changed(current: String, previous: String)

var current_scene_path: String = ""
var previous_scene_path: String = ""
## Scenes to return to with go_back(), oldest first.
var scene_history: Array[String] = []
## True from the moment a change is requested until the new scene is in the tree.
var is_transitioning: bool = false

## Fade every scene change (off = instant change).
var transitions_enabled := true
## Seconds for each half of the transition (fade out, then fade in).
var fade_duration := 0.3
var fade_color := Color(0.06, 0.07, 0.04)

enum Move { FORWARD, BACK, RESTART, REPLACE }

var _pending_path := ""
var _pending_move := Move.FORWARD
var _fade_layer: CanvasLayer
var _fade_rect: ColorRect
var _fade_tween: Tween


func _ready() -> void:
	# Keep fading and navigating while the SceneTree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().scene_changed.connect(_on_tree_scene_changed)
	_create_fade_overlay()
	# The menus' background music lives here too, so it survives every scene change.
	var music: Node = preload("res://Scripts/Audio/background_music.gd").new()
	music.name = "BackgroundMusic"
	add_child(music)
	# The startup scene isn't in the tree yet while autoloads are readied.
	_detect_initial_scene.call_deferred()


## Goes forward to `scene_path`; the scene being left can be returned to with go_back().
func change_scene(scene_path: String) -> void:
	if scene_path == current_scene_path:
		return  # already there; no duplicate instance
	_navigate(scene_path, Move.FORWARD)


## Goes forward to `scene_path` without recording the scene being left: go_back() from
## there returns to the scene before it (e.g. the weapon selector is skipped on the way
## back from the game).
func replace_scene(scene_path: String) -> void:
	if scene_path == current_scene_path:
		return
	_navigate(scene_path, Move.REPLACE)


## Returns to the previous scene in the history (does nothing if there is none).
func go_back() -> void:
	if not can_go_back():
		push_warning("SceneManager: no previous scene to go back to.")
		return
	_navigate(scene_history.back(), Move.BACK)


## Reloads the current scene from scratch (its normal _ready() setup runs again).
## The back-history stays as it is.
func restart_current_scene() -> void:
	if current_scene_path == "":
		_detect_initial_scene()
	if current_scene_path == "":
		push_warning("SceneManager: the current scene has no file to restart from.")
		return
	_navigate(current_scene_path, Move.RESTART)


func get_current_scene() -> String:
	return current_scene_path


func get_previous_scene() -> String:
	return previous_scene_path


func can_go_back() -> bool:
	return not scene_history.is_empty()


## Forgets the back-history (e.g. after finishing a game); the current scene is kept.
func clear_history() -> void:
	scene_history.clear()
	previous_scene_path = ""


func _navigate(scene_path: String, move: Move) -> void:
	if is_transitioning:
		return  # a change is already under way: ignore repeats
	if not _is_valid_scene(scene_path):
		return
	is_transitioning = true
	_pending_path = scene_path
	_pending_move = move
	if transitions_enabled:
		_fade_to(1.0, _change_to_pending_scene)
	else:
		_change_to_pending_scene()


## Second step of a navigation, once the screen is dark (or straight away).
func _change_to_pending_scene() -> void:
	var error := get_tree().change_scene_to_file(_pending_path)
	if error != OK:
		push_error("SceneManager: could not change to '%s' (%s)." % [_pending_path, error_string(error)])
		is_transitioning = false
		_pending_path = ""
		_fade_to(0.0)


## The new scene is in the tree: commit the navigation.
func _on_tree_scene_changed() -> void:
	# A pause belongs to the scene that was left; the new one always starts running.
	get_tree().paused = false
	if not is_transitioning:
		_detect_initial_scene()  # a change made outside SceneManager
		return
	var left := current_scene_path
	match _pending_move:
		Move.BACK:
			scene_history.pop_back()
		Move.FORWARD:
			if left != "":
				scene_history.append(left)
	current_scene_path = _pending_path
	previous_scene_path = scene_history.back() if can_go_back() else ""
	is_transitioning = false
	_pending_path = ""
	scene_changed.emit(current_scene_path, previous_scene_path)
	_fade_in_when_settled()


## A heavy scene makes its first frames long; a fade started then would jump. Wait
## until frames are back to normal (or a few frames at most) before revealing it.
func _fade_in_when_settled() -> void:
	for i in 6:
		await get_tree().process_frame
		if i >= 1 and get_process_delta_time() < 0.05:
			break
	if not is_transitioning:
		_fade_to(0.0)


# --- Transition animation ----------------------------------------------------

## A full-screen rect above every scene (its own CanvasLayer on top of the stack).
func _create_fade_overlay() -> void:
	_fade_layer = CanvasLayer.new()
	_fade_layer.name = "SceneTransition"
	_fade_layer.layer = 128
	add_child(_fade_layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = fade_color
	_fade_rect.modulate.a = 0.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_layer.add_child(_fade_rect)


## Fades the overlay to `alpha` (1 = covered), then calls `on_done`. While the
## overlay is visible it blocks input to the scene underneath.
func _fade_to(alpha: float, on_done := Callable()) -> void:
	if _fade_tween:
		_fade_tween.kill()
	# Fading in while the screen is already clear (e.g. after an instant change): nothing
	# to animate, so the new scene must not be blocked for the length of a fade.
	if alpha <= 0.0 and _fade_rect.modulate.a <= 0.0:
		_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if on_done.is_valid():
			on_done.call()
		return
	_fade_rect.color = fade_color
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var duration := fade_duration if transitions_enabled else 0.0
	_fade_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_fade_tween.tween_property(_fade_rect, "modulate:a", alpha, duration)
	if alpha <= 0.0:
		_fade_tween.tween_callback(func(): _fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE)
	if on_done.is_valid():
		_fade_tween.tween_callback(on_done)


func _detect_initial_scene() -> void:
	var scene := get_tree().current_scene
	if scene and scene.scene_file_path != "":
		current_scene_path = scene.scene_file_path


func _is_valid_scene(scene_path: String) -> bool:
	if not scene_path.begins_with("res://") or not ResourceLoader.exists(scene_path, "PackedScene"):
		push_error("SceneManager: '%s' is not a scene in the project." % scene_path)
		return false
	# Web builds are case-sensitive, desktop filesystems often aren't: catch a wrong
	# casing here instead of only in the browser.
	var files := ResourceLoader.list_directory(scene_path.get_base_dir())
	if not files.is_empty() and not files.has(scene_path.get_file()):
		push_error("SceneManager: '%s' doesn't match the file name's exact casing." % scene_path)
		return false
	return true

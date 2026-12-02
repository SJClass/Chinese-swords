extends CanvasLayer
## Settings page (scenes/Settings/Settings.tscn). Every line is a SettingRow node under
## Window/HBox/Main/Scroll/Pages/Page_<Tab>, editable in the editor; the rows read and
## write the Settings autoload themselves. This script switches tabs, saves, resets a
## tab to its defaults, locks the rows of LOCKED_WHILE_ON and runs the DATA tab.
##
## Opened two ways:
##   - as a page (landing page, levels page): SceneManager.change_scene(SCENE);
##     ‹ BACK saves and goes back.
##   - over the paused battle: game.gd instantiates it and calls open_overlay();
##     ‹ BACK saves and closes it (the pause menu shows again).

const SCENE := "res://scenes/Settings/Settings.tscn"
const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
## Tab -> the Settings section RESET DEFAULTS restores ("" = nothing to reset).
const SECTIONS := {"Audio": "audio", "Display": "display", "Gameplay": "gameplay", "Controls": "", "Accessibility": "accessibility", "Data": ""}

@onready var background: Node = get_node_or_null("Background")
@onready var dimmer: Control = $Dimmer
@onready var tabs: VBoxContainer = $Root/Window/HBox/Tabs
@onready var pages: Control = $Root/Window/HBox/Main/Scroll/Pages
@onready var scroll: ScrollContainer = $Root/Window/HBox/Main/Scroll
@onready var button_back: Button = $Root/Header/Button_Back
@onready var button_reset: Button = $Root/Window/HBox/Main/Footer/HBox/Button_Reset
@onready var button_apply: Button = $Root/Window/HBox/Main/Footer/HBox/Button_Apply

## Rows that only count while a toggle is OFF: row (under Pages) -> that toggle's
## Settings key. While the toggle is ON the row is dimmed and can't be changed.
const LOCKED_WHILE_ON := {"Page_Gameplay/Row_IntroVideo": "gameplay/intro_random"}

## Rows shown only while a choice has one value: row (under Pages) -> [Settings key,
## value]. The ground list shows once "Default" is chosen for the ground.
const SHOWN_WHILE := {"Page_Display/Row_TileMap": ["display/tile_map_mode", 1]}

var is_overlay := false
var current_tab := "Audio"
var _reset_armed := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for button in tabs.get_children():
		if button is Button:
			var tab_name := String(button.name).trim_prefix("Tab_")
			button.toggle_mode = true
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(show_tab.bind(tab_name))
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button_back.pressed.connect(close)
	button_reset.pressed.connect(_reset_tab)
	button_apply.pressed.connect(_apply)
	for button in [button_back, button_reset, button_apply]:
		MenuButtonFX.attach(button)
	_setup_data_tab()
	var replay := pages.get_node_or_null(^"Page_Gameplay/Row_ReplayTraining")
	if replay:
		replay.connect("action_pressed", _on_replay_training)
		_style_amber(replay)
	var settings := get_node_or_null(^"/root/Settings")
	if settings:
		settings.connect("changed", _update_locks.unbind(2))
	_update_locks()
	show_tab(current_tab)


## Over the paused battle: no page background, the battle shows dimmed behind.
func open_overlay() -> void:
	is_overlay = true
	layer = 60
	if background:
		background.visible = false
	dimmer.visible = true


func show_tab(tab_name: String) -> void:
	current_tab = tab_name
	for page in pages.get_children():
		(page as CanvasItem).visible = page.name == "Page_" + tab_name
	for button in tabs.get_children():
		if button is Button:
			var on: bool = button.name == "Tab_" + tab_name
			button.set_pressed_no_signal(on)  # its looks per state are in the scene
	button_reset.disabled = SECTIONS.get(tab_name, "") == ""
	scroll.scroll_vertical = 0


## Saves and leaves: back to the previous page, or closes the overlay.
func close() -> void:
	_settings_call("save")
	if is_overlay:
		queue_free()
	elif SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)


func _apply() -> void:
	_settings_call("save")
	var text := button_apply.text
	button_apply.text = "SAVED"
	get_tree().create_timer(0.9, true).timeout.connect(func() -> void:
		if is_instance_valid(button_apply):
			button_apply.text = text)


func _reset_tab() -> void:
	var section: String = SECTIONS.get(current_tab, "")
	if section == "":
		return
	_settings_call("reset_section", [section])
	for row in _rows(pages.get_node("Page_" + current_tab)):
		row.call("refresh")


## Locks / unlocks the rows of LOCKED_WHILE_ON to match their toggles, and shows /
## hides the rows of SHOWN_WHILE to match their choices.
func _update_locks() -> void:
	var settings := get_node_or_null(^"/root/Settings")
	for path: String in LOCKED_WHILE_ON:
		var row := pages.get_node_or_null(path)
		if row and settings:
			row.set("locked", bool(settings.call("get_value", LOCKED_WHILE_ON[path])))
	for path: String in SHOWN_WHILE:
		var row := pages.get_node_or_null(path) as CanvasItem
		if row and settings:
			var was := row.visible
			row.visible = settings.call("get_value", SHOWN_WHILE[path][0]) == SHOWN_WHILE[path][1]
			if row.visible and not was:
				row.call("refresh")


# --- DATA tab ----------------------------------------------------------------------

func _setup_data_tab() -> void:
	var page := pages.get_node_or_null("Page_Data")
	if page == null:
		return
	var cleared := 0
	var total := 0
	var stars := 0
	var max_stars := 0
	var data := GameLevelData.get_shared()
	if data and data.ok:
		for i in data.levels.size():
			var progress := data.get_stage_progress(i)
			cleared += int(progress.cleared)
			total += int(progress.total)
			stars += int(progress.stars)
			max_stars += int(progress.max_stars)
	_set_info(page, "Row_Missions", "%d / %d" % [cleared, total])
	_set_info(page, "Row_Stars", "%d / %d" % [stars, max_stars])
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	_set_info(page, "Row_Version", (version if version != "" else "dev") + (" (editor)" if OS.has_feature("editor") else ""))
	var reset := page.get_node_or_null("Row_ResetProgress")
	if reset:
		if GameManager.uses_project_file:
			reset.call("set_action_text", "DISABLED IN EDITOR")
			reset.call("set_action_disabled", true)
		elif not reset.is_connected("action_pressed", _on_reset_progress):
			reset.connect("action_pressed", _on_reset_progress)


func _on_reset_progress(row: Control) -> void:
	if not _reset_armed:
		_reset_armed = true
		row.call("set_action_text", "TAP AGAIN TO CONFIRM")
		get_tree().create_timer(3.0, true).timeout.connect(func() -> void:
			if is_instance_valid(row) and _reset_armed:
				_reset_armed = false
				row.call("set_action_text", "RESET"))
		return
	_reset_armed = false
	var done: bool = GameManager.reset_progress()
	row.call("set_action_text", "PROGRESS RESET" if done else "RESET FAILED")
	_setup_data_tab()


## Replay training: the training switched on and every order unseen, so missions 1-1
## and 1-2 teach again (saved with the page, on Back or Apply).
func _on_replay_training(row: Control) -> void:
	_settings_call("set_value", ["gameplay/tutorial", true])
	_settings_call("set_value", ["gameplay/tutorial_seen", 0])
	var training := pages.get_node_or_null(^"Page_Gameplay/Row_Hints")
	if training:
		training.call("refresh")
	row.call("set_action_text", "READY: PLAY 1-1")


## The row's ACTION button in amber (like an ON switch or APPLY) instead of the red
## used for Reset mission progress: replaying the training loses nothing.
func _style_amber(row: Control) -> void:
	var button := row.get_node_or_null(^"HBox/Action") as Button
	var on := row.get("style_segment_on") as StyleBoxFlat
	if button == null or on == null:
		return
	var hover := on.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.9529, 0.698, 0.2275, 1)
	for state in ["normal", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, on)
	button.add_theme_stylebox_override("hover", hover)
	var dark: Color = row.get("segment_on_color")
	for colour in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(colour, dark)
	button.custom_minimum_size.y = 44


func _set_info(page: Node, row_name: String, text: String) -> void:
	var row := page.get_node_or_null(row_name)
	if row:
		row.set("text_value", text)


func _rows(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	for child in node.get_children():
		if child.has_method("refresh"):
			out.append(child)
	return out


func _settings_call(method: String, args: Array = []) -> void:
	var settings := get_node_or_null(^"/root/Settings")
	if settings:
		settings.callv(method, args)

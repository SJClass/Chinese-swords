extends Node2D
## Units & Towers screen (UnitsList.tscn). Panel_Menu ("‹ MENU") goes back to the
## screen it was opened from through the global SceneManager (the landing page when
## there is no history), with the usual fade. The background (CommonBackground)
## centres itself; the list layout is stretched over the whole visible screen, kept
## clear of the notch, on any screen shape.
## The list (VBoxContainer_list) is built from GameLevels.json: every "enemies" entry,
## then every "Defenders" entry, in file order, one UnitListItems card each.

const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
const ITEM_SCENE := preload("res://scenes/UnitsList/UnitListItems.tscn")

@onready var panel_menu: Control = find_child("Panel_Menu", true, false)
@onready var layout: Control = $VBoxContainer
@onready var list_box: Container = find_child("VBoxContainer_list", true, false)


func _ready() -> void:
	_setup_menu_button()
	_fill_list()
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()


## One card per JSON entry: enemies first, then defenders.
func _fill_list() -> void:
	if list_box == null:
		push_warning("UnitsList: no VBoxContainer_list node found; the units list stays empty.")
		return
	for child in list_box.get_children():
		list_box.remove_child(child)
		child.queue_free()
	for entry in GameManager.get_enemies() + GameManager.get_defenders():
		if not entry is Dictionary:
			continue
		var item := ITEM_SCENE.instantiate()
		item.setup(entry)
		list_box.add_child(item)


## The layout covers the visible area (wider on iPhones, taller on iPads), kept clear
## of the left / right safe-area insets (the landscape notch), like the levels page.
func _fit_layout() -> void:
	var rect := ScreenFit.visible_rect(self)
	var inset := ScreenFit.safe_margins(self)
	layout.position = rect.position + Vector2(inset.x, 0.0)
	layout.size = rect.size - Vector2(inset.x + inset.z, 0.0)


func _setup_menu_button() -> void:
	if panel_menu == null:
		push_warning("UnitsList: no Panel_Menu node found; back navigation is unavailable.")
		return
	# Only the menu panel reacts; its label lets clicks through to it.
	panel_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel_menu.gui_input.connect(_on_panel_menu_gui_input)


func _on_panel_menu_gui_input(event: InputEvent) -> void:
	# Touch arrives here as an emulated left click (input_devices/pointing/emulate_mouse_from_touch);
	# raw touch is handled only when that emulation is off, so a tap triggers once.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		panel_menu.accept_event()
		go_back()


func go_back() -> void:
	if SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)

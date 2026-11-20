extends Node2D
## Weapon selector page (WeaponSelector.tscn): lists GameLevels.json entries as
## WeaponSelectorItem cards in HFlowContainer_defenders. The placeholder cards the scene
## has there for designing are removed first.
##
## Tabs: Panel_Defender and Panel_Enemy act as a two-way toggle. Tapping one makes it
## the active tab (amber, no border) and the other inactive (dark, grey 2 px border),
## with a smooth colour/border transition and a small press pulse, and fills the list:
##   Panel_Defender   "Defenders" (GameManager.get_defenders())
##   Panel_Enemy      "enemies"   (GameManager.get_enemies())
## Defender cards show lock / tick status from isEnabled / isSelected, and a tap on an
## enabled one toggles its isSelected (in memory). Enemy cards can't be selected to play
## (taps only show their details): they show TextureRect-tick when the chosen
## sub-level's Waves contain that enemy (an Enemy item with its EnemiesId, or with its
## SceneName as Name), otherwise TextureRect-tick-unselect.
## The page opens on Defenders.
##
## Details: the panel in ScrollContainer_details shows the weapon last tapped (the
## first one of the list when it is filled):
##   Label_title          WeaponName
##   TextureRect-icon     res://assets/Icons-weapons/<imageName>
##   Label2_description   Description, then each "perks" item on its own line
##
## Navigation (through the global SceneManager): Panel_Go_btn ("GO") saves the weapon
## selection (each entry's isSelected, to GameLevels.json through GameManager, when
## it changed) and then starts the game
## (game.tscn, the mission chosen on the Game Levels page) in this page's place, so
## going back from the game returns to Game Levels, not here; Panel_Menu goes back to
## the previous page (Game Levels when there is none).
##
## Badges: Label_defender_count shows how many Defenders are selected (isSelected
## true), kept up to date as cards are toggled; Label_Enemy_count shows the number of
## items in the Enemy array of the last wave of the chosen mission (the Levels entry and
## SubLevel picked on the Game Levels page: Levels -> SubLevel -> Waves[last] -> Enemy).
## At most MAX_SELECTED_DEFENDERS (8) can be selected: selecting one more is undone and
## DialogBoxOfWeponSelector.tscn explains why (GO is refused the same way if the file
## already has more selected).
##
## Screens of another shape (stretch aspect "expand", e.g. wider phones): the page's
## 1920x1080 layout (VBoxContainer2) stays centred and its dark backdrop (Panel) covers
## the whole screen (ScreenFit).

const ITEM_SCENE := preload("res://scenes/WeaponSelector/WeaponSelectorItem.tscn")
## Description + perks, as the Units list writes it.
const UnitListItem := preload("res://Scripts/UnitsList/unit_list_item.gd")
const ICON_DIR := "res://assets/Icons-weapons/"

enum Tab { DEFENDERS, ENEMIES }

const TAB_ACTIVE_BG := Color("e89a09")
const TAB_ACTIVE_BORDER := Color("e89a09")
const TAB_ACTIVE_BORDER_WIDTH := 0
const TAB_INACTIVE_BG := Color("1c170a")
const TAB_INACTIVE_BORDER := Color("778c8f92")
const TAB_INACTIVE_BORDER_WIDTH := 2
## Length of a tab's colour/border transition.
const TAB_TRANSITION := 0.25
## A press that moves farther than this before release is not a tap.
const TAP_SLOP := 14.0
const GAME_SCENE := "res://scenes/ZGame/game.tscn"
## Where Panel_Menu goes when there is no previous page (scene run on its own).
const FALLBACK_SCENE := "res://scenes/GameLevels/GameLevels.tscn"
const DIALOG_SCENE := preload("res://scenes/WeaponSelector/DialogBoxOfWeponSelector.tscn")
const MAX_SELECTED_DEFENDERS := 8
const TOO_MANY_DEFENDERS_MESSAGE := "You can select a maximum of %d defenders.\nDeselect one before choosing another."

@onready var defender_list: Container = find_child("HFlowContainer_defenders", true, false) as Container
## The details panel's parts (looked up inside it: the page header has a Label_title too).
@onready var details: Node = find_child("ScrollContainer_details", true, false)
@onready var detail_title: Label = details.find_child("Label_title", true, false) as Label if details else null
@onready var detail_icon: TextureRect = details.find_child("TextureRect-icon", true, false) as TextureRect if details else null
@onready var detail_description: Label = details.find_child("Label2_description", true, false) as Label if details else null
@onready var defender_tab: Panel = find_child("Panel_Defender", true, false) as Panel
@onready var enemy_tab: Panel = find_child("Panel_Enemy", true, false) as Panel
@onready var panel_menu: Control = find_child("Panel_Menu", true, false) as Control
@onready var panel_go: Control = find_child("Panel_Go_btn", true, false) as Control
@onready var defender_count_label: Label = find_child("Label_defender_count", true, false) as Label
@onready var enemy_count_label: Label = find_child("Label_Enemy_count", true, false) as Label
## The dark backdrop and the page layout (direct children of this node).
@onready var backdrop: Control = get_node_or_null("Panel") as Control
@onready var layout: Control = get_node_or_null("VBoxContainer2") as Control

var current_tab := Tab.DEFENDERS
## Each tab's own copy of its panel style (tweened on toggle).
var _tab_styles := {}
var _tab_tweens := {}
var _tab_press_at := {}
## The open message dialog, if any.
var _dialog: Node


func _ready() -> void:
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()
	for tab in [defender_tab, enemy_tab]:
		if tab == null:
			continue
		var style := tab.get_theme_stylebox("panel") as StyleBoxFlat
		if style:
			style = style.duplicate()
			tab.add_theme_stylebox_override("panel", style)
			_tab_styles[tab] = style
		tab.mouse_filter = Control.MOUSE_FILTER_STOP
		for child in tab.find_children("*", "Control", true, false):
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tab.gui_input.connect(_on_tab_gui_input.bind(tab))
	if defender_tab == null or enemy_tab == null:
		push_warning("WeaponSelector: Panel_Defender / Panel_Enemy missing; the list can't be switched.")
	_style_tabs(false)
	_make_button(panel_menu, go_back, "Panel_Menu")
	_make_button(panel_go, start_game, "Panel_Go_btn")
	update_counts()
	if defender_list == null:
		push_warning("WeaponSelector: HFlowContainer_defenders is missing; no weapons are listed.")
		return
	_populate()


## Centres the layout on the screen and stretches the backdrop over all of it.
func _fit_layout() -> void:
	if backdrop:
		var rect := ScreenFit.visible_rect(self)
		backdrop.position = rect.position
		backdrop.size = rect.size
	if layout:
		layout.position = ScreenFit.design_offset(self)


## Shows the Defenders or enemies list (and restyles the tabs).
func select_tab(tab: Tab) -> void:
	if tab == current_tab:
		return
	current_tab = tab
	_style_tabs(true)
	if defender_list:
		_populate()


func _populate() -> void:
	for child in defender_list.get_children():
		defender_list.remove_child(child)
		child.queue_free()
	var enemies := current_tab == Tab.ENEMIES
	var first: Dictionary = {}
	var mission := mission_enemies() if enemies else {}
	for entry in (GameManager.get_enemies() if enemies else GameManager.get_defenders()):
		if not entry is Dictionary:
			push_warning("WeaponSelector: a list entry isn't an object; skipped.")
			continue
		var item := ITEM_SCENE.instantiate()
		item.setup(entry, not enemies, _is_in_mission(entry, mission) if enemies else true)
		item.tapped.connect(_on_item_tapped)
		if not enemies:
			item.selection_toggled.connect(_on_selection_toggled.bind(item))
		defender_list.add_child(item)
		if first.is_empty():
			first = entry
	var scroll := _scroll_of(defender_list)
	if scroll:
		scroll.scroll_vertical = 0
		scroll.scroll_horizontal = 0
	if not first.is_empty():
		show_details(first)


func _on_item_tapped(item: Control) -> void:
	show_details(item.get_entry())


# --- Counts and the selection limit ----------------------------------------------

## A card's isSelected changed: one more than the limit is undone, with the dialog.
func _on_selection_toggled(_entry: Dictionary, selected: bool, item: Control) -> void:
	if selected and selected_defender_count() > MAX_SELECTED_DEFENDERS:
		item.toggle_selection()  # back to unselected; this comes back here with false
		show_message(TOO_MANY_DEFENDERS_MESSAGE % MAX_SELECTED_DEFENDERS)
		return
	update_counts()


## Number of Defenders entries with isSelected true.
func selected_defender_count() -> int:
	var count := 0
	for entry in GameManager.get_defenders():
		if entry is Dictionary and entry.get("isSelected") == true:
			count += 1
	return count


## Number of items in the Enemy array of the chosen mission's last wave (the
## SubLevel picked on the Game Levels page, as written in GameLevels.json). 0 when
## it has no waves.
func mission_enemy_count() -> int:
	var mission := GameLevelData.get_active_sub_level()
	var raw: Variant = mission.get("raw")
	if raw is Dictionary:
		var waves: Variant = raw.get("Waves")
		if not waves is Array or waves.is_empty() or not waves[-1] is Dictionary:
			return 0
		var enemies: Variant = waves[-1].get("Enemy")
		return enemies.size() if enemies is Array else 0
	# No raw entry: the normalised waves hold the same Enemy items as "units".
	var normalised: Array = mission.get("waves", [])
	return normalised[-1].get("units", []).size() if not normalised.is_empty() else 0


## The enemies the chosen mission's waves send: {"ids": EnemiesId values, "names":
## Name scene files}, from every Enemy item of every wave of its SubLevel (many items
## only have a Name).
func mission_enemies() -> Dictionary:
	var ids := {}
	var names := {}
	var raw: Variant = GameLevelData.get_active_sub_level().get("raw")
	var waves: Variant = raw.get("Waves") if raw is Dictionary else null
	if waves is Array:
		for wave in waves:
			var items: Variant = wave.get("Enemy") if wave is Dictionary else null
			if not items is Array:
				continue
			for item in items:
				if not item is Dictionary:
					continue
				var id: Variant = item.get("EnemiesId")
				if id is int or id is float:
					ids[int(id)] = true
				if item.get("Name") is String:
					names[item.Name] = true
	return {"ids": ids, "names": names}


## Whether an "enemies" entry is one of `mission`'s enemies (see mission_enemies()).
func _is_in_mission(entry: Dictionary, mission: Dictionary) -> bool:
	var id: Variant = entry.get("EnemiesId")
	if (id is int or id is float) and mission.get("ids", {}).has(int(id)):
		return true
	return mission.get("names", {}).has(entry.get("SceneName"))


## Refreshes both badges.
func update_counts() -> void:
	if defender_count_label:
		defender_count_label.text = str(selected_defender_count())
	if enemy_count_label:
		enemy_count_label.text = str(mission_enemy_count())


## Opens DialogBoxOfWeponSelector with `text` (replacing one already open).
func show_message(text: String) -> void:
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = DIALOG_SCENE.instantiate()
	add_child(_dialog)
	_dialog.show_message(text)


## Fills the details panel with one Defenders / enemies entry.
func show_details(entry: Dictionary) -> void:
	if detail_title:
		detail_title.text = str(entry.get("WeaponName", ""))
	if detail_icon:
		var image_name: Variant = entry.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		var texture: Texture2D = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
		if texture == null:
			push_warning("WeaponSelector: no image for \"%s\" (imageName = %s)." % [entry.get("WeaponName", "?"), image_name])
		detail_icon.texture = texture
		detail_icon.visible = texture != null
	if detail_description:
		detail_description.text = UnitListItem.describe(entry)


# --- Tabs ----------------------------------------------------------------------------

## A tap (press and release in about the same place) on a tab selects it. Touches
## arrive as touch events; the mouse events emulated from them are ignored.
func _on_tab_gui_input(event: InputEvent, tab: Panel) -> void:
	var press: bool
	if event is InputEventScreenTouch:
		press = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		press = event.pressed
	else:
		return
	tab.accept_event()
	if press:
		_tab_press_at[tab] = event.position
		return
	var start: Variant = _tab_press_at.get(tab)
	_tab_press_at.erase(tab)
	if start == null or (event.position as Vector2).distance_to(start) > TAP_SLOP:
		return
	_play_press_pulse(tab)
	select_tab(Tab.DEFENDERS if tab == defender_tab else Tab.ENEMIES)


## Active / inactive look of both tabs, tweened or at once.
func _style_tabs(animate: bool) -> void:
	var active := defender_tab if current_tab == Tab.DEFENDERS else enemy_tab
	for tab in [defender_tab, enemy_tab]:
		var style: StyleBoxFlat = _tab_styles.get(tab)
		if style == null:
			continue
		var on: bool = tab == active
		var bg := TAB_ACTIVE_BG if on else TAB_INACTIVE_BG
		var border := TAB_ACTIVE_BORDER if on else TAB_INACTIVE_BORDER
		var width := TAB_ACTIVE_BORDER_WIDTH if on else TAB_INACTIVE_BORDER_WIDTH
		if _tab_tweens.get(tab):
			_tab_tweens[tab].kill()
		if not animate:
			style.bg_color = bg
			style.border_color = border
			style.set_border_width_all(width)
			continue
		var tween := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(style, "bg_color", bg, TAB_TRANSITION)
		tween.tween_property(style, "border_color", border, TAB_TRANSITION)
		for side in ["border_width_left", "border_width_top", "border_width_right", "border_width_bottom"]:
			tween.tween_property(style, side, width, TAB_TRANSITION)
		_tab_tweens[tab] = tween


## A quick press-in and spring back, like a button.
func _play_press_pulse(tab: Control) -> void:
	tab.pivot_offset = tab.size * 0.5
	tab.scale = Vector2.ONE
	var tween := tab.create_tween()
	tween.tween_property(tab, "scale", Vector2.ONE * 0.94, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(tab, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --- Navigation ------------------------------------------------------------------------

## `button` (a panel and its decorations) runs `action` when clicked or tapped.
func _make_button(button: Control, action: Callable, node_name: String) -> void:
	if button == null:
		push_warning("WeaponSelector: no %s node found; that button is unavailable." % node_name)
		return
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Its decorative panels and label would catch taps first; let them through.
	for child in button.find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.gui_input.connect(_on_button_gui_input.bind(button, action))


func _on_button_gui_input(event: InputEvent, button: Control, action: Callable) -> void:
	# Touch arrives here as an emulated left click (input_devices/pointing/emulate_mouse_from_touch);
	# raw touch is handled only when that emulation is off, so a tap triggers once.
	var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var touch: bool = event is InputEventScreenTouch and event.pressed \
			and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
	if mouse_click or touch:
		button.accept_event()
		action.call()


## GO: a quick press pulse, then the animated change to the game, replacing this page
## in the history (the game's Back leads to Game Levels).
func start_game() -> void:
	if SceneManager.is_transitioning:
		return
	if panel_go:
		_play_press_pulse(panel_go)
	if selected_defender_count() > MAX_SELECTED_DEFENDERS:
		show_message(TOO_MANY_DEFENDERS_MESSAGE % MAX_SELECTED_DEFENDERS)
		return
	GameManager.save_weapon_selection()  # failures are reported; the game still starts
	SceneManager.replace_scene(GAME_SCENE)


func go_back() -> void:
	if SceneManager.is_transitioning:
		return
	if SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)


static func _scroll_of(node: Node) -> ScrollContainer:
	var parent := node.get_parent() if node else null
	while parent and not parent is ScrollContainer:
		parent = parent.get_parent()
	return parent as ScrollContainer

extends Node2D
## Units & Towers page (GameAdminPanel.tscn): a player field manual of every unit and
## mission in GameLevels.json (through GameLevelData's shared, already parsed
## document). Every look lives in the scenes (StyleBoxes, colours, fonts) or in
## Game_theme.tres; this script fills values. Nodes are found by name.
##
## Header: Button_Menu goes back (LandingPage when there is no previous page). The tab
## Buttons (one ButtonGroup) show a page: Button_tab_defenders / Button_tab_enemies
## show Page_units with that list, Button_tab_missions shows Page_missions.
##
## Page_units
##   filters        Button_filter_all / _ground / _air / _locked (one ButtonGroup):
##                  units that can hit ground (enemies: of type Ground), air, or
##                  locked defenders (hidden on the enemies tab)
##   Button_sort_rank / _name / _file (one ButtonGroup): order by rank, name, or as
##                  in the file
##   HFlowContainer_units  one DefenderItem card per entry (the placeholder cards
##                  in the scene are removed first); stat bars against the strongest
##                  unit
##   PanelContainer_intel  the tapped card (the first one at start): name, role chip,
##                  rank, picture, stat bars with numbers, supply (defenders), where
##                  it comes from (the mission that unlocks a defender / first sends
##                  an enemy), strengths and weaknesses, description and perks
## Page_missions
##   HBoxContainer_stages   one StageItem tab per "Levels" entry
##   VBoxContainer_missions one LevelsItem row per SubLevel of the selected stage

const FALLBACK_SCENE := "res://scenes/LandingPage.tscn"
const UNIT_ITEM_SCENE := preload("res://scenes/Game Admin Panel/DefenderItem.tscn")
const STAGE_ITEM_SCENE := preload("res://scenes/Game Admin Panel/StageItem.tscn")
const SUB_LEVEL_ITEM_SCENE := preload("res://scenes/Game Admin Panel/LevelsItem.tscn")
const Stats := preload("res://Scripts/WeaponSelector/weapon_selector_item.gd")
## Description + perks, as the Units list writes it.
const UnitListItem := preload("res://Scripts/UnitsList/unit_list_item.gd")
const ICON_DIR := "res://assets/Icons-weapons/"

enum Tab { DEFENDERS, ENEMIES, MISSIONS }
enum Filter { ALL, GROUND, AIR, LOCKED }
enum Sort { RANK, NAME, FILE }

@export_group("Target chip styles")
@export var chip_ground: StyleBox
@export var chip_air: StyleBox
@export var chip_both: StyleBox
@export var chip_none: StyleBox

@export_group("Texts")
@export var text_defenders := "DEFENDERS %d"
@export var text_enemies := "ENEMIES %d"
@export var text_missions := "MISSIONS %d"
@export var text_unlocked_by := "Unlocked by mission %s"
@export var text_from_start := "Available from the start"
@export var text_first_seen := "First seen in mission %s"
@export var text_not_seen := "Not in any mission yet"

@onready var unit_list: Container = find_child("HFlowContainer_units", true, false) as Container
@onready var intel: Node = find_child("PanelContainer_intel", true, false)
@onready var stage_list: Container = find_child("HBoxContainer_stages", true, false) as Container
@onready var mission_list: Container = find_child("VBoxContainer_missions", true, false) as Container
@onready var tab_buttons := {
	Tab.DEFENDERS: find_child("Button_tab_defenders", true, false) as BaseButton,
	Tab.ENEMIES: find_child("Button_tab_enemies", true, false) as BaseButton,
	Tab.MISSIONS: find_child("Button_tab_missions", true, false) as BaseButton,
}
@onready var sort_buttons := {
	Sort.RANK: find_child("Button_sort_rank", true, false) as BaseButton,
	Sort.NAME: find_child("Button_sort_name", true, false) as BaseButton,
	Sort.FILE: find_child("Button_sort_file", true, false) as BaseButton,
}
@onready var filter_buttons := {
	Filter.ALL: find_child("Button_filter_all", true, false) as BaseButton,
	Filter.GROUND: find_child("Button_filter_ground", true, false) as BaseButton,
	Filter.AIR: find_child("Button_filter_air", true, false) as BaseButton,
	Filter.LOCKED: find_child("Button_filter_locked", true, false) as BaseButton,
}

var level_data: GameLevelData
var current_tab := Tab.DEFENDERS
var current_filter := Filter.ALL
var current_sort := Sort.RANK
var _maxima := {}
## DefenderId -> "1-4"; enemy EnemiesId / SceneName -> first mission "1-2".
var _unlocks := {}
var _first_seen := {}
var _selected: Control


func _ready() -> void:
	var menu := find_child("Button_Menu", true, false) as BaseButton
	if menu:
		menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		menu.pressed.connect(go_back)
		MenuButtonFX.attach(menu)
	for tab in tab_buttons:
		var button: BaseButton = tab_buttons[tab]
		if button:
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.toggled.connect(_on_tab_toggled.bind(tab))
	for filter in filter_buttons:
		var button: BaseButton = filter_buttons[filter]
		if button:
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.toggled.connect(_on_filter_toggled.bind(filter))
	for sort in sort_buttons:
		var button: BaseButton = sort_buttons[sort]
		if button:
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.toggled.connect(_on_sort_toggled.bind(sort))
	load_game_levels()


## (Re)loads GameLevels.json and fills every page. Safe to call again.
func load_game_levels(reload := true) -> void:
	level_data = GameLevelData.get_shared(reload)
	if not level_data.ok:
		for message in level_data.errors:
			push_error("GameAdminPanel: %s" % message)
	_index_missions()
	_maxima = _stat_maxima()
	_update_tab_counts()
	_populate_stages()
	select_tab(current_tab)


# --- Tabs and filters ------------------------------------------------------------

func _on_tab_toggled(on: bool, tab: Tab) -> void:
	if on:
		select_tab(tab)


func _on_sort_toggled(on: bool, sort: Sort) -> void:
	if on:
		current_sort = sort
		_populate_units()


func _on_filter_toggled(on: bool, filter: Filter) -> void:
	if on:
		current_filter = filter
		_apply_filter()


func select_tab(tab: Tab) -> void:
	current_tab = tab
	var button: BaseButton = tab_buttons.get(tab)
	if button:
		button.set_pressed_no_signal(true)
	_set_visible("Page_units", tab != Tab.MISSIONS)
	_set_visible("Page_missions", tab == Tab.MISSIONS)
	var locked_filter: BaseButton = filter_buttons.get(Filter.LOCKED)
	if locked_filter:
		locked_filter.visible = tab == Tab.DEFENDERS
		if tab != Tab.DEFENDERS and current_filter == Filter.LOCKED:
			(filter_buttons[Filter.ALL] as BaseButton).button_pressed = true
	if tab != Tab.MISSIONS:
		_populate_units()


func _update_tab_counts() -> void:
	var missions := 0
	for level in level_data.levels:
		missions += (level.get("sub_levels", []) as Array).size()
	var texts := {Tab.DEFENDERS: text_defenders % _units(false).size(),
			Tab.ENEMIES: text_enemies % _units(true).size(), Tab.MISSIONS: text_missions % missions}
	for tab in tab_buttons:
		var button := tab_buttons[tab] as Button
		if button:
			button.text = texts[tab]


# --- Units -----------------------------------------------------------------------

func _units(enemies: bool) -> Array:
	var document: Dictionary = level_data.raw if level_data and level_data.raw is Dictionary else {}
	var list: Variant = document.get("enemies" if enemies else "Defenders", [])
	return (list as Array).filter(func(e): return e is Dictionary) if list is Array else []


func _populate_units() -> void:
	if unit_list == null:
		return
	for child in unit_list.get_children():
		unit_list.remove_child(child)
		child.queue_free()
	var enemies := current_tab == Tab.ENEMIES
	var entries := _units(enemies)
	match current_sort:
		Sort.RANK:
			entries.sort_custom(func(a, b): return _num(a.get("Rank")) < _num(b.get("Rank")))
		Sort.NAME:
			entries.sort_custom(func(a, b): return str(a.get("WeaponName", "")) < str(b.get("WeaponName", "")))
	_selected = null
	for entry in entries:
		var card := UNIT_ITEM_SCENE.instantiate()
		var info := {"maxima": _maxima}
		if not enemies:
			info.unlock = _unlocks.get(int(_num(entry.get("DefenderId"), -1)), "")
		card.setup(entry, enemies, info)
		card.tapped.connect(_select_card)
		unit_list.add_child(card)
	_apply_filter()
	var scroll := _scroll_of(unit_list)
	if scroll:
		scroll.scroll_vertical = 0


func _apply_filter() -> void:
	if unit_list == null:
		return
	var first: Control = null
	for card in unit_list.get_children():
		var kind: String = card.target_kind()
		var show := true
		match current_filter:
			Filter.GROUND:
				show = kind == "ground" or kind == "both"
			Filter.AIR:
				show = kind == "air" or kind == "both"
			Filter.LOCKED:
				show = card.is_locked()
		card.visible = show
		if show and first == null:
			first = card
	if _selected == null or not _selected.visible:
		_select_card(first)


func _select_card(card: Control) -> void:
	_selected = card
	for other in unit_list.get_children():
		other.set_selected(other == card)
	show_intel(card.entry if card else {}, card.is_enemy if card else false)


## Fills the intel panel with one unit (empty: nothing to show).
func show_intel(entry: Dictionary, enemy: bool) -> void:
	if intel == null:
		return
	_intel_text("Label_intel_name", str(entry.get("WeaponName", "-")))
	var role := intel.find_child("Label_role", true, false) as Label
	var kind := str(entry.get("type" if enemy else "target", "none")).to_lower()
	kind = kind if kind in ["ground", "air", "both"] else "none"
	if role:
		role.text = ("%s UNIT" if enemy else "HITS %s") % kind.to_upper()
		var chip: StyleBox = {"ground": chip_ground, "air": chip_air, "both": chip_both}.get(kind, chip_none)
		if chip:
			role.add_theme_stylebox_override("normal", chip)
	_intel_text("Label_rank_info", "RANK " + Stats.format_number(entry.get("Rank")))
	var picture := intel.find_child("TextureRect_intel", true, false) as TextureRect
	if picture:
		var image_name: Variant = entry.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		picture.texture = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
	for stat in Stats.STAT_KEYS:
		var value: Variant = entry.get(Stats.STAT_KEYS[stat])
		var bar := intel.find_child("ProgressBar_" + stat, true, false) as Range
		if bar:
			bar.max_value = 1.0
			bar.value = Stats.bar_ratio(value, _maxima.get(stat, 0.0))
		var text := Stats.format_number(value)
		if stat == "range" and Stats.is_number(entry.get("minimum-firing-range")) and float(entry.get("minimum-firing-range")) > 0.0:
			text = "%s-%s" % [Stats.format_number(entry.get("minimum-firing-range")), text]
		elif stat == "prep" and Stats.is_number(value):
			text += "s"
		_intel_text("Label_" + stat, text)
	# Supply is the defenders' placing cost; enemies have none to show.
	for node_name in ["Label_supply_caption", "ProgressBar_supply", "Label_supply"]:
		var node := intel.find_child(node_name, true, false) as CanvasItem
		if node:
			node.visible = not enemy
	var supply_bar := intel.find_child("ProgressBar_supply", true, false) as Range
	if supply_bar:
		supply_bar.max_value = 1.0
		supply_bar.value = Stats.bar_ratio(entry.get("CreationHealth"), _maxima.get("supply", 0.0))
	_intel_text("Label_supply", Stats.format_number(entry.get("CreationHealth")))
	_intel_text("Label_origin", _origin_text(entry, enemy))
	var notes := _notes(entry, enemy, kind)
	_intel_text("Label_strengths", "\n".join(notes[0]))
	_intel_text("Label_weaknesses", "\n".join(notes[1]))
	for pair in [["Label_strengths", notes[0]], ["Label_weaknesses", notes[1]]]:
		var label := intel.find_child(pair[0], true, false) as CanvasItem
		if label:
			label.visible = not (pair[1] as PackedStringArray).is_empty()
	_intel_text("Label_description", UnitListItem.describe(entry))
	var scroll := _scroll_of(intel.find_child("Label_intel_name", true, false))
	if scroll:
		scroll.scroll_vertical = 0


func _origin_text(entry: Dictionary, enemy: bool) -> String:
	if enemy:
		var seen: String = _first_seen.get(int(_num(entry.get("EnemiesId"), -1)), _first_seen.get(entry.get("SceneName"), ""))
		return text_first_seen % seen if seen != "" else text_not_seen
	var unlock: String = _unlocks.get(int(_num(entry.get("DefenderId"), -1)), "")
	return text_unlocked_by % unlock if unlock != "" else text_from_start


## [strengths, weaknesses] from the unit's stats.
func _notes(entry: Dictionary, enemy: bool, kind: String) -> Array:
	var good := PackedStringArray()
	var bad := PackedStringArray()
	var target := str(entry.get("target", "none")).to_lower()
	match target:
		"both":
			good.append("+ Hits ground and air units")
		"ground":
			bad.append("- Attacks ground targets only" if enemy else "- Cannot hit aircraft")
		"air":
			bad.append("- Cannot hit ground units")
		_:
			bad.append("- Does not attack")
	if enemy and kind == "air":
		good.append("+ Flies over ground-only defences")
	var ratio := func(stat: String) -> float:
		return Stats.bar_ratio(entry.get(Stats.STAT_KEYS[stat]), _maxima.get(stat, 0.0))
	if ratio.call("damage") >= 0.3:
		good.append("+ Heavy damage")
	if ratio.call("health") >= 0.5:
		good.append("+ Heavy armour")
	if ratio.call("range") >= 0.5:
		good.append("+ Long range")
	var low: Variant = entry.get("minimum-firing-range")
	if Stats.is_number(low) and float(low) > 0.0:
		bad.append("- Blind spot closer than %s" % Stats.format_number(low))
	return [good, bad]


# --- Missions --------------------------------------------------------------------

func _populate_stages() -> void:
	if stage_list == null:
		return
	for child in stage_list.get_children():
		stage_list.remove_child(child)
		child.queue_free()
	var group := ButtonGroup.new()
	var document: Dictionary = level_data.raw if level_data.raw is Dictionary else {}
	var levels: Variant = document.get("Levels", [])
	for i in (levels.size() if levels is Array else 0):
		if not levels[i] is Dictionary:
			continue
		var item := STAGE_ITEM_SCENE.instantiate()
		item.button_group = group
		stage_list.add_child(item)
		item.setup(levels[i])
		item.stage_pressed.connect(_select_stage.bind(i))
	if stage_list.get_child_count() > 0:
		_select_stage(stage_list.get_child(0), 0)


func _select_stage(item: Control, stage_index: int) -> void:
	for other in stage_list.get_children():
		other.set_selected(other == item)
	if mission_list == null:
		return
	for child in mission_list.get_children():
		mission_list.remove_child(child)
		child.queue_free()
	var enemies := {}
	for enemy in _units(true):
		if Stats.is_number(enemy.get("EnemiesId")):
			enemies[int(enemy.EnemiesId)] = enemy
		enemies[enemy.get("SceneName")] = enemy
	var defenders := {}
	for defender in _units(false):
		if Stats.is_number(defender.get("DefenderId")):
			defenders[int(defender.DefenderId)] = defender
	var subs: Variant = item.data.get("SubLevel", [])
	for i in (subs.size() if subs is Array else 0):
		if not subs[i] is Dictionary:
			continue
		var row := SUB_LEVEL_ITEM_SCENE.instantiate()
		mission_list.add_child(row)
		row.setup(subs[i], "%d-%d" % [stage_index + 1, i + 1], enemies, defenders)
	var scroll := _scroll_of(mission_list)
	if scroll:
		scroll.scroll_vertical = 0


## Which mission unlocks each defender and first sends each enemy.
func _index_missions() -> void:
	_unlocks.clear()
	_first_seen.clear()
	for stage in level_data.levels.size():
		var subs: Array = level_data.levels[stage].get("sub_levels", [])
		for i in subs.size():
			var code := "%d-%d" % [stage + 1, i + 1]
			var raw: Variant = subs[i].get("raw")
			if not raw is Dictionary:
				continue
			var unlock: Variant = raw.get("UnlockDefenderId")
			if Stats.is_number(unlock) and not _unlocks.has(int(unlock)):
				_unlocks[int(unlock)] = code
			var waves: Variant = raw.get("Waves")
			for wave in (waves if waves is Array else []):
				var items: Variant = wave.get("Enemy") if wave is Dictionary else null
				for unit in (items if items is Array else []):
					if not unit is Dictionary:
						continue
					var key: Variant = int(unit.EnemiesId) if Stats.is_number(unit.get("EnemiesId")) else unit.get("Name")
					if key != null and not _first_seen.has(key):
						_first_seen[key] = code


## stat -> highest value over every defender and enemy (supply: defenders only).
func _stat_maxima() -> Dictionary:
	var maxima := {}
	for entry in _units(false) + _units(true):
		for stat in Stats.STAT_KEYS:
			var value: Variant = entry.get(Stats.STAT_KEYS[stat])
			if Stats.is_number(value):
				maxima[stat] = maxf(float(maxima.get(stat, 0.0)), float(value))
	for entry in _units(false):
		if Stats.is_number(entry.get("CreationHealth")):
			maxima["supply"] = maxf(float(maxima.get("supply", 0.0)), float(entry.CreationHealth))
	return maxima


# --- Helpers -----------------------------------------------------------------------

func go_back() -> void:
	if SceneManager.can_go_back():
		SceneManager.go_back()
	else:
		SceneManager.change_scene(FALLBACK_SCENE)


func _set_visible(node_name: String, value: bool) -> void:
	var node := find_child(node_name, true, false) as CanvasItem
	if node:
		node.visible = value


func _intel_text(node_name: String, text: String) -> void:
	var label := intel.find_child(node_name, true, false) as Label if intel else null
	if label:
		label.text = text


static func _num(value: Variant, fallback := 0.0) -> float:
	return float(value) if Stats.is_number(value) else fallback


static func _scroll_of(node: Node) -> ScrollContainer:
	var parent := node.get_parent() if node else null
	while parent and not parent is ScrollContainer:
		parent = parent.get_parent()
	return parent as ScrollContainer

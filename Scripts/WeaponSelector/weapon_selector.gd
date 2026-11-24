extends Node2D
## Weapon selector page (WeaponSelector.tscn). Every look lives in the scene (StyleBoxes,
## colours, fonts) or in Game_theme.tres; this script fills values. Nodes are found by
## name, so the layout can be rearranged in the editor.
##
## Header
##   Button_Menu          back to the previous page (Game Levels when there is none)
##   Label_mission        brief of the chosen mission: stage name, MISSION <stage>-<n>,
##                        number of waves, totalEneny, starting supply (StartingBudget
##                        + bonus)
##   Button_Defender /    tabs (toggle Buttons in one ButtonGroup): which list is shown
##   Button_Enemy         (GameManager.get_defenders() / get_enemies())
##   Label_defender_count "<selected>/8"
##   Label_Enemy_count    number of items in the Enemy array of the mission's last wave
##
## Filters (toggle Buttons in one ButtonGroup)
##   Button_filter_all / _ground / _air / _squad: all, units that can hit ground
##   (defenders: target ground / both; enemies: type Ground), that can hit air
##   (target air / both; enemies: type Air), in the squad (enemies: in the mission).
##   Label_list_info      how many defenders are unlocked / enemy types in the mission
##
## List: HFlowContainer_defenders holds one WeaponSelectorItem card per entry (the
## placeholder cards the scene has there for designing are removed first). Stat bars
## are scaled to the highest value of that stat over all defenders and enemies. A tap
## on an unlocked defender toggles its isSelected (in memory); at most
## MAX_SELECTED_DEFENDERS can be selected (one more is undone and
## DialogBoxOfWeponSelector.tscn explains why).
##
## Intel (ScrollContainer_details): the card last tapped (the first of the list when it
## is filled): Label_title, Label_role (target chip), Label_rank_info, Label_cost_info,
## TextureRect-icon, the stat bars (ProgressBar_<stat> / Label_<stat>), Label_strengths
## / Label_weaknesses (from its stats), Label2_description (Description + perks). For an
## enemy, VBoxContainer_counters shows how many come in the mission and which unlocked
## defenders can hit it (one copy of TextureRect_counter_template each; squad members
## bright, the others dimmed).
##
## Squad bar
##   Label_squad_count    "<selected>/8"
##   Slot1..Slot8         the selected defenders' pictures, in list order (an empty
##                        slot is a disabled Button); tapping a filled slot takes that
##                        defender out of the squad
##   Label_threat         whether the squad can hit what the mission sends (air /
##                        ground), from the enemies' "type" and the defenders' "target"
##   Label_supply         CreationHealth of one of each squad member, against the
##                        mission's starting supply
##   Button_Deploy        saves the selection (isSelected, to GameLevels.json through
##                        GameManager, when it changed) and starts the game (game.tscn)
##                        in this page's place, so going back from the game returns to
##                        Game Levels; with an empty squad it shows text_none_selected
##                        in DialogBoxOfWeponSelector instead
##
## Screens of another shape (stretch aspect "expand"): the page's 1920x1080 layout
## (VBoxContainer2) stays centred and its dark backdrop (Panel) covers the whole screen.

const ITEM_SCENE := preload("res://scenes/WeaponSelector/WeaponSelectorItem.tscn")
const ItemScript := preload("res://Scripts/WeaponSelector/weapon_selector_item.gd")
## Description + perks, as the Units list writes it.
const UnitListItem := preload("res://Scripts/UnitsList/unit_list_item.gd")
const ICON_DIR := "res://assets/Icons-weapons/"
const GAME_SCENE := "res://scenes/ZGame/game.tscn"
## Where Button_Menu goes when there is no previous page (scene run on its own).
const FALLBACK_SCENE := "res://scenes/GameLevels/GameLevels.tscn"
const DIALOG_SCENE := preload("res://scenes/WeaponSelector/DialogBoxOfWeponSelector.tscn")
const MAX_SELECTED_DEFENDERS := 8
const SLOT_COUNT := 8
const KEY_UNLOCK_DEFENDER_ID := "UnlockDefenderId"

enum Tab { DEFENDERS, ENEMIES }
enum Filter { ALL, GROUND, AIR, SQUAD }

@export_group("Target chip styles")
@export var chip_ground: StyleBox
@export var chip_air: StyleBox
@export var chip_both: StyleBox
@export var chip_none: StyleBox

@export_group("Colours")
@export var ok_color := Color(0.5922, 0.7686, 0.349, 1)
@export var warning_color := Color(0.9098, 0.4196, 0.3412, 1)
@export var neutral_color := Color(0.7608, 0.6588, 0.4196, 1)
## Counter pictures of defenders that aren't in the squad.
@export var counter_dim_modulate := Color(1, 1, 1, 0.4)
## INTEL of an enemy that doesn't come in the mission (Count 0): its picture as a dark
## silhouette and its name muted, like its card (WeaponSelectorItem's locked look).
@export var detail_disabled_icon_modulate := Color(0.06, 0.06, 0.04, 0.9)
@export var detail_disabled_title_color := Color(0.6627, 0.6392, 0.498, 1)

@export_group("Texts")
@export var text_none_selected := "Your squad is empty.\nSelect at least one defender before you deploy."
@export var text_too_many := "You can select a maximum of %d defenders.\nDeselect one before choosing another."
## stage name, mission "1-3", waves, enemies, supply
@export var text_mission := "%s · MISSION %s · %d WAVES · %d ENEMIES · SUPPLY %s"
@export var text_no_mission := "NO MISSION CHOSEN"
@export var text_squad_filter := "IN SQUAD"
@export var text_mission_filter := "IN MISSION"
@export var text_unlocked := "%d OF %d UNLOCKED"
@export var text_in_mission_types := "%d OF %d TYPES IN THIS MISSION"
@export var text_threat_empty := "ADD DEFENDERS TO YOUR SQUAD"
## %d: aircraft in the mission.
@export var text_threat_no_air := "! NO AIR COVER: %d AIRCRAFT IN THIS MISSION"
## %d: ground units in the mission.
@export var text_threat_no_ground := "! NO GROUND DEFENCE: %d GROUND UNITS IN THIS MISSION"
@export var text_threat_ok_both := "READY: GROUND AND AIR COVERED"
@export var text_threat_ok_ground := "READY: GROUND COVERED · NO AIRCRAFT EXPECTED"
@export var text_threat_ok_air := "READY: AIR COVERED · NO GROUND UNITS EXPECTED"
## squad cost, starting supply
@export var text_supply := "ONE OF EACH COSTS %s · YOU START WITH %s"
@export var text_mission_count := "×%d IN THIS MISSION"
@export var text_not_in_mission := "NOT IN THIS MISSION"

@onready var defender_list: Container = find_child("HFlowContainer_defenders", true, false) as Container
## The intel panel's parts (looked up inside it: the header has a Label_title too).
@onready var details: Node = find_child("ScrollContainer_details", true, false)
@onready var detail_title: Label = _detail("Label_title") as Label
@onready var detail_icon: TextureRect = _detail("TextureRect-icon") as TextureRect
@onready var detail_description: Label = _detail("Label2_description") as Label
@onready var detail_role: Label = _detail("Label_role") as Label
@onready var detail_rank: Label = _detail("Label_rank_info") as Label
@onready var detail_cost: Label = _detail("Label_cost_info") as Label
@onready var detail_strengths: Label = _detail("Label_strengths") as Label
@onready var detail_weaknesses: Label = _detail("Label_weaknesses") as Label
@onready var counters_box: Control = _detail("VBoxContainer_counters") as Control
@onready var counters_flow: Container = _detail("HFlowContainer_counters") as Container
@onready var counter_template: TextureRect = _detail("TextureRect_counter_template") as TextureRect
@onready var counters_none: Label = _detail("Label_counters_none") as Label
@onready var mission_count_label: Label = _detail("Label_mission_count") as Label
@onready var defender_tab: BaseButton = find_child("Button_Defender", true, false) as BaseButton
@onready var enemy_tab: BaseButton = find_child("Button_Enemy", true, false) as BaseButton
@onready var menu_button: BaseButton = find_child("Button_Menu", true, false) as BaseButton
@onready var deploy_button: BaseButton = find_child("Button_Deploy", true, false) as BaseButton
@onready var defender_count_label: Label = find_child("Label_defender_count", true, false) as Label
@onready var enemy_count_label: Label = find_child("Label_Enemy_count", true, false) as Label
@onready var mission_label: Label = find_child("Label_mission", true, false) as Label
@onready var list_info_label: Label = find_child("Label_list_info", true, false) as Label
@onready var squad_count_label: Label = find_child("Label_squad_count", true, false) as Label
@onready var threat_label: Label = find_child("Label_threat", true, false) as Label
@onready var supply_label: Label = find_child("Label_supply", true, false) as Label
@onready var filter_buttons := {
	Filter.ALL: find_child("Button_filter_all", true, false) as BaseButton,
	Filter.GROUND: find_child("Button_filter_ground", true, false) as BaseButton,
	Filter.AIR: find_child("Button_filter_air", true, false) as BaseButton,
	Filter.SQUAD: find_child("Button_filter_squad", true, false) as BaseButton,
}
## The dark backdrop and the page layout (direct children of this node).
@onready var backdrop: Control = get_node_or_null("Panel") as Control
@onready var layout: Control = get_node_or_null("VBoxContainer2") as Control

var current_tab := Tab.DEFENDERS
var current_filter := Filter.ALL
## The open message dialog, if any.
var _dialog: Node
## stat -> highest value over defenders and enemies (for the bars).
var _maxima := {}
## DefenderId -> "stage-n" of the mission that unlocks it.
var _unlocks := {}
## The chosen mission: {ids: EnemiesId -> count, names: scene Name -> count}.
var _mission := {}
var _slots: Array[BaseButton] = []
## The defender each filled slot shows.
var _slot_entries: Array = []
var _starting_supply := -1.0


## The INTEL title's own colour, restored after a disabled enemy.
var _detail_title_color := Color.WHITE


func _ready() -> void:
	if detail_title:
		_detail_title_color = detail_title.get_theme_color("font_color")
	if layout:
		# A root Control only ever grows to fit its contents; keep it at the design size.
		layout.minimum_size_changed.connect(_fit_layout, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()
	_maxima = _stat_maxima()
	_mission = mission_enemies()
	_read_missions()
	for i in SLOT_COUNT:
		var slot := find_child("Slot%d" % (i + 1), true, false) as BaseButton
		if slot:
			_slots.append(slot)
			slot.pressed.connect(_on_slot_pressed.bind(_slots.size() - 1))
	_connect_button(menu_button, go_back, "Button_Menu")
	_connect_button(deploy_button, start_game, "Button_Deploy")
	if defender_tab and enemy_tab:
		defender_tab.toggled.connect(_on_tab_toggled.bind(Tab.DEFENDERS))
		enemy_tab.toggled.connect(_on_tab_toggled.bind(Tab.ENEMIES))
		for tab in [defender_tab, enemy_tab]:
			MenuButtonFX.attach(tab)
			tab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		push_warning("WeaponSelector: Button_Defender / Button_Enemy missing; the list can't be switched.")
	for filter in filter_buttons:
		var button: BaseButton = filter_buttons[filter]
		if button:
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.toggled.connect(_on_filter_toggled.bind(filter))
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
		layout.size = ScreenFit.DESIGN_SIZE.max(layout.get_combined_minimum_size())


func _connect_button(button: BaseButton, action: Callable, node_name: String) -> void:
	if button == null:
		push_warning("WeaponSelector: no %s node found; that button is unavailable." % node_name)
		return
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(action)
	MenuButtonFX.attach(button)


# --- Lists and filters -----------------------------------------------------------------

func _on_tab_toggled(on: bool, tab: Tab) -> void:
	if on:
		select_tab(tab)


func _on_filter_toggled(on: bool, filter: Filter) -> void:
	if on:
		set_filter(filter)


## Shows the Defenders or enemies list.
func select_tab(tab: Tab) -> void:
	if tab == current_tab:
		return
	current_tab = tab
	var squad_filter: BaseButton = filter_buttons.get(Filter.SQUAD)
	if squad_filter:
		squad_filter.text = text_mission_filter if tab == Tab.ENEMIES else text_squad_filter
	if defender_list:
		_populate()


func set_filter(filter: Filter) -> void:
	current_filter = filter
	_apply_filter()


func _populate() -> void:
	for child in defender_list.get_children():
		defender_list.remove_child(child)
		child.queue_free()
	var enemies := current_tab == Tab.ENEMIES
	var first: Control = null
	for entry in (GameManager.get_enemies() if enemies else GameManager.get_defenders()):
		if not entry is Dictionary:
			push_warning("WeaponSelector: a list entry isn't an object; skipped.")
			continue
		var item := ITEM_SCENE.instantiate()
		var info := {"maxima": _maxima}
		if enemies:
			var count := mission_count_of(entry)
			info.mission_count = count
			item.setup(entry, false, count > 0, info)
		else:
			info.unlock = _unlocks.get(_int_or(entry.get("DefenderId"), -1), "")
			item.setup(entry, true, true, info)
			item.selection_toggled.connect(_on_selection_toggled.bind(item))
		item.tapped.connect(_on_item_tapped)
		defender_list.add_child(item)
	_apply_filter()
	for item in defender_list.get_children():
		if (item as Control).visible:
			first = item
			break
	var scroll := _scroll_of(defender_list)
	if scroll:
		scroll.scroll_vertical = 0
	if first:
		show_details(first.get_entry(), enemies)
	_update_list_info()
	_fit_layout.call_deferred()


## Hides the cards the current filter leaves out.
func _apply_filter() -> void:
	if defender_list == null:
		return
	for item in defender_list.get_children():
		if item.has_method("get_entry"):
			(item as Control).visible = _passes_filter(item.get_entry(), item.is_enemy())


func _passes_filter(entry: Dictionary, enemy: bool) -> bool:
	match current_filter:
		Filter.GROUND:
			return _type_of(entry) == "ground" if enemy else _hits(entry, "ground")
		Filter.AIR:
			return _type_of(entry) == "air" if enemy else _hits(entry, "air")
		Filter.SQUAD:
			return mission_count_of(entry) > 0 if enemy else entry.get("isSelected") == true
	return true


func _update_list_info() -> void:
	if list_info_label == null:
		return
	if current_tab == Tab.ENEMIES:
		var enemies := GameManager.get_enemies()
		var in_mission := 0
		for entry in enemies:
			if entry is Dictionary and mission_count_of(entry) > 0:
				in_mission += 1
		list_info_label.text = text_in_mission_types % [in_mission, enemies.size()]
	else:
		var defenders := GameManager.get_defenders()
		var unlocked := 0
		for entry in defenders:
			if entry is Dictionary and entry.get("isEnabled") == true:
				unlocked += 1
		list_info_label.text = text_unlocked % [unlocked, defenders.size()]


func _on_item_tapped(item: Control) -> void:
	show_details(item.get_entry(), item.is_enemy())


# --- Counts, squad and the selection limit -------------------------------------------

## A card's isSelected changed: one more than the limit is undone, with the dialog.
func _on_selection_toggled(_entry: Dictionary, selected: bool, item: Control) -> void:
	if selected and selected_defender_count() > MAX_SELECTED_DEFENDERS:
		item.toggle_selection()  # back to unselected; this comes back here with false
		show_message(text_too_many % MAX_SELECTED_DEFENDERS)
		return
	update_counts()
	if current_filter == Filter.SQUAD:
		_apply_filter()


## A filled slot was tapped: that defender leaves the squad.
func _on_slot_pressed(index: int) -> void:
	if index >= _slot_entries.size():
		return
	var entry: Dictionary = _slot_entries[index]
	entry["isSelected"] = false
	for item in defender_list.get_children() if defender_list else []:
		if item.has_method("get_entry") and is_same(item.get_entry(), entry):
			item.refresh()
	update_counts()
	if current_filter == Filter.SQUAD:
		_apply_filter()


## Selected Defenders entries, in list order.
func selected_defenders() -> Array:
	var selected := []
	for entry in GameManager.get_defenders():
		if entry is Dictionary and entry.get("isSelected") == true:
			selected.append(entry)
	return selected


func selected_defender_count() -> int:
	return selected_defenders().size()


## Refreshes the badges, the squad slots and the threat check.
func update_counts() -> void:
	var squad := selected_defenders()
	var count_text := "%d/%d" % [squad.size(), MAX_SELECTED_DEFENDERS]
	if defender_count_label:
		defender_count_label.text = count_text
	if squad_count_label:
		squad_count_label.text = count_text
	if enemy_count_label:
		enemy_count_label.text = str(mission_enemy_count())
	_update_slots(squad)
	_update_threat(squad)


func _update_slots(squad: Array) -> void:
	_slot_entries = squad.slice(0, _slots.size())
	for i in _slots.size():
		var slot := _slots[i] as Button
		var filled := i < _slot_entries.size()
		slot.disabled = not filled
		slot.icon = _texture_of(_slot_entries[i]) if filled else null
		slot.text = "" if filled else "+"
		slot.tooltip_text = str(_slot_entries[i].get("WeaponName", "")) if filled else ""
		slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if filled else Control.CURSOR_ARROW


## Can the squad hit what the mission sends? And what one of each costs.
func _update_threat(squad: Array) -> void:
	var air := 0
	var ground := 0
	for entry in GameManager.get_enemies():
		if entry is Dictionary:
			var count := mission_count_of(entry)
			if _type_of(entry) == "air":
				air += count
			else:
				ground += count
	var hits_air := false
	var hits_ground := false
	var cost := 0.0
	for entry in squad:
		hits_air = hits_air or _hits(entry, "air")
		hits_ground = hits_ground or _hits(entry, "ground")
		var value: Variant = entry.get("CreationHealth")
		if ItemScript.is_number(value):
			cost += float(value)
	if threat_label:
		var text := ""
		var color := ok_color
		if squad.is_empty():
			text = text_threat_empty
			color = neutral_color
		elif air > 0 and not hits_air:
			text = text_threat_no_air % air
			color = warning_color
		elif ground > 0 and not hits_ground:
			text = text_threat_no_ground % ground
			color = warning_color
		elif air > 0 and ground > 0:
			text = text_threat_ok_both
		elif air > 0:
			text = text_threat_ok_air
		else:
			text = text_threat_ok_ground
		threat_label.text = text
		threat_label.add_theme_color_override("font_color", color)
	if supply_label:
		var start := ItemScript.format_number(_starting_supply) if _starting_supply >= 0.0 else "-"
		supply_label.text = text_supply % [ItemScript.format_number(cost), start]


## Number of items in the Enemy array of the chosen mission's last wave (the
## SubLevel picked on the Game Levels page). 0 when it has no waves.
func mission_enemy_count() -> int:
	var mission := GameLevelData.get_active_sub_level()
	var raw: Variant = mission.get("raw")
	if raw is Dictionary:
		var waves: Variant = raw.get("Waves")
		if not waves is Array or waves.is_empty() or not waves[-1] is Dictionary:
			return 0
		var enemies: Variant = waves[-1].get("Enemy")
		return enemies.size() if enemies is Array else 0
	var normalised: Array = mission.get("waves", [])
	return normalised[-1].get("units", []).size() if not normalised.is_empty() else 0


## The enemies the chosen mission's waves send: {"ids": EnemiesId -> total Count,
## "names": Name scene file -> total Count}, over every Enemy item of every wave.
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
				var count := maxi(_int_or(item.get("Count"), 1), 0)
				var id := _int_or(item.get("EnemiesId"), -1)
				if id >= 0:
					ids[id] = int(ids.get(id, 0)) + count
				elif item.get("Name") is String:
					names[item.Name] = int(names.get(item.Name, 0)) + count
	return {"ids": ids, "names": names}


## How many of an "enemies" entry the chosen mission sends (0: none).
func mission_count_of(entry: Dictionary) -> int:
	var count := 0
	var id := _int_or(entry.get("EnemiesId"), -1)
	if id >= 0:
		count += int(_mission.get("ids", {}).get(id, 0))
	count += int(_mission.get("names", {}).get(entry.get("SceneName"), 0))
	return count


## Opens DialogBoxOfWeponSelector with `text` (replacing one already open).
func show_message(text: String) -> void:
	if is_instance_valid(_dialog):
		_dialog.queue_free()
	_dialog = DIALOG_SCENE.instantiate()
	add_child(_dialog)
	_dialog.show_message(text)


# --- Mission data ----------------------------------------------------------------------

## Fills the mission brief and the unlock table from the levels data.
func _read_missions() -> void:
	var data := GameLevelData.get_shared()
	var active := GameLevelData.resolve_active_sub_level()
	var brief := text_no_mission
	for stage_index in data.levels.size():
		var level: Dictionary = data.levels[stage_index]
		var subs: Array = level.get("sub_levels", [])
		for sub_index in subs.size():
			var sub: Dictionary = subs[sub_index]
			var code := "%d-%d" % [stage_index + 1, sub_index + 1]
			var raw: Variant = sub.get("raw")
			var unlock := _int_or(raw.get(KEY_UNLOCK_DEFENDER_ID), -1) if raw is Dictionary else -1
			if unlock >= 0 and not _unlocks.has(unlock):
				_unlocks[unlock] = code
			if active.get("ok", false) and active.level.id == level.id and active.sub_level.id == sub.id:
				var budget := float(sub.get("starting_budget", -1.0))
				_starting_supply = Difficulty.supply(budget + float(sub.get("bonus", 0.0))) if budget >= 0.0 else -1.0
				brief = text_mission % [str(level.get("name", "")).to_upper(), code,
						(sub.get("waves", []) as Array).size(), int(sub.get("total_enemies", 0)),
						ItemScript.format_number(_starting_supply) if _starting_supply >= 0.0 else "-"]
	if mission_label:
		mission_label.text = brief


## stat -> highest value over every defender and enemy.
func _stat_maxima() -> Dictionary:
	var maxima := {}
	for entry in GameManager.get_defenders() + GameManager.get_enemies():
		if not entry is Dictionary:
			continue
		for stat in ItemScript.STAT_KEYS:
			var value: Variant = entry.get(ItemScript.STAT_KEYS[stat])
			if ItemScript.is_number(value):
				maxima[stat] = maxf(float(maxima.get(stat, 0.0)), float(value))
	return maxima


# --- Intel -------------------------------------------------------------------------------

## Fills the intel panel with one Defenders / enemies entry.
func show_details(entry: Dictionary, enemy := false) -> void:
	# An enemy not in the mission: disabled look, as on its card.
	var disabled := enemy and mission_count_of(entry) <= 0
	if detail_title:
		detail_title.text = str(entry.get("WeaponName", "-"))
		detail_title.add_theme_color_override("font_color", detail_disabled_title_color if disabled else _detail_title_color)
	if detail_icon:
		var texture := _texture_of(entry)
		if texture == null:
			push_warning("WeaponSelector: no image for \"%s\" (imageName = %s)." % [entry.get("WeaponName", "?"), entry.get("imageName")])
		detail_icon.texture = texture
		detail_icon.modulate = detail_disabled_icon_modulate if disabled else Color.WHITE
	if detail_role:
		var key := "type" if enemy else "target"
		var target := str(entry.get(key, "none")).to_lower()
		target = "none" if target == "" else target
		detail_role.text = ("%s UNIT" if enemy else "HITS %s") % target.to_upper()
		var chip: StyleBox = {"ground": chip_ground, "air": chip_air, "both": chip_both}.get(target, chip_none)
		if chip:
			detail_role.add_theme_stylebox_override("normal", chip)
	if detail_rank:
		detail_rank.text = "RANK " + ItemScript.format_number(entry.get("Rank"))
	if detail_cost:
		detail_cost.text = "SUPPLY %s" % ItemScript.format_number(entry.get("CreationHealth"))
		detail_cost.visible = not enemy
	for stat in ItemScript.STAT_KEYS:
		var value: Variant = entry.get(ItemScript.STAT_KEYS[stat])
		var bar := _detail("ProgressBar_" + stat) as Range
		var label := _detail("Label_" + stat) as Label
		if bar:
			bar.max_value = 1.0
			bar.value = ItemScript.bar_ratio(value, _maxima.get(stat, 0.0))
		if label:
			label.text = _stat_text(entry, stat)
	var notes := _strengths_and_weaknesses(entry, enemy)
	if detail_strengths:
		detail_strengths.text = "\n".join(notes.strengths)
		detail_strengths.visible = not notes.strengths.is_empty()
	if detail_weaknesses:
		detail_weaknesses.text = "\n".join(notes.weaknesses)
		detail_weaknesses.visible = not notes.weaknesses.is_empty()
	_show_counters(entry, enemy)
	if detail_description:
		detail_description.text = UnitListItem.describe(entry)
	var scroll := details as ScrollContainer
	if scroll:
		scroll.scroll_vertical = 0


func _stat_text(entry: Dictionary, stat: String) -> String:
	var value: Variant = entry.get(ItemScript.STAT_KEYS[stat])
	if stat == "range":
		var low: Variant = entry.get("minimum-firing-range")
		if ItemScript.is_number(low) and float(low) > 0.0 and ItemScript.is_number(value):
			return "%s-%s" % [ItemScript.format_number(low), ItemScript.format_number(value)]
	var text := ItemScript.format_number(value)
	return text + "s" if stat == "prep" and ItemScript.is_number(value) else text


## {strengths: [...], weaknesses: [...]} worked out from the entry's stats.
func _strengths_and_weaknesses(entry: Dictionary, enemy: bool) -> Dictionary:
	var strengths := PackedStringArray()
	var weaknesses := PackedStringArray()
	var target := str(entry.get("target", "none")).to_lower()
	match target:
		"both":
			strengths.append("+ Hits ground and air units")
		"ground":
			weaknesses.append("- Cannot hit aircraft" if not enemy else "- Attacks ground targets only")
		"air":
			weaknesses.append("- Cannot hit ground units")
		_:
			weaknesses.append("- Does not attack")
	var ratio := func(stat: String) -> float:
		return ItemScript.bar_ratio(entry.get(ItemScript.STAT_KEYS[stat]), _maxima.get(stat, 0.0))
	if ratio.call("damage") >= 0.3:
		strengths.append("+ Heavy damage")
	if ratio.call("health") >= 0.5:
		strengths.append("+ Heavy armour")
	if ratio.call("range") >= 0.5:
		strengths.append("+ Long range")
	if not enemy:
		var low: Variant = entry.get("minimum-firing-range")
		if ItemScript.is_number(low) and float(low) > 0.0:
			weaknesses.append("- Blind spot closer than %s" % ItemScript.format_number(low))
		var prep: Variant = entry.get("creationTime")
		if ItemScript.is_number(prep):
			if float(prep) <= 5.0:
				strengths.append("+ Quick to build")
			elif ratio.call("prep") >= 0.5:
				weaknesses.append("- Slow to build")
	return {"strengths": strengths, "weaknesses": weaknesses}


## Enemies: how many come, and the unlocked defenders that can hit them.
func _show_counters(entry: Dictionary, enemy: bool) -> void:
	if counters_box:
		counters_box.visible = enemy
	if not enemy:
		return
	if mission_count_label:
		var count := mission_count_of(entry)
		mission_count_label.text = text_mission_count % count if count > 0 else text_not_in_mission
		mission_count_label.add_theme_color_override("font_color", warning_color if count > 0 else neutral_color)
	if counters_flow == null:
		return
	for child in counters_flow.get_children():
		if child != counter_template:
			child.queue_free()
	var kind := _type_of(entry)
	var shown := 0
	for defender in GameManager.get_defenders():
		if not defender is Dictionary or defender.get("isEnabled") != true or not _hits(defender, kind):
			continue
		var texture := _texture_of(defender)
		if texture == null or counter_template == null:
			continue
		var picture := counter_template.duplicate() as TextureRect
		picture.texture = texture
		picture.visible = true
		picture.tooltip_text = str(defender.get("WeaponName", ""))
		picture.modulate = Color.WHITE if defender.get("isSelected") == true else counter_dim_modulate
		counters_flow.add_child(picture)
		shown += 1
	if counters_none:
		counters_none.visible = shown == 0


# --- Navigation ------------------------------------------------------------------------

## DEPLOY: saves the selection, then the animated change to the game, replacing this
## page in the history (the game's Back leads to Game Levels).
func start_game() -> void:
	if SceneManager.is_transitioning:
		return
	if selected_defender_count() < 1:
		show_message(text_none_selected)
		return
	if selected_defender_count() > MAX_SELECTED_DEFENDERS:
		show_message(text_too_many % MAX_SELECTED_DEFENDERS)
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


# --- Helpers ---------------------------------------------------------------------------

func _detail(node_name: String) -> Node:
	return details.find_child(node_name, true, false) if details else null


## A defender's "target" covers `kind` ("ground" / "air")?
static func _hits(entry: Dictionary, kind: String) -> bool:
	var target := str(entry.get("target", "")).to_lower()
	return target == kind or target == "both"


## An enemy's "type", lower case ("ground" when it isn't "air").
static func _type_of(entry: Dictionary) -> String:
	return "air" if str(entry.get("type", "")).to_lower() == "air" else "ground"


static func _texture_of(entry: Dictionary) -> Texture2D:
	var image_name: Variant = entry.get("imageName")
	var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
	return load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null


static func _int_or(value: Variant, fallback: int) -> int:
	return int(value) if ItemScript.is_number(value) else fallback


static func _scroll_of(node: Node) -> ScrollContainer:
	var parent := node.get_parent() if node else null
	while parent and not parent is ScrollContainer:
		parent = parent.get_parent()
	return parent as ScrollContainer

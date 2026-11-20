extends PanelContainer
## One card of the weapon selector page (WeaponSelectorItem.tscn), filled from a
## GameLevels.json "Defenders" or "enemies" entry by setup(). Every look (the card's
## StyleBox per state, chip styles, colours, texts) is an exported value set in the
## scene, so it can be tuned in the Inspector; this script only fills values.
##   Label_target         target chip: GROUND / AIR / BOTH / NONE (defenders, from
##                        "target"), AIR / GROUND (enemies, from "type")
##   Label_rank           "R<Rank>"
##   TextureRect          res://assets/Icons-weapons/<imageName> (in Control_art)
##   Label_title          WeaponName
##   Stat rows            ProgressBar_damage / Label_damage    firingDamage
##                        ProgressBar_range  / Label_range     maximum-firing-range
##                        ProgressBar_health / Label_health    Health
##                        ProgressBar_prep   / Label_prep      creationTime (seconds)
##                        A bar is the value against the highest one in the data
##                        (setup's info.maxima); a missing value shows "-".
##   Label_cost           defenders: "SUPPLY <CreationHealth>"; enemies: how many
##                        come in the chosen mission
##   Label_state          defenders: in squad / tap to add / mission that unlocks it;
##                        enemies: what they attack
##   Panel0-status        corner badge, one of its pictures:
##     TextureRect-lock            isEnabled false (locked), or an enemy not in the mission
##     TextureRect-tick-unselect   isEnabled true, isSelected false
##     TextureRect-tick            isEnabled true, isSelected true
## Selecting: a tap or click on an unlocked card toggles its isSelected. It counts on
## release, and only if the pointer didn't move away (a drag scrolls the list
## instead). The entry is the game's loaded data (GameManager); the file is not written
## here. Locked cards ignore the toggle. Every tap also gives a short zoom pulse and
## reports the card (tapped), so the page can show its intel, locked or not.
## Enemy cards are set up with selectable false: taps only show their intel, and
## `ticked` (in the chosen mission's waves or not) picks the badge and the style.
## Nodes are found by name, so the card's layout can be rearranged in the editor.

## The weapon's selection changed by a tap.
signal selection_toggled(entry: Dictionary, selected: bool)
## The card was tapped (any card, locked ones too).
signal tapped(item: Control)

const ICON_DIR := "res://assets/Icons-weapons/"
const KEY_NAME := "WeaponName"
const KEY_IMAGE_NAME := "imageName"
const KEY_ENABLED := "isEnabled"
const KEY_SELECTED := "isSelected"
const KEY_TARGET := "target"
const KEY_TYPE := "type"
const KEY_RANK := "Rank"
const KEY_COST := "CreationHealth"
## Stat name -> GameLevels.json key (bars and value labels are named after the stat).
const STAT_KEYS := {
	"damage": "firingDamage",
	"range": "maximum-firing-range",
	"health": "Health",
	"prep": "creationTime",
}
const STATUS_PANEL := "Panel0-status"
## A press that moves farther than this before release is a drag (scrolling), not a tap.
const TAP_SLOP := 14.0
## Tap feedback: the card grows to this scale and settles back.
const TAP_ZOOM := 1.05

@export_group("Card styles")
## Unlocked defender, not in the squad.
@export var style_available: StyleBox
## Unlocked defender under the mouse (desktop).
@export var style_hover: StyleBox
## Defender in the squad.
@export var style_selected: StyleBox
## Locked defender.
@export var style_locked: StyleBox
## Enemy that comes in the chosen mission.
@export var style_enemy_in_mission: StyleBox
## Enemy that doesn't.
@export var style_enemy: StyleBox

@export_group("Target chip styles")
@export var chip_ground: StyleBox
@export var chip_air: StyleBox
@export var chip_both: StyleBox
@export var chip_none: StyleBox

@export_group("Colours")
## The weapon picture of a locked defender (a dark silhouette).
@export var locked_icon_modulate := Color(0.06, 0.06, 0.04, 0.9)
@export var state_add_color := Color(0.7608, 0.6588, 0.4196, 1)
@export var state_selected_color := Color(0.5922, 0.7686, 0.349, 1)
@export var state_locked_color := Color(0.6627, 0.6392, 0.498, 1)
@export var name_color := Color(0.9529, 0.9176, 0.8235, 1)
@export var name_locked_color := Color(0.6627, 0.6392, 0.498, 1)

@export_group("Texts")
@export var text_add := "TAP TO ADD"
@export var text_selected := "IN SQUAD"
## %s: the mission that unlocks it ("1-3").
@export var text_locked := "UNLOCK %s"
@export var text_locked_unknown := "LOCKED"
## %s: CreationHealth.
@export var text_cost := "SUPPLY %s"
## %d: how many come in the chosen mission.
@export var text_in_mission := "×%d IN MISSION"
@export var text_not_in_mission := "NOT IN MISSION"
## %s: what an enemy attacks (its "target").
@export var text_attacks := "HITS %s"

@onready var status_panel: Control = find_child(STATUS_PANEL, true, false) as Control
@onready var title_label: Label = find_child("Label_title", true, false) as Label
@onready var target_label: Label = find_child("Label_target", true, false) as Label
@onready var rank_label: Label = find_child("Label_rank", true, false) as Label
@onready var cost_label: Label = find_child("Label_cost", true, false) as Label
@onready var state_label: Label = find_child("Label_state", true, false) as Label
@onready var image: TextureRect = _find_image()
@onready var lock_icon: CanvasItem = find_child("TextureRect-lock", true, false) as CanvasItem
@onready var unselected_icon: CanvasItem = find_child("TextureRect-tick-unselect", true, false) as CanvasItem
@onready var selected_icon: CanvasItem = find_child("TextureRect-tick", true, false) as CanvasItem

var _entry := {}
var _selectable := true
## Non-selectable cards only: show the tick (true) or the unselected tick (false).
var _ticked := true
## {maxima: {stat: highest value}, unlock: "1-3", mission_count: int}
var _info := {}
var _hovered := false
## Where the current press started (local), or null when there is none.
var _press_at: Variant = null
var _zoom_tween: Tween


## Call before or after the card enters the tree. selectable false: a card that can't
## be toggled (enemies); `ticked` then decides whether it shows the tick or the
## unselected tick. `info` (all optional): maxima (stat -> highest value, for the
## bars), unlock (the mission that unlocks a locked defender, e.g. "1-3"),
## mission_count (enemies: how many come in the chosen mission).
func setup(entry: Dictionary, selectable := true, ticked := true, info := {}) -> void:
	_entry = entry
	_selectable = selectable
	_ticked = ticked
	_info = info
	if is_node_ready():
		_apply()


func _ready() -> void:
	# The whole card is the button: its contents let taps through to it. PASS: drags
	# still reach the scroll list around the cards.
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	if not _entry.is_empty():
		_apply()


## The weapon's GameLevels.json entry.
func get_entry() -> Dictionary:
	return _entry


func is_enemy() -> bool:
	return not _selectable


func is_enabled() -> bool:
	return _entry.get(KEY_ENABLED) == true


## Shown like a locked defender: a locked defender, or an enemy that doesn't come in
## the chosen mission (its Count adds up to 0).
func _is_disabled() -> bool:
	if is_enemy():
		return int(_info.get("mission_count", 0)) <= 0
	return not is_enabled()


func is_selected() -> bool:
	return _entry.get(KEY_SELECTED) == true


## Refreshes the badge, style and state text (e.g. after the squad bar removed it).
func refresh() -> void:
	if not _entry.is_empty() and is_node_ready():
		_update_status()


func _apply() -> void:
	if title_label:
		title_label.text = str(_entry.get(KEY_NAME, "-"))
	if image:
		_show_image(_entry.get(KEY_IMAGE_NAME))
	if rank_label:
		rank_label.text = "R" + format_number(_entry.get(KEY_RANK))
	_apply_chip()
	var maxima: Dictionary = _info.get("maxima", {})
	for stat in STAT_KEYS:
		var value: Variant = _entry.get(STAT_KEYS[stat])
		var bar := find_child("ProgressBar_" + stat, true, false) as Range
		var label := find_child("Label_" + stat, true, false) as Label
		if bar:
			bar.max_value = 1.0
			bar.value = bar_ratio(value, maxima.get(stat, 0.0))
		if label:
			label.text = format_number(value) + ("s" if stat == "prep" and is_number(value) else "")
	_update_status()


## The chip: what a defender can hit, or an enemy's own type.
func _apply_chip() -> void:
	if target_label == null:
		return
	var key := KEY_TYPE if is_enemy() else KEY_TARGET
	var target := str(_entry.get(key, "none")).to_lower()
	if target == "":
		target = "none"
	target_label.text = target.to_upper()
	var chip: StyleBox = {"ground": chip_ground, "air": chip_air, "both": chip_both}.get(target, chip_none)
	if chip:
		target_label.add_theme_stylebox_override("normal", chip)


## Badge, card style, state and footer for isEnabled / isSelected (or, for enemies,
## whether they come in the mission).
func _update_status() -> void:
	var enabled := not _is_disabled()
	var selected := _ticked if is_enemy() else is_selected()
	if lock_icon:
		lock_icon.visible = not enabled
	if unselected_icon:
		unselected_icon.visible = enabled and not selected
	if selected_icon:
		selected_icon.visible = enabled and selected
	if image:
		image.modulate = Color.WHITE if enabled else locked_icon_modulate
	if title_label:
		title_label.add_theme_color_override("font_color", name_color if enabled else name_locked_color)
	_update_footer(enabled, selected)
	_update_style()


func _update_footer(enabled: bool, selected: bool) -> void:
	if is_enemy():
		var count := int(_info.get("mission_count", 0))
		if cost_label:
			cost_label.text = text_in_mission % count if _ticked and count > 0 else text_not_in_mission
			if enabled:
				cost_label.remove_theme_color_override("font_color")
			else:
				cost_label.add_theme_color_override("font_color", state_locked_color)
		if state_label:
			state_label.text = text_attacks % str(_entry.get(KEY_TARGET, "none")).to_upper()
			state_label.add_theme_color_override("font_color", state_add_color if enabled else state_locked_color)
		return
	if cost_label:
		cost_label.text = text_cost % format_number(_entry.get(KEY_COST))
	if state_label == null:
		return
	if not enabled:
		var unlock := str(_info.get("unlock", ""))
		state_label.text = text_locked % unlock if unlock != "" else text_locked_unknown
		state_label.add_theme_color_override("font_color", state_locked_color)
	elif selected:
		state_label.text = text_selected
		state_label.add_theme_color_override("font_color", state_selected_color)
	else:
		state_label.text = text_add
		state_label.add_theme_color_override("font_color", state_add_color)


func _update_style() -> void:
	var style: StyleBox
	if is_enemy():
		style = style_enemy_in_mission if not _is_disabled() else (style_locked if style_locked else style_enemy)
	elif not is_enabled():
		style = style_locked
	elif is_selected():
		style = style_selected
	elif _hovered:
		style = style_hover
	else:
		style = style_available
	if style:
		add_theme_stylebox_override("panel", style)


func _set_hovered(on: bool) -> void:
	_hovered = on
	if not _entry.is_empty():
		_update_style()


## A tap or click (press and release in about the same place) toggles the selection of
## an unlocked weapon. Touches arrive as touch events (the mouse events emulated from
## them are ignored, so a tap counts once).
func _on_gui_input(event: InputEvent) -> void:
	var press: bool
	if event is InputEventScreenTouch:
		press = event.pressed
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and event.device != InputEvent.DEVICE_ID_EMULATION:
		press = event.pressed
	else:
		return
	if press:
		_press_at = event.position
		return
	var is_tap: bool = _press_at != null and (event.position as Vector2).distance_to(_press_at) <= TAP_SLOP
	_press_at = null
	if is_tap:
		accept_event()
		_play_tap_zoom()
		toggle_selection()
		tapped.emit(self)


## A quick, smooth zoom out and back from the card's centre.
func _play_tap_zoom() -> void:
	if _zoom_tween:
		_zoom_tween.kill()
	pivot_offset = size * 0.5
	scale = Vector2.ONE
	_zoom_tween = create_tween()
	_zoom_tween.tween_property(self, "scale", Vector2.ONE * TAP_ZOOM, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_zoom_tween.tween_property(self, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func toggle_selection() -> void:
	if _entry.is_empty() or is_enemy() or not is_enabled():
		return
	_entry[KEY_SELECTED] = not is_selected()
	_update_status()
	selection_toggled.emit(_entry, is_selected())


## The weapon picture: the TextureRect in the card's content (not one of the badge's).
func _find_image() -> TextureRect:
	var status := find_child(STATUS_PANEL, true, false)
	for node in find_children("*", "TextureRect", true, false):
		if status == null or not status.is_ancestor_of(node):
			return node
	return null


func _show_image(image_name: Variant) -> void:
	var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
	var texture: Texture2D = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
	if texture == null:
		push_warning("WeaponSelectorItem: no image for \"%s\" (%s = %s)." % [_entry.get(KEY_NAME, "?"), KEY_IMAGE_NAME, image_name])
	image.texture = texture


static func is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


## "12" for whole numbers, "1.5" otherwise, "-" when it isn't a number.
static func format_number(value: Variant) -> String:
	if not is_number(value):
		return "-"
	var number := float(value)
	return str(int(number)) if number == floorf(number) else "%.1f" % number


## value / highest, clamped to 0..1 (0 when either isn't a positive number).
static func bar_ratio(value: Variant, highest: Variant) -> float:
	if not is_number(value) or not is_number(highest) or float(highest) <= 0.0:
		return 0.0
	return clampf(float(value) / float(highest), 0.0, 1.0)

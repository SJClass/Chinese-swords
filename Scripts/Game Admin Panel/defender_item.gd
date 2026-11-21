extends PanelContainer
## One unit card on the Units & Towers page (DefenderItem.tscn), for a GameLevels.json
## "Defenders" or "enemies" entry (call setup()). Every look (StyleBox per state, chip
## styles, colours, texts) is an exported value set in the scene; this script only
## fills values. Nodes are found by name:
##   Label_target   chip: what a defender can hit (target), or an enemy's own type
##   Label_rank     "R<Rank>"
##   Lock           shown on locked defenders (isEnabled false)
##   TextureRect    res://assets/Icons-weapons/<imageName> (in Control_art)
##   Label_name     WeaponName
##   Stat rows      ProgressBar_<stat> / Label_<stat> for damage, range, health, prep:
##                  the value against the highest one in the data (setup's
##                  info.maxima); a missing value shows "-"
##   Label_footer   defenders: SUPPLY <CreationHealth>, or the mission that unlocks a
##                  locked one; enemies: what they attack
## A tap (press and release in about the same place; a drag scrolls the list) emits
## `tapped`; the page shows the unit's intel and calls set_selected().

signal tapped(item: Control)

const ICON_DIR := "res://assets/Icons-weapons/"
const Stats := preload("res://Scripts/WeaponSelector/weapon_selector_item.gd")
## A press that moves farther than this before release is a drag, not a tap.
const TAP_SLOP := 14.0

@export_group("Card styles")
@export var style_normal: StyleBox
@export var style_hover: StyleBox
@export var style_selected: StyleBox
@export var style_locked: StyleBox

@export_group("Target chip styles")
@export var chip_ground: StyleBox
@export var chip_air: StyleBox
@export var chip_both: StyleBox
@export var chip_none: StyleBox

@export_group("Colours")
@export var locked_icon_modulate := Color(0.06, 0.06, 0.04, 0.9)
@export var name_color := Color(0.9529, 0.9176, 0.8235, 1)
@export var locked_text_color := Color(0.6627, 0.6392, 0.498, 1)
@export var footer_color := Color(0.9098, 0.6039, 0.0353, 1)

@export_group("Texts")
## %s: CreationHealth.
@export var text_cost := "SUPPLY %s"
## %s: the mission that unlocks it ("1-4").
@export var text_unlock := "UNLOCK %s"
@export var text_locked := "LOCKED"
## %s: what an enemy attacks.
@export var text_attacks := "HITS %s"

var entry: Dictionary = {}
var is_enemy := false
var is_selected := false
## {maxima: {stat: highest}, unlock: "1-4"}
var _info := {}
var _hovered := false
var _press_at: Variant = null


func setup(unit: Dictionary, enemy: bool, info := {}) -> void:
	entry = unit
	is_enemy = enemy
	_info = info
	if is_node_ready():
		_apply()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	if not entry.is_empty():
		_apply()


func is_locked() -> bool:
	return not is_enemy and entry.get("isEnabled") != true


## The chip's kind: "ground" / "air" / "both" / "none".
func target_kind() -> String:
	var value := str(entry.get("type" if is_enemy else "target", "none")).to_lower()
	return value if value in ["ground", "air", "both"] else "none"


func set_selected(value: bool) -> void:
	is_selected = value
	if is_node_ready():
		_apply_style()


func _apply() -> void:
	var locked := is_locked()
	var kind := target_kind()
	var target := find_child("Label_target", true, false) as Label
	if target:
		target.text = kind.to_upper()
		var chip: StyleBox = {"ground": chip_ground, "air": chip_air, "both": chip_both}.get(kind, chip_none)
		if chip:
			target.add_theme_stylebox_override("normal", chip)
	_set_text("Label_rank", "R" + Stats.format_number(entry.get("Rank")))
	_set_text("Label_name", str(entry.get("WeaponName", "-")))
	var name_label := find_child("Label_name", true, false) as Label
	if name_label:
		name_label.add_theme_color_override("font_color", locked_text_color if locked else name_color)
	var lock := find_child("Lock", true, false) as CanvasItem
	if lock:
		lock.visible = locked
	var art := find_child("TextureRect", true, false) as TextureRect
	if art:
		var image_name: Variant = entry.get("imageName")
		var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
		art.texture = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
		art.modulate = locked_icon_modulate if locked else Color.WHITE
	var maxima: Dictionary = _info.get("maxima", {})
	for stat in Stats.STAT_KEYS:
		var value: Variant = entry.get(Stats.STAT_KEYS[stat])
		var bar := find_child("ProgressBar_" + stat, true, false) as Range
		if bar:
			bar.max_value = 1.0
			bar.value = Stats.bar_ratio(value, maxima.get(stat, 0.0))
		_set_text("Label_" + stat, Stats.format_number(value) + ("s" if stat == "prep" and Stats.is_number(value) else ""))
	var footer := find_child("Label_footer", true, false) as Label
	if footer:
		if is_enemy:
			footer.text = text_attacks % str(entry.get("target", "none")).to_upper()
		elif locked:
			var unlock := str(_info.get("unlock", ""))
			footer.text = text_unlock % unlock if unlock != "" else text_locked
		else:
			footer.text = text_cost % Stats.format_number(entry.get("CreationHealth"))
		footer.add_theme_color_override("font_color", locked_text_color if locked else footer_color)
	_apply_style()


func _apply_style() -> void:
	var style: StyleBox = style_normal
	if is_selected:
		style = style_selected
	elif is_locked():
		style = style_locked
	elif _hovered:
		style = style_hover
	if style:
		add_theme_stylebox_override("panel", style)


func _set_hovered(on: bool) -> void:
	_hovered = on
	_apply_style()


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
		tapped.emit(self)


func _set_text(node_name: String, text: String) -> void:
	var label := find_child(node_name, true, false) as Label
	if label:
		label.text = text

extends Panel
## One weapon card of the weapon selector page (WeaponSelectorItem.tscn), filled from a
## GameLevels.json "Defenders" entry by setup():
##   Label_title          WeaponName
##   TextureRect          res://assets/Icons-weapons/<imageName> (the one in the card's
##                        content; hidden when the file is missing)
##   Label_creation_time  creationTime, after the label's own caption ("Creation Time -")
##   Panel0-status        the weapon's status, one of its three pictures:
##     TextureRect-lock            isEnabled false (locked)
##     TextureRect-tick-unselect   isEnabled true, isSelected false
##     TextureRect-tick            isEnabled true, isSelected true
## Selecting: a tap or click on an unlocked card toggles its isSelected (the two ticks
## swap). It counts on release, and only if the pointer didn't move away (a drag scrolls
## the list instead). The entry is the game's loaded data (GameManager), so the in-game weapon menu
## (which lists weapons that are enabled and selected) follows it; the file is not
## written. Locked cards ignore taps.
## Every tap also gives a short zoom pulse (feedback) and reports the card (tapped), so
## the page can show the weapon's details, locked or not. The card's border is amber
## (SELECTED_BORDER) while TextureRect-tick is showing, grey (UNSELECTED_BORDER) otherwise.
## Used for "Defenders" and "enemies" entries alike; Label_creation_time is hidden for
## entries without a creationTime (enemies). Enemy cards are set up with selectable
## false: enemies can't be picked to play, so taps don't toggle anything (they still
## zoom and show the details). Their `ticked` flag picks the picture instead:
## TextureRect-tick (amber border) for an enemy in the chosen mission's waves,
## TextureRect-tick-unselect (grey border) otherwise.
## Nodes are found by name, so the card's layout can be rearranged in the editor.

## The weapon's selection changed by a tap.
signal selection_toggled(entry: Dictionary, selected: bool)
## The card was tapped (any card, locked ones too).
signal tapped(item: Control)

const ICON_DIR := "res://assets/Icons-weapons/"
const KEY_NAME := "WeaponName"
const KEY_IMAGE_NAME := "imageName"
const KEY_CREATION_TIME := "creationTime"
const KEY_ENABLED := "isEnabled"
const KEY_SELECTED := "isSelected"
const STATUS_PANEL := "Panel0-status"
## A press that moves farther than this before release is a drag (scrolling), not a tap.
const TAP_SLOP := 14.0
const SELECTED_BORDER := Color("e89a09")
const UNSELECTED_BORDER := Color("778c8f92")
## Tap feedback: the card grows to this scale and settles back.
const TAP_ZOOM := 1.06

@onready var status_panel: Control = find_child(STATUS_PANEL, true, false) as Control
@onready var title_label: Label = find_child("Label_title", true, false) as Label
@onready var image: TextureRect = _find_image()
@onready var creation_time_label: Label = find_child("Label_creation_time", true, false) as Label
@onready var lock_icon: CanvasItem = find_child("TextureRect-lock", true, false) as CanvasItem
@onready var unselected_icon: CanvasItem = find_child("TextureRect-tick-unselect", true, false) as CanvasItem
@onready var selected_icon: CanvasItem = find_child("TextureRect-tick", true, false) as CanvasItem

var _entry := {}
var _selectable := true
## Non-selectable cards only: show the tick (true) or the unselected tick (false).
var _ticked := true
## The creation time label's caption from the scene (e.g. "Creation Time -").
var _creation_caption := ""
## Where the current press started (local), or null when there is none.
var _press_at: Variant = null
## This card's own copy of the panel style (its border colour changes per card).
var _style: StyleBoxFlat
var _zoom_tween: Tween


## Call before or after the card enters the tree. selectable false: a card that can't
## be toggled (enemies); `ticked` then decides whether it shows the tick or the
## unselected tick.
func setup(entry: Dictionary, selectable := true, ticked := true) -> void:
	_entry = entry
	_selectable = selectable
	_ticked = ticked
	if is_node_ready():
		_apply()


func _ready() -> void:
	if creation_time_label:
		_creation_caption = creation_time_label.text.strip_edges()
	# The whole card is the button: its contents let taps through to it. PASS: drags
	# still reach the scroll list around the cards.
	mouse_filter = Control.MOUSE_FILTER_PASS
	for child in find_children("*", "Control", true, false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gui_input.connect(_on_gui_input)
	var style := get_theme_stylebox("panel") as StyleBoxFlat
	if style:
		_style = style.duplicate()
		add_theme_stylebox_override("panel", _style)
	if not _entry.is_empty():
		_apply()


## The weapon's GameLevels.json entry.
func get_entry() -> Dictionary:
	return _entry


func is_enabled() -> bool:
	return _entry.get(KEY_ENABLED) == true


func is_selected() -> bool:
	return _entry.get(KEY_SELECTED) == true


func _apply() -> void:
	if title_label:
		title_label.text = str(_entry.get(KEY_NAME, ""))
	if image:
		_show_image(_entry.get(KEY_IMAGE_NAME))
	if creation_time_label:
		creation_time_label.text = "%s %s" % [_creation_caption, _format_time(_entry.get(KEY_CREATION_TIME))]
		creation_time_label.visible = _entry.has(KEY_CREATION_TIME)
	_update_status()


## The one status picture that fits isEnabled / isSelected.
func _update_status() -> void:
	var enabled := is_enabled() or not _selectable
	var selected := is_selected() if _selectable else _ticked
	if lock_icon:
		lock_icon.visible = not enabled
	if unselected_icon:
		unselected_icon.visible = enabled and not selected
	if selected_icon:
		selected_icon.visible = enabled and selected
	if _style:
		var ticked := selected_icon.visible if selected_icon else (enabled and selected)
		_style.border_color = SELECTED_BORDER if ticked else UNSELECTED_BORDER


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
	if _entry.is_empty() or not _selectable or not is_enabled():
		return
	_entry[KEY_SELECTED] = not is_selected()
	_update_status()
	selection_toggled.emit(_entry, is_selected())


## The weapon picture: the TextureRect in the card's content (not one of the status
## pictures).
func _find_image() -> TextureRect:
	var status := get_node_or_null(STATUS_PANEL)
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
	image.visible = texture != null


## "12s" for a number of seconds, "-" when it isn't one.
static func _format_time(value: Variant) -> String:
	if value is int or (value is float and is_finite(value) and value == floorf(value)):
		return "%ds" % int(value)
	if value is float and is_finite(value):
		return "%.1fs" % value
	return "-"

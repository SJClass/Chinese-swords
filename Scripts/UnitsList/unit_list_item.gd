extends HBoxContainer
## One card of the Units & Towers list (UnitListItems.tscn), filled from a
## GameLevels.json "enemies" or "Defenders" entry by setup():
##   Label (heading row)  WeaponName
##   Sprite2D_image       res://assets/Icons-weapons/<imageName>, fitted into the size the
##                        placeholder image has in the scene, at its position
##   Label_description    Description, then each "perks" item on its own line
## The nodes are found by name, so the layout can be rearranged in the editor. The card
## grows taller when the text needs more room than the designed height.

const ICON_DIR := "res://assets/Icons-weapons/"
const KEY_NAME := "WeaponName"
const KEY_IMAGE_NAME := "imageName"
const KEY_DESCRIPTION := "Description"
const KEY_PERKS := "perks"

## Box every icon is fitted into when the scene's Sprite2D_image has no placeholder
## texture to take the size from.
@export var icon_box := Vector2(240.0, 230.0)
## Space kept left and right of the content inside the panel.
@export_range(0.0, 400.0, 1.0, "suffix:px") var side_margin := 60.0
## Space kept below the content inside the panel.
@export_range(0.0, 400.0, 1.0, "suffix:px") var bottom_margin := 20.0

@onready var panel: Control = $Panel
@onready var content: Control = panel.get_node_or_null("VBoxContainer") as Control
@onready var image: Sprite2D = find_child("Sprite2D_image", true, false) as Sprite2D
@onready var description_label: Label = find_child("Label_description", true, false) as Label
@onready var name_label: Label = get_node_or_null("Panel/VBoxContainer/HBoxContainer/Label") as Label

var _entry := {}
## The panel's designed height (from the scene): cards are never shorter than this.
var _design_panel_height := 0.0
var _relayout_running := false


## Call before or after the card enters the tree.
func setup(entry: Dictionary) -> void:
	_entry = entry
	if is_node_ready():
		_apply()


func _ready() -> void:
	# The placeholder image's on-screen size is the box every icon is fitted into.
	if image and image.texture:
		icon_box = image.texture.get_size() * image.scale.abs()
	_design_panel_height = panel.custom_minimum_size.y
	# The panel stretches with the list (e.g. other screen widths): keep the content on it.
	panel.resized.connect(_relayout)
	if not _entry.is_empty():
		_apply()


func _apply() -> void:
	if name_label:
		name_label.text = str(_entry.get(KEY_NAME, ""))
	if image:
		_show_image(_entry.get(KEY_IMAGE_NAME))
	if description_label:
		description_label.text = describe(_entry)
	_relayout.call_deferred()


## Description, then one line per perk.
static func describe(entry: Dictionary) -> String:
	var lines: PackedStringArray = []
	var description: Variant = entry.get(KEY_DESCRIPTION)
	if description is String:
		lines.append(description)
	var perks: Variant = entry.get(KEY_PERKS)
	if perks is Array:
		for perk in perks:
			if perk is String:
				lines.append(perk)
	return "\n".join(lines)


func _show_image(image_name: Variant) -> void:
	var path := ICON_DIR.path_join(image_name) if image_name is String and image_name != "" else ""
	var texture: Texture2D = load(path) as Texture2D if path != "" and ResourceLoader.exists(path) else null
	if texture == null:
		push_warning("UnitListItem: no icon for \"%s\" (%s = %s)." % [_entry.get(KEY_NAME, "?"), KEY_IMAGE_NAME, image_name])
		image.visible = false
		return
	image.texture = texture
	var size := texture.get_size()
	image.scale = Vector2.ONE * minf(icon_box.x / size.x, icon_box.y / size.y)
	image.visible = true


## Fits the content to the card once the layout has settled (an auto-wrapping label
## reports one word per line until it has its width):
##   - the content box spans the panel's width (less side_margin each side); the image
##     stays centred in its row
##   - the content box and the panel grow when the text needs more than the designed
##     height (never shorter than designed)
func _relayout() -> void:
	if content == null or not is_inside_tree() or _relayout_running:
		return
	_relayout_running = true
	# The tree is kept: the card may leave it while waiting (e.g. the page is closed).
	var tree := get_tree()
	await tree.process_frame
	if not is_inside_tree():
		return
	if is_instance_valid(content):
		content.position.x = side_margin
		content.size.x = maxf(panel.size.x - side_margin * 2.0, 0.0)
	# Let the containers re-sort for the new width before measuring.
	for i in 2:
		await tree.process_frame
		if not is_inside_tree():
			return
	if is_instance_valid(content) and (description_label == null or description_label.size.x > 0.0):
		var row := image.get_parent() as Control if image else null
		if row:
			image.position.x = row.size.x * 0.5
		# A free-standing container only ever grows to its content: collapse it to its
		# real minimum, then keep at least the designed height.
		content.size.y = 0.0
		content.size.y = maxf(content.size.y, _design_panel_height - content.position.y - bottom_margin)
		panel.custom_minimum_size.y = maxf(_design_panel_height, content.position.y + content.size.y + bottom_margin)
	_relayout_running = false

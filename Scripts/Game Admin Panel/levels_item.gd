extends FoldableContainer
## One sub-level in the Game Admin Panel's Levels page (LevelsItem.tscn): shows one
## entry of a GameLevels.json Levels[].SubLevel array (call setup(sub_level, index)).
##
##   StartingBudget -> LabelStartingBudget
##   totalEneny     -> LabelNumberOfEnemy
##   title          -> "Level N" (position in the stage)
##   Waves[]        -> one copy of the designed wave block (the first child of
##                     VBoxContainer_wave) per wave, in file order:
##                       WaveName      -> Label_wave_name
##                       numberOfEnemy -> Label_numberOfEnemy
## A missing value shows "-".

const KEY_STARTING_BUDGET := "StartingBudget"
const KEY_TOTAL_ENEMIES := "totalEneny"
const KEY_WAVES := "Waves"
const KEY_WAVE_NAME := "WaveName"
const KEY_WAVE_ENEMIES := "numberOfEnemy"

@onready var starting_budget_label: Label = find_child("LabelStartingBudget", true, false)
@onready var enemy_count_label: Label = find_child("LabelNumberOfEnemy", true, false)
@onready var wave_list: Container = find_child("VBoxContainer_wave", true, false)

var data: Dictionary = {}
## Detached copy of the designed wave block; one is duplicated per wave.
var _wave_template: Control


func _ready() -> void:
	if wave_list and wave_list.get_child_count() > 0:
		_wave_template = wave_list.get_child(0).duplicate() as Control


## Fills the item from one raw "SubLevel" entry; `index` is its position in the stage.
func setup(sub_level: Dictionary, index: int) -> void:
	data = sub_level
	if not is_node_ready():
		await ready
	title = "Level %d" % (index + 1)
	if starting_budget_label:
		starting_budget_label.text = _format(sub_level.get(KEY_STARTING_BUDGET))
	if enemy_count_label:
		enemy_count_label.text = _format(sub_level.get(KEY_TOTAL_ENEMIES))
	populate_waves(sub_level.get(KEY_WAVES, []))


## Rebuilds the wave list with one wave block per entry of `waves`.
func populate_waves(waves: Variant) -> void:
	if wave_list == null or _wave_template == null:
		push_warning("LevelsItem: no wave block in VBoxContainer_wave; the waves are not listed.")
		return
	for child in wave_list.get_children():
		wave_list.remove_child(child)
		child.queue_free()
	if not waves is Array:
		return
	for i in waves.size():
		if not waves[i] is Dictionary:
			continue
		var block := _wave_template.duplicate() as Control
		block.name = "Wave_%d" % (i + 1)
		wave_list.add_child(block)
		_set_label(block, "Label_wave_name", _format(waves[i].get(KEY_WAVE_NAME)))
		_set_label(block, "Label_numberOfEnemy", _format(waves[i].get(KEY_WAVE_ENEMIES)))


func _set_label(root: Node, label_name: String, text: String) -> void:
	var label := root.find_child(label_name, true, false) as Label
	if label:
		label.text = text


func _format(value: Variant) -> String:
	if value is int or value is float:
		var number := float(value)
		return str(int(number)) if is_equal_approx(number, roundf(number)) else str(snappedf(number, 0.01))
	if value == null or str(value).strip_edges() == "":
		return "-"
	return str(value)

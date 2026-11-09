extends FoldableContainer
## One sub-level in the Game Admin Panel's Levels page (LevelsItem.tscn): shows one
## entry of a GameLevels.json Levels[].SubLevel array (call setup(sub_level, index)).
##
##   StartingBudget -> LabelStartingBudget
##   totalEneny     -> LabelNumberOfEnemy
##   title          -> "Level N" (position in the stage)
##   Waves[]        -> one copy of the designed wave block (the child of the item's
##                     VBoxContainer that holds PanelContainer_wave) per wave, in
##                     file order, below the header:
##                       WaveName      -> Label_wave_name
##                       numberOfEnemy -> Label_numberOfEnemy
##                       Enemy[]       -> one EnemyItem per entry that has an EnemiesId,
##                                        in the wave's HFlowContainer, filled from the
##                                        "enemies" entry with that id (see enemy_item.gd)
## A missing value shows "-".

const KEY_STARTING_BUDGET := "StartingBudget"
const KEY_TOTAL_ENEMIES := "totalEneny"
const KEY_WAVES := "Waves"
const KEY_WAVE_NAME := "WaveName"
const KEY_WAVE_ENEMIES := "numberOfEnemy"
const KEY_WAVE_ENEMY_LIST := "Enemy"
const KEY_ENEMY_ID := "EnemiesId"
const KEY_ENEMY_COUNT := "Count"
const ENEMY_ITEM_SCENE := preload("res://scenes/Game Admin Panel/EnemyItem.tscn")
const ENEMY_LIST := "HFlowContainer"
const WAVE_PANEL := "PanelContainer_wave"

@onready var starting_budget_label: Label = find_child("LabelStartingBudget", true, false)
@onready var enemy_count_label: Label = find_child("LabelNumberOfEnemy", true, false)
## Container that holds the wave blocks, and the index of the first block in it
## (anything before it, such as the budget header, is kept).
var wave_list: Container
var _wave_index := 0

var data: Dictionary = {}
## EnemiesId (int) -> "enemies" entry, given by setup().
var _enemies_by_id: Dictionary = {}
## Detached copy of the designed wave block; one is duplicated per wave.
var _wave_template: Control


func _ready() -> void:
	var wave_panel := find_child(WAVE_PANEL, true, false)
	if wave_panel == null:
		return
	# The wave block is the ancestor of PanelContainer_wave that sits directly in
	# the item's top VBoxContainer.
	var block: Node = wave_panel
	while block.get_parent() and block.get_parent().get_parent() != self:
		block = block.get_parent()
	if block.get_parent() == null or block.get_parent() == self:
		return
	wave_list = block.get_parent() as Container
	_wave_index = block.get_index()
	_wave_template = block.duplicate() as Control


## Fills the item from one raw "SubLevel" entry; `index` is its position in the stage.
## `enemies_by_id` maps EnemiesId -> "enemies" entry, for the wave enemy cards.
func setup(sub_level: Dictionary, index: int, enemies_by_id: Dictionary = {}) -> void:
	data = sub_level
	_enemies_by_id = enemies_by_id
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
		push_warning("LevelsItem: no %s wave block found; the waves are not listed." % WAVE_PANEL)
		return
	for child in wave_list.get_children().slice(_wave_index):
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
		populate_enemies(block.find_child(ENEMY_LIST, true, false), waves[i].get(KEY_WAVE_ENEMY_LIST, []))


## Rebuilds `list` with one EnemyItem per wave enemy entry that has an EnemiesId
## found in the "enemies" list. Entries without an id are left out.
func populate_enemies(list: Node, wave_enemies: Variant) -> void:
	if list == null:
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	if not wave_enemies is Array:
		return
	for entry in wave_enemies:
		if not entry is Dictionary:
			continue
		var id: Variant = entry.get(KEY_ENEMY_ID)
		if not (id is int or id is float):
			continue
		var enemy: Variant = _enemies_by_id.get(int(id))
		if not enemy is Dictionary:
			push_warning("LevelsItem: no enemy with EnemiesId %d in \"enemies\"." % int(id))
			continue
		var item := ENEMY_ITEM_SCENE.instantiate()
		item.name = "EnemyItem_%d" % int(id)
		list.add_child(item)
		item.setup(enemy, entry.get(KEY_ENEMY_COUNT))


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

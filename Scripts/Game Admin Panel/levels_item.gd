extends FoldableContainer
## One sub-level in the Game Admin Panel's Levels page (LevelsItem.tscn): shows one
## entry of a GameLevels.json Levels[].SubLevel array (call setup(sub_level, index)).
##
##   StartingBudget -> LabelStartingBudget
##   totalEneny     -> LabelNumberOfEnemy
##   title          -> "Level N" (position in the stage)
## A missing value shows "-".

const KEY_STARTING_BUDGET := "StartingBudget"
const KEY_TOTAL_ENEMIES := "totalEneny"

@onready var starting_budget_label: Label = find_child("LabelStartingBudget", true, false)
@onready var enemy_count_label: Label = find_child("LabelNumberOfEnemy", true, false)

var data: Dictionary = {}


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


func _format(value: Variant) -> String:
	if value is int or value is float:
		var number := float(value)
		return str(int(number)) if is_equal_approx(number, roundf(number)) else str(snappedf(number, 0.01))
	if value == null or str(value).strip_edges() == "":
		return "-"
	return str(value)

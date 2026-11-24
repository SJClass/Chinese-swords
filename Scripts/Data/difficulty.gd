class_name Difficulty
## The three difficulty modes (research report, section 6). The player picks one on the
## mission briefing (GameLevels page); it is stored in Settings ("gameplay/difficulty",
## user://settings.cfg) and applies to every battle started after that.
##
##   lever          applied in                               Recruit  Soldier  Veteran
##   enemy health   UnitStats.apply (enemies' max_health)    x0.8     x1.0     x1.2
##   enemy damage   UnitStats.apply (enemies' damage stat)   x0.75    x1.0     x1.15
##   supply         WarScene.load_selected_sublevel          x1.25    x1.0     x0.9
##   HQ health      WarScene (the sector's max damage)       x1.5     x1.0     x0.75
##   wave gap       WaveDirector.configure (wave_gap)        x1.5     x1.0     x0.625  (12 / 8 / 5 s)
##
## Not scaled, on purpose: the kill bounty (UnitStats.bounty_of uses the JSON Health)
## and the early-send bonus (WarScene uses the mission's base SectorMaxDamage), so an
## easier mode never pays less. Stars, completion and unlocks don't depend on the mode.

enum Mode { RECRUIT, SOLDIER, VETERAN }

const SETTING := "gameplay/difficulty"
## Whether the first-launch question ("New to tower defence?") has been answered.
const SETTING_ASKED := "gameplay/difficulty_asked"
const DEFAULT := Mode.SOLDIER
const NAMES: Array[String] = ["RECRUIT", "SOLDIER", "VETERAN"]
## The plain meaning of each mode, shown with its name.
const LEVELS: Array[String] = ["EASY", "MEDIUM", "HARD"]

const ENEMY_HEALTH := &"enemy_health"
const ENEMY_DAMAGE := &"enemy_damage"
const SUPPLY := &"supply"
const HQ_HEALTH := &"hq_health"
const WAVE_GAP := &"wave_gap"

## Mode -> lever -> multiplier.
const TABLE := [
	{ENEMY_HEALTH: 0.8, ENEMY_DAMAGE: 0.75, SUPPLY: 1.25, HQ_HEALTH: 1.5, WAVE_GAP: 1.5},
	{ENEMY_HEALTH: 1.0, ENEMY_DAMAGE: 1.0, SUPPLY: 1.0, HQ_HEALTH: 1.0, WAVE_GAP: 1.0},
	{ENEMY_HEALTH: 1.2, ENEMY_DAMAGE: 1.15, SUPPLY: 0.9, HQ_HEALTH: 0.75, WAVE_GAP: 0.625},
]


## The selected mode (Settings), or Soldier when Settings isn't loaded.
static func current() -> int:
	var settings := _settings()
	var mode := int(settings.get_value(SETTING)) if settings else DEFAULT
	return clampi(mode, 0, TABLE.size() - 1)


static func set_current(mode: int) -> void:
	var settings := _settings()
	if settings:
		settings.set_value(SETTING, clampi(mode, 0, TABLE.size() - 1))
		settings.save()


static func mode_name(mode: int = -1) -> String:
	return NAMES[clampi(current() if mode < 0 else mode, 0, NAMES.size() - 1)]


## Name and plain meaning, e.g. "RECRUIT (EASY)".
static func mode_label(mode: int = -1) -> String:
	var m := clampi(current() if mode < 0 else mode, 0, NAMES.size() - 1)
	return "%s (%s)" % [NAMES[m], LEVELS[m]]


## The current mode's multiplier for `lever` (1.0 for an unknown lever).
static func factor(lever: StringName, mode: int = -1) -> float:
	var row: Dictionary = TABLE[clampi(current() if mode < 0 else mode, 0, TABLE.size() - 1)]
	return float(row.get(lever, 1.0))


## A mission's starting Supply in the current mode (rounded); a negative `base`
## (no StartingBudget) is returned as it is.
static func supply(base: float, mode: int = -1) -> float:
	return roundf(base * factor(SUPPLY, mode)) if base >= 0.0 else base


static func _settings() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"Settings") if tree else null

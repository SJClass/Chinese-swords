class_name GameLevelData
extends RefCounted
## Loads GameLevels.json, the single source of truth for level configuration, checks
## it, and gives it to everyone who needs it: the levels page, the admin panel and
## the game. No UI code here, and no other script reads JSON keys directly.
##
##   var data := GameLevelData.get_shared()      # loaded once, then cached
##   if data.ok:
##       for level in data.levels: ...
##
## JSON layout (required keys and types):
##   Levels[]
##     LevelId int (unique), LevelName string, SubLevel[]
##     SubLevel[]
##       SublevelId int (unique), IsCompleted bool, Stars int 0..3,
##       (optional) EnemiesDestroyed, DefendersDeployed, DefendersLost int,
##       GroundCaptured int (percent 0..100): the victory behind Stars,
##       totalEneny int, Waves[]
##       Waves[]
##         WaveName string, numberOfEnemy int, Enemy[]
##         Enemy[]
##           Name string (enemy scene file, e.g. "Soldier.tscn"), Count int
##
## Every object becomes a dictionary with its known fields under fixed names, a
## "valid" flag and "raw" (the original object, so new JSON fields are never lost):
##   level     {id, name, sub_levels, valid, raw}
##   sub-level {id, level_id, total_enemies, is_completed, stars, victory_stats,
##              waves, valid, raw}
##   wave      {name, number_of_enemies, units, raw}
##   unit      {scene, scene_path, count, raw}
##
## Problems are collected, never thrown:
##   errors             the file can't be used at all (missing, invalid JSON, no Levels)
##   validation_errors  a stage / sub-level is broken (it is marked valid = false and
##                      must not be played); each message says where
##   warnings           suspicious but usable (e.g. totals that don't add up)

const DEFAULT_PATH := "res://GameLevels.json"

## Key names in the JSON (one place, so a future rename is a one-line change).
const KEY_LEVELS := "Levels"
const KEY_LEVEL_ID := "LevelId"
const KEY_LEVEL_NAME := "LevelName"
const KEY_SUB_LEVELS := "SubLevel"
const KEY_SUB_LEVEL_ID := "SublevelId"
const KEY_COMPLETED := "IsCompleted"
const KEY_STARS := "Stars"
## Optional: the debrief of the victory behind Stars (saved with it by GameManager):
## enemies destroyed, defenders deployed, defenders lost (ints) and ground captured
## (whole percent 0..100). Missing = 0.
const KEY_ENEMIES_DESTROYED := "EnemiesDestroyed"
const KEY_DEFENDERS_DEPLOYED := "DefendersDeployed"
const KEY_DEFENDERS_LOST := "DefendersLost"
const KEY_GROUND_CAPTURED := "GroundCaptured"
const VICTORY_STAT_KEYS := [KEY_ENEMIES_DESTROYED, KEY_DEFENDERS_DEPLOYED, KEY_DEFENDERS_LOST, KEY_GROUND_CAPTURED]
const KEY_TOTAL_ENEMIES := "totalEneny"
## Optional: the defender budget (WarScene.Total_destroyed_enemy_health) the sub-level
## starts with. Missing = WarScene's default_starting_budget.
const KEY_STARTING_BUDGET := "StartingBudget"
## Optional: extra budget on top of StartingBudget (the sub-level starts with both).
## Missing, null or empty = no bonus.
const KEY_BONUS := "bonus"
## Optional: columns of ground each side holds at the start (red from the left, blue
## from the right). Missing = the campaign rule (WeaponPlacementManager.start_ground_columns).
const KEY_START_GROUND := "StartGround"
## Optional: the damage the protected sector (HQ, Area2D_sector) can take in this
## sub-level before it is destroyed. Missing or invalid = the sector's scene default.
const KEY_SECTOR_MAX_DAMAGE := "SectorMaxDamage"
const KEY_WAVES := "Waves"
const KEY_WAVE_NAME := "WaveName"
const KEY_WAVE_ENEMIES := "numberOfEnemy"
const KEY_UNITS := "Enemy"
const KEY_UNIT_NAME := "Name"
const KEY_UNIT_COUNT := "Count"
const MAX_STARS := 3
## Optional, on a Level: the stars the player needs in the PREVIOUS stage before this
## stage opens (see is_stage_unlocked). Missing = DEFAULT_STARS_TO_UNLOCK.
const KEY_STARS_TO_UNLOCK := "StarsToUnlock"
## Optional, on a Level (stage): the ground of its battles, a tile map layer of
## CommonBGTiles.tscn by node name ("background_desert", "Background_plain", …). Without
## it the scene's own ground (background_GreenMud) is used. A player who chose "Default"
## for the ground on the Settings screen sees their own ground instead.
const KEY_TILE_MAP := "TileMap"
const DEFAULT_STARS_TO_UNLOCK := 35

## Enemy scene file names used in the JSON -> project scene paths (for the game).
const ENEMY_SCENE_PATHS := {
	"Soldier.tscn": "res://scenes/Enemy/Soldier/Soldier.tscn",
	"SoldierWithRocket.tscn": "res://scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn",
	"TankInfantryFightingVehicle.tscn": "res://scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn",
	"ParaTank.tscn": "res://scenes/Enemy/Para Tank/ParaTank.tscn",
	"TankHeavyVehicle.tscn": "res://scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn",
	"FlameTank.tscn": "res://scenes/Enemy/FlameTank/FlameTank.tscn",
	"HelicopterGunship.tscn": "res://scenes/Enemy/Helicopter Gunship/HelicopterGunship.tscn",
	"HelicopterMissileLauncher.tscn": "res://scenes/Enemy/Helicopter Missile launcher/HelicopterMissileLauncher.tscn",
	"JetFighter.tscn": "res://scenes/Enemy/JetFighter/JetFighter.tscn",
	"SuicideHeavyDrone.tscn": "res://scenes/Enemy/suicide-Heavy-drone/SuicideHeavyDrone.tscn",
	"SuicideLightDrone.tscn": "res://scenes/Enemy/Suicide-light-drone/SuicideLightDrone.tscn",
	"JetBomber.tscn": "res://scenes/Enemy/JetBomber/JetBomber.tscn",
	"StealthBomber.tscn": "res://scenes/Enemy/StealthBomber/StealthBomber.tscn",
	"A10JetBomber.tscn": "res://scenes/Enemy/A-10 Jet bomber/A10JetBomber.tscn",
	"DroneWithGun.tscn": "res://scenes/Enemy/Drones/DroneWithGun.tscn",
	"DroneWithRockets.tscn": "res://scenes/Enemy/Drones/DroneWithRockets.tscn",
	"BallisticMissiles.tscn": "res://scenes/Enemy/Ballistic missiles/BallisticMissiles.tscn",
	"RocketLaunchTruck.tscn": "res://scenes/Enemy/RocketLaunchTruck/RocketLaunchTruck.tscn",
	"AirDropFlight.tscn": "res://scenes/Enemy/AirDropFlight/AirDropFlight.tscn",
	"HeavyLiftTiltrotor.tscn": "res://scenes/Enemy/Heavy-lift tiltrotor/HeavyLiftTiltrotor.tscn",
	"ArmoredPersonnelCarrier.tscn": "res://scenes/Enemy/ArmoredPersonnelCarrier/ArmoredPersonnelCarrier.tscn",
	"RailBotGun.tscn": "res://scenes/Enemy/RailBotGun/RailBotGun.tscn",
	"RailBotHeavyGun.tscn": "res://scenes/Enemy/RailBotHeavyGun/RailBotHeavyGun.tscn",
	"HowitzerGunTanker.tscn": "res://scenes/Enemy/HowitzerGunTanker/HowitzerGunTanker.tscn",
	"WheeledHowitzer.tscn": "res://scenes/Enemy/Wheeled Howitzer Gun tanker/WheeledHowitzer.tscn",
}

static var _shared: GameLevelData
## The mission chosen on the levels page, handed to the game (ids, not indexes).
static var active_level_id := -1
static var active_sub_level_id := -1

## Where the data came from.
var path := ""
## True when the file was read and has the expected top-level shape.
var ok := false
## The parsed JSON exactly as in the file.
var raw: Variant = null
## Normalised levels (see the layout above).
var levels: Array[Dictionary] = []
var errors: PackedStringArray = []
var validation_errors: PackedStringArray = []
var warnings: PackedStringArray = []

var _level_ids := {}
var _sub_level_ids := {}
## The last SectorMaxDamage seen while parsing (sub-levels in JSON order); -1 = none yet.
var _last_sector_max := -1.0


## The level data loaded once and shared by everyone (admin panel, game). The
## GameManager autoload loads it (configuration + the player's saved IsCompleted);
## without it (e.g. a bare test) the plain file is read.
static func get_shared(reload := false) -> GameLevelData:
	if _shared == null or reload:
		var tree := Engine.get_main_loop() as SceneTree
		var manager: Node = tree.root.get_node_or_null("GameManager") if tree else null
		if manager:
			manager.reload_level_data()  # calls set_shared()
		else:
			_shared = load_from_file()
	return _shared


static func set_shared(data: GameLevelData) -> void:
	_shared = data


## Reads and parses `file_path`. Always returns an object; check `ok` / `errors`.
## res:// paths work in exported builds (Web included): the export presets include
## "*.json".
static func load_from_file(file_path := DEFAULT_PATH) -> GameLevelData:
	var data := GameLevelData.new()
	data.path = file_path
	if not FileAccess.file_exists(file_path):
		data.errors.append("%s not found." % file_path)
		return data
	var text := FileAccess.get_file_as_string(file_path)
	if text.is_empty() and FileAccess.get_open_error() != OK:
		data.errors.append("Can't read %s (%s)." % [file_path, error_string(FileAccess.get_open_error())])
		return data
	data.parse(text)
	data.report_problems()
	return data


## Parses JSON text (also used by tests). Fills levels and the problem lists.
func parse(text: String) -> void:
	levels.clear()
	errors.clear()
	validation_errors.clear()
	warnings.clear()
	_level_ids.clear()
	_sub_level_ids.clear()
	_last_sector_max = -1.0
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("Invalid JSON in %s, line %d: %s" % [path, json.get_error_line() + 1, json.get_error_message()])
		ok = false
		return
	raw = json.data
	if not raw is Dictionary or not (raw as Dictionary).has(KEY_LEVELS):
		errors.append("Unexpected structure in %s: expected an object with a \"%s\" list." % [path, KEY_LEVELS])
		ok = false
		return
	var level_list: Variant = raw[KEY_LEVELS]
	if not level_list is Array:
		errors.append("\"%s\" should be a list, found %s." % [KEY_LEVELS, type_string(typeof(level_list))])
		ok = false
		return
	for i in level_list.size():
		var where := "Stage %d" % (i + 1)
		if level_list[i] is Dictionary:
			levels.append(_normalize_level(level_list[i], where))
		else:
			_invalid(where, "is not an object")
	ok = true


## Sends the problems to the debugger: every error on its own line (each one makes
## something unusable), the softer warnings as one summary (the full list is in
## verbose output).
func report_problems() -> void:
	for message in errors:
		push_error("GameLevels.json: %s" % message)
	for message in validation_errors:
		push_error("GameLevels.json validation error: %s" % message)
	if not warnings.is_empty():
		push_warning("GameLevels.json: %d data warning%s, e.g. %s (full list: run with --verbose)" \
			% [warnings.size(), "" if warnings.size() == 1 else "s", warnings[0]])
		for message in warnings:
			print_verbose("GameLevels.json warning: ", message)


# --- Access helpers -------------------------------------------------------------

func get_level(index: int) -> Dictionary:
	return levels[index] if index >= 0 and index < levels.size() else {}


func get_sub_level(level_index: int, sub_index: int) -> Dictionary:
	var subs: Array = get_level(level_index).get("sub_levels", [])
	return subs[sub_index] if sub_index >= 0 and sub_index < subs.size() else {}


func get_level_by_id(level_id: int) -> Dictionary:
	for level in levels:
		if level.id == level_id:
			return level
	return {}


func get_sub_level_by_id(sub_level_id: int) -> Dictionary:
	for level in levels:
		for sub in level.sub_levels:
			if sub.id == sub_level_id:
				return sub
	return {}


## Progress of one stage: cleared / total sub-levels and stars / max stars.
func get_stage_progress(level_index: int) -> Dictionary:
	var subs: Array = get_level(level_index).get("sub_levels", [])
	var cleared := 0
	var stars := 0
	for sub in subs:
		if sub.is_completed:
			cleared += 1
		stars += int(sub.stars)
	return {"cleared": cleared, "total": subs.size(), "stars": stars, "max_stars": subs.size() * MAX_STARS}


## Progression, derived from IsCompleted: the first stage that isn't fully cleared
## is the current one (-1 when every stage is cleared). It may still be locked by the
## star gate: see is_stage_unlocked.
func get_current_stage_index() -> int:
	for i in levels.size():
		var progress := get_stage_progress(i)
		if progress.cleared < progress.total:
			return i
	return -1


## Stars the player needs in the stage before `level_index` to open it: the Level's
## StarsToUnlock, else DEFAULT_STARS_TO_UNLOCK; never more than that stage can give.
## 0 for the first stage.
func get_stars_to_unlock(level_index: int) -> int:
	if level_index <= 0 or level_index >= levels.size():
		return 0
	var wanted := int(get_level(level_index).get("stars_to_unlock", -1))
	if wanted < 0:
		wanted = DEFAULT_STARS_TO_UNLOCK
	return mini(wanted, int(get_stage_progress(level_index - 1).max_stars))


## Whether the player may play stage `level_index`:
##   - the first stage always;
##   - a stage with a cleared mission always (a stage that was played never locks again);
##   - otherwise every mission of the previous stage must be cleared AND that stage
##     must have at least get_stars_to_unlock() stars.
func is_stage_unlocked(level_index: int) -> bool:
	if level_index <= 0:
		return level_index == 0 and not levels.is_empty()
	if level_index >= levels.size():
		return false
	if int(get_stage_progress(level_index).cleared) > 0:
		return true
	var previous := get_stage_progress(level_index - 1)
	return int(previous.cleared) >= int(previous.total) and int(previous.stars) >= get_stars_to_unlock(level_index)


## True when stage `level_index` is closed only by the star count: the previous stage
## is fully cleared but has too few stars.
func is_stage_star_locked(level_index: int) -> bool:
	if level_index <= 0 or level_index >= levels.size() or is_stage_unlocked(level_index):
		return false
	var previous := get_stage_progress(level_index - 1)
	return int(previous.cleared) >= int(previous.total)


## Project path of an enemy scene named in the JSON ("Soldier.tscn"), or "" if unknown.
static func resolve_enemy_scene_path(scene_name: String) -> String:
	return ENEMY_SCENE_PATHS.get(scene_name, "")


## Remembers the mission to play (set by the levels page before opening the game).
static func set_active_sub_level(level_id: int, sub_level_id: int) -> void:
	active_level_id = level_id
	active_sub_level_id = sub_level_id


## Makes the first level's first sub-level (in JSON order) the active mission, e.g.
## for "New Game" from the landing page. Returns false if the data has none.
static func select_first_sub_level() -> bool:
	var data := get_shared()
	if data.ok:
		for level in data.levels:
			if not level.sub_levels.is_empty():
				set_active_sub_level(int(level.id), int(level.sub_levels[0].id))
				return true
	set_active_sub_level(-1, -1)
	return false


## The mission the game should play: the chosen one, or the first one when nothing
## was chosen. Returns {ok, level, sub_level} or {ok = false, error}.
static func resolve_active_sub_level() -> Dictionary:
	var data := get_shared()
	if not data.ok:
		return {"ok": false, "error": "GameLevels.json can't be used: %s" % "; ".join(data.errors)}
	if active_sub_level_id < 0 and not select_first_sub_level():
		return {"ok": false, "error": "GameLevels.json has no sub-levels to play."}
	var level := data.get_level_by_id(active_level_id)
	if level.is_empty():
		return {"ok": false, "error": "LevelId %d not found in GameLevels.json." % active_level_id}
	var sub: Dictionary = {}
	for candidate in level.sub_levels:
		if candidate.id == active_sub_level_id:
			sub = candidate
	if sub.is_empty():
		return {"ok": false, "error": "SublevelId %d not found in LevelId %d." % [active_sub_level_id, active_level_id]}
	if not sub.valid:
		return {"ok": false, "error": "LevelId %d, SublevelId %d has data errors (see the validation errors)." % [active_level_id, active_sub_level_id]}
	return {"ok": true, "level": level, "sub_level": sub}


## The configuration of the mission the game plays (see resolve_active_sub_level()),
## or {} when there is none.
static func get_active_sub_level() -> Dictionary:
	var mission := resolve_active_sub_level()
	return mission.sub_level if mission.ok else {}


# --- Normalisation and validation ------------------------------------------------

func _normalize_level(source: Dictionary, where: String) -> Dictionary:
	var level := {"raw": source, "valid": true, "sub_levels": [] as Array[Dictionary]}
	level.id = _require_int(source, KEY_LEVEL_ID, where, level)
	where = "%s (%s %s)" % [where, KEY_LEVEL_ID, level.id] if level.id != null else where
	if level.id != null:
		if _level_ids.has(level.id):
			_invalid(where, "duplicate %s %s (also used by %s)" % [KEY_LEVEL_ID, level.id, _level_ids[level.id]], level)
		_level_ids[level.id] = where
	level.name = _require(source, KEY_LEVEL_NAME, TYPE_STRING, where, level, "")
	if source.get(KEY_LEVEL_NAME) is String and level.name.strip_edges() == "":
		_invalid(where, "%s is empty" % KEY_LEVEL_NAME, level)
	# Optional, never blocks the stage: -1 = not set (DEFAULT_STARS_TO_UNLOCK applies).
	level.stars_to_unlock = -1
	if source.has(KEY_STARS_TO_UNLOCK):
		var wanted: Variant = source[KEY_STARS_TO_UNLOCK]
		if (wanted is int or wanted is float) and is_finite(float(wanted)) and float(wanted) >= 0.0:
			level.stars_to_unlock = int(wanted)
		else:
			warnings.append("%s: %s should be a number >= 0, found %s; the default %d is used." % [where, KEY_STARS_TO_UNLOCK, JSON.stringify(wanted), DEFAULT_STARS_TO_UNLOCK])
	# Optional, never blocks the stage: "" = not set (the ground scene's own default).
	level.tile_map = ""
	if source.has(KEY_TILE_MAP):
		var map_name: Variant = source[KEY_TILE_MAP]
		if map_name is String:
			level.tile_map = (map_name as String).strip_edges()
		else:
			warnings.append("%s: %s should be a tile map name (text), found %s; the default ground is used." % [where, KEY_TILE_MAP, JSON.stringify(map_name)])
	var subs: Variant = _require(source, KEY_SUB_LEVELS, TYPE_ARRAY, where, level, [])
	for i in subs.size():
		var sub_where := "%s, Sub Level %d" % [where, i + 1]
		if subs[i] is Dictionary:
			level.sub_levels.append(_normalize_sub_level(subs[i], sub_where, level.id))
		else:
			_invalid(sub_where, "is not an object", level)
	if level.id == null:
		level.id = -1
	return level


func _normalize_sub_level(source: Dictionary, where: String, level_id: Variant) -> Dictionary:
	var sub := {"raw": source, "valid": true, "level_id": level_id if level_id != null else -1, "waves": [] as Array[Dictionary]}
	sub.id = _require_int(source, KEY_SUB_LEVEL_ID, where, sub)
	if sub.id != null:
		where = "%s (%s %s)" % [where, KEY_SUB_LEVEL_ID, sub.id]
		if _sub_level_ids.has(sub.id):
			_invalid(where, "duplicate %s %s (also used by %s)" % [KEY_SUB_LEVEL_ID, sub.id, _sub_level_ids[sub.id]], sub)
		_sub_level_ids[sub.id] = where
	else:
		sub.id = -1
	sub.is_completed = _require(source, KEY_COMPLETED, TYPE_BOOL, where, sub, false)
	sub.stars = _require_int(source, KEY_STARS, where, sub, 0, MAX_STARS)
	if sub.stars == null:
		sub.stars = 0
	# Optional victory debrief, never blocks the mission: 0 when missing or wrong.
	sub.victory_stats = {}
	for key in VICTORY_STAT_KEYS:
		var value: Variant = source.get(key, 0)
		if (value is int or value is float) and is_finite(float(value)) and value >= 0:
			sub.victory_stats[key] = int(value)
		else:
			sub.victory_stats[key] = 0
			warnings.append("%s: %s should be a whole number >= 0, found %s; 0 is used." % [where, key, JSON.stringify(value)])
	sub.total_enemies = _require_int(source, KEY_TOTAL_ENEMIES, where, sub, 0)
	if sub.total_enemies == null:
		sub.total_enemies = 0
	# Optional, never blocks the mission: -1 = not set (WarScene uses its default).
	sub.starting_budget = -1.0
	if source.has(KEY_STARTING_BUDGET):
		var budget: Variant = source[KEY_STARTING_BUDGET]
		if (budget is int or budget is float) and budget >= 0:
			sub.starting_budget = float(budget)
		else:
			warnings.append("%s: %s should be a number >= 0, found %s; the default is used." % [where, KEY_STARTING_BUDGET, JSON.stringify(budget)])
	# Optional bonus added to the starting budget: 0 when not set.
	sub.bonus = 0.0
	var bonus: Variant = source.get(KEY_BONUS)
	if bonus != null and not (bonus is String and (bonus as String).strip_edges() == ""):
		if (bonus is int or bonus is float) and bonus >= 0:
			sub.bonus = float(bonus)
		else:
			warnings.append("%s: %s should be a number >= 0, found %s; no bonus is added." % [where, KEY_BONUS, JSON.stringify(bonus)])
	# Optional starting ground per side (columns): -1 when not set (the campaign rule).
	sub.start_ground = -1
	if source.has(KEY_START_GROUND):
		var ground: Variant = source[KEY_START_GROUND]
		if (ground is int or ground is float) and int(ground) >= 1:
			sub.start_ground = int(ground)
		else:
			warnings.append("%s: %s should be a whole number >= 1, found %s; the campaign rule is used." % [where, KEY_START_GROUND, JSON.stringify(ground)])
	# Optional, never blocks the mission. Missing (or invalid) = the previous sub-level's
	# value (JSON order: levels, then their sub-levels); -1 when no earlier sub-level has
	# one (the sector keeps its scene default).
	sub.sector_max_damage = _last_sector_max
	if source.has(KEY_SECTOR_MAX_DAMAGE):
		var max_damage: Variant = source[KEY_SECTOR_MAX_DAMAGE]
		if (max_damage is int or max_damage is float) and max_damage > 0:
			sub.sector_max_damage = float(max_damage)
			_last_sector_max = sub.sector_max_damage
		else:
			warnings.append("%s: %s should be a number > 0, found %s; the previous sub-level's value is used." % [where, KEY_SECTOR_MAX_DAMAGE, JSON.stringify(max_damage)])
	var waves: Variant = _require(source, KEY_WAVES, TYPE_ARRAY, where, sub, [])
	var wave_sum := 0
	for i in waves.size():
		var wave_where := "%s, Wave %d" % [where, i + 1]
		if waves[i] is Dictionary:
			var wave := _normalize_wave(waves[i], wave_where, sub)
			wave_sum += int(wave.number_of_enemies)
			sub.waves.append(wave)
		else:
			_invalid(wave_where, "is not an object", sub)
	if sub.valid and sub.waves.is_empty():
		_invalid(where, "has no waves", sub)
	if sub.valid and wave_sum != int(sub.total_enemies):
		warnings.append("%s: waves add up to %d enemies, %s is %d." % [where, wave_sum, KEY_TOTAL_ENEMIES, sub.total_enemies])
	return sub


func _normalize_wave(source: Dictionary, where: String, owner_sub: Dictionary) -> Dictionary:
	var wave := {"raw": source, "units": [] as Array[Dictionary]}
	wave.name = _require(source, KEY_WAVE_NAME, TYPE_STRING, where, owner_sub, "")
	wave.number_of_enemies = _require_int(source, KEY_WAVE_ENEMIES, where, owner_sub, 0)
	if wave.number_of_enemies == null:
		wave.number_of_enemies = 0
	where = "%s (%s)" % [where, wave.name] if wave.name != "" else where
	var units: Variant = _require(source, KEY_UNITS, TYPE_ARRAY, where, owner_sub, [])
	var unit_sum := 0
	for i in units.size():
		var unit_where := "%s, %s %d" % [where, KEY_UNITS, i + 1]
		if units[i] is Dictionary:
			var unit := _normalize_unit(units[i], unit_where, owner_sub)
			unit_sum += int(unit.count)
			wave.units.append(unit)
		else:
			_invalid(unit_where, "is not an object", owner_sub)
	if not wave.units.is_empty() and unit_sum != int(wave.number_of_enemies):
		warnings.append("%s: units add up to %d, %s is %d." % [where, unit_sum, KEY_WAVE_ENEMIES, wave.number_of_enemies])
	return wave


func _normalize_unit(source: Dictionary, where: String, owner_sub: Dictionary) -> Dictionary:
	var unit := {"raw": source}
	unit.scene = _require(source, KEY_UNIT_NAME, TYPE_STRING, where, owner_sub, "")
	unit.count = _require_int(source, KEY_UNIT_COUNT, where, owner_sub, 0)
	if unit.count == null:
		unit.count = 0
	unit.scene_path = resolve_enemy_scene_path(unit.scene)
	if unit.scene != "" and unit.scene_path == "":
		_invalid(where, "unknown enemy scene \"%s\" (known: %s)" % [unit.scene, ", ".join(ENEMY_SCENE_PATHS.keys())], owner_sub)
	return unit


## Value of a required key of the given type. A missing key or a wrong type is a
## validation error that marks `owner` invalid; `fallback` is returned then so
## the rest can still be read and reported.
func _require(source: Dictionary, key: String, type: int, where: String, owner: Dictionary, fallback: Variant) -> Variant:
	if not source.has(key):
		_invalid(where, "missing required property: %s" % key, owner)
		return fallback
	var value: Variant = source[key]
	if typeof(value) != type:
		_invalid(where, "%s should be %s, found %s" % [key, type_string(type), type_string(typeof(value))], owner)
		return fallback
	return value


## A required whole number (JSON numbers arrive as floats), optionally within
## [minimum, maximum]. Returns null when missing or wrong (already reported).
func _require_int(source: Dictionary, key: String, where: String, owner: Dictionary, minimum: Variant = null, maximum: Variant = null) -> Variant:
	if not source.has(key):
		_invalid(where, "missing required property: %s" % key, owner)
		return null
	var value: Variant = source[key]
	if not (value is int or (value is float and is_equal_approx(value, roundf(value)))):
		_invalid(where, "%s should be a whole number, found %s" % [key, JSON.stringify(value)], owner)
		return null
	value = int(value)
	if (minimum != null and value < minimum) or (maximum != null and value > maximum):
		_invalid(where, "%s is %d, expected %s..%s" % [key, value, str(minimum) if minimum != null else "", str(maximum) if maximum != null else ""], owner)
		return null
	return value


func _invalid(where: String, problem: String, owner: Dictionary = {}) -> void:
	validation_errors.append("%s: %s" % [where, problem])
	if not owner.is_empty():
		owner.valid = false

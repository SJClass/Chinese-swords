extends Node
## Global game state (autoload "GameManager"): level completion and defender unlocks.
##
##   if GameManager.complete_level(level_id, sublevel_id):
##       print("Level completed successfully")
##   GameManager.is_level_completed(level_id, sublevel_id)   # -> bool
##   GameManager.get_level_data(level_id, sublevel_id)       # -> normalised sub-level ({} if unknown)
##   GameManager.get_level_data(level_id)                    # -> normalised level
##   GameManager.reload_level_data()                         # -> bool, re-reads the files
##   GameManager.save_level_data()                           # -> bool, writes the progress file
##   GameManager.get_defenders()                             # -> the "Defenders" entries, as in the JSON
##
## Unit stats: every Defender / enemy scene that enters the tree gets the Health,
## firingDamage and firing ranges of its JSON entry (matched by SceneName) before
## its _ready, through UnitStats.apply() (Scripts/Data/unit_stats.gd).
##
## Files:
##   res://GameLevels.json   the level configuration
##   user://GameLevels.json  exported builds only: the same document with the
##                           player's IsCompleted values, written on every completion
## Run from the editor, res://GameLevels.json is the only file: it is read as it is
## (so edits to it, IsCompleted included, always show) and completions are written
## back into it. Exported builds (Web, desktop) can't write res:// (it is packed into
## the .pck): there the configuration comes from res:// with its progress cleared
## (_clear_bundled_progress: editor wins never ship) and every IsCompleted that is
## true in the user:// copy is applied on top (matched by LevelId + SublevelId), so
## updated waves still take effect and progress is never lost. Only IsCompleted and
## the Defenders' isEnabled (unlocks) are ever changed; every other property is kept
## as it is. In an exported build the saved isEnabled = true values are applied the
## same way (matched by DefenderId).
##
## Unlocks: completing a sub-level whose UnlockDefenderId is a DefenderId (not null or
## missing) sets that defender's isEnabled to true, in the same save. isSelected is
## never touched; the weapon menu lists defenders with both true.
##
## The parsed result is handed to GameLevelData (GameLevelData.get_shared()), which
## the levels page, the admin panel and WarScene already read, so there is a single
## copy of the level data in memory. The mission being played stays where it was:
## GameLevelData.active_level_id / active_sub_level_id.

## IsCompleted of a sub-level changed (and was saved).
signal level_completion_changed(level_id: int, sublevel_id: int, is_completed: bool)
## The level data was (re)loaded from the files.
signal level_data_reloaded
## A defender's isEnabled went from false to true (and was saved).
signal defender_unlocked(defender_id: int)

const SOURCE_PATH := GameLevelData.DEFAULT_PATH
const SAVE_PATH := "user://GameLevels.json"
const KEY_DEFENDERS := "Defenders"
const KEY_ENEMIES := "enemies"
const KEY_DEFENDER_ID := "DefenderId"
const KEY_DEFENDER_ENABLED := "isEnabled"
const KEY_SELECTED := "isSelected"
const KEY_UNLOCK_DEFENDER_ID := "UnlockDefenderId"

## True when run from the editor: res://GameLevels.json is read and written directly.
var uses_project_file := OS.has_feature("editor")
## The merged JSON document (configuration + saved progress), exactly as it is saved.
var document: Dictionary = {}
## isSelected of every Defenders / enemies entry as last loaded or saved.
var _saved_selection := []
## SceneName -> its "Defenders" / "enemies" entry, rebuilt on every reload.
var _units_by_scene := {}


func _ready() -> void:
	reload_level_data()
	get_tree().node_added.connect(_on_node_added)


## A Defender or enemy scene entering the tree takes its JSON stats (before _ready).
func _on_node_added(node: Node) -> void:
	if node.scene_file_path == "" or _units_by_scene.is_empty():
		return
	var entry: Variant = _units_by_scene.get(node.scene_file_path.get_file())
	if entry is Dictionary:
		UnitStats.apply(node, entry)


## The "Defenders" or "enemies" entry whose SceneName is `scene_name` ({} if none).
func get_unit_entry(scene_name: String) -> Dictionary:
	return _units_by_scene.get(scene_name, {})


func _index_units() -> void:
	_units_by_scene.clear()
	for key in [KEY_DEFENDERS, KEY_ENEMIES]:
		var entries: Variant = document.get(key)
		if not entries is Array:
			continue
		for entry in entries:
			if entry is Dictionary and entry.get("SceneName") is String:
				_units_by_scene[entry.SceneName] = entry


## Re-reads res://GameLevels.json and the saved progress and replaces the shared
## level data. Returns false when the configuration can't be used (the errors are
## reported, and the shared data then carries them for the UI to show).
func reload_level_data() -> bool:
	var data := GameLevelData.new()
	data.path = SOURCE_PATH
	var source := _read_json(SOURCE_PATH, true)
	if not source.ok:
		document = {}
		_units_by_scene.clear()
		data.errors.append(source.error)
		GameLevelData.set_shared(data)
		level_data_reloaded.emit()
		return false
	document = source.value if source.value is Dictionary else {}
	if not source.value is Dictionary:
		push_error("GameManager: %s should contain a JSON object." % SOURCE_PATH)
	if not uses_project_file:
		_clear_bundled_progress()
		_apply_saved_progress()
	_saved_selection = _selection()
	_index_units()
	# GameLevelData does the validation and the normalised view of the same document.
	data.parse(JSON.stringify(document))
	data.report_problems()
	GameLevelData.set_shared(data)
	level_data_reloaded.emit()
	return data.ok


## The "Defenders" array of GameLevels.json, unchanged and in file order (the
## weapon menu lists the entries with isEnabled and isSelected both true). Empty,
## with a warning, when the key is missing or isn't an array.
func get_defenders() -> Array:
	var defenders: Variant = document.get(KEY_DEFENDERS)
	if defenders is Array:
		return defenders
	push_warning("GameManager: %s has no \"%s\" array; no defenders are listed." % [SOURCE_PATH, KEY_DEFENDERS])
	return []


## The JSON "enemies" array (shown in the Units & Towers list); empty with a warning
## when it is missing.
func get_enemies() -> Array:
	var enemies: Variant = document.get(KEY_ENEMIES)
	if enemies is Array:
		return enemies
	push_warning("GameManager: %s has no \"%s\" array; no enemies are listed." % [SOURCE_PATH, KEY_ENEMIES])
	return []


## Where completions are written: res://GameLevels.json in the editor, else user://.
func get_save_path() -> String:
	return SOURCE_PATH if uses_project_file else SAVE_PATH


## Writes the current document (with the player's progress) to get_save_path().
func save_level_data() -> bool:
	if document.is_empty():
		push_error("GameManager: Failed to save GameLevels.json: no level data loaded.")
		return false
	var path := get_save_path()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("GameManager: Failed to save GameLevels.json (%s: %s)." % [path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(document, "\t", false))
	var error := file.get_error()
	file.close()
	if error != OK:
		push_error("GameManager: Failed to save GameLevels.json (%s: %s)." % [path, error_string(error)])
		return false
	_saved_selection = _selection()
	return true


## True when an isSelected was changed (by the weapon selector) since the file was
## loaded or last saved.
func has_unsaved_selection() -> bool:
	return _selection() != _saved_selection


## Saves the weapon selection: the isSelected of every Defenders / enemies entry, as
## it is now in the loaded document (the weapon selector toggles them there). Nothing
## is written when it hasn't changed. Returns false (reported) when the file can't be
## written.
func save_weapon_selection() -> bool:
	if not has_unsaved_selection():
		return true
	if document.is_empty():
		push_error("GameManager: can't save the weapon selection: GameLevels.json is not loaded.")
		return false
	if not save_level_data():
		return false
	print("GameManager: weapon selection saved to %s." % get_save_path())
	return true


## Marks a sub-level as completed, unlocks its UnlockDefenderId defender (if any),
## saves both and tells everyone. Only call this after a confirmed victory. Returns false (with the reason reported) when the level or
## sub-level doesn't exist or the file can't be written.
func complete_level(level_id: int, sublevel_id: int) -> bool:
	if document.is_empty() and not reload_level_data():
		push_error("GameManager: can't complete LevelId %d, SublevelId %d: GameLevels.json is not loaded." % [level_id, sublevel_id])
		return false
	var sub := _find_sub_level(level_id, sublevel_id)
	if sub.is_empty():
		return false
	if not sub.has(GameLevelData.KEY_COMPLETED):
		push_warning("GameManager: LevelId %d, SublevelId %d has no %s property; adding it." \
			% [level_id, sublevel_id, GameLevelData.KEY_COMPLETED])
	var had_key := sub.has(GameLevelData.KEY_COMPLETED)
	var previous: Variant = sub.get(GameLevelData.KEY_COMPLETED)
	sub[GameLevelData.KEY_COMPLETED] = true
	var unlocked := _unlock_defender_for(sub, level_id, sublevel_id)
	if not save_level_data():
		# Keep memory and disk in agreement.
		if had_key:
			sub[GameLevelData.KEY_COMPLETED] = previous
		else:
			sub.erase(GameLevelData.KEY_COMPLETED)
		if not unlocked.is_empty():
			unlocked[KEY_DEFENDER_ENABLED] = false
		return false
	_update_shared_data(level_id, sublevel_id, true)
	print("GameManager: LevelId %d, SublevelId %d completed (saved to %s)." % [level_id, sublevel_id, get_save_path()])
	level_completion_changed.emit(level_id, sublevel_id, true)
	if not unlocked.is_empty():
		print("GameManager: defender %d (%s) unlocked." % [unlocked[KEY_DEFENDER_ID], unlocked.get("WeaponName", "?")])
		defender_unlocked.emit(unlocked[KEY_DEFENDER_ID])
	return true


## Saves a victory's result into its SubLevel item in GameLevels.json: "Stars" (0..3)
## and the debrief behind it, `stats` with the GameLevelData keys EnemiesDestroyed,
## DefendersDeployed, DefendersLost (ints) and GroundCaptured (percent 0..100).
## The best rating is kept: a run with fewer stars than saved changes nothing; one
## with as many or more replaces Stars and all four values (so they always describe
## the run behind the saved Stars). Returns false only when saving failed.
func save_victory_result(level_id: int, sublevel_id: int, stars: int, stats: Dictionary = {}) -> bool:
	if document.is_empty() and not reload_level_data():
		push_error("GameManager: can't save the result of LevelId %d, SublevelId %d: GameLevels.json is not loaded." % [level_id, sublevel_id])
		return false
	var sub := _find_sub_level(level_id, sublevel_id)
	if sub.is_empty():
		return false
	stars = clampi(stars, 0, GameLevelData.MAX_STARS)
	var saved_stars: Variant = sub.get(GameLevelData.KEY_STARS)
	if (saved_stars is int or saved_stars is float) and int(saved_stars) > stars:
		return true
	var keys: Array = [GameLevelData.KEY_STARS] + GameLevelData.VICTORY_STAT_KEYS
	var previous := {}
	for key in keys:
		if sub.has(key):
			previous[key] = sub[key]
	sub[GameLevelData.KEY_STARS] = stars
	for key in GameLevelData.VICTORY_STAT_KEYS:
		sub[key] = maxi(int(stats.get(key, 0)), 0)
	if not save_level_data():
		# Keep memory and disk in agreement.
		for key in keys:
			if previous.has(key):
				sub[key] = previous[key]
			else:
				sub.erase(key)
		return false
	var level := GameLevelData.get_shared().get_level_by_id(level_id)
	for shared in level.get("sub_levels", []):
		if shared.id == sublevel_id:
			shared.stars = stars
			shared.victory_stats = {}
			for key in keys:
				shared.raw[key] = sub[key]
			for key in GameLevelData.VICTORY_STAT_KEYS:
				shared.victory_stats[key] = sub[key]
	print("GameManager: LevelId %d, SublevelId %d: %d stars and the victory debrief saved (to %s)." % [level_id, sublevel_id, stars, get_save_path()])
	return true


## Settings > Data "Reset mission progress": every SubLevel back to not completed,
## Stars and the four victory stats 0, saved. Unlocked defenders are kept. Refused in
## editor runs (there the save file is the design file res://GameLevels.json).
func reset_progress() -> bool:
	if uses_project_file:
		push_warning("GameManager: progress reset is disabled in the editor (it would rewrite res://GameLevels.json).")
		return false
	if document.is_empty() and not reload_level_data():
		return false
	for level in _list(document, GameLevelData.KEY_LEVELS):
		for sub in _list(level, GameLevelData.KEY_SUB_LEVELS):
			if sub is Dictionary:
				sub[GameLevelData.KEY_COMPLETED] = false
				sub[GameLevelData.KEY_STARS] = 0
				for key in GameLevelData.VICTORY_STAT_KEYS:
					sub[key] = 0
	if not save_level_data():
		return false
	reload_level_data()
	return true


## The sub-level's UnlockDefenderId defender: sets its isEnabled to true (nothing
## else) and returns it when it was not enabled yet; otherwise {} and no change.
## null or missing = no unlock; an unknown id is reported and changes nothing.
func _unlock_defender_for(sub: Dictionary, level_id: int, sublevel_id: int) -> Dictionary:
	var unlock_id: Variant = sub.get(KEY_UNLOCK_DEFENDER_ID)
	if unlock_id == null:
		return {}
	if not unlock_id is int:
		push_warning("GameManager: LevelId %d, SublevelId %d: %s should be a DefenderId or null, not %s; nothing unlocked." \
			% [level_id, sublevel_id, KEY_UNLOCK_DEFENDER_ID, JSON.stringify(unlock_id)])
		return {}
	var defender := _find_defender(unlock_id)
	if defender.is_empty():
		push_warning("GameManager: LevelId %d, SublevelId %d unlocks DefenderId %d, which is not in %s; nothing unlocked." \
			% [level_id, sublevel_id, unlock_id, KEY_DEFENDERS])
		return {}
	if defender.get(KEY_DEFENDER_ENABLED) == true:
		return {}
	defender[KEY_DEFENDER_ENABLED] = true
	return defender


## The Defenders entry with this DefenderId, or {}.
func _find_defender(defender_id: int) -> Dictionary:
	for defender in _list(document, KEY_DEFENDERS):
		if defender is Dictionary and defender.get(KEY_DEFENDER_ID) == defender_id:
			return defender
	return {}


func is_level_completed(level_id: int, sublevel_id: int) -> bool:
	return bool(get_level_data(level_id, sublevel_id).get("is_completed", false))


## The normalised sub-level (see GameLevelData), or the level when `sublevel_id` is
## left out. {} (with an error) when it doesn't exist.
func get_level_data(level_id: int, sublevel_id: int = -1) -> Dictionary:
	var data := GameLevelData.get_shared()
	var level := data.get_level_by_id(level_id)
	if level.is_empty():
		push_error("GameManager: LevelId %d not found" % level_id)
		return {}
	if sublevel_id < 0:
		return level
	for sub in level.sub_levels:
		if sub.id == sublevel_id:
			return sub
	push_error("GameManager: SublevelId %d not found in LevelId %d" % [sublevel_id, level_id])
	return {}


# --- Helpers ------------------------------------------------------------------------

## {ok, value} or {ok = false, error}; every failure is reported.
func _read_json(path: String, required: bool) -> Dictionary:
	if not FileAccess.file_exists(path):
		var missing := "GameManager: GameLevels.json not found (%s)" % path
		if required:
			push_error(missing)
		return {"ok": false, "error": missing}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		var unreadable := "GameManager: can't read %s (%s)" % [path, error_string(FileAccess.get_open_error())]
		push_error(unreadable)
		return {"ok": false, "error": unreadable}
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		var invalid := "GameManager: invalid JSON in %s, line %d: %s" % [path, json.get_error_line() + 1, json.get_error_message()]
		push_error(invalid)
		return {"ok": false, "error": invalid}
	return {"ok": true, "value": _whole_numbers_as_int(json.data)}


## Exported builds only: drops the progress packed into res://GameLevels.json, which
## editor playtests write there (wins, stars, debrief numbers, earned unlocks), so a
## fresh install starts from zero and only the player's own user:// save adds it back.
## Every sub-level goes back to not completed with 0 Stars and stats; every defender
## that some sub-level's UnlockDefenderId names is disabled. Starter defenders (named
## by no UnlockDefenderId) and isSelected keep the file's values.
func _clear_bundled_progress() -> void:
	var earned := {}
	for level in _list(document, GameLevelData.KEY_LEVELS):
		for sub in _list(level, GameLevelData.KEY_SUB_LEVELS):
			if not sub is Dictionary:
				continue
			sub[GameLevelData.KEY_COMPLETED] = false
			sub[GameLevelData.KEY_STARS] = 0
			for key in GameLevelData.VICTORY_STAT_KEYS:
				sub[key] = 0
			var unlock_id: Variant = sub.get(KEY_UNLOCK_DEFENDER_ID)
			if unlock_id is int:
				earned[unlock_id] = true
	for defender in _list(document, KEY_DEFENDERS):
		if defender is Dictionary and earned.has(defender.get(KEY_DEFENDER_ID)):
			defender[KEY_DEFENDER_ENABLED] = false


## Applies every IsCompleted = true (with that mission's saved Stars and victory debrief
## numbers), every unlocked defender (isEnabled = true) and the saved weapon selection
## (isSelected of each defender) from the saved copy to the loaded configuration.
func _apply_saved_progress() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var saved := _read_json(SAVE_PATH, false)
	if not saved.ok:
		push_error("GameManager: the saved progress can't be used; levels show their default completion.")
		return
	var completed := {}
	for level in _list(saved.value, GameLevelData.KEY_LEVELS):
		for sub in _list(level, GameLevelData.KEY_SUB_LEVELS):
			if sub is Dictionary and sub.get(GameLevelData.KEY_COMPLETED) == true:
				completed["%s:%s" % [level.get(GameLevelData.KEY_LEVEL_ID), sub.get(GameLevelData.KEY_SUB_LEVEL_ID)]] = sub
	# A cleared mission also brings back its best result: the stars (the stage star
	# gate counts them) and the victory debrief numbers, where the save has them.
	var result_keys: Array = [GameLevelData.KEY_STARS] + GameLevelData.VICTORY_STAT_KEYS
	for level in _list(document, GameLevelData.KEY_LEVELS):
		for sub in _list(level, GameLevelData.KEY_SUB_LEVELS):
			if not sub is Dictionary:
				continue
			var id := "%s:%s" % [level.get(GameLevelData.KEY_LEVEL_ID), sub.get(GameLevelData.KEY_SUB_LEVEL_ID)]
			if not completed.has(id):
				continue
			sub[GameLevelData.KEY_COMPLETED] = true
			var saved_sub: Dictionary = completed[id]
			for key in result_keys:
				var value: Variant = saved_sub.get(key)
				if value is int or value is float:
					sub[key] = value
	for saved_defender in _list(saved.value, KEY_DEFENDERS):
		if saved_defender is Dictionary and saved_defender.get(KEY_DEFENDER_ENABLED) == true and saved_defender.get(KEY_DEFENDER_ID) is int:
			var defender := _find_defender(saved_defender[KEY_DEFENDER_ID])
			if not defender.is_empty():
				defender[KEY_DEFENDER_ENABLED] = true
	for saved_defender in _list(saved.value, KEY_DEFENDERS):
		if saved_defender is Dictionary and saved_defender.get(KEY_SELECTED) is bool and saved_defender.get(KEY_DEFENDER_ID) is int:
			var defender := _find_defender(saved_defender[KEY_DEFENDER_ID])
			if not defender.is_empty():
				defender[KEY_SELECTED] = saved_defender[KEY_SELECTED]


## isSelected of every Defenders and enemies entry, in file order.
func _selection() -> Array:
	var states := []
	for entry in _list(document, KEY_DEFENDERS) + _list(document, KEY_ENEMIES):
		states.append(entry.get(KEY_SELECTED) if entry is Dictionary else null)
	return states


## The sub-level object inside `document` (reports which id is missing).
func _find_sub_level(level_id: int, sublevel_id: int) -> Dictionary:
	for level in _list(document, GameLevelData.KEY_LEVELS):
		if level is Dictionary and level.get(GameLevelData.KEY_LEVEL_ID) == level_id:
			for sub in _list(level, GameLevelData.KEY_SUB_LEVELS):
				if sub is Dictionary and sub.get(GameLevelData.KEY_SUB_LEVEL_ID) == sublevel_id:
					return sub
			push_error("GameManager: SublevelId %d not found in LevelId %d" % [sublevel_id, level_id])
			return {}
	push_error("GameManager: LevelId %d not found" % level_id)
	return {}


## Updates the shared, already loaded GameLevelData in place, so scenes holding it
## see the change without a reload.
func _update_shared_data(level_id: int, sublevel_id: int, completed: bool) -> void:
	var level := GameLevelData.get_shared().get_level_by_id(level_id)
	for sub in level.get("sub_levels", []):
		if sub.id == sublevel_id:
			sub.is_completed = completed
			sub.raw[GameLevelData.KEY_COMPLETED] = completed


static func _list(container: Variant, key: String) -> Array:
	if container is Dictionary and container.get(key) is Array:
		return container[key]
	return []


## JSON numbers arrive as floats; whole ones go back to ints so ids compare as ints
## and the saved file keeps "1000" rather than "1000.0".
static func _whole_numbers_as_int(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 9.0e15:
		return int(value)
	if value is Array:
		for i in value.size():
			value[i] = _whole_numbers_as_int(value[i])
	elif value is Dictionary:
		for key in value:
			value[key] = _whole_numbers_as_int(value[key])
	return value

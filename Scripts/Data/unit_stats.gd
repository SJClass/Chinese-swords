class_name UnitStats
## Applies the combat stats of GameLevels.json to a Defender or enemy as it spawns,
## so editing the JSON changes the game. GameManager calls apply() for every node
## entering the tree whose scene file name is a "Defenders" / "enemies" SceneName;
## that runs before the unit's _ready, so its own setup (health = max_health,
## detection shapes, …) already uses the JSON values.
##
##   Health                -> max_health (when the unit has one and the value is > 0)
##   firingDamage          -> the unit's damage property (FIELDS[scene].damage)
##   minimum-firing-range  -> its minimum range property (FIELDS[scene].min)
##   maximum-firing-range  -> its maximum range property (FIELDS[scene].max)
##   CreationHealth        -> a defender's placement cost (WeaponPlacementManager)
##   Bounty (optional)     -> an enemy's kill reward (WarScene, via bounty_of);
##                            without it the reward is its max_health
##   Rank, target          -> not applied: Rank has no gameplay effect, and what a
##                            unit can shoot at is built into its script.
## Enemies' Health and firingDamage are multiplied by the difficulty mode (Difficulty).
## A unit missing from FIELDS only gets its Health. A key that is absent or not a
## number is left at the scene value.

const KEY_HEALTH := "Health"
const KEY_DAMAGE := "firingDamage"
const KEY_MIN_RANGE := "minimum-firing-range"
const KEY_MAX_RANGE := "maximum-firing-range"
## Optional, enemies only: the Supply paid for destroying it (see bounty_of).
const KEY_BOUNTY := "Bounty"

## SceneName -> which property each JSON key sets. Only the properties the unit's
## script really uses for that stat (several scripts also carry unused leftovers
## such as bullet_damage on the rocket launchers).
const FIELDS := {
	# Defenders
	"SGun.tscn": {"damage": "bullet_damage", "max": "detection_distance"},
	"ShortGunHeavy.tscn": {"damage": "bullet_damage", "max": "detection_distance"},
	"MG.tscn": {"damage": "bullet_damage", "max": "detection_radius"},
	"MG-Power.tscn": {"damage": "bullet_damage", "max": "detection_radius"},
	"MG-heavy-artillery.tscn": {"damage": "bullet_damage", "max": "detection_radius"},
	"Mine.tscn": {"damage": "max_damage", "max": "blast_radius"},
	"LaserGun.tscn": {"damage": "damage_per_second", "max": "detection_radius"},
	"TankTrap.tscn": {"damage": "normal_tank_damage_per_second", "max": "effect_radius"},
	"RocketLauncher.tscn": {"damage": "rocket_damage", "min": "minimum_firing_range", "max": "maximum_firing_range"},
	"RocketLauncherHeavy.tscn": {"damage": "rocket_damage", "min": "minimum_firing_range", "max": "maximum_firing_range"},
	"ArtilleryGunSystem.tscn": {"damage": "rocket_damage", "min": "minimum_firing_range", "max": "maximum_firing_range"},
	"HeavyArtilleryGunSystem.tscn": {"damage": "rocket_damage", "min": "minimum_firing_range", "max": "maximum_firing_range"},
	"RocketLauncherMk2.tscn": {"damage": "salvo_rocket_damage", "min": "minimum_firing_range", "max": "maximum_firing_range"},
	"DronCatcher.tscn": {"max": "attack_range"},
	"AntiAirCraftGun.tscn": {"damage": "damage", "max": "attack_range"},
	"AntiAirCraftMissile.tscn": {"damage": "missile_damage", "max": "attack_range"},
	"AntiAirDefenceSystem.tscn": {"damage": "missile_damage", "max": "attack_range"},
	"MLRStruck.tscn": {"damage": "missile_damage", "max": "attack_range"},
	"ElectromagneticRailgun.tscn": {"damage": "bullet_damage", "max": "detection_radius"},
	"LaserDefenseTower.tscn": {"damage": "rail_damage", "max": "detection_radius"},
	"GroundMissile.tscn": {"damage": "damage"},
	"GroundMissileHeavy.tscn": {"damage": "damage"},
	# Enemies
	"Soldier.tscn": {"damage": "bullet_damage", "max": "fire_range"},
	"SoldierWithRocket.tscn": {"damage": "rocket_damage", "max": "fire_range"},
	"TankInfantryFightingVehicle.tscn": {"damage": "damage", "max": "firing_range"},
	"ArmoredPersonnelCarrier.tscn": {"damage": "damage", "max": "firing_range"},
	"ParaTank.tscn": {"damage": "damage", "max": "firing_range"},
	"TankHeavyVehicle.tscn": {"damage": "damage", "max": "firing_range"},
	"FlameTank.tscn": {"damage": "damage", "max": "firing_range"},
	"RailBotGun.tscn": {"damage": "damage", "max": "firing_range"},
	"RailBotHeavyGun.tscn": {"damage": "damage", "max": "firing_range"},
	"HowitzerGunTanker.tscn": {"damage": "damage", "min": "gun_min_range", "max": "firing_range"},
	"WheeledHowitzer.tscn": {"damage": "damage", "min": "gun_min_range", "max": "firing_range"},
	"RocketLaunchTruck.tscn": {"damage": "rocket_damage", "max": "firing_range"},
	"BallisticMissiles.tscn": {"damage": "missile_damage", "max": "firing_range"},
	"DroneWithGun.tscn": {"damage": "firing_damage", "max": "firing_range"},
	"DroneWithRockets.tscn": {"damage": "rocket_damage", "max": "firing_range"},
	"HelicopterGunship.tscn": {"damage": "bullet_damage", "max": "firing_range"},
	"HelicopterMissileLauncher.tscn": {"damage": "missile_damage", "max": "attack_range"},
	"JetFighter.tscn": {"damage": "missile_damage", "min": "min_attack_range", "max": "max_attack_range"},
	"JetBomber.tscn": {"damage": "bomb_damage", "max": "bomb_attack_radius"},
	"StealthBomber.tscn": {"damage": "bomb_damage", "max": "bomb_attack_radius"},
	"A10JetBomber.tscn": {"damage": "bomb_damage"},
	"SuicideLightDrone.tscn": {"damage": "blast_damage", "max": "dive_start_range"},
	"SuicideHeavyDrone.tscn": {"damage": "blast_damage", "max": "dive_start_range"},
}


## Sets `unit`'s stats from its JSON entry (see the table above).
static func apply(unit: Node, entry: Dictionary) -> void:
	var scene_name := unit.scene_file_path.get_file()
	var is_enemy := _is_enemy(unit)
	# Difficulty mode (Difficulty): enemies' health and damage only.
	var health_factor := Difficulty.factor(Difficulty.ENEMY_HEALTH) if is_enemy else 1.0
	var damage_factor := Difficulty.factor(Difficulty.ENEMY_DAMAGE) if is_enemy else 1.0
	var health: Variant = entry.get(KEY_HEALTH)
	if _is_number(health) and float(health) > 0.0 and "max_health" in unit:
		var max_health := float(health) * health_factor
		unit.set("max_health", max_health)
		# Units that filled their health before entering the tree start full again.
		for current in ["health", "current_health"]:
			if current in unit and float(unit.get(current)) > 0.0:
				unit.set(current, max_health)
	# Battlefield size (BattlefieldLayout): ground travel speeds follow the crossing
	# length, so a mission takes about as long on every size (enemies only).
	var factor := BattlefieldLayout.speed_factor()
	if not is_equal_approx(factor, 1.0) and is_enemy:
		for property in TRAVEL_SPEEDS:
			if property in unit and _is_number(unit.get(property)):
				unit.set(property, float(unit.get(property)) * factor)
	var fields: Dictionary = FIELDS.get(scene_name, {})
	var damage: Variant = entry.get(KEY_DAMAGE)
	if _is_number(damage) and damage_factor != 1.0:
		damage = float(damage) * damage_factor
	_set_stat(unit, fields.get("damage", ""), damage)
	_set_stat(unit, fields.get("min", ""), entry.get(KEY_MIN_RANGE))
	_set_stat(unit, fields.get("max", ""), entry.get(KEY_MAX_RANGE))


## Supply paid when `unit` (an enemy) is destroyed: its JSON "Bounty" when that is a
## number of 0 or more, otherwise its JSON Health (the rule for every enemy without a
## "Bounty"; its max_health when the JSON has none). Lets an enemy pay more or less
## than its health, e.g. a fragile suicide drone that is worth shooting down. The JSON
## Health, not max_health, so the difficulty mode never changes the bounty.
static func bounty_of(unit: Node) -> float:
	if unit == null:
		return 0.0
	var tree := Engine.get_main_loop() as SceneTree
	var manager: Node = tree.root.get_node_or_null(^"GameManager") if tree else null
	if manager and manager.has_method("get_unit_entry"):
		var entry: Variant = manager.get_unit_entry(unit.scene_file_path.get_file())
		if entry is Dictionary:
			var bounty: Variant = (entry as Dictionary).get(KEY_BOUNTY)
			if _is_number(bounty) and float(bounty) >= 0.0:
				return float(bounty)
			var health: Variant = (entry as Dictionary).get(KEY_HEALTH)
			if _is_number(health) and float(health) > 0.0:
				return float(health)
	return float(unit.get("max_health")) if "max_health" in unit else 0.0


## Ground travel speeds (px/s) scaled by BattlefieldLayout.speed_factor().
const TRAVEL_SPEEDS := ["walk_speed", "movement_speed"]


static func _is_enemy(unit: Node) -> bool:
	var manager := (Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"GameManager")
	if manager and manager.has_method("get_enemies"):
		var scene := unit.scene_file_path.get_file()
		for entry in manager.get_enemies():
			if entry is Dictionary and entry.get("SceneName") == scene:
				return true
	return false


static func _set_stat(unit: Node, property: String, value: Variant) -> void:
	if property == "" or not _is_number(value):
		return
	if not property in unit:
		push_warning("UnitStats: %s has no property %s; its JSON value is not applied." % [unit.scene_file_path.get_file(), property])
		return
	# A scaled (difficulty) value for an int property: rounded, at least 1 when it was.
	if unit.get(property) is int and value is float:
		value = maxi(roundi(value), 1) if float(value) > 0.0 else roundi(value)
	unit.set(property, value)


static func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

class_name WeaponData
extends Resource
## Everything the weapon menu and placement system need to know about one weapon.
## Add a new weapon by creating another WeaponData resource and adding it to the
## level's WeaponCatalog; no code changes needed.

@export var weapon_id: StringName
@export var weapon_name := ""
## The real weapon (e.g. MG.tscn). Instantiated when placement is confirmed.
@export var weapon_scene: PackedScene
## Optional menu icon. Leave empty to draw the weapon's own sprites.
@export var weapon_icon: Texture2D
## First level this weapon is available in.
@export_range(1, 99) var required_level := 1
## Lets progression lock/unlock a weapon regardless of level.
@export var unlocked := true
## How many can be placed per level. -1 = unlimited.
@export var quantity := -1
@export var placement_rules: WeaponPlacementRules

var _default_rules: WeaponPlacementRules
var _health_cost := -1.0


func is_available_at(level: int) -> bool:
	return unlocked and weapon_scene != null and level >= required_level


## What the defender costs from the defender budget (WarScene's
## Total_destroyed_enemy_health): its max_health as set on the weapon scene
## (script default + scene override), or its strike_cost for a one-off weapon without
## health (the GroundMissile). Read once. A defender without either (the Mine cannot
## be damaged) costs 0.
func get_health_cost() -> float:
	if _health_cost < 0.0:
		_health_cost = 0.0
		if weapon_scene:
			var instance := weapon_scene.instantiate()
			if "strike_cost" in instance:
				_health_cost = maxf(float(instance.get("strike_cost")), 0.0)
			elif "max_health" in instance:
				_health_cost = maxf(float(instance.get("max_health")), 0.0)
			instance.free()
	return _health_cost


func get_rules() -> WeaponPlacementRules:
	if placement_rules:
		return placement_rules
	if _default_rules == null:
		_default_rules = WeaponPlacementRules.new()
	return _default_rules

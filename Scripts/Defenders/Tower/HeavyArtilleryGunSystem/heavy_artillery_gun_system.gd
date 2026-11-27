@tool
extends "res://Scripts/Defenders/Tower/ArtilleryGunSystem/artillery_gun_system.gd"
## Heavy artillery gun (HeavyArtilleryGunSystem.tscn): the ArtilleryGunSystem in every
## way (range window, damage, 60° arc, animation-paced shots, health, destruction),
## but it also engages the low-flying HelicopterMissileLauncher, as its lowest priority
## (the scene sets target_domains to Ground + Air and its detection to see air units),
## and fires HeavyArtilleryShell: a bigger round, trail and burst.


func _init() -> void:
	target_scenes = [
		"TankInfantryFightingVehicle.tscn",
		"ParaTank.tscn",
		"TankHeavyVehicle.tscn",
		"FlameTank.tscn",
		"HowitzerGunTanker.tscn",
		"WheeledHowitzer.tscn",
		"RocketLaunchTruck.tscn",
		"RailBotGun.tscn",
		"RailBotHeavyGun.tscn",
		"BallisticMissiles.tscn",
		"ArmoredPersonnelCarrier.tscn",
		"HelicopterMissileLauncher.tscn",
	]
	fire_frame = 15
	# Ground or SkyLevel_2 only; the Artillery's two tiers, then HelicopterMissileLauncher
	# last. Shells land where the target was when fired (no leading), like the Artillery.
	target_layers = ["Ground", "SkyLevel_2"]
	prioritize_target_layers = false
	target_priority_tiers = [
		PackedStringArray(["TankHeavyVehicle.tscn", "HowitzerGunTanker.tscn", "WheeledHowitzer.tscn",
			"BallisticMissiles.tscn"]),
		PackedStringArray(["ParaTank.tscn", "FlameTank.tscn", "RocketLaunchTruck.tscn", "RailBotGun.tscn",
			"RailBotHeavyGun.tscn", "ArmoredPersonnelCarrier.tscn", "TankInfantryFightingVehicle.tscn"]),
		PackedStringArray(["HelicopterMissileLauncher.tscn"]),
	]
	lead_target = false


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	# Aircraft are seen by their hurtboxes (Area2Ds on the air layer), as the AA gun does.
	detection_area.area_entered.connect(_on_air_area_entered)
	detection_area.area_exited.connect(_on_air_area_exited)


func _on_air_area_entered(area: Area2D) -> void:
	var aircraft := _aircraft_of(area)
	if aircraft:
		_on_body_entered(aircraft)


func _on_air_area_exited(area: Area2D) -> void:
	var aircraft := _aircraft_of(area)
	if aircraft:
		_on_body_exited(aircraft)


## The aircraft an air-layer area belongs to (the area itself or a parent in the air
## group), or null.
func _aircraft_of(area: Area2D) -> Node2D:
	var node: Node = area
	while node and node != get_tree().root:
		if node.is_in_group(AIR_ENEMY_GROUP) and node is Node2D:
			return node
		node = node.get_parent()
	return null

class_name WeaponCatalog
extends Resource
## Every weapon in the game. The menu shows the ones available at the current level
## (see WeaponData.required_level / unlocked).

@export var weapons: Array[WeaponData] = []


func get_available(level: int) -> Array[WeaponData]:
	var available: Array[WeaponData] = []
	for data in weapons:
		if data and data.is_available_at(level):
			available.append(data)
	return available

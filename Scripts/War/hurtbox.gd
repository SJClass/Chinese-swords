extends Area2D
## Hit area of a unit whose damage is handled by its parent (e.g. HelicopterGunship's
## Hurtbox on the air layer). Projectiles that hit this area call take_damage here;
## it is passed on unchanged to the unit's own health system.


func take_damage(amount: float, source: Node = null) -> void:
	var unit := get_parent()
	if unit and unit.has_method("take_damage"):
		unit.take_damage(amount, source)


func is_alive() -> bool:
	var unit := get_parent()
	return unit != null and (not unit.has_method("is_alive") or unit.is_alive())

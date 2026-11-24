class_name EnemyEscape
extends RefCounted
## Ground enemies that walk off the far (right) edge of the battlefield used to wrap
## round to the start. Now they escape: WarScene.on_enemy_escaped() damages the HQ
## and removes them. Aircraft still wrap (they never call this).
##   if forward.x > 0.0 and global_position.x > bounds.end.x:
##       EnemyEscape.escape(self)
##       return


## Hands `enemy` to the WarScene above it (removed as a plain free when there is none,
## e.g. a unit test scene).
static func escape(enemy: Node) -> void:
	if enemy == null or enemy.has_meta(&"escaped"):
		return
	var node := enemy.get_parent()
	while node and not node.has_method("on_enemy_escaped"):
		node = node.get_parent()
	if node:
		node.on_enemy_escaped(enemy)
	else:
		enemy.set_meta(&"escaped", true)
		enemy.queue_free()

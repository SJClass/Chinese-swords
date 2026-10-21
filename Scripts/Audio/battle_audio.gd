class_name BattleAudio
extends RefCounted
## Single entry point for positional battlefield sounds.
##
##     BattleAudio.play(effect, self, global_position)
##
## Plays `effect` at `at` in the same world as `context` (so sounds from the
## battlefield, which lives inside SubViewports, play in the battlefield). Uses one
## AudioPool per viewport, created the first time it's needed.

const POOL_NAME := &"BattleAudioPool"


static func play(effect: SoundEffect, context: Node, at: Vector2, volume_offset_db := 0.0) -> void:
	if effect == null or context == null or not context.is_inside_tree():
		return
	var pool := _pool_for(context)
	if pool:
		pool.play(effect, at, volume_offset_db)


static func _pool_for(context: Node) -> AudioPool:
	var viewport := context.get_viewport()
	if viewport == null:
		return null
	var pool := viewport.get_node_or_null(NodePath(POOL_NAME)) as AudioPool
	if pool == null:
		pool = AudioPool.new()
		pool.name = POOL_NAME
		# Added right away (not deferred) so the first sound isn't lost.
		viewport.add_child(pool)
	return pool

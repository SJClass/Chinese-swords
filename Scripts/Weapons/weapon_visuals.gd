class_name WeaponVisuals
extends RefCounted
## Builds inert, sprite-only copies of a weapon scene for menu icons and placement
## ghosts. The copies have no scripts, collisions, particles or signals, so they
## can't shoot, detect, or be targeted.


## A Node2D holding copies of the scene's visible sprites, with the scene root's
## scale and rotation. The real scene is instantiated only to read its sprites and
## is freed again without entering the tree.
static func build_visual_copy(scene: PackedScene) -> Node2D:
	var copy := Node2D.new()
	copy.name = "WeaponVisual"
	if scene == null:
		return copy
	var instance := scene.instantiate()
	if instance is Node2D:
		copy.scale = instance.scale
		copy.rotation = instance.rotation
	for child in instance.get_children():
		if child is Sprite2D and child.visible:
			copy.add_child(_copy_sprite(child))
	instance.free()
	return copy


## Bounding box of all sprites under `root`, in root's parent space (includes the
## root's scale/rotation, ignores its position).
static func get_visual_bounds(root: Node2D, visible_only := false) -> Rect2:
	var bounds := Rect2()
	var found := false
	var stack: Array = [[root, Transform2D(root.rotation, root.scale, root.skew, Vector2.ZERO)]]
	while not stack.is_empty():
		var entry: Array = stack.pop_back()
		var node: Node2D = entry[0]
		var xf: Transform2D = entry[1]
		if visible_only and not node.visible:
			continue
		if node is Sprite2D and node.texture:
			var rect: Rect2 = xf * node.get_rect()
			bounds = rect if not found else bounds.merge(rect)
			found = true
		for child in node.get_children():
			if child is Node2D:
				stack.append([child, xf * child.transform])
	return bounds


static func _copy_sprite(source: Sprite2D) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = source.texture
	sprite.centered = source.centered
	sprite.offset = source.offset
	sprite.flip_h = source.flip_h
	sprite.flip_v = source.flip_v
	sprite.hframes = source.hframes
	sprite.vframes = source.vframes
	sprite.frame = source.frame
	sprite.region_enabled = source.region_enabled
	sprite.region_rect = source.region_rect
	sprite.transform = source.transform
	sprite.modulate = source.modulate
	sprite.self_modulate = source.self_modulate
	for child in source.get_children():
		if child is Sprite2D and child.visible:
			sprite.add_child(_copy_sprite(child))
	return sprite

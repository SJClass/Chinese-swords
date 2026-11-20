class_name BallisticEffects
## Effects of the ballistic missile vehicle, built in code (so the missiles and their
## explosions need no scenes): the launch blast, the flight trail, the big warhead
## explosion (flash, fireball, shockwave, debris, sparks, smoke, scorch mark) and a
## short screen shake. Every effect is its own node that frees itself when done, so
## nothing depends on the vehicle that fired it still being there.

## Draw order of the effects (the battlefield's units are at 0..35).
const EFFECT_Z := 40

static var _soft_texture: GradientTexture2D


## A soft white disc (fades to transparent at the edge) used by every particle.
static func soft_texture() -> GradientTexture2D:
	if _soft_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
		_soft_texture = GradientTexture2D.new()
		_soft_texture.gradient = gradient
		_soft_texture.fill = GradientTexture2D.FILL_RADIAL
		_soft_texture.fill_from = Vector2(0.5, 0.5)
		_soft_texture.fill_to = Vector2(1.0, 0.5)
		_soft_texture.width = 64
		_soft_texture.height = 64
	return _soft_texture


static func ramp(offsets: Array, colors: Array) -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(offsets)
	gradient.colors = PackedColorArray(colors)
	return gradient


static func curve(points: Array) -> Curve:
	var result := Curve.new()
	for point: Vector2 in points:
		result.add_point(point)
	return result


## One particle emitter. `cfg` keys are CPUParticles2D property names.
static func particles(parent: Node, cfg: Dictionary) -> CPUParticles2D:
	var emitter := CPUParticles2D.new()
	emitter.texture = soft_texture()
	emitter.emitting = false
	# Seen from above: nothing falls "down" the screen unless an effect asks for it.
	emitter.gravity = Vector2.ZERO
	for key: String in cfg:
		emitter.set(key, cfg[key])
	parent.add_child(emitter)
	return emitter


## Flight trail that follows `parent` (the missile): a long, thickening smoke trail
## that stays in the world, and a short flame at the nozzle. Returns [smoke, fire].
static func make_trail(parent: Node2D, size: float) -> Array[CPUParticles2D]:
	var smoke := particles(parent, {
		"amount": 260, "lifetime": 2.8, "local_coords": false,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 3.0 * size,
		"direction": Vector2.DOWN, "spread": 25.0,
		"initial_velocity_min": 6.0, "initial_velocity_max": 22.0,
		"damping_min": 4.0, "damping_max": 10.0,
		"scale_amount_min": 0.6 * size, "scale_amount_max": 0.9 * size,
		"scale_amount_curve": curve([Vector2(0, 0.35), Vector2(0.3, 1.0), Vector2(1, 1.6)]),
		"angle_min": -180.0, "angle_max": 180.0,
		"color_ramp": ramp([0.0, 0.08, 0.3, 1.0], [Color(1.0, 0.75, 0.4, 0.9), Color(0.78, 0.74, 0.7, 0.75), Color(0.6, 0.58, 0.56, 0.5), Color(0.5, 0.5, 0.5, 0.0)]),
	})
	var fire := particles(parent, {
		"amount": 90, "lifetime": 0.28, "local_coords": false,
		"direction": Vector2.DOWN, "spread": 12.0,
		"initial_velocity_min": 60.0 * size, "initial_velocity_max": 110.0 * size,
		"scale_amount_min": 0.22 * size, "scale_amount_max": 0.4 * size,
		"scale_amount_curve": curve([Vector2(0, 1.0), Vector2(1, 0.2)]),
		"color_ramp": ramp([0.0, 0.35, 1.0], [Color(1.0, 0.97, 0.75, 1.0), Color(1.0, 0.55, 0.12, 0.9), Color(0.7, 0.15, 0.05, 0.0)]),
	})
	for emitter in [smoke, fire]:
		emitter.emitting = true
	return [smoke, fire]


## The launch blast at `at`: ignition flash, a burst of fire, and a cloud of exhaust
## smoke and dust rolling out over the ground. Frees itself.
static func play_launch(parent: Node, at: Vector2, size := 1.0) -> void:
	var root := _effect_root(parent, at)
	var fire := particles(root, {
		"amount": 50, "lifetime": 0.6, "one_shot": true, "explosiveness": 0.85,
		"spread": 180.0, "initial_velocity_min": 40.0 * size, "initial_velocity_max": 150.0 * size,
		"damping_min": 80.0, "damping_max": 160.0,
		"scale_amount_min": 0.5 * size, "scale_amount_max": 1.0 * size,
		"scale_amount_curve": curve([Vector2(0, 0.6), Vector2(0.3, 1.0), Vector2(1, 0.3)]),
		"color_ramp": ramp([0.0, 0.2, 0.6, 1.0], [Color(1, 1, 0.85, 1), Color(1, 0.7, 0.2, 0.95), Color(0.8, 0.25, 0.05, 0.6), Color(0.2, 0.1, 0.05, 0)]),
	})
	var smoke := particles(root, {
		"amount": 60, "lifetime": 2.4, "one_shot": true, "explosiveness": 0.7,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 10.0 * size,
		"spread": 180.0, "initial_velocity_min": 50.0 * size, "initial_velocity_max": 130.0 * size,
		"damping_min": 40.0, "damping_max": 70.0,
		"scale_amount_min": 0.7 * size, "scale_amount_max": 1.3 * size,
		"scale_amount_curve": curve([Vector2(0, 0.4), Vector2(0.4, 1.0), Vector2(1, 1.5)]),
		"angle_min": -180.0, "angle_max": 180.0,
		"color_ramp": ramp([0.0, 0.15, 1.0], [Color(0.85, 0.8, 0.72, 0.85), Color(0.72, 0.68, 0.62, 0.7), Color(0.6, 0.58, 0.55, 0)]),
	})
	for emitter in [fire, smoke]:
		emitter.emitting = true
	_flash(root, 1.6, 2.2 * size, 0.35, Color(1.0, 0.75, 0.4))
	shake_screen(parent, 3.0, 0.25)
	_free_after(root, 2.6)


## The warhead explosion at `at`, sized to `radius` (the blast radius): a white flash,
## a rolling fireball, an expanding shockwave ring, debris, sparks, a tall smoke cloud
## and a scorch mark left on the ground; the screen shakes. Frees itself.
static func play_explosion(parent: Node, at: Vector2, radius: float, shake := 12.0) -> void:
	var size := radius / 100.0
	var root := _effect_root(parent, at)
	var emitters: Array[CPUParticles2D] = [
		# Fireball: a dense, bright core rolling outwards and darkening.
		particles(root, {
			"amount": 90, "lifetime": 1.1, "one_shot": true, "explosiveness": 0.95,
			"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 14.0 * size,
			"spread": 180.0, "initial_velocity_min": 40.0 * size, "initial_velocity_max": 190.0 * size,
			"damping_min": 120.0 * size, "damping_max": 220.0 * size,
			"scale_amount_min": 1.0 * size, "scale_amount_max": 1.9 * size,
			"scale_amount_curve": curve([Vector2(0, 0.5), Vector2(0.25, 1.0), Vector2(1, 0.7)]),
			"angle_min": -180.0, "angle_max": 180.0,
			"color_ramp": ramp([0.0, 0.12, 0.35, 0.7, 1.0], [Color(1, 1, 0.9, 1), Color(1, 0.85, 0.35, 1), Color(1, 0.45, 0.08, 0.95), Color(0.45, 0.12, 0.04, 0.6), Color(0.12, 0.08, 0.06, 0)]),
		}),
		# Smoke: a big dark cloud that keeps growing long after the fire.
		particles(root, {
			"amount": 70, "lifetime": 3.6, "one_shot": true, "explosiveness": 0.8,
			"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 25.0 * size,
			"spread": 180.0, "initial_velocity_min": 20.0 * size, "initial_velocity_max": 90.0 * size,
			"damping_min": 15.0, "damping_max": 35.0, "gravity": Vector2(0, -12.0 * size),
			"scale_amount_min": 1.3 * size, "scale_amount_max": 2.3 * size,
			"scale_amount_curve": curve([Vector2(0, 0.3), Vector2(0.35, 1.0), Vector2(1, 1.6)]),
			"angle_min": -180.0, "angle_max": 180.0,
			"color_ramp": ramp([0.0, 0.12, 0.5, 1.0], [Color(0.35, 0.22, 0.12, 0), Color(0.22, 0.18, 0.15, 0.85), Color(0.28, 0.26, 0.24, 0.6), Color(0.35, 0.34, 0.33, 0)]),
		}),
		# Debris: dark chunks thrown far out.
		particles(root, {
			"amount": 45, "lifetime": 1.4, "one_shot": true, "explosiveness": 1.0,
			"texture": null, "spread": 180.0,
			"initial_velocity_min": 160.0 * size, "initial_velocity_max": 420.0 * size,
			"damping_min": 180.0 * size, "damping_max": 300.0 * size,
			"scale_amount_min": 3.0 * size, "scale_amount_max": 7.0 * size,
			"angle_min": -180.0, "angle_max": 180.0, "angular_velocity_min": -540.0, "angular_velocity_max": 540.0,
			"color_ramp": ramp([0.0, 0.7, 1.0], [Color(0.25, 0.2, 0.15, 1), Color(0.18, 0.15, 0.12, 1), Color(0.18, 0.15, 0.12, 0)]),
		}),
		# Sparks: fast bright streaks.
		particles(root, {
			"amount": 70, "lifetime": 0.7, "one_shot": true, "explosiveness": 1.0,
			"spread": 180.0, "initial_velocity_min": 250.0 * size, "initial_velocity_max": 600.0 * size,
			"damping_min": 300.0 * size, "damping_max": 500.0 * size,
			"scale_amount_min": 0.08 * size, "scale_amount_max": 0.18 * size,
			"color_ramp": ramp([0.0, 0.5, 1.0], [Color(1, 1, 0.85, 1), Color(1, 0.65, 0.2, 1), Color(1, 0.3, 0.05, 0)]),
		}),
	]
	for emitter in emitters:
		emitter.emitting = true
	_flash(root, 3.0, 5.0 * size, 0.6, Color(1.0, 0.8, 0.5))
	_shockwave(root, radius)
	_scorch(parent, at, radius * 0.55)
	shake_screen(parent, shake, 0.5)
	_free_after(root, 3.8)


## Shakes the battlefield's canvas layer (or the viewport) for `duration` seconds.
## Only the picture moves; positions and physics are untouched.
static func shake_screen(context: Node, strength: float, duration: float) -> void:
	# The player's Screen shake / Reduce motion setting (autoload Settings).
	var tree := Engine.get_main_loop() as SceneTree
	var settings: Node = tree.root.get_node_or_null(^"Settings") if tree else null
	if settings:
		strength *= float(settings.call("shake_factor"))
	if strength <= 0.0 or context == null or not context.is_inside_tree():
		return
	var item := context as CanvasItem
	var layer := item.get_canvas_layer_node() if item else null
	if layer:
		var base: Vector2 = layer.get_meta(&"shake_base") if layer.has_meta(&"shake_base") else layer.offset
		var running: Tween = layer.get_meta(&"shake_tween") if layer.has_meta(&"shake_tween") else null
		if running and running.is_valid():
			running.kill()
		layer.set_meta(&"shake_base", base)
		var tween := layer.create_tween()
		layer.set_meta(&"shake_tween", tween)
		var steps := maxi(int(duration / 0.04), 1)
		for i in steps:
			var falloff := 1.0 - float(i) / steps
			tween.tween_property(layer, "offset", base + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength * falloff, 0.04)
		tween.tween_property(layer, "offset", base, 0.04)
		tween.tween_callback(func(): layer.remove_meta(&"shake_base"))
	else:
		var viewport := context.get_viewport()
		var base := viewport.canvas_transform
		var tween := context.get_tree().create_tween()
		var steps := maxi(int(duration / 0.04), 1)
		for i in steps:
			var falloff := 1.0 - float(i) / steps
			var shaken := base.translated(Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength * falloff)
			tween.tween_callback(func(): if is_instance_valid(viewport): viewport.canvas_transform = shaken)
			tween.tween_interval(0.04)
		tween.tween_callback(func(): if is_instance_valid(viewport): viewport.canvas_transform = base)


# --- Building blocks ---------------------------------------------------------------

static func _effect_root(parent: Node, at: Vector2) -> Node2D:
	var root := Node2D.new()
	root.name = "BallisticEffect"
	root.z_index = EFFECT_Z
	parent.add_child(root)
	root.global_position = at
	return root


## A light flash on the ground around the effect, fading out.
static func _flash(root: Node2D, energy: float, size: float, duration: float, color: Color) -> void:
	var light := PointLight2D.new()
	light.texture = soft_texture()
	light.texture_scale = size * 4.0
	light.color = color
	light.energy = energy
	root.add_child(light)
	var glow := Sprite2D.new()
	glow.texture = soft_texture()
	glow.modulate = Color(1.0, 0.95, 0.8, 0.95)
	glow.scale = Vector2.ONE * size * 0.6
	root.add_child(glow)
	var tween := root.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(light, "energy", 0.0, duration)
	tween.tween_property(glow, "scale", Vector2.ONE * size * 1.4, duration * 0.6)
	tween.tween_property(glow, "modulate:a", 0.0, duration * 0.6)


static func _shockwave(root: Node2D, radius: float) -> void:
	var ring := Shockwave.new()
	root.add_child(ring)
	var tween := ring.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(ring, "radius", radius * 1.25, 0.55)
	tween.tween_property(ring, "width", 2.0, 0.55)
	tween.tween_property(ring, "color:a", 0.0, 0.55)
	# A second, fainter ring just behind the first.
	var inner := Shockwave.new()
	inner.color = Color(1.0, 0.75, 0.45, 0.5)
	root.add_child(inner)
	var tween2 := inner.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween2.tween_property(inner, "radius", radius * 0.9, 0.6).set_delay(0.08)
	tween2.tween_property(inner, "color:a", 0.0, 0.6).set_delay(0.08)


## A burnt patch on the ground under the units, fading out slowly.
static func _scorch(parent: Node, at: Vector2, radius: float) -> void:
	var mark := Scorch.new()
	mark.radius = radius
	parent.add_child(mark)
	parent.move_child(mark, 0)  # first child: above the ground tiles, below every unit
	mark.global_position = at
	var tween := mark.create_tween()
	tween.tween_interval(6.0)
	tween.tween_property(mark, "modulate:a", 0.0, 3.0)
	tween.tween_callback(mark.queue_free)


static func _free_after(node: Node, seconds: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(node.queue_free)


## An expanding ring.
class Shockwave extends Node2D:
	var radius := 4.0:
		set(value):
			radius = value
			queue_redraw()
	var width := 14.0
	var color := Color(1.0, 0.92, 0.75, 0.85):
		set(value):
			color = value
			queue_redraw()

	func _draw() -> void:
		if radius > 0.0 and color.a > 0.0:
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 72, color, width, true)


## A dark, uneven burn mark.
class Scorch extends Node2D:
	var radius := 50.0
	var _blots: Array = []

	func _ready() -> void:
		for i in 7:
			var offset := Vector2.from_angle(randf() * TAU) * randf_range(0.0, radius * 0.45)
			_blots.append([offset, radius * randf_range(0.35, 0.6)])

	func _draw() -> void:
		draw_circle(Vector2.ZERO, radius, Color(0.08, 0.06, 0.05, 0.35))
		draw_circle(Vector2.ZERO, radius * 0.7, Color(0.06, 0.05, 0.04, 0.35))
		for blot: Array in _blots:
			draw_circle(blot[0], blot[1], Color(0.05, 0.04, 0.03, 0.25))

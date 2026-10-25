class_name RailgunEffects
## The electromagnetic railgun look, shared by every rail weapon (the
## ElectromagneticRailgun defender and the RailBotGun enemy): energy gathering at the
## muzzle while the rails charge, the laser flash along the line of fire, the
## discharge burst at the muzzle and the cyan slug. Visual only: no damage here.


## Energy gathering at the muzzle (`muzzle`'s children) while the rails charge; switch
## it on/off with `emitting`.
static func make_charge_effect(muzzle: Node2D, color: Color) -> CPUParticles2D:
	if muzzle == null:
		return null
	var charge := BallisticEffects.particles(muzzle, {
		"amount": 26, "lifetime": 0.45, "local_coords": true,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE_SURFACE, "emission_sphere_radius": 70.0,
		"spread": 180.0, "initial_velocity_min": 0.0, "initial_velocity_max": 10.0,
		"radial_accel_min": -320.0, "radial_accel_max": -220.0,
		"scale_amount_min": 0.12, "scale_amount_max": 0.3,
		"color_ramp": BallisticEffects.ramp([0.0, 0.3, 1.0], [Color(color, 0.0), Color(color, 0.9), Color(1, 1, 1, 0.0)]),
	})
	charge.material = _additive()
	return charge


## The laser flash from `from` to `to` (global): a wide glow and a white-hot core, gone
## in `duration`. Added to `container`. Light only, no damage.
static func play_laser(container: Node, from: Vector2, to: Vector2, color: Color, width: float, duration: float) -> void:
	var holder := Node2D.new()
	holder.z_index = 40
	container.add_child(holder)
	var additive := _additive()
	var beams: Array[Line2D] = []
	# Line2D points are in the holder's own space (the battlefield may be offset/scaled).
	var local_from := holder.to_local(from)
	var local_to := holder.to_local(to)
	for layer in [[width * 2.4, Color(color, 0.45)], [width, Color(color, 0.95)], [width * 0.35, Color.WHITE]]:
		var beam := Line2D.new()
		beam.points = PackedVector2Array([local_from, local_to])
		beam.width = layer[0]
		beam.default_color = layer[1]
		beam.begin_cap_mode = Line2D.LINE_CAP_ROUND
		beam.end_cap_mode = Line2D.LINE_CAP_ROUND
		beam.material = additive
		holder.add_child(beam)
		beams.append(beam)
	var fade := holder.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for beam in beams:
		fade.tween_property(beam, "width", beam.width * 0.15, duration)
	fade.tween_property(holder, "modulate:a", 0.0, duration)
	fade.chain().tween_callback(holder.queue_free)


## The discharge burst at `at` (global), firing along `direction`: a bright flash,
## sparks thrown forward and an electric crackle round the muzzle. Added to `container`.
static func play_discharge_burst(container: Node, at: Vector2, direction: Vector2, color: Color) -> void:
	var holder := Node2D.new()
	holder.z_index = 41
	container.add_child(holder)
	holder.global_position = at
	var additive := _additive()
	var sparks := BallisticEffects.particles(holder, {
		"amount": 22, "lifetime": 0.35, "one_shot": true, "explosiveness": 1.0,
		"direction": direction, "spread": 28.0,
		"initial_velocity_min": 160.0, "initial_velocity_max": 420.0,
		"damping_min": 300.0, "damping_max": 600.0,
		"scale_amount_min": 0.06, "scale_amount_max": 0.16,
		"color_ramp": BallisticEffects.ramp([0.0, 0.5, 1.0], [Color.WHITE, color, Color(color, 0.0)]),
	})
	var crackle := BallisticEffects.particles(holder, {
		"amount": 14, "lifetime": 0.25, "one_shot": true, "explosiveness": 0.9,
		"emission_shape": CPUParticles2D.EMISSION_SHAPE_SPHERE, "emission_sphere_radius": 10.0,
		"spread": 180.0, "initial_velocity_min": 40.0, "initial_velocity_max": 120.0,
		"scale_amount_min": 0.15, "scale_amount_max": 0.35,
		"color_ramp": BallisticEffects.ramp([0.0, 1.0], [Color(color, 0.9), Color(color, 0.0)]),
	})
	for emitter in [sparks, crackle]:
		emitter.material = additive
		emitter.emitting = true
	var glow := Sprite2D.new()
	glow.texture = BallisticEffects.soft_texture()
	glow.material = additive
	glow.modulate = Color(color.lightened(0.5), 1.0)
	glow.scale = Vector2.ONE * 0.5
	holder.add_child(glow)
	var light := PointLight2D.new()
	light.texture = BallisticEffects.soft_texture()
	light.texture_scale = 3.0
	light.color = color
	light.energy = 1.6
	holder.add_child(light)
	var tween := holder.create_tween().set_parallel().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(glow, "scale", Vector2.ONE * 1.3, 0.16)
	tween.tween_property(glow, "modulate:a", 0.0, 0.2)
	tween.tween_property(light, "energy", 0.0, 0.3)
	tween.chain().tween_interval(0.3)
	tween.chain().tween_callback(holder.queue_free)


## Dresses a bullet that has a "Tracer" Line2D (the MG bullet / tank shell) as a rail
## slug: a long, bright cyan tracer.
static func style_slug(slug: Node, color: Color, tracer_length: float) -> void:
	var tracer := slug.get_node_or_null("Tracer") as Line2D if slug else null
	if tracer:
		tracer.width = 5.0
		tracer.gradient = BallisticEffects.ramp([0.0, 0.25, 1.0], [Color.WHITE, color, Color(color, 0.0)])
	# The bullet redraws its tracer every frame from this length.
	if slug and "tracer_length" in slug:
		slug.set("tracer_length", tracer_length)


static func _additive() -> CanvasItemMaterial:
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return additive

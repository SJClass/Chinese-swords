extends Node2D
## "+40" in gold where an enemy died (the supply it earned), floating up and fading.
## game.gd: RewardPop.spawn(parent, global_position, amount).

const FONT := preload("res://Fonts/BlackOpsOne-Regular.ttf")
const RISE := 34.0
const TIME := 1.0

static var _settings: LabelSettings


static func spawn(parent: Node, at: Vector2, amount: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var pop := Node2D.new()
	pop.set_script(load("res://Scripts/Game/reward_pop.gd"))
	pop.z_index = 70
	parent.add_child(pop)
	pop.global_position = at
	pop.call("_start", amount)


func _start(amount: float) -> void:
	if _settings == null:
		_settings = LabelSettings.new()
		_settings.font = FONT
		_settings.font_size = 26
		_settings.font_color = Color("ffd76a")
		_settings.shadow_size = 0
		_settings.shadow_color = Color(0.23, 0.16, 0.0, 0.9)
		_settings.shadow_offset = Vector2(0, 3)
		_settings.outline_size = 4
		_settings.outline_color = Color(0.1, 0.07, 0.0, 0.9)
	var label := Label.new()
	label.text = "+%d" % roundi(amount)
	label.label_settings = _settings
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	label.reset_size()
	label.position = -label.size * 0.5
	# Counter the parent's scale so the text is always the same size on screen.
	var s := absf(global_scale.x)
	scale = Vector2.ONE / maxf(s, 0.001)
	var tween := create_tween().set_parallel()
	tween.tween_property(self, "global_position", global_position + Vector2(0.0, -RISE), TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "modulate:a", 0.0, TIME * 0.6).set_delay(TIME * 0.4)
	tween.chain().tween_callback(queue_free)

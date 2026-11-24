class_name MenuButtonFX
extends RefCounted
## Hover and press feedback for menu Buttons: a slight grow on hover, a squeeze while
## pressed. The Buttons' looks (normal / hover / pressed StyleBoxes, colours, font)
## come from Game_theme.tres or the scene; this only adds the scale motion and a
## click sound on press (U10; the UI bus, Settings > Audio > Interface sounds).
##   MenuButtonFX.attach($Button_Resume)
##   MenuButtonFX.play_click()            # for buttons that don't use attach()

const HOVER_SCALE := 1.03
const PRESS_SCALE := 0.97
const TIME := 0.08
const CLICK_PATH := "res://audio/ui/click.wav"
const CLICK_PLAYER := &"UiClickPlayer"
const CLICK_VOLUME_DB := -6.0


static func attach(button: BaseButton, hover_scale := HOVER_SCALE, press_scale := PRESS_SCALE) -> void:
	if button == null or button.has_meta(&"menu_button_fx"):
		return
	button.set_meta(&"menu_button_fx", true)
	var centre := func(): button.pivot_offset = button.size * 0.5
	button.resized.connect(centre)
	centre.call()
	button.mouse_entered.connect(func(): _scale_to(button, hover_scale))
	button.mouse_exited.connect(func(): _scale_to(button, 1.0))
	button.button_down.connect(func(): _scale_to(button, press_scale))
	button.button_up.connect(func():
		_scale_to(button, hover_scale if button.is_hovered() else 1.0))
	button.pressed.connect(play_click)


## The menu click, on the UI bus. One player under the root, so a click still sounds
## while the scene changes or the game is paused. Silent until click.wav exists.
static func play_click() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or Engine.is_editor_hint() or not ResourceLoader.exists(CLICK_PATH):
		return
	var player := tree.root.get_node_or_null(NodePath(CLICK_PLAYER)) as AudioStreamPlayer
	if player == null:
		player = AudioStreamPlayer.new()
		player.name = CLICK_PLAYER
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.bus = &"UI" if AudioServer.get_bus_index(&"UI") >= 0 else &"Master"
		player.volume_db = CLICK_VOLUME_DB
		player.max_polyphony = 2
		player.stream = load(CLICK_PATH)
		tree.root.add_child(player)
	player.pitch_scale = randf_range(0.97, 1.03)
	player.play()


static func _scale_to(button: BaseButton, value: float) -> void:
	if not button.is_inside_tree():
		return
	var tween := button.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(button, "scale", Vector2.ONE * value, TIME)

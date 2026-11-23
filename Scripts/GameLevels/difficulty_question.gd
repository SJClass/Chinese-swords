extends Node2D
## First-launch question on the mission page (DifficultyQuestion.tscn): "New to tower
## defence?" Button_Yes / Button_No emit answered (true = new player, Recruit) and
## close it. GameLevels shows it once (Difficulty.SETTING_ASKED).

signal answered(new_player: bool)

const FADE_TIME := 0.15

@onready var backdrop: Control = find_child("Panel_background", true, false) as Control

var _closing := false


func _ready() -> void:
	for pair in [["Button_Yes", true], ["Button_No", false]]:
		var button := find_child(pair[0], true, false) as BaseButton
		if button:
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.pressed.connect(_answer.bind(pair[1]))
			MenuButtonFX.attach(button)
	if backdrop:
		backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
		backdrop.modulate.a = 0.0
		create_tween().tween_property(backdrop, "modulate:a", 1.0, FADE_TIME)


func _answer(new_player: bool) -> void:
	if _closing:
		return
	_closing = true
	answered.emit(new_player)
	if backdrop:
		var tween := create_tween()
		tween.tween_property(backdrop, "modulate:a", 0.0, FADE_TIME)
		await tween.finished
	queue_free()

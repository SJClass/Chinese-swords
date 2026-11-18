extends Node2D
## Message dialog of the weapon selector (DialogBoxOfWeponSelector.tscn): shows a text
## in Label_message over the page and closes on the next tap / click anywhere.
##
##   var dialog := DIALOG_SCENE.instantiate()
##   add_child(dialog)
##   dialog.show_message("Maximum selected defenders should be 8 numbers.")

signal closed

const FADE_TIME := 0.15

## The full-screen panel: it takes the taps (so the page below can't be used while
## the dialog is open) and fades in and out.
@onready var backdrop: Control = find_child("Panel_background", true, false) as Control
@onready var message_label: Label = find_child("Label_message", true, false) as Label

var _closing := false


func _ready() -> void:
	if backdrop:
		backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
		for child in backdrop.find_children("*", "Control", true, false):
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.gui_input.connect(_on_backdrop_gui_input)
		backdrop.modulate.a = 0.0
		create_tween().tween_property(backdrop, "modulate:a", 1.0, FADE_TIME)


## Sets the dialog's text (Label_message).
func show_message(text: String) -> void:
	if not is_node_ready():
		await ready
	if message_label:
		message_label.text = text


## Fades out, emits closed and frees the dialog.
func close() -> void:
	if _closing:
		return
	_closing = true
	if backdrop:
		var tween := create_tween()
		tween.tween_property(backdrop, "modulate:a", 0.0, FADE_TIME)
		await tween.finished
	closed.emit()
	queue_free()


## A release of a tap or left click closes it (the emulated mouse events from a
## touch are ignored, so a tap counts once).
func _on_backdrop_gui_input(event: InputEvent) -> void:
	var released: bool = (event is InputEventScreenTouch and not event.pressed) \
			or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
				and not event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION)
	if released:
		backdrop.accept_event()
		close()

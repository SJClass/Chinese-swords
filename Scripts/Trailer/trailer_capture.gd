extends Node
## Records the trailer without taking over the screen (scenes/Trailer/TrailerCapture.tscn).
## The trailer plays in an off-screen 1920x1080 SubViewport and every frame is saved as
## a PNG; the window is only a small preview. Each frame is drawn by hand
## (RenderingServer.force_draw), because macOS stops the engine drawing a covered or
## hidden window and the frames would freeze. Movie Maker
## still paces the run and records the sound:
##   Godot --path . --windowed --always-on-top --resolution 480x270 --position 40,60 \
##         --write-movie <dir>/preview.png --fixed-fps 60 \
##         res://scenes/Trailer/TrailerCapture.tscn -- --frames=<dir>
## Frames: <dir>/f00000000.png ...; sound: <dir>/preview.wav.

const TRAILER := preload("res://scenes/Trailer/Trailer.tscn")

var _stage: SubViewport
var _dir := ""
var _count := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--frames="):
			_dir = arg.trim_prefix("--frames=")
	_stage = SubViewport.new()
	_stage.size = Vector2i(1920, 1080)
	_stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_stage.audio_listener_enable_2d = true
	_stage.disable_3d = true
	add_child(_stage)
	_stage.add_child(TRAILER.instantiate())
	var layer := CanvasLayer.new()
	add_child(layer)
	var preview := TextureRect.new()
	preview.texture = _stage.get_texture()
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(preview)


## One PNG per engine frame: the stage as it was drawn in the frame before.
func _process(_delta: float) -> void:
	if _dir == "" or Engine.get_process_frames() < 2:
		return
	# Drawn here, by hand: the engine skips drawing while the window is covered or on
	# another desktop, and the frames would freeze.
	RenderingServer.force_draw(false, 0.0)
	_stage.get_texture().get_image().save_png("%s/f%08d.png" % [_dir, _count])
	_count += 1

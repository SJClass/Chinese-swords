# custom_ghost.gd
extends RichTextEffect
class_name RichTextGhost

# Defines the tag name: [ghost][/ghost]
var bbcode = "ghost"

func _process_custom_fx(char_fx):
	# Retrieve speed parameter from tag, fallback to 2.0 if not defined
	var speed = char_fx.env.get("speed", 2.0)
	
	# Animate transparency over time
	char_fx.color.a = abs(sin(char_fx.elapsed_time * speed))
	
	return true

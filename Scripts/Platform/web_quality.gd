extends Node
## Autoload (WebQuality). On Web builds only, trims particle effects as they enter
## the scene so browsers keep a steady frame rate. Desktop builds are unaffected.

## Fraction of each particle system's amount kept on Web.
const WEB_PARTICLE_SCALE := 0.6

var is_web := false


func _ready() -> void:
	is_web = OS.has_feature("web")
	if not is_web:
		return
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is CPUParticles2D and not node.has_meta(&"web_trimmed"):
		node.set_meta(&"web_trimmed", true)
		node.amount = maxi(1, roundi(node.amount * WEB_PARTICLE_SCALE))

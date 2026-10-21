@tool
extends EditorPlugin
## Registers the Web-only export optimizations (see web_export_optimizer.gd).

var _optimizer: EditorExportPlugin


func _enter_tree() -> void:
	_optimizer = preload("res://addons/finalwar_web_export/web_export_optimizer.gd").new()
	add_export_plugin(_optimizer)


func _exit_tree() -> void:
	remove_export_plugin(_optimizer)
	_optimizer = null

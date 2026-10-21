@tool
extends EditorExportPlugin
## Makes Web exports lighter without touching the project's assets or other exports.
##
## Only when the target has the "web" feature:
##  - Textures are re-encoded as lossy WebP, and any larger than the web size limit
##    are downscaled. They keep reporting their original size, so sprites, frames and
##    layouts look exactly as sized in the editor.
##  - WAV sounds are re-encoded with QOA compression (about 5x smaller).
## Desktop exports return the original resources unchanged.

## Longest texture side allowed in Web builds (many browser GPUs stop at 4096).
const WEB_MAX_TEXTURE_SIZE := 4096
## WebP quality for Web textures (0..1).
const WEB_TEXTURE_QUALITY := 0.85
## Only assets under these folders are re-encoded.
const TEXTURE_FOLDERS: Array[String] = ["res://assets/"]
const AUDIO_FOLDERS: Array[String] = ["res://audio/"]

var _is_web := false


func _get_name() -> String:
	return "FinalWarWebExport"


func _begin_customize_resources(platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	_is_web = features.has("web")
	return _is_web


func _get_customization_configuration_hash() -> int:
	return hash([_is_web, WEB_MAX_TEXTURE_SIZE, WEB_TEXTURE_QUALITY, "v1"])


func _customize_resource(resource: Resource, path: String) -> Resource:
	if not _is_web:
		return null
	if resource is CompressedTexture2D and _in_folders(path, TEXTURE_FOLDERS):
		return _web_texture(resource)
	if resource is AudioStreamWAV and _in_folders(path, AUDIO_FOLDERS):
		return _web_audio(path)
	return null


func _web_texture(texture: CompressedTexture2D) -> Texture2D:
	var image := texture.get_image()
	if image == null or image.is_empty():
		return null
	var original_size := Vector2(image.get_width(), image.get_height())
	if image.is_compressed():
		image.decompress()
	var longest := maxi(image.get_width(), image.get_height())
	if longest > WEB_MAX_TEXTURE_SIZE:
		var factor := float(WEB_MAX_TEXTURE_SIZE) / longest
		image.resize(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)), Image.INTERPOLATE_LANCZOS)
	var web_texture := PortableCompressedTexture2D.new()
	web_texture.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSY, false, WEB_TEXTURE_QUALITY)
	# Report the original size so every sprite/frame keeps its on-screen size.
	web_texture.size_override = original_size
	return web_texture


func _web_audio(path: String) -> AudioStream:
	var stream := AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(path), {"compress/mode": 2})
	return stream if stream and stream.data.size() > 0 else null


func _in_folders(path: String, folders: Array[String]) -> bool:
	for folder in folders:
		if path.begins_with(folder):
			return true
	return false

extends PanelContainer
## Bottom-left battle HUD (CapturedPanel.tscn): how much of the game area the defenders
## hold (CapturedArea's blue tiles) and the victory stars that would earn now.
##
##   GROUND HELD            ★★☆
##   [Tiles: 20, 5% each]   14%
##
## game.gd calls set_ratio(ratio, stars) whenever WeaponPlacementManager reports a
## change (held_ratio_changed); the stars come from WinnigOrDefeat.stars_for(), so
## the thresholds live in one place. When the rating drops, the lost star pops off and
## goes dark, the panel shakes and flashes red and alert_sound plays; when a defender
## wins ground back and the rating rises, the star refills with a small pop.
## Each star has one animation at a time (a new one stops the old), and its picture is
## always set from the current rating, so a star never stays dark (or lit) when the
## rating changes again mid-animation.
##
## The panel sits on its own in the Screen layer (not in any container), so it never
## moves or resizes the wave bar or the progress bars.

@export_group("Look")
@export var good_color := Color("7fbf3f")
@export var warning_color := Color("f5a71a")
@export var danger_color := Color("e24b4a")
## Tile styles: captured / free.
@export var tile_on_style: StyleBox
@export var tile_off_style: StyleBox
@export var star_on: Texture2D = preload("res://assets/UI/Result/star_on.svg")
@export var star_off: Texture2D = preload("res://assets/UI/Result/star_off.svg")
## How much ground one tile of the meter stands for.
@export_range(1.0, 50.0, 1.0, "suffix:%") var percent_per_tile := 5.0

@export_group("Alert")
@export var alert_sound: AudioStream = preload("res://audio/teaser/hit.ogg")
@export_range(-30.0, 12.0, 0.5, "suffix:dB") var alert_volume_db := -6.0
@export_range(0.0, 20.0, 0.5, "suffix:px") var shake_strength := 6.0

@onready var tiles: GridContainer = $VBox/Bottom/Tiles
@onready var percent_label: Label = $VBox/Bottom/Percent
## Found by name anywhere in the panel (now VBox/Top/MarginContainer/Stars/StarNSlot/StarN),
## so the stars can be re-arranged in the editor without changing this script.
@onready var stars: Array[TextureRect] = [
	find_child("Star1", true, false) as TextureRect,
	find_child("Star2", true, false) as TextureRect,
	find_child("Star3", true, false) as TextureRect,
]
@onready var flash: ColorRect = $Flash

var _stars := 3
var _ratio := -1.0
var _shake: Tween
var _base_position := Vector2.ZERO
var _player: AudioStreamPlayer
## The running pop animation of each star (null when none).
var _star_tweens: Array[Tween] = [null, null, null]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in find_children("*", "Control", true, false):
		(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color.a = 0.0
	if percent_label.label_settings:
		percent_label.label_settings = percent_label.label_settings.duplicate()  # this panel's own colour
	set_ratio(0.0, 0)
	_ratio = -1.0  # the first real value (the mission's starting ground) shows without a pop


## Shows `ratio` (0..1 of the game area held) and the `stars` it would earn.
func set_ratio(ratio: float, star_count: int) -> void:
	ratio = clampf(ratio, 0.0, 1.0)
	star_count = clampi(star_count, 0, stars.size())
	var percent := ratio * 100.0
	percent_label.text = "%d%%" % roundi(percent)
	if percent_label.label_settings:
		percent_label.label_settings.font_color = _color_for(star_count)
	else:
		percent_label.add_theme_color_override("font_color", _color_for(star_count))
	var filled := ceili(percent / percent_per_tile - 0.0001) if percent > 0.0 else 0
	var columns := maxi(tiles.columns, 1)
	var rows := ceili(float(tiles.get_child_count()) / columns)
	for i in tiles.get_child_count():
		# Fill column by column (one row: left to right).
		var order := (i % columns) * rows + i / columns
		var tile := tiles.get_child(i) as Control
		var style := tile_on_style if order < filled else tile_off_style
		if style:
			tile.add_theme_stylebox_override("panel", style)
	var first_update := _ratio < 0.0
	_ratio = ratio
	var previous := _stars
	_stars = star_count
	if first_update:
		pass  # the stars are set below, without animation
	elif star_count < previous:
		for i in range(star_count, previous):
			_lose_star(i)
		alert()
	elif star_count > previous:
		for i in range(previous, star_count):
			_gain_star(i)
	# Stars with no animation running show the rating as it is now.
	for i in stars.size():
		if _star_tweens[i] == null or not _star_tweens[i].is_running():
			_settle_star(i)


## Red flash + shake + warning sound.
func alert() -> void:
	var settings := get_node_or_null(^"/root/Settings")
	if not (settings and settings.call("reduce_flashing")):
		flash.color.a = 0.55
		var fade := create_tween()
		fade.tween_property(flash, "color:a", 0.0, 0.5).set_delay(0.05)
	if _shake and _shake.is_valid():
		_shake.kill()
		position = _base_position
	else:
		_base_position = position  # where the anchors put it now (the window may have resized)
	_shake = create_tween()
	var strength := shake_strength * (float(settings.call("shake_factor")) if settings else 1.0)
	for i in 5:
		_shake.tween_property(self, "position", _base_position + Vector2(randf_range(-1.0, 1.0) * strength, 0.0), 0.04)
		strength *= 0.7
	_shake.tween_property(self, "position", _base_position, 0.05)
	if alert_sound and not (settings and not settings.call("get_value", "audio/star_warning")):
		if _player == null:
			_player = AudioStreamPlayer.new()
			_player.bus = &"UI" if AudioServer.get_bus_index(&"UI") >= 0 else &"Master"
			add_child(_player)
		_player.stream = alert_sound
		_player.volume_db = alert_volume_db
		_player.play()


## Star `index` pops off and goes dark (if the rating is still below it then).
func _lose_star(index: int) -> void:
	var star := _restart_star(index)
	star.texture = star_on
	var tween := create_tween()
	tween.tween_property(star, "scale", Vector2.ONE * 1.8, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(star, "rotation", -0.35, 0.15)
	tween.tween_property(star, "rotation", 0.25, 0.12)
	tween.tween_callback(_settle_star.bind(index))
	tween.tween_property(star, "scale", Vector2.ONE, 0.18)
	tween.parallel().tween_property(star, "rotation", 0.0, 0.18)
	tween.tween_callback(_settle_star.bind(index))
	_star_tweens[index] = tween


## Star `index` refills with a small pop.
func _gain_star(index: int) -> void:
	var star := _restart_star(index)
	_settle_star(index)
	star.scale = Vector2.ONE * 0.4
	var tween := create_tween()
	tween.tween_property(star, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_settle_star.bind(index))
	_star_tweens[index] = tween


## Stops star `index`'s animation and puts it back at rest; returns the star.
func _restart_star(index: int) -> TextureRect:
	var star := stars[index]
	if _star_tweens[index]:
		_star_tweens[index].kill()
		_star_tweens[index] = null
	star.pivot_offset = star.size * 0.5
	star.scale = Vector2.ONE
	star.rotation = 0.0
	return star


## Star `index`'s picture for the current rating.
func _settle_star(index: int) -> void:
	stars[index].texture = star_on if index < _stars else star_off


## Percent colour: 3 stars green, 2 amber, 1 or none red.
func _color_for(star_count: int) -> Color:
	if star_count >= 3:
		return good_color
	if star_count == 2:
		return warning_color
	return danger_color

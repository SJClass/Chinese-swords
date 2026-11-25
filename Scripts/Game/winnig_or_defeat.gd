extends Control
## End-of-mission screen (WinnigOrDefeat.tscn): a military style VICTORY or DEFEAT
## sequence over the frozen battlefield. game.gd calls play(won, stats) when WarScene
## reports game_finished; Restart / Back / Next / Rewarded emit restart_pressed /
## back_pressed / next_pressed / rewarded_pressed. Next shows only on a victory with
## has_next set (game.gd sets it when the following mission can be played); Rewarded
## ("RETRY +25% ▶", watch an ad to retry with more Supply) only on a defeat with
## has_rewarded set (game.gd sets it when Ads has a rewarded ad ready).
##
## Every element is a node of the scene, laid out in the editor (all visible there in
## their final state); this script only colours and animates them:
##   Desaturate  greys the battlefield behind (defeat)       Tint   radial vignette
##   BarTop / BarBottom  stripes (camo / hazard)               Rays   spin behind the stars
##   Column (top to bottom, never overlapping):
##     RatingSlot  Rating (Star1..3, victory) or Skull (defeat)
##     TitleSlot   Title: one LetterSlot/Letter per character, made from the template
##     Subtitle    types out              StampSlot/Stamp   rubber stamp slams in
##     Stats       four debrief values, count up
##     ButtonsSlot/Buttons  Label_restart, Label_back, Label_next, Label_rewarded
##   Loops   Embers + ConfettiRain (victory), Smoke + Ash (defeat), running all along
##   Bursts  templates Sparks / Confetti / StampDust, copied for every burst
##   Flash   red alarm flashes (defeat)
## Anything that is scaled sits alone inside a plain "...Slot" Control, because
## containers reset their children's scale whenever they re-layout; Column's own
## children only fade (modulate / visible_ratio), never hide, so nothing shifts.
##
## Victory stars come from the ground the enemy captured (stats.ground_captured, 0..1:
## CapturedArea's red tiles / battlefield tiles): up to three_star_max_captured (20%)
## = 3 stars, up to two_star_max_captured (40%) = 2, up to one_star_max_captured (70%)
## = 1, more = minimum_victory_stars (1: every victory is worth a star; 0 would let
## the three stars slam in dark).
##
## Run the scene on its own (F6) to preview it: it plays a sample victory; Restart
## and Next replay the victory, Back plays the defeat.

signal restart_pressed
signal back_pressed
signal next_pressed
signal rewarded_pressed

@export_group("Texts")
@export var victory_title := "VICTORY"
@export var victory_subtitle := "SECTOR SECURED"
@export var victory_stamp := "MISSION ACCOMPLISHED"
@export var defeat_title := "DEFEAT"
@export var defeat_subtitle := "HQ OVERRUN"
@export var defeat_stamp := "MISSION FAILED"

@export_group("Star rating")
## Ground captured (share of the battlefield) for 3 stars: this much or less.
@export_range(0.0, 1.0, 0.01) var three_star_max_captured := 0.20
## ... for 2 stars.
@export_range(0.0, 1.0, 0.01) var two_star_max_captured := 0.40
## ... for 1 star; more than this earns minimum_victory_stars.
@export_range(0.0, 1.0, 0.01) var one_star_max_captured := 0.70
## The least a victory is worth, however much ground was lost. Stages open on a star
## count (GameLevelData.is_stage_unlocked), so a cleared mission should never count 0.
@export_range(0, 3, 1) var minimum_victory_stars := 1
@export var star_on: Texture2D = preload("res://assets/UI/Result/star_on.svg")
@export var star_off: Texture2D = preload("res://assets/UI/Result/star_off.svg")

@export_group("Victory colours")
@export var victory_title_color := Color("e9c25a")
@export var victory_title_shadow := Color("2a2108")
@export var victory_text_color := Color("e8d48a")
@export var victory_accent := Color("d4af37")
@export var victory_stamp_color := Color("7fbf3f")
@export var victory_panel_color := Color(0.18, 0.23, 0.12, 0.88)
@export var victory_vignette_center := Color(0.08, 0.1, 0.04, 0.45)
@export var victory_vignette_edge := Color(0.04, 0.05, 0.02, 0.88)
@export var victory_bar_a := Color("2f3a1f")
@export var victory_bar_b := Color("3b4826")
@export var victory_spark_color := Color("ffd76a")

@export_group("Defeat colours")
@export var defeat_title_color := Color("cfcfcf")
@export var defeat_title_shadow := Color("300000")
@export var defeat_text_color := Color("ff5b4f")
@export var defeat_accent := Color("ff5b4f")
@export var defeat_stamp_color := Color("d32f2f")
@export var defeat_panel_color := Color(0.16, 0.04, 0.04, 0.88)
@export var defeat_vignette_center := Color(0.16, 0.0, 0.0, 0.45)
@export var defeat_vignette_edge := Color(0.04, 0.0, 0.0, 0.9)
@export var defeat_bar_a := Color("1a1a1a")
@export var defeat_bar_b := Color("b3261e")
@export var defeat_spark_color := Color("ff5a1f")

@export_group("Timing")
## Plays the whole sequence this many times faster (every delay and animation below,
## not the idle loops): 1 = the original pace, 1.5 = about 2.5 s to the buttons.
@export_range(0.25, 4.0, 0.05, "suffix:x") var animation_speed := 1.5
@export_range(0.0, 3.0, 0.05, "suffix:s") var title_delay := 0.4
@export_range(0.02, 0.5, 0.01, "suffix:s") var letter_interval := 0.11
@export_range(0.1, 1.0, 0.01, "suffix:s") var star_interval := 0.38
@export_range(0.01, 0.2, 0.005, "suffix:s") var type_interval := 0.045
@export_range(0.0, 3.0, 0.05, "suffix:s") var buttons_delay := 2.2
@export_range(0.0, 30.0, 0.5, "suffix:px") var shake_strength := 9.0

@onready var desaturate: ColorRect = $Desaturate
@onready var tint: TextureRect = $Tint
@onready var bar_top: ColorRect = $BarTop
@onready var bar_bottom: ColorRect = $BarBottom
@onready var rays: ColorRect = $Rays
@onready var column: VBoxContainer = $Column
@onready var rating: HBoxContainer = $Column/RatingSlot/Rating
@onready var stars: Array[TextureRect] = [
	$Column/RatingSlot/Rating/Star1Slot/Star1,
	$Column/RatingSlot/Rating/Star2Slot/Star2,
	$Column/RatingSlot/Rating/Star3Slot/Star3,
]
@onready var skull: TextureRect = $Column/RatingSlot/Skull
@onready var title_box: HBoxContainer = $Column/TitleSlot/Title
@onready var letter_template: Control = $Column/TitleSlot/Title/LetterSlot
@onready var subtitle: Label = $Column/Subtitle
@onready var stamp: Label = $Column/StampSlot/Stamp
@onready var stats_box: HBoxContainer = $Column/Stats
@onready var stat_enemies: Label = $Column/Stats/EnemiesDestroyed/VBox/Value
@onready var stat_deployed: Label = $Column/Stats/DefendersDeployed/VBox/Value
@onready var stat_lost: Label = $Column/Stats/DefendersLost/VBox/Value
@onready var stat_captured: Label = $Column/Stats/GroundCaptured/VBox/Value
@onready var buttons: HBoxContainer = $Column/ButtonsSlot/Buttons
@onready var label_restart: Label = $Column/ButtonsSlot/Buttons/Label_restart
@onready var label_back: Label = $Column/ButtonsSlot/Buttons/Label_back
@onready var label_next: Label = $Column/ButtonsSlot/Buttons/Label_next
@onready var label_rewarded: Label = $Column/ButtonsSlot/Buttons/Label_rewarded

## Set before play(): NEXT shows on a victory only when there is a mission to go on to.
var has_next := false
## Set before play(): the rewarded retry shows on a defeat only when an ad is ready.
var has_rewarded := false
@onready var embers: CPUParticles2D = $Loops/Embers
@onready var confetti_rain: CPUParticles2D = $Loops/ConfettiRain
@onready var smoke: CPUParticles2D = $Loops/Smoke
@onready var ash: CPUParticles2D = $Loops/Ash
@onready var bursts: Node2D = $Bursts
@onready var sparks_template: CPUParticles2D = $Bursts/Sparks
@onready var confetti_template: CPUParticles2D = $Bursts/Confetti
@onready var stamp_dust_template: CPUParticles2D = $Bursts/StampDust
@onready var flash: ColorRect = $Flash

var won := true
var _letters: Array[Label] = []
var _sequence: Tween
var _loops: Array[Tween] = []
var _buttons_live := false
var _shake_tween: Tween
var _title_material: Material
var _title_settings: LabelSettings
var _title_shadow_offset := Vector2.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	letter_template.visible = false
	var template_label := letter_template.get_child(0) as Label
	_title_material = template_label.material
	_title_settings = template_label.label_settings
	if _title_settings:
		_title_shadow_offset = _title_settings.shadow_offset
	for template in [sparks_template, confetti_template, stamp_dust_template]:
		template.emitting = false
	_make_button(label_restart, restart_pressed)
	_make_button(label_back, back_pressed)
	_make_button(label_next, next_pressed)
	_make_button(label_rewarded, rewarded_pressed)
	resized.connect(_layout_loops)
	_reset()
	if get_tree().current_scene == self:
		_start_preview.call_deferred()


## Plays the victory (`won`) or defeat sequence. `stats`: enemies_destroyed,
## defenders_deployed, defenders_lost (ints), ground_captured (0..1) and optionally
## stars (1..3, else worked out from ground_captured).
func play(is_win: bool, stats: Dictionary = {}) -> void:
	won = is_win
	var settings := get_node_or_null(^"/root/Settings")
	if settings:
		animation_speed = float(settings.call("result_animation_speed"))
	_reset()
	visible = true
	_apply_palette()
	_build_title(victory_title if won else defeat_title)
	var captured := clampf(float(stats.get("ground_captured", 0.0)), 0.0, 1.0)
	var star_count := int(stats.get("stars", stars_for(captured)))
	_layout_loops()

	_sequence = _tween().set_parallel()
	# Backdrop: vignette, greyed battlefield and red alarm on a defeat, bars.
	_sequence.tween_property(tint, "modulate:a", 1.0, 0.5)
	if not won:
		desaturate.visible = true
		_sequence.tween_method(_set_desaturation, 0.0, 1.0, 0.6)
		for i in 3:
			_at(i * 0.26, _flash_once)
	_sequence.tween_property(bar_top, "scale:y", 1.0, 0.35).set_delay(0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_sequence.tween_property(bar_bottom, "scale:y", 1.0, 0.35).set_delay(0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_at(0.3, _start_loops)

	# Title, letter by letter.
	for i in _letters.size():
		_at(title_delay + i * letter_interval, _slam_letter.bind(i))
	var t := title_delay + _letters.size() * letter_interval + 0.25
	if not won:
		_at(t, _start_glitch)

	# Rating: stars on a victory, the skull on a defeat.
	if won:
		for i in 3:
			_at(t + i * star_interval, _slam_star.bind(i, i < star_count, star_count))
		t += star_interval * 3 + 0.05
	else:
		_at(t, _slam_skull)
		t += 0.5

	_at(t, _type_subtitle)
	_at(t + 0.7, _slam_stamp)
	_at(t + 1.2, _show_stats.bind(stats, captured))
	_at(t + buttons_delay, _show_buttons)


# --- Sequence steps -------------------------------------------------------------

func _slam_letter(i: int) -> void:
	var label := _letters[i]
	label.pivot_offset = label.size * 0.5
	_slam(label, 3.2, 0.3)
	_at_now(0.17, func() -> void:
		_burst(sparks_template, _center_of(label), _spark_color(), 14)
		if i == _letters.size() - 1:
			shake())


func _slam_star(i: int, earned: bool, star_count: int) -> void:
	var star := stars[i]
	star.texture = star_on if earned else star_off
	star.pivot_offset = star.size * 0.5
	star.visible = true
	_slam(star, 3.0, 0.4)
	_at_now(0.23, func() -> void:
		var center := _center_of(star)
		if earned:
			shake()
			_burst(sparks_template, center, victory_spark_color, 30)
		else:
			_burst(stamp_dust_template, center, Color(0.4, 0.4, 0.4), 8)
		if i == 2 and star_count >= 3:
			_start_rays(_center_of(stars[1]))
			_burst(confetti_template, _center_of(stars[1]), Color.WHITE))


func _slam_skull() -> void:
	skull.pivot_offset = skull.size * 0.5
	skull.visible = true
	_slam(skull, 3.0, 0.45)
	_at_now(0.26, func() -> void:
		shake()
		_burst(sparks_template, _center_of(skull), defeat_spark_color, 40))


func _type_subtitle() -> void:
	subtitle.visible_ratio = 0.0
	var tween := _tween()
	tween.tween_property(subtitle, "visible_ratio", 1.0, maxf(subtitle.text.length(), 1) * type_interval)


func _slam_stamp() -> void:
	# As big as its text, centred in its slot.
	stamp.reset_size()
	stamp.position = ((stamp.get_parent() as Control).size - stamp.size) * 0.5
	stamp.pivot_offset = stamp.size * 0.5
	stamp.visible = true
	_slam(stamp, 3.0, 0.3)
	_at_now(0.22, func() -> void:
		shake()
		_burst(stamp_dust_template, _center_of(stamp), victory_stamp_color if won else defeat_stamp_color, 20))


func _show_stats(stats: Dictionary, captured: float) -> void:
	var tween := _tween().set_parallel()
	tween.tween_property(stats_box, "modulate:a", 1.0, 0.3)
	_count_up(tween, stat_enemies, int(stats.get("enemies_destroyed", 0)), "")
	_count_up(tween, stat_deployed, int(stats.get("defenders_deployed", 0)), "")
	_count_up(tween, stat_lost, int(stats.get("defenders_lost", 0)), "")
	_count_up(tween, stat_captured, roundi(captured * 100.0), "%")


func _show_buttons() -> void:
	label_next.visible = won and has_next
	label_rewarded.visible = not won and has_rewarded
	buttons.visible = true
	buttons.position.y = 20.0
	var tween := _tween().set_parallel()
	tween.tween_property(buttons, "modulate:a", 1.0, 0.4)
	tween.tween_property(buttons, "position:y", 0.0, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_buttons_live = true


func _start_loops() -> void:
	embers.emitting = won
	confetti_rain.emitting = won
	smoke.emitting = not won
	ash.emitting = not won


func _start_rays(center: Vector2) -> void:
	rays.visible = true
	rays.pivot_offset = rays.size * 0.5
	rays.global_position = center - rays.size * 0.5
	var fade := _tween()
	fade.tween_property(rays, "modulate:a", 1.0, 0.5)
	var spin := create_tween().set_loops()
	spin.tween_property(rays, "rotation", TAU, 18.0).from(0.0)
	_loops.append(spin)


## Defeat title: RGB-split style flicker (the shadow jumps between red and cyan) with a
## small jitter, until the screen closes.
func _start_glitch() -> void:
	var glitch := create_tween().set_loops()
	glitch.tween_callback(func() -> void:
		if _title_settings:
			_title_settings.shadow_color = Color(1, 0, 0, 0.9) if randf() < 0.5 else Color(0, 1, 1, 0.8)
			_title_settings.shadow_offset = Vector2(randf_range(-7.0, 7.0), randf_range(-2.0, 4.0))
		title_box.position.x = randf_range(-5.0, 5.0) if randf() < 0.4 else 0.0
		title_box.modulate.a = 0.75 if randf() < 0.12 else 1.0)
	glitch.tween_interval(0.09)
	_loops.append(glitch)


func _flash_once() -> void:
	if _settings_bool("reduce_flashing"):
		return
	flash.color.a = 0.45
	var tween := _tween()
	tween.tween_property(flash, "color:a", 0.0, 0.22).set_delay(0.03)


## Short camera-shake of the column (the title, rating, stamp…).
func shake() -> void:
	if _shake_tween and _shake_tween.is_valid():
		_shake_tween.kill()
	column.position = Vector2.ZERO
	_shake_tween = _tween()
	var strength := shake_strength * _shake_factor()
	for i in 5:
		var offset := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * strength
		_shake_tween.tween_property(column, "position", offset, 0.04)
		strength *= 0.7
	_shake_tween.tween_property(column, "position", Vector2.ZERO, 0.05)


# --- Helpers --------------------------------------------------------------------

func _reset() -> void:
	if _sequence and _sequence.is_valid():
		_sequence.kill()
	for loop in _loops:
		if loop.is_valid():
			loop.kill()
	_loops.clear()
	_buttons_live = false
	for burst in bursts.get_children():
		if burst not in [sparks_template, confetti_template, stamp_dust_template]:
			burst.queue_free()
	for loop in [embers, confetti_rain, smoke, ash]:
		loop.emitting = false
		loop.restart()
		loop.emitting = false
	tint.modulate.a = 0.0
	desaturate.visible = false
	_set_desaturation(0.0)
	bar_top.scale.y = 0.0
	bar_bottom.scale.y = 0.0
	rays.visible = false
	rays.modulate.a = 0.0
	rays.rotation = 0.0
	flash.color.a = 0.0
	column.position = Vector2.ZERO
	for star in stars:
		star.visible = false
	skull.visible = false
	subtitle.visible_ratio = 0.0
	stamp.visible = false
	stats_box.modulate.a = 0.0
	buttons.visible = false
	buttons.modulate.a = 0.0
	label_next.visible = false
	label_rewarded.visible = false
	title_box.position = Vector2.ZERO
	title_box.modulate.a = 1.0
	if _title_settings:
		_title_settings.shadow_offset = _title_shadow_offset


func _apply_palette() -> void:
	var title_color := victory_title_color if won else defeat_title_color
	var text_color := victory_text_color if won else defeat_text_color
	var accent := victory_accent if won else defeat_accent
	var panel := victory_panel_color if won else defeat_panel_color
	rating.visible = won
	if _title_settings:
		_title_settings.font_color = title_color
		_title_settings.shadow_color = victory_title_shadow if won else defeat_title_shadow
	subtitle.text = victory_subtitle if won else defeat_subtitle
	subtitle.label_settings.font_color = text_color
	stamp.text = victory_stamp if won else defeat_stamp
	var stamp_color := victory_stamp_color if won else defeat_stamp_color
	stamp.label_settings.font_color = stamp_color
	var stamp_box := stamp.get_theme_stylebox("normal") as StyleBoxFlat
	if stamp_box:
		stamp_box.border_color = stamp_color
	for item in stats_box.get_children():
		var box := (item as Control).get_theme_stylebox("panel") as StyleBoxFlat
		if box:
			box.bg_color = panel
			box.border_color = accent
	for value in [stat_enemies, stat_deployed, stat_lost, stat_captured]:
		value.label_settings.font_color = text_color
	var caption := stats_box.get_child(0).get_node("VBox/Caption") as Label
	if caption and caption.label_settings:
		caption.label_settings.font_color = text_color.darkened(0.15)
	for button in [label_restart, label_back]:
		button.label_settings.font_color = text_color
		var plate := button.get_theme_stylebox("normal") as StyleBoxFlat
		if plate:
			plate.bg_color = panel
			plate.border_color = accent
	var gradient := (tint.texture as GradientTexture2D).gradient if tint.texture is GradientTexture2D else null
	if gradient and gradient.get_point_count() >= 2:
		gradient.set_color(0, victory_vignette_center if won else defeat_vignette_center)
		gradient.set_color(gradient.get_point_count() - 1, victory_vignette_edge if won else defeat_vignette_edge)
	for bar in [bar_top, bar_bottom]:
		var mat := bar.material as ShaderMaterial
		if mat:
			mat.set_shader_parameter("color_a", victory_bar_a if won else defeat_bar_a)
			mat.set_shader_parameter("color_b", victory_bar_b if won else defeat_bar_b)
			mat.set_shader_parameter("angle_degrees", 0.0 if won else 45.0)
			mat.set_shader_parameter("stripe_width", 40.0 if won else 22.0)


## One LetterSlot per character of `text`, copied from the template; the slot is as
## wide as the letter so the word keeps its natural spacing.
func _build_title(text: String) -> void:
	for slot in title_box.get_children():
		if slot != letter_template:
			slot.queue_free()
	_letters.clear()
	var template_label := letter_template.get_child(0) as Label
	var font := _title_settings.font if _title_settings and _title_settings.font else template_label.get_theme_font("font")
	var font_size := _title_settings.font_size if _title_settings else 160
	for character in text:
		var slot := letter_template.duplicate() as Control
		var label := slot.get_child(0) as Label
		label.text = character
		label.material = _title_material if won else null
		var width := font.get_string_size(character, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x if character != " " else font_size * 0.35
		slot.custom_minimum_size.x = width + 6.0
		slot.visible = true
		label.modulate.a = 0.0
		title_box.add_child(slot)
		_letters.append(label)


## Victory stars for this share of ground captured (0..1); game.gd saves the result.
func stars_for(captured: float) -> int:
	if captured <= three_star_max_captured:
		return 3
	if captured <= two_star_max_captured:
		return 2
	if captured <= one_star_max_captured:
		return maxi(1, minimum_victory_stars)
	return minimum_victory_stars


## Pops `node` in: from `from_scale` down past its size and back, fading in.
func _slam(node: Control, from_scale: float, time: float) -> void:
	node.scale = Vector2.ONE * from_scale
	node.modulate.a = 0.0
	var tween := _tween().set_parallel()
	tween.tween_property(node, "modulate:a", 1.0, time * 0.6)
	var size_tween := _tween()
	size_tween.tween_property(node, "scale", Vector2.ONE * 0.92, time * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	size_tween.tween_property(node, "scale", Vector2.ONE, time * 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## A one-shot copy of `template` at `global_pos` (canvas coordinates), freed when done.
func _burst(template: CPUParticles2D, global_pos: Vector2, color: Color, amount := -1) -> void:
	var burst := template.duplicate() as CPUParticles2D
	if amount > 0:
		burst.amount = amount
	if template != confetti_template:
		burst.color = color
	bursts.add_child(burst)
	burst.global_position = global_pos
	burst.finished.connect(burst.queue_free)
	burst.emitting = true


func _count_up(tween: Tween, label: Label, target: int, suffix: String) -> void:
	label.text = "0" + suffix
	tween.tween_method(func(value: float) -> void: label.text = str(roundi(value)) + suffix, 0.0, float(target), 0.9)


func _set_desaturation(amount: float) -> void:
	var mat := desaturate.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("amount", amount)


func _spark_color() -> Color:
	return victory_spark_color if won else defeat_spark_color


func _center_of(control: Control) -> Vector2:
	return control.get_global_rect().get_center()


## The player's Screen shake / Reduce motion setting (1 without the Settings autoload).
func _shake_factor() -> float:
	var settings := get_node_or_null(^"/root/Settings")
	return float(settings.call("shake_factor")) if settings else 1.0


func _settings_bool(method: String) -> bool:
	var settings := get_node_or_null(^"/root/Settings")
	return bool(settings.call(method)) if settings else false


## A tween running at animation_speed (kept going while the game is paused).
func _tween() -> Tween:
	return create_tween().set_speed_scale(animation_speed)


## Runs `callable` `delay` seconds into the sequence (cancelled by the next play()).
func _at(delay: float, callable: Callable) -> void:
	_sequence.tween_callback(callable).set_delay(delay)


## Runs `callable` `delay` seconds from now.
func _at_now(delay: float, callable: Callable) -> void:
	var tween := _tween()
	tween.tween_interval(delay)
	tween.tween_callback(callable)


## The continuous particles span the whole screen: embers and smoke rise from the
## bottom edge, confetti and ash fall from the top.
func _layout_loops() -> void:
	var half_width := size.x * 0.5
	for loop in [embers, smoke]:
		loop.position = Vector2(half_width, size.y + 30.0)
		loop.emission_rect_extents = Vector2(half_width, 10.0)
	for loop in [confetti_rain, ash]:
		loop.position = Vector2(half_width, -30.0)
		loop.emission_rect_extents = Vector2(half_width, 10.0)


## Restart / Back: a click or tap once the buttons are showing (touch arrives as an
## emulated click unless that emulation is off, so a tap counts once).
func _make_button(label: Label, pressed_signal: Signal) -> void:
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	label.gui_input.connect(func(event: InputEvent) -> void:
		if not _buttons_live:
			return
		var mouse_click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		var touch: bool = event is InputEventScreenTouch and event.pressed \
				and not ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true)
		if mouse_click or touch:
			label.accept_event()
			pressed_signal.emit())


# --- Preview (scene run on its own) ------------------------------------------------

const PREVIEW_STATS := {"enemies_destroyed": 48, "defenders_deployed": 9, "defenders_lost": 2, "ground_captured": 0.06}


func _start_preview() -> void:
	has_next = true
	has_rewarded = true
	rewarded_pressed.connect(func() -> void: play(true, PREVIEW_STATS))
	restart_pressed.connect(func() -> void: play(true, PREVIEW_STATS))
	next_pressed.connect(func() -> void: play(true, PREVIEW_STATS))
	back_pressed.connect(func() -> void: play(false, {"enemies_destroyed": 31, "defenders_deployed": 7, "defenders_lost": 7, "ground_captured": 0.68}))
	play(true, PREVIEW_STATS)

extends Node2D
## Landing page menu. Pressing (or tapping) a menu button opens its scene through the
## global SceneManager, which animates the change and ignores repeated presses
## during the transition. Start Game opens the mission selection (Game Levels), which
## leads on to the weapon selector and then the game. Units & Towers opens the Game
## Admin Panel. Settings opens the settings page.
## The buttons' looks come from Game_theme.tres (Button / ButtonPrimary) and the scene;
## MenuButtonFX adds the hover and press motion.

const LEVELS_SCENE := "res://scenes/GameLevels/GameLevels.tscn"
const UNITS_SCENE := "res://scenes/Game Admin Panel/GameAdminPanel.tscn"
const SETTINGS_SCENE := "res://scenes/Settings/Settings.tscn"

@onready var button_new_game: BaseButton = $UI/Panel/VBoxContainer/HBoxContainer/Button_NewGame
@onready var button_levels: BaseButton = $UI/Panel/VBoxContainer/HBoxContainer3/Button_Levels
@onready var button_units: BaseButton = $UI/Panel/VBoxContainer/HBoxContainer2/Button_UnitsTowers
@onready var button_settings: BaseButton = get_node_or_null("UI/Panel/VBoxContainer/HBoxContainer4/Button_Settings")


func _ready() -> void:
	_make_menu_entry(button_new_game, LEVELS_SCENE)
	_make_menu_entry(button_levels, LEVELS_SCENE)
	_make_menu_entry(button_units, UNITS_SCENE)
	_make_menu_entry(button_settings, SETTINGS_SCENE)


func _make_menu_entry(button: BaseButton, scene_path: String) -> void:
	if button == null:
		push_warning("LandingPage: a menu button is missing; check the scene.")
		return
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(SceneManager.change_scene.bind(scene_path))
	MenuButtonFX.attach(button)

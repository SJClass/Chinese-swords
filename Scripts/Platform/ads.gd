extends Node
## Google AdMob (autoload "Ads"): one rewarded and one interstitial ad, kept loaded.
## Game scripts only talk to this node, never to the AdMob plugin.
##
##   Ads.is_rewarded_ready()                       # -> bool: a rewarded ad can show now
##   Ads.show_rewarded(on_reward, on_closed)        # on_reward() once earned, on_closed(earned)
##   Ads.mission_finished()                         # a result screen came up (counts for the cap)
##   Ads.maybe_show_interstitial(then)              # shows one if due, calls then() after (or at once)
##   Ads.grant_supply_bonus()                       # the next battle of this mission gets +supply_bonus
##   Ads.take_supply_bonus()                        # -> share to add (0.0 if none); clears it
##
## Only on Android and iOS with the Poing Studios AdMob plugin (res://addons/admob)
## and its native library in the build ("PoingGodotAdMob" singleton). Anywhere else
## (editor, Web, macOS, or the addon missing) every call is a no-op: no rewarded ad is
## ever ready and maybe_show_interstitial() just calls `then`. The plugin's scripts are
## loaded by path at run time, so this file parses without the addon.
##
## Start-up: Google's UMP consent message first (EEA / UK users, shown only when
## required), then the SDK starts and, once it reports ready, both ads preload. A shown ad is destroyed on
## close and the next one loads straight away; a failed load retries after
## RETRY_SECONDS.
##
## Interstitials: never in training (missions 1-1 and 1-2), at most one every
## interstitial_every_missions finished missions (count kept in Settings
## "ads/missions_since_interstitial"), and never on a result screen where a rewarded
## ad was just watched.
##
## IDs: data/ads_config.json (ad units, test IDs for now). App IDs: Project Settings
## admob/android/app_id and admob/ios/app_id (the plugin's, Google's test IDs by default).

signal rewarded_ready_changed(ready: bool)

const CONFIG_PATH := "res://data/ads_config.json"
const API := "res://addons/admob/gdscript/src/"
const RETRY_SECONDS := 30.0
const REWARD_GRACE_SECONDS := 0.4
const SETTING_COUNT := "ads/missions_since_interstitial"

## Share of starting Supply a rewarded retry adds (ads_config "rewarded_supply_bonus").
var supply_bonus := 0.25
## Finished missions between interstitials (ads_config "interstitial_every_missions").
var interstitial_every := 3

var _active := false
var _sdk_started := false
var _sdk_ready := false
## Bonus waiting for the next battle of this mission (a rewarded retry): {mission, share}.
var _pending_bonus := {}
var _units := {}
var _s := {}  # the plugin's scripts by class name, loaded on start-up
var _rewarded: Object
var _loaders: Array = []  # loaders stay referenced until their callback has come back
var _interstitial: Object
var _rewarded_loading := false
var _interstitial_loading := false
var _rewarded_this_screen := false
var _ad_open := false
var _was_paused := false
var _was_muted := false
var _then: Callable
var _on_reward: Callable
var _on_closed: Callable
var _earned := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_read_config()
	var platform := OS.get_name()
	if platform != "Android" and platform != "iOS":
		return
	if _units.is_empty() or not Engine.has_singleton("PoingGodotAdMob"):
		_log("Ads: off (no AdMob plugin in this build)")
		return
	if not _load_plugin_scripts():
		push_warning("Ads: the AdMob addon scripts are missing; ads are off")
		return
	_active = true
	_request_consent()


func is_rewarded_ready() -> bool:
	return _active and _rewarded != null and not _ad_open


## Shows the rewarded ad. on_reward() runs once the player has earned it; on_closed(earned)
## runs when the ad is gone (earned = whether on_reward ran). Returns false (and calls
## nothing) when no ad is ready.
func show_rewarded(on_reward: Callable, on_closed: Callable = Callable()) -> bool:
	if not is_rewarded_ready():
		return false
	_on_reward = on_reward
	_on_closed = on_closed
	_earned = false
	_rewarded_this_screen = true
	var listener: Object = _s.OnUserEarnedRewardListener.new()
	listener.on_user_earned_reward = func(_item) -> void:
		if _earned:
			return
		_earned = true
		if on_reward.is_valid():
			on_reward.call()
	_begin_ad()
	_rewarded.show(listener)
	return true


## A result screen came up: counts towards the interstitial cap (training excluded).
func mission_finished() -> void:
	_rewarded_this_screen = false
	if not _active or _is_training():
		return
	Settings.set_value(SETTING_COUNT, int(Settings.get_value(SETTING_COUNT)) + 1)
	Settings.save()


## Leaving a result screen: shows an interstitial when one is due and loaded, then
## calls `then` once it closes. Otherwise calls `then` at once.
func maybe_show_interstitial(then: Callable) -> void:
	var due := _active and _interstitial != null and not _ad_open and not _rewarded_this_screen \
			and not _is_training() and int(Settings.get_value(SETTING_COUNT)) >= interstitial_every
	if not due:
		then.call()
		return
	Settings.set_value(SETTING_COUNT, 0)
	Settings.save()
	_then = then
	_begin_ad()
	_interstitial.show()


## A rewarded retry: the next battle of the active mission starts with +supply_bonus
## of its Supply (WarScene takes it once).
func grant_supply_bonus() -> void:
	_pending_bonus = {"mission": _mission_key(), "share": supply_bonus}


## WarScene, when a battle loads: the bonus share for this mission (0.0 if none). The
## bonus is used up either way, so it never carries to another battle.
func take_supply_bonus() -> float:
	var bonus := _pending_bonus
	_pending_bonus = {}
	return float(bonus.share) if not bonus.is_empty() and bonus.mission == _mission_key() else 0.0


func _mission_key() -> String:
	var active := GameLevelData.get_active_sub_level()
	return "" if active.is_empty() else "%s/%s" % [active.level_id, active.id]


# --- Start-up --------------------------------------------------------------------

func _read_config() -> void:
	var file := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if file == null:
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not data.get("enabled", true):
		return
	supply_bonus = float(data.get("rewarded_supply_bonus", supply_bonus))
	interstitial_every = maxi(1, int(data.get("interstitial_every_missions", interstitial_every)))
	var key := "ios" if OS.get_name() == "iOS" else "android"
	if data.get(key) is Dictionary:
		_units = data[key]


func _load_plugin_scripts() -> bool:
	var paths := {
		"MobileAds": "api/MobileAds.gd",
		"AdRequest": "api/core/AdRequest.gd",
		"RewardedAdLoader": "api/RewardedAdLoader.gd",
		"InterstitialAdLoader": "api/InterstitialAdLoader.gd",
		"RewardedAdLoadCallback": "api/listeners/RewardedAdLoadCallback.gd",
		"InterstitialAdLoadCallback": "api/listeners/InterstitialAdLoadCallback.gd",
		"FullScreenContentCallback": "api/listeners/FullScreenContentCallback.gd",
		"OnUserEarnedRewardListener": "api/listeners/OnUserEarnedRewardListener.gd",
		"OnInitializationCompleteListener": "api/listeners/OnInitializationCompleteListener.gd",
		"UserMessagingPlatform": "ump/api/UserMessagingPlatform.gd",
		"ConsentInformation": "ump/api/ConsentInformation.gd",
		"ConsentRequestParameters": "ump/core/ConsentRequestParameters.gd",
	}
	for name in paths:
		var path: String = API + paths[name]
		if not ResourceLoader.exists(path):
			return false
		_s[name] = load(path)
	return true


## UMP: refresh the consent status, show the form when it's required, then start ads
## whatever the outcome (UMP decides what kind of ads the SDK may serve).
func _request_consent() -> void:
	var ump: Variant = _s.UserMessagingPlatform
	ump.consent_information.update(_s.ConsentRequestParameters.new(),
		func() -> void:
			if ump.consent_information.get_is_consent_form_available():
				ump.load_consent_form(
					func(form) -> void:
						if ump.consent_information.get_consent_status() == _s.ConsentInformation.ConsentStatus.REQUIRED:
							form.show(func(_error) -> void: _start_sdk())
						else:
							_start_sdk(),
					func(_error) -> void: _start_sdk())
			else:
				_start_sdk(),
		func(_error) -> void: _start_sdk())


func _start_sdk() -> void:
	if _sdk_started:
		return
	_sdk_started = true
	# Ads may only load once the SDK says it is ready (loading earlier crashes the app).
	var listener: Object = _s.OnInitializationCompleteListener.new()
	listener.on_initialization_complete = func(_status) -> void:
		_sdk_ready = true
		_log("Ads: SDK ready")
		_load_rewarded()
		_load_interstitial()
	_s.MobileAds.initialize(listener)


# --- Loading ---------------------------------------------------------------------

func _load_rewarded() -> void:
	if not _sdk_ready or _rewarded or _rewarded_loading or not _units.has("rewarded"):
		return
	_rewarded_loading = true
	var callback: Object = _s.RewardedAdLoadCallback.new()
	callback.on_ad_loaded = func(ad) -> void:
		_rewarded_loading = false
		_rewarded = ad
		_log("Ads: rewarded loaded")
		ad.full_screen_content_callback = _content_callback(true)
		rewarded_ready_changed.emit(true)
	callback.on_ad_failed_to_load = func(error) -> void:
		_rewarded_loading = false
		_log("Ads: rewarded failed to load: %s" % error.message)
		get_tree().create_timer(RETRY_SECONDS, true).timeout.connect(_load_rewarded)
	var loader: Object = _s.RewardedAdLoader.new()
	_loaders.append(loader)
	if _loaders.size() > 4:
		_loaders.pop_front()
	loader.load(str(_units.rewarded), _s.AdRequest.new(), callback)


func _load_interstitial() -> void:
	if not _sdk_ready or _interstitial or _interstitial_loading or not _units.has("interstitial"):
		return
	_interstitial_loading = true
	var callback: Object = _s.InterstitialAdLoadCallback.new()
	callback.on_ad_loaded = func(ad) -> void:
		_interstitial_loading = false
		_interstitial = ad
		_log("Ads: interstitial loaded")
		ad.full_screen_content_callback = _content_callback(false)
	callback.on_ad_failed_to_load = func(error) -> void:
		_interstitial_loading = false
		_log("Ads: interstitial failed to load: %s" % error.message)
		get_tree().create_timer(RETRY_SECONDS, true).timeout.connect(_load_interstitial)
	var loader: Object = _s.InterstitialAdLoader.new()
	_loaders.append(loader)
	if _loaders.size() > 4:
		_loaders.pop_front()
	loader.load(str(_units.interstitial), _s.AdRequest.new(), callback)


func _content_callback(rewarded: bool) -> Object:
	var callback: Object = _s.FullScreenContentCallback.new()
	callback.on_ad_dismissed_full_screen_content = func() -> void: _ad_finished(rewarded)
	callback.on_ad_failed_to_show_full_screen_content = func(_error) -> void: _ad_finished(rewarded)
	return callback


# --- Showing ---------------------------------------------------------------------

## The game holds still and silent while an ad covers it.
func _begin_ad() -> void:
	_ad_open = true
	_was_paused = get_tree().paused
	_was_muted = AudioServer.is_bus_mute(0)
	get_tree().paused = true
	AudioServer.set_bus_mute(0, true)


func _ad_finished(rewarded: bool) -> void:
	if not _ad_open:
		return
	_ad_open = false
	get_tree().paused = _was_paused
	AudioServer.set_bus_mute(0, _was_muted)
	if rewarded:
		if _rewarded:
			_rewarded.destroy()
		_rewarded = null
		rewarded_ready_changed.emit(false)
		var closed := _on_closed
		_on_reward = Callable()
		_on_closed = Callable()
		_load_rewarded()
		# The reward callback can arrive just after the close: give it a moment.
		await get_tree().create_timer(REWARD_GRACE_SECONDS, true, false, true).timeout
		if closed.is_valid():
			closed.call(_earned)
	else:
		if _interstitial:
			_interstitial.destroy()
		_interstitial = null
		var then := _then
		_then = Callable()
		_load_interstitial()
		if then.is_valid():
			then.call()


## Missions 1-1 and 1-2 (the first two of the first stage; TutorialDirector's training).
func _is_training() -> bool:
	var active := GameLevelData.get_active_sub_level()
	var data := GameLevelData.get_shared()
	if active.is_empty() or data == null or data.levels.is_empty():
		return false
	var subs: Array = data.levels[0].get("sub_levels", [])
	for i in mini(2, subs.size()):
		if subs[i].id == active.id and data.levels[0].id == active.level_id:
			return true
	return false


## Debug builds only: shows in the Output panel / adb logcat (tag "godot").
func _log(message: String) -> void:
	if OS.is_debug_build():
		print(message)



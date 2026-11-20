# FinalWar — Project Context / Handoff (checkpoint 2026-10-06)

Godot **4.7.2** (GL Compatibility), project name `FinalWar_1`, root `/Users/arun/Documents/Projects/Godot/final-war-1`.
2D top-down tower defense: enemies march left → right toward the HQ sector; the player drags defenders (MG, Sentry Gun, Rocket Launcher, Mine) onto a tile grid.
**Not a git repository** (no history; backups of edited files were kept ad hoc in the Claude scratchpad only).
Folder casing matters (Web is case-sensitive): scripts live in **`Scripts/`** (capital S), scenes in `scenes/`.

---

## 1. Project architecture (overview)

```
LandingPage.tscn (main scene)
   ├─ New Game ──────────────► game.tscn (Game)
   └─ LEVELS ──► GameLevels.tscn ──GO──► game.tscn
game.tscn = UI shell: TopMenu / BottomMenu (weapon cards) / pause + result panels
   └─ SubViewport → WarScene.tscn (level state, waves, victory/defeat)
          └─ SubViewport → Background / Path / WarGround (TileMapLayers)
                               └─ enemies + defenders + projectiles are children of WarGround
Global: SceneManager (autoload, navigation only), WebQuality (autoload),
        GameLevelData (class_name, static cache = level data + selected mission)
Data:   res://GameLevels.json  (levels → sub-levels → waves → enemy units)
        res://data/weapons/*.tres (WeaponData resources + WeaponCatalog)
```

Design rules already in force:
- **SceneManager** does navigation + history + transition only (no gameplay state).
- **GameLevelData** is the only code that reads JSON keys.
- **WarScene** decides victory/defeat; enemies only *report* death (`enemy_destroyed`).
- Enemies, defenders, projectiles are **direct children of WarGround**.

## 2. Important scenes and hierarchy

### `scenes/LandingPage.tscn` (main scene, uid `cakhphxa3vrtq`) — script `Scripts/landing_page.gd`
TileMapLayers `background`, `blocks`, `vehicles`, `Warfield` (2 decorative RocketLauncher instances), `Panel/VBoxContainer`:
`HBoxContainer/Button_NewGame` ("START GAME", ButtonPrimary), `HBoxContainer2/Button_UnitsTowers` ("UNITS & TOWERS" → Game Admin Panel), `HBoxContainer3/Button_Levels` ("LEVELS", hidden); see 10f.
(Its TileSets had 625 out-of-texture tile declarations removed on 10-05 — fixed "create_tile" errors.)

### `scenes/ZGame/game.tscn` — root `Game` (Node2D, `Scripts/Game/game.gd`)
```
Game
├─ SubViewportContainer (y 64..896) / SubViewport / WarScene (instance of scenes/ZGame/WarScene.tscn)
├─ TopMenu / SubViewport / CanvasLayer / PanelContainer …  wave labels + ProgressBar (design text
│     static scene UI; game.gd sets ProgressBar_Enemy / ProgressBar_DeathCount values and the wave label widths)
├─ BottomMenu / SubViewport / CanvasLayer / PanelContainer / MarginContainer / HBoxContainer_wepons (weapon cards)
├─ WeaponPlacementManager (Node, Scripts/Weapons/weapon_placement_manager.gd)
├─ Panel_close / Label_close ("II" — pause button, top-right)
├─ Panel_result / VBoxContainer / RichTextLabel (+ HBoxContainer/HFlowContainer/Label_restart, Label_back)
└─ Panel_Pause (dimmer) / CenterContainer / PauseCard / VBoxContainer: Header/Label_PauseTitle, Label_PauseMission, MarginContainer/VBoxContainer/Button_Resume, Button_Restart, Button_Back
```
Game exports: `war_scene`, `result_panel` (Panel_result), `result_label` (Panel_result/VBoxContainer/RichTextLabel).

### `scenes/ZGame/WarScene.tscn` — root `WarScene` (Node2D, `Scripts/War/war_scene.gd`)
```
WarScene  (exports war_ground, sector)
└─ SubViewportContainer (1920x836) / SubViewport (audio_listener_enable_2d)
     ├─ Background (TileMapLayer)  ← grid used for placement (grid_layer)
     ├─ Path (TileMapLayer)        ← road tiles (path_layer)
     └─ WarGround (TileMapLayer, Scripts/War/war_ground.gd)
          └─ Area2D_sector (Area2D, Scripts/War/sector.gd, position (1820,0), layer 2, ProgressBar child)
```
At runtime WarScene also adds `EnemyStateValidationTimer`, `WaveDirector` (child of WarScene) and `DefenderDebugOverlay` (child of the battlefield SubViewport, toggled with **F3**).
Old `WarGround` overrides `soldier_with_rocket_count = 10`, `tank_infantry_fighting_vehicle_count = 5` are now **unused** (legacy streams are off).

### `scenes/GameLevels/GameLevels.tscn` — mission select, script `Scripts/game_levels.gd`
`CommonBgTiles` (scenes/UI/CommonBGTiles.tscn), `Panel` (dark overlay) / `MarginContainer/VBoxContainer`:
`HBoxContainer` (`Panel_Menu` "‹ MENU", title RichTextLabel, "SELECT MISSION"), `ScrollContainer_Stages/HBoxContainer2` (stage cards),
`Panel` (amber top border) / `VBoxContainer` (`Label_Stage_1_Statge_name`, `Label_Stage_1_status`, `ScrollContainer_SubLevels/HBoxContainer`) and `Panel_Go_btn` ("GO").
Design-time example cards/tiles are removed at runtime and rebuilt from JSON.
- `scenes/GameLevels/ItemStageOrLevel.tscn` (Panel, `Scripts/GameLevels/item_stage_or_level.gd`): `TextureRect` gradient, `Panel_Inner_border`, `Label` ("STAGE 01"), `Sprite2D` (emblem, SG_base.png placeholder), `Label2` (name), `ProgressBar` (hidden, replaced by segments), `Label3` (footer).
- `scenes/GameLevels/ItemSubLevel.tscn` (Panel, `Scripts/GameLevels/item_sub_level.gd`): `Panel_SubLevel_1` (gradient) / `VBoxContainer` / `Label` (status), `Label2` (number "1-1"), `Panel` / `Label3` (hidden track), `Label_Stars` (hidden; replaced by star icons).

### `scenes/Game Admin Panel/GameAdminPanel.tscn` — `Scripts/Game Admin Panel/game_admin_panel.gd`
Read-only view of the JSON's Defenders, enemies, Levels and SubLevels. `UI/Panel/MarginContainer` (full-rect) / `VBoxContainer`: header `HBoxContainer2` (`Panel_Menu` "‹ MENU" → SceneManager back, LandingPage fallback; `Label_title` "Stages and Levels"; tab group `Panel/Panel_Defender`, `Panel_Enemy`, `Panel_levels`: the clicked tab is active (bg #e89a09, border 0 / #cccccc; others bg #1c170a, border 2 / #778c8f92, all exported) and shows only its page `VBoxContainer_defenders` / `VBoxContainer_enemy` / `VBoxContainer_levels`, default_tab Panel_Defender; Defender / Enemy pages: one `DefenderItem.tscn` card (`Scripts/Game Admin Panel/defender_item.gd`, Node2D root in a holder Control as tall as the card) per JSON `Defenders` / `enemies` entry: Rank, Health, creationTime, CreationHealth, firingDamage, minimum-/maximum-firing-range, target, Description, WeaponName, imageName; bars max 10 / 1000 / 10 / 10 / 50 / 500 / 1000, target bar air/ground 50, both 100) and `ScrollContainer/VBoxContainer` (pages, found by name; levels page `VBoxContainer_levels`: one `StageItem.tscn` card (`Scripts/Game Admin Panel/stage_item.gd`) per JSON `Levels` entry in `HBoxContainer_stages`: LevelName → `Label_titile`, levelIcon → `TextureRect_image` from `res://assets/Icons-stages/`; clicking a stage zooms it (PanelContainer 1.08 pulse, exported) and selects it (3 px #e89a09 border, exported; first at start) and lists its `SubLevel` entries as `LevelsItem.tscn` FoldableContainers (`Scripts/Game Admin Panel/levels_item.gd`: title "Level N", StartingBudget → `LabelStartingBudget`, totalEneny → `LabelNumberOfEnemy`; one copy of the designed wave block in `VBoxContainer_wave` per `Waves` entry: WaveName → `Label_wave_name`, numberOfEnemy → `Label_numberOfEnemy`; each wave's `Enemy` entries that have an `EnemiesId` become `EnemyItem.tscn` cards (`enemy_item.gd`) in its `HFlowContainer`, filled from the matching `enemies` entry: WeaponName → `LabelName`, target → `LabelTarget`, Rank → `LabelRank`, CreationHealth → `LabelCreationTime`, firingDamage → `LabelFiringdamage`, imageName → icon, wave Count → Count box (entries without an id are skipped)) in the second `VBoxContainer_levels`, inside the scroll area; the Levels tab toggles both `VBoxContainer_levels` nodes; the page scroll is the ScrollContainer around `VBoxContainer_defenders`). **Not reachable from the menus** (run the scene directly).

### Defenders / enemies / projectiles
- `scenes/Defenders/Tower/MG/MG.tscn`, `.../ShortGun/SGun.tscn`, `.../Rocket Launcher/RocketLauncher.tscn`, `.../Rocket Launcher Mk II/RocketLauncherMk2.tscn` (folder name has spaces), `scenes/Defenders/MineAndTrap/Mine/Mine.tscn`
- `scenes/Enemy/Soldier/Soldier.tscn`, `scenes/Enemy/SoldierWithRocket/SoldierWithRocket.tscn`, `scenes/Enemy/Tank-InfantryFightingVehicle/TankInfantryFightingVehicle.tscn`, `scenes/Enemy/Para Tank/ParaTank.tscn` (folder name has a space), `scenes/Enemy/Tank-Heavy/TankHeavyVehicle.tscn`, `scenes/Enemy/HowitzerGunTanker/HowitzerGunTanker.tscn`, `scenes/Enemy/Wheeled Howitzer Gun tanker/WheeledHowitzer.tscn` (folder name has spaces; keep it exactly)
- Icons-weapons: `assets/Icons-weapons/<SceneName>.png`, 256x256 transparent, art fitted to 248 px and centred (e.g. `HowitzerGunTanker.png`, `WheeledHowitzer.png`, `ParaTank.png`, `LaserDefenseTower.png`, `RocketLauncherMk2.png`, `SandBagWall.png` (barricade frame 0, horizontal), `MLRStruck.png` (chassis frame 7 + launcher + 12 rockets), built from frame 0 of the hull sheet + frame 1 of the gun sheet + the RWS, or hull frame 0 + turret for `ParaTank.png`, or base frame 2 + gun frame 7 (gun centre on base point (100, 104)) for `LaserDefenseTower.png`, or base + launcher frame 3 + three rocket_mk2 sprites (in-game relative size) above the fired tubes for `RocketLauncherMk2.png`, by a throwaway headless script); referenced by `imageName` in GameLevels.json
- Projectiles: `scenes/Defenders/Tower/MG/mg_bullet.tscn`, `scenes/Enemy/Soldier/rifle_bullet.tscn`, `scenes/Enemy/Tank-InfantryFightingVehicle/tank_shell.tscn` (all `mg_bullet.gd`); `scenes/Defenders/Tower/Rocket Launcher/rocket.tscn`, `scenes/Enemy/SoldierWithRocket/rpg_rocket.tscn` (both `rocket.gd`)
- UI: `scenes/UI/weapon_menu_item.tscn`, `scenes/UI/CommonBGTiles.tscn`

## 3. Important GDScript files

| File | Responsibility |
|---|---|
| `Scripts/global_scene_manager.gd` | Autoload **SceneManager**: `change_scene()`, `go_back()`, `restart_current_scene()`, `can_go_back()`, `scene_history`, `is_transitioning`; fade overlay (CanvasLayer 128); `process_mode = ALWAYS`; unpauses tree on every scene change; fade-in waits for heavy first frames. Signal `scene_changed`. |
| `Scripts/Data/game_level_data.gd` | `class_name GameLevelData` — JSON load/parse/validate/normalise; `get_shared()`; static `active_level_id/active_sub_level_id`; `select_first_sub_level()`, `resolve_active_sub_level()`, `get_active_sub_level()`; `ENEMY_SCENE_PATHS` map; progress helpers. |
| `Scripts/War/war_scene.gd` | Level state: live-enemy scan (authority), `evaluate_game_end()`, `trigger_victory()/trigger_defeat()`, `GameResult {NONE,VICTORY,DEFEAT}`, owns `wave_director`, `load_selected_sublevel()`. Signals `enemy_count_changed`, `game_finished(won)`. |
| `Scripts/War/wave_director.gd` | Wave runner (new 10-06): per-wave queue/timers/tracking, 60 s limit, `WaveState`. |
| `Scripts/War/war_ground.gd` | Battlefield TileMapLayer: spawn positions (`_get_enemy_spawn_position`, `_visible_rows`, `spawn_clearance` 72 px), `spawn_wave_enemy(scene)`, `get_battlefield_rect()`, legacy random streams (`auto_start_streams = false`). Signal `enemy_spawned(enemy, planned)`. |
| `Scripts/War/sector.gd` | HQ `Area2D_sector`: `sector_damage` / `sector_max_damage` (100), ProgressBar = damage %, group `defender`, `get_aim_point_for()`. Signals `sector_damaged`, `sector_destroyed`. |
| `Scripts/Game/game.gd` (enemy bars) | Static `ProgressBar_Enemy` / `ProgressBar_DeathCount` in game.tscn; `update_enemy_progress_bars()` sets only `.value`: added / SubLevel `totalEneny` and dead / `totalEneny` (whole SubLevel, never reset between waves). Counts: `WaveDirector.total_enemy / added_enemy_count / dead_enemy_count`, signals `sublevel_started`, `enemy_added`, `enemy_died`. Wave labels (`HBoxContainer_progressBar`: Label_EarlyWave, Label_MidWave, LabelLateWave, LabelBossWave; text as designed) are sized once by `_layout_wave_segments()`: the container's designed width (offsets, 1000 px) = 100% = `totalEneny`, label i = width × wave i `numberOfEnemy` / `totalEneny` (the waves' sum if larger, with a warning), clip_text on, rounding leftover to the last label so the shares add up to the full width, then every label minus 2 px (`WAVE_LABEL_BORDER_WIDTH`, its border). |
| `Scripts/Game/game.gd` | Shows `Panel_result` (BBCode `VICTORY_TEXT` / `DEFEAT_TEXT`, result sound), pause menu (`pause_game/resume_game/restart_game/navigate_back`), `level_config` (resolved mission, informational). |
| `Scripts/game_levels.gd` | Mission select page: builds cards/tiles, progression states, selection, GO (`start_game()` → `GameLevelData.set_active_sub_level` → `SceneManager.change_scene(game)`), Panel_Menu back. |
| `Scripts/GameLevels/item_stage_or_level.gd` | Stage card: `set_stage()`, `set_state(State {COMPLETED,CURRENT,LOCKED})`, `set_selected()`, segments, badge, connector, pointer, glow, `deny()`. |
| `Scripts/GameLevels/item_sub_level.gd` | Tile: `set_sub_level()`, `set_state(State {CLEARED,NEXT,SEALED,BOSS,INVALID})`, stars, lock, glow, `get_sub_level_id()`. |
| `Scripts/GameLevels/level_icon.gd` | Star/lock/check icon (loaded via `preload`, **no class_name**); uses art from `res://assets/ui/levels/` if present, else vector placeholder. |
| `Scripts/landing_page.gd` | Menu labels → SceneManager; New Game calls `GameLevelData.select_first_sub_level()`. |
| `Scripts/Defenders/Tower/turret.gd` | Shared defender base (MG/SG/RocketLauncher extend it by path). |
| `Scripts/Defenders/Tower/MG/mg.gd`, `ShortGun/sg.gd`, `Rocket Launcher/rocket_launcher.gd` | Defender variants. |
| `Scripts/Defenders/MineAndTrap/SandBagWall/sand_bag_wall.gd` (`SandBagWall.tscn`) | Two-tile sand bag barricade (DefenderId 121): blocks ground vehicles until destroyed, soldiers jump round it (see 10d2). |
| `Scripts/Defenders/MLRStruck/mlr_struck.gd` (`MLRStruck.tscn`) + `mlrs_missile.gd` | Two-tile MLRS truck (DefenderId 122): AntiAirDefenceSystem cycle with 12 rockets, set-up animation first, curved missiles with contrails, one-by-one reload, idle sweep (see 10d3). |
| `Scripts/Defenders/Tower/Rocket Launcher Mk II/rocket_launcher_mk2.gd` (`RocketLauncherMk2.tscn`; `@tool`, extends `rocket_launcher.gd` by path) | Rocket Launcher Mk II (DefenderId 120, rank 5.5, `data/weapons/rocket_launcher_mk2.tres`): RocketLauncher's placement, detection, 200-600 px window, target choice/leading, 360° turning, health, enemy-only damage and destruction; firing ported from `rocket_launch_truck.gd` as a salvo: `SalvoState` READY (launcher frame 0) → FIRING (one rocket per `launch_interval` 0.12 s from `Sprite2D_Launcher/Tubes/Tube_01..12` in name order, first at once; frame = rockets fired; rocket.tscn via `launch_with_texture(rocket_mk2.png, salvo_rocket_sprite_scale 0.12)`, `salvo_rocket_damage` 20 + splash `salvo_blast_radius` 30 / `salvo_blast_damage` 6, `spread_degrees_salvo` 5, shooter_group defender / target_group player, flash + puff per tube, `recoil_amount` 1 kick per rocket; a lost target doesn't stop the salvo, the rest follow the last aim) → RELOADING (frame 12 → 0 over `reload_time` 4 s) → READY. Overrides `_initialize_launcher`, `_can_fire`, `_update_firing`, `_fire`, `_play_massive_explosion`, `_stop_launcher_systems`; rocket_one/rocket_two/rocket_reload_time/firing_cooldown/rocket_damage/rocket_flight_texture are hidden. Signals `salvo_started`, `salvo_finished`. SuicideLightDrone lists it in `target_scenes`. |
| `Scripts/Defenders/MineAndTrap/Mine/mine.gd` | Proximity mine. |
| `Scripts/Defenders/Tower/AntiAirDefenceSystem/anti_air_defence_system.gd` | Heavy anti-air defender (extends `anti_air_craft_missile.gd`). Targets aircraft AND enemy missiles (`air_enemy_projectile` group, physics layer 5 "air_projectiles", set by `missile.gd mark_as_air_threat()` which HelicopterMissileLauncher calls; `missile.gd take_damage()` = shot down, no damage to its target). Priority: enemy missiles (closest to their target) then aircraft (closest), `prioritize_enemy_missiles`. Locks up to `max_locked_targets`, one per loaded slot, skipping targets that already have an interceptor in flight (unless `allow_multiple_missiles_per_target`); loaded slots `Sprite2D_missile_1..4` fire in order every `missile_launch_interval` (`InterceptorMissile.tscn` = inherited `AAMissile.tscn`, mask layers 3+5, art `sam_missile.png`). When all four are empty `Missile_Activation` plays on `AnimationPlayer_Reload` and its length is the reload (`get_reload_time()`); `Active_Launch` on `AnimationPlayer_Launcher` while engaged. In the weapon menu (`data/weapons/anti_air_defence_system.tres`). |
| `Scripts/Defenders/Tower/AntiAirCraftMissile/anti_air_craft_missile.gd` | AA missile launcher (extends `anti_air_craft_gun.gd`: air-only detection, ranges, turning of `Sprite2D_LaunchPad`, health). States IDLE/AIMING/LAUNCHING/RELOADING: aimed within `aim_radius` + inside `attack_range` → `missile_launch_delay` (LaunchMissile on `AnimationPlayer_LaunchPad`) → `Sprite2D_missile_1` + `_2` fire in the same frame (`AAMissile.tscn` = inherited `Missile.tscn`, defender-owned, mask = air layer, flight art `scud_missile.png`, ±`missile_launch_spread`) → `missile_reload_time`. `max_targets` 2 splits the pair across two aircraft. In the weapon menu (`data/weapons/anti_aircraft_missile.tres`). Note: a child `_init` must call `super()` to run the AA gun `_init` (sets Air). |
| `Scripts/Defenders/Tower/AntiAirCraftGun/anti_air_craft_gun.gd` | Anti-aircraft gun (extends `mg.gd`), placed on WarGround via the weapon menu (`data/weapons/anti_aircraft_gun.tres`). `target_domains = Air`; DetectionArea mask = layer 3 (aircraft hurtboxes, mapped to their aircraft); fires `mg_bullet.tscn` with mask = layer 3; fires only inside `attack_range`; shots alternate `Sprite2D_recoil` / `_recoil_2` (own FiringPoint + MuzzleFlash + slide-back tween). Inspector: detection_range, aiming_speed, damage, fire_rate, bullet_speed, attack_range, recoil_duration, recoil_delay, barrel_recoil_distance (drive MG's hidden properties). `Scripts/War/hurtbox.gd` passes hurtbox hits to the parent unit (HelicopterGunship Hurtbox); the helicopter exposes `velocity` for lead aiming. |
| `Scripts/Enemy/Helicopter Missile launcher/helicopter_missile_launcher.gd` (+ `missile.gd`, `lock_reticle.gd`) | Air enemy extending `helicopter_gunship.gd` (flight/health/death/air layer reused; overrides targeting via the gunship hooks `_flight_focus()` / `_turn_rate()`). Salvo cycle SEARCHING → PREPARING → LAUNCHING → RELOADING: locks the closest defenders in `attack_range` + forward cone (up to `max_locked_targets`, one `LockReticle.tscn` each), fires `Sprite2D_missile_1..4` in order every `missile_launch_interval`, missile i → target i (`allow_multiple_missiles_per_target`), then `salvo_reload_time`. `Missile.tscn` (from `rpg_rocket.tscn`, `missile.gd` extends `rocket.gd`): outward launch angle, accelerates, curved homing (turn rate grows), detonates only on its own target, self-destructs when the target is gone; smoke trail + flame. JSON name `HelicopterMissileLauncher.tscn`; a test instance is placed under WarSky. |
| `Scripts/Enemy/JetBomber/jet_bomber.gd` (+ `bomb.gd`, `Bomb.tscn`) | Air enemy extending `helicopter_gunship.gd` like JetFighter (constant `flying_speed` 170, straight, no steering). Small DetectionArea (`detection_range` 150) placed ahead under the flight path where bombs land; locks a defender (anti-air first, `target_priority`) within `bomb_attack_radius` of the bomber's landing track; drops `Sprite2D_Bomb_1..4` in order every `bomb_drop_interval` (or Simultaneous), then `bomb_reload_time`. `Bomb.tscn`: top-down fall (height from `bomb_release_height` with `bomb_fall_speed` + `bomb_gravity`, keeps `bomb_inherit_velocity` of the bomber speed, shrinks, shadow closes in), then the rocket explosion effects scaled to `bomb_blast_radius` and `take_damage(bomb_damage)` on every defender (layer 2, group defender) in the radius. JSON name `JetBomber.tscn`; a test instance is placed under WarSky. |
| `Scripts/Enemy/Drones/drone_with_gun.gd` (`scenes/Enemy/Drones/DroneWithGun.tscn`) | Air enemy extending `helicopter_gunship.gd` (WarSky, `player` + `air_enemy`, air-layer Hurtbox, health/ProgressBar, explosion), fighting with Soldier rules (closest detected defender, `rifle_bullet.tscn`, ~2 shots/s, 9 dmg). Fixed gun: `Sprite2D_gun` is never rotated by code; the whole body turns at `drone_aiming_speed` and flies the way it faces; bullets leave `Sprite2D_gun/Muzzle` along the barrel, only within `firing_range` and `aiming_angle_tolerance`. Closer than `min_attack_distance` it breaks off and comes back for another pass. Hover bob (`hover_bob_pixels`, `hover_frequency`) + propeller frames (`Flying`). JSON name `DroneWithGun.tscn`; a test instance is under WarSky. |
| `Scripts/Enemy/Drones/drone_with_rockets.gd` (`DroneWithRockets.tscn`) | Extends `drone_with_gun.gd` (same flight, body aiming, targeting, attack passes, health/death, WarSky); weapon = SoldierWithRocket's `rpg_rocket.tscn` (`rocket.gd`): speed 300, damage 30, lifetime 3 s, range `firing_range` + 400. Fixed pylons `Sprite2D_rocket_1/2` (never rotated) fire alternately every `rocket_fire_interval` (2 s), launched along the drone's nose with the pylon's look (`scud_missile.png` in flight), then home (`rocket_turn_speed`). Splash via `rocket.gd` `blast_radius`/`blast_damage` (`rocket_blast_radius` 60, `rocket_explosion_damage` 15). `rocket.gd` gained optional `thrust_acceleration`/`top_speed`/`blast_radius`/`blast_damage`, all off by default. JSON name `DroneWithRockets.tscn`; a test instance is under WarSky. |
| `Scripts/Defenders/Tower/DroneCatcher/drone_catcher.gd` (`DronCatcher.tscn`) + `catcher_net.gd` (`CatcherNet.tscn`) | Ground defender extending `anti_air_craft_gun.gd` (air-layer detection, MG aiming/health/ProgressBar; MG values: 320 px detection/attack, 220°/s, 6°; `fire_rate` 0.8). Targets only the `catchable_drone` group (both drone scripts join it). Instead of bullets it fires a net from `Sprite2D_gun/NetLaunchPoint` at one drone (one net per drone, `claim_capture`); the net grows (`net_start_scale` → `net_flight_scale`), within `capture_radius` calls `begin_capture()` (drone `_neutralize()`: out of play, `enemy_destroyed` once), attaches to the drone, opens to `net_catch_scale`, pulls it down to its shadow over `descent_duration`, then a small `CaptureBlast.tscn` (the rocket impact's fireball/sparks/ring/flash, short smoke; `capture_blast_scale` 0.55) goes off where it lands and `finish_capture()` crumples the drone away in 0.2 s (drones shot down normally keep the gunship crash). `Active_gun` loops while there is a target. Catalog `drone_catcher.tres`; JSON Defenders 108 (disabled by default). Gunship `_die()` is split into `_neutralize()` + explosion (behaviour unchanged). |
| `Scripts/Enemy/JetFighter/jet_fighter.gd` | Air enemy extending `helicopter_gunship.gd` (overrides `_find_body_sprite()` → `Sprite2D_jet`). Constant `flying_speed` (230), near-straight course, never steers to targets. Targets only anti-air defenders (`target_domains` has Air) and the sector (has `sector_destroyed`), between `min_attack_range` (140) and `max_attack_range` (480) inside the forward cone; `target_priority` AIR_DEFENCE_FIRST / SECTOR_FIRST / CLOSEST_FIRST. Fires `Missile.tscn` with `missile_flight.png` (sized like the wing missile) from `Sprite2D_Missile_1..4`, marked as air threats; `missile_fire_mode` Simultaneous / Sequential (`missile_launch_interval`; one missile per new target, extras only when nothing else is coming up); `missile_reload_time` (9 s) after all four. JSON name `JetFighter.tscn`; a test instance is placed under WarSky. |
| `Scripts/Enemy/Helicopter Gunship/helicopter_gunship.gd` | Air enemy in WarScene/WarSky (groups `player` + `air_enemy`, hurtbox on physics layer 3 "air_enemies" which no current defender scans). Always flies (FLYING/AIMING/ATTACKING), forward-cone targets defenders + sector via DetectionArea (mask 2), slows to `attack_flying_speed`, guns 1→2→3 fire `rifle_bullet.tscn`, wraps at the screen edge. Wave name `HelicopterGunship.tscn` → `WarGround.spawn_wave_enemy` puts it in `war_sky`; WarScene counts WarSky enemies. `turret.gd` `target_domains` (Ground/Air, default Ground) for future air defence. A test instance is placed under WarSky in WarScene.tscn (blocks victory: nothing can shoot it down yet). |
| `Scripts/Defenders/Tower/LaserGun/laser_gun.gd`, `laser_beam.gd` | LaserGun (extends `mg.gd`: same detection/target/aim) with a continuous beam (`Laser.tscn`) instead of bullets; states IDLE/AIMING/FIRING drive `Idle`/`ActiveBase` (AnimationPlayer) and `idle_gun`/`ActiveGun` (AnimationPlayer_Gun); damage_per_second in 0.1 s ticks. Inspector aiming: `aiming_speed` (°/s, default 180), `firing_angle_threshold` (5°), `target_switch_delay` (0.1 s) drive MG's `rotation_speed_degrees` / `max_aim_error_degrees` (hidden on LaserGun). In the weapon menu (`data/weapons/laser_gun.tres`). |
| `Scripts/Defenders/Tower/Laser defense tower/laser_defense_tower.gd` (`LaserDefenseTower.tscn`, folder name has spaces; `@tool`, extends `laser_gun.gd` by path) | Laser-locked rail tower (DefenderId 119, rank 4.5, `data/weapons/laser_defense_tower.tres`): LaserGun's targeting, turning, health and stats, but `_update_firing` is replaced by a rail cycle `RailState` IDLE / AIMING (red targeting laser = `Laser.tscn` restyled red, no damage, drawn from the muzzle along the barrel out to the target; gun anim `aim_gun` frames 0-2) → locked for `lock_time` 0.6 s → CHARGING (laser off, gun anim `rail_fire` frames 3-6) → shot at `rail_discharge_time` 0.4 s (kick frame 7): blue `RailgunEffects.play_laser` + discharge burst, `rail_damage` 45 at once, `fire_sound_effect` cannon_fire → COOLDOWN `rail_cooldown` 0.4 s (vent frames 8-9) → AIMING. Signals `rail_state_changed`, `rail_fired`; `laser_state` still IDLE/AIMING/FIRING. LaserGun's damage_per_second / damage_tick / target_switch_delay / firing_aim_tolerance_degrees are hidden (unused). Targets: `target_domains = Ground + Air`, DetectionArea mask = layers 1 + 3 (ground bodies via `body_entered`, aircraft hurtboxes via `area_entered` mapped to their `air_enemy` parent). Every ground enemy is valid; an aircraft only if its scene file is in `allowed_target_scenes` (DroneWithGun, DroneWithRockets, HelicopterGunship, SuicideHeavyDrone, SuicideLightDrone); closest first. Ground target: laser and shot end on the first enemy body on `beam_collision_mask` (1); aircraft: straight to it, over ground units. Jets/bombers attack it as an anti-air defender; SuicideLightDrone lists it in `target_scenes`. |
| `Scripts/Enemy/Soldier/Soldier.gd`, `SoldierWithRocket/soldier_with_rocket.gd` (extends Soldier by path) | Infantry. |
| `Scripts/Enemy/Tank-InfantryFightingVehicle/tank_infantry_fighting_vehicle.gd`, `Tank-Heavy/tank_heavy_vehicle.gd` (extends IFV by path) | Vehicles. |
| `Scripts/Enemy/Para Tank/para_tank.gd` (extends `tank_infantry_fighting_vehicle.gd` by path) | Para Tank (EnemiesId 222, rank 3): air-droppable light tank; no code of its own, same behaviour and values as the IFV. Only the art and offsets differ in `ParaTank.tscn` (8-frame hull, turret pivot on its ring via `Sprite2D_Gun.offset` (0, -65), FiringPoint (0, -178) at the muzzle tip, capsule 33/86) plus `hull_front_offset = 46` (the script places `ObstacleCast` from it, so the scene position alone is overwritten). Also in the heavy-lift tiltrotor's `VEHICLE_SCENES` (one of 6 random cargo vehicles). |
| `Scripts/Enemy/HowitzerGunTanker/howitzer_gun_tanker.gd` (extends `tank_heavy_vehicle.gd` by path) | Howitzer (EnemiesId 220, rank 4): heavy-tank behaviour and stats; no barrel node (`_find_barrel` returns null), recoil = gun sheet "fire" (`AnimationPlayer_Gun`) + hull "fire_rock", big gun engages only between `gun_min_range` (150 px, sector exempt) and `firing_range` (450 px); `Sprite2D_RWS` is a small close-range gun of its own: sweeps while idle, shoots defenders inside `RWSDetectionArea` (`rws_firing_radius` 110 px, blocking defender from `ObstacleCast` first, never the sector) with `rifle_bullet.tscn` at `rws_damage` 2 every `rws_fire_interval` 0.25 s, moving or standing. |
| `Scripts/Enemy/Wheeled Howitzer Gun tanker/wheeled_howitzer.gd` (extends `howitzer_gun_tanker.gd` by path) | Wheeled Howitzer (EnemiesId 221, rank 4): 8x8 wheeled version of the Howitzer; no code of its own. Same behaviour and values (big gun 150-450 px, RWS small gun); only the art, sprite offsets (gun pivot (0, 17), FiringPoint (0, -362) at the barrel tip, RWS centred, RWSFiringPoint (0, -84)) and a faster tyre-roll `run` (0.3 s) differ, all in `WheeledHowitzer.tscn`. |
| `Scripts/Weapons/weapon_placement_manager.gd` | Drag & drop placement, tile highlight, validation rules, menu card lifecycle. The menu (HBoxContainer_wepons, `weapon_menu_item.tscn` cards) lists GameLevels.json `Defenders` entries with `isEnabled` and `isSelected` both true (real booleans), in JSON order, labelled with `WeaponName`; `SceneName` picks the catalog WeaponData whose `weapon_scene` file name matches (`GameManager.get_defenders()`). Each card's preparation time is the entry's `creationTime` (seconds, 0 = ready at once) passed to `WeaponMenuItem.setup()`; the card's `creation_time` is a runtime value (not exported), defender scenes and WeaponData have no ready-time setting. Missing/invalid `creationTime` → warning naming the defender, card keeps its 5 s fallback. |
| `Scripts/Weapons/weapon_menu_item.gd`, `weapon_data.gd`, `weapon_catalog.gd`, `weapon_placement_rules.gd`, `weapon_visuals.gd`, `tile_highlight.gd`, `Scripts/UI/progress_border.gd` | Weapon menu system. |
| `Scripts/Audio/battle_audio.gd`, `audio_pool.gd`, `sound_effect.gd` | `BattleAudio.play(effect, context, pos, vol)`; one pool of 32 AudioStreamPlayer2D per viewport. |
| `Scripts/Game Admin Panel/game_admin_panel.gd` | JSON admin view. |
| `Scripts/Debug/defender_debug_overlay.gd` | F3 overlay (defender ranges/targets/shots). |
| `Scripts/Platform/web_quality.gd` | Autoload **WebQuality** (reduces particle amounts on web). |
| `addons/finalwar_web_export/*` | Editor plugin: Web export textures → lossy WebP (≤4096, size_override), WAV → QOA. |

## 4. Autoloads / global managers (`project.godot [autoload]`)
- `WebQuality` → `res://Scripts/Platform/web_quality.gd`
- `SceneManager` → `res://Scripts/global_scene_manager.gd`
- `GameManager` → `res://Scripts/Managers/GameManager.gd` (level completion: `complete_level()`, `is_level_completed()`, `get_level_data()`, `reload_level_data()`, `save_level_data()`; signals `level_completion_changed`, `level_data_reloaded`). Editor runs: reads and writes `res://GameLevels.json` only (your edits always show; wins are written into it). Exported builds: loads res:// and overlays `IsCompleted = true` and Defenders `isEnabled = true` (by `DefenderId`) from `user://GameLevels.json` (res:// is read-only there). Result goes to `GameLevelData.set_shared()`. `complete_level()` also unlocks the sub-level's `UnlockDefenderId` (only that defender's `isEnabled` → true; null/missing = none; `isSelected` never touched) in the same save, signal `defender_unlocked`; `get_defenders()` returns the `Defenders` array.
- Not an autoload but global: `GameLevelData` (`class_name`, static `_shared`, `active_level_id`, `active_sub_level_id` survive scene changes).
- `BattleAudio` is a static-function class (class_name), not an autoload.

## 5. GameLevels.json — structure and id handling
File: **`res://GameLevels.json`** (project root, not `data/`). Included in exports via `include_filter="*.json"` in `export_presets.cfg`.
```
{ "Levels": [ { "LevelId": 1000, "LevelName": "BOOT CAMP",
    "SubLevel": [ { "SublevelId": 1001, "IsCompleted": true, "Starts": 3, "totalEneny": 100,
        "Waves": [ { "WaveName": "Early Wave", "numberOfEnemy": 40,
            "Enemy": [ { "Name": "Soldier.tscn", "Count": 40 } ] }, … 4 waves … ] } ] } ] }
```
- Current content: 6 levels — 1000 BOOT CAMP (8 sub-levels 1001–1008), 2000 DUSTLINE, 3000 IRONWOOD, 4000 FROSTPASS, 5000 LAST STAND, 6000 BOSS (4 each); every sub-level has 4 waves (Early, Mid, Late, BOSS Wave).
- Key names live only as constants `KEY_*` in `game_level_data.gd`. Legacy keys (`Wavs`, `WeponName`, `WeponCount`) were renamed in the file on 10-06 and are **not accepted** anymore.
- Normalised data: level `{id, name, sub_levels, valid, extra, raw}`; sub-level `{id, level_id, total_enemies, is_completed, stars, waves, valid, extra, raw}`; wave `{name, number_of_enemies, units, extra, raw}`; unit `{scene, scene_path, count, extra, raw}`.
- Validation: `errors` (file unusable), `validation_errors` (item marked `valid=false`, message names "Stage N (LevelId X), Sub Level M (SublevelId Y)…"), `warnings` (summarised in one debugger line).
- **Known data issue**: every sub-level's waves sum to 130 enemies but `totalEneny` is 100 (116 warnings). Spawning follows the waves (130).
- Selected mission: `GameLevelData.set_active_sub_level(level_id, sub_level_id)` (GameLevels GO); `select_first_sub_level()` (Landing New Game; also the fallback when nothing is selected); `resolve_active_sub_level()` → `{ok, level, sub_level}` / `{ok:false, error}`. Restart keeps the selection.

## 6. WarScene architecture (`Scripts/War/war_scene.gd`)
- `_ready()`: finds `war_ground`, `sector`; creates `EnemyStateValidationTimer` (0.3 s) and `WaveDirector`; `start_level()`; BattleAudio pool; F3 overlay.
- `start_level()` → `load_selected_sublevel()` (configures director from `GameLevelData.resolve_active_sub_level()`; invalid → `victory_possible = false` + `push_error`) → `wave_director.begin.call_deferred()`.
- State vars: `planned_enemy_count`, `pending_enemy_spawn_count` (from director), `active_enemy_count` (cached live scan), `remaining_enemy_count`, `total_enemy_count`, `game_result`, `game_winning`, `game_over`, `victory_possible`, `debug_enemy_count` (export).
- Enemy tracking: `_watch_enemy()` connects `enemy_destroyed` (one-shot) and `tree_exited` (bound instance id); both call `wave_director.on_enemy_destroyed(id)` and `_queue_evaluation()`.
- `get_live_enemies()` = recursive scan of WarGround for group `player` nodes that are alive (`is_alive()`), not queued for deletion — **the authority** for "enemies remaining".
- `_recover_lost_enemies()`: live enemies far outside `war_ground.get_battlefield_rect()` are logged `[Enemy OUT OF BOUNDS]` and clamped back.
- `print_enemy_debug_state()` for diagnostics.

## 7. Tile-based battlefield
- 64×64 tiles. Painted area 30×14 tiles (1920×896 px) but only **y 0..832** is visible (battlefield SubViewport 1920×836 inside game's 832-px area). Row 13 (y 832–896) is hidden.
- `war_ground.gd::_visible_rows()` limits spawn rows to fully visible rows (0–12); `get_battlefield_rect()` = painted ∩ visible rows (enemies' wrap/clamp bounds).
- Placement uses `Background` as `grid_layer`, `Path` as `path_layer` (road tiles refused unless `WeaponPlacementRules.allow_on_path`, true only for Mine), occupancy dictionary, physics blocker check (mask 3), "outside the visible battlefield" rule.
- Collision layers: **1 = enemy bodies** (CharacterBody2D), **2 = defender hurtboxes / sector** (Area2D). Enemy projectiles mask 2, defender projectiles mask 1.

## 8. Enemy spawning architecture
- **Only source of enemies: WaveDirector** → `war_ground.spawn_wave_enemy(scene)` → `_get_enemy_spawn_position()` (X = 0, random visible row, ≥72 px from other enemies; returns null when crowded → retried) → `_spawn_enemy(scene, pos, planned=true)` (rotation `spawn_facing_degrees` 90 = facing right) → `enemy_spawned` signal.
- Scene resolution: `GameLevelData.ENEMY_SCENE_PATHS` (`Soldier.tscn`, `SoldierWithRocket.tscn`, `TankInfantryFightingVehicle.tscn`, `ParaTank.tscn`, `TankHeavyVehicle.tscn`, `HowitzerGunTanker.tscn`, `WheeledHowitzer.tscn`, …). Unknown names → validation error + `[Waves]` error, skipped.
- Legacy random streams (`ENEMY_TYPES`, `_stream_config`, `start_enemy_spawn`, `heavy_tank_spawn_*` exports…) still exist in `war_ground.gd` but are off (`auto_start_streams = false`).
- Enemy movement: walk along local −Y (`rotation` 90 → right); soldiers `MOTION_MODE_FLOATING` (set in code — grounded mode caused upward drift), wrap X at battlefield edge, clamp Y inside `_bounds` (`_keep_inside_battlefield()`); vehicles clamp too.

## 9. Wave and level logic (`Scripts/War/wave_director.gd`)
- `enum WaveState { NOT_STARTED, SPAWNING, WAITING_FOR_CLEAR, COMPLETED }`; exports `wave_duration` 60, `spawn_interval_min` 0.4, `spawn_interval_max` 1.6, `spawn_window` 0.75, `wave_gap` 2.0, `debug_waves`.
- `configure(ground, mission)` → `wave_stats[i] = {name, expected, spawned, alive{id:true}, destroyed, dropped}`; `begin()` → `start_wave(0)`.
- `start_wave(i)`: shuffled queue of exactly `Count` × each unit; wave Timer 60 s; spawn Timer (interval shortened so the queue fits in 75 % of the wave).
- Next wave when **all spawned AND all of the wave dead** (`complete_wave("cleared")`) or **timeout** (`complete_wave("time limit")`, unspawned remainder dropped, living enemies stay). Exactly-once guard via `wave_state`. Gap 2 s, then next wave. After last wave → `complete_sublevel()` → `finished = true`, `all_waves_completed`.
- `get_pending_count()` = current queue + expected of future waves; `get_total_count()`.
- Timers are children → pause with the tree; restart recreates everything.
- Logs: `[Waves] …` one line per wave start/end.

## 10. Tower / weapon architecture
- `Scripts/Defenders/Tower/turret.gd` (base, `@tool`): hooks `_bind_nodes`, `_configure_detection`, `_update_aim`, `_is_aimed`, `_find_target`, `_fire`, …; health/`take_damage`/`_destroy`; group `defender`; signals `fired`, `destroyed`, etc.; `_spawn_projectile` sets `damage`, `speed`, `shooter_group = "defender"`.
- MG (`mg.gd`): circular detection 320, lead aim. SG (`sg.gd`): ±60° arc polygon. RocketLauncher (`rocket_launcher.gd`): 360°, min/max range, two alternating rockets. Rocket Launcher Mk II (`rocket_launcher_mk2.gd`): same targeting, 12-rocket salvo + 4 s reload (launcher sheet frame = rockets fired).
- Mine (`mine.gd`, Node2D, group `defender`, no hurtbox → enemies can't see it): activation radius 1 tile, blast 1.6 tiles, damage 120→15 falloff by distance to body edge, one-shot, explosion sheet animation, frees itself.
- Weapon menu: `data/weapons/weapon_catalog.tres` → `mg.tres` (5 s default), `sg.tres` (8 s), `rocket_launcher.tres` (10 s), `mine.tres` (6 s, allow_on_path), … `laser_defense_tower.tres`, `rocket_launcher_mk2.tres`, `sand_bag_wall.tres`, `mlrs_truck.tres` (appended last; default rules like `laser_gun.tres` / `rocket_launcher.tres`). `WeaponMenuItem` states LOCKED/PREPARING/READY/SELECTED/PLACING; preparation restarts only after a successful placement.
- Placement adds the real defender as a **direct child of WarGround** (`defender_parent`).

## 10b. Combat balance (10-09)
- `Combat_Balance_Sheet.xlsx` (project root): Enemy/Defender Balance (final runtime values, measured effective DPS, threat/power index formulas), Combat Matchups (TTK formulas), Change Log (48 scene overrides + 7 `creationTime` values), Balance Guidelines, (DronCatcher ranked 2.2: fire_rate 0.4, 160 HP, 300 px, creationTime 4.5).
- Mandatory ranks — enemies: Soldier 1, DroneWithGun 1.5, SoldierWithRocket 2, DroneWithRockets 2.5, IFV 3, HelicopterGunship 3, TankHeavy 4, HelicopterMissileLauncher 4.5, JetFighter 5, JetBomber 5.5; defenders: Mine 1, SGun 2, DronCatcher 2.2, AA gun 3, MG 4, Laser 4.5, RocketLauncher 5, AA missile 5.5, ADS 6.
- All balance values are overrides on each unit scene's root (shared scripts unchanged) or `GameLevels.json` `creationTime` (ladder Mine 2 / SGun 4 / DronCatcher 4.5 / AA 5 / MG 6 / Laser 7 / RL 8 / AAM 9 / ADS 10 s).
- Originals: `balance_baseline/` (`.gdignore`d): baseline/final runtime values, original scenes, simulation results, GameLevels.json before the change.
- RocketLauncher's target search is throttled by the real clock (`Time.get_ticks_msec`): unthrottled headless simulations must set `target_search_interval = 0`.

## 10c. Defender budget (10-09)
- `WarScene.Total_destroyed_enemy_health` (runtime only; `start_level()` sets it to the sub-level's `StartingBudget` from GameLevels.json, else `default_starting_budget` 300): `_on_enemy_destroyed` adds the enemy's `max_health` once (captured drones too; enemies that just leave earn nothing). Methods `add_destroyed_enemy_health`, `can_afford_defender`, `try_claim_defender` (atomic check+deduct), `refund_defender`; signal `destroyed_enemy_health_changed`.
- Defender creation cost = its JSON `CreationHealth` (fallback: scene `max_health` x `WeaponPlacementManager.creation_health_multiplier` 2; eligibility, "Need N" and the claim all use `_creation_cost()`); base health (`WeaponData.get_health_cost()`; Mine: `max_health` 50 in mine.gd/Mine.tscn, used only as its cost — the mine still cannot be damaged).
- Unit stats come from GameLevels.json: `GameManager` listens to `SceneTree.node_added` and, for any node whose scene file name is a Defenders/enemies `SceneName`, calls `UnitStats.apply()` (`Scripts/Data/unit_stats.gd`) before its `_ready`: `Health` -> `max_health` (also the enemy kill reward), `firingDamage` / `minimum-firing-range` / `maximum-firing-range` -> the per-scene properties in `UnitStats.FIELDS`. `Rank` and `target` are not applied (no gameplay effect / targeting is coded per unit). New unit scenes need a `FIELDS` row.
- Menu: `WeaponPlacementManager` finds WarScene above the battlefield nodes, re-checks every card on budget change (`WeaponMenuItem.set_affordable`). Card state `WAITING` = not started, "Need N"; starts preparing (JSON `creationTime`) when affordable; running preparations continue if the budget drops; READY needs affordability to be picked. Cost deducted on pick, refunded on cancel; kept on successful placement.
- `GameLevels.json` SubLevel key `StartingBudget` (optional, number >= 0; all 36 sub-levels have 300; invalid → warning + default) → `GameLevelData` `sub.starting_budget` (-1 = not set).

## 10d. TankTrap (10-11)
- `scenes/Defenders/MineAndTrap/Tank Trap/TankTrap.tscn` + `Scripts/Defenders/MineAndTrap/TankTrap/tank_trap.gd`; catalog `data/weapons/tank_trap.tres` (allow_on_path); JSON DefenderId 109, creationTime 3, isEnabled false. Rank 1.5, max_health 600 → creation cost 1200.
- Like the Mine: area on no physics layer (mask 1) — not targetable, not a tank obstacle. Affects only `affected_enemy_types` (IFV, para tank, heavy, howitzer, wheeled howitzer; `heavy_enemy_types`: heavy, howitzer, wheeled howitzer) by scene file name: slow via the tank's `set_speed_modifier(trap id, mult)` (tank script keeps a per-source dictionary; strongest applies; `movement_speed` never changed), damage per second applied every `damage_tick` through `take_damage(…, trap)`, trap drain `trap_health_drain_per_second` × type multiplier. Normal: x0.5, 8/s, drain x1.0 (25/s); heavy: x0.6, 12/s, drain x1.6 (40/s). Destroyed at 0: releases all tanks, wreck fades. Moves itself to the first child of its parent so it draws under vehicles.

## 10d2. SandBagWall (2026-11)
- `scenes/Defenders/MineAndTrap/SandBagWall/SandBagWall.tscn` + `Scripts/Defenders/MineAndTrap/SandBagWall/sand_bag_wall.gd`; catalog `data/weapons/sand_bag_wall.tres` (footprint 1 x 2 tiles = across the route, allow_on_path; the only two-tile item); JSON DefenderId 121, creationTime 6; icon `assets/Icons-weapons/SandBagWall.png`. Root Area2D on layer 2 (mask 0, monitoring off), scale 0.3 (the art spans 2 tiles), rotation -90; groups `defender` + `ground_obstacle`; max_health 1000 (cost 2000).
- Vehicles: its hit box on layer 2 stops every ground vehicle's path check (IFV family, heavy, howitzers, APC, RailBotGun, BallisticMissiles: obstacle mask 3; RocketLaunchTruck: cast mask 1|2, stops only for `ground_obstacle` and never steers round one) and, as a defender, it is shot at. Each enemy vehicle whose `obstacle_cast` touches it also drains `blocked_vehicle_damage_per_second` (6/s) so non-shooters (BallisticMissiles) break through too. Only enemy damage counts (shooter_group "player" / enemy node).
- Soldiers (`Soldier.gd`, inherited by SoldierWithRocket): `_is_valid_target` skips `ground_obstacle` (never attacked); `_move_forward` stops at one `wall_lookahead` ahead and `_find_wall_bypass` picks the nearest row beside it clear of the wall (nearer wall edge first, up to `wall_bypass_max_rows` 2), jumping there through `_lane_target` with a sprite hop; if that tile (the stretch up to one tile past the wall, `_is_bypass_clear`: units layer 1 + defenders layer 2) is taken it waits and re-checks every `wall_check_interval`.
- Damage animations (damage taken %): from 20 % every 2 % a random `breaking_1`/`breaking_2` on `AnimationPlayer_breaking` (debris sprites rest on empty frame 7); 50 / 80 / 98 % → `breaking_1` / `breaking_2` / `breaking_3` on `AnimationPlayer_wall` (highest crossed). At 0: like the TankTrap — out of both groups, hit box off (vehicles drive on), collapse plays, tint, linger 1.4 s, fade 0.8 s, freed.

## 10d3. MLRS truck (2026-11)
- `scenes/Defenders/Multiple Launch Rocket System truck/MLRStruck.tscn` (+ `MLRSMissile.tscn`) and `Scripts/Defenders/MLRStruck/mlr_struck.gd` (`@tool`, extends `anti_air_defence_system.gd` by path) + `mlrs_missile.gd` (extends `missile.gd`); catalog `data/weapons/mlrs_truck.tres` (footprint 1 x 2, the truck stands across 2 tiles); JSON DefenderId 122 ("MLRS Truck", type Air, creationTime 18); icon `assets/Icons-weapons/MLRStruck.png`. Root Area2D on layer 2, rotation 90, scale 0.28; max_health 900 (cost 1800).
- Targets: `allowed_target_scenes` only (A10JetBomber, AirDropFlight, BallisticMissiles, HeavyLiftTiltrotor, JetBomber, JetFighter, StealthBomber); `target_domains` Ground + Air, DetectionArea mask = layers 1 + 3 (BallisticMissiles is a ground vehicle); enemy missiles in flight are never targeted. Detection 640 / attack 600 px.
- Set-up: `AnimationPlayer_truck` plays `InitialSetUp` at `setup_speed_scale` 0.5 when placed; `_physics_process` does nothing (no detection, aim or fire) until it finishes (`setup_done`).
- Firing (the defence system's cycle): locks up to `max_locked_targets` 4 (closest first), fires `Sprite2D_launch/Sprite2D_rocket_1..12` in order, one every `missile_launch_interval` 0.3 s, spread over the locked targets (`allow_multiple_missiles_per_target`). Each rocket leaves as an MLRSMissile (sam_missile.png, smoke + flame, damage 45) launched `missile_launch_spread` 30° off the launcher line on alternating sides; the missile adds its own side-swing (`curve_degrees` 35 fading over `curve_time` 0.9 s) and leaves a fading Line2D contrail. Reload: `reload_time` 6 s, rockets slide back into their tubes one by one (rocket_1 first); no launch until all are back. Idle: `Sprite2D_launch` sweeps ±`idle_sweep_degrees` 12 around its rest angle.
- Destruction: the turret's (as AntiAirDefenceSystem); the reload tween and truck animation stop.

## 10e. Screen fit — any aspect ratio (10-15)
- `project.godot` stays 1920x1080, `canvas_items` + aspect `expand`: other screen shapes get MORE canvas (iPhone ~2338x1080, iPad 1920x1440), so every screen is laid out to fill it.
- `Scripts/UI/screen_fit.gd` (`ScreenFit`: `visible_rect`, `design_offset`, `safe_margins` from `DisplayServer.get_display_safe_area()`), `Scripts/UI/centered_content.gd` (Node2D kept centred on the 1920x1080 design area), `Scripts/UI/common_bg_tiles.gd` (CommonBGTiles paints its background tile over the whole visible area).
- Menus (LandingPage, GameLevels, GameAdminPanel): background/decor under a centred `Content` Node2D; UI panels under a `UI` CanvasLayer with full-rect anchors (menu column = 1080 design band centred vertically; levels' sub-level row stretches, GO pinned right; side margins grow by the safe area).
- game.tscn: all screen Controls under a `Screen` CanvasLayer — TopMenu top-wide (64), battlefield container between bars (offset_top 64, offset_bottom -184), BottomMenu bottom-wide, pause X pinned top-right (+ safe area, `game.gd`), Panel_result / Panel_Pause full-rect. Node paths now start with `Screen/`.
- WarScene: the inner battlefield SubViewportContainer is kept at 1920x832 and centred in whatever space it gets (`war_scene.gd` `_fit_battlefield`, on `size_changed`); `GroundSurround` / `GroundSurroundPath` repeat the Background edge tiles and the rocky Path edge around it. Gameplay rects, spawns and placement are unchanged on every screen.

## 10f. HUD and menu style (2026-11-20)
Approved design reference: `Promo/Design/HUD_Menu_Mockup.html` (values listed under each element). All looks live in scene/theme files; scripts only set values and animate.
- **Corners**: every frame is a StyleBoxFlat with a corner radius and `corner_detail = 1` (cut corners, border follows the cut). Palette: base #1C170A, panel #2B2D19, olive #6E8042 / #3D4224, khaki #C2A86B, cream #F3EAD2, one amber #E89A09 (also `item_stage_or_level.gd` / `level_icon.gd` AMBER and every title's `[color=#e89a09]FIELD`). `item_sub_level.gd` still has the old amber.
- **`Game_theme.tres`**: Label font (as before) + Button (normal / hover / pressed / disabled, font 30, icon max 26) + type variation `ButtonPrimary` (amber). No default_font. No scene used Buttons before.
- **`Scripts/UI/menu_button_fx.gd`** (`MenuButtonFX.attach(button)`): hover 1.03 / press 0.97 scale only.
- **game.tscn HUD**: `HBoxContainer_Budget/Panel` (PanelContainer, `Budget_style`): Label_supply "SUPPLY", TextureRect_supply (`assets/UI/HUD/supply.svg`), Label_budget_value (cream 44), Label_budget_delta. `game.gd`: value rolls (`budget_count_time`), pops and shows "+N" on gain; `WeaponPlacementManager.weapon_unaffordable` (from `WeaponMenuItem.unaffordable_pressed`) flashes `budget_style_alert` + shake + "Need N". Pause button `Panel_close` 64×64 / Label_close "II".
- **Wave bar**: `Screen/VBoxContainer/WaveBar` (PanelContainer) / HBoxContainer: Label_WaveNumber "WAVE n/N", `Panel` (1000×36) with HBoxContainer_progressBar (separation 4; segment widths still from the waves, gaps taken evenly), ColorRect_WaveMarker (kills / total), the two ProgressBars (kept, values still set, **hidden**), Label_Kills. Segment looks are `game.gd` exports set in game.tscn: `wave_style_upcoming/current/done/boss/boss_current` + `wave_text_*`; `update_wave_display()` on `wave_started` / `wave_completed`.
- **Pause**: Panel_Pause and Panel_unlock use `Overlay_dimmer`; PauseCard slides/fades in (CenterContainer offsets); mission line "BOOT CAMP · MISSION 1-1 · WAVE 1/4" (`_mission_line()`). `_make_clickable` connects `pressed` for Buttons (Labels still work). Unlock hint reads "Tap to continue" on touch screens.
- **Weapon card** (`weapon_menu_item.tscn` 130×128): styles `style_normal` (preparing) / `style_ready` / `style_hover` / `style_selected` / `style_locked` / `style_waiting`; name 20 px shrinking to `name_min_font_size` then ellipsis; status "READY" / "4s" / lock + cost / "Level N" with `status_*_color`; `PrepBar` (5 px, #97C459) shows preparation; `use_progress_border = false` hides the old ProgressBorder; READY cards pulse (`ready_pulse_*`); CountLabel is an amber badge.
- **LandingPage**: `UI/Panel` transparent (path kept for Splash/Teaser), `TextureRect_Band` gradient, menu Buttons 460×62 with `assets/UI/HUD/play.svg` / `shield.svg`. `splash.gd` MENU paths point at the Buttons.
- WeaponSelector header reads "SELECT WEAPONS".

## 11. Projectile and damage systems
- `mg_bullet.gd`: `damage`, `speed`, `shooter_group`, `set_range_limit()`, `_consumed` hit-once guard, impact effect, `queue_free`.
- `rocket.gd`: `launch()/launch_with_texture()`, `target_group`, `shooter_group`, optional `homing`, `_exploded` guard, trail + Impact node.
- Damage entry point everywhere: `take_damage(amount, source)`. Vehicles validate `source.shooter_group`/group (`_is_valid_damage_source`, `accept_unowned_damage` false). Dead enemies ignore damage (`is_alive()`).
- Enemy death: Soldier `_die()` / vehicle `_destroy_vehicle()` → leave group `player` → `enemy_destroyed` once (`death_processed`) → effects → `queue_free()`.

## 12. Victory / defeat
- **Victory** (`war_scene.evaluate_game_end` → `trigger_victory`): `wave_director.finished` AND `pending_enemy_spawn_count == 0` AND live scan empty. Re-checked on every spawn/death/removal + every 0.3 s.
- **Defeat**: `Area2D_sector` `sector_damage ≥ sector_max_damage` → `sector_destroyed` → `trigger_defeat()`.
- Result is write-once (`GameResult`); `_finish_game()` stops waves + spawning, emits `game_finished(won)` → `game.gd` shows `Panel_result` (Victory: "Victory / Sector Secured", Defeat: "DEFEAT / HQ OVERRUN") + sound. Defeat has priority; late deaths can't flip it.
- **Not implemented**: winning does NOT mark the sub-level completed / unlock the next one (JSON is read-only, no save system).

## 13. UI / navigation flow
- LandingPage: New Game → (select first mission) → game; LEVELS → GameLevels; UNITS & TOWERS → nothing.
- GameLevels: stage cards (COMPLETED/CURRENT/LOCKED from `IsCompleted`), tiles (CLEARED/NEXT/SEALED/BOSS/INVALID), auto-selects NEXT; Panel_Menu → `SceneManager.go_back()` (fallback LandingPage); GO → game.
- game: `Label_close` (X) → pause (`get_tree().paused`, `Panel_Pause.process_mode = ALWAYS`) → Resume / Restart (`SceneManager.restart_current_scene()`) / Back (`go_back()`); result panel Restart / Back.
- Clickable Labels: `mouse_filter = STOP`, `gui_input` handler; touch arrives as emulated mouse (`emulate_mouse_from_touch`), raw touch only when emulation is off.
- All transitions: SceneManager fade (0.3 s out/in), repeated clicks ignored while `is_transitioning`.

## 14. Current working features (verified by headless tests unless noted)
- Full menu navigation with fade transitions, history, back, restart; pause menu freezes everything.
- JSON loading/validation, admin panel, mission select page with progression states and selection.
- JSON-driven waves: exact enemy types/counts per wave, 60 s limit, clear-advance, timeout-advance, per-wave tracking, victory after last wave, defeat priority, restart, pause, invalid-mission safety, Web pack load.
- All defenders (MG/SG/RL/Mine) and enemies (Soldier/RPG soldier/IFV/Heavy tank) with health bars, death effects, audio.
- Enemy-count stuck bug fixed (see §17).
- Web export builds and runs (`../Builds/web/`).
- TopMenu wave bar bound to WaveDirector (10-06, headless run of all 4 waves + rendered screenshot).

## 15. Incomplete features
- Progress: victory saves `IsCompleted = true` (GameManager → `user://GameLevels.json`, merged over res:// on load) and GameLevels unlocks the next mission. `Starts` (stars) are still never updated.
- `level_config` in `game.gd` is informational only; sector/defenders/weapons are not configured per mission.
- "UNITS & TOWERS" menu entry not implemented; Game Admin Panel not linked from menus.
- Levels page art: emblems/lock/check/star art not provided — placeholders (`res://assets/ui/levels/` does not exist yet). Expected files: `stage_emblem_1..N`, `icon_lock`, `icon_check`, `star_filled`, `star_empty` (.svg/.png).
- Stage subtitles, mission names, badge text from the mockup not in JSON (intentionally omitted).

## 16. Current bugs / risks
- Data: `totalEneny` (100) ≠ sum of waves (130); unit counts were 10 below `numberOfEnemy` in older entries — reported as warnings.
- `export_presets.cfg` macOS preset: `codesign/codesign=3` (this value failed before; was set to 1 on 09-30) — macOS export may fail. Web export path is `../Builds/web/index.html` (lowercase).
- Editor-made Web exports can ship stale scenes from `.godot/exported/<hash>/` cache (seen 09-30: defenders without scripts). Fix: delete `.godot/exported/` and **Project → Reload Current Project** before exporting; CLI export is reliable.
- `class_name GameLevelData` depends on the editor's global class cache; if the editor says "Could not find type GameLevelData", reload the project.
- WebGL console warnings "Framebuffer is incomplete: Attachment has zero size" — cause never found (cosmetic so far).
- F3 `DefenderDebugOverlay` is still added in every build.
- Legacy spawn-stream code/exports remain in `war_ground.gd` (off).

## 17. Failed approaches (and why)
- **Web defenders not firing** (09-30): not code — editor export cache held script-less defender scenes. Temporary FIRING-DEBUG logging was added then removed.
- **Enemy count stuck at 2**: counter registry/reconciliation alone did not fix it. Real causes: (1) spawn row 13 hidden below the visible area, (2) overlapping spawns + soldiers in GROUNDED motion mode pushed each other upward off the map forever. Fixed with visible-row spawning, spawn clearance, FLOATING mode, Y-clamp, out-of-bounds recovery.
- `class_name LevelIcon` → editor "Could not find type" → switched to `preload` constant.
- Panels with `clip_children = 1` don't draw themselves (no glow) → item scripts set `CLIP_CHILDREN_AND_DRAW`.
- Darkening tiles with `modulate` hid their labels → `self_modulate`.
- Heavy-tank explosion whiteout (large PointLight2D) → lower energy/texture_scale.
- Fade-in jumped on heavy scenes → wait for settled frames before fading in.
- SceneManager tweens froze while paused → `process_mode = ALWAYS`.
- Deferred lambdas on freed scenes → use method `call_deferred`.
- Headless input: `Input.parse_input_event` doesn't reach the 64×64 headless window → use `Viewport.push_input` or emit `gui_input`.
- Test scripts that fail to parse never quit → always create the quit timer before loading test code.

## 18. Architectural decisions already made
- Enemy group name is **`"player"`** (historical); defenders + sector `"defender"`; vehicles also `"vehicle"`.
- `shooter_group` on projectiles decides friend/foe; `take_damage(amount, source)` everywhere.
- Subclasses extend by **path** (`extends "res://Scripts/…"`), not class_name (avoids editor cache problems).
- Signals connected by string / bound callables; Tween/Timer-child lifecycles so nothing fires after free.
- GameLevels.json is the single source of truth; only `GameLevelData` touches keys.
- Live WarGround scan is the authority for victory; integer counters are caches.
- Exports via CLI: `/Applications/Godot.app/Contents/MacOS/Godot --path . --headless --export-debug "Web" ../Builds/web/index.html`.
- UI: reuse designed nodes as templates; restyle in code rather than editing scenes the user is designing.

## 19. Files most recently modified (10-06)
`Scripts/Game/game.gd` (enemy progress bars; wave_progress_bar.gd removed), `Scripts/War/wave_director.gd` (new), `Scripts/War/war_scene.gd`, `Scripts/War/war_ground.gd`, `Scripts/Data/game_level_data.gd`, `Scripts/landing_page.gd`, `Scripts/game_levels.gd`, `Scripts/GameLevels/item_sub_level.gd`, `Scripts/Game/game.gd`, `Scripts/Game Admin Panel/game_admin_panel.gd`, `GameLevels.json` (legacy keys renamed), `scenes/ZGame/game.tscn` (user: pause UI, "X"), `scenes/GameLevels/*.tscn` (user styling), `data/weapons/*.tres`.

## 20. How to test (pattern used so far)
- Headless: write a test driver `zz_*.gd` into the project root (it must be `res://`), plus a runner `extends SceneTree` that **first** does `create_timer(N).timeout.connect(quit)`, then `change_scene_to_file(main_scene)` and adds the driver; run
  `Godot --path . --headless --fixed-fps 60 --script <runner.gd> -- <mode>`; delete `zz_*` afterwards.
- Rendered screenshots: same but without `--headless`, `--resolution 1600x900`, `get_viewport().get_texture().get_image().save_png()`.
- Exported pack: `Godot --headless --main-pack ../Builds/web/index.pck --script <check.gd>`.
- Browser: `python3 -m http.server 8060` in `../Builds/web`, open `http://127.0.0.1:8060/index.html`.

---

## NEXT SESSION
1. **Reload & sanity check**: in the editor run Project → Reload Current Project; run the game (F5): New Game → watch `[Waves]` lines in Output; LEVELS → pick a mission → GO.
2. ~~Bind the TopMenu wave bar~~ — DONE 10-06: static scene bars, values set in `game.gd` `update_enemy_progress_bars()`. Optional: show the wave countdown (`wave_director._wave_timer.time_left`).
3. ~~Progress persistence (IsCompleted)~~ — DONE 10-06 (GameManager autoload; WarScene `record_level_completion()` on victory). Still open: stars (`Starts`), e.g. from remaining sector health, saved the same way.
4. **Fix JSON totals**: decide whether `totalEneny` or the wave sums are authoritative; update `GameLevels.json` or make `totalEneny` derived (then remove the warning).
5. **Optional per-mission config**: add JSON fields (e.g. sector health, allowed weapons) → read in `GameLevelData` (new `KEY_*` + validation) → apply in `war_scene.load_selected_sublevel()`.
6. Clean-ups once stable: remove legacy streams + unused overrides in `war_ground.gd` / `WarScene.tscn`; make F3 overlay debug-build only (`OS.is_debug_build()`); set macOS `codesign=1`.
7. Provide artwork into `res://assets/ui/levels/` (names in §15) — picked up automatically.
8. Re-export Web via CLI and test in browser (section 20).

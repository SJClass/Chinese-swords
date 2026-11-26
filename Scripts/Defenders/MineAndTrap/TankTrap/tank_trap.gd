extends Node2D
## Tank trap (Defender, TankTrap.tscn): an anti-tank obstacle placed on WarGround
## like the Mine. Ground tanks (TankInfantryFightingVehicle, TankHeavyVehicle) that
## drive over it are slowed and burn while they are inside its area; each tank in it
## also wears the trap down. It never stops a tank or changes its route.
##
## Like the Mine it is invisible to enemy targeting: its area is on no physics layer
## (it only senses enemy bodies, layer 1), so enemies don't shoot it and the tanks'
## obstacle check (layers 1-2) drives straight over it. Its health only drains from
## the tanks passing through.
##
## Per trapped tank (each counted once, keyed by instance id, however many times the
## area reports it):
##   slow    tank.set_speed_modifier(this trap, multiplier); cleared when it leaves,
##           dies, or the trap is destroyed (other traps' slow-downs are unaffected)
##   damage  damage_per_second x delta, applied every damage_tick through the tank's
##           own take_damage (so its death, counters and budget run as usual, once)
##   drain   trap_health_drain_per_second x the tank type's drain multiplier
## The trap is destroyed (effects stop, collision off, wreck fades, removed) when its
## health reaches 0.

signal trap_destroyed(trap: Node2D)
signal health_changed(current: float, maximum: float)

enum TrapState { ACTIVE, DESTROYED }

const DEFENDER_GROUP := &"defender"
## Enemy bodies are on physics layer 1.
const ENEMY_LAYER_MASK := 1

@export_category("Defender Menu")
## Balance rank (Combat_Balance_Sheet.xlsx). Informational: the menu's ready time is
## GameLevels.json -> Defenders[].creationTime, its cost is max_health x 2.
@export var rank := 1.5

@export_category("Health")
## Trap health; also the defender-budget basis of its creation cost (WeaponData).
@export_range(1.0, 10000.0, 1.0) var max_health := 600.0
@export var health_bar: ProgressBar
## Health lost per second for each tank inside, before the tank type's multiplier.
@export_range(0.0, 1000.0, 0.5, "suffix:/s") var trap_health_drain_per_second := 25.0

@export_category("Targets")
## Scene file names of the enemies it affects.
@export var affected_enemy_types: PackedStringArray = ["TankInfantryFightingVehicle.tscn", "ParaTank.tscn", "TankHeavyVehicle.tscn", "FlameTank.tscn", "HowitzerGunTanker.tscn", "WheeledHowitzer.tscn"]
@export var heavy_enemy_types: PackedStringArray = ["TankHeavyVehicle.tscn", "FlameTank.tscn", "HowitzerGunTanker.tscn", "WheeledHowitzer.tscn"]
## Radius of the trap's area (world px). A tank is inside while its body overlaps it.
@export_range(4.0, 400.0, 1.0, "suffix:px") var effect_radius := 36.0

@export_category("Normal Tank")
@export_range(0.0, 1.0, 0.01) var normal_tank_speed_multiplier := 0.5
@export_range(0.0, 1000.0, 0.5, "suffix:/s") var normal_tank_damage_per_second := 8.0
@export_range(0.0, 20.0, 0.05) var normal_tank_trap_health_drain_multiplier := 1.0

@export_category("Heavy Tank")
@export_range(0.0, 1.0, 0.01) var heavy_tank_speed_multiplier := 0.6
@export_range(0.0, 1000.0, 0.5, "suffix:/s") var heavy_tank_damage_per_second := 12.0
@export_range(0.0, 20.0, 0.05) var heavy_tank_trap_health_drain_multiplier := 1.6

@export_category("Effects")
## Damage is gathered and applied this often (one hit flash per tick, not per frame).
@export_range(0.05, 2.0, 0.05, "suffix:s") var damage_tick := 0.25
## How long the wreck stays before fading out.
@export_range(0.0, 5.0, 0.1, "suffix:s") var destroyed_linger_time := 1.2
@export_range(0.0, 3.0, 0.05, "suffix:s") var destroyed_fade_time := 0.6
@export var destroyed_tint := Color(0.35, 0.3, 0.27)

@onready var sprite: Sprite2D = $Sprite2D
@onready var trap_area: Area2D = $Area2D_Trap
@onready var sparks: CPUParticles2D = get_node_or_null("Sparks")
@onready var burn_template: CPUParticles2D = get_node_or_null("BurnEffect")
@onready var wreck_smoke: CPUParticles2D = get_node_or_null("WreckSmoke")

var state := TrapState.ACTIVE
var health := 0.0
## Tagged on its damage so tanks treat it as defender fire.
var shooter_group: StringName = DEFENDER_GROUP
## instance id -> {tank, heavy, pending, effect}
var _trapped := {}
var _tick := 0.0


func _ready() -> void:
	add_to_group(DEFENDER_GROUP)
	# A ground obstacle: drawn under the vehicles driving over it (first among its
	# siblings), without lowering z_index below the battlefield tiles.
	if get_parent():
		get_parent().move_child.call_deferred(self, 0)
	health = max_health
	_update_health_bar()
	if burn_template:
		burn_template.emitting = false
		burn_template.hide()
	for particles: CPUParticles2D in [sparks, wreck_smoke]:
		if particles:
			particles.emitting = false
	trap_area.collision_layer = 0
	trap_area.collision_mask = ENEMY_LAYER_MASK
	trap_area.monitorable = false
	trap_area.monitoring = true
	var shape_node := trap_area.get_node("CollisionShape2D") as CollisionShape2D
	var circle := CircleShape2D.new()
	circle.radius = effect_radius / maxf(absf(global_scale.x), 0.001)
	shape_node.shape = circle
	trap_area.body_entered.connect(_on_body_entered)
	trap_area.body_exited.connect(_on_body_exited)
	set_physics_process(false)


func is_alive() -> bool:
	return state == TrapState.ACTIVE


## Trap reach, for tools such as the F3 defender overlay.
func get_detection_reach() -> float:
	return effect_radius


# --- Entering / leaving ------------------------------------------------------------

func _on_body_entered(body: Node2D) -> void:
	if state != TrapState.ACTIVE or not _is_affected(body):
		return
	var id := body.get_instance_id()
	if _trapped.has(id):
		return
	var heavy := body.scene_file_path.get_file() in heavy_enemy_types
	body.set_speed_modifier(get_instance_id(), heavy_tank_speed_multiplier if heavy else normal_tank_speed_multiplier)
	_trapped[id] = {"tank": body, "heavy": heavy, "pending": 0.0, "effect": _start_burn(body)}
	if sparks:
		sparks.emitting = true
	set_physics_process(true)


func _on_body_exited(body: Node2D) -> void:
	_release(body.get_instance_id())


func _is_affected(body: Node) -> bool:
	return body.scene_file_path.get_file() in affected_enemy_types \
		and body.has_method("set_speed_modifier") \
		and (not body.has_method("is_alive") or body.is_alive())


## The tank is no longer trapped: its slow-down and burn end, pending damage is dealt.
func _release(id: int) -> void:
	if not _trapped.has(id):
		return
	var entry: Dictionary = _trapped[id]
	_trapped.erase(id)
	var tank: Node = entry.tank
	if is_instance_valid(tank):
		tank.clear_speed_modifier(get_instance_id())
		if entry.pending > 0.0 and state == TrapState.ACTIVE:
			_damage_tank(tank, entry.pending)
	_stop_burn(entry.effect)
	if _trapped.is_empty():
		if sparks:
			sparks.emitting = false
		set_physics_process(false)


# --- While tanks are inside ----------------------------------------------------------

func _physics_process(delta: float) -> void:
	if state != TrapState.ACTIVE:
		return
	_tick += delta
	var apply_now := _tick >= damage_tick
	if apply_now:
		_tick = 0.0
	var drain := 0.0
	for id in _trapped.keys():
		var entry: Dictionary = _trapped[id]
		var tank: Node = entry.tank
		if not is_instance_valid(tank) or (tank.has_method("is_alive") and not tank.is_alive()):
			_release(id)
			continue
		entry.pending += (heavy_tank_damage_per_second if entry.heavy else normal_tank_damage_per_second) * delta
		drain += trap_health_drain_per_second * delta \
			* (heavy_tank_trap_health_drain_multiplier if entry.heavy else normal_tank_trap_health_drain_multiplier)
		if apply_now and entry.pending > 0.0:
			var amount: float = entry.pending
			entry.pending = 0.0
			_damage_tank(tank, amount)
	if drain > 0.0:
		_lose_health(drain)


func _damage_tank(tank: Node, amount: float) -> void:
	if tank.has_method("take_damage"):
		tank.take_damage(amount, self)


# --- Trap health -------------------------------------------------------------------

func _lose_health(amount: float) -> void:
	if state != TrapState.ACTIVE:
		return
	health = clampf(health - amount, 0.0, max_health)
	_update_health_bar()
	if health <= 0.0:
		_destroy()


func _update_health_bar() -> void:
	health_changed.emit(health, max_health)
	if health_bar:
		health_bar.max_value = max_health
		health_bar.value = health


## Out of play: every trapped tank is released, nothing is slowed or damaged any
## more, the wreck darkens, smokes, fades and is removed.
func _destroy() -> void:
	if state == TrapState.DESTROYED:
		return
	state = TrapState.DESTROYED
	for id in _trapped.keys():
		_release(id)
	set_physics_process(false)
	remove_from_group(DEFENDER_GROUP)
	trap_area.set_deferred("monitoring", false)
	trap_area.get_node("CollisionShape2D").set_deferred("disabled", true)
	if health_bar:
		health_bar.hide()
	if sparks:
		sparks.emitting = false
	if wreck_smoke:
		wreck_smoke.restart()
	trap_destroyed.emit(self)
	var wreck := create_tween()
	wreck.tween_property(sprite, "modulate", destroyed_tint, 0.25)
	wreck.tween_interval(destroyed_linger_time)
	wreck.tween_property(self, "modulate:a", 0.0, destroyed_fade_time)
	wreck.tween_callback(queue_free)


## Leaving the scene (removed, level restarted): no tank keeps this trap's slow-down.
func _exit_tree() -> void:
	for id in _trapped.keys():
		var tank: Node = _trapped[id].tank
		if is_instance_valid(tank):
			tank.clear_speed_modifier(get_instance_id())
		_stop_burn(_trapped[id].effect)
	_trapped.clear()


# --- Burn effect on a trapped tank ---------------------------------------------------

## A copy of BurnEffect riding on the tank while it is trapped.
func _start_burn(tank: Node) -> Node:
	if burn_template == null:
		return null
	var effect := burn_template.duplicate() as CPUParticles2D
	effect.show()
	tank.add_child(effect)
	effect.position = Vector2.ZERO
	effect.emitting = true
	return effect


## The fire dies down; the effect removes itself once its particles have faded.
func _stop_burn(effect: Variant) -> void:
	if not is_instance_valid(effect):
		return
	var particles := effect as CPUParticles2D
	particles.emitting = false
	var fade := particles.create_tween()
	fade.tween_interval(particles.lifetime)
	fade.tween_callback(particles.queue_free)

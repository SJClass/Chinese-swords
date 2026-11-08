extends "res://Scripts/Enemy/Tank-InfantryFightingVehicle/tank_infantry_fighting_vehicle.gd"
## Para Tank: an air-droppable light tank (the vehicle the heavy-lift tiltrotor delivers).
## Same behaviour and stats as TankInfantryFightingVehicle (health 320, speed 45,
## range 260, 8 dmg, 2 shots/s, cannon sound, IFV engine loop, same explosion).
## Only the art and sprite offsets differ (set in ParaTank.tscn):
##  - body: para_tank_body_sheet.png, 8 frames (0 idle, 1-7 track roll, "Run" anim)
##  - turret: para_tank_turret.png, pivot = turret ring via Sprite2D_Gun.offset (0, -65)
## To make it play differently, override values in _init(), e.g.:
##   func _init() -> void:
##       max_health = 360.0
##       movement_speed = 50.0

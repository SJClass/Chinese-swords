extends "res://Scripts/Enemy/HowitzerGunTanker/howitzer_gun_tanker.gd"
## 8x8 wheeled self-propelled howitzer ("Rhino Howitzer").
## Same behaviour and stats as HowitzerGunTanker (which extends the Heavy Tank):
## stops to fight, full-circle turret, guided shell, hull fire_rock squat,
## gun-sheet recoil and an independent remote weapon station sweep.
## Only the art, the sprite offsets and the faster tyre-roll animation differ
## (all set in WheeledHowitzer.tscn). Override exports here if it should play
## differently, e.g. lighter armour / faster on wheels:
##   func _init() -> void:
##       max_health = 650
##       move_speed = 40.0

class_name WeaponPlacementRules
extends Resource
## Where a weapon may be placed on the battlefield grid. Checked by
## WeaponPlacementManager; add fields here (and a matching rule in the manager)
## for new kinds of restrictions.

## Tiles the weapon occupies, counted right/down from the chosen tile.
@export var footprint := Vector2i.ONE
## Allow placing on road/path tiles (the manager's path_layer).
@export var allow_on_path := false
## Refuse tiles where a soldier, another weapon or another physics object currently is.
@export var check_physics_blockers := true
## Physics layers that count as blockers (1 = soldiers, 2 = defenders).
@export_flags_2d_physics var blocker_mask := 3
## Placeable on any battlefield tile, even one taken by a weapon, an enemy or anything
## else (skips the occupancy and blocker checks): for a strike target such as the
## GroundMissile, which marks a spot instead of standing on it.
@export var ignore_occupancy := false
## The placed weapon claims its tiles so nothing else is built there. Off for a strike
## target: its tile stays free for other weapons.
@export var occupies_tiles := true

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

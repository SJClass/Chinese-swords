class_name ScreenFit
## Screen-shape helpers. The project designs at 1920x1080 with stretch aspect
## "expand": on a screen of another shape the visible area grows (wider on iPhones,
## taller on iPads) instead of showing bars. Layouts use these to centre their
## design area and to fill the extra space.

const DESIGN_SIZE := Vector2(1920.0, 1080.0)


## The visible area of `node`'s viewport, in that viewport's canvas units.
static func visible_rect(node: Node) -> Rect2:
	var viewport := node.get_viewport()
	return viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()


## Offset that centres the 1920x1080 design area inside the visible area (0,0 on a
## 16:9 screen; e.g. (209, 0) on a 19.5:9 iPhone).
static func design_offset(node: Node) -> Vector2:
	var rect := visible_rect(node)
	return rect.position + ((rect.size - DESIGN_SIZE) * 0.5).floor()


## The device's safe-area insets (notch, rounded corners, home indicator) as
## left / top / right / bottom, in canvas units of `node`'s viewport. Zero where the
## whole screen is safe (desktop, Web).
static func safe_margins(node: Node) -> Vector4:
	var screen := DisplayServer.screen_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if screen.x <= 0 or screen.y <= 0 or safe.size == Vector2i.ZERO or safe.size == screen:
		return Vector4.ZERO
	var visible := node.get_viewport().get_visible_rect().size
	var unit := visible / Vector2(screen)
	return Vector4(
		maxf(safe.position.x, 0) * unit.x,
		maxf(safe.position.y, 0) * unit.y,
		maxf(screen.x - safe.end.x, 0) * unit.x,
		maxf(screen.y - safe.end.y, 0) * unit.y)

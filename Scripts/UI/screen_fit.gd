class_name ScreenFit
## Screen-shape helpers. The project designs at 1920x1080 with stretch aspect
## "expand": on a screen of another shape the visible area grows (wider on iPhones,
## taller on iPads) instead of showing bars. Layouts use these to centre their
## design area and to fill the extra space.

const DESIGN_SIZE := Vector2(1920.0, 1080.0)


## The visible area of `node`'s viewport, in that viewport's canvas units.
static func visible_rect(node: Node) -> Rect2:
	var viewport := node.get_viewport()
	# The node's own canvas (a scaled CanvasLayer, e.g. the battlefield, included).
	var canvas := (node as CanvasItem).get_canvas_transform() if node is CanvasItem else viewport.get_canvas_transform()
	return canvas.affine_inverse() * viewport.get_visible_rect()


## Offset that centres the 1920x1080 design area inside the visible area (0,0 on a
## 16:9 screen; e.g. (209, 0) on a 19.5:9 iPhone).
static func design_offset(node: Node) -> Vector2:
	var rect := visible_rect(node)
	return rect.position + ((rect.size - DESIGN_SIZE) * 0.5).floor()


## Largest inset allowed on each axis, as a share of the visible size: a wrong
## value can never push a page half off the screen.
const MAX_INSET_SHARE := 0.25


## The device's safe-area insets (notch, rounded corners, home indicator) as
## left / top / right / bottom, in canvas units of `node`'s viewport. Zero on desktop
## and Web: there get_display_safe_area() is the screen's usable desktop area (minus
## the macOS menu bar / Dock) in global desktop coordinates, so on a second monitor
## its x is that monitor's position (e.g. 3024), not an inset.
static func safe_margins(node: Node) -> Vector4:
	if not OS.has_feature("mobile"):
		return Vector4.ZERO
	var current := DisplayServer.window_get_current_screen()
	var screen := DisplayServer.screen_get_size(current)
	var safe := DisplayServer.get_display_safe_area()
	if screen.x <= 0 or screen.y <= 0 or safe.size == Vector2i.ZERO or safe.size == screen:
		return Vector4.ZERO
	# Measure against the screen the window is on, wherever it sits.
	safe.position -= DisplayServer.screen_get_position(current)
	var visible := node.get_viewport().get_visible_rect().size
	var unit := visible / Vector2(screen)
	var limit := visible * MAX_INSET_SHARE
	return Vector4(
		clampf(safe.position.x * unit.x, 0.0, limit.x),
		clampf(safe.position.y * unit.y, 0.0, limit.y),
		clampf((screen.x - safe.end.x) * unit.x, 0.0, limit.x),
		clampf((screen.y - safe.end.y) * unit.y, 0.0, limit.y))

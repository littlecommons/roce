extends Node2D
## A translucent replay of a recorded lap. The race director drives its
## position/rotation each frame; this node draws a faint ship, its heading
## arrow, and the CLASS GLYPH of the ship that set the lap.

@export var radius: float = 18.0
@export var color: Color = Color(0.55, 0.80, 1.00, 0.30)
var char_idx: int = -1: set = _set_char

func _set_char(v: int) -> void:
	if v != char_idx:
		char_idx = v
		queue_redraw()

func _ready() -> void:
	queue_redraw()

## Only an outline, so nobody mistakes it for a ship they could hit.
func _draw() -> void:
	paint(self, Vector2.ZERO, radius, color)
	if char_idx >= 0:
		Game.draw_class_icon(self, char_idx, radius * 0.55, Color(color, 0.7))


static func paint(ci: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	ci.draw_circle(at, r, Color(col, 0.22), true, -1.0, true)
	ci.draw_arc(at, r, 0, TAU, 36, Color(col, 0.9), 2.5, true)

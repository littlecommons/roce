extends RefCounted
## Drawn pieces shared by roce's screens: circuits, ships, bars, the kerb.

const R := preload("res://ui/roce.gd")
const PT := preload("res://ui/word_points.gd")


## A circuit drawn as a road, with a kerb where the lap starts.
class Track extends Control:
	var m: Dictionary
	var ink := R.CREAM
	var thick := 15.0
	var _p := PackedVector2Array()
	func _init(map: Dictionary = {}, colour := R.CREAM, w := 15.0) -> void:
		m = map
		ink = colour
		thick = w
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(_fit)
	func show_map(map: Dictionary) -> void:
		m = map
		_fit()
	func _fit() -> void:
		if m.is_empty() or size.x < 20.0 or size.y < 20.0:
			return
		_p = Game.map_outline(m, size, thick)
		queue_redraw()
	func _draw() -> void:
		if _p.size() < 4:
			return
		var loop := _p.duplicate()
		loop.append(_p[0])
		loop.append(_p[1])
		draw_polyline(loop, ink, thick, true)
		var a := _p[0]
		var d := (_p[1] - _p[_p.size() - 1]).normalized()
		var nr := d.orthogonal()
		var w := maxf(3.0, thick * 0.42)
		for k in 4:
			var o := a + nr * (k - 1.5) * thick * 0.42
			draw_line(o - d * w, o + d * w, R.PINK if k % 2 == 0 else R.NIGHT, thick * 0.42)


## A ship as it looks in the race, at any size.
class Ship extends Control:
	var idx := 0
	var ring := true
	var locked := false
	func _init(i := 0, box := 120.0) -> void:
		idx = i
		custom_minimum_size = Vector2(box, box)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func show_ship(i: int, is_locked := false) -> void:
		idx = i
		locked = is_locked
		queue_redraw()
	func _draw() -> void:
		var r := minf(size.x, size.y) * 0.5
		var k := r / 27.0
		draw_set_transform(size * 0.5, -PI * 0.5, Vector2(k, k))
		var col: Color = Game.CHARACTERS[idx]["color"]
		if locked:
			draw_circle(Vector2.ZERO, 18.0, R.NIGHT_LINE, true, -1.0, true)
			Game.draw_class_icon(self, idx, 11.0, R.NIGHT)
			return
		draw_circle(Vector2.ZERO, 18.0, col, true, -1.0, true)
		draw_circle(Vector2.ZERO, 14.5, R.CREAM, true, -1.0, true)
		Game.draw_class_icon(self, idx, 10.8, R.NIGHT)
		if ring:
			R.draw_ring(self, 22.5, float(Game.CHARACTERS[idx]["gmax"]))


class Bar extends Control:
	var v := 0.5
	var col := R.SUN
	func _init(value := 0.5, colour := R.SUN) -> void:
		v = value
		col = colour
		custom_minimum_size = Vector2(120, 12)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func put(value: float) -> void:
		v = value
		queue_redraw()
	func _draw() -> void:
		draw_style_box(R.flat(R.NIGHT_LINE, 6), Rect2(Vector2.ZERO, size))
		draw_style_box(R.flat(col, 6), Rect2(Vector2.ZERO, Vector2(maxf(12.0, size.x * clampf(v, 0, 1)), size.y)))


## A strip of kerb: roce's one decoration.
class Kerb extends Control:
	func _init(h := 12.0) -> void:
		custom_minimum_size = Vector2(0, h)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var w := size.y * 3.0
		var x := 0.0
		var k := 0
		while x < size.x:
			draw_rect(Rect2(x, 0, minf(w, size.x - x), size.y), R.PINK if k % 2 == 0 else R.CREAM)
			x += w
			k += 1


class Glyph extends Control:
	var paint: Callable
	func _init(p: Callable) -> void:
		paint = p
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
	func _draw() -> void:
		paint.call(self, size * 0.5)


static func arrow(dir: float, col := R.CREAM) -> Glyph:
	return Glyph.new(func(ci, c):
		ci.draw_polyline(PackedVector2Array([c + Vector2(-6 * dir, -13), c + Vector2(8 * dir, 0), c + Vector2(-6 * dir, 13)]), col, 5.0, true))


## A ship on the road: flat colour, its class sign, the ring, a flame that grows
## with the speed it has gathered. Every mode draws its ships with this.
static func paint_ship(ci: CanvasItem, r: float, idx: int, tint: Color, grip: float, lock: float,
		flame := 0.0, clock := 0.0, sparks: Array = []) -> void:
	if flame > 0.04:
		var l := r * (0.7 + 1.8 * flame) * (0.9 + 0.1 * sin(clock))
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-r, r * 0.5), Vector2(-r - l, 0), Vector2(-r, -r * 0.5)]),
			Color(tint, 0.85))
	ci.draw_circle(Vector2.ZERO, r, tint, true, -1.0, true)
	Game.draw_class_icon(ci, idx, r * 0.6, R.NIGHT)
	R.draw_ring(ci, r + 5.0, grip, lock)
	for s in sparks:
		ci.draw_circle(s["pos"], 4.0, R.SAFE if s["green"] else R.CRASH)


## The ship of the icon and the opening: the one above, a little bolder so it
## reads when small. Same drawing as art/roce/layers/3-ship.svg. `r` is the ring's
## outer edge. The rim, in the colour `under` it, also goes round the teeth, so they
## stay clear of whatever lies underneath.
static func badge_ship(ci: CanvasItem, at: Vector2, angle: float, r: float, under := R.NIGHT) -> void:
	const TEETH := 3
	var half := PI * 0.5 * 0.4                  # how much of the ring is teeth, each end
	var inner := r * 0.75
	var body := r * 0.682
	ci.draw_set_transform(at, angle)
	ci.draw_circle(Vector2.ZERO, r * 1.061, under, true, -1.0, true)
	for side in [0.0, PI]:
		var rim := PackedVector2Array([Vector2.ZERO])
		var saw := PackedVector2Array([Vector2.from_angle(side - half + 0.05) * inner])
		var step := (half - 0.05) * 2.0 / TEETH
		for k in 13:
			rim.append(Vector2.from_angle(side + lerpf(-half, half, k / 12.0) * 1.12) * r * 1.24)
		for k in TEETH:
			var a: float = side - half + 0.05 + k * step
			saw.append(Vector2.from_angle(a + step * 0.5) * r * 1.16)
			saw.append(Vector2.from_angle(a + step) * (inner + (r * 0.0875 if k < TEETH - 1 else 0.0)))
		_filled(ci, rim, under)
		for k in range(1, 12):                  # back along the inside of the ring
			saw.append(Vector2.from_angle(side + lerpf(half - 0.05, -half + 0.05, k / 12.0)) * inner)
		_filled(ci, saw, R.CRASH)
	for side in [PI * 0.5, -PI * 0.5]:
		var arc := PackedVector2Array()
		for k in 33:
			arc.append(Vector2.from_angle(side + lerpf(-0.6, 0.6, k / 32.0) * PI * 0.5) * r)
		for k in 33:
			arc.append(Vector2.from_angle(side + lerpf(0.6, -0.6, k / 32.0) * PI * 0.5) * inner)
		_filled(ci, arc, R.SAFE)
	ci.draw_circle(Vector2.ZERO, body, R.CREAM, true, -1.0, true)
	var arrow := PackedVector2Array()
	for q in [Vector2(1, 0), Vector2(-0.55, 0.58), Vector2(-0.2, 0), Vector2(-0.55, -0.58)]:
		arrow.append((q - Vector2(0.08, 0)) * body * 0.8)
	_filled(ci, arrow, R.NIGHT)
	ci.draw_set_transform(Vector2.ZERO)


## A filled shape with a soft edge.
static func _filled(ci: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
	ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, 1.0, true)


static func bars(col := R.CREAM) -> Glyph:
	return Glyph.new(func(ci, c):
		for x in [-11, 4]:
			ci.draw_rect(Rect2(c + Vector2(x, -13), Vector2(7, 26)), col))


## Who made it, as in abcdash. Not a button.
static func made_by(parent: Node) -> void:
	var by := R.row(parent, 9)
	by.alignment = BoxContainer.ALIGNMENT_CENTER
	var bird := Glyph.new(_bird)
	bird.custom_minimum_size = Vector2(32, 24)
	by.add_child(bird)
	R.label(by, "by little commons", R.T_SMALL, R.SOFT)


static func _bird(ci: Control, c: Vector2) -> void:
	var k := 22.0 / 42.0
	ci.draw_set_transform(c - Vector2(32.2, 32.9) * k, 0.0, Vector2(k, k))
	ci.draw_polyline(PT.BIRD, R.SOFT, 5.0, true)
	for q in [PT.BIRD[0], PT.BIRD[-1]]:         # round ends
		ci.draw_circle(q, 2.5, R.SOFT, true, -1.0, true)
	ci.draw_set_transform(Vector2.ZERO)


static func ship_name(i: int) -> String:
	return String(Game.CHARACTERS[i]["name"]).capitalize()


## Three things a player can feel, 0..1: top speed, how long it can ride a wall,
## how easy it is.
static func ship_feel(i: int) -> Array:
	var c := Game.char_stats(i)
	var ride: float = float(c["gmax"]) / float(c["drain"])
	return [clampf((float(c["base"]) + float(c["bmax"]) - 790.0) / 125.0, 0.08, 1.0),
		clampf((ride - 1.1) / 1.9, 0.08, 1.0), 1.0 - (int(c["hard"]) - 1) / 5.0]


static func level_word(i: int) -> String:
	return ["gentle", "steady", "quick", "hard", "very hard"][clampi(i / 3, 0, 4)]


static func cup_name(i: int) -> String:
	return String(Game.CUPS[i]["name"]).replace("APEX ", "").capitalize()


static func lap(t: float, none := "no lap yet") -> String:
	return Game.fmt_time(t) if t < INF else none

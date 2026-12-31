extends Node2D
## The circuit from above while you race: the road, the finish line, and everyone
## on it. You are the arrow in the light ring. In every kind of race.

const R := preload("res://ui/roce.gd")

var track
var racers: Array = []   # [{node, color, is_player}]
var size := Vector2(200, 140)
var pad := 12.0

var _road := PackedVector2Array()
var _origin: Vector2
var _scale := 1.0
var _dots := Node2D.new()          # only these are drawn again as you drive


func setup(t) -> void:
	track = t
	add_child(_dots)
	_dots.draw.connect(_draw_dots)
	fit(size)


func fit(to: Vector2) -> void:
	size = to
	var pts: PackedVector2Array = track.get_centerline()
	var box := Rect2(pts[0], Vector2.ZERO)
	for v in pts:
		box = box.expand(v)
	var room := size - Vector2(pad, pad) * 2.0
	_scale = minf(room.x / box.size.x, room.y / box.size.y)
	_origin = (size - box.size * _scale) * 0.5 - box.position * _scale
	_road.clear()
	for i in pts.size() + 1:
		_road.append(_w2m(pts[i % pts.size()]))
	queue_redraw()


func _w2m(w: Vector2) -> Vector2:
	return _origin + w * _scale


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_dots.queue_redraw()


func _draw() -> void:
	if _road.is_empty():
		return
	draw_polyline(_road, R.NIGHT, 11.0, true)
	draw_polyline(_road, Color(R.CREAM, 0.6), 4.0, true)
	var sp := _w2m(track.get_start()["pos"])
	var n: Vector2 = (track.get_start()["tangent"] as Vector2).orthogonal()
	draw_line(sp - n * 8.0, sp + n * 8.0, R.PINK, 4.0, true)


func _draw_dots() -> void:
	for you in [false, true]:                  # you are drawn last, on top
		for r in racers:
			if not is_instance_valid(r["node"]) or bool(r.get("is_player", false)) != you:
				continue
			var p := _w2m(r["node"].global_position)
			if not you:
				_dots.draw_circle(p, 5.5, R.NIGHT, true, -1.0, true)
				_dots.draw_circle(p, 4.0, r["color"], true, -1.0, true)
				continue
			_dots.draw_circle(p, 14.0, R.NIGHT, true, -1.0, true)
			_dots.draw_circle(p, 12.0, R.CREAM, true, -1.0, true)
			var f := Vector2.from_angle(float(r["node"].get("heading")))
			var w := f.orthogonal()
			_dots.draw_colored_polygon(PackedVector2Array([p + f * 9.0, p - f * 6.0 + w * 6.5, p - f * 3.0, p - f * 6.0 - w * 6.5]), R.PINK)


## Beside the buttons at the top if there's room, where it hides almost no road
## (measured on every circuit), and otherwise under them. `from` is where the words
## in the middle end, `to` where the buttons begin.
func seat(from: float, to: float, top: float, right: float) -> void:
	var room := to - 10.0 - from
	if room >= 160.0:
		fit(Vector2(minf(room, 220.0), 144))
		position = Vector2(to - 10.0 - size.x, top - 6.0)
	else:
		fit(Vector2(200, 140))
		position = Vector2(right - 200, top + R.TOUCH + 10)

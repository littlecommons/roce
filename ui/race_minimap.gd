extends Node2D
## The circuit from above while you race: the road, the finish line, and everyone
## on it, you in yellow. In every kind of race. The four parts of the lap take the
## colour you earned in them, and the line turns pale while a ship is under it.

const R := preload("res://ui/roce.gd")
const ROAD := Color("8d82b5")

var track
var racers: Array = []   # [{node, color, is_player}]
var size := Vector2(240, 168)
var pad := 14.0
var ring_at := Vector2.INF         # a corner to look at
var boxes := Callable()            # arcade: where power-ups lie now, as places on the road

var _road := PackedVector2Array()
var _origin: Vector2
var _scale := 1.0
var _line := Node2D.new()
var _dots := Node2D.new()          # only these are drawn again as you drive
var _parts: Array = []             # a colour for each part, or null
var _pale := 0.0
var _tick := 0


func setup(t) -> void:
	track = t
	add_child(_line)
	add_child(_dots)
	_line.draw.connect(_draw_line)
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
	_line.queue_redraw()


func _w2m(w: Vector2) -> Vector2:
	return _origin + w * _scale


func paint(parts: Array) -> void:
	if parts != _parts:
		_parts = parts
		_line.queue_redraw()


func _process(dt: float) -> void:
	if not is_visible_in_tree():
		return
	_dots.queue_redraw()
	_tick += 1
	_pale = maxf(0.0, _pale - dt)
	if _tick % 6 == 0 and _covers():
		_pale = 0.6
	_line.modulate.a = move_toward(_line.modulate.a, 0.3 if _pale > 0.0 else 1.0, dt * 4.0)


## Does the line lie over a ship out on the road?
func _covers() -> bool:
	var box := Rect2(Vector2.ZERO, size).grow(20)
	for r in racers:
		if not is_instance_valid(r["node"]) or r.get("is_player", false):
			continue
		var at: Vector2 = r["node"].get_global_transform_with_canvas().origin - global_position
		if box.has_point(at):
			for k in range(0, _road.size(), 6):
				if _road[k].distance_squared_to(at) < 700.0:
					return true
	return false


func _draw_line() -> void:
	if _road.is_empty():
		return
	_line.draw_polyline(_road, R.NIGHT, 15.0, true)
	var n := _road.size() - 1
	if _parts.is_empty():
		_line.draw_polyline(_road, ROAD, 6.0, true)
	for z in _parts.size():
		_line.draw_polyline(_road.slice(n * z / 4, n * (z + 1) / 4 + 1), _parts[z] if _parts[z] != null else ROAD, 6.0, true)
	var sp := _w2m(track.get_start()["pos"])
	var w: Vector2 = (track.get_start()["tangent"] as Vector2).orthogonal()
	_line.draw_line(sp - w * 9.0, sp + w * 9.0, R.PINK, 4.0, true)


func _draw_dots() -> void:
	if boxes.is_valid():
		for at in boxes.call():
			_dots.draw_circle(_w2m(at), 5.0, R.NIGHT, true, -1.0, true)
			_dots.draw_circle(_w2m(at), 3.4, R.SUN, true, -1.0, true)
	if ring_at != Vector2.INF:
		_dots.draw_arc(_w2m(ring_at), 13.0, 0, TAU, 32, R.NIGHT, 7.0, true)
		_dots.draw_arc(_w2m(ring_at), 13.0, 0, TAU, 32, R.PINK, 4.0, true)
	for you in [false, true]:                  # you are drawn last, on top
		for r in racers:
			if not is_instance_valid(r["node"]) or bool(r.get("is_player", false)) != you:
				continue
			var p := _w2m(r["node"].global_position)
			_dots.draw_circle(p, 11.0 if you else 7.0, R.NIGHT, true, -1.0, true)
			_dots.draw_circle(p, 8.5 if you else 5.0, R.SUN if you else r["color"], true, -1.0, true)


## Beside the buttons at the top, where it hides the least road (measured on every
## circuit). `from` is where the words in the middle end, `to` where the buttons begin.
func seat(from: float, to: float, top: float) -> void:
	fit(Vector2(clampf(to - 10.0 - from, 160.0, 240.0), 168))
	position = Vector2(to - 10.0 - size.x, top - 10.0)

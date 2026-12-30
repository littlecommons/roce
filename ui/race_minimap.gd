extends Node2D
## Minimap for race mode: draws the circuit, the start line, and every racer as
## a colored dot (the player a touch larger). Screen-space, under a CanvasLayer.

const R := preload("res://ui/roce.gd")

var track
var racers: Array = []   # [{node, color, is_player}]

@export var size: Vector2 = Vector2(200, 140)
@export var pad: float = 12.0

var _pts: PackedVector2Array
var _origin: Vector2
var _scale: float = 1.0
var _start: Vector2


func setup(t) -> void:
	track = t
	_pts = track.get_centerline()
	var mn := _pts[0]
	var mx := _pts[0]
	for v in _pts:
		mn.x = min(mn.x, v.x); mn.y = min(mn.y, v.y)
		mx.x = max(mx.x, v.x); mx.y = max(mx.y, v.y)
	var world := mx - mn
	var avail := size - Vector2(pad, pad) * 2.0
	_scale = min(avail.x / world.x, avail.y / world.y)
	_origin = (size - world * _scale) * 0.5 - mn * _scale
	_start = track.get_start()["pos"]
	set_process(true)


func _w2m(w: Vector2) -> Vector2:
	return _origin + w * _scale


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var road := PackedVector2Array()
	for i in _pts.size() + 1:
		road.append(_w2m(_pts[i % _pts.size()]))
	draw_polyline(road, R.NIGHT, 11.0, true)
	draw_polyline(road, Color(R.CREAM, 0.75), 5.0, true)
	var sp := _w2m(_start)
	var n: Vector2 = (track.get_start()["tangent"] as Vector2).orthogonal()
	draw_line(sp - n * 8.0, sp + n * 8.0, R.PINK, 4.0, true)
	for you in [false, true]:                  # you are drawn last, on top
		for r in racers:
			if not is_instance_valid(r["node"]) or bool(r.get("is_player", false)) != you:
				continue
			var p := _w2m(r["node"].global_position)
			draw_circle(p, 8.0 if you else 5.5, R.NIGHT, true, -1.0, true)
			draw_circle(p, 6.0 if you else 3.8, R.SUN if you else r["color"], true, -1.0, true)

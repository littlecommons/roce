extends Node2D
## A striped trail laid down behind a ship, like the one on the icon.

const JUMP := 60.0     # driving never covers more than about 22 in one step

var cols: Array = []
var band := 4.0
var gap := 1.5
var dash := false
var keep := 26
var _p: PackedVector2Array = []
var _n: PackedVector2Array = []
var _k := 0


func setup(names: Array, width: float, dashed := false, length := 26) -> void:
	top_level = true
	cols = names
	band = width / maxf(1.0, names.size())
	dash = dashed
	keep = length


func clear() -> void:
	_p.clear()
	_n.clear()
	queue_redraw()


func lay(pos: Vector2, dir: Vector2) -> void:
	# Put somewhere else (a new lap, back on the grid): start again from there.
	if not _p.is_empty() and pos.distance_to(_p[-1]) > JUMP:
		clear()
	_p.append(pos)
	_n.append(dir.orthogonal())
	_k += 1
	if _p.size() > keep:
		_p.remove_at(0)
		_n.remove_at(0)
	queue_redraw()


func _draw() -> void:
	var m := _p.size()
	if m < 3:
		return
	var c := cols.size()
	for s in c:
		var off := (float(s) - (c - 1) * 0.5) * (band + gap)
		if dash and s == 1:
			off = 0.0
		var line := PackedVector2Array()
		var tint := PackedColorArray()
		for i in m:
			line.append(_p[i] + _n[i] * -off)
			var col: Color = cols[s]
			if dash:
				col = cols[((_k - m + i) / 4) % c]
			tint.append(Color(col, smoothstep(0.0, 0.55, float(i) / m)))
		draw_polyline_colors(line, tint, band)

extends Control
## Every graph in roce. Each one says what it measures, in words, and names its
## scale. Touch it anywhere to read the exact values there.
##
##   "line"   {y, color, say?} left to right: laps or races. Options: steps (a
##            line for the best so far), loose (dots only), ref and ref_label
##            (your best), usual and usual_label, since (ref is older than these
##            laps, so it gets a line of its own).
##   "series" {label, color, pts: [{x, y}], wide?} lines on one scale.
##   "gap"    {pts: [{x, y}]} seconds behind (above the line) or ahead (below).
##   "bars"   {label, value, color}
##
## Shared options: title, empty, suffix, x (a word such as "lap"), names
## (a word for each, instead of its number), corners (from
## ui/corners.gd: the width is one lap, marked with them), whole (only whole numbers), times (seconds), places
## (1st on top), ends (each line's name stands at its end), say (words for what
## is under the finger, instead of the usual ones), big (title over the whole screen).

signal read_at(x: float)          # where the finger is, 0..1; below 0 = lifted

const R := preload("res://ui/roce.gd")
const FS := 21                    # every number and word in a graph
const GRID := Color(R.CREAM, 0.10)
const PAD_B := 40.0

var mode := "line"
var points: Array = []
var zoomable := true              # the corner opens it over the whole screen
var view := Vector2(0, 1)         # the part of the width on show, when looking closer

var _o: Dictionary = {}
var _left := 74.0
var _top := 50.0
var _right := 22.0
var _x := Vector2(0, 1)           # the whole width, in x
var _y := Vector2(0, 1)
var _cut := INF                   # laps slower than this sit on the top edge
var _finger := -1.0
var _down := false


func setup(p_mode: String, p_points: Array, opts: Dictionary = {}) -> void:
	mode = p_mode
	points = p_points
	_o = opts
	_finger = -1.0
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()


# --- Touch ---------------------------------------------------------------------------

func _gui_input(e: InputEvent) -> void:
	if points.is_empty() or mode == "bars":
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and zoomable and e.position.x > size.x - 80.0 and e.position.y < 64.0:
			return _bigger()
		_down = e.pressed
		if e.pressed:
			_read(e.position.x)
	elif e is InputEventMouseMotion and (_down or not DisplayServer.is_touchscreen_available()):
		_read(e.position.x)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and not DisplayServer.is_touchscreen_available():
		_finger = -1.0
		read_at.emit(-1.0)
		queue_redraw()
	elif what == NOTIFICATION_SCROLL_BEGIN:      # the page is being moved, not read
		_down = false


func _read(px: float) -> void:
	_finger = clampf(view.x + (px - _left) / maxf(1.0, _wide()) * (view.y - view.x), view.x, view.y)
	read_at.emit(_finger)
	queue_redraw()


func _bigger() -> void:
	Sfx.ui()
	var big = load("res://ui/chart_zoom.gd").new()
	get_tree().root.add_child(big)
	big.open(mode, points, _o)


## Look closer around a place on the screen, or back out.
func closer(k: float, px: float) -> void:
	var w := clampf((view.y - view.x) / k, 0.12, 1.0)
	var at := view.x + clampf((px - _left) / maxf(1.0, _wide()), 0, 1) * (view.y - view.x)
	var lo := clampf(at - (at - view.x) / (view.y - view.x) * w, 0.0, 1.0 - w)
	view = Vector2(lo, lo + w)
	queue_redraw()


func along(px: float) -> void:
	var w := view.y - view.x
	var lo := clampf(view.x - px / maxf(1.0, _wide()) * w, 0.0, 1.0 - w)
	view = Vector2(lo, lo + w)
	queue_redraw()


# --- Where things go -------------------------------------------------------------------

func _wide() -> float:
	return size.x - _left - _right


func _px(x: float) -> float:
	var f := (x - _x.x) / maxf(_x.y - _x.x, 0.0001)
	return _left + (f - view.x) / (view.y - view.x) * _wide()


func _py(y: float) -> float:
	var f := (y - _y.x) / maxf(_y.y - _y.x, 0.0001)
	return _top + (f if _o.get("places", false) else 1.0 - f) * (size.y - PAD_B - _top)


## 3 to 5 round values between lo and hi.
func _ticks() -> Array:
	var raw := maxf(_y.y - _y.x, 0.0001) / (3.0 if size.y < 420.0 else 5.0)
	var mag := pow(10.0, floor(log(raw) / log(10.0)))
	var step := mag * 10.0
	for m in [1.0, 2.0, 2.5, 5.0]:
		if mag * m >= raw:
			step = mag * m
			break
	if _o.get("whole", false) or _o.get("places", false):
		step = maxf(1.0, round(step))
		if _o.get("places", false) and (size.y - PAD_B - _top) / (_y.y - _y.x) > 24.0:
			step = 1.0
	var out: Array = []
	var v: float = ceil(_y.x / step - 0.001) * step
	if _o.get("places", false):
		v = 1.0
	while v <= _y.y + step * 0.01:
		out.append(v)
		v += step
	return out


func _tick(v: float) -> String:
	if _o.get("places", false):
		return R.ordinal(int(v))
	if mode == "gap":
		return "0" if absf(v) < 0.0005 else signed(v, 2 if absf(v - snappedf(v, 0.01)) < 0.0005 else 3)
	if _o.get("times", false):
		return "%.2f" % v if _y.y - _y.x < 1.0 else "%.1f" % v
	if absf(v) >= 100.0 or absf(v - round(v)) < 0.0005 and (_y.y - _y.x > 3.0 or _o.get("whole", false)):
		return "%d" % int(round(v))
	return ("%.1f" if _y.y - _y.x > 0.6 else "%.2f") % v


## With a real minus sign, as wide as the plus.
static func signed(v: float, digits: int) -> String:
	return ("%+." + str(digits) + "f") % v if v >= 0.0 else "−" + ("%." + str(digits) + "f") % -v


func _word(f: Font, at: Vector2, t: String, col := R.SOFT, how := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(f, at, t, how, w, FS, col)


func _long(f: Font, t: String) -> float:
	return f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x


# --- Drawing ----------------------------------------------------------------------------

func _draw() -> void:
	var f := R.figures()
	draw_style_box(R.flat(R.NIGHT_UP, 24), Rect2(Vector2.ZERO, size))
	var title := String(_o.get("title", ""))
	var room := size.x - 40.0
	if points.is_empty() or points.all(func(p): return p.has("pts") and p["pts"].size() < 2):
		_word(f, Vector2(22, 33), title, R.SOFT, HORIZONTAL_ALIGNMENT_LEFT, room)
		_word(f, Vector2(22, size.y * 0.5 + 8), String(_o.get("empty", "nothing here yet")), R.CREAM, HORIZONTAL_ALIGNMENT_CENTER, size.x - 44.0)
		return
	if zoomable and mode != "bars":
		room -= 46.0
		var g := Vector2(size.x - 40.0, 17)
		for q in [[Vector2(0, 7), Vector2.ZERO, Vector2(7, 0)], [Vector2(20, 13), Vector2(20, 20), Vector2(13, 20)]]:
			draw_polyline(PackedVector2Array([g + q[0], g + q[1], g + q[2]]), R.SOFT, 3.0, true)
	if mode == "bars":
		_word(f, Vector2(22, 33), title, R.SOFT, HORIZONTAL_ALIGNMENT_LEFT, room)
		return _bars(f)

	# Two or more lines are named above the plot, next to a piece of their colour.
	var keys: Array = points.filter(func(s): return s.get("label", "") != "") if mode == "series" else []
	if keys.size() < 2 or _o.get("ends", false):
		keys = []
	if mode == "gap":                    # what the two colours mean
		keys = [{"label": "behind", "color": R.PINK}, {"label": "ahead", "color": R.TEAL_TEXT}]
	if mode == "line":
		for k in [["ref_label", R.SUN, "ref"], ["usual_label", R.SOFT, "usual"]]:
			if _o.has(k[0]):
				keys.append({"label": _o[k[0]], "color": k[1], "dash": k[2] == "usual" or not _o.get("steps", false) or _o.has("since")})
	_right = 22.0
	if _o.get("ends", false):
		for q in points:
			_right = maxf(_right, _long(f, q["label"]) + (34.0 if _o.get("places", false) else 48.0))
	var kw := 0.0
	for s in keys:
		kw += _long(f, s["label"]) + 50.0
	var beside := kw + _long(f, title) < room
	_top = 52.0 if keys.is_empty() or beside else 82.0
	if _finger >= 0.0 and beside:        # the read-out names them itself, and needs the room
		keys = []
	if _finger < 0.0:
		_word(f, Vector2(22, 33), title, R.SOFT, HORIZONTAL_ALIGNMENT_LEFT, room)
	var kx := 22.0 + room - kw if beside else 22.0
	for s in keys:
		var ky := 26.0 if beside else 58.0
		if s.get("dash", false):
			draw_dashed_line(Vector2(kx, ky), Vector2(kx + 22, ky), s["color"], 3.0, 6.0)
		else:
			draw_line(Vector2(kx, ky), Vector2(kx + 22, ky), s["color"], 5.0, true)
		_word(f, Vector2(kx + 30, 33.0 if beside else 65.0), s["label"], R.CREAM)
		kx += _long(f, s["label"]) + 50.0

	_scale()
	var ticks := _ticks()
	_left = 34.0
	for v in ticks:
		_left = maxf(_left, _long(f, _tick(v)) + 30.0)
	var right := size.x - _right
	var low := size.y - PAD_B
	for v in ticks:
		var y := _py(v)
		if y < _top - 1.0 or y > low + 1.0:
			continue
		draw_line(Vector2(_left, y), Vector2(right, y), GRID, 2.0)
		_word(f, Vector2(4, y + 7), _tick(v), R.SOFT, HORIZONTAL_ALIGNMENT_RIGHT, _left - 14.0)
	draw_line(Vector2(_left, low), Vector2(right, low), R.NIGHT_LINE, 2.0)
	_below(f, low, right)
	if _o.get("ends", false):
		_names()
	match mode:
		"series": _lines()
		"gap": _gap()
		_: _dots(right)
	if _finger >= 0.0:
		_say(f, low)


## The scale of both sides.
func _scale() -> void:
	var all: Array = []
	if mode == "line":
		for p in points:
			all.append(float(p["y"]))
		_x = Vector2(0.4, maxf(points.size(), 3.0) + 0.6)
		if _o.get("loose", false) and all.size() > 7:       # one spoiled lap must not flatten the rest
			var s := all.duplicate()
			s.sort()
			var mid: float = s[s.size() / 2]
			_cut = mid + maxf((mid - s[0]) * 2.5, 0.15)
			all = all.map(func(v): return minf(v, _cut))
		for k in ["ref", "usual"]:
			if float(_o.get(k, INF)) < INF:
				all.append(float(_o[k]))
	else:
		_x = Vector2(INF, -INF)
		for s in points:
			for p in s["pts"]:
				_x = Vector2(minf(_x.x, p["x"]), maxf(_x.y, p["x"]))
				all.append(float(p["y"]))
		if _o.has("corners"):
			_x = Vector2(0, 1)
	var lo: float = all.min()
	var hi: float = all.max()
	if _o.get("places", false):
		_y = Vector2(0.7, maxf(float(_o.get("many", 8)), hi) + 0.3)
		return
	if mode == "gap":
		lo = minf(lo, 0.0)
		hi = maxf(hi, 0.0)
	var least := 3.0 if _o.get("whole", false) else (0.06 if mode == "gap" else (0.12 if mode == "line" or _o.get("times", false) else 1.0))
	if hi - lo < least:
		var c := (hi + lo) * 0.5
		if mode == "gap":
			hi = maxf(hi, least * 0.5)
			lo = minf(lo, -least * 0.5)
		else:
			lo = c - least * 0.5
			hi = c + least * 0.5
	var air := (hi - lo) * 0.09
	_y = Vector2(0.0 if lo == 0.0 and mode == "series" else lo - air, hi + air)


func _below(f: Font, low: float, right: float) -> void:
	if _o.has("corners"):
		var all: Array = _o["corners"]
		var free := _left - 6.0
		for k in all.size():
			var x := _px(all[k]["to"])
			if k < all.size() - 1 and x > _left and x < right:
				draw_line(Vector2(x, _top), Vector2(x, low), Color(R.CREAM, 0.09), 2.0)
			var mid := _px(all[k]["mid"])
			if mid < _left or mid > right:
				continue
			for t in ["corner %d" % (k + 1), str(k + 1)] if free < _left else [str(k + 1)]:
				var at := minf(mid - _long(f, t) * 0.5, size.x - 6.0 - _long(f, t))
				if at >= free:
					_word(f, Vector2(at, size.y - 13), t, R.CREAM if k == int(_o.get("mark", -1)) else R.SOFT)
					free = at + _long(f, t) + 9.0
					break
		return
	# Laps, races or rounds: whole numbers, the last one always named.
	var free := 0.0                      # words stop here, so the next one starts after it
	if view.x == 0.0 and _x.x == 0.0:
		_word(f, Vector2(_left - 14.0, size.y - 13), "start")
		free = _left - 14.0 + _long(f, "start") + 12.0
	var first := maxi(1, ceili(maxf(_x.x, _x.x + view.x * (_x.y - _x.x))))
	var last := floori(minf(_x.y, _x.x + view.y * (_x.y - _x.x)))
	if mode == "line":
		last = mini(last, points.size())
	var name := "" if _o.has("names") else String(_o.get("x", "lap")) + " "
	var word := func(k: int) -> String: return _o["names"].call(k) if _o.has("names") else str(k)
	var step := maxi(1, ceili((last - first + 1) * (_long(f, word.call(last)) + 34.0) / maxf(1.0, _wide() - _long(f, name))))
	for s in [2, 5, 10, 20, 25, 50, 100]:
		if step > 1 and step <= s:
			step = s
			break
	var k := first
	while k <= last:
		var x := _px(k)
		draw_line(Vector2(x, low), Vector2(x, low + 6), R.NIGHT_LINE, 2.0)
		for t in [name + str(k), str(k)] if name != "" else [word.call(k)]:
			var at := clampf(x - _long(f, t) * 0.5, 6.0, size.x - 6.0 - _long(f, t))
			if at >= free and at + _long(f, t) <= size.x - 4.0:
				_word(f, Vector2(at, size.y - 13), t)
				free = at + _long(f, t) + 12.0
				name = ""
				break
		k = (k / step + 1) * step if step > 1 else k + 1


## A line, cut to what is on show.
func _poly(pts: Array, col: Color, w: float) -> void:
	var out := PackedVector2Array()
	var right := size.x - _right
	for i in pts.size():
		var q := Vector2(_px(pts[i]["x"]), _py(pts[i]["y"]))
		if i > 0:
			var o := Vector2(_px(pts[i - 1]["x"]), _py(pts[i - 1]["y"]))
			for edge in [_left, right]:
				if (o.x < edge) != (q.x < edge):
					out.append(o.lerp(q, (edge - o.x) / (q.x - o.x)))
		if q.x >= _left - 0.5 and q.x <= right + 0.5:
			out.append(q)
	if out.size() > 1:
		draw_polyline(out, col, w, true)


func _lines() -> void:
	var order := points.duplicate()
	order.reverse()                    # the first one is the subject: on top
	for s in order:
		_poly(s["pts"], s["color"], 4.5 if s.get("wide", false) else 3.0)
		if s["pts"].size() <= 24 and not _o.get("ends", false):
			for p in s["pts"]:
				var q := Vector2(_px(p["x"]), _py(p["y"]))
				if q.x >= _left - 1.0 and q.x <= size.x - _right + 1.0:
					draw_circle(q, 6.0, s["color"], true, -1.0, true)


## Each line's name in the margin, level with its end. Close ones make room.
func _names() -> void:
	var by := points.duplicate()
	by.sort_custom(func(a, b): return _py(a["pts"][-1]["y"]) < _py(b["pts"][-1]["y"]))
	var low := size.y - PAD_B
	var at: Array = []
	for i in by.size():
		at.append(maxf(_py(by[i]["pts"][-1]["y"]), _top if i == 0 else at[i - 1] + 23.0))
	for i in range(by.size() - 1, -1, -1):
		at[i] = minf(at[i], low if i == by.size() - 1 else at[i + 1] - 23.0)
	for i in by.size():
		var me: bool = by[i].get("wide", false)
		var x := size.x - _right + 12.0
		if not _o.get("places", false):
			draw_circle(Vector2(x + 5, at[i]), 5.0, by[i]["color"], true, -1.0, true)
			x += 16.0
		draw_string(R.figures(me), Vector2(x, at[i] + 7), by[i]["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, FS, R.CREAM if me else R.SOFT)


## Behind is above the line and pink, ahead is below it and teal.
func _gap() -> void:
	var pts: Array = points[0]["pts"]
	var zero := _py(0.0)
	var right := size.x - _right
	for i in range(1, pts.size()):
		var a := Vector2(_px(pts[i - 1]["x"]), _py(pts[i - 1]["y"]))
		var b := Vector2(_px(pts[i]["x"]), _py(pts[i]["y"]))
		if b.x <= _left or a.x >= right or b.x - a.x < 0.01:
			continue
		if a.x < _left:
			a = a.lerp(b, (_left - a.x) / (b.x - a.x))
		if b.x > right:
			b = a.lerp(b, (right - a.x) / (b.x - a.x))
		var up := (a.y + b.y) * 0.5 < zero
		var col := Color(R.PINK if up else R.TEAL_TEXT, 0.34)
		draw_rect(Rect2(a.x, minf(zero, (a.y + b.y) * 0.5), b.x - a.x + 0.6, absf(zero - (a.y + b.y) * 0.5)), col)
	draw_line(Vector2(_left, zero), Vector2(right, zero), R.SOFT, 2.0)
	_poly(pts, R.CREAM, 3.5)


func _dots(right: float) -> void:
	var col := func(i: int) -> Color: return points[i].get("color", R.CREAM)
	for k in [["usual", R.SOFT], ["ref", R.SUN]]:
		var v := float(_o.get(k[0], INF))
		if v < INF and (k[0] == "usual" or not _o.get("steps", false) or _o.has("since")):
			draw_dashed_line(Vector2(_left, _py(v)), Vector2(right, _py(v)), k[1], 2.0, 9.0)
	if _o.get("steps", false):           # your best so far, as it came down
		var best := INF
		var way: Array = []
		for i in points.size():
			var y := float(points[i]["y"])
			if y < best:
				if best < INF:
					way.append({"x": i + 1.0, "y": minf(best, _cut)})
				best = y
				way.append({"x": i + 1.0, "y": minf(best, _cut)})
		way.append({"x": _x.y, "y": best})
		_poly(way, R.SUN, 3.5)
	elif not _o.get("loose", false):
		var way: Array = []
		for i in points.size():
			way.append({"x": i + 1.0, "y": points[i]["y"]})
		_poly(way, R.NIGHT_LINE.lerp(R.SOFT, 0.5), 3.0)
	var r := clampf(_wide() / (points.size() * (view.y - view.x)) * 0.32, 4.0, 8.0)
	for i in points.size():
		var y := float(points[i]["y"])
		var q := Vector2(_px(i + 1.0), _py(minf(y, _cut) if _o.get("loose", false) else y))
		if q.x < _left - 1.0 or q.x > right + 1.0:
			continue
		if y > _cut and _o.get("loose", false):          # off the scale: an open mark on the edge
			draw_polyline(PackedVector2Array([q + Vector2(-r, r * 0.6), q + Vector2(0, -r * 0.7), q + Vector2(r, r * 0.6)]), col.call(i), 2.5, true)
			continue
		draw_circle(q, r + 2.0, R.NIGHT_UP, true, -1.0, true)
		draw_circle(q, r, col.call(i), true, -1.0, true)


## What the graph says under your finger.
func _say(f: Font, low: float) -> void:
	var x := _x.x + _finger * (_x.y - _x.x)
	var t := ""
	if _o.has("say"):
		t = _o["say"].call(x)
	elif mode == "line":
		var i := clampi(roundi(x) - 1, 0, points.size() - 1)
		var p: Dictionary = points[i]
		x = i + 1.0
		t = String(p.get("say", "%s %d: %s" % [_o.get("x", "lap"), i + 1, _tick(p["y"]) if _o.get("places", false) else Game.fmt_time(p["y"])]))
		draw_arc(Vector2(_px(x), _py(minf(float(p["y"]), _cut) if _o.get("loose", false) else float(p["y"]))), 12.0, 0, TAU, 28, R.CREAM, 2.5, true)
	else:
		var bits: Array = []
		for s in points:
			var v := _value(s["pts"], x)
			if v < INF:
				draw_circle(Vector2(_px(x), _py(v)), 8.0, R.NIGHT_UP, true, -1.0, true)
				draw_circle(Vector2(_px(x), _py(v)), 6.0, s.get("color", R.CREAM), true, -1.0, true)
				if mode == "gap":
					bits.append("level" if absf(v) < 0.0005 else "%.3f s %s" % [absf(v), "behind" if v > 0.0 else "ahead"])
				else:
					bits.append(("%s " % s["label"] if points.size() > 1 else "") + (R.ordinal(roundi(v)) if _o.get("places", false) else "%d%s" % [roundi(v), _o.get("suffix", "")]))
		t = "corner %d:  " % (_corner(x) + 1) if _o.has("corners") else "%s %d:  " % [_o.get("x", "lap"), roundi(x)]
		t += ",  ".join(bits)
	draw_line(Vector2(_px(x), _top), Vector2(_px(x), low), Color(R.CREAM, 0.5), 2.0)
	# In the title's place, so it never covers the lines.
	var w := minf(_long(f, t) + 28.0, size.x - 84.0)
	draw_style_box(R.flat(R.CREAM, 14), Rect2(14, 8, w, 36))
	_word(f, Vector2(28, 33), t, R.NIGHT, HORIZONTAL_ALIGNMENT_LEFT, w - 20.0)


func _corner(x: float) -> int:
	var all: Array = _o["corners"]
	for k in all.size():
		if x < all[k]["to"]:
			return k
	return all.size() - 1


func _value(pts: Array, x: float) -> float:
	if not _o.has("corners"):
		for p in pts:
			if roundi(p["x"]) == roundi(x):
				return p["y"]
		return INF
	for i in range(1, pts.size()):
		if float(pts[i]["x"]) >= x:
			var a: Dictionary = pts[i - 1]
			var b: Dictionary = pts[i]
			return lerpf(a["y"], b["y"], clampf((x - a["x"]) / maxf(b["x"] - a["x"], 0.00001), 0, 1))
	return pts[-1]["y"] if not pts.is_empty() else INF


## Shorter is quicker: every bar is how far that one is from the best.
func _bars(f: Font) -> void:
	var best := INF
	var worst := 0.0
	var names := 60.0
	for p in points:
		best = minf(best, p["value"])
		worst = maxf(worst, p["value"])
		names = maxf(names, _long(f, p["label"]) + 20.0)
	var h := minf(54.0, (size.y - 62.0) / points.size())
	var most := size.x - 22.0 - names - 190.0
	for i in points.size():
		var p: Dictionary = points[i]
		var y := 52.0 + i * h
		var v := float(p["value"])
		_word(f, Vector2(22, y + h * 0.5 + 7), p["label"], R.CREAM)
		var w := 6.0 + most * (v - best) / maxf(worst - best, 0.001)
		draw_style_box(R.flat(p.get("color", R.CREAM), 5), Rect2(22 + names, y + h * 0.5 - minf(11.0, h * 0.3), w, minf(22.0, h * 0.6)))
		_word(f, Vector2(22 + names + w + 12, y + h * 0.5 + 7), Game.fmt_time(v) if v - best < 0.0005 else "+%.3f" % (v - best), R.CREAM)

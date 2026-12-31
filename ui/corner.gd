extends RefCounted
## One corner, up close: how two laps drove it, side by side, and what that did
## to the time.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const LAPS := preload("res://ui/laps.gd")
const CORNERS := preload("res://ui/corners.gd")
const CHART := preload("res://ui/chart.gd")
const MINE := R.SUN
const OTHER := R.TEAL_TEXT


## `again`: words and what they do, for one more button in the head. Empty = none.
static func open(on: Node, map: Dictionary, a: Dictionary, b: Dictionary, k: int, again := []) -> void:
	var n := CORNERS.all(map).size()
	var pg := R.over(on, "")
	var title := R.label(pg["head"], "", R.T_TITLE, R.CREAM)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.clip_text = true
	R.grow(title)
	var body := R.col(pg["body"], 14)
	R.grow(body, true)
	var now := [k]
	var draw := func():
		title.text = "corner %d" % (now[0] + 1)
		R.clear(body)
		_fill(body, map, a, b, now[0])
	if not again.is_empty():
		R.button(pg["head"], again[0], again[1], R.SUN, Vector2(210, R.TOUCH))
	for way in [-1, 1]:
		var bt := R.button(pg["head"], "", func():
			now[0] = posmod(now[0] + way, n)
			draw.call(), R.NIGHT_UP, Vector2(R.TOUCH, R.TOUCH))
		bt.name = "Before" if way < 0 else "Next"
		bt.tooltip_text = "the corner before" if way < 0 else "the next corner"
		var ar := P.arrow(way)
		ar.set_anchors_preset(Control.PRESET_FULL_RECT)
		bt.add_child(ar)
	draw.call()


static func _fill(body: Node, map: Dictionary, a: Dictionary, b: Dictionary, k: int) -> void:
	var x := CORNERS.facts(a, map, k)
	var y := CORNERS.facts(b, map, k)
	var off: float = x["time"] - y["time"]
	var say := "the same here." if absf(off) < 0.005 else "%s %.2f s %s here." % ["you were" if a["mine"] else "it was", absf(off), "slower" if off > 0.0 else "quicker"]
	var because := CORNERS.why(x, y) if a["mine"] else ""
	R.words(body, say + (" " + because if because != "" else ""), R.T_BODY, R.CREAM)
	var two := R.split(body, 14)
	var c := Close.new(map, a, b, k)
	c.custom_minimum_size = Vector2(300, 420 if R.tall(body) else 200)
	R.grow(c, true)
	c.size_flags_stretch_ratio = 1.35
	two.add_child(c)
	var t := R.area(two)
	(t.get_parent() as Control).size_flags_vertical = Control.SIZE_FILL if R.tall(body) else Control.SIZE_EXPAND_FILL
	t.alignment = BoxContainer.ALIGNMENT_CENTER
	var rows: Array = [["seconds", "%.2f" % x["time"], "%.2f" % y["time"], "0" if absf(off) < 0.005 else CHART.signed(off, 2)]]
	for q in [["km/h going in", "into"], ["slowest", "slow"], ["coming out", "out"]]:
		rows.append([q[0], str(roundi(x[q[1]])), str(roundi(y[q[1]])), _apart(roundi(x[q[1]]) - roundi(y[q[1]]))])
	rows.append(["metres driven", str(roundi(x["dist"])), str(roundi(y["dist"])), _apart(roundi(x["dist"]) - roundi(y["dist"]))])
	if x["wall"] >= 0.0 or y["wall"] >= 0.0:
		var both: bool = x["wall"] >= 0.0 and y["wall"] >= 0.0
		rows.append(["on the wall", _secs(x["wall"]), _secs(y["wall"]), ("0" if absf(x["wall"] - y["wall"]) < 0.05 else CHART.signed(x["wall"] - y["wall"], 1)) if both else ""])
		if maxi(x["hits"], y["hits"]) > 0:
			rows.append(["hits", str(x["hits"]) if x["hits"] >= 0 else "–", str(y["hits"]) if y["hits"] >= 0 else "–", ""])
	R.table(t, ["", _head(a), _head(b), "apart"], rows, R.T_SMALL)


static func _head(l: Dictionary) -> String:
	return Game.fmt_time(l["time"])


static func _apart(v: int) -> String:
	return "0" if v == 0 else ("+%d" % v if v > 0 else "−%d" % -v)


static func _secs(v: float) -> String:
	return "–" if v < 0.0 else "%.1f s" % v


## The road there, both ways through it, and both ships driving it again in slow
## motion. Thick is where a ship rode the wall.
class Close extends Control:
	const SLOW := 0.5
	var m: Dictionary
	var ways: Array = []             # [{pts, wall, hits, col, name, t0}], yours first
	var _c: Dictionary
	var _t := -1.0                   # seconds since both came in; below 0 = standing still
	var _long := 0.0
	var _to: Transform2D

	func _init(map: Dictionary, a: Dictionary, b: Dictionary, k: int) -> void:
		m = map
		_c = CORNERS.all(map)[k]
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "drive it again"
		resized.connect(queue_redraw)
		for q in [[a, MINE], [b, OTHER]]:
			var l: Dictionary = q[0]
			var t: PackedFloat32Array = LAPS.along(l, map)["t"]
			var t0 := CORNERS._when(t, _c["from"])
			var t1 := CORNERS._when(t, _c["to"])
			var g: PackedVector2Array = LAPS.as_ghost(l)[0]
			var end := g.size() / 60.0
			var on: Array = []       # pieces of the way on the wall
			var hit: Array = []
			if l.has("samples"):
				var w := LAPS.TELEM.COLS.find("gripping")
				var s: Array = l["samples"]
				for i in range(1, s.size()):
					if float(s[i][w]) > 0.0 and float(s[i][0]) > t0 - 1.0 and float(s[i][0]) < t1 + 1.0:
						on.append(PackedVector2Array([Vector2(s[i - 1][1], s[i - 1][2]), Vector2(s[i][1], s[i][2])]))
				for h in CORNERS.hits(l):
					if h > t0 - 0.3 and h < t1 + 0.3:
						hit.append(CORNERS.place(g, h))
			ways.append({"pts": CORNERS.path(l, maxf(0.0, t0 - 1.0), minf(end, t1 + 1.0)), "wall": on, "hits": hit, "col": q[1],
				"name": "%s %s" % ["you" if l["mine"] else l["who"], Game.fmt_time(l["time"])], "g": g, "t0": t0, "long": t1 - t0, "dash": q[1] == OTHER})
			_long = maxf(_long, t1 - t0)

	func _ready() -> void:
		if not R.calm():
			_t = -0.4 * SLOW

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
			_t = 0.0

	func _process(dt: float) -> void:
		if _t > -1.0 and _t < _long:
			_t = minf(_long, _t + dt * SLOW)
			queue_redraw()

	## Turned so that it fills the space, moved no more than it needs to.
	func _fit(p: PackedVector2Array) -> void:
		var room := size - Vector2(56, 96)
		var best := 0.0
		for k in 36:
			var ang := k * PI / 36.0
			var r := Transform2D(ang, Vector2.ZERO)
			var box := Rect2(r * p[0], Vector2.ZERO)
			for q in p:
				box = box.expand(r * q)
			var s := minf(room.x / maxf(1.0, box.size.x), room.y / maxf(1.0, box.size.y))
			if s > best * (1.12 if best > 0.0 else 1.0):
				best = s
				_to = Transform2D(ang, Vector2.ZERO).scaled(Vector2(s, s))
				_to.origin = Vector2(size.x * 0.5, 28.0 + room.y * 0.5) - box.get_center() * s

	func _draw() -> void:
		draw_style_box(R.flat(R.NIGHT_UP, 24), Rect2(Vector2.ZERO, size))
		if size.x < 80.0 or size.y < 120.0:
			return
		var road := Game.gen_centerline(m["wp"])
		var n := road.size()
		var hw := float(m["hw"])
		var i0 := int(_c["a"] * n)       # the bend, with some road before and after
		var i1 := int(_c["b"] * n)
		var from := maxi(int(_c["from"] * n), i0 - 24)
		var to := mini(int(_c["to"] * n), i1 + 20)
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		var core := PackedVector2Array()
		for i in range(from - 14, to + 15):
			var p := road[posmod(i, n)]
			var nr := (road[posmod(i + 1, n)] - road[posmod(i - 1, n)]).normalized().orthogonal() * hw
			left.append(p + nr)
			right.append(p - nr)
			if i >= from and i <= to:
				core.append(p + nr)
				core.append(p - nr)
		_fit(core)
		var s := _to.get_scale().x
		for i in range(1, left.size()):   # in pieces: the inside of a tight bend can fold over
			var q := PackedVector2Array([_to * left[i - 1], _to * left[i], _to * right[i], _to * right[i - 1]])
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var three := PackedVector2Array([q[tri[0]], q[tri[1]], q[tri[2]]])
				if absf((three[1] - three[0]).cross(three[2] - three[0])) > 0.5:
					draw_colored_polygon(three, R.NIGHT)
		for e in [left, right]:
			draw_polyline(_to * e, R.SOFT, 4.0, true)
		if from <= 0 or to >= n - 1:      # the line
			draw_line(_to * (road[0] + (road[1] - road[-1]).normalized().orthogonal() * hw), _to * (road[0] - (road[1] - road[-1]).normalized().orthogonal() * hw), Color(R.CREAM, 0.5), 5.0, true)
		var d0 := (road[posmod(from + 3, n)] - road[posmod(from, n)]).normalized()   # which way it goes
		for j in 2:
			var c := _to * (road[posmod(from, n)] + d0 * (j * 16.0 / s))
			var v := (_to.basis_xform(d0)).normalized()
			draw_polyline(PackedVector2Array([c + v.rotated(2.5) * 13.0, c, c + v.rotated(-2.5) * 13.0]), Color(R.CREAM, 0.4), 4.0, true)
		for w in [ways[1], ways[0]]:
			if w["pts"].size() > 1:
				if w["dash"]:
					_dashes(_to * w["pts"], w["col"])
				else:
					draw_polyline(_to * w["pts"], w["col"], 3.0, true)
			for g in w["wall"]:
				draw_polyline(_to * g, w["col"], 9.0, true)
			for h in w["hits"]:
				_star(_to * h)
		if _t > -1.0 and _t < _long:
			for w in [ways[1], ways[0]]:
				var t: float = w["t0"] + maxf(0.0, _t)
				if w["g"].size() > 1:
					var at := _to * CORNERS.place(w["g"], t)
					draw_circle(at, 14.0, R.NIGHT, true, -1.0, true)
					draw_circle(at, 11.0, w["col"], true, -1.0, true)
					if w["dash"]:
						draw_circle(at, 5.5, R.NIGHT, true, -1.0, true)
		_foot()

	## 13 on, 9 off, whatever the size of the steps.
	func _dashes(p: PackedVector2Array, col: Color) -> void:
		var out := PackedVector2Array()
		var at := 0.0                    # how far into this dash and its gap
		for i in range(1, p.size()):
			var whole := p[i].distance_to(p[i - 1])
			var gone := 0.0
			while whole - gone > 0.01:
				var on := at < 13.0
				var step := minf(whole - gone, (13.0 if on else 22.0) - at)
				if on:
					out.append(p[i - 1].lerp(p[i], gone / whole))
					out.append(p[i - 1].lerp(p[i], (gone + step) / whole))
				gone += step
				at += step
				if at >= 21.999:
					at = 0.0
				elif absf(at - 13.0) < 0.001:
					at = 13.0
		if not out.is_empty():
			draw_multiline(out, col, 3.0, true)

	func _star(at: Vector2) -> void:
		for k in 3:
			var v := Vector2.from_angle(k * PI / 3.0 + 0.3) * 13.0
			draw_line(at - v, at + v, R.CRASH, 4.0, true)

	func _foot() -> void:
		var f := R.figures()
		var y := size.y - 24.0
		var under := R.flat(R.NIGHT_UP, 24)       # the road never runs under the words
		under.corner_radius_top_left = 0
		under.corner_radius_top_right = 0
		draw_style_box(under, Rect2(0, size.y - 48.0, size.x, 48.0))
		var x := 24.0
		var known: bool = ways.any(func(w): return not w["wall"].is_empty())
		var bits: Array = ways.map(func(w): return [w["name"], w["col"], 4.0 if not w["dash"] else 3.0])
		if known:
			bits.append(["on the wall", R.CREAM, 9.0])
		if ways.any(func(w): return not w["hits"].is_empty()):
			bits.append(["hit", Color.TRANSPARENT, 0.0])
		for q in bits:
			var w := f.get_string_size(q[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
			if x + 34.0 + w > size.x - 10.0:
				break
			if q[2] > 0.0:
				if q[2] == 3.0:
					draw_line(Vector2(x, y), Vector2(x + 9, y), q[1], 4.0, true)
					draw_line(Vector2(x + 15, y), Vector2(x + 24, y), q[1], 4.0, true)
				else:
					draw_line(Vector2(x, y), Vector2(x + 24, y), q[1], q[2], true)
			else:
				_star(Vector2(x + 13, y))
			draw_string(f, Vector2(x + 34, y + 7), q[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 21, R.CREAM)
			x += 34.0 + w + 26.0

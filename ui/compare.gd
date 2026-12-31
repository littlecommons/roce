extends RefCounted
## One lap against another: where you win time and where you lose it. A graph,
## the same thing on the road, and one sentence.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const LAPS := preload("res://ui/laps.gd")
const CORNERS := preload("res://ui/corners.gd")
const CORNER := preload("res://ui/corner.gd")
const CHART := preload("res://ui/chart.gd")
const MINE := R.SUN
const OTHER := R.TEAL_TEXT

var host: Node                  # pages open on top of this
var map: Dictionary
var laps: Array = []
var a := {}
var b := {}
var ask_online := false         # laps by other people can be fetched too
var _speed := false
var _in: Control


## `laps`: what there is to choose from. `one` against `two`.
static func add(parent: Node, on: Node, circuit: Dictionary, all: Array, one: Dictionary, two: Dictionary, online := false) -> void:
	var c = new()
	c.host = on
	c.map = circuit
	c.laps = all
	c.a = one
	c.b = two
	c.ask_online = online
	c._in = R.col(parent, 14)
	c._in.set_meta("compare", c)            # lives as long as its page
	R.grow(c._in, true)
	c._draw()


## A good first question: your best lap against the nearest one that beat it,
## or against your own next best.
static func against(one: Dictionary, all: Array) -> Dictionary:
	var out := {}
	for l in all:
		if l["mine"] or l["time"] >= one["time"]:
			continue
		if out.is_empty() or l["time"] > out["time"]:
			out = l
	if out.is_empty():
		var own := all.filter(func(l): return l["mine"] and not is_same(l, one))
		for l in own:
			if l["ship"] != one["ship"]:     # what does the other ship do better?
				return l
		if not own.is_empty():
			return own[-1]
		for l in all:
			if not is_same(l, one):
				return l
	return out


func _draw() -> void:
	R.clear(_in)
	var tall := R.tall(_in)
	if a.is_empty():
		R.words(_in, "drive a lap here, and this page shows you where you win and lose time.", R.T_BODY, R.CREAM)
		return
	var top := BoxContainer.new()
	top.vertical = tall
	top.add_theme_constant_override("separation", 12)
	_in.add_child(top)
	var acts: Control
	_lap(top, a, MINE, func(l): a = l)
	if b.is_empty():
		if ask_online:
			R.button(top, "choose a lap to compare", func(): _choose({}, func(l): b = l), R.NIGHT_UP, Vector2(330, R.TOUCH))
	else:
		R.label(top, "against", R.T_BODY, R.SOFT).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_lap(top, b, OTHER, func(l): b = l)
		acts = R.row(top, 12)
		R.button(acts, "show time" if _speed else "show speed", func():
			_speed = not _speed
			_draw(), R.NIGHT_UP, Vector2(170, R.TOUCH))
	var mark := -1
	var d := LAPS.behind(a, b, map) if not b.is_empty() else PackedFloat32Array()
	if b.is_empty():
		R.words(_in, "one more lap and you can see where you gain and lose.", R.T_BODY, R.CREAM)
	else:
		var off := float(a["time"]) - float(b["time"])
		var it := CORNERS.said(a, b, map)
		mark = it["k"]
		R.words(_in, "%s %s" % ["the same time." if absf(off) < 0.0005 else "%.3f s %s." % [absf(off), "slower" if off > 0.0 else "quicker"],
			it["text"]], R.T_BODY, R.CREAM)
		if mark >= 0:
			R.button(acts, "see corner %d" % (mark + 1), func(): _corner(mark), R.TEAL, Vector2(190, R.TOUCH))
		if tall:
			for c in acts.get_children():
				R.grow(c)

	var two := R.split(_in, 14)
	var road := Road.new(map, d, mark)
	if not b.is_empty():
		road.picked = _corner
	road.custom_minimum_size = Vector2(280, 460 if tall else 180)
	R.grow(road, true)
	road.size_flags_stretch_ratio = 0.72
	two.add_child(road)
	var ch := CHART.new()
	ch.custom_minimum_size = Vector2(300, 460 if tall else 180)
	R.grow(ch, true)
	two.add_child(ch)
	ch.read_at.connect(road.show_at)
	if _speed or b.is_empty():
		var s: Array = [_line(a, "v", MINE, true)]
		if not b.is_empty():
			s.append(_line(b, "v", OTHER, false))
		ch.setup("series", s, {"title": "km/h", "suffix": " km/h", "corners": CORNERS.all(map), "mark": mark, "big": "speed around the lap"})
	else:
		var pts: Array = []
		for i in d.size():
			pts.append({"x": float(i) / LAPS.STOPS, "y": d[i]})
		ch.setup("gap", [{"pts": pts}], {"title": "seconds apart around the lap", "corners": CORNERS.all(map), "mark": mark, "big": "time won and lost",
			"empty": "this lap can't be compared"})


func _corner(k: int) -> void:
	CORNER.open(host, map, a, b, k)


func _line(l: Dictionary, what: String, col: Color, wide: bool) -> Dictionary:
	var pts: Array = []
	var v: PackedFloat32Array = LAPS.along(l, map)[what]
	for i in v.size():
		pts.append({"x": float(i) / LAPS.STOPS, "y": v[i]})
	return {"label": short(l), "color": col, "pts": pts, "wide": wide}


## A name that fits above a graph.
static func short(l: Dictionary) -> String:
	return "%s %s" % ["you" if l["mine"] else l["who"], Game.fmt_time(l["time"])]


func _lap(parent: Node, l: Dictionary, col: Color, put: Callable) -> void:
	var r := R.line(parent, func(): _choose(l, put))
	r.add_theme_constant_override("separation", 12)
	(r.get_parent() as Control).custom_minimum_size.x = 260
	(r.get_parent() as Control).tooltip_text = "choose another lap"
	var bar := P.Glyph.new(func(ci: Control, c: Vector2): ci.draw_style_box(R.flat(col, 4), Rect2(c.x - 4, c.y - 22, 8, 44)))
	bar.custom_minimum_size = Vector2(10, 44)
	r.add_child(bar)
	var v := R.col(r, -6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.grow(v)
	R.label(v, Game.fmt_time(l["time"]), R.T_BODY, R.CREAM, true).add_theme_font_override("font", R.figures(true))
	R.label(v, String(l["name"]).trim_prefix("your ").replace(" best with ", " best, ").replace("best with ", "best, ") if l["mine"] else l["name"], R.T_SMALL, R.SOFT).clip_text = true
	var down := P.Glyph.new(func(ci: Control, c: Vector2):
		ci.draw_polyline(PackedVector2Array([c + Vector2(-9, -4), c + Vector2(0, 5), c + Vector2(9, -4)]), R.SOFT, 4.0, true))
	down.custom_minimum_size = Vector2(24, 24)
	down.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.add_child(down)


func _choose(now: Dictionary, put: Callable) -> void:
	var online := Callable()
	if ask_online:
		online = func():
			var i := Game.MAPS.find_custom(func(m): return m["name"] == map["name"])
			load("res://ui/best_times.gd").open(host, i, func():
				Game.load_dl_ghost(map["name"])
				Game.dl_ghost_mine = false
				var new := LAPS._ghost(Game.dl_ghost, Game.dl_ghost_who)
				laps.append(new)
				put.call(new)
				_draw())
	pick(host, "which lap?", laps, now, func(l):
		put.call(l)
		_draw(), online)


# --- Choosing a lap -------------------------------------------------------------------

## A page with laps to choose from: whose, which ship, the time, and how far that
## is from your best.
static func pick(on: Node, title: String, all: Array, now: Dictionary, cb: Callable, online := Callable()) -> void:
	var pg := R.over(on, title)
	if online.is_valid():
		R.button(pg["head"], "someone else's lap", func():
			pg["close"].call()
			online.call(), R.NIGHT_UP, Vector2(270, R.TOUCH))
	var v := R.col(R.scroll(pg["body"]), 10)
	R.grow(v)
	var best := INF
	for l in all:
		if l["mine"]:
			best = minf(best, l["time"])
	if all.is_empty():
		R.words(v, "no laps here yet.")
	var sorted := all.duplicate()
	sorted.sort_custom(func(x, y): return x["time"] < y["time"])
	for l in sorted:
		var on_now: bool = not now.is_empty() and is_same(l, now)
		var ink := R.NIGHT if on_now else R.CREAM
		var r := R.line(v, func():
			pg["close"].call()
			cb.call(l), R.TOUCH, R.CREAM if on_now else R.NIGHT_UP)
		var s := P.Ship.new(l["ship"], 52)
		s.ring = false
		r.add_child(s)
		var bits := [[l["name"], true], ["" if best == INF else ("your best" if l["mine"] and l["time"] == best else CHART.signed(l["time"] - best, 3)), false], [Game.fmt_time(l["time"]), false]]
		for q in bits:
			var lb := R.label(r, "" if q[0] == "your best" else q[0], R.T_BODY, ink if q[1] or q == bits[2] else ink.lerp(R.NIGHT_UP, 0.25))
			lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			lb.add_theme_font_override("font", R.figures(q == bits[2]))
			if q[1]:
				lb.clip_text = true
				R.grow(lb)
			else:
				lb.custom_minimum_size.x = 110
				lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


# --- The road -------------------------------------------------------------------------

## The circuit, coloured where the time goes. Slower is also thicker, so nobody
## has to tell the two colours apart.
class Road extends Control:
	var m: Dictionary
	var d: PackedFloat32Array
	var at := -1.0
	var mark := -1                   # this corner's number stands out
	var heat: Array = []             # seconds lost in each corner, when it is about habits
	var picked := Callable()         # called with the corner somebody touched
	var _spots := {}                 # corner -> where it is on the screen
	func _init(map_: Dictionary, behind: PackedFloat32Array, stands_out := -1) -> void:
		m = map_
		d = behind
		mark = stands_out
		mouse_filter = Control.MOUSE_FILTER_PASS
		resized.connect(queue_redraw)
	func _gui_input(e: InputEvent) -> void:
		if not picked.is_valid() or not e is InputEventMouseButton or e.button_index != MOUSE_BUTTON_LEFT or e.pressed:
			return
		var best := -1
		for k in _spots:
			if best < 0 or e.position.distance_to(_spots[k]) < e.position.distance_to(_spots[best]):
				best = k
		if best >= 0 and e.position.distance_to(_spots[best]) < 70.0:
			Sfx.ui()
			accept_event()
			picked.call(best)
	func show_at(x: float) -> void:
		at = x
		queue_redraw()
	func _draw() -> void:
		draw_style_box(R.flat(R.NIGHT_UP, 24), Rect2(Vector2.ZERO, size))
		if size.x < 60.0 or size.y < 60.0:
			return
		var foot := 34.0 if not d.is_empty() else 0.0
		var p := Game.map_outline(m, size - Vector2(0, foot), 40.0)
		var n := p.size()
		var loop := p.duplicate()
		loop.append(p[0])
		draw_polyline(loop, R.NIGHT_LINE, 7.0, true)
		if not d.is_empty():
			var rate: Array = []
			var most := 0.0
			var k: int = d.size() - 1
			for i in n:
				var j := i * k / n
				var hi := mini(k, j + 6)
				var lo := maxi(0, j - 6)
				rate.append((d[hi] - d[lo]) * 12.0 / (hi - lo))
				most = maxf(most, absf(rate[i]))
			var least := maxf(0.004, most * 0.25)
			var i := 0
			while i < n:
				var kind := 0 if absf(rate[i]) < least else signi(int(signf(rate[i])))
				var run := PackedVector2Array([p[i]])
				while i < n and (0 if absf(rate[i]) < least else int(signf(rate[i]))) == kind:
					i += 1
					run.append(p[i % n])
				if kind != 0:
					draw_polyline(run, R.PINK if kind > 0 else R.TEAL_TEXT, 14.0 if kind > 0 else 8.0, true)
			var f := R.figures()
			var x := size.x * 0.5 - 128.0
			for q in [[R.PINK, 14.0, "slower"], [R.TEAL_TEXT, 8.0, "quicker"]]:
				draw_line(Vector2(x, size.y - 24), Vector2(x + 28, size.y - 24), q[0], q[1], true)
				draw_string(f, Vector2(x + 38, size.y - 17), q[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 21, R.CREAM)
				x += 138.0
		if not heat.is_empty():          # the more it costs, the thicker
			var top := maxf(0.02, heat.max())
			for k in heat.size():
				var c: Dictionary = CORNERS.all(m)[k]
				if heat[k] < maxf(0.01, top * 0.25):
					continue
				var run := PackedVector2Array()
				for i in range(int(c["from"] * n), int(c["to"] * n) + 1):
					run.append(p[i % n])
				if run.size() > 1:
					draw_polyline(run, R.PINK, lerpf(8.0, 20.0, heat[k] / top), true)
		# The line, and each corner's number beside it. The one that matters first,
		# then as many as fit.
		var nr := (p[1] - p[-1]).normalized().orthogonal() * 15.0
		draw_line(p[0] - nr, p[0] + nr, R.CREAM, 5.0, true)
		var font := R.figures(true)
		var all := CORNERS.all(m)
		var order := range(all.size())
		if mark >= 0:
			order.erase(mark)
			order.push_front(mark)
		var taken: Array = []
		_spots.clear()
		for k in order:
			var h := int(all[k]["mid"] * n) % n
			_spots[k] = p[h]
			var side := (p[(h + 1) % n] - p[(h - 1 + n) % n]).normalized().orthogonal() * (30.0 if k == mark else 24.0)
			var spot := p[h] + side if _room(p, p[h] + side) > _room(p, p[h] - side) else p[h] - side
			if k != mark and (_room(p, spot) < 15.0 * 15.0 or taken.any(func(q): return absf(q.x - spot.x) < 27.0 and absf(q.y - spot.y) < 23.0)):
				continue
			taken.append(spot)
			if k == mark:
				draw_circle(spot, 18.0, R.CREAM, true, -1.0, true)
			draw_string(font, spot + Vector2(-20, 7), str(k + 1), HORIZONTAL_ALIGNMENT_CENTER, 40, 21, R.NIGHT if k == mark else R.CREAM)
		if at >= 0.0:
			var o := p[clampi(int(at * n), 0, n - 1)]
			draw_circle(o, 12.0, R.NIGHT, true, -1.0, true)
			draw_circle(o, 9.0, R.CREAM, true, -1.0, true)
	## How far a place is from the road.
	func _room(p: PackedVector2Array, q: Vector2) -> float:
		var best := INF
		for o in p:
			best = minf(best, o.distance_squared_to(q))
		return best

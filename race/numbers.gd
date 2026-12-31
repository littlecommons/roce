extends Control
## The numbers while you drive: a card on the left with your lap, and a list on the
## right with the others. Both keep their place. What moves is their ground: it
## opens up while a ship or your road is under it.

const R := preload("res://ui/roce.gd")
const OTHERS := preload("res://ui/others.gd")
const PURPLE := Color("c3a6ff")    # best of all
const TEAL := R.TEAL_TEXT          # your own best
const SLOW := Color("51467c")      # neither
const QUIET := Color("cdc4d3")

const CARD_W := 372.0
const ROW := 27.0
const HEAD := 34.0
const ZOOM := 0.76                 # the camera at racing speed
const SEES := 760.0                # the road of about the next second
const PACE := 600.0

var g
var kind := "race"
var card := Rect2()
var list := Rect2()                # as it is now
var lap: Label                     # time trial: the lap clock is the big number
var fits := ""                     # for the middle of the screen

var _card := Control.new()
var _list := Control.new()
var _full := Rect2()               # the list with everybody in it
var _say := {}                     # what the card says
var _rows: Array = []              # {place, name, col, you, v, note}
var _head := ""
var _foot := ""                    # a line under the list
var _order: Array = []             # who is where, as last shown
var _under := {}                   # which steps of the road lead under "card", "list" and "full"
var _held := {"card": 0.0, "list": 0.0}      # a ship was under it a moment ago
var _open := {"card": 0.0, "list": 0.0}      # 0 its own ground, 1 see-through
var _short := 0.0                  # 1: only the leader and who you are fighting
var _tick := 0


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	for c in [_card, _list]:
		c.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(c)
	_card.draw.connect(_draw_card)
	_list.draw.connect(_draw_list)


func build() -> void:
	if kind == "trial":
		lap = R.label(self, Game.fmt_time(0.0), 56, R.CREAM, true)
		lap.add_theme_font_override("font", R.figures(true))
		lap.add_theme_color_override("font_outline_color", R.NIGHT)
		lap.add_theme_constant_override("outline_size", 12)


## `left` and `right` are the edges the screen allows, `under` is where the map ends.
func seat(left: float, right: float, top: float, under: float) -> void:
	size = get_viewport_rect().size
	card = Rect2(left, top, CARD_W, 252)
	var w := 290.0 if kind == "race" else 262.0
	if kind == "quali" and g.racers.any(func(r): return OTHERS.shown(r["name"]).length() > 6):      # people, on wi-fi
		w = 310.0
	var many: int = maxi(2, g.racers.size()) if kind != "trial" else 5
	_full = Rect2(right - w, under, w, HEAD + 10.0 + many * ROW + (57.0 if kind == "race" else (32.0 if kind == "quali" else 0.0)))
	list = _full
	if lap:
		lap.position = Vector2(left + 18, top - 4)
	_under = {"card": _leads_under(card, 1.0), "list": _leads_under(_full, 1.0), "full": _leads_under(_full, 3.0)}
	_card.queue_redraw()
	_list.queue_redraw()


## Which steps of the road have the next second of road under this box. Known
## before the start, so it changes at the same places every lap, and never for
## less than about `rest` seconds.
func _leads_under(box: Rect2, rest: float) -> PackedByteArray:
	var pts: PackedVector2Array = g.track.get_centerline()
	var n := pts.size()
	var step: float = maxf(1.0, pts[0].distance_to(pts[1]))
	var mid := size * 0.5
	var many := ceili(SEES / step)
	var hop := maxi(1, many / 16)
	var out := PackedByteArray()
	out.resize(n)
	for i in n:
		var hits := 0
		var all := 0
		for k in range(maxi(1, int(110.0 / step)), many, hop):
			all += 1
			if box.has_point((pts[(i + k) % n] - pts[i]) * ZOOM + mid):
				hits += 1
		out[i] = 1 if hits > all * 0.12 else 0
	var need := int(rest * PACE / step)
	return _calm(_calm(out, 1, need * 2 / 3), 0, need)


## Stretches of `what` shorter than `need` go: a short 1 grows to that length, a
## short 0 between two others becomes part of them.
static func _calm(road: PackedByteArray, what: int, need: int) -> PackedByteArray:
	var n := road.size()
	var from := -1
	for i in n:
		if road[i] == 1 and road[i - 1] == 0:
			from = i
			break
	if from < 0:
		return road
	var out := road.duplicate()
	var k := 0
	while k < n:
		var is_on := road[(from + k) % n]
		var end := k
		while end < n and road[(from + end) % n] == is_on:
			end += 1
		if is_on == what and end - k < need:
			for b in (range(k - (need - end + k), end) if what == 1 else range(k, end)):       # early, never late
				out[posmod(from + b, n)] = 1
		k = end
	return out


# --- What they say -----------------------------------------------------------------

func update(order: Array, i: int, me: Dictionary) -> void:
	var now := order.map(func(r): return r["driver_id"])
	var moved := now != _order               # a place changed: card and list say so together
	_order = now
	_tick += 1
	if _tick % 6 != 1 and not moved:
		return
	_say = _your_lap(order, i, me)
	var h: float = 84.0 + _say["lines"].size() * 31.0 + 70.0 + _say["know"].size() * 29.0 + 12.0
	if h != card.size.y:
		card.size.y = h
		_under["card"] = _leads_under(card, 1.0)
	_card.queue_redraw()
	if _tick % 18 == 1 or moved:             # slow enough to read the last digit
		match kind:
			"race": _race_rows(order, i)
			"quali": _quali_rows(order, i)
			"trial": _trial_rows()
		_list.queue_redraw()


## How far into the lap a forecast may be believed, measured on 358 laps: eight
## of ten ended within this many seconds of it. INF: too early to say anything.
static func unsure(done: float) -> float:
	return INF if done < 0.5 else (0.31 if done < 0.6 else (0.26 if done < 0.7 else (0.16 if done < 0.8 else (0.11 if done < 0.9 else 0.05))))


## The lap time you are heading for, INF while it is too early.
func heading(me: Dictionary) -> float:
	var off: float = g.gap_to_best()
	if off >= INF or bool(me.get("skip_lap", false)) or unsure(float(me["prev_s"])) >= INF:
		return INF
	return float(g._rec["best_lap"]) + off


static func about(v: float, sure: float) -> String:
	return "%.2f" % v if sure <= 0.11 else "%.1f" % v


func _your_lap(order: Array, i: int, me: Dictionary) -> Dictionary:
	var best := float(g._rec["best_lap"])
	var out := {"lines": [], "know": [], "off": g.gap_to_best(), "parts": _parts(me), "place": i + 1, "many": order.size()}
	var done := float(me["prev_s"])
	var sure := unsure(done)
	var to := heading(me)
	fits = ""
	match kind:
		"quali":
			var mine := float(me["best_lap"])
			out["ranked"] = mine < INF
			var goal := INF if i == 0 and mine < INF else float(order[maxi(0, i - 1) if mine < INF else 0]["best_lap"])
			var at := R.ordinal(i if mine < INF else 1)
			var need := "beat %s for %s" % [Game.fmt_time(goal), at] if goal < INF else ("nobody is quicker" if mine < INF else "no lap yet")
			if to >= INF or g._quali_left <= 0.0 and me["finished"]:
				out["lines"] = [[need, R.CREAM, true], ["", R.CREAM, false]]
			else:
				var would := 1
				for r in order:
					if not r["is_player"] and float(r["best_lap"]) < minf(to, mine):
						would += 1
				var near := goal < INF and absf(to - goal) < sure
				var verdict := "near %s" % at if near else ("still %s" if would == i + 1 and mine < INF else "%s") % R.ordinal(would)
				out["lines"] = [["this lap: %s, %s" % [about(to, sure), verdict], TEAL if to < mine and not near else R.CREAM, true],
					[need if near or goal >= INF or to < goal else "%s too slow for %s" % [about(to - goal, sure), at], R.CREAM, false]]
			fits = _laps_left(me, mine, to)
		"trial":
			out["lines"] = [["heading for %s" % about(to, sure) if to < INF else ("beat %s" % Game.fmt_time(best) if best < INF else "no lap yet"),
				TEAL if to < best - sure else R.CREAM, true]]
			if not g._tt_laps.is_empty():
				var last := float(g._tt_laps[-1])
				fits = "last %s, %s" % [Game.fmt_time(last), "your best" if last <= best + 0.0005 else "%s to your best" % signed(last - best)]
		"race":
			var more: int = g._laps - mini(int(me["lap"]) + 1, g._laps)
			fits = "%d more after this" % more if more > 0 else ""
	if best < INF:
		out["know"].append(["your best %s" % Game.fmt_time(best), TEAL])
	if kind == "race" and not (me["lap_times"] as Array).is_empty():
		out["know"].append(["last lap %s" % Game.fmt_time(me["lap_times"][-1]), SLOW.lightened(0.2)])
	var rec := _record()
	if rec != "":
		out["know"].append([rec, PURPLE])
	if g._daily_text != "":
		out["know"].append([g._daily_text.replace("today's best", "today"), R.SUN if g._daily_text.begins_with("today") else QUIET])
	return out


## How many laps still fit: a lap that has begun counts, also after the clock.
## Too close to call says nothing.
func _laps_left(me: Dictionary, mine: float, to: float) -> String:
	if g._quali_over or bool(me.get("skip_lap", false)) or mine >= INF:
		return ""
	var line: float = g._quali_left - maxf(0.0, (to if to < INF else mine) - (g.race_time - float(me["last_cross"])))
	var least := 0.3 if to < INF else 0.6
	if line < -least:
		return "your last lap"
	return "" if line < least else "this lap and %d more" % (1 + int((line - least) / mine))


func _record() -> String:
	if g._wr_who != "":
		return "record %s, %s" % [Game.fmt_time(g._wr_time), g._wr_who]
	if float(g._rec["any_best_lap"]) < float(g._rec["best_lap"]):      # a rival's, on this device
		return "record %s, %s" % [Game.fmt_time(g._rec["any_best_lap"]), String(g._rec["any_name"])]
	return ""


## The lap in four parts. The whole lap stays a moment longer.
func _parts(me: Dictionary) -> Array:
	var out: Array = []
	var away := bool(me.get("skip_lap", false)) or int(me["lap"]) < 0
	var on := int(me["zone"])
	var whole: bool = on == 0 and g._lap_flash > 0.0
	for z in g.ZONES:
		var done: bool = not away and (whole or z < on) and float(g.p_splits[z]) >= 0.0
		out.append({"t": float(g.p_splits[z]) if done else INF, "off": float(g.p_off[z]), "how": int(g.p_how[z]) if done else 0,
			"best": float(g._rec["zone_best"][z]), "run": clampf(float(me["prev_s"]) * g.ZONES - z, 0.0, 1.0) if z == on and not away and not done else 0.0})
	return out


func tints() -> Array:
	return [] if _say.is_empty() else _say["parts"].map(func(p): return PURPLE if p["how"] == 2 else (TEAL if p["how"] == 1 else null))


func _row(k: int, r: Dictionary, you: bool, v: String, note := "") -> Dictionary:
	return {"place": k + 1, "name": "you" if you else OTHERS.shown(r["name"]), "col": R.SUN if you else r["color"], "you": you, "v": v, "note": note}


func _quali_rows(order: Array, i: int) -> void:
	_head = "gap to 1st"
	_rows.clear()
	var first := float(order[0]["best_lap"])
	for k in order.size():
		var b := float(order[k]["best_lap"])
		var beat := "beat %s" % Game.fmt_time(b) if k == i - 1 and float(order[i]["best_lap"]) < INF else ""
		_rows.append(_row(k, order[k], k == i, "no lap" if b >= INF else (Game.fmt_time(b) if k == 0 else "+%.3f" % (b - first)), beat))


func _race_rows(order: Array, i: int) -> void:
	_head = "seconds to you"
	_rows.clear()
	for k in order.size():
		var r: Dictionary = order[k]
		if k == i:
			_rows.append(_row(k, r, true, ""))
			continue
		var a: Dictionary = r if k < i else order[i]
		var b: Dictionary = order[i] if k < i else r
		var far: int = g.gaps.laps(a, b)
		var v: float = g.gaps.apart(a, b, g.race_time)
		var note := ""
		if absi(k - i) == 1 and far == 0:
			var c: float = g.gaps.closer(r["driver_id"], -v if k < i else v, g.race_time)
			if c < INF:
				note = "same as 5 s ago" if absf(c) < 0.03 else "%.2f %s in 5 s" % [absf(c), "closer" if c > 0.0 else "further"]
		_rows.append(_row(k, r, false, "%d lap%s" % [far, "" if far == 1 else "s"] if far > 0 else ("%.2f" % v if v < INF else "–"), note))


## Your last laps, and the corner that cost the last one most.
func _trial_rows() -> void:
	_head = "your laps, to your best"
	_rows.clear()
	var best := float(g._rec["best_lap"])
	var n: int = g._tt_laps.size()
	for k in range(maxi(0, n - 5), n):
		var v := float(g._tt_laps[k])
		var top := v <= best + 0.0005
		_rows.append({"place": k + 1, "name": Game.fmt_time(v), "col": TEAL if top else SLOW.lightened(0.2), "you": false, "v": "best" if top else "+%.3f" % (v - best), "note": ""})
	_foot = "corner %d cost you %.2f last lap" % [g._lap_cost["k"] + 1, g._lap_cost["loss"]] if not g._lap_cost.is_empty() else ""


static func signed(v: float, places := 2) -> String:
	var least := 0.5 * pow(10.0, -places)
	return ("+" if v >= least else ("−" if v <= -least else "")) + String.num(absf(v), places).pad_decimals(places)


# --- Opening up --------------------------------------------------------------------

func _process(dt: float) -> void:
	if not is_visible_in_tree() or _say.is_empty() or get_tree().paused:
		return
	var me: Dictionary = g._player_entry()
	if me.is_empty():
		return
	var on := int(me["track_idx"])
	for box in ["card", "list"]:
		_held[box] = maxf(0.0, _held[box] - dt)
	for r in g.racers:
		if r["is_player"] or not is_instance_valid(r["node"]):
			continue
		var at: Vector2 = r["node"].get_global_transform_with_canvas().origin
		if card.grow(16).has_point(at):
			_held["card"] = 0.6
		if list.grow(16).has_point(at):
			_held["list"] = 0.6
	var quick := 1000.0 if R.calm() else dt
	for box in ["card", "list"]:
		var want := 1.0 if _held[box] > 0.0 or _under[box][on] == 1 else 0.0
		if _open[box] != want:
			_open[box] = move_toward(_open[box], want, quick * 5.0)
			(_card if box == "card" else _list).queue_redraw()
	var few := 1.0 if kind == "race" and _rows.size() > 4 and _under["full"][on] == 1 else 0.0
	if _short != few:
		_short = move_toward(_short, few, quick * 2.5)
		_list.queue_redraw()


# --- Drawing -----------------------------------------------------------------------

## Words on the card or the list. Over the open road they bring a dark edge.
func _text(ci: Control, s: String, x: float, y: float, px: int, col: Color, bold := false, al := 0, open := 0.0) -> float:
	var f := R.figures(bold)
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var at := Vector2(x - (w * 0.5 if al == 1 else (w if al == 2 else 0.0)), y)
	if open > 0.0 and col.get_luminance() > 0.2:
		ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 14, Color(R.NIGHT, open * col.a))
	ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	return w


static func fit(s: String, px: int, bold: bool, room: float) -> String:
	var f := R.figures(bold)
	if f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= room:
		return s
	while s.length() > 1 and f.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > room:
		s = s.left(-1).strip_edges()
	return s + "…"


func _ground(ci: Control, r: Rect2, radius: int, open: float) -> void:
	ci.draw_style_box(R.flat(Color(R.NIGHT, lerpf(0.9, 0.34, open)), radius), r)


func _draw_card() -> void:
	if _say.is_empty():
		return
	var ci := _card
	var o: float = _open["card"]
	_ground(ci, card, 22, o)
	var x := card.position.x + 18
	var r := card.end.x - 18
	var y := card.position.y
	if kind != "trial" and _say.get("ranked", true):
		var w := _text(ci, R.ordinal(_say["place"]), x, y + 60, 56, R.SUN if _say["place"] == 1 else R.CREAM, true, 0, o)
		if kind == "race" and _say["many"] > 1:
			_text(ci, "of %d" % _say["many"], x + w + 10, y + 60, 26, R.CREAM, false, 0, o)
	var off: float = _say["off"]
	if off < INF:
		_text(ci, signed(off), r, y + 42, 36, TEAL if off <= -0.005 else R.CREAM, true, 2, o)
		_text(ci, "to your best", r, y + 68, 22, QUIET, false, 2, o)
	y += 104
	for l in _say["lines"]:
		_text(ci, fit(l[0], 27 if l[2] else 26, l[2], r - x), x, y, 27 if l[2] else 26, l[1], l[2], 0, o)
		y += 31
	y -= 22
	var bw := (r - x - 18.0) / 4.0
	for z in 4:
		_draw_part(ci, _say["parts"][z], z, Rect2(x + z * (bw + 6.0), y + 4, bw, 60), o)
	y += 94
	for k in _say["know"]:
		ci.draw_circle(Vector2(x + 7, y - 7), 6.0, k[1], true, -1.0, true)
		_text(ci, fit(k[0], 24, false, r - x - 22), x + 22, y, 24, R.CREAM, false, 0, o)
		y += 29


## A thin line in the colour you earned, your time under it, and how far off your
## best there. Still to come: the time to beat.
func _draw_part(ci: Control, p: Dictionary, z: int, r: Rect2, o: float) -> void:
	var c := r.get_center().x
	var y := r.position.y
	var bar := Rect2(r.position, Vector2(r.size.x, 9))
	if o > 0.0:                                # a dark edge over the open road
		ci.draw_style_box(R.flat(Color(R.NIGHT, o), 6), bar.grow(3))
	if p["t"] < INF:
		var col: Color = PURPLE if p["how"] == 2 else (TEAL if p["how"] == 1 else SLOW.lightened(0.2))
		ci.draw_style_box(R.flat(col, 4), bar)
		_text(ci, _short_time(p["t"]), c, y + 35, 26, R.CREAM, true, 1, o)
		if is_finite(p["off"]):
			_text(ci, signed(p["off"], 3), c, y + 59, 22, col if p["how"] > 0 else R.CREAM, false, 1, o)
		return
	ci.draw_style_box(R.flat(R.NIGHT_LINE, 4), bar)
	if p["run"] > 0.0:
		ci.draw_style_box(R.flat(R.SOFT, 4), Rect2(bar.position, Vector2(maxf(9.0, bar.size.x * p["run"]), 9)))
	var tone: Color = R.CREAM if p["run"] > 0.0 else QUIET
	if p["best"] < INF:
		_text(ci, "beat", c, y + 34, 22, tone, false, 1, o)
		_text(ci, _short_time(p["best"]), c, y + 59, 26, tone, false, 1, o)
	else:
		_text(ci, "part %d" % (z + 1), c, y + 35, 22, tone, false, 1, o)


static func _short_time(t: float) -> String:
	return ("%.3f" if t < 10.0 else "%.2f") % t


## Everybody, or on a stretch of road that runs under it only the leader and who
## you are fighting. Your own row never moves for that.
func _draw_list() -> void:
	var n := _rows.size()
	if n == 0 or kind == "quali" and Prefs.quali_hide_board:
		return
	var ci := _list
	var o: float = _open["list"]
	var me := _rows.find_custom(func(r): return r["you"])
	var s := _short * _short * (3.0 - 2.0 * _short) if kind == "race" and n > 4 else 0.0
	var tops: Array = []
	var tall: Array = []
	var y := _full.position.y + HEAD
	for r in _rows:
		tops.append(y)
		tall.append(ROW + (25.0 if _wide(r, me) else 0.0) + (7.0 if r["you"] else 0.0))
		y += tall[-1]
	var from := _full.position.y
	var to := y + 10.0
	if s > 0.0:
		var a := maxi(0, me - 1)
		var b := mini(n - 1, me + 1)
		if a > 0:                                  # the leader comes down to them
			tops[0] = lerpf(tops[0], tops[a] - ROW, s)
		from = lerpf(from, tops[0] - HEAD if a > 0 else tops[a] - HEAD, s)
		to = lerpf(to, tops[b] + tall[b] + 10.0, s)
	list = Rect2(_full.position.x, from, _full.size.x, to - from)
	_ground(ci, list, 18, o)
	var x := list.position.x
	var w := list.size.x
	_text(ci, _head, x + w - 16, from + 26, 22, QUIET, false, 2, o)
	for k in n:
		var r: Dictionary = _rows[k]
		var keep := k == 0 or absi(k - me) <= 1
		var see := 1.0 if keep else clampf(1.0 - 2.0 * s, 0.0, 1.0)
		if see <= 0.0:
			continue
		var top: float = tops[k]
		var ink: Color = R.CREAM
		var px := 24
		var base := top + 21.0
		if r["you"]:
			ci.draw_style_box(R.flat(Color(R.CREAM, 1.0 - o), 9), Rect2(x + 6, top, w - 12, tall[k]))
			if o > 0.0:
				var edge := R.flat(Color(R.NIGHT, 0.0), 9)
				edge.set_border_width_all(3)
				edge.border_color = Color(R.CREAM, o)
				ci.draw_style_box(edge, Rect2(x + 6, top, w - 12, tall[k]))
			ink = R.NIGHT if o < 0.5 else R.CREAM       # never something in between
			base += 4.0
			px = 27
		elif _wide(r, me):
			ci.draw_style_box(R.flat(Color(R.NIGHT_UP, 0.7 * (1.0 - o)), 9), Rect2(x + 6, top + 1, w - 12, tall[k] - 2))
			base += 2.0
			px = 27
		ink.a = see
		var bold: bool = r["you"] or r["note"] != ""
		_text(ci, str(r["place"]), x + 32, base, px, Color(R.SUN, see) if r["place"] == 1 and not r["you"] and kind != "trial" else ink, r["you"], 1, o)
		ci.draw_circle(Vector2(x + 53, base - 8), 7.5, Color(R.NIGHT, o * see), true, -1.0, true)
		ci.draw_circle(Vector2(x + 53, base - 8), 5.5, Color(r["col"], see), true, -1.0, true)
		var vw := _text(ci, r["v"], x + w - 16, base, px, ink, bold, 2, o)
		_text(ci, fit(r["name"], px, r["you"], w - 66 - 28 - vw), x + 66, base, px, ink, r["you"], 0, o)
		if r["note"] != "":
			_text(ci, r["note"], x + 66, base + 23, 22, Color(R.CREAM, see), false, 0, o)
	if _foot != "":
		_text(ci, _foot, x + w, to + 28, 24, R.CREAM, false, 2, 1.0)


## A row with a second line. In a race the two beside you always have the room for
## it, so nothing jumps when the words come and go.
func _wide(r: Dictionary, me: int) -> bool:
	return r["note"] != "" if kind != "race" else absi(int(r["place"]) - 1 - me) == 1

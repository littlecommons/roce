extends Control
## Your laps: every circuit, every ship, and everything together. Big things
## first, details one tap deeper. Nothing here is estimated.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const CHART := preload("res://ui/chart.gd")
const CUPS := preload("res://ui/cup_hub.gd")
const LAPS := preload("res://ui/laps.gd")
const COMPARE := preload("res://ui/compare.gd")
const CORNERS := preload("res://ui/corners.gd")
const CORNER := preload("res://ui/corner.gd")

var _recs: Dictionary = {}
var _tab := 0
var _body: Control
var _more := 0            # which part of a circuit's page
var _which: Button              # says which laps the page is about
var _choose := Callable()
var _daily := true               # progress: one mark a day, not one a lap
var _ship := -1           # laps of one ship only, -1 = all
var _kind := 0            # 0 every lap, 1 time trial, 2 races and qualifying


func _ready() -> void:
	Sfx.music(true)
	for m in Game.MAPS:
		_recs[m["name"]] = Game.load_rec(m["name"])
	var pg := R.page(self, "your laps", func(): get_tree().change_scene_to_file("res://main_menu.tscn"))
	var hold := R.col(pg["body"], 0)
	R.choice(hold, ["circuits", "ships", "all together"], _tab, func(i):
		_tab = i
		_show(), 170.0)
	_body = R.col(pg["body"], 14)
	R.grow(_body, true)
	_show()


func _show() -> void:
	R.clear(_body)
	[_circuits, _ships, _all][_tab].call()


## The name in a record file: "YOU" is you.
static func who(n: String) -> String:
	return "you" if n == "YOU" else n


static func level_tag(d: int) -> String:
	return " (level %d)" % (d + 1) if d >= 0 else ""


# --- Circuits ---------------------------------------------------------------------------

func _circuits() -> void:
	var v := R.col(R.scroll(_body), 10)
	R.grow(v)
	var order := range(Game.MAPS.size())       # the ones you drive most come first
	var laps := func(i): return int(_recs[Game.MAPS[i]["name"]]["p_laps"])
	order.sort_custom(func(x, y): return laps.call(x) > laps.call(y) if laps.call(x) != laps.call(y) else x < y)
	for i in order:
		var m: Dictionary = Game.MAPS[i]
		var rec: Dictionary = _recs[m["name"]]
		var r := R.line(v, func(): _circuit(i), 104)
		var t := P.Track.new(m, R.CREAM, 6.0)
		t.custom_minimum_size = Vector2(120, 80)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(t)
		_pair(r, String(m["name"]), many(laps.call(i), "lap") if laps.call(i) > 0 else "not driven yet", 180)
		_pair(r, P.lap(rec["best_lap"], "–"), "your best", 130)
		var rn := who(String(rec["any_name"]))
		_pair(r, P.lap(rec["any_best_lap"], "–"), "record, by %s" % rn if rn != "" else "no record yet", 190)
		var s := Spark.new(rec["history"])
		s.custom_minimum_size = Vector2(150, 60)
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(s)
		var a := P.arrow(1.0)
		a.custom_minimum_size.x = 30
		r.add_child(a)


static func many(n: int, what: String) -> String:
	return "%d %s%s" % [n, what, "" if n == 1 else "s"]


## Your last laps, small: is it going down?
class Spark extends Control:
	var t: Array = []
	func _init(history: Array) -> void:
		t = history.slice(-20).map(func(h): return float(h["t"]))
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		if t.size() < 4:
			return
		var s := t.duplicate()
		s.sort()
		var lo: float = s[0]
		var hi: float = maxf(lo + 0.05, minf(s[-1], s[s.size() / 2] + (s[s.size() / 2] - lo) * 2.5))
		var way := PackedVector2Array()
		for i in t.size():
			way.append(Vector2(6 + i * (size.x - 12) / (t.size() - 1), 6 + (hi - minf(t[i], hi)) / (hi - lo) * (size.y - 12)))
		draw_polyline(way, R.SOFT, 3.0, true)
		draw_circle(way[t.find(lo)], 6.0, R.SUN, true, -1.0, true)


func _pair(r: Node, top: String, under: String, w: float) -> void:
	var v := R.col(r, -4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.custom_minimum_size.x = w
	R.grow(v)
	R.label(v, top, R.T_BODY, R.CREAM, true).add_theme_font_override("font", R.figures(true))
	if under != "":
		R.label(v, under, R.T_SMALL, R.SOFT).clip_text = true


func _circuit(i: int, tab := 0) -> void:
	var m: Dictionary = Game.MAPS[i]
	var pg := R.over(self, String(m["name"]))
	R.button(pg["head"], "everyone's times", func():
		load("res://ui/best_times.gd").open(self, i), R.NIGHT_UP, Vector2(240, R.TOUCH))
	R.button(pg["head"], "drive here", func(): _drive(m), R.SUN, Vector2(180, R.TOUCH))
	var hold := R.col(pg["body"], 0)
	var page := {}
	var tabs := R.choice(hold, ["best", "corners", "progress", "compare laps", "ships"], tab, func(k):
		_more = k
		page["draw"].call(), 130.0)
	_which = R.button(tabs[0].get_parent(), "", func(): _choose.call(), R.NIGHT, Vector2(150, R.TOUCH))
	_which.name = "Which"
	_more = tab
	_ship = -1
	_kind = 0
	var body := R.col(pg["body"], 14)
	R.grow(body, true)
	page["draw"] = func():
		R.clear(body)
		_which.visible = false
		[_best, _corners, _progress, _compare, _by_ship][_more].call(body, m, _recs[m["name"]], page["draw"])
	page["draw"].call()


func _drive(m: Dictionary) -> void:
	Prefs.last_map = String(m["name"])
	load("res://ui/setup.gd").kind = "trial"
	get_tree().change_scene_to_file("res://ui/setup.tscn")


## The numbers that matter, on one page.
func _best(body: Node, _m: Dictionary, rec: Dictionary, _again: Callable) -> void:
	var two := R.split(body)
	var a := R.area(two)
	var best := float(rec["best_lap"])
	var record := float(rec["any_best_lap"])
	var mine: bool = String(rec["any_name"]) == "YOU"
	R.label(a, "your best lap", R.T_SMALL, R.SOFT)
	R.label(a, P.lap(best), 60, R.CREAM, true)
	if best < INF:
		if int(rec["best_class"]) >= 0:
			R.label(a, "with %s" % P.ship_name(int(rec["best_class"])), R.T_BODY)
		R.gap(a, 4)
	if record < INF and not mine:
		R.words(a, "the record here is %s, by %s%s%s" % [Game.fmt_time(record), who(String(rec["any_name"])), level_tag(int(rec.get("any_diff", -1))),
			". you are %.3f away." % (best - record) if best < INF else "."], R.T_BODY, R.SUN)
	elif record < INF:
		R.words(a, "the record on this device, too.", R.T_BODY, R.SUN)
	var h: Array = rec["history"]
	if h.size() >= 5:
		var u := usual(h)
		R.words(a, "usually %s, give or take %.2f." % [Game.fmt_time(u.x), u.y], R.T_BODY, R.CREAM)
	if int(rec["p_laps"]) > 0:
		R.label(a, "%s, %s, %s" % [many(int(rec["p_laps"]), "lap"), many(int(rec["p_races"]), "race"), many(int(rec["p_wins"]), "win")], R.T_BODY, R.SOFT)
	var b := R.area(two)
	R.label(b, "your best in each part of the lap", R.T_SMALL, R.SOFT)
	var rows: Array = []
	var ideal := 0.0
	for z in 4:
		var you := float(rec["zone_best"][z])
		var top := float(rec["any_zone_best"][z])
		ideal += you
		rows.append(["part %d" % (z + 1), P.lap(you, "–"), [P.lap(top, "–"), R.SUN],
			"" if you == INF or top == INF else (["yours", R.SUN] if you - top < 0.0005 else CHART.signed(you - top, 3))])
	if ideal == INF and rows.all(func(r): return r[1] == "–" and r[2][0] == "–"):
		R.words(b, "finish a lap here and they show up.", R.T_BODY, R.CREAM)
		return
	R.table(b, ["", "you", "record", "apart"], rows, R.T_BODY)
	if ideal < INF:
		var off := best - ideal
		R.words(b, "all four in one lap would be %s%s" % [Game.fmt_time(ideal),
			", %.3f quicker than your best." % off if off > 0.0005 and best < INF else "."], R.T_BODY, R.CREAM)


## What you usually do (the middle lap), and how far most laps are from it.
static func usual(h: Array) -> Vector2:
	var t := h.map(func(e): return float(e["t"]))
	t.sort()
	var mid: float = t[t.size() / 2]
	var off := t.map(func(v): return absf(v - mid))
	off.sort()
	return Vector2(mid, off[off.size() / 2])


## Are you getting faster?
func _progress(body: Node, _m: Dictionary, rec: Dictionary, again: Callable) -> void:
	var all: Array = rec["history"]
	var ships: Array = []
	for h in all:
		if not int(h["c"]) in ships:
			ships.append(int(h["c"]))
	ships.sort()
	var races: int = all.reduce(func(n, h): return n + int(int(h.get("m", 1)) != Game.TIME_TRIAL), 0)
	var h := all.filter(func(e): return (_ship < 0 or int(e["c"]) == _ship) and (_kind == 0 or (int(e.get("m", 1)) == Game.TIME_TRIAL) == (_kind == 1)))
	var days := by_day(h)
	var sets: Array = []
	if ships.size() > 1:
		sets.append(["ship", ["every ship"] + ships.map(func(c): return P.ship_name(c)), ships.find(_ship) + 1, func(k): _ship = -1 if k == 0 else ships[k - 1]])
	if races > 0 and races < all.size():
		sets.append(["laps", ["all laps", "time trial", "races"], _kind, func(k): _kind = k])
	if by_day(all).size() >= 3:
		sets.append(["show", ["day by day", "every lap"], int(not _daily), func(k): _daily = k == 0])
	_offer(", ".join(([sets[0][1][sets[0][2]]] if ships.size() > 1 else []) + (["all laps", "time trial", "races"].slice(_kind, _kind + 1) if races > 0 and races < all.size() else [])), sets, again)
	if days.size() >= 3:
		var sure := days.filter(func(d): return d["laps"] >= 3)      # one lap is not "usual"
		if sure.size() >= 2:
			var from: Dictionary = sure[0]
			var to: Dictionary = sure[-1]
			var gain: float = from["usual"] - to["usual"]
			R.words(body, "%s your usual lap was %s. %s it was %s%s." % [day_word(from["d"]), Game.fmt_time(from["usual"]), day_word(to["d"]), Game.fmt_time(to["usual"]),
				"" if absf(gain) < 0.005 else ", %.2f s %s" % [absf(gain), "quicker" if gain > 0 else "slower"]], R.T_BODY, R.CREAM)
	elif h.size() >= 20:
		var gain := usual(h.slice(-20, -10)).x - usual(h.slice(-10)).x
		R.words(body, "your last 10 laps are %s." % ("as quick as the 10 before" if absf(gain) < 0.005 else "%.2f s %s than the 10 before" % [absf(gain), "quicker" if gain > 0 else "slower"]), R.T_BODY, R.CREAM)
	if _daily and days.size() >= 3:
		var line := func(what: String) -> Array:
			return range(days.size()).map(func(i): return {"x": i + 1.0, "y": days[i][what]})
		_chart(body, "series", [{"label": "best", "color": R.SUN, "pts": line.call("best"), "wide": true}, {"label": "usual", "color": R.SOFT, "pts": line.call("usual")}],
			{"title": "seconds per lap, day by day", "names": func(k): return day_word(days[k - 1]["d"], false, true), "times": true, "big": "your progress, day by day", "say": func(x):
				var d: Dictionary = days[clampi(roundi(x) - 1, 0, days.size() - 1)]
				return "%s:  best %s, usually %s, %s" % [day_word(d["d"], false), Game.fmt_time(d["best"]), Game.fmt_time(d["usual"]), many(d["laps"], "lap")]})
		return
	var pts := h.map(func(e): return {"y": float(e["t"]), "color": Game.char_stats(int(e["c"]))["color"],
		"say": "%s with %s" % [Game.fmt_time(float(e["t"])), P.ship_name(int(e["c"]))]})
	for i in pts.size():
		pts[i]["say"] = "%s:  %s" % ["lap %d" % (i + 1) if not h[i].has("d") else "lap %d, %s" % [i + 1, day_word(day_of(h[i]["d"]), false)], pts[i]["say"]]
	var o := {"title": "seconds per lap, a dot for each" + ("" if h.size() < 200 else ", your last 200"), "x": "lap", "steps": true, "loose": true,
		"empty": "no laps here yet" if all.is_empty() else "no laps like that yet", "big": "your progress"}
	if not h.is_empty():
		var t := h.map(func(e): return float(e["t"]))
		o["ref"] = t.min()
		o["ref_label"] = "best %s" % Game.fmt_time(t.min())
	if h.size() >= 5:
		o["usual"] = usual(h).x
		o["usual_label"] = "usually %s" % Game.fmt_time(o["usual"])
	_chart(body, "line", pts, o)


# --- Days ---------------------------------------------------------------------------------

## The day a lap was driven, where you are, as a number of days.
static func day_of(unix: int) -> int:
	return floori((unix + int(Time.get_time_zone_from_system()["bias"]) * 60) / 86400.0)


## Laps that know their day, day by day: [{d, best, usual, laps}], oldest first.
static func by_day(h: Array) -> Array:
	var out: Array = []
	for e in h:
		if not e.has("d"):
			continue
		var d := day_of(int(e["d"]))
		if out.is_empty() or out[-1]["d"] != d:
			out.append({"d": d, "t": []})
		out[-1]["t"].append(float(e["t"]))
	for q in out:
		q["t"].sort()
		q["best"] = q["t"][0]
		q["usual"] = q["t"][q["t"].size() / 2]
		q["laps"] = q["t"].size()
	return out


static func day_word(d: int, start := true, short := false) -> String:
	var ago := day_of(int(Time.get_unix_time_from_system())) - d
	if ago == 0 or ago == 1 and not short:
		return "today" if ago == 0 else "yesterday"
	var q := Time.get_date_dict_from_unix_time(d * 86400)
	var t := "%d %s" % [q["day"], ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"][int(q["month"]) - 1]]
	if short:
		return t.left(t.find(" ") + 4)
	if q["year"] != Time.get_date_dict_from_system()["year"]:
		t += " %d" % q["year"]
	return "on " + t if start else t


## What the page shows, on one small button. The choices are a step away.
func _offer(now: String, sets: Array, again: Callable) -> void:
	if sets.is_empty():
		return
	_which.text = now if now != "" else "day by day" if _daily else "every lap"
	_which.visible = true
	_choose = func():
		var pg := R.over(self, "which laps?", again)
		for q in sets:
			var r := R.row(pg["body"], 14)
			var l := R.label(r, q[0], R.T_BODY, R.SOFT)
			l.custom_minimum_size.x = 80
			l.custom_minimum_size.y = R.TOUCH
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			R.grow(R.choice(r, q[1], q[2], q[3], 120.0, R.CREAM)[0].get_parent())
		R.go(R.row(pg["body"], 0), "show", pg["close"])
	var sb := R.flat(R.NIGHT, 22, 0)              # it says what's chosen; the tabs are louder
	sb.set_border_width_all(3)
	sb.border_color = R.NIGHT_LINE
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	for st in ["normal", "hover"]:
		_which.add_theme_stylebox_override(st, sb)


## Where are you stuck? What each corner usually costs you, over your last laps.
func _corners(body: Node, m: Dictionary, rec: Dictionary, again: Callable) -> void:
	var laps := LAPS.yours(m["name"])
	var h: Array = rec["history"]
	var ships: Array = []
	for c in Game.CHARACTERS.size():
		if CORNERS.kept(h, c, m).size() >= 5:
			ships.append(c)
	if ships.is_empty():
		return _first_corner(body, m, laps, h)
	if not _ship in ships:                    # the one you drove here last
		_ship = ships[0]
		for i in range(h.size() - 1, -1, -1):
			if int(h[i]["c"]) in ships:
				_ship = int(h[i]["c"])
				break
	if ships.size() > 1:
		_offer(P.ship_name(_ship), [["ship", ships.map(func(c): return P.ship_name(c)), ships.find(_ship), func(k): _ship = ships[k]]], again)
	var hab := CORNERS.habits(laps, h, _ship, m)
	var lost: Array = hab["lost"]
	var order := range(lost.size())
	order.sort_custom(func(a, b): return lost[a] > lost[b])
	var worst: int = order[0]
	var two := R.split(body, 14)
	var road := COMPARE.Road.new(m, PackedFloat32Array(), worst)
	road.heat = lost
	road.custom_minimum_size = Vector2(280, 400 if R.tall(body) else 200)
	R.grow(road, true)
	two.add_child(road)
	var v := R.col(two, 10)
	R.grow(v)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	R.words(v, "in your last %d laps with %s, what you lose to your own quickest time in each corner:" % [hab["laps"], P.ship_name(_ship)], R.T_BODY)
	for k in order.slice(0, 3):
		if lost[k] < 0.01:
			continue
		var r := R.line(v, func(): _one_corner(m, laps, k), 92, R.NIGHT_UP)
		_pair(r, "corner %d" % (k + 1), _way_there(CORNERS.kept(h, _ship, m), k), 150)
		var t := R.label(r, "usually %.2f s" % lost[k], R.T_BODY, R.CREAM, true)
		t.add_theme_font_override("font", R.figures(true))
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(P.arrow(1.0))
	road.picked = func(k): _one_corner(m, laps, k)


## Getting better there, or stuck? Your last ten laps against the ten before.
func _way_there(kept: Array, k: int) -> String:
	if kept.size() < 16:
		return ""
	var mid := func(set: Array) -> float:
		var t := set.map(func(s): return s[k])
		t.sort()
		return t[t.size() / 2]
	var late: Array = kept.slice(-10)
	var gain: float = mid.call(kept.slice(-20, -10)) - mid.call(late)
	return "no quicker lately" if absf(gain) < 0.02 else "%.2f s %s than before" % [absf(gain), "quicker" if gain > 0.0 else "slower"]


## Not enough laps with corner times yet: the fastest laps kept so far still know
## where the best one could be better.
func _first_corner(body: Node, m: Dictionary, laps: Array, h: Array) -> void:
	var most := 0
	for c in Game.CHARACTERS.size():
		most = maxi(most, CORNERS.kept(h, c, m).size())
	var need := "%s with one ship, and you see here which corners cost you time again and again." % (many(5 - most, "more lap") if most > 0 else "drive five laps")
	if laps.is_empty():
		R.words(body, need, R.T_BODY, R.CREAM)
		return
	var q := CORNERS.most(laps[0], laps + LAPS.others(m["name"]), m)
	var two := R.split(body, 14)
	var road := COMPARE.Road.new(m, PackedFloat32Array(), int(q.get("k", -1)))
	road.custom_minimum_size = Vector2(280, 400 if R.tall(body) else 200)
	R.grow(road, true)
	two.add_child(road)
	var v := R.col(two, 14)
	R.grow(v)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	if not q.is_empty():
		R.words(v, ("your best lap still has time in it. " if q["by"]["mine"] else "") + CORNERS.tip(q) + ".", R.T_BODY, R.CREAM)
		R.button(v, "see corner %d" % (q["k"] + 1), func(): CORNER.open(self, m, laps[0], q["by"], q["k"]), R.TEAL, Vector2(230, R.TOUCH)).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	else:
		R.words(v, "no corner stands out in your best lap.", R.T_BODY, R.CREAM)
	R.words(v, need, R.T_BODY)


## Your latest best lap there against whoever did that corner quickest.
func _one_corner(m: Dictionary, laps: Array, k: int) -> void:
	var own := laps.filter(func(l): return l["ship"] == _ship)
	if own.is_empty():
		own = laps
	var others := own.slice(1) + LAPS.others(m["name"]) + laps.filter(func(l): return l["ship"] != _ship)
	if own.is_empty() or others.is_empty():
		return
	var one: Dictionary = own[0]
	var by := {}
	for l in others:
		if by.is_empty() or CORNERS.times(l, m)[k] < CORNERS.times(by, m)[k]:
			by = l
	CORNER.open(self, m, one, by, k)


## Where do you lose time?
func _compare(body: Node, m: Dictionary, _rec: Dictionary, _again: Callable) -> void:
	Game.load_dl_ghost(m["name"])
	var mine := LAPS.yours(m["name"])
	var all := mine + LAPS.others(m["name"])
	var a: Dictionary = mine[0] if not mine.is_empty() else {}
	COMPARE.add(body, self, m, all, a, COMPARE.against(a, all) if not a.is_empty() else {}, true)


## Which ship suits this circuit?
func _by_ship(body: Node, _m: Dictionary, rec: Dictionary, _again: Callable) -> void:
	var v := R.col(R.scroll(body), 14)
	R.grow(v)
	var best: Array = [INF, INF, INF, INF, INF]
	for cl in rec["cls"]:
		best[0] = minf(best[0], cl["p_best"])
		for z in 4:
			best[z + 1] = minf(best[z + 1], cl["p_zones"][z])
	var rows: Array = []
	var gold := func(t: float, k: int): return [P.lap(t, "–"), R.SUN if t < INF and t - best[k] < 0.0005 else R.CREAM]
	for c in Game.CHARACTERS.size():
		var cl: Dictionary = rec["cls"][c]
		if int(cl["p_laps"]) == 0 and float(cl["any_best"]) == INF:
			continue
		var row := [P.ship_name(c), str(int(cl["p_laps"])), gold.call(cl["p_best"], 0)]
		for z in 4:
			row.append(gold.call(cl["p_zones"][z], z + 1))
		row.append([P.lap(cl["any_best"], "–") + (" " + who(String(cl["any_name"])) if float(cl["any_best"]) < INF else ""), R.SOFT])
		rows.append(row)
	if rows.is_empty():
		R.words(v, "nobody has a time here yet.", R.T_BODY, R.CREAM)
		return
	var a := R.area(v)
	R.table(a, ["your best with", "laps", "lap", "part 1", "part 2", "part 3", "part 4", "record"], rows)
	var board: Array = rec["board"]
	rows = []
	for k in mini(8, board.size()):
		var e: Dictionary = board[k]
		var you: bool = String(e["name"]) == "YOU"
		var c := R.SUN if you else R.CREAM
		rows.append([["%d  %s" % [k + 1, who(String(e["name"]))], c], [P.ship_name(int(e["c"])), c],
			["level %d" % (int(e["d"]) + 1) if int(e.get("d", -1)) >= 0 and not you else "", R.SOFT], [Game.fmt_time(float(e["t"])), c]])
	if not rows.is_empty():
		R.table(R.area(v), ["fastest on this device", "ship", "", "lap"], rows)


func _chart(body: Node, mode: String, pts: Array, opts: Dictionary) -> void:
	var ch := CHART.new()
	ch.custom_minimum_size = Vector2(300, 220)
	R.grow(ch, true)
	body.add_child(ch)
	ch.setup(mode, pts, opts)


# --- Ships ------------------------------------------------------------------------------

func _ships() -> void:
	var v := R.col(R.scroll(_body), 10)
	R.grow(v)
	for c in Game.CHARACTERS.size():
		var cs: Dictionary = Prefs.class_stats[c]
		var open := Game.ship_unlocked(c)
		var r := R.line(v, func(): _one_ship(c), 104)
		var s := P.Ship.new(c, 80)
		s.locked = not open
		r.add_child(s)
		_pair(r, P.ship_name(c), String(Game.CHARACTERS[c]["tag"]).to_lower() if open else "locked. " + Game.ship_unlock_hint(c).to_lower(), 380)
		_pair(r, str(int(cs["laps"])), "laps", 110)
		_pair(r, str(int(cs["races"])), "races", 110)
		_pair(r, str(int(cs["wins"])), "wins", 110)
		_pair(r, str(int(cs["podiums"])), "in the first three", 190)
		var a := P.arrow(1.0)
		a.custom_minimum_size.x = 30
		r.add_child(a)


func _one_ship(c: int) -> void:
	var pg := R.over(self, P.ship_name(c))
	var n := Game.char_numbers(c)
	var r := R.row(pg["body"], 20)
	r.add_child(P.Ship.new(c, 96))
	var w := R.words(r, "top speed %d km/h, %d without the walls. it can ride a wall for %.1f seconds and needs %.1f to fill up again." % [
		n["top"], n["cruise"], n["window"], n["refill"]], R.T_BODY, R.CREAM)
	w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var rows: Array = []
	for m in Game.MAPS:
		var rec: Dictionary = _recs[m["name"]]
		var cl: Dictionary = rec["cls"][c]
		if int(cl["p_laps"]) == 0 and float(cl["p_best"]) == INF:
			continue
		var gap := float(cl["p_best"]) - float(rec["any_best_lap"])
		rows.append([String(m["name"]), P.lap(cl["p_best"], "–"),
			["the record" if gap < 0.0005 else "+%.2f" % gap, R.SUN if gap < 0.0005 else R.SOFT] if float(cl["p_best"]) < INF else "", str(int(cl["p_laps"]))])
	if rows.is_empty():
		R.words(pg["body"], "no laps with this ship yet.")
		return
	var v := R.col(R.scroll(pg["body"]), 0)
	R.grow(v)
	R.table(R.area(v), ["circuit", "your best", "to the record", "laps"], rows, R.T_BODY)


# --- All together -----------------------------------------------------------------------

func _all() -> void:
	var v := R.col(R.scroll(_body), 18)
	R.grow(v)
	var big := HFlowContainer.new()
	big.add_theme_constant_override("h_separation", 14)
	big.add_theme_constant_override("v_separation", 14)
	v.add_child(big)
	for e in [[Prefs.stat_races, "races"], [Prefs.stat_wins, "wins"], [Prefs.stat_podiums, "in the first three"],
			[Prefs.stat_champs, "seasons won"], [Prefs.stat_laps, "laps"], [int(Prefs.stat_dist * Game.KMH / 3600.0), "kilometres"]]:
		var a := R.area(big)
		(a.get_parent() as Control).custom_minimum_size.x = 150 if not R.tall(self) else 260
		a.add_theme_constant_override("separation", -4)
		R.label(a, str(e[0]), 52, R.SUN, true)
		R.label(a, e[1], R.T_SMALL)

	if Prefs.stat_races >= 5:
		R.words(v, "you win %d%% of your races, and finish in the first three in %d%%." % [
			roundi(100.0 * Prefs.stat_wins / Prefs.stat_races), roundi(100.0 * Prefs.stat_podiums / Prefs.stat_races)], R.T_BODY, R.CREAM)
	var two := R.split(v)
	two.size_flags_vertical = Control.SIZE_FILL
	var fav := R.area(two)
	var bm := ""
	var bl := 0
	var mine := 0
	var parts := 0
	for m in Game.MAPS:
		var rec: Dictionary = _recs[m["name"]]
		if int(rec["p_laps"]) > bl:
			bl = int(rec["p_laps"])
			bm = m["name"]
		mine += int(String(rec["any_name"]) == "YOU" and float(rec["any_best_lap"]) < INF)
		for z in 4:
			parts += int(String(rec["any_zone_name"][z]) == "YOU")
	var bs := 0
	for c in Prefs.class_stats.size():
		if int(Prefs.class_stats[c]["laps"]) > int(Prefs.class_stats[bs]["laps"]):
			bs = c
	R.words(fav, "your circuit is %s, with %d laps." % [bm, bl] if bl > 0 else "drive a lap to find your circuit.", R.T_BODY, R.CREAM)
	if int(Prefs.class_stats[bs]["laps"]) > 0:
		R.words(fav, "your ship is %s, with %d laps." % [P.ship_name(bs), int(Prefs.class_stats[bs]["laps"])], R.T_BODY, R.CREAM)
	R.words(fav, "you hold the record on %d of %d circuits, and in %d of %d parts of a lap." % [mine, Game.MAPS.size(), parts, Game.MAPS.size() * 4], R.T_BODY, R.CREAM)
	var cups := R.area(two)
	R.label(cups, "medals", R.T_SMALL, R.SOFT)
	var r := HFlowContainer.new()
	r.add_theme_constant_override("h_separation", 0)
	cups.add_child(r)
	for i in Game.CUPS.size():
		var g := CUPS.medal_sign(Prefs.cup_medal(i))
		g.tooltip_text = P.cup_name(i)
		g.custom_minimum_size.x = 72
		r.add_child(g)

	# Whose is the record? Yours is yellow and thick.
	var rec_area := R.area(v)
	R.label(rec_area, "records on this device: yellow is yours, white is a rival's. tap one to look closer.", R.T_SMALL, R.SOFT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 10)
	f.add_theme_constant_override("v_separation", 10)
	rec_area.add_child(f)
	for i in Game.MAPS.size():
		var rec: Dictionary = _recs[Game.MAPS[i]["name"]]
		var held: bool = float(rec["any_best_lap"]) < INF
		var you: bool = held and String(rec["any_name"]) == "YOU"
		var b := R.button(f, "", func(): _circuit(i), R.NIGHT, Vector2(152, 118))
		b.tooltip_text = String(Game.MAPS[i]["name"])
		var t := P.Track.new(Game.MAPS[i], R.SUN if you else (R.CREAM if held else R.NIGHT_LINE), 8.0 if you else 5.0)
		b.add_child(R.fill(t, 14, 12, 14, 40))
		var l := R.label(b, String(Game.MAPS[i]["name"]), R.T_SMALL, R.CREAM if held else R.SOFT)
		l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		l.offset_top = -36
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

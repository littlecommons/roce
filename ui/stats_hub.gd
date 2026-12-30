extends Control
## Your laps: every circuit, every ship, and everything together. Big things
## first, details one tap deeper. Nothing here is estimated.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const CHART := preload("res://ui/chart.gd")
const CUPS := preload("res://ui/cup_hub.gd")
const TELEM := preload("res://race/telemetry.gd")

var _recs: Dictionary = {}
var _tab := 0
var _body: Control
var _more := 0            # which part of a circuit's page
var _ship := -1           # laps of one ship only, -1 = all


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
	for i in Game.MAPS.size():
		var m: Dictionary = Game.MAPS[i]
		var rec: Dictionary = _recs[m["name"]]
		var r := R.line(v, func(): _circuit(i), 104)
		var t := P.Track.new(m, R.CREAM, 6.0)
		t.custom_minimum_size = Vector2(130, 80)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(t)
		_pair(r, String(m["name"]), "%d laps" % int(rec["p_laps"]) if int(rec["p_laps"]) > 0 else "not driven yet", 230)
		_pair(r, P.lap(rec["best_lap"], "–"), "your best", 210)
		var rn := who(String(rec["any_name"]))
		_pair(r, P.lap(rec["any_best_lap"], "–"), "record, by %s" % rn if rn != "" else "no record yet", 250)
		var a := P.arrow(1.0)
		a.custom_minimum_size.x = 30
		r.add_child(a)


func _pair(r: Node, top: String, under: String, w: float) -> void:
	var v := R.col(r, -4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.custom_minimum_size.x = w
	R.grow(v)
	R.label(v, top, R.T_BODY, R.CREAM, true).add_theme_font_override("font", R.figures(true))
	R.label(v, under, R.T_SMALL, R.SOFT).clip_text = true


func _circuit(i: int) -> void:
	var m: Dictionary = Game.MAPS[i]
	var pg := R.over(self, String(m["name"]))
	R.button(pg["head"], "drive here", func():
		Prefs.last_map = String(m["name"])
		load("res://ui/setup.gd").kind = "trial"
		get_tree().change_scene_to_file("res://ui/setup.tscn"), R.SUN, Vector2(190, R.TOUCH))
	var hold := R.col(pg["body"], 0)
	var page := {}
	R.choice(hold, ["times", "every lap", "speed", "by ship", "first eight"], 0, func(k):
		_more = k
		page["draw"].call(), 150.0)
	_more = 0
	_ship = -1
	var body := R.col(pg["body"], 14)
	R.grow(body, true)
	page["draw"] = func():
		R.clear(body)
		_circuit_tab(body, m, _recs[m["name"]], page["draw"])
	page["draw"].call()


func _circuit_tab(body: Node, m: Dictionary, rec: Dictionary, again: Callable) -> void:
	match _more:
		0:
			var two := R.split(body)
			var a := R.area(two)
			var ship := int(rec["best_class"])
			R.label(a, "your best lap", R.T_SMALL, R.SOFT)
			R.label(a, P.lap(rec["best_lap"]), 60, R.CREAM, true)
			if float(rec["best_lap"]) < INF:
				R.label(a, "with %s" % P.ship_name(ship) if ship >= 0 else "", R.T_BODY)
			R.gap(a, 8)
			R.label(a, "the record here", R.T_SMALL, R.SOFT)
			var by := ""
			if float(rec["any_best_lap"]) < INF:
				by = " by %s%s" % [who(String(rec["any_name"])), "" if rec["any_name"] == "YOU" else level_tag(int(rec.get("any_diff", -1)))]
			R.label(a, P.lap(rec["any_best_lap"], "none yet") + by, R.T_BODY, R.SUN)
			var h: Array = rec["history"]
			if h.size() >= 3:
				var sum := 0.0
				for e in h:
					sum += float(e["t"])
				R.label(a, "your usual lap is %s" % Game.fmt_time(sum / h.size()), R.T_BODY)
			R.label(a, "%d laps, %d races, %d wins" % [int(rec["p_laps"]), int(rec["p_races"]), int(rec["p_wins"])], R.T_BODY, R.SOFT)
			var b := R.area(two)
			R.label(b, "the four parts of the lap", R.T_SMALL, R.SOFT)
			var rows: Array = []
			for z in 4:
				rows.append(["part %d" % (z + 1), P.lap(rec["zone_best"][z], "–"), [P.lap(rec["any_zone_best"][z], "–"), R.SUN]])
			R.table(b, ["", "you", "record"], rows, R.T_BODY)
			var ideal := 0.0
			for z in 4:
				ideal += float(rec["zone_best"][z])
			if ideal < INF:
				R.words(b, "all your best parts in one lap would be %s." % Game.fmt_time(ideal), R.T_BODY, R.CREAM)
		1:
			_ship_filter(body, again)
			var pts: Array = []
			for h in rec["history"]:
				if _ship < 0 or int(h["c"]) == _ship:
					pts.append({"y": float(h["t"]), "color": Game.char_stats(int(h["c"]))["color"]})
			_chart(body, "line", pts, {"ref": float(rec["best_lap"]), "ref_label": "your best",
				"title": "seconds per lap, oldest to newest", "empty": "no laps here yet"})
		2:
			var series: Array = []
			for c in Game.CHARACTERS.size():
				var tr: Dictionary = TELEM.load_best_trace(m["name"], String(Game.CHARACTERS[c]["name"]))
				if not tr.is_empty():
					series.append({"label": P.ship_name(c), "color": Game.CHARACTERS[c]["color"], "pts": tr["pts"], "wide": series.is_empty()})
			_chart(body, "series", series, {"title": "speed around your fastest lap with each ship, km/h", "suffix": "",
				"empty": "drive some laps and your speed shows up here"})
		3:
			var rows: Array = []
			for c in Game.CHARACTERS.size():
				var cl: Dictionary = rec["cls"][c]
				rows.append([P.ship_name(c), P.lap(cl["p_best"], "–"),
					[P.lap(cl["any_best"], "–") + ("  " + who(String(cl["any_name"])) if float(cl["any_best"]) < INF else ""), R.SUN], str(int(cl["p_laps"]))])
			R.table(R.area(body), ["ship", "your best", "record", "your laps"], rows, R.T_BODY)
		4:
			var board: Array = rec["board"]
			if board.is_empty():
				R.words(body, "nobody has a time here yet.")
				return
			var rows: Array = []
			for k in mini(8, board.size()):
				var e: Dictionary = board[k]
				var c := R.SUN if String(e["name"]) == "YOU" else R.CREAM
				rows.append([["%d  %s" % [k + 1, who(String(e["name"]))], c], [P.ship_name(int(e["c"])), c],
					["level %d" % (int(e["d"]) + 1) if int(e.get("d", -1)) >= 0 and String(e["name"]) != "YOU" else "", R.SOFT], [Game.fmt_time(float(e["t"])), c]])
			R.table(R.area(body), ["on this device", "ship", "", "lap"], rows, R.T_BODY)


func _ship_filter(body: Node, again: Callable) -> void:
	var r := R.row(body, 14)
	var s := R.label(r, "laps with", R.T_BODY, R.SOFT)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	R.button(r, "every ship" if _ship < 0 else P.ship_name(_ship), func():
		_ship += 1
		if _ship >= Game.CHARACTERS.size():
			_ship = -1
		again.call(), R.NIGHT_UP, Vector2(200, R.TOUCH))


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
		(a.get_parent() as Control).custom_minimum_size.x = 196
		a.add_theme_constant_override("separation", -4)
		R.label(a, str(e[0]), 52, R.SUN, true)
		R.label(a, e[1], R.T_SMALL)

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
	R.words(fav, "you hold the record on %d of %d circuits, and in %d of %d lap parts." % [mine, Game.MAPS.size(), parts, Game.MAPS.size() * 4], R.T_BODY, R.CREAM)
	var cups := R.area(two)
	R.label(cups, "medals", R.T_SMALL, R.SOFT)
	var r := HFlowContainer.new()
	cups.add_child(r)
	for i in Game.CUPS.size():
		var g := CUPS.medal_sign(Prefs.cup_medal(i))
		g.tooltip_text = P.cup_name(i)
		r.add_child(g)

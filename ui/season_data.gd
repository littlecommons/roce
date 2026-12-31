extends Control
## Everything about a season: its races, the table, each rival, and charts. The
## seasons before it are one tap away.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const CHART := preload("res://ui/chart.gd")

const ALL := preload("res://ui/seasons.gd")

static var past := false       # opened for the seasons that are over
var selected_season := -2      # -2 = the open one, -1 = all of its kind together, else an old one
var _k: Dictionary
var _old: Array = []           # finished seasons, newest first; next to a season, only its own kind
var _s: Dictionary = {}
var _tab := 0
var _body: VBoxContainer
var _which: Button


func _build_combined_season() -> Dictionary:
	var out: Dictionary = {
		"round": 0, "rounds": [], "points": [], "results": [],
		"quali_time": Game.season.get("quali_time", 0.0),
		"len_scale": Game.season.get("len_scale", 1.0),
		"difficulty": Game.season.get("difficulty", 0)
	}
	for i in Game.FIELD: out["points"].append(0)
	out["kind"] = Game.season_kind()
	for hist in _old:
		out["rounds"].append_array(hist["rounds"])
		out["results"].append_array(hist.get("results", []))
		out["round"] = int(out["round"]) + (hist.get("results", []) as Array).size()
		for id in Game.FIELD:
			out["points"][id] += int(hist["points"][id])
	out["rounds"].append_array(Game.season["rounds"])
	out["results"].append_array(Game.season["results"])
	out["round"] = int(out["round"]) + int(Game.season["round"])
	for id in Game.FIELD:
		out["points"][id] += int(Game.season["points"][id])
	return out

func _ready() -> void:
	Sfx.music(true)
	past = past or not Game.season_exists()
	_old = Game.career_seasons.duplicate()
	_old.reverse()
	if past:
		selected_season = 0
	else:
		_old = _old.filter(func(s): return Game.season_kind(s) == Game.season_kind())
	var pg := R.page(self, "past seasons" if past else "season data", func():
		get_tree().change_scene_to_file("res://ui/seasons.tscn" if past else "res://season.tscn"))
	if _old.size() > (1 if past else 0):
		_which = R.button(pg["head"], "", func():
			selected_season += 1
			if selected_season >= _old.size():
				selected_season = 0 if past else -2
			_load(), R.NIGHT_UP, Vector2(230, R.TOUCH))
	elif past:
		_which = R.button(pg["head"], "", func(): pass, R.NIGHT, Vector2(230, R.TOUCH))
		_which.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_which.focus_mode = Control.FOCUS_NONE
	var hold := R.col(pg["body"], 0)
	R.choice(hold, ["rounds" if not past and Game.season_kind() == "quali" else "races", "table", "drivers", "charts"], _tab, func(i):
		_tab = i
		_show(), 150.0)
	_body = R.col(pg["body"], 14)
	R.grow(_body, true)
	_load()


func _load() -> void:
	match selected_season:
		-2: _s = Game.season
		-1: _s = _build_combined_season()
		_: _s = _old[selected_season]
	_k = ALL.kind(_s)
	if _which:
		_which.text = "this season" if selected_season == -2 else ("all of them" if selected_season == -1 else "%d, %s" % [_old.size() - selected_season, _k["name"]])
	_show()


func _show() -> void:
	R.clear(_body)
	[_races, _table, _drivers, _charts][_tab].call()


func _who(id: int) -> String:
	return "you" if id == 0 else Game.driver_name(id)


func _stars(n: int) -> String:
	return "no stars" if n == 0 else "%d star%s" % [n, "" if n == 1 else "s"]


func _hits(n: int) -> String:
	return "%s hit%s" % ["no" if n == 0 else str(n), "" if n == 1 else "s"]


func _ship_of(id: int) -> String:
	var chs: Array = _s.get("ai_chars", [])
	return P.ship_name(int(chs[id])) if id < chs.size() else ""


func _ink(id: int) -> Color:
	return R.SUN if id == 0 else R.CREAM


## Per-driver averages from the season's archived results.
func _averages() -> Dictionary:
	var out: Dictionary = {}
	for id in Game.FIELD:
		out[id] = {"fin_sum": 0.0, "fin_n": 0, "grid_sum": 0.0, "grid_n": 0}
	for r in (_s.get("results", []) as Array):
		var order: Array = r["order"]
		for pos in order.size():
			var did: int = int(order[pos])
			out[did]["fin_sum"] = float(out[did]["fin_sum"]) + float(pos + 1)
			out[did]["fin_n"] = int(out[did]["fin_n"]) + 1
		var grid: Array = r.get("grid", [])
		for k in grid.size():
			var gid: int = int(grid[k])
			out[gid]["grid_sum"] = float(out[gid]["grid_sum"]) + float(k + 1)
			out[gid]["grid_n"] = int(out[gid]["grid_n"]) + 1
	return out

## Title math: who is still mathematically alive, and is the leader home free?
## Returns {alive: {id: bool}, clinched: bool, leader: id}.
func _title_math() -> Dictionary:
	var st := Game.season_standings(_s)
	var rounds_left: int = ( _s["rounds"] as Array).size() - int( _s["round"])
	var max_gain := rounds_left * int(Game.POINTS[0])
	var leader_pts: int = int(st[0]["pts"]) if not st.is_empty() else 0
	var alive: Dictionary = {}
	var second_max := -1
	for e in st:
		var id: int = int(e["id"])
		var mx: int = int(e["pts"]) + max_gain
		alive[id] = mx >= leader_pts
		if id != int(st[0]["id"]):
			second_max = maxi(second_max, mx)
	return {"alive": alive, "clinched": second_max < leader_pts,
		"leader": int(st[0]["id"]) if not st.is_empty() else -1}

# --- Races --------------------------------------------------------------------------------

func _races() -> void:
	var v := R.col(R.scroll(_body), 10)
	R.grow(v)
	var results: Array = _s["results"]
	var rounds: Array = _s["rounds"]
	for i in rounds.size():
		var m: Dictionary = Game.MAPS[int(rounds[i])]
		var done := i < results.size()
		var r := R.line(v, func(): _race(i) if done else _coming(i), 104)
		var t := P.Track.new(m, R.CREAM, 6.0)
		t.custom_minimum_size = Vector2(130, 80)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(t)
		_pair(r, "%d  %s" % [i + 1, m["name"]], "next" if i == results.size() else ("" if done else "in %d %s%s" % [i - results.size(), _k["one"], "" if i - results.size() == 1 else "s"]), 260)
		if done:
			var e: Dictionary = results[i]
			_pair(r, "you were %s" % R.ordinal(int(e["player_pos"])), "%s won" % _who(int((e["order"] as Array)[0])), 240)
			if e.has("stars"):
				_pair(r, _stars(int(e["stars"])), "%s landed" % _hits(int(e["hits"][(e["order"] as Array).find(0)])), 260)
			else:
				_pair(r, P.lap(float(e["fast_lap"])), "fastest lap, by %s" % _who(int(e["fast_id"])), 260)
		elif _k["name"] == "arcade":
			_pair(r, _stars(load("res://arcade/arcade_data.gd").stars(String(m["name"]))), "your best here", 260)
		else:
			var rec := Game.load_rec(String(m["name"]))
			_pair(r, P.lap(rec["best_lap"], "–"), "your best", 240)
			_pair(r, P.lap(rec["any_best_lap"], "–"), "record", 260)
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
	if under != "":
		R.label(v, under, R.T_SMALL, R.SOFT).clip_text = true


## A race that is over: the result, where everyone started, and qualifying.
func _race(i: int) -> void:
	var e: Dictionary = (_s["results"] as Array)[i]
	var pg := R.over(self, "%s %d, %s" % [_k["one"], i + 1, Game.MAPS[int(e["map"])]["name"]])
	var grid: Array = e.get("grid", [])
	var times: Array = e.get("grid_times", [])
	var order: Array = e["order"]
	var pts := Game.round_points(e)
	var rows: Array = []
	if e.has("stars") or e.has("times"):          # arcade and qualifying: no start order to compare
		for k in order.size():
			var who := int(order[k])
			var what := ""
			if e.has("stars"):
				what = _hits(int(e["hits"][k]))
			else:
				var t := float(e["times"][k])
				what = P.lap(t, "no lap") if k == 0 or t >= INF else "+%.3f" % (t - float(e["times"][0]))
			rows.append([["%d  %s" % [k + 1, _who(who)], _ink(who)], [_ship_of(who), R.SOFT], [what, _ink(who)], [str(pts[k]), _ink(who)]])
		R.table(R.area(R.scroll(pg["body"])), ["", "ship", "landed" if e.has("stars") else "best lap", "points"], rows, R.T_BODY - 2)
		return
	for k in order.size():
		var id := int(order[k])
		var from := grid.find(id) + 1
		var d := from - (k + 1)
		var q := float(times[from - 1]) if from > 0 and from <= times.size() else INF
		rows.append([["%d  %s" % [k + 1, _who(id)], _ink(id)], [_ship_of(id), R.SOFT], ["%d" % from if from > 0 else "–", _ink(id)],
			["up %d" % d if d > 0 else ("down %d" % -d if d < 0 else "same") if from > 0 else "", R.TEAL_TEXT if d > 0 else R.SOFT],
			[P.lap(q, "–"), _ink(id)], [str(pts[k]), _ink(id)]])
	var v := R.col(R.scroll(pg["body"]), 14)
	R.grow(v)
	R.table(R.area(v), ["", "ship", "started", "", "qualifying", "points"], rows, R.T_BODY - 2)
	R.words(v, "fastest lap: %s, by %s." % [P.lap(float(e["fast_lap"])), _who(int(e["fast_id"]))], R.T_BODY, R.CREAM)


## A race still to come: how you and the others have done there before.
func _coming(i: int) -> void:
	var m: Dictionary = Game.MAPS[int((_s["rounds"] as Array)[i])]
	var rec := Game.load_rec(String(m["name"]))
	var pg := R.over(self, "%s %d, %s" % [_k["one"], i + 1, m["name"]])
	var arcade: bool = _k["name"] == "arcade"
	if i == int(_s["round"]) and selected_season == -2:
		R.button(pg["head"], "practice here", func():
			Game.selected_map = int((_s["rounds"] as Array)[i])
			if arcade:
				Game.arcade_for = 2
				get_tree().change_scene_to_file("res://arcade/arcade.tscn")
				return
			Game.borrow_level(int(_s["difficulty"]))
			Game.race_chars = (_s["ai_chars"] as Array).duplicate()
			Game.session_only = false
			Game.in_cup = false
			Game.mode = Game.TIME_TRIAL
			Game.tt_return_season = true
			get_tree().change_scene_to_file("res://main.tscn"), R.SUN, Vector2(220, R.TOUCH))
	var two := R.split(pg["body"])
	var a := R.area(two)
	if arcade:
		R.label(a, "your stars here", R.T_SMALL, R.SOFT)
		R.label(a, _stars(load("res://arcade/arcade_data.gd").stars(String(m["name"]))), R.T_TITLE, R.CREAM, true)
	else:
		R.label(a, "your best lap", R.T_SMALL, R.SOFT)
		R.label(a, P.lap(rec["best_lap"]), R.T_TITLE, R.CREAM, true)
		R.label(a, "record: %s" % P.lap(rec["any_best_lap"], "none yet"), R.T_BODY, R.SUN)
		R.label(a, "%d laps, %d races, %d wins" % [int(rec["p_laps"]), int(rec["p_races"]), int(rec["p_wins"])], R.T_BODY, R.SOFT)
	var t := P.Track.new(m, R.CREAM, 9.0)
	t.custom_minimum_size = Vector2(200, 120)
	R.grow(t, true)
	a.add_child(t)
	var b := R.area(two)
	var st := Game.season_standings(_s)
	var form: Array = _s.get("form", [])
	var rows: Array = []
	for e in st:
		var id := int(e["id"])
		if id == 0:
			continue
		var best := INF
		for x in rec["board"]:
			if String(x["name"]) == Game.driver_name(id):
				best = float(x["t"])
		var f := float(form[id]) if id < form.size() else 1.0
		rows.append([Game.driver_name(id), str(int(e["pts"])),
			["strong" if f > 1.008 else ("weak" if f < 0.992 else "normal"), R.TEAL_TEXT if f > 1.008 else R.SOFT]] + ([] if arcade else [P.lap(best, "–")]))
	R.table(b, ["", "points", "lately"] + ([] if arcade else ["best here"]), rows, R.T_BODY - 2)


# --- Table --------------------------------------------------------------------------------

func _table() -> void:
	var st := Game.season_standings(_s)
	var agg := Game.season_agg(_s)
	var avg := _averages()
	var tm := _title_math()
	var races: bool = _k["name"] == "race"
	var over := int(_s["round"]) >= (_s["rounds"] as Array).size()
	var rows: Array = []
	for k in st.size():
		var id := int(st[k]["id"])
		var a: Dictionary = agg[id]
		var av: Dictionary = avg[id]
		var c := _ink(id)
		var say := ""
		if over:
			say = "champion" if k == 0 else ""
		elif k == 0 and bool(tm["clinched"]):
			say = "has won it"
		elif not bool(tm["alive"].get(id, true)):
			say = "cannot win now"
		rows.append([["%d  %s" % [k + 1, _who(id)], c], [str(int(st[k]["pts"])), c], [str(a["wins"]), c], [str(a["podiums"]), c]
		] + ([[str(a["poles"]), c], [str(a["fl"]), c]] if races else []) + [
			["%.1f" % (float(av["fin_sum"]) / int(av["fin_n"])) if int(av["fin_n"]) > 0 else "–", c], [say, R.SOFT]])
	var v := R.col(R.scroll(_body), 0)
	R.grow(v)
	R.table(R.area(v), ["", "points", "wins", "top three"] + (["started first", "fastest laps"] if races else []) + ["usual place", ""], rows, R.T_BODY - 2)


# --- Drivers ------------------------------------------------------------------------------

func _drivers() -> void:
	var results: Array = _s["results"]
	var g := GridContainer.new()
	g.columns = 1 if R.tall(self) else 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	R.grow(g)
	R.scroll(_body).add_child(g)
	var st := Game.season_standings(_s)
	for k in st.size():
		var id := int(st[k]["id"])
		var a := R.area(g)
		var r := R.row(a, 16)
		var chs: Array = _s.get("ai_chars", [])
		if id < chs.size():
			var s := P.Ship.new(int(chs[id]), 56)
			s.ring = false
			r.add_child(s)
		var n := R.label(r, _who(id), 30, _ink(id), true)
		n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		R.grow(n)
		R.label(r, "%d points" % int(st[k]["pts"]), R.T_BODY).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ahead := 0
		var places: Array = []
		for e in results:
			var o: Array = e["order"]
			places.append(str(o.find(id) + 1))
			ahead += int(o.find(id) < o.find(0))
		R.words(a, "places: " + " ".join(places.slice(-12)) if not places.is_empty() else "nothing yet", R.T_BODY, R.CREAM)
		if id != 0 and not results.is_empty():
			R.words(a, "finished ahead of you %d of %d times" % [ahead, results.size()], R.T_SMALL)


# --- Charts -------------------------------------------------------------------------------

func _charts() -> void:
	var results: Array = _s["results"]
	var sum: Dictionary = {}
	var lines: Dictionary = {}
	for id in Game.FIELD:
		sum[id] = 0
		lines[id] = [{"x": 0.0, "y": 0.0}]
	for i in results.size():
		var o: Array = results[i]["order"]
		var pts := Game.round_points(results[i])
		for k in o.size():
			sum[int(o[k])] += pts[k]
		for id in Game.FIELD:
			lines[id].append({"x": float(i + 1), "y": float(sum[id])})
	var show: Array = [0]
	for e in Game.season_standings(_s):
		if int(e["id"]) != 0 and show.size() < 4:
			show.append(int(e["id"]))
	var series: Array = []
	if not results.is_empty():
		for id in show:
			series.append({"label": _who(id), "color": Game.driver_color(id), "pts": lines[id], "wide": id == 0})
	var mine: Array = []
	for e in results:
		mine.append({"y": float(e["player_pos"]), "color": R.SUN})
	var two := R.split(_body)
	for c in [["series", series, {"title": "points, all together", "suffix": " points", "x": _k["one"], "whole": true, "ends": true, "big": "points through the season", "empty": "finish a %s first" % _k["one"]}],
			["line", mine, {"title": "your place each time", "places": true, "x": _k["one"], "big": "your places", "empty": "finish a %s first" % _k["one"]}]]:
		var ch := CHART.new()
		ch.custom_minimum_size = Vector2(300, 240)
		R.grow(ch, true)
		two.add_child(ch)
		ch.setup(c[0], c[1], c[2])

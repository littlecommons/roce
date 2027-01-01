extends Control
## A new season: which circuits, in what order, how many races, how long, and
## how hard. Everything is remembered for the next one.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const C := preload("res://ui/circuits.gd")
const D := preload("res://arcade/arcade_data.gd")
const ALL := preload("res://ui/seasons.gd")

const LEN_SCALES := [0.6, 1.0, 1.7]
const COUNTS := [4, 6, 8, 12, -1]        # -1 = every circuit once
const QUALI := [0.0, 60.0, 90.0, 120.0, 180.0]
const SESSION := [60.0, 90.0, 120.0, 180.0, 300.0]
const KINDS := ["race", "arcade", "quali"]
const MAX_PICKS := 48

var _pool := 0       # 0 all circuits · 1 short · 2 long
var _order := 0      # 0 in order · 1 mixed · 2 your own list
var _count := 6
var _len := 1
var _quali := 90.0
var _session := 90.0         # a qualifying season: how long each round is
var _kind := "race"
var _lvl := 3                # race and qualifying, from 0
var _arc := 0                # arcade
var _char := 0
var _picked: Array = []
var _body: VBoxContainer
var _pg: Dictionary
var _sum: Label
var _go: Button


func _ready() -> void:
	Sfx.music(true)
	var p: Dictionary = Prefs.season_prefs
	_pool = clampi(int(p.get("pool", 0)), 0, 2)
	_order = clampi(int(p.get("order", 1)), 0, 2)
	_count = int(p.get("count", 6))
	_len = clampi(int(p.get("len", 1)), 0, 2)
	_quali = float(p.get("quali_time", 90.0))
	_session = float(p.get("session", 90.0))
	_kind = String(p.get("kind", "race"))
	if not _kind in KINDS:
		_kind = "race"
	D.data()
	_lvl = clampi(int(p.get("diff", Game.difficulty)), 0, Game.DIFF_NAMES.size() - 1)
	# A season of another kind saves this one too, so for a newcomer it means nothing yet.
	_arc = D.level if D.fresh and _kind != "arcade" else clampi(int(p.get("arcade", D.level)), 0, D.LEVELS.size() - 1)
	_char = Game.character
	_pg = R.page(self, "new season", _back)
	if Game.season_exists():               # never on top of a season that is there
		_back.call_deferred()
		return
	_build()


func _back() -> void:
	get_tree().change_scene_to_file("res://ui/seasons.tscn")


func _build() -> void:
	R.clear(_pg["body"])
	var sc := R.scroll(_pg["body"])
	_body = R.col(sc, 14)
	R.grow(_body)

	var v := _q("what kind of season?")
	R.choice(v, KINDS.map(func(k): return ALL.KIND[k]["name"]), KINDS.find(_kind), func(i):
		_kind = KINDS[i]
		_build.call_deferred(), 170.0)
	R.label(v, ALL.KIND[_kind]["what"], R.T_SMALL, R.CREAM)
	_ask("which circuits?", ["every circuit", "short ones", "long ones", "my own list"],
		3 if _order == 2 else _pool, func(i):
			if i == 3:
				_order = 2
				_choose()
			else:
				if _order == 2:
					_order = 1
				_pool = i
			_build.call_deferred(), 170.0)
	if _order == 2:
		var r := R.row(_body, 14)
		R.button(r, "change my list", _choose, R.NIGHT_UP, Vector2(230, R.TOUCH))
		R.words(r, _list(), R.T_BODY, R.CREAM).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		_ask("in what order?", ["the usual order", "mixed"], _order, func(i):
			_order = i
			_say(), 190.0)
		_ask("how many %ss?" % ALL.KIND[_kind]["one"], COUNTS.map(func(n): return "all %d" % Game.enabled_pool(_pool).size() if n < 0 else str(n)),
			_nearest(), func(i):
				_count = COUNTS[i]
				_say())
	match _kind:
		"race":
			_ask("how long is a race?", ["short", "normal", "long"], _len, func(i):
				_len = i
				_say(), 130.0)
			_ask("qualifying before each race?", QUALI.map(func(s): return "no" if s == 0.0 else Game.fmt_quali(s)),
				_near_quali(), func(i):
					_quali = QUALI[i]
					_say())
		"quali":
			_ask("how long is a round?", SESSION.map(func(s): return Game.fmt_quali(s)), maxi(0, SESSION.find(_session)), func(i):
				_session = SESSION[i]
				_say())
	if _kind == "arcade":
		_ask("how fast should they be?", D.level_names(), D.rank(_arc), func(i): _arc = D.ORDER[i], 80.0)
	else:
		_level()
	_ship()
	if _order != 2:
		R.link(_body, "leave some circuits out", _leave_out)

	var foot := R.row(_pg["body"], 22)
	_sum = R.words(foot, "", R.T_BODY, R.CREAM)
	_sum.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_go = R.go(foot, "start", _start)
	_say()


func _ask(q: String, options: Array, now: int, cb: Callable, w := 110.0) -> void:
	R.choice(_q(q), options, now, cb, w)


## A question on the left and its answers on the right; upright, one under the other.
func _q(q: String) -> VBoxContainer:
	var b := R.split(_body, 8)
	b.size_flags_vertical = Control.SIZE_FILL
	var l := R.label(b, q, R.T_BODY, R.SOFT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not R.tall(self):
		l.custom_minimum_size.x = 380
	var v := R.col(b, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	R.grow(v)
	return v


func _nearest() -> int:
	var best := 0
	for i in COUNTS.size():
		if COUNTS[i] == _count:
			return i
		if COUNTS[i] > 0 and _count > 0 and absi(COUNTS[i] - _count) < absi(COUNTS[best] - _count):
			best = i
	_count = COUNTS[best] if _count > 0 else -1
	return best if _count > 0 else COUNTS.size() - 1


func _near_quali() -> int:
	var i := QUALI.find(_quali)
	if i < 0:
		i = 2
		_quali = QUALI[2]
	return i


func _level() -> void:
	var v := _q("how fast should they be?")
	var r := R.row(v, 18)
	var say := {}
	say["f"] = func(d: int):
		_lvl = clampi(_lvl + d, 0, Game.DIFF_NAMES.size() - 1)
		say["l"].text = "level %d, %s" % [_lvl + 1, P.level_word(_lvl)]
	R.button(r, "–", func(): say["f"].call(-1), R.NIGHT_UP, Vector2(R.TOUCH, R.TOUCH), R.T_BIG).tooltip_text = "easier"
	say["l"] = R.label(r, "")
	say["l"].custom_minimum_size.x = 230
	say["l"].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	say["l"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	R.button(r, "+", func(): say["f"].call(1), R.NIGHT_UP, Vector2(R.TOUCH, R.TOUCH), R.T_BIG).tooltip_text = "harder"
	say["f"].call(0)


func _ship() -> void:
	var v := _q("your ship")
	var r := R.row(v, 18)
	var s := P.Ship.new(_char, 84)
	var n := {}
	r.add_child(s)
	n["l"] = R.label(r, "%s: %s" % [P.ship_name(_char), String(Game.CHARACTERS[_char]["tag"]).to_lower()])
	n["l"].size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var b := R.button(r, "change", func():
		_char = Game.next_unlocked_ship(_char)
		s.show_ship(_char)
		n["l"].text = "%s: %s" % [P.ship_name(_char), String(Game.CHARACTERS[_char]["tag"]).to_lower()], R.NIGHT_UP, Vector2(150, R.TOUCH))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.move_child(b, 1)


func _list() -> String:
	if _picked.is_empty():
		return "nothing yet. choose at least two."
	return ", ".join(_picked.map(func(i): return String(Game.MAPS[i]["name"])))


func _say() -> void:
	var n := _rounds().size()
	_go.disabled = _order == 2 and _picked.size() < 2
	_sum.text = "choose at least two circuits." if _go.disabled else "%d %ss%s" % [n, ALL.KIND[_kind]["one"], ", %s each" % Game.fmt_quali(_session) if _kind == "quali" else ("" if _quali <= 0.0 or _kind == "arcade" else ", each after %s of qualifying" % Game.fmt_quali(_quali))]


## Your own list: each tap adds a race there. The same circuit may come twice.
func _choose() -> void:
	var pg := {}
	pg["p"] = C.open(self, "your list", {
		"stay": true, "done": func(): _build(),
		"note": func(i):
			var at: Array = []
			for k in _picked.size():
				if _picked[k] == i:
					at.append(str(k + 1))
			return "tap to add" if at.is_empty() else ALL.KIND[_kind]["one"] + " " + ", ".join(at),
		"lit": func(i): return _picked.has(i),
		"pick": func(i):
			if _picked.size() < MAX_PICKS:
				_picked.append(i),
		"foot": func(h):
			R.button(h, "undo", func():
				_picked.pop_back()
				pg["p"]["paint"].call(), R.NIGHT_UP, Vector2(120, R.TOUCH))
			R.button(h, "done", func(): pg["p"]["close"].call(), R.SUN, Vector2(140, R.TOUCH))})


func _leave_out() -> void:
	C.open(self, "circuits in the draw", {
		"stay": true, "done": func(): _build(),
		"note": func(i): return "left out" if Game.map_disabled(i) else "in",
		"lit": func(i): return not Game.map_disabled(i),
		"pick": func(i): Game.toggle_map_disabled(i)})


## The races, in order. Every circuit comes once before any comes twice.
func _rounds() -> Array:
	if _order == 2:
		return _picked.duplicate()
	var pool: Array = Game.enabled_pool(_pool)
	var n: int = clampi(_count if _count > 0 else pool.size(), 2, maxi(2, pool.size() * 2))
	var out: Array = []
	while out.size() < n:
		var bag := pool.duplicate()
		if _order == 1:
			bag.shuffle()
			if not out.is_empty() and bag.size() > 1 and bag[0] == out.back():
				bag.reverse()
		out.append_array(bag.slice(0, n - out.size()))
	return out


func _start() -> void:
	var p := Prefs.season_prefs
	p.merge({"pool": _pool, "order": _order, "count": _count, "len": _len,
		"quali_time": _quali, "session": _session, "diff": _lvl, "arcade": _arc, "kind": _kind}, true)
	Prefs.season_prefs = p
	Prefs.save_prefs()
	var forms := []
	if not Game.career_seasons.is_empty():      # the rivals carry on from their last season
		forms = (Game.career_seasons.back().get("form", []) as Array).duplicate()
	Game.season_new(_rounds(), {"race": _quali, "quali": _session, "arcade": 0.0}[_kind],
		LEN_SCALES[_len] if _kind == "race" else 1.0, forms, _kind, _arc if _kind == "arcade" else _lvl, _char)
	get_tree().change_scene_to_file("res://season.tscn")

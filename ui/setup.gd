extends Control
## Pick a circuit, a ship and a level, then go. One screen for arcade, race,
## qualifying and time trial, so it is learned once. It opens on your last
## choices: two taps from the menu to the road.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const D := preload("res://arcade/arcade_data.gd")
const C := preload("res://ui/circuits.gd")
const UPS := preload("res://ui/power_ups.gd")

static var kind := "arcade"

const KINDS := {
	"arcade": {"title": "arcade", "go": "start", "col": R.PINK},
	"race": {"title": "race", "go": "start", "col": R.TEAL},
	"session": {"title": "qualifying", "go": "start", "col": Color("6a4fc2")},
	"trial": {"title": "time trial", "go": "start", "col": Color("2f6fb8")},
}
const LENGTHS := [60.0, 90.0, 120.0, 180.0, 300.0]

static var laps := 0              # race: 0 = what suits the circuit
static var quali := 0.0           # race: qualifying before it, seconds
static var minutes := 90.0        # qualifying mode: session length

var _track: P.Track
var _name: Label
var _about: Label
var _ship: P.Ship
var _ship_name: Label
var _ship_about: Label
var _bars: Array = []
var _go: Button
var _level: Label
var _segs: Control
var _list: Control
var _look := 0                    # the ship being looked at; it may be locked
var _extra: Label
var _times: Button


func _ready() -> void:
	Sfx.music(true)
	Game.clear_dl_ghosts()
	if Prefs.last_map != "":
		for i in Game.MAPS.size():
			if Game.MAPS[i]["name"] == Prefs.last_map:
				Game.selected_map = i
	_look = Game.character
	var k: Dictionary = KINDS[kind]
	var pg := R.page(self, k["title"], func(): get_tree().change_scene_to_file("res://main_menu.tscn"))
	var head: HBoxContainer = pg["head"]
	var body: VBoxContainer = pg["body"]
	if kind == "arcade":
		D.data()
		var ups := R.button(head, UPS.choice_name(), func(): pass, R.NIGHT_UP, Vector2(210, R.TOUCH))
		ups.pressed.connect(func(): UPS.open(self, true, func(): ups.text = UPS.choice_name()))
		R.button(head, "trails", _trails, R.NIGHT_UP, Vector2(130, R.TOUCH))
		R.button(head, "%d stars" % D.stars(), _trails, R.NIGHT_UP, Vector2(170, R.TOUCH))
	elif kind == "trial":
		_times = R.button(head, "", func():
			load("res://ui/best_times.gd").open(self, Game.selected_map, Callable(), _today()), R.NIGHT_UP, Vector2(210, R.TOUCH))
		R.button(head, "ghosts", _ghosts, R.NIGHT_UP, Vector2(130, R.TOUCH))
	if kind in ["race", "trial"]:
		R.button(head, "options", _options, R.NIGHT_UP, Vector2(140, R.TOUCH))
	var tall := R.tall(self)
	if tall:
		var sc := R.scroll(body)
		var inner := R.col(sc, 18)
		R.grow(inner, true)
		body = inner

	var pair := BoxContainer.new()
	pair.vertical = tall
	pair.add_theme_constant_override("separation", 18)
	R.grow(pair, true)
	body.add_child(pair)
	_circuit_card(pair, k["col"])
	_ship_card(pair)

	var foot := BoxContainer.new()
	foot.vertical = tall
	foot.add_theme_constant_override("separation", 22)
	body.add_child(foot)
	var set := R.col(foot, 8)
	R.grow(set)
	set.alignment = BoxContainer.ALIGNMENT_CENTER
	if kind != "trial":                        # there you race nobody, so nobody has a level
		_level_row(set)
	if kind == "session":
		R.choice(set, LENGTHS.map(func(s): return Game.fmt_quali(s)), maxi(0, LENGTHS.find(minutes)),
			func(i): minutes = LENGTHS[i], 104.0)
	elif kind in ["race", "trial"]:
		_extra = R.label(set, "", R.T_SMALL, R.SOFT)
	_go = R.go(foot, k["go"], start, Vector2(300, 110))
	_go.size_flags_vertical = Control.SIZE_SHRINK_END
	_refresh()
	R.focus(_go)


# --- The two cards ----------------------------------------------------------------

func _card(parent: Node, col: Color) -> Panel:
	var p := Panel.new()
	p.add_theme_stylebox_override("panel", R.flat(col, 30))
	p.custom_minimum_size = Vector2(300, 290)
	R.grow(p, true)
	parent.add_child(p)
	return p


func _side(card: Control, dir: float, bg: Color, cb: Callable) -> void:
	var b := R.button(card, "", cb, bg, Vector2(R.TOUCH, 110))
	b.set_anchors_preset(Control.PRESET_CENTER_LEFT if dir < 0 else Control.PRESET_CENTER_RIGHT)
	b.offset_left = 12.0 if dir < 0 else -12.0 - R.TOUCH
	b.offset_right = b.offset_left + R.TOUCH
	b.offset_top = -55
	b.offset_bottom = 55
	b.tooltip_text = "previous" if dir < 0 else "next"
	b.add_child(P.arrow(dir))


func _circuit_card(parent: Node, col: Color) -> void:
	var c := _card(parent, col)
	var tap := Button.new()                    # the whole card opens the list
	tap.set_anchors_preset(Control.PRESET_FULL_RECT)
	tap.tooltip_text = "all circuits"
	R.style_button(tap, col, 30)
	tap.pressed.connect(func():
		Sfx.ui()
		_all_circuits())
	c.add_child(tap)
	_track = P.Track.new(Game.current_map())
	_track.set_anchors_preset(Control.PRESET_FULL_RECT)
	_track.offset_left = 100
	_track.offset_right = -100
	_track.offset_top = 18
	_track.offset_bottom = -92
	c.add_child(_track)
	var v := R.col(c, -4)
	v.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	v.offset_top = -86
	v.offset_left = 26
	v.offset_right = -26
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name = R.label(v, "", R.T_BIG, R.on(col), true)
	_about = R.label(v, "", R.T_SMALL, R.on(col), true)
	for l in [_name, _about]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var dark := col.lerp(R.NIGHT, 0.6)
	_side(c, -1, dark, func(): _step_map(-1))
	_side(c, 1, dark, func(): _step_map(1))


func _ship_card(parent: Node) -> void:
	var c := _card(parent, R.NIGHT_UP)
	var h := R.row(c, 18)
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 92
	h.offset_right = -92
	h.offset_top = 14
	h.offset_bottom = -14
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ship = P.Ship.new(_look, 130 if get_viewport_rect().size.x > 1250 else 96)
	_ship.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_ship)
	var v := R.col(h, 4)
	R.grow(v)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_ship_name = R.label(v, "", R.T_BIG, R.CREAM, true)
	_ship_about = R.label(v, "", R.T_SMALL, R.SOFT)
	_ship_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ship_about.custom_minimum_size = Vector2(120, 62)
	for t in ["speed", "grip", "easy to drive"]:
		var r := R.row(v, 10)
		var l := R.label(r, t, R.T_SMALL, R.CREAM)
		l.custom_minimum_size.x = 126
		var b := P.Bar.new(0.5, R.SUN)
		b.custom_minimum_size.x = 60
		R.grow(b)
		r.add_child(b)
		_bars.append(b)
	var side := R.NIGHT_UP.lerp(R.CREAM, 0.10)
	_side(c, -1, side, func(): _step_ship(-1))
	_side(c, 1, side, func(): _step_ship(1))


func _level_row(parent: Node) -> void:
	if kind == "arcade":
		R.label(parent, "how fast should they be?", R.T_SMALL, R.SOFT)
		R.choice(parent, D.LEVELS.map(func(l): return l["name"]), D.level, func(i):
			D.level = i
			D.save(), 118.0)
		return
	var r := R.row(parent, 14)
	var minus := R.button(r, "–", func(): _step_level(-1), R.NIGHT_UP, Vector2(R.TOUCH, R.TOUCH), R.T_BIG)
	minus.tooltip_text = "easier"
	var v := R.col(r, 4)
	R.grow(v)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_level = R.label(v, "", R.T_BODY, R.CREAM)
	_segs = P.Glyph.new(func(ci: Control, _c):
		var many := Game.DIFF_NAMES.size()
		var w := (ci.size.x + 5.0) / many
		for i in many:
			ci.draw_style_box(R.flat(R.SUN if i <= Game.difficulty else R.NIGHT_LINE, 5), Rect2(i * w, 0, w - 5.0, ci.size.y)))
	_segs.custom_minimum_size = Vector2(200, 14)
	v.add_child(_segs)
	var plus := R.button(r, "+", func(): _step_level(1), R.NIGHT_UP, Vector2(R.TOUCH, R.TOUCH), R.T_BIG)
	plus.tooltip_text = "harder"


# --- Choosing -----------------------------------------------------------------------

func _step_map(d: int) -> void:
	_set_map((Game.selected_map + d + Game.MAPS.size()) % Game.MAPS.size())


func _set_map(i: int) -> void:
	Game.selected_map = i
	Prefs.last_map = String(Game.current_map()["name"])
	Prefs.save_prefs()
	_refresh()


func _step_ship(d: int) -> void:
	_look = (_look + d + Game.CHARACTERS.size()) % Game.CHARACTERS.size()
	if Game.ship_unlocked(_look):
		Game.character = _look
		Prefs.save_prefs()
	_refresh()


func _step_level(d: int) -> void:
	Game.difficulty = clampi(Game.difficulty + d, 0, Game.DIFF_NAMES.size() - 1)
	Prefs.save_prefs()
	_refresh()


func _refresh() -> void:
	var m := Game.current_map()
	_track.show_map(m)
	_name.text = String(m["name"])
	_about.text = about(m)
	var open := Game.ship_unlocked(_look)
	_ship.show_ship(_look, not open)
	_ship_name.text = P.ship_name(_look)
	_ship_about.text = String(Game.CHARACTERS[_look]["tag"]).to_lower() if open \
		else "locked. " + Game.ship_unlock_hint(_look).to_lower()
	if _times:
		_times.text = "today's times" if _today() else "best times"
	var f := P.ship_feel(_look)
	for i in 3:
		_bars[i].put(f[i])
	_go.disabled = not open
	if _level:
		_level.text = "level %d, %s" % [Game.difficulty + 1, P.level_word(Game.difficulty)]
		_segs.queue_redraw()
	if _extra and kind == "trial":
		var every: int = Game.cfg_alt_laps
		_extra.text = "%sas many laps as you like%s" % ["racing %s, %s. " % [Game.dl_ghost_who, Game.fmt_time(float(Game.dl_ghost["best_lap"]))]
			if Prefs.ghost_pick and Game.dl_ghost.has("best_lap") and Game.dl_ghost_map == m["name"] else "", "" if every == 0 else ", with a new ship every %s" % ("lap" if every == 1 else "%d laps" % every)]
	elif _extra:
		_extra.text = "%d laps%s" % [laps if laps > 0 else Game.race_laps(m),
			", after %s of qualifying" % Game.fmt_quali(quali) if quali > 0.0 else ""]


## The one line under a circuit's name: what matters for this mode.
static func about(m: Dictionary) -> String:
	var t := String(m["diff"]).to_lower()
	if kind == "arcade":
		var st := D.stars(String(m["name"]))
		return "%s, %d laps%s" % [t, D.laps_for(m), ", %d star%s" % [st, "" if st == 1 else "s"] if st > 0 else ""]
	var rec := Game.load_rec(String(m["name"]))
	if float(rec["best_lap"]) < INF:
		return "%s, your best is %s" % [t, Game.fmt_time(rec["best_lap"])]
	return "%s, no lap of yours yet" % t


func _all_circuits() -> void:
	C.open(self, "circuits", {
		"note": func(i): return about(Game.MAPS[i]).replace("your best is ", "").replace(", no lap of yours yet", ""),
		"lit": func(i): return i == Game.selected_map,
		"pick": _set_map})


func _close() -> void:
	if _list:
		_list.queue_free()
		_list = null
	_refresh()


func _trails() -> void:
	_list = Control.new()
	add_child(_list)
	var pg := R.page(_list, "trails", func():
		_close())
	R.label(pg["body"], "win stars in arcade to open new trails. they change how you look, never how fast you are.", R.T_BODY, R.SOFT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var g := GridContainer.new()
	g.columns = 3 if get_viewport_rect().size.x > 900 else 1
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	R.grow(g)
	(pg["body"] as Node).add_child(g)
	for i in D.TRAILS.size():
		var t: Dictionary = D.TRAILS[i]
		var open := D.stars() >= int(t["stars"])
		var on: bool = D.trail() == t
		var b := R.button(g, "", func():
			if not open:
				return
			D.data()["trail"] = i
			D.save()
			_close()
			_trails(), R.CREAM if on else R.NIGHT_UP, Vector2(0, 150))
		R.grow(b)
		b.disabled = not open
		b.add_child(P.Glyph.new(func(ci: Control, c: Vector2):
			var cols: Array = t["cols"]
			var w := 46.0 / cols.size()
			for s in cols.size():
				var pts := PackedVector2Array()
				for q in 40:
					var x := q / 39.0
					pts.append(Vector2(30 + x * (ci.size.x - 60), 48 + sin(x * 5.0) * 14.0 + (s - (cols.size() - 1) * 0.5) * w))
				if t.has("dash"):
					for q in range(0, 39, 3):
						ci.draw_line(pts[q] , pts[mini(q + 3, 39)], Color(cols[(q / 3 + s) % 2], 1.0 if open else 0.3), w)
				else:
					ci.draw_polyline(pts, Color(Color(cols[s]), 1.0 if open else 0.3), w - 3.0, true)))
		var l := R.label(b, String(t["name"]) if open else "%s, at %d stars" % [t["name"], t["stars"]], R.T_BODY, R.NIGHT if on else R.CREAM)
		l.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		l.offset_top = -52
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


const LAPS := [0, 3, 5, 7, 10]
const SWAPS := [0, 1, 3, 5, 10]
const QUALI := [0.0, 60.0, 90.0, 120.0, 180.0]


func _options() -> void:
	var pg := R.over(self, "options", _refresh)
	var sc := R.scroll(pg["body"])
	var v := R.col(sc, 14)
	R.grow(v)
	if kind == "trial":
		R.label(v, "change ship by itself?", R.T_BODY, R.SOFT)
		R.choice(v, SWAPS.map(func(n): return "no" if n == 0 else ("every lap" if n == 1 else "every %d laps" % n)),
			maxi(0, SWAPS.find(Game.cfg_alt_laps)), func(i): Game.cfg_alt_laps = SWAPS[i], 130.0)
		R.gap(v, 6)
	else:
		R.label(v, "how many laps?", R.T_BODY, R.SOFT)
		R.choice(v, LAPS.map(func(n): return "usual (%d)" % Game.race_laps(Game.current_map()) if n == 0 else str(n)),
			maxi(0, LAPS.find(laps)), func(i): laps = LAPS[i])
		R.gap(v, 6)
		R.label(v, "qualifying first, to decide the start?", R.T_BODY, R.SOFT)
		R.choice(v, QUALI.map(func(s): return "no" if s == 0.0 else Game.fmt_quali(s)),
			maxi(0, QUALI.find(quali)), func(i): quali = QUALI[i])
		R.gap(v, 6)
	driving(v)


## What you see while driving. Also in settings.
static func driving(v: Node) -> void:
	R.toggle(v, "more numbers", Prefs.more_numbers, func(on): Prefs.more_numbers = on,
		"speed, how far ahead or behind you are, and records")
	R.toggle(v, "hide rivals in qualifying", Prefs.quali_hide_ai, func(on): Prefs.quali_hide_ai = on)
	R.toggle(v, "hide the live order in qualifying", Prefs.quali_hide_board, func(on): Prefs.quali_hide_board = on)
	R.toggle(v, "hide news in qualifying", Prefs.quali_hide_announce, func(on): Prefs.quali_hide_announce = on)


func _ghosts() -> void:
	load("res://ui/ghosts.gd").open(self, Game.selected_map, _refresh)


static func _today() -> bool:
	return Game.selected_map == Game.daily_map()


func start() -> void:
	Prefs.last_map = String(Game.current_map()["name"])
	Prefs.save_prefs()
	Game.tt_return_season = false
	Game.arcade_for = 0
	match kind:
		"arcade":
			get_tree().change_scene_to_file("res://arcade/arcade.tscn")
			return
	Game.roll_race_chars()
	Game.quick_grid = []
	Game.cfg_laps = laps
	Game.session_only = kind == "session"
	Game.in_cup = false
	match kind:
		"session":
			Game.cfg_quali_time = minutes
			Game.mode = Game.QUICK_QUALI
		"trial":
			Game.mode = Game.TIME_TRIAL
		"race":
			Game.cfg_quali_time = quali
			Game.mode = Game.QUICK_QUALI if quali > 0.0 else Game.QUICK
	get_tree().change_scene_to_file("res://main.tscn")

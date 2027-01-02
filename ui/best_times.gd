extends RefCounted
## Best times for one circuit: everyone's, today's, and the ones you kept.
## Any of them can be raced against.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const C := preload("res://ui/circuits.gd")
const OTHERS := preload("res://ui/others.gd")
const LAPS := preload("res://ui/laps.gd")
const KEEP := LAPS.KEEP
const FAR := 0.5               # seconds: further ahead than this is no goal for the next lap

var host: Node
var pg: Dictionary
var map := 0
var _wait := 0                 # which question we are waiting on
var tab := 0
var _list: VBoxContainer
var _where: Button
var _tabs: Array
var _say: Label
var _pick_for := Callable()    # a race on hold that wants another lap to race
var _who := ""                 # whose lap you asked for
var _want := INF               # and its time
var _gone := {}                # laps that turned out not to be there
var _day := 0                  # today, unless it was yesterday when this opened
var _look := false
var _go: Button


## `pick`: someone is waiting for a lap from this circuit: it is put ready, and
## this runs. `today`: opens on today's times. `look`: only to look, mid-race.
static func open(on: Node, at: int, pick := Callable(), today := false, look := false) -> void:
	var b = new()
	b.host = on
	b.map = at
	b._pick_for = pick
	b.tab = int(today)
	b._look = look
	b._day = Game.daily_day()
	b._build()


## How long today's circuit still counts, in words.
static func left() -> String:
	var m := Game.daily_secs_left() / 60
	return "%d min left" % maxi(1, m) if m < 60 else "%d h %02d min left" % [m / 60, m % 60]


## Your row in a list from the server, or -1.
static func place(rows: Array, me: String) -> int:
	return rows.find_custom(func(d): return is_mine(d, me))


static func is_mine(d: Dictionary, me: String) -> bool:
	return d.get("local_pending", false) or (me != "" and String(d.get("uid", "")) == me)


func _build() -> void:
	pg = R.over(host, "best times")
	var keep := Node.new()                  # keeps this object alive with its page
	keep.set_meta("page", self)
	pg["self"].add_child(keep)
	_where = R.button(pg["head"], "", _pick, R.NIGHT_UP, Vector2(260, R.TOUCH))
	_go = R.button(pg["head"], "drive it", func():
		Prefs.last_map = _name()
		load("res://ui/setup.gd").kind = "trial"
		host.get_tree().change_scene_to_file("res://ui/setup.tscn"), R.SUN, Vector2(170, R.TOUCH))
	var bar := R.row(pg["body"], 14)
	var hold := R.col(bar, 0)
	R.grow(hold)
	var tabs := [0, 1, 2]
	if _pick_for.is_valid() or _look:       # only laps of the circuit you are on
		_where.visible = false
		if map != Game.daily_map():
			tabs = [0, 2]
	_tabs = R.choice(hold, tabs.map(func(k): return ["everyone", "today", "kept"][k]), tabs.find(tab), func(k):
		var i: int = tabs[k]
		tab = i
		if i == 1 and not _pick_for.is_valid() and not _look:
			_day = Game.daily_day()
			map = Game.daily_map()
		_show(), 150.0)
	_say = R.words(pg["body"], "", R.T_SMALL)
	var sc := R.scroll(pg["body"])
	_list = R.col(sc, 10)
	R.grow(_list)
	var api = host.get_node_or_null("/root/Api")
	if api != null:
		api.leaderboard_loaded.connect(_got)
		api.daily_loaded.connect(func(nm, _d, data):
			if tab == 1:
				_got(nm, data, true))
		api.ghost_downloaded.connect(_ghost)
	_show()


func _name() -> String:
	return String(Game.MAPS[map]["name"])


func _pick() -> void:
	C.open(host, "circuits", {
		"note": func(i): return P.lap(Game.load_rec(String(Game.MAPS[i]["name"]))["best_lap"]),
		"lit": func(i): return i == map,
		"pick": func(i):
			map = i
			_show()})


func _show() -> void:
	_where.text = _name()
	_where.visible = tab != 1 and not _pick_for.is_valid() and not _look
	_go.visible = tab == 1 and not _look and not _pick_for.is_valid()
	R.clear(_list)
	_say.text = ["the fastest laps by anyone, ever." if _look else "the fastest laps by anyone. race them to see where they win time.",
		"%s, the same circuit for everyone. %s." % [_name(), left()],
		"laps you kept to race without internet."][tab]
	if tab == 2:
		_wait += 1
		return _kept()
	if not Prefs.share_times:
		_wait += 1
		R.words(_list, "sharing is off, so the game stays offline. turn it on to see everyone's times. your best laps are then shared too, under the name %s." % Prefs.player_name, R.T_BODY, R.CREAM)
		R.button(R.row(_list, 14), "share my best times", func():
			host.get_node("/root/Api").share(true)
			_show(), R.SUN, Vector2(290, R.TOUCH))
		return
	R.words(_list, "looking for times…")
	_wait += 1
	var mine := _wait
	host.get_tree().create_timer(6.0).timeout.connect(func():
		if mine == _wait and is_instance_valid(_list):
			_no_answer())
	var api = host.get_node_or_null("/root/Api")
	if api == null:
		return
	if tab == 1:
		api.fetch_daily_leaderboard(_name(), _day, true)
	else:
		api.fetch_leaderboard(_name())


func _no_answer() -> void:
	R.clear(_list)
	R.words(_list, "the times can't be reached right now. they need internet. your own laps are safe on this device.", R.T_BODY, R.CREAM)
	var r := R.row(_list, 14)
	R.button(r, "try again", _show, R.SUN, Vector2(180, R.TOUCH))


func _got(nm: String, data: Array, today := false) -> void:
	if not Prefs.share_times or not is_instance_valid(_list) or nm != _name() or today != (tab == 1) or tab == 2:
		return
	_wait += 1                     # an answer came
	R.clear(_list)
	var answered: bool = host.get_node_or_null("/root/Api") != null and host.get_node("/root/Api").reached
	if data.is_empty() and not answered:
		return _no_answer()
	if data.is_empty():
		R.words(_list, "no times yet. yours can be the first.")
		return
	var api = host.get_node_or_null("/root/Api")
	var me := String(api.my_uid()) if api != null else ""
	data = OTHERS.visible(data)
	var at := place(data, me)
	if at >= 0:
		_say.text = "%s you are %s of %d%s." % [_say.text.split(" race them")[0].split(" you are ")[0], R.ordinal(at + 1), data.size() if data.size() < 100 or today else 100,
			", %.3f behind the first" % (float(data[at]["time_seconds"]) - float(data[0]["time_seconds"])) if at > 0 else ""]
	if at > 0:
		_next(data[at - 1], float(data[at]["time_seconds"]), at)
		if at > (10 if R.tall(_list) else 1):      # further down it would be out of sight
			_row("%d" % (at + 1), OTHERS.shown(data[at].get("player_name", "")), int(data[at].get("ship_idx", 0)), float(data[at]["time_seconds"]), true)
	var any := data.any(func(d): return _lap_of(d) != "" and not is_mine(d, me))
	if today and _pick_for.is_valid() and not any and not data.any(func(d): return _lap_of(d) != ""):
		R.words(_list, "none of these laps can be raced yet. look under everyone.", R.T_BODY, R.CREAM)
	for i in data.size():
		var d: Dictionary = data[i]
		var mine := is_mine(d, me)
		var r := _row("%d" % (i + 1), OTHERS.shown(d.get("player_name", "")), int(d.get("ship_idx", 0)),
			float(d.get("time_seconds", INF)), mine)
		var file := _lap_of(d)
		var t := float(d.get("time_seconds", INF))
		var more := func():
			if not mine and str(d.get("uid", "")) != "":
				R.button(r, "more", func(): OTHERS.open(host, d, nm, today, func():
					_show()
					_say.text = "hidden. to undo it, open settings and choose hidden players."), R.NIGHT_LINE, Vector2(100, 64), R.T_SMALL).tooltip_text = "hide or report"
		if file == "":
			if any and not mine:            # no lap to race: the times stay in line
				var room := Control.new()
				room.custom_minimum_size.x = 110 if _look else 254
				r.add_child(room)
			more.call()
			continue
		var have := FileAccess.file_exists(KEEP + file.get_file())
		var b: Button
		b = R.button(r, "kept" if have else "keep", func():
			if FileAccess.file_exists(KEEP + file.get_file()):
				return
			Game.set_ghost_label(file.get_file(), OTHERS.shown(d["player_name"]))
			_ask(file, true, t), R.NIGHT_LINE, Vector2(110, 64), R.T_SMALL)
		if not _look:
			R.button(r, "take it" if _pick_for.is_valid() else "race it", func():
				_who = OTHERS.shown(d["player_name"])
				_ask(file, false, t), R.TEAL, Vector2(130, 64), R.T_SMALL)
		more.call()


## The file with the lap behind this time, or "".
func _lap_of(d: Dictionary) -> String:
	var file := str(d.get("ghost_file", ""))
	return "" if file == "<null>" or _gone.has("%s %.3f" % [file, float(d.get("time_seconds", INF))]) else file


## The one just ahead of you: near enough to catch, and with a lap to chase
## where the list has one.
func _next(d: Dictionary, yours: float, place_: int) -> void:
	var who := OTHERS.short(d.get("player_name", ""))
	var file := _lap_of(d)
	var p := PanelContainer.new()
	var sb := R.flat(R.NIGHT, 18, 0)
	sb.set_border_width_all(3)
	sb.border_color = R.TEAL
	sb.content_margin_left = 20
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.y = R.TOUCH
	p.name = "Next"
	_list.add_child(p)
	var r := R.row(p, 14)
	var gap := yours - float(d["time_seconds"])
	var say := "next to beat: %s, %s, %.3f ahead of you." % [who, R.ordinal(place_), gap]
	var near := _within_reach(yours) if gap > FAR else ""
	if near != "":
		say = "%s then %s, %.3f ahead of you." % [near, who, gap]
	R.words(r, say, R.T_BODY, R.CREAM).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if file != "" and not _look:
		R.button(r, "race that lap", func():
			_who = who
			_ask(file, false, float(d["time_seconds"])), R.TEAL, Vector2(200, 64), R.T_BODY)


## A goal of your own, for when the next one is far away.
func _within_reach(yours: float) -> String:
	var rec := Game.load_rec(_name())
	var best := float(rec["best_lap"])
	if best < yours - 0.0005:
		return "first, your own best: %s, %.3f quicker." % [Game.fmt_time(best), yours - best]
	var parts: float = Array(rec["zone_best"]).reduce(func(n, z): return n + float(z), 0.0)
	if parts < minf(yours, best) - 0.02:
		return "first, your best parts in one lap: %s." % Game.fmt_time(parts)
	return ""


func _row(rank: String, who: String, ship: int, t: float, mine: bool) -> HBoxContainer:
	var p := PanelContainer.new()
	var sb := R.flat(R.CREAM if mine else R.NIGHT_UP, 18)
	sb.content_margin_left = 20
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.y = R.TOUCH
	_list.add_child(p)
	var r := R.row(p, 14)
	var ink := R.NIGHT if mine else R.CREAM
	if rank != "":
		var k := R.label(r, rank, R.T_BODY, ink)
		k.custom_minimum_size.x = 44
	var s := P.Ship.new(clampi(ship, 0, Game.CHARACTERS.size() - 1), 52)
	s.ring = false
	r.add_child(s)
	var n := R.label(r, who + (" (you)" if mine else ""), R.T_BODY, ink)
	n.clip_text = true
	R.grow(n)
	if t < INF:
		R.label(r, Game.fmt_time(t), R.T_BODY, ink).add_theme_font_override("font", R.figures(true))
	for c in r.get_children():
		if c is Label:
			c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return r


func _ask(file: String, keep: bool, t: float) -> void:
	_want = t
	_say.text = "getting that lap…"
	var api = host.get_node_or_null("/root/Api")
	if api != null:
		api.download_ghost(file, keep)
	host.get_tree().create_timer(12.0).timeout.connect(func():
		if is_instance_valid(_say) and _say.text == "getting that lap…":
			_say.text = "that did not work. check your connection and try again.")


func _ghost(file: String, data: PackedByteArray, keep := false) -> void:
	if not is_instance_valid(_list):
		return
	# Today's list promises the lap of that very time. They may have gone quicker
	# since, or it was taken down: no other lap is passed off as this one.
	var lap := LAPS.read(data)
	if not lap.has("ghost_pos") or (tab == 1 and absf(float(lap.get("best_lap", INF)) - _want) > 0.0005):
		_gone["%s %.3f" % [file, _want]] = true
		_show()
		_say.text = "that lap isn't there any more."
		return
	if keep:
		_store(file.get_file(), data)
		_show()
	else:
		_race(data)


func _store(file: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_absolute(KEEP)
	var f := FileAccess.open(KEEP + file, FileAccess.WRITE)
	if f:
		f.store_buffer(data)
		f.close()


## Put that lap on the road and go.
func _race(data: PackedByteArray) -> void:
	var f := FileAccess.open(Game._dl_ghost_path(_name()), FileAccess.WRITE)
	if f:
		f.store_buffer(data)
		f.close()
	Game.dl_ghost_who = _who
	Game.dl_ghost_mine = false
	Prefs.ghost_pick = true                 # you asked for it, so it shows
	if _pick_for.is_valid():
		Prefs.save_prefs()
		pg["close"].call()
		_pick_for.call()
		return
	Game.selected_map = map
	Prefs.last_map = _name()
	Prefs.save_prefs()
	Game.roll_race_chars()
	Game.session_only = false
	Game.in_cup = false
	Game.tt_return_season = false
	Game.mode = Game.TIME_TRIAL
	load("res://ui/setup.gd").kind = "trial"
	host.get_tree().change_scene_to_file("res://main.tscn")


# --- Kept on this device ---------------------------------------------------------------

func _kept() -> void:
	var all := LAPS.kept(_name())
	for k in all:
		var file: String = k["file"]
		var d: Dictionary = k["lap"]
		var r := _row("", Game.ghost_label(file), int(d.get("best_class", 0)), float(d.get("best_lap", INF)), false)
		R.button(r, "rename", func(): _rename(file), R.NIGHT_LINE, Vector2(130, 64), R.T_SMALL)
		R.button(r, "remove", func():
			DirAccess.remove_absolute(KEEP + file)
			_show(), R.NIGHT_LINE, Vector2(130, 64), R.T_SMALL)
		if not _look:
			R.button(r, "take it" if _pick_for.is_valid() else "race it", func():
				_who = Game.ghost_label(file)
				_race(FileAccess.get_file_as_bytes(KEEP + file)), R.TEAL, Vector2(130, 64), R.T_SMALL)
	if all.is_empty():
		R.words(_list, "nothing kept for %s yet. choose \"keep\" next to a lap, or paste one a friend sent you." % _name())
	var r := R.row(_list, 14)
	R.button(r, "copy my best lap", _copy, R.NIGHT_UP, Vector2(270, R.TOUCH))
	R.button(r, "paste a lap", _paste, R.NIGHT_UP, Vector2(200, R.TOUCH))


func _copy() -> void:
	if float(Game.load_rec(_name())["best_lap"]) == INF:
		_say.text = "you have no lap here yet."
		return
	DisplayServer.clipboard_set(Marshalls.raw_to_base64(Game.replay_bytes(_name()).compress(FileAccess.COMPRESSION_GZIP)))
	_say.text = "copied. send it to a friend, and they can paste it here."


## A pasted lap is someone else's: it is kept as a lap to race, and never
## touches your own records.
func _paste() -> void:
	var packed := Marshalls.base64_to_raw(DisplayServer.clipboard_get().strip_edges())
	var bytes := packed.decompress_dynamic(8 << 20, FileAccess.COMPRESSION_GZIP) if packed.size() > 2 and packed[0] == 0x1f else PackedByteArray()
	if not LAPS.read(bytes).has("ghost_pos"):
		_say.text = "there is no lap to paste. copy the text your friend sent, all of it."
		return
	_ask_name("a friend", func(n):
		var file := "%s_%s.dat" % [n.to_lower().validate_filename().replace(" ", "-"), _name().to_lower().replace(" ", "_")]
		_store(file, bytes)
		Game.set_ghost_label(file, n)
		_show())


func _rename(file: String) -> void:
	_ask_name(Game.ghost_label(file), func(n):
		Game.set_ghost_label(file, n)
		_show())


func _ask_name(now: String, cb: Callable) -> void:
	var q := R.over(host, "whose lap is it?")
	var r := R.row(q["body"], 14)
	var e := R.field(r, now, 18)
	R.grow(e)
	var save := func():
		var n := e.text.strip_edges()
		q["close"].call()
		cb.call(n if n != "" else "a friend")
	R.button(r, "save", save, R.SUN, Vector2(170, R.TOUCH))
	e.text_submitted.connect(func(_t): save.call())
	e.grab_focus()

extends Control
## roce's front page: the word, four ways to drive, and everything else one tap
## away. Two taps from here to the road.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const W := preload("res://ui/word.gd")
const OPENING := preload("res://ui/opening.gd")
const SETUP := preload("res://ui/setup.gd")

var _today: Label
var _word: W


func _ready() -> void:
	get_window().title = "roce"
	# Back here = out of any room. Tear down stale network state, or the leftover
	# peer sends the NEXT solo session down multiplayer code paths.
	if multiplayer.multiplayer_peer != null or Network.is_hosting:
		Network.leave_game()
	if Game.mode in [Game.MULTIPLAYER, Game.MULTIPLAYER_QUALI, Game.MULTIPLAYER_SETUP]:
		Game.mode = Game.QUICK
	if Prefs.player_name == "":
		# Straight to the game: a name is made up for you, settings can change it.
		Prefs.player_name = load("res://ui/username_screen.gd").made_up()
		Prefs.save_prefs()
	Game.clear_dl_ghosts()
	Game.level_back()
	if get_node_or_null("/root/OfflineSync"):
		get_node("/root/OfflineSync").flush_if_online()

	var pg := R.page(self, "")
	pg["head"].queue_free()
	var body: VBoxContainer = pg["body"]
	var tall := R.tall(self)
	if tall:
		var sc := R.scroll(body)
		body = R.col(sc, 18)
		R.grow(body, true)
	var halves := R.split(body, 22)

	var left := R.col(halves, 18)
	R.grow(left, true)
	left.size_flags_stretch_ratio = 0.72
	_word = W.new()
	_word.custom_minimum_size = Vector2(300, 170)
	R.grow(_word)
	left.add_child(_word)
	_daily(left)

	var right := R.col(halves, 14)
	R.grow(right, true)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	g.add_theme_constant_override("v_separation", 14)
	R.grow(g, true)
	right.add_child(g)
	_mode(g, "arcade", "bumps and power-ups", "arcade", _arcade_sign)
	_mode(g, "race", "eight ships, clean racing", "race", _flag_sign)
	_mode(g, "qualifying", "one fast lap wins", "session", _clock_sign)
	_mode(g, "time trial", "you and the road", "trial", _ghost_sign)
	var more := R.row(right, 14)
	_side(more, "cups", _cups_line(), "res://ui/cup_hub.tscn")
	_side(more, "season", _season_line(), "res://ui/seasons.tscn")
	_side(more, "together", "on one wi-fi", "res://ui/multiplayer_lobby.tscn")

	var end := R.col(body, -10)
	var foot := R.row(end, 14)
	for e in [["best times", _best], ["your laps", func(): _to("res://ui/stats_hub.tscn")], ["how to play", _how], ["settings", _settings]]:
		R.grow(R.button(foot, e[0], e[1], R.NIGHT, Vector2(150, R.TOUCH)))
	P.made_by(pg["body"] if tall else end)       # always in view

	if OPENING.wanted():
		var o := OPENING.new()
		o.home = _word
		_word.self_modulate.a = 0.0
		o.finished.connect(func():
			_word.self_modulate.a = 1.0
			Sfx.music(true))         # not a note before the menu itself is there
		add_child(o)
	else:
		Sfx.music(true)


func _to(path: String) -> void:
	get_tree().change_scene_to_file(path)


func _drive(kind: String) -> void:
	SETUP.kind = kind
	_to("res://ui/setup.tscn")


# --- Blocks -------------------------------------------------------------------------

func _mode(parent: Node, title: String, note: String, kind: String, sign: Callable) -> void:
	var b := R.button(parent, "", func(): _drive(kind), SETUP.KINDS[kind]["col"], Vector2(260, 160))
	R.style_button(b, SETUP.KINDS[kind]["col"], 28)
	b.tooltip_text = title
	R.grow(b, true)
	var s := P.Glyph.new(sign)
	s.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	s.offset_left = -118
	s.offset_right = -18
	s.offset_top = 8
	s.offset_bottom = 98
	b.add_child(s)
	var v := R.col(b, -4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	v.offset_left = 24
	v.offset_right = -12
	v.offset_top = -88
	var ink := R.on(SETUP.KINDS[kind]["col"])
	R.label(v, title, 40, ink, true)
	R.label(v, note, R.T_SMALL, ink, true).clip_text = true


func _side(parent: Node, title: String, note: String, to: String) -> void:
	var b := R.button(parent, "", func(): _to(to), R.NIGHT_UP, Vector2(150, 104))
	R.grow(b)
	b.tooltip_text = title
	var v := R.col(b, -4)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.fill(v, 22, 0, 10, 0)
	R.label(v, title, 30, R.CREAM, true)
	R.label(v, note, R.T_SMALL, R.SOFT).clip_text = true


## One circuit a day, the same for everyone. The card drives it, the strip on it
## opens everyone's times.
func _daily(parent: Node) -> void:
	var i := Game.daily_map()
	var m: Dictionary = Game.MAPS[i]
	var b := R.button(parent, "", func():
		Prefs.last_map = String(m["name"])
		Game.selected_map = i
		_drive("trial"), R.NIGHT_UP, Vector2(300, 250))
	R.style_button(b, R.NIGHT_UP, 28)
	R.grow(b, true)
	b.tooltip_text = "today's circuit"
	var t := P.Track.new(m, R.CREAM, 10.0)
	b.add_child(R.fill(t, 24, 14, 24, 138))
	var l := R.label(b, "today: %s" % m["name"], 30, R.CREAM, true)
	l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_left = 24
	l.offset_top = -134
	l.offset_bottom = -92

	var r := R.line(b, func():
		load("res://ui/best_times.gd").open(self, i, Callable(), true), 78, R.NIGHT_LINE)
	var strip := r.get_parent() as Button
	R.style_button(strip, R.NIGHT_LINE, 20)
	strip.tooltip_text = "today's times"
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_left = 10
	strip.offset_right = -10
	strip.offset_top = -88
	strip.offset_bottom = -10
	R.fill(r, 16, 0, 12, 0)
	var v := R.col(r, -5)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	R.grow(v)
	_today = R.label(v, "today's times", R.T_BODY, R.CREAM, true)
	_today.add_theme_font_override("font", R.figures(true))
	_today.clip_text = true
	var under := R.label(v, "who is quickest?", R.T_SMALL, R.CREAM)
	under.clip_text = true
	var a := P.arrow(1.0)
	a.custom_minimum_size.x = 26
	r.add_child(a)
	var api := get_node_or_null("/root/Api")
	if api == null:
		return
	api.daily_loaded.connect(func(nm, _day, data):
		if nm != m["name"] or not is_instance_valid(_today) or not api.reached:
			return
		if data.is_empty():
			under.text = "none yet. be the first"
			return
		var at: int = load("res://ui/best_times.gd").place(data, String(api.my_uid()))
		_today.text = "1st %s, %s" % [Game.fmt_time(float(data[0].get("time_seconds", 0.0))),
			"you" if at == 0 else load("res://ui/others.gd").shown(data[0].get("player_name", ""))]
		under.text = ("you lead. see all %d" % data.size() if at == 0 else "you are %s of %d" % [R.ordinal(at + 1), data.size()]) if at >= 0 \
			else "%d time%s today, none of yours yet" % [data.size(), "" if data.size() == 1 else "s"])
	api.fetch_daily_leaderboard(String(m["name"]), Game.daily_day())


func _cups_line() -> String:
	if Game.cup_active >= 0:
		return P.cup_name(Game.cup_active)
	var n := 0
	for i in Game.CUPS.size():
		n += int(Prefs.cup_medal(i) > 0)
	return "%d of %d medals" % [n, Game.CUPS.size()]


func _season_line() -> String:
	var on := Game.seasons.filter(func(s): return s.has("rounds") and int(s["round"]) < s["rounds"].size())
	if on.size() == 1:
		return "round %d of %d" % [int(on[0]["round"]) + 1, on[0]["rounds"].size()]
	return "many races" if on.is_empty() else "%d going on" % on.size()


func _best() -> void:
	load("res://ui/best_times.gd").open(self, Game.selected_map)


func _how() -> void:
	var h: Control = load("res://ui/how_to.gd").new()
	add_child(h)
	R.cover(h)


func _settings() -> void:
	load("res://ui/settings.gd").open(self)


# --- Signs, drawn from what is in the race -------------------------------------------

func _arcade_sign(ci: Control, c: Vector2) -> void:
	for k in 2:
		var o := c + Vector2(-20 + 40 * k, 8 - 16 * k)
		ci.draw_circle(o, 21, R.CREAM if k == 0 else R.SUN, true, -1.0, true)
		ci.draw_colored_polygon(PackedVector2Array([o + Vector2(11, 0), o + Vector2(-7, 8), o + Vector2(-3, 0), o + Vector2(-7, -8)]), R.NIGHT)
	for a in [-1.9, -1.3, 1.2, 1.8]:
		ci.draw_line(c + Vector2.from_angle(a) * 30, c + Vector2.from_angle(a) * 42, R.CREAM, 5.0, true)


func _flag_sign(ci: Control, c: Vector2) -> void:
	for y in 4:
		for x in 5:
			if (x + y) % 2 == 0:
				ci.draw_rect(Rect2(c + Vector2(-40 + x * 17, -34 + y * 17), Vector2(17, 17)), R.CREAM)


func _clock_sign(ci: Control, c: Vector2) -> void:
	ci.draw_arc(c + Vector2(0, 4), 31, 0, TAU, 48, R.CREAM, 7.0, true)
	ci.draw_line(c + Vector2(0, 4), c + Vector2(13, -11), R.CREAM, 7.0, true)
	ci.draw_line(c + Vector2(-9, -39), c + Vector2(9, -39), R.CREAM, 7.0, true)


func _ghost_sign(ci: Control, c: Vector2) -> void:
	for k in 3:
		ci.draw_line(c + Vector2(-46, -9 + k * 9), c + Vector2(12, -9 + k * 9), [R.TEAL_TEXT, R.SUN, R.PINK][k], 7.0, true)
	P.badge_ship(ci, c + Vector2(14, 0), 0.0, 27.0, SETUP.KINDS["trial"]["col"])

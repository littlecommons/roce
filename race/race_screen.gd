extends CanvasLayer
## Everything drawn on top of a race, a qualifying session or a time trial:
## numbers while driving, pause, results and the details behind them. The race
## itself lives in grand_prix.gd (g); this only reads it and presses its buttons.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const FOOT := preload("res://ui/pause_foot.gd")
const GHOST := preload("res://race/ghost.gd")
const HINTS := preload("res://ui/hints.gd")
const CHART := preload("res://ui/chart.gd")
const MINIMAP := preload("res://ui/race_minimap.gd")

var g
var kind := "race"                # race · quali · trial
var touch := false
var pause_on := false
var results_on := false

var _hud: Control
var _card: PanelContainer          # top left, all of the next ones. "more numbers" gives it a ground
var _big: Label                    # your place, or the lap clock in a time trial
var _gap: Label                    # more numbers: how far off your best lap, live
var _speed: Label                  # more numbers
var _under: Label
var _day: Label                    # today's circuit: the best time of everyone
var _parts: Control                # more numbers: four marks that fill as you go
var _near: Label                   # who is just ahead and just behind
var _record: Label                 # more numbers
var _mid: Label                    # lap, or what is left of the session
var _clock: Label                  # this lap, running
var _say: Label
var _news: Label                   # quieter line under it (the race talks here)
var _board: Label
var _count: Label
var _pause_btn: Button
var _again_btn: Button             # quali and trial: straight to a fresh lap
var _map: Node2D
var _hints: HINTS
var _sheet: Control
var _details: Control
var _rows: VBoxContainer
var _say_left := 0.0
var _laps_seen := 0
var _tick := 0
var _tab := 0
var _settled := false
var waiting := false
var _ink := R.CREAM


func build() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	touch = OS.has_feature("mobile") or OS.has_environment("ROCE_TOUCH")
	kind = "trial" if g._mode == Game.TIME_TRIAL else ("quali" if g._time_quali else "race")
	_hud = Control.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_card)
	var v := R.col(_card, 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var first := R.row(v, 10)
	_big = _text(76, R.CREAM, true, false, first)
	_gap = _text(R.T_BIG, R.CREAM, true, false, first)
	var second := R.row(v, 10)
	_under = _text(R.T_BODY, R.CREAM, false, false, second)
	_speed = _text(R.T_BODY, R.CREAM, false, false, second)
	for l in [_gap, _speed]:
		l.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_day = _text(R.T_SMALL, R.SUN, false, false, v)
	_parts = P.Glyph.new(_draw_parts)
	_parts.custom_minimum_size.y = 46
	v.add_child(_parts)
	_near = _text(R.T_SMALL, R.CREAM, false, false, v)
	_record = _text(R.T_SMALL, R.SOFT, false, false, v)
	for l in [_day, _near, _record]:          # a long name ends in dots, it never widens the card
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mid = _text(60 if kind == "quali" else R.T_BIG, R.CREAM, kind == "quali", true)
	_clock = _text(R.T_BODY, R.CREAM, false, true)
	_say = _text(40, R.CREAM, true, true)
	_news = _text(R.T_BODY, R.CREAM, false, true)
	_board = _text(R.T_SMALL)
	_board.add_theme_constant_override("line_spacing", -1)
	var back := R.flat(Color(R.NIGHT, 0.9), 18)       # it lies over the road, so it brings its own ground
	back.content_margin_left = 14
	back.content_margin_right = 18
	back.content_margin_top = 10
	back.content_margin_bottom = 12
	_board.add_theme_stylebox_override("normal", back)
	_count = _text(190, R.CREAM, true, true)
	_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for l in [_big, _under, _clock, _mid, _board, _near, _gap, _speed, _day, _record]:
		l.add_theme_font_override("font", R.figures(l == _big or (l == _mid and kind == "quali")))

	_map = MINIMAP.new()
	_hud.add_child(_map)
	_map.setup(g.track)
	_map.racers = g.racers
	_map.visible = kind != "quali"

	_pause_btn = R.button(_hud, "", func(): pause(true), Color(R.NIGHT, 0.85), Vector2(R.TOUCH, R.TOUCH))
	_pause_btn.focus_mode = Control.FOCUS_NONE
	_pause_btn.accessibility_name = "pause"
	_pause_btn.add_child(P.bars())
	if kind == "trial":
		_big.text = Game.fmt_time(0.0)
	if kind != "race":
		_again_btn = R.button(_hud, "new lap", fresh_lap, Color(R.NIGHT, 0.85), Vector2(150, R.TOUCH))
		_again_btn.focus_mode = Control.FOCUS_NONE
		if not touch:
			_again_btn.text = "new lap (r)"
			_again_btn.custom_minimum_size.x = 180

	_hints = HINTS.new()
	_hints.touch = touch
	add_child(_hints)
	get_viewport().size_changed.connect(_layout)
	_card.resized.connect(_seat_words)
	_dress()
	_card.visible = not Prefs.more_numbers      # no empty box during the countdown
	_board.visible = false


func _exit_tree() -> void:
	if get_viewport() and get_viewport().size_changed.is_connected(_layout):
		get_viewport().size_changed.disconnect(_layout)


func _text(size: int, col := R.CREAM, bold := false, centre := false, on: Node = _hud) -> Label:
	var l := R.label(on, "", size, col, bold)
	l.add_theme_color_override("font_outline_color", R.NIGHT)
	l.add_theme_constant_override("outline_size", 12)
	if centre:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


## With "more numbers" the corner is one small card on its own ground. Without,
## the same words stand free. The switch is in settings, also during a pause.
func _dress() -> void:
	var data: bool = Prefs.more_numbers
	var ground: StyleBox = StyleBoxEmpty.new()
	if data:
		ground = R.flat(Color(R.NIGHT, 0.9), 22)
		ground.content_margin_left = 18
		ground.content_margin_right = 18
		ground.content_margin_top = 4
		ground.content_margin_bottom = 12
	_card.add_theme_stylebox_override("panel", ground)
	_card.custom_minimum_size.x = 356.0 if data else 440.0
	_big.add_theme_font_size_override("font_size", 56 if data else (76 if kind == "trial" else 96))
	for c in [_gap, _speed, _parts, _record]:
		c.visible = data
	_layout()


func _layout() -> void:
	var vs := get_viewport().get_visible_rect().size
	_hud.size = vs
	var s := R.safe(_hud)
	var l := maxf(34.0, s.x + 8)
	var t := maxf(18.0, s.y + 6)
	var r := vs.x - maxf(34.0, s.z + 8)
	var tall := R.tall(_hud)
	_card.position = Vector2(l, t - (0 if Prefs.more_numbers else 14))
	_card.reset_size()
	var top := t + (100.0 if tall and kind != "race" else 0.0)
	_mid.position = Vector2(vs.x * 0.5 - 200, top - (8 if kind == "quali" else 0))
	_mid.size = Vector2(400, 60)
	_clock.position = Vector2(vs.x * 0.5 - 200, top + (62 if kind == "quali" else 44))
	_clock.size = Vector2(400, 40)
	_seat_words()
	_count.size = vs
	_pause_btn.position = Vector2(r - R.TOUCH, t)
	if _again_btn:
		_again_btn.position = Vector2(r - R.TOUCH - 12 - _again_btn.custom_minimum_size.x, t)
	_map.position = Vector2(r - _map.size.x, t + R.TOUCH + 14)
	var under_map: float = 0.0 if kind == "quali" else _map.size.y + 8.0
	_board.position = Vector2(r - 236, t + R.TOUCH + 14 + under_map)
	_hints.seat()


## The big line and the quiet one under it: in the middle, but never over the
## corner and never over your ship. On an iPad below the corner, else as far to the
## right as it takes, and a bit smaller if the right side is close.
func _seat_words() -> void:
	var vs := get_viewport().get_visible_rect().size
	var edge := _card.position.x + _card.size.x
	if not Prefs.more_numbers:                 # no ground there, so only its words count
		edge = 0.0
		for w in [_big, _under, _day, _near]:
			if w.is_visible_in_tree() and w.text != "":
				edge = maxf(edge, _card.position.x + minf(_wide(w), _card.size.x))
	edge = edge + 18.0 if _card.visible and edge > 0.0 else 0.0
	var y := vs.y * 0.21
	var end: float = (_board if kind == "quali" else _map).position.x - 10.0
	var under := maxf(y, _card.position.y + _card.size.y + 10.0)
	if edge > 0.0 and end - edge < 560.0 and under + 94.0 < vs.y * 0.5 - 60.0:
		y = under
		edge = 0.0
	for w in [_say, _news]:
		var full: int = 40 if w == _say else R.T_BODY
		w.add_theme_font_size_override("font_size", full)
		if edge > 0.0:
			w.add_theme_font_size_override("font_size", clampi(int(full * (end - edge) / maxf(1.0, _wide(w))), 24, full))
		w.size = Vector2(vs.x, 56 if w == _say else 40)
		var left: float = (vs.x - _wide(w)) * 0.5
		w.position = Vector2(maxf(0.0, edge - left), y if w == _say else y + 54.0)


## How wide its words really are. A label that may end in dots says almost nothing.
func _wide(l: Label) -> float:
	return l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x


# --- While driving ----------------------------------------------------------------

func say(text: String, col := R.CREAM, secs := 2.2) -> void:
	_say.text = text
	_say.add_theme_color_override("font_color", col)
	_say_left = secs
	_seat_words()


func news(text: String) -> void:
	if _news.text != text:
		_news.text = text
		_seat_words()


func countdown(n: int) -> void:
	_count.text = str(n) if n > 0 else ("go" if n == 0 else "")
	if n < 0:
		return
	_count.modulate.a = 1.0
	_count.add_theme_color_override("font_color", R.SUN if n == 0 else R.CREAM)
	if not R.calm():
		_count.pivot_offset = _count.size * 0.5
		_count.scale = Vector2(1.25, 1.25)
		create_tween().tween_property(_count, "scale", Vector2.ONE, 0.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func clock(t: float) -> void:
	(_big if kind == "trial" else _clock).text = Game.fmt_time(t)


static func who(r: Dictionary) -> String:
	return "you" if r["is_player"] else String(r["name"])


static func _word(v: float) -> String:
	return Game.fmt_time(v) if v < INF else "–"


## You are done, some rivals are not. The place can still change until they are.
func wait_for_rest() -> void:
	waiting = true
	_mid.add_theme_font_size_override("font_size", R.T_BIG)
	_mid.position.x -= 100
	_mid.size.x += 200
	Sfx.engine_stop()
	Sfx.grip_update(false, 0.0)


func draw_hud(order: Array, i: int, me: Dictionary) -> void:
	if results_on or me.is_empty():
		return
	var n := order.size()
	var place := i + 1
	if kind != "trial":
		var has: bool = kind == "race" or float(me["best_lap"]) < INF
		_big.text = R.ordinal(place) if has else ""
		_big.visible = has
		_big.add_theme_color_override("font_color", R.SUN if place == 1 and has else R.CREAM)
	match kind:
		"race":
			_under.text = "of %d" % n if n > 1 else ""
			var lap := mini(int(me["lap"]) + 1, g._laps)
			_mid.text = "last lap" if lap == g._laps and g._laps > 1 else "lap %d of %d" % [lap, g._laps]
			var a: String = g._gap_between(order[i - 1], me) if i > 0 else ""
			var b: String = g._gap_between(me, order[i + 1]) if i < n - 1 else ""
			_near.text = "\n".join([
				"%s to %s" % [a.trim_prefix("+"), who(order[i - 1])] if a != "" else "",
				"%s is %s behind" % [who(order[i + 1]), b.trim_prefix("+")] if b != "" else ""]).strip_edges()
		"quali":
			var mine := float(me["best_lap"])
			_under.text = "best %s" % Game.fmt_time(mine) if mine < INF else "no lap yet"
			if i > 0 and mine < INF:
				_near.text = "%.3f to %s" % [mine - float(order[i - 1]["best_lap"]), who(order[i - 1])]
			elif i == 0 and mine < INF and n > 1 and float(order[1]["best_lap"]) < INF:
				_near.text = "%s is %.3f behind" % [who(order[1]), float(order[1]["best_lap"]) - mine]
			else:
				_near.text = ""
			if waiting:
				_mid.text = "the others finish their last laps"
				_mid.add_theme_color_override("font_color", R.CREAM)
			elif g._quali_over:
				_mid.text = "last lap"
			else:
				var left := int(ceil(maxf(0.0, g._quali_left)))
				_mid.text = "%d:%02d" % [left / 60, left % 60]
				_mid.add_theme_color_override("font_color", R.SUN if left <= 10 else R.CREAM)
			_clock.visible = not bool(me.get("skip_lap", false)) and not waiting
			if _again_btn:
				_again_btn.visible = not g._quali_over
		"trial":
			var last := float(g._tt_laps[-1]) if not g._tt_laps.is_empty() else INF
			_under.text = "your best %s" % Game.fmt_time(g._rec["best_lap"]) if float(g._rec["best_lap"]) < INF else "no lap yet"
			_clock.text = "last %s" % Game.fmt_time(last) if last < INF else ""
			_mid.text = "lap %d" % (int(me["lap"]) + 1)
	var data: bool = Prefs.more_numbers
	_card.visible = true
	_near.visible = _near.text != "" and not data      # the live order says it there
	_day.text = g._daily_text.replace("today's best", "today") if data else g._daily_text
	_day.visible = _day.text != ""
	_lap_news(me)
	_teach(me)
	_tick += 1
	if _tick % 6 == 0:
		_board.visible = (kind == "quali" and not Prefs.quali_hide_board) or (kind == "race" and Prefs.more_numbers)
		if _board.visible:
			_board.text = _board_text(order)
		if data:
			_numbers()
		_card.size.y = 0.0               # as small as its words


func _board_text(order: Array) -> String:
	var out := PackedStringArray()
	var me := order.find_custom(func(r): return r["is_player"])
	for k in order.size():
		if kind == "race" and k > 0 and absi(k - me) > 1:
			continue                     # the leader and who you are fighting, not all eight
		var r: Dictionary = order[k]
		var v := ""
		if kind == "quali":
			var b := float(r["best_lap"])
			v = "–" if b >= INF else (Game.fmt_time(b) if k == 0 else "+%.3f" % (b - float(order[0]["best_lap"])))
		else:
			v = "" if k == 0 else String(g._gap_text(order[0], r))
		out.append("%s%d  %s  %s" % ["• " if r["is_player"] else "   ", k + 1, who(r), v])
	return "\n".join(out)


func _numbers() -> void:
	_speed.text = "%d km/h" % Game.kmh(g.player.velocity.length())
	var off: float = g.gap_to_best()
	_gap.text = "" if off >= INF else ("+%.2f" if off >= 0.005 else ("−%.2f" if off <= -0.005 else "%.2f")) % absf(off)
	_gap.add_theme_color_override("font_color", R.TEAL_TEXT if off <= -0.005 else R.CREAM)
	_record.text = _record_text()
	_record.visible = _record.text != ""
	_parts.queue_redraw()


## One line, and never the time that already stands above it.
func _record_text() -> String:
	if kind == "race" and g.sess_any_lap < INF:
		return "fastest lap %s, %s" % [Game.fmt_time(g.sess_any_lap), _driver(g.sess_fast_id)]
	if g._wr_who == "you":
		return "the record here is yours"
	if g._wr_who != "":
		return "record %s, %s" % [Game.fmt_time(g._wr_time), g._wr_who]
	if float(g._rec["any_best_lap"]) < float(g._rec["best_lap"]):       # a rival's, on this device
		return "record %s, %s" % [Game.fmt_time(g._rec["any_best_lap"]), String(g._rec["any_name"])]
	return ""


## The lap in four parts: a mark fills while you drive its part, and gets its
## time and a colour when you are through. The whole lap stays a moment longer.
func _draw_parts(ci: Control, _c: Vector2) -> void:
	var me: Dictionary = g._player_entry()
	if me.is_empty():
		return
	var out := bool(me.get("skip_lap", false)) or int(me["lap"]) < 0
	var on := int(me["zone"])
	var whole: bool = on == 0 and g._lap_flash > 0.0
	var w: float = (ci.size.x + 8.0) / g.ZONES
	var font := R.figures()
	for z in g.ZONES:
		var bar := Rect2(z * w, 9, w - 8.0, 8)
		ci.draw_style_box(R.flat(R.NIGHT_LINE, 4), bar)
		if out:
			continue
		if whole or z < on:
			var col := R.SOFT if g.p_zone_color[z] == Game.TIER_NONE else Game.tier_color(g.p_zone_color[z])
			ci.draw_style_box(R.flat(col, 4), bar)
			ci.draw_string(font, Vector2(z * w, 40), Game.fmt_time(g.p_splits[z]), HORIZONTAL_ALIGNMENT_CENTER, w - 8.0, 20, R.CREAM)
		elif z == on:
			bar.size.x = maxf(8.0, bar.size.x * clampf(float(me["prev_s"]) * g.ZONES - z, 0.0, 1.0))
			ci.draw_style_box(R.flat(R.SOFT, 4), bar)


static func _driver(id: int) -> String:
	return "you" if id == 0 else Game.driver_name(id)


## What your last lap was worth, once, in plain words.
func _lap_news(me: Dictionary) -> void:
	var laps: Array = me["lap_times"]
	if laps.size() == _laps_seen:
		return
	_laps_seen = laps.size()
	var t := float(laps[-1])
	var s := Game.fmt_time(t)
	var tier := int(g._lap_flash_tier)
	if tier in [Game.TIER_GOLD, Game.TIER_SILVER]:
		say("%s, your best here" % s, R.SUN, 2.8)
	elif g._lap_is_today:                # it beat the time on the card, whoever had it
		say("%s, best of today" % s, R.TEAL_TEXT, 2.8)
	elif tier == Game.TIER_PURPLE and kind != "trial":
		say("%s, fastest lap so far" % s, R.TEAL_TEXT, 2.8)
	else:                                # alone on the road, purple is only "since you started"
		var off := t - float(g._rec["best_lap"])
		say("%s, %.3f off your best" % [s, off] if off > 0.0005 and off < 60.0 else s)


func _teach(me: Dictionary) -> void:
	if g._mode in [Game.MULTIPLAYER, Game.MULTIPLAYER_QUALI]:
		return
	_hints.tick(get_physics_process_delta_time(), g.player.is_gripping)
	_hints.offer("steer")
	if g.started and not g.finished:
		if g.race_time > 3.0:
			_hints.offer("wall")
		if g.player.lockouts > 0:
			_hints.offer("empty")
		if g.player.crashes > 0:
			_hints.offer("teeth")
		if int(me["lap"]) >= 1:
			_hints.offer("brake")


func _process(dt: float) -> void:
	if get_tree().paused:
		return
	if results_on:                      # rivals still out there keep arriving
		_tick += 1
		if _tick % 30 == 0 and not _settled:
			_settled = g._all_finished()
			fill_rows()
		return
	_say_left -= dt
	_say.modulate.a = clampf(_say_left * 3.0, 0.0, 1.0)
	if _count.text == "go":
		_count.modulate.a = maxf(0.0, _count.modulate.a - dt * 1.4)


func fresh_lap() -> void:
	if g.finished or not g.started or pause_on:
		return
	if kind == "trial":
		g._restart_time_trial_lap()
	elif not g._quali_over:
		g._fly_restart(g._player_entry())


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed and e.index > 0 and not pause_on and not results_on:
		# A second finger can press these while the first is steering.
		if _pause_btn.get_global_rect().has_point(e.position):
			pause(true)
		elif _again_btn and _again_btn.visible and _again_btn.get_global_rect().has_point(e.position):
			fresh_lap()
	elif e is InputEventKey and e.pressed and not e.echo and e.physical_keycode == KEY_R and _again_btn and not results_on:
		fresh_lap()
	elif e.is_action_pressed("ui_cancel"):
		if FOOT.deeper(_details if _details else _sheet):
			return                       # that page has its own way back
		get_viewport().set_input_as_handled()
		if _details:
			_close_details()
		elif not results_on:
			pause(not pause_on)


# --- Pause ----------------------------------------------------------------------------

func pause(on: bool) -> void:
	if on == pause_on or results_on or g.finished:
		return
	pause_on = on
	if is_instance_valid(g.player):
		g.player.let_go()
	var mp: bool = Game.is_mp_session()
	if not mp:
		get_tree().paused = on
		if on:
			Sfx.engine_stop()
			Sfx.grip_update(false, 0.0)
	if _sheet:
		_sheet.queue_free()
		_sheet = null
	if on:
		_pause_page()


func _pause_page() -> void:
	_sheet = Control.new()
	add_child(_sheet)
	var pg := R.page(_sheet, "paused")
	var body: VBoxContainer = pg["body"]
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	var box := BoxContainer.new()
	box.vertical = R.tall(_sheet)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	body.add_child(box)
	var w := Vector2(400, R.TOUCH)
	var a := R.col(box, 14)
	var b := R.col(box, 14)
	var go := R.go(a, "keep going" if kind != "race" else "keep racing", func(): pause(false), Vector2(400, 88))
	R.button(b, "times and charts", details, R.NIGHT_UP, Vector2(400, 88))
	var again: bool = g._may_restart()
	if again:
		R.button(a, "start again", g._restart, R.NIGHT_UP, w)
	R.button(b if again and kind != "trial" else a, g._leave_word(), g._to_menu, R.NIGHT_UP, w)
	if kind == "trial":
		R.button(b, "change ship", _ships, R.NIGHT_UP, w)
		var gh := R.button(b, _ghost_word(), func(): pass, R.NIGHT_UP, w)
		gh.pressed.connect(func():
			_ghosts()
			_details.tree_exited.connect(func():
				if is_instance_valid(gh):
					gh.text = _ghost_word()))
	R.gap(body, 0)
	FOOT.add(body, _sheet, _dress)
	if not touch:
		go.grab_focus()


func _ghost_word() -> String:
	return "ghosts" if Prefs.ghost_best or Prefs.ghost_sess or Prefs.ghost_pick else "ghosts are off"


## Which laps drive along with you. It counts from the moment you keep going, on
## the lap you are on.
func _ghosts() -> void:
	_details = Control.new()
	add_child(_details)
	var pg := R.page(_details, "ghosts", _close_details)
	var v := R.col(R.scroll(pg["body"]), 14)
	R.grow(v)
	var mine := float(g._rec["best_lap"])
	R.toggle(v, "your best lap", Prefs.ghost_best, func(on): Prefs.ghost_best = on,
		"%s, in yellow" % Game.fmt_time(mine) if mine < INF else "you have no lap here yet", _ghost_sign(R.SUN))
	R.toggle(v, "your best lap since you started", Prefs.ghost_sess, func(on): Prefs.ghost_sess = on,
		"%s, in purple" % Game.fmt_time(g.session_best) if g.session_best < INF else "it comes after your first lap", _ghost_sign(g.TODAY))
	var other := float(Game.dl_ghost.get("best_lap", INF))
	R.toggle(v, "someone else's lap", Prefs.ghost_pick, func(on): Prefs.ghost_pick = on,
		"%s%s, in cream" % ["%s, " % Game.dl_ghost_who if Game.dl_ghost_who != "" else "", Game.fmt_time(other)] if other < INF
			else "none chosen yet", _ghost_sign(R.CREAM))
	R.link(v, "choose whose lap to race", func():
		load("res://ui/best_times.gd").open(_details, Game.selected_map, func():
			g._new_pick()
			_close_details()
			_ghosts()))


## A ghost as it looks on the road.
static func _ghost_sign(col: Color) -> Control:
	var s := P.Glyph.new(func(ci: Control, c: Vector2): GHOST.paint(ci, c, 17.0, col))
	s.custom_minimum_size = Vector2(44, 44)
	return s


## Time trial: the ship for your next lap, or a new one every few laps.
func _ships() -> void:
	_details = Control.new()
	add_child(_details)
	var pg := R.page(_details, "ship for the next lap", _close_details)
	var v := R.col(pg["body"], 18)
	var f := GridContainer.new()
	f.columns = 4 if R.tall(_hud) else Game.CHARACTERS.size()
	f.add_theme_constant_override("h_separation", 12)
	f.add_theme_constant_override("v_separation", 12)
	v.add_child(f)
	for i in Game.CHARACTERS.size():
		var open := Game.ship_unlocked(i)
		var on: bool = i == (g._pending_class if g._pending_class >= 0 else int(g.player.char_idx))
		var b := R.button(f, "", func():
			g._pending_class = -1 if i == g.player.char_idx else i
			_close_details()
			pause(false), R.CREAM if on else R.NIGHT_UP, Vector2(120, 262))
		R.grow(b)
		b.disabled = not open
		var sh := P.Ship.new(i, 90)
		sh.ring = false
		sh.locked = not open
		sh.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		sh.offset_left = -45
		sh.offset_right = 45
		sh.offset_top = 22
		sh.offset_bottom = 112
		b.add_child(sh)
		var l := R.label(b, P.ship_name(i), R.T_BODY, R.NIGHT if on else R.CREAM)
		l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		l.offset_top = 122
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var why := R.words(b, "" if open else "win a medal in the %s" % P.cup_name(Game.ship_cup(i)), R.T_SMALL - 2)
		why.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		why.offset_top = 156
		why.offset_left = 6
		why.offset_right = -6
		why.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	R.label(v, "or change by itself", R.T_BODY, R.SOFT)
	var opts := [0, 1, 3, 5, 10]
	R.choice(v, ["never", "every lap", "every 3", "every 5", "every 10"], maxi(0, opts.find(Game.cfg_alt_laps)), func(k):
		Game.cfg_alt_laps = opts[k]
		g._rot_count = 0, 150.0)


# --- Results ----------------------------------------------------------------------------

## A coloured page: yellow for first, teal for the podium, night for the rest.
func results() -> void:
	results_on = true
	pause_on = false
	_hud.visible = false
	_hints.visible = false
	Sfx.engine_stop()
	Sfx.grip_update(false, 0.0)
	if _sheet:
		_sheet.queue_free()
	var order: Array = g._standings()
	var p: int = g._player_place()
	var me: Dictionary = g._player_entry()
	var none: bool = kind == "quali" and float(me["best_lap"]) >= INF
	var bg := R.NIGHT if none else (R.SUN if p == 1 else (R.TEAL if p <= 3 else R.NIGHT))
	_ink = R.on(bg)
	_sheet = Control.new()
	add_child(_sheet)
	var pg := R.page(_sheet, "", null, bg)
	(pg["head"] as Control).visible = false
	var body: VBoxContainer = pg["body"]
	var box := BoxContainer.new()
	box.vertical = R.tall(_sheet)
	box.add_theme_constant_override("separation", 40)
	R.grow(box, true)
	body.add_child(box)

	var left := R.col(box, 4)
	R.grow(left, true)
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	var head := ""
	if kind == "quali":
		head = "no lap this time" if none else {1: "fastest of all", 2: "so close", 3: "a strong lap"}.get(p, "good session")
	else:
		head = {1: "you win", 2: "so close", 3: "on the podium"}.get(p, "good race")
	R.label(left, head, 44, _ink)
	if not none:
		R.label(left, R.ordinal(p), 170, _ink, true)
	R.label(left, g._where(), R.T_BODY, _ink)
	var lines := _said(me, order, p)
	for t in lines:
		var l := R.label(left, t, R.T_BODY, _ink)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 200

	var right := R.col(box, 6)
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.custom_minimum_size.x = 470
	_rows = R.col(right, 5)
	fill_rows()
	R.gap(right, 6)
	var strong := R.SUN if bg == R.NIGHT else R.NIGHT
	var soft := R.NIGHT_UP if bg == R.NIGHT else bg.lerp(R.NIGHT, 0.14)
	var acts: Array = g._after()                 # [[words, what it does], ...], best first
	var go := R.button(right, acts[0][0], acts[0][1], strong, Vector2(470, 88), R.T_BIG)
	var rest := HFlowContainer.new()
	rest.add_theme_constant_override("h_separation", 10)
	rest.add_theme_constant_override("v_separation", 10)
	right.add_child(rest)
	for a in acts.slice(1) + [["details", details]]:
		R.grow(R.button(rest, a[0], a[1], soft, Vector2(120, R.TOUCH)))
	if not touch:
		go.grab_focus()


func _said(me: Dictionary, order: Array, p: int) -> Array:
	var out: Array = []
	var best := float(me["best_lap"])
	if best < INF:
		var rec := absf(best - float(g._rec["best_lap"])) < 0.0005
		out.append("best lap %s%s" % [Game.fmt_time(best), ", your best here" if rec else ""])
	if kind == "quali":
		if p > 1 and best < INF:
			out.append("%.3f from the front" % (best - float(order[0]["best_lap"])))
	elif g._start_pos != p and order.size() > 1:
		out.append("you started %s" % R.ordinal(g._start_pos))
	if g._mode == Game.SEASON_RACE or kind == "quali" and g._mode == Game.SEASON_QUALI and Game.season_kind() == "quali":
		out.append(R.points(p) if best < INF or kind != "quali" else "no lap, no points")
	return out


## The order. Rivals still on the road keep filling in.
func fill_rows() -> void:
	if _rows == null:
		return
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	var order: Array = g._standings()
	var i := 0
	for r in order:
		i += 1
		var you: bool = r["is_player"]
		var row := R.row(_rows, 14)
		R.label(row, str(i), R.T_BODY, _ink, you).custom_minimum_size.x = 30
		R.grow(R.label(row, "• you" if you else who(r), R.T_BODY, _ink, you))
		var v := ""
		if kind == "quali":
			var b := float(r["best_lap"])
			v = "no lap" if b >= INF else (Game.fmt_time(b) if i == 1 else "+%.3f" % (b - float(order[0]["best_lap"])))
		elif not r["finished"]:
			v = "still racing"
		elif i == 1:
			v = Game.fmt_time(r["total"])
		else:
			v = "+%.3f" % (float(r["total"]) - float(order[0]["total"]))
		R.label(row, v, R.T_BODY, _ink, you).add_theme_font_override("font", R.figures(you))


# --- Times and charts ---------------------------------------------------------------------

func details() -> void:
	_details = Control.new()
	add_child(_details)
	var pg := R.page(_details, "times and charts", _close_details)
	var body: VBoxContainer = pg["body"]
	var tabs := ["ships" if g._solo else "order", "laps", "parts", "speed"]
	if g._mode == Game.SEASON_RACE or g._mode == Game.SEASON_QUALI and Game.season_kind() == "quali":
		tabs.append("season")
	var sc := R.scroll(body)
	var v := R.col(sc, 16)
	R.grow(v)
	var hold: Array = []
	var fill := func():
		for c in v.get_children():
			c.queue_free()
		_tab_page(v)
	hold.append(fill)
	var bar := R.row(body, 10)
	body.move_child(bar, 0)
	R.choice(bar, tabs, mini(_tab, tabs.size() - 1), func(k):
		_tab = k
		sc.scroll_vertical = 0
		fill.call(), 130.0)
	R.grow(bar.get_child(0))
	_tab = mini(_tab, tabs.size() - 1)
	fill.call()


func _tab_page(v: VBoxContainer) -> void:
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rt.add_theme_font_override("normal_font", R.figures())
	rt.add_theme_font_size_override("normal_font_size", R.T_SMALL)
	rt.add_theme_color_override("default_color", R.CREAM)
	rt.add_theme_constant_override("table_v_separation", 4)
	R.grow(rt)
	v.add_child(rt)
	rt.text = g._pause_bbcode(_tab, results_on)
	var ch := CHART.new()
	ch.custom_minimum_size = Vector2(200, 260)
	R.grow(ch)
	if _tab == 4:
		return
	var plot := func():
		if g._solo and _tab != 3:
			var pts: Array = []
			for k in g._tt_laps.size():
				pts.append({"y": float(g._tt_laps[k]), "color": Game.char_stats(int(g._tt_lap_classes[k]))["color"]})
			ch.setup("line", pts, {"ref": float(g._rec["best_lap"]), "ref_label": "your best",
				"title": "every lap this session", "empty": "finish a lap to see it here"})
		elif _tab == 3:
			ch.setup("series", g._trace_series(), {"title": "speed around the lap, in km/h. a dot means that lap is still running",
				"suffix": "", "empty": "nothing yet"})
		else:
			ch.setup("series", g._pos_series(_tab == 1), {"title": "place after each %s, lower is better" % ("lap" if _tab == 1 else "part"),
				"suffix": "", "empty": "drive a little further to see this"})
	if not g._solo:
		_pick_racers(v, plot)
	v.add_child(ch)
	plot.call()


func _pick_racers(v: Node, plot: Callable) -> void:
	g._ensure_trace_sel()
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 8)
	f.add_theme_constant_override("v_separation", 8)
	v.add_child(f)
	for r in g.racers:
		var id := int(r["driver_id"])
		var b := R.button(f, who(r), func(): pass, R.NIGHT_UP, Vector2(120, 62), R.T_SMALL)
		var paint := func():
			var on := bool(g._trace_sel.get(id, false))
			R.style_button(b, r["color"] if on else R.NIGHT_UP)
			b.text = ("• " if on else "") + who(r)
		paint.call()
		b.pressed.connect(func():
			g._trace_sel[id] = not bool(g._trace_sel.get(id, false))
			paint.call()
			plot.call())


func _close_details() -> void:
	if _details:
		_details.queue_free()
		_details = null

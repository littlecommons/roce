extends CanvasLayer
## Everything drawn on top of a race, a qualifying session or a time trial:
## numbers while driving, pause, results and the details behind them. The race
## itself lives in grand_prix.gd (g); this only reads it and presses its buttons.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const FOOT := preload("res://ui/pause_foot.gd")
const GHOSTS := preload("res://ui/ghosts.gd")
const COMPARE := preload("res://ui/compare.gd")
const CORNERS := preload("res://ui/corners.gd")
const CORNER := preload("res://ui/corner.gd")
const LAPS := preload("res://ui/laps.gd")
const OTHERS := preload("res://ui/others.gd")
const TIMES := preload("res://ui/best_times.gd")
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
var _gap: Label                    # more numbers: how far off your best lap, live. Not in a race
var _gap_to: Label                 # says what it is measured against
var _speed := ""                   # more numbers: beside the lap clock, in the middle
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
var _map: MINIMAP
var _map_up := true                # beside the buttons, not under them
var _hints: HINTS
var _sheet: Control
var _details: Control
var _rows: VBoxContainer
var _say_left := 0.0
var _laps_seen := 0
var _tick := 0
var _tab := ""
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
	var beside := R.col(first, -8)
	beside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beside.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	beside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gap = _text(R.T_BIG, R.CREAM, true, false, beside)
	_gap_to = _text(R.T_SMALL, R.SOFT, false, false, beside)
	for l in [_gap, _gap_to]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var second := R.row(v, 10)
	_under = _text(R.T_BODY, R.CREAM, false, false, second)
	_parts = P.Glyph.new(_draw_parts)
	_parts.custom_minimum_size.y = 46
	v.add_child(_parts)
	_day = _text(R.T_SMALL, R.SUN, false, false, v)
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
	for l in [_big, _under, _clock, _mid, _board, _near, _gap, _day, _record]:
		l.add_theme_font_override("font", R.figures(l == _big or (l == _mid and kind == "quali")))

	_map = MINIMAP.new()
	_hud.add_child(_map)
	_map.setup(g.track)
	_map.racers = g.racers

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
			_again_btn.custom_minimum_size.x = 168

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
	_speed = ""
	var ground: StyleBox = StyleBoxEmpty.new()
	if data:
		ground = R.flat(Color(R.NIGHT, 0.9), 22)
		ground.content_margin_left = 18
		ground.content_margin_right = 18
		ground.content_margin_top = 4
		ground.content_margin_bottom = 12
	_card.add_theme_stylebox_override("panel", ground)
	_card.custom_minimum_size.x = (330.0 if kind == "trial" else 300.0) if data else 440.0
	_big.add_theme_font_size_override("font_size", 52 if data else (76 if kind == "trial" else 96))
	for c in [_parts, _record]:
		c.visible = data
	_gap.get_parent().visible = data
	_gap.visible = kind != "race"
	if kind == "race":                     # there it holds "of 8", beside your place
		var beside: Control = _gap_to.get_parent()
		beside.size_flags_vertical = Control.SIZE_SHRINK_END
		_gap_to.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_gap_to.add_theme_font_size_override("font_size", R.T_BODY)
	_under.get_parent().visible = not data or kind != "race"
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
	var buttons: float = _again_btn.position.x if _again_btn else _pause_btn.position.x
	_map.seat(vs.x * 0.5 + 110.0, buttons, t, r)
	_map_up = _map.position.y < t + R.TOUCH
	if kind == "trial" and _map_up and not tall:       # its line is the longest: keep it off the map
		var left := minf(0.0, _map.position.x - 144.0 - vs.x * 0.5)
		_mid.position.x += left
		_clock.position.x += left
	_board.position = Vector2(r - 236, maxf(t + R.TOUCH + 14, _map.position.y + _map.size.y + 6) if kind == "race" or not _map_up else t + R.TOUCH + 14)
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
	var y := maxf(vs.y * 0.21, _map.position.y + _map.size.y + 2.0 if _map_up else 0.0)
	var end: float = _pause_btn.position.x + R.TOUCH
	if kind != "trial" and _board.position.y < y + 94.0:
		end = _board.position.x - 10.0
	elif not _map_up:
		end = _map.position.x - 10.0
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
	if kind != "trial":
		_clock.text += _speed


static func who(r: Dictionary) -> String:
	return "you" if r["is_player"] else String(r["name"])


static func _word(v: float) -> String:
	return Game.fmt_time(v) if v < INF else "–"


## You are done, some rivals are not. The place can still change until they are.
func wait_for_rest() -> void:
	waiting = true
	_mid.add_theme_font_size_override("font_size", R.T_BIG)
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
			_near.text = _to_beat(order, i, mine)
			_under.text = _near.text if Prefs.more_numbers else ("best %s" % Game.fmt_time(mine) if mine < INF else "no lap yet")
			if waiting:
				_mid.text = "others finishing"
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
			_clock.text = ("last %s" % Game.fmt_time(last) if last < INF else "") + _speed
			_mid.text = "lap %d" % (int(me["lap"]) + 1)
	var data: bool = Prefs.more_numbers
	_card.visible = true
	_near.visible = _near.text != "" and not data      # the live order says it there
	_day.text = g._daily_text.replace("today's best", "today") if data else g._daily_text
	var mine: bool = _day.text.ends_with(", you")
	_day.visible = _day.text != "" and not (data and mine and (kind == "race" or g._wr_who == "you"))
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


## Qualifying has one question: which lap time do i need?
func _to_beat(order: Array, i: int, mine: float) -> String:
	if mine >= INF:                      # no lap yet: anything counts, so say what first is
		var first := float(order[0]["best_lap"])
		return "beat %s for 1st" % Game.fmt_time(first) if first < INF else "no lap yet"
	if i > 0:
		return "beat %s for %s" % [Game.fmt_time(order[i - 1]["best_lap"]), R.ordinal(i)]
	if order.size() > 1 and float(order[1]["best_lap"]) < INF:
		return "%.3f ahead of %s" % [float(order[1]["best_lap"]) - mine, _short(order[1])]
	return "best %s" % Game.fmt_time(mine)


static func _short(r: Dictionary) -> String:
	return "you" if r["is_player"] else OTHERS.short(r["name"], 12)


## The leader and who you are fighting, not all eight. In qualifying their lap
## times, which are the ones to beat; in a race how far they are from you.
func _board_text(order: Array) -> String:
	var out := PackedStringArray()
	var me := order.find_custom(func(r): return r["is_player"])
	for k in order.size():
		if k > 0 and absi(k - me) > 1:
			continue
		var r: Dictionary = order[k]
		var v := ""
		if kind == "quali":
			var b := float(r["best_lap"])
			v = _word(b)
		else:
			v = _from_you(order[me], r, k < me) if k != me else ""
		out.append("%s%d  %s  %s" % ["• " if r["is_player"] else "   ", k + 1, _short(r), v])
	return "\n".join(out)


func _from_you(me: Dictionary, r: Dictionary, ahead: bool) -> String:
	var gap: String = String(g._gap_text(r, me) if ahead else g._gap_text(me, r)).trim_prefix("+")
	if gap == "":
		return ""
	if gap.ends_with("L"):
		gap = "%s lap%s" % [gap.trim_suffix("L"), "" if gap == "1L" else "s"]
	else:
		gap = "%.2f" % float(gap)
	return "%s %s" % [gap, "ahead" if ahead else "behind"]


func _numbers() -> void:
	_speed = "    %d km/h" % Game.kmh(g.player.velocity.length())
	if kind == "race":
		_gap_to.text = _under.text
	else:
		_to_best()
	_record.text = _record_text()
	_record.visible = _record.text != "" and not (kind == "race" and _day.visible)     # one line in a race
	_parts.queue_redraw()


func _to_best() -> void:
	var off: float = g.gap_to_best()
	_gap.text = "" if off >= INF else signed(off)
	_gap.add_theme_color_override("font_color", R.TEAL_TEXT if off <= -0.005 else R.CREAM)
	_gap_to.text = "to your best" if _gap.text != "" else ""


## One line, and never the time that already stands above it.
func _record_text() -> String:
	if kind == "race" and g.sess_any_lap < INF:
		return "fastest lap %s, %s" % [Game.fmt_time(g.sess_any_lap), _driver(g.sess_fast_id)]
	if g._wr_who == "you":
		return "record %s, you" % Game.fmt_time(g._wr_time)
	if g._wr_who != "":
		return "record %s, %s" % [Game.fmt_time(g._wr_time), g._wr_who]
	if float(g._rec["any_best_lap"]) < float(g._rec["best_lap"]):       # a rival's, on this device
		return "record %s, %s" % [Game.fmt_time(g._rec["any_best_lap"]), String(g._rec["any_name"])]
	return "your best here %s" % Game.fmt_time(g._rec["best_lap"]) if kind != "trial" and float(g._rec["best_lap"]) < INF else ""


## The lap in four parts: a mark fills while you drive its part. When you are
## through it says how far off your best there you were, teal when you beat it, or
## its time if there was none. The whole lap stays a moment longer.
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
			var off := float(g.p_off[z])
			var better := off <= -0.005
			ci.draw_style_box(R.flat(R.TEAL_TEXT if better else R.SOFT, 4), bar)
			ci.draw_string(font, Vector2(z * w, 40), "%.2f" % g.p_splits[z] if not is_finite(off) else signed(off),
				HORIZONTAL_ALIGNMENT_CENTER, w - 8.0, 21, R.TEAL_TEXT if better else R.CREAM)
		elif z == on:
			bar.size.x = maxf(8.0, bar.size.x * clampf(float(me["prev_s"]) * g.ZONES - z, 0.0, 1.0))
			ci.draw_style_box(R.flat(R.SOFT, 4), bar)


static func signed(v: float) -> String:
	return ("+%.2f" if v >= 0.005 else ("−%.2f" if v <= -0.005 else "%.2f")) % absf(v)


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
	if kind == "trial" and Prefs.more_numbers and not g._lap_cost.is_empty():
		news("corner %d: %.2f s off your quickest" % [g._lap_cost["k"] + 1, g._lap_cost["loss"]])
		g._toast_t = 2.8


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
	if not R.tall(_sheet):
		_try(pg["head"], _sheet, R.NIGHT_UP)
	if g._is_daily() or kind == "trial":
		_times(pg["head"], _sheet, R.NIGHT_UP, 260.0)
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
	if R.tall(_sheet):
		_try(body, _sheet, R.NIGHT_UP)
	FOOT.add(body, _sheet, _dress)
	if not touch:
		go.grab_focus()


## Everyone's times, one tap away: today's on today's circuit.
func _times(parent: Node, on: Control, bg: Color, w: float) -> Button:
	var word: String = g._today_word()
	return R.button(parent, "today's times" if g._is_daily() and word == "" else ("%s, see all" % word if word != "" else "best times"), func():
		TIMES.open(on, Game.selected_map, Callable(), g._is_daily(), true), bg, Vector2(w, R.TOUCH))


## One thing to try next, and one tap to see it.
func _try(parent: Node, on: Control, bg: Color) -> void:
	var q: Dictionary = g.tip()
	if q.is_empty():
		return
	if results_on:
		R.gap(parent, 6)
	var b := R.button(parent, CORNERS.tip(q), func(): CORNER.open(on, Game.current_map(), q["one"], q["by"], q["k"]), bg, Vector2(0, R.TOUCH), R.T_BODY)
	b.name = "Tip"
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if results_on else Control.SIZE_SHRINK_CENTER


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
	GHOSTS.fill(v, _details, Game.selected_map, g.TODAY, g.session_best, func():
		g._new_pick()
		_close_details()
		_ghosts())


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
	_try(left, _sheet, R.NIGHT_UP if bg == R.NIGHT else bg.lerp(R.NIGHT, 0.14))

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
	if g._is_daily():
		R.grow(_times(rest, _sheet, soft, 200.0))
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
	var pages := {"order": _order, "places": _places} if kind == "race" else {"laps": _laps}
	pages["compare laps"] = _compare
	pages["parts"] = _four
	if kind == "race" or not g._solo:
		pages["best laps"] = _best_laps
	if kind == "quali" and not g._solo:
		pages.erase("order")
	if g._mode == Game.SEASON_RACE or g._mode == Game.SEASON_QUALI and Game.season_kind() == "quali":
		pages["season"] = func(v): _rich(_boxed(v), g._pause_champ_bbcode())
	var tabs := pages.keys()
	var hold := R.col(body, 0)
	var v := R.col(body, 14)
	R.grow(v, true)
	var fill := func(k: int):
		_tab = tabs[k]
		R.clear(v)
		pages[_tab].call(v)
	R.choice(hold, tabs, maxi(0, tabs.find(_tab)), fill, 130.0)
	fill.call(maxi(0, tabs.find(_tab)))


func _boxed(v: Node) -> VBoxContainer:
	var w := R.col(R.scroll(v), 0)
	R.grow(w)
	return R.area(w)


func _rich(parent: Node, bb: String) -> void:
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
	parent.add_child(rt)
	rt.text = bb


func _graph(parent: Node, mode: String, pts: Array, o: Dictionary) -> void:
	var ch := CHART.new()
	ch.custom_minimum_size = Vector2(300, 240)
	R.grow(ch, true)
	parent.add_child(ch)
	ch.setup(mode, pts, o)


func _order(v: Node) -> void:
	_rich(_boxed(v), g._pause_field_bbcode() + (g._your_race() if results_on else ""))


## How the race went: everyone's place after each quarter of a lap.
func _places(v: Node) -> void:
	var all: Array = g._pos_series()
	var lines: Array = []
	for s in all:
		lines.append({"label": s["name"], "pts": s["pts"], "wide": s["me"], "color": R.SUN if s["me"] else R.NIGHT_LINE.lerp(R.SOFT, 0.35)})
	lines.sort_custom(func(a, b): return a["wide"] and not b["wide"])
	_graph(v, "series", lines if all.any(func(s): return s["me"]) else [], {"title": "your place through the race", "places": true, "many": g.racers.size(), "ends": true, "x": "lap",
		"big": "how the race went", "empty": "drive a little further to see this", "say": func(x):
			var q := roundf(x * 4.0) / 4.0
			var now := {}
			for s in all:
				for p in s["pts"]:
					if absf(p["x"] - q) < 0.01:
						now[int(p["y"])] = s["name"]
			var me = now.find_key("you")
			if me == null:
				return "you were not there yet"
			var t := "at the start" if q == 0.0 else ("lap %d, part %d" % [int(q - 0.01) + 1, roundi((q - floorf(q - 0.01)) * 4.0) if q > 0 else 1])
			return "%s:  you %s%s" % [t, R.ordinal(me), "" if me == 1 or not now.has(me - 1) else ", behind %s" % now[me - 1]]})


## Your laps of this session.
func _laps(v: Node) -> void:
	var two := R.split(v)
	var pts: Array = []
	for k in g._tt_laps.size():
		var c := int(g._tt_lap_classes[k])
		pts.append({"y": float(g._tt_laps[k]), "color": Game.char_stats(c)["color"], "say": "lap %d:  %s with %s" % [k + 1, Game.fmt_time(g._tt_laps[k]), P.ship_name(c)]})
	var o := {"title": "seconds per lap since you started", "x": "lap", "loose": true, "steps": true, "empty": "finish a lap to see it here", "big": "your laps"}
	if float(g._rec["best_lap"]) < INF:
		o["ref"] = float(g._rec["best_lap"])
		o["ref_label"] = "your best ever %s" % Game.fmt_time(o["ref"])
		o["since"] = true
	if pts.is_empty():
		return _graph(two, "line", pts, o)
	var a := R.area(two)
	(a.get_parent() as Control).size_flags_stretch_ratio = 0.62
	var rows: Array = []
	for c in Game.CHARACTERS.size():
		var t: Array = []
		for k in g._tt_laps.size():
			if int(g._tt_lap_classes[k]) == c:
				t.append(float(g._tt_laps[k]))
		if not t.is_empty():
			var sum: float = t.reduce(func(x, y): return x + y, 0.0)
			rows.append([P.ship_name(c), str(t.size()), Game.fmt_time(t.min()), [Game.fmt_time(sum / t.size()), R.SOFT]])
	R.table(a, ["ship", "laps", "best", "average"], rows)
	var ideal: float = g._optimal_lap()
	if ideal < INF:
		R.words(a, "your best parts in one lap would be %s." % Game.fmt_time(ideal), R.T_SMALL, R.CREAM)
	_graph(two, "line", pts, o)


## Where do you win and lose time?
func _compare(v: Node) -> void:
	var now: Array = g._session_laps()
	var nm := String(g.map_name)
	var all := now.duplicate()
	for l in LAPS.yours(nm) + LAPS.others(nm):
		if not now.any(func(n): return n["mine"] == l["mine"] and n["ship"] == l["ship"] and absf(n["time"] - l["time"]) < 0.0015):
			all.append(l)
	var mine: Array = all.filter(func(l): return l["mine"])
	var a: Dictionary = mine[0] if not mine.is_empty() else {}
	var b := {}
	var rivals: Array = now.filter(func(l): return not l["mine"])
	rivals.sort_custom(func(x, y): return x["time"] < y["time"])
	if not rivals.is_empty() and not a.is_empty():
		b = rivals[0]
	elif not a.is_empty():
		b = COMPARE.against(a, all.filter(func(l): return l["mine"]) if mine.size() > 1 else all)
	COMPARE.add(v, _details, Game.current_map(), all, a, b)


## The lap in four parts: yours, the best here now, and the record.
func _four(v: Node) -> void:
	var rows: Array = []
	for z in g.ZONES:
		var last := float(g.p_splits[z])
		var best := float(g.p_session_zone[z])
		var any := float(g.sess_any_zone[z])
		var rec := float(g._rec["any_zone_best"][z])
		var row := ["part %d" % (z + 1), Game.fmt_time(last) if last >= 0.0 else "–", [P.lap(best, "–"), R.TEAL_TEXT]]
		if not g._solo:
			row.append(P.lap(any, "–") + (" " + _driver(int(g.sess_zone_id[z])) if any < INF else ""))
		row.append([P.lap(rec, "–") + (" " + ("you" if String(g._rec["any_zone_name"][z]) == "YOU" else String(g._rec["any_zone_name"][z])) if rec < INF else ""), R.SUN])
		row.append("" if best == INF or rec == INF else ("–" if absf(best - rec) < 0.0005 else CHART.signed(best - rec, 3)))
		rows.append(row)
	var a := _boxed(v)
	R.table(a, ["", "just now", "your best now"] + ([] if g._solo else ["best of all now"]) + ["record", "apart"], rows, R.T_BODY)
	var ideal: float = g._optimal_lap()
	if ideal < INF:
		R.words(a, "your best parts in one lap would be %s." % Game.fmt_time(ideal), R.T_BODY, R.CREAM)


func _best_laps(v: Node) -> void:
	_rich(_boxed(v), g._pause_laps_bbcode())


func _close_details() -> void:
	if _details:
		_details.queue_free()
		_details = null

extends Control
## Chart widget, v2.0 — real axes, ticks and gridlines (the v1 charts were
## floating polylines; a chart without an axis is a decoration). Three modes:
##   "line"   — series of {y, color} points left to right, optional dashed
##              reference line (e.g. your PB), y-axis + x index ticks.
##   "bars"   — labeled horizontal bars, each {label, value, color}.
##   "series" — multiple named polylines sharing one scale: each entry
##              {label, color, pts: [{x, y}], wide(optional)}. Used for
##              gap-to-winner by lap and speed traces by track position.
## Everything is drawn; call setup() and it renders itself.

var mode := "line"
var points: Array = []
var ref_value := INF
var ref_label := ""
var lower_is_better := true
var value_suffix := "s"
var title := ""
var empty_text := "no data yet"

# Every chart is tappable (v2.0): a tap opens the fullscreen inspector with
# pinch/scroll zoom and drag pan. The inspector's own chart sets this false.
var zoomable := true
var _opts: Dictionary = {}
var _press_pos := Vector2.ZERO
var _pressed := false

const R := preload("res://ui/roce.gd")
const PAD_L := 74.0     # room for y tick labels
const PAD_R := 20.0
const PAD_T := 48.0
const PAD_B := 40.0     # room for x tick labels
const FS := 20          # every number and word in a chart

const C_BG := R.NIGHT_UP
const C_GRID := Color(R.CREAM, 0.10)
const C_AXIS := R.NIGHT_LINE
const C_TICK := R.SOFT


func setup(p_mode: String, p_points: Array, opts: Dictionary = {}) -> void:
	mode = p_mode
	points = p_points
	ref_value = float(opts.get("ref", INF))
	ref_label = String(opts.get("ref_label", ""))
	lower_is_better = bool(opts.get("lower_is_better", true))
	value_suffix = String(opts.get("suffix", "s"))
	title = String(opts.get("title", ""))
	empty_text = String(opts.get("empty", "no data yet"))
	_opts = opts
	mouse_filter = Control.MOUSE_FILTER_STOP if zoomable else Control.MOUSE_FILTER_IGNORE
	queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	# A TAP (press + release without a drag) opens the inspector; drags fall
	# through so charts inside ScrollContainers still scroll naturally.
	if not zoomable or points.is_empty():
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_pressed = true
			_press_pos = ev.position
		elif _pressed:
			_pressed = false
			if ev.position.distance_to(_press_pos) < 14.0:
				_open_inspector()

func _open_inspector() -> void:
	Sfx.ui()
	var zl = preload("res://ui/chart_zoom.gd").new()
	get_tree().root.add_child(zl)
	zl.open(mode, points, _opts)


func _draw() -> void:
	var f := R.figures()
	draw_style_box(R.flat(C_BG, 24), Rect2(Vector2.ZERO, size))
	if title != "":
		# Clip the title so it can never run under the legend or the glyph.
		draw_string(f, Vector2(20, 32), title, HORIZONTAL_ALIGNMENT_LEFT,
			size.x - (290.0 if mode == "line" else 60.0), FS, R.SOFT)
	if points.is_empty():
		draw_string(f, Vector2(20, size.y * 0.55), empty_text,
			HORIZONTAL_ALIGNMENT_LEFT, size.x - 40.0, FS + 4, R.CREAM)
		return
	if zoomable:
		# Expand affordance, top-right corner: tap to inspect.
		var g := Vector2(size.x - 38.0, 15)
		for q in [[Vector2(0, 7), Vector2.ZERO, Vector2(7, 0)], [Vector2(20, 13), Vector2(20, 20), Vector2(13, 20)]]:
			draw_polyline(PackedVector2Array([g + q[0], g + q[1], g + q[2]]), R.SOFT, 3.0, true)
	match mode:
		"bars": _draw_bars(f)
		"series": _draw_series(f)
		_: _draw_line(f)


## 3-5 round tick values covering [lo, hi].
func _ticks(lo: float, hi: float) -> Array:
	var span := maxf(hi - lo, 0.0001)
	var raw := span / 3.0
	var mag := pow(10.0, floor(log(raw) / log(10.0)))
	var step := mag
	for m in [1.0, 2.0, 2.5, 5.0, 10.0]:
		if mag * float(m) >= raw:
			step = mag * float(m)
			break
	var out: Array = []
	var v: float = ceil(lo / step) * step
	while v <= hi + step * 0.01:
		out.append(v)
		v += step
	return out

func _fmt_val(v: float) -> String:
	if absf(v) >= 100.0 or absf(v - round(v)) < 0.005:
		return "%d" % int(round(v))
	return "%.1f" % v


func _grid_y(f: Font, lo: float, hi: float, h: float, r_inset: float = 0.0) -> void:
	var right := size.x - PAD_R - r_inset
	for tv in _ticks(lo, hi):
		var y: float = PAD_T + (1.0 - (float(tv) - lo) / maxf(hi - lo, 0.0001)) * h
		draw_line(Vector2(PAD_L, y), Vector2(right, y), C_GRID, 2.0)
		draw_string(f, Vector2(6, y + 7), _fmt_val(float(tv)),
			HORIZONTAL_ALIGNMENT_RIGHT, PAD_L - 16.0, FS, C_TICK)
	# Axis spines.
	draw_line(Vector2(PAD_L, PAD_T), Vector2(PAD_L, size.y - PAD_B), C_AXIS, 2.0)
	draw_line(Vector2(PAD_L, size.y - PAD_B), Vector2(right, size.y - PAD_B),
		C_AXIS, 2.0)


func _draw_line(f: Font) -> void:
	var vals: Array = []
	for p in points:
		vals.append(float(p["y"]))
	var lo: float = vals.min()
	var hi: float = vals.max()
	if ref_value < INF:
		lo = minf(lo, ref_value)
		hi = maxf(hi, ref_value)
	var span := maxf(hi - lo, 0.001 if bool(_opts.get("stats", true)) else 3.0)
	lo -= span * 0.10
	hi += span * 0.10
	span = hi - lo

	var w := size.x - PAD_L - PAD_R
	var h := size.y - PAD_T - PAD_B
	var n := points.size()
	var step := w / maxf(1.0, float(n - 1))
	_grid_y(f, lo, hi, h)

	# X index ticks (lap numbers 1..n, at most ~7 labels).
	var xstep := maxi(1, int(ceil(n / 7.0)))
	var k := 0
	while k < n:
		var x := PAD_L + step * k if n > 1 else PAD_L + w * 0.5
		draw_line(Vector2(x, size.y - PAD_B), Vector2(x, size.y - PAD_B + 3), C_AXIS, 2.0)
		draw_string(f, Vector2(x - 30, size.y - 13), str(k + 1),
			HORIZONTAL_ALIGNMENT_CENTER, 60, FS, C_TICK)
		k += xstep

	# Reference line (dashed).
	if ref_value < INF:
		var ry := PAD_T + (1.0 - (ref_value - lo) / span) * h
		var x2 := PAD_L
		while x2 < size.x - PAD_R:
			draw_line(Vector2(x2, ry), Vector2(minf(x2 + 6.0, size.x - PAD_R), ry),
				R.SUN, 2.0)
			x2 += 11.0
		if ref_label != "":
			draw_string(f, Vector2(PAD_L + 4, ry - 4), ref_label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, FS, R.SUN)

	# Polyline + dots, per-point colors.
	var prev := Vector2.ZERO
	for i in n:
		var y2: float = PAD_T + (1.0 - (float(vals[i]) - lo) / span) * h
		var pt := Vector2(PAD_L + step * i, y2) if n > 1 else Vector2(PAD_L + w * 0.5, y2)
		var col: Color = points[i].get("color", R.CREAM)
		if i > 0:
			draw_line(prev, pt, R.SOFT, 3.0, true)
		draw_circle(pt, 6.0, col, true, -1.0, true)
		prev = pt

	# Stats, top right.
	var best: float = vals.min() if lower_is_better else vals.max()
	var avg := 0.0
	for v in vals:
		avg += v
	avg /= n
	if bool(_opts.get("stats", true)) and size.x > 460.0:
		draw_string(f, Vector2(size.x - 310, 32), "best %.2f, usual %.2f" % [best, avg],
			HORIZONTAL_ALIGNMENT_RIGHT, 260, FS, R.CREAM)


## Width reserved on the right for the series legend. Zero when the chart is
## too small (the driver-picker chips next to it act as the legend there) or
## when no series carries a label — the legend NEVER paints over the plot.
func _legend_w() -> float:
	if mode != "series" or size.x < 400.0:
		return 0.0
	for s in points:
		if s is Dictionary and String(s.get("label", "")) != "":
			return 150.0
	return 0.0


func _draw_series(f: Font) -> void:
	var xlo := INF
	var xhi := -INF
	var ylo := INF
	var yhi := -INF
	for s in points:
		for p in s["pts"]:
			xlo = minf(xlo, float(p["x"]))
			xhi = maxf(xhi, float(p["x"]))
			ylo = minf(ylo, float(p["y"]))
			yhi = maxf(yhi, float(p["y"]))
	if xlo >= INF or ylo >= INF:
		return
	var yspan := maxf(yhi - ylo, 0.001)
	ylo -= yspan * 0.10
	yhi += yspan * 0.10
	yspan = yhi - ylo
	var xspan := maxf(xhi - xlo, 0.001)
	var lw := _legend_w()
	var w := size.x - PAD_L - PAD_R - lw
	var h := size.y - PAD_T - PAD_B
	_grid_y(f, ylo, yhi, h, lw)

	# X ticks: 5 divisions with values (lap numbers / track position).
	for d in 5:
		var fx := float(d) / 4.0
		var x := PAD_L + fx * w
		var xv := xlo + fx * xspan
		draw_line(Vector2(x, size.y - PAD_B), Vector2(x, size.y - PAD_B + 3), C_AXIS, 2.0)
		var xs: String
		if xhi <= 1.05:      # normalized track position -> percent
			xs = "%d%%" % int(round(xv * 100.0))
		else:
			xs = _fmt_val(xv)
		draw_string(f, Vector2(x - 40, size.y - 13), xs,
			HORIZONTAL_ALIGNMENT_CENTER, 80, FS, C_TICK)

	# Zero line (gap charts).
	if ylo < 0.0 and yhi > 0.0:
		var zy := PAD_T + (1.0 - (0.0 - ylo) / yspan) * h
		draw_line(Vector2(PAD_L, zy), Vector2(size.x - PAD_R - lw, zy),
			C_AXIS, 2.0)

	# Legend lives in its own right-hand gutter (never over the plot).
	var li := 0
	for s in points:
		var col: Color = s.get("color", R.CREAM)
		var wide := bool(s.get("wide", false))
		var prev := Vector2.ZERO
		var first := true
		for p in s["pts"]:
			var px := PAD_L + (float(p["x"]) - xlo) / xspan * w
			var py := PAD_T + (1.0 - (float(p["y"]) - ylo) / yspan) * h
			var pt := Vector2(px, py)
			if not first:
				draw_line(prev, pt, Color(col.r, col.g, col.b,
					1.0 if wide else 0.8), 5.0 if wide else 3.0, true)
			prev = pt
			first = false
		var lbl := String(s.get("label", ""))
		if lbl != "" and lw > 0.0:
			var ly := PAD_T + 6.0 + li * 28.0
			if ly < size.y - PAD_B:
				var lx := size.x - lw + 2.0
				draw_rect(Rect2(lx, ly - 10, 18, 6), col, true)
				draw_string(f, Vector2(lx + 26, ly), lbl,
					HORIZONTAL_ALIGNMENT_LEFT, lw - 34.0, FS, R.CREAM)
				li += 1


func _draw_bars(f: Font) -> void:
	var n := points.size()
	var best := INF if lower_is_better else -INF
	var worst := -INF if lower_is_better else INF
	for p in points:
		var v := float(p["value"])
		best = minf(best, v) if lower_is_better else maxf(best, v)
		worst = maxf(worst, v) if lower_is_better else minf(worst, v)
	if best == INF or best == -INF or absf(best) < 0.0001:
		return
	var row_h := minf(46.0, (size.y - PAD_T - 14.0) / n)
	var label_w := 110.0
	var bar_w := size.x - 16.0 - PAD_R - label_w - 100.0
	# Vertical grid under the bars.
	for d in 5:
		var gx := 16.0 + label_w + bar_w * (float(d) / 4.0)
		draw_line(Vector2(gx, PAD_T - 4), Vector2(gx, PAD_T + n * row_h), C_GRID, 2.0)
	for i in n:
		var p: Dictionary = points[i]
		var v := float(p["value"])
		var y := PAD_T + i * row_h
		var col: Color = p.get("color", R.CREAM)
		var frac := (best / v) if lower_is_better else (v / best)
		frac = clampf(frac, 0.05, 1.0)
		draw_string(f, Vector2(16, y + row_h * 0.62), String(p["label"]),
			HORIZONTAL_ALIGNMENT_LEFT, label_w - 8.0, FS, R.CREAM)
		draw_rect(Rect2(16 + label_w, y + row_h * 0.18, bar_w, row_h * 0.55),
			R.NIGHT_LINE, true)
		draw_rect(Rect2(16 + label_w, y + row_h * 0.18, bar_w * frac, row_h * 0.55),
			col, true)
		# Best-in-set marker.
		if absf(v - best) < 0.0005:
			draw_rect(Rect2(16 + label_w - 4, y + row_h * 0.18, 2, row_h * 0.55),
				R.SUN, true)
		draw_string(f, Vector2(16 + label_w + bar_w + 8, y + row_h * 0.62),
			(_fmt_val(v) if value_suffix == "" else "%.2f" % v), HORIZONTAL_ALIGNMENT_LEFT, -1, FS, R.CREAM)

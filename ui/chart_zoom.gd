extends CanvasLayer
## Fullscreen chart inspector (v2.0). Any chart in the game can be tapped to
## open here: pinch or scroll to zoom (5x), drag to pan, double-tap to reset.
## Works over paused trees (the in-race pause menu) and on top of results.

const R := preload("res://ui/roce.gd")
const CHART := preload("res://ui/chart.gd")

const ZOOM_MIN := 1.0
const ZOOM_MAX := 5.0

var _root: Control
var _chart: Control
var _home_pos := Vector2.ZERO
var _zoom := 1.0
var _dragging := false
var _last_mouse := Vector2.ZERO
var _touches: Dictionary = {}    # index -> position (for pinch)
var _pinch_d0 := 0.0
var _pinch_z0 := 1.0
var _last_tap_ms := 0


func open(p_mode: String, p_points: Array, p_opts: Dictionary) -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = R.NIGHT
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var vs := _root.get_viewport_rect().size
	_chart = CHART.new()
	_chart.zoomable = false
	_chart.size = Vector2(vs.x - 2.0 * R.EDGE, vs.y - 160.0)
	_home_pos = Vector2(R.EDGE, 104.0)
	_chart.position = _home_pos
	_root.add_child(_chart)
	_chart.setup(p_mode, p_points, p_opts)

	var hint := R.label(_root, "pinch or scroll to look closer, drag to move, double tap to go back", R.T_SMALL, R.SOFT)
	hint.position = Vector2(0, vs.y - 44)
	hint.size = Vector2(vs.x, 30)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var close := R.button(_root, "done", queue_free, R.SUN, Vector2(130, R.TOUCH))
	close.position = Vector2(vs.x - 130 - R.EDGE, 14)

	_root.gui_input.connect(_on_input)


func _apply_zoom(z_new: float, focus: Vector2) -> void:
	z_new = clampf(z_new, ZOOM_MIN, ZOOM_MAX)
	if absf(z_new - _zoom) < 0.0001:
		return
	# Keep the point under the finger/cursor fixed while zooming.
	_chart.position = focus - (focus - _chart.position) * (z_new / _zoom)
	_zoom = z_new
	_chart.scale = Vector2(_zoom, _zoom)
	_clamp_pan()

func _clamp_pan() -> void:
	var vs := _root.get_viewport_rect().size
	var ext := _chart.size * _zoom
	_chart.position.x = clampf(_chart.position.x, vs.x - ext.x - 20.0, 20.0)
	_chart.position.y = clampf(_chart.position.y, vs.y - ext.y - 20.0, 20.0)
	if ext.x <= vs.x:
		_chart.position.x = (vs.x - ext.x) * 0.5
	if ext.y <= vs.y:
		_chart.position.y = (vs.y - ext.y) * 0.55

func _reset() -> void:
	_zoom = 1.0
	_chart.scale = Vector2.ONE
	_chart.position = _home_pos


func _on_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
			_apply_zoom(_zoom * 1.12, ev.position)
		elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
			_apply_zoom(_zoom / 1.12, ev.position)
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			_dragging = ev.pressed
			_last_mouse = ev.position
			if ev.pressed:
				# Double-tap / double-click resets.
				var now := Time.get_ticks_msec()
				if now - _last_tap_ms < 320:
					_reset()
				_last_tap_ms = now
	elif ev is InputEventMouseMotion and _dragging and _touches.size() < 2:
		# Single-pointer pan rides the (emulated) mouse events so it works
		# identically for mouse and touch; pinch is touch-only — no doubling.
		_chart.position += ev.position - _last_mouse
		_last_mouse = ev.position
		_clamp_pan()
	elif ev is InputEventMagnifyGesture:
		_apply_zoom(_zoom * ev.factor, ev.position)
	elif ev is InputEventScreenTouch:
		if ev.pressed:
			_touches[ev.index] = ev.position
		else:
			_touches.erase(ev.index)
		if _touches.size() == 2:
			var ps := _touches.values()
			_pinch_d0 = (ps[0] as Vector2).distance_to(ps[1])
			_pinch_z0 = _zoom
	elif ev is InputEventScreenDrag:
		_touches[ev.index] = ev.position
		if _touches.size() == 2:
			var ps := _touches.values()
			var d := (ps[0] as Vector2).distance_to(ps[1])
			if _pinch_d0 > 1.0:
				var mid := ((ps[0] as Vector2) + (ps[1] as Vector2)) * 0.5
				_apply_zoom(_pinch_z0 * d / _pinch_d0, mid)

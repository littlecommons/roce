extends CanvasLayer
## One graph over the whole screen. Slide a finger to read it, pinch or scroll to
## look closer, two fingers to move. Works over a paused race too.

const R := preload("res://ui/roce.gd")
const CHART := preload("res://ui/chart.gd")

var _chart: CHART
var _touches: Dictionary = {}    # finger -> place
var _apart := 0.0
var _mid := 0.0


func open(mode: String, points: Array, opts: Dictionary) -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	add_child(root)
	var pg := R.page(root, String(opts.get("big", "")), queue_free)
	_chart = CHART.new()
	_chart.zoomable = false
	R.grow(_chart, true)
	pg["body"].add_child(_chart)
	_chart.setup(mode, points, opts)
	if mode != "bars":
		R.label(pg["body"], "slide a finger to read it. pinch to look closer." if DisplayServer.is_touchscreen_available()
			else "point at it to read it. scroll to look closer.", R.T_SMALL, R.SOFT).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_chart.closer(1.12 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12, _here(e.position))
		get_viewport().set_input_as_handled()
	elif e is InputEventMagnifyGesture:
		_chart.closer(e.factor, _here(e.position))
	elif e is InputEventPanGesture:
		_chart.along(-e.delta.x * 12.0)
		_chart.closer(1.0 - e.delta.y * 0.03, _here(e.position))
	elif e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
		else:
			_touches.erase(e.index)
		_hold()
	elif e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() == 2:
			var was := _apart
			var from := _mid
			_hold()
			_chart.along(_mid - from)
			if was > 1.0:
				_chart.closer(clampf(_apart / was, 0.5, 2.0), _here(Vector2(_mid, 0)))
			get_viewport().set_input_as_handled()


func _hold() -> void:
	if _touches.size() == 2:
		var p := _touches.values()
		_apart = maxf(20.0, absf(p[0].x - p[1].x))
		_mid = (p[0].x + p[1].x) * 0.5


func _here(at: Vector2) -> float:
	return at.x - _chart.global_position.x

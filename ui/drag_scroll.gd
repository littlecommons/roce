extends ScrollContainer
## Drag-anywhere scrolling that works on iPhone AND desktop (v2.0.3).
##
## Godot's built-in touch panning is unreliable when a list is full of
## Buttons, and mouse drags don't pan at all — so this tracks the pointer
## itself at _input level, before children can swallow it:
##   · a TAP (short, small movement) clicks the card underneath, as normal
##   · a DRAG past 14px scrolls (whichever axes this container allows),
##     cancels the pressed child via NOTIFICATION_SCROLL_BEGIN, and eats
##     the release so it can't turn into a stray click
##   · momentum glide after release; wheel and trackpad pan still work.
##
## IMPORTANT: we listen to the RAW event stream on each platform — real
## ScreenTouch/ScreenDrag on devices, real mouse on desktop — and ignore
## Godot's emulated duplicates (device == DEVICE_ID_EMULATION), so nothing
## is double-handled and nothing depends on emulation settings.

const START_DIST := 14.0
const FRICTION := 5.0

var _tracking := false
var _drag := false
var _touch_idx := -1        # finger driving the pan (-1 = mouse)
var _start := Vector2.ZERO
var _last := Vector2.ZERO
var _vel := Vector2.ZERO
var _acc := Vector2.ZERO


func _init() -> void:
	scroll_deadzone = 24


func _input(ev: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# Only the real stream: emulated mirror events carry DEVICE_ID_EMULATION.
	if ev.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			if not _tracking and get_global_rect().has_point(ev.position):
				_begin(ev.position, ev.index)
		elif ev.index == _touch_idx:
			_end()
	elif ev is InputEventScreenDrag:
		if _tracking and ev.index == _touch_idx:
			_move(ev.position)
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			if not _tracking and get_global_rect().has_point(ev.position):
				_begin(ev.position, -1)
		elif _touch_idx == -1 and _tracking:
			_end()
	elif ev is InputEventMouseMotion:
		if _tracking and _touch_idx == -1:
			_move(ev.position)


func _begin(pos: Vector2, idx: int) -> void:
	_tracking = true
	_drag = false
	_touch_idx = idx
	_start = pos
	_last = pos
	_vel = Vector2.ZERO


func _move(pos: Vector2) -> void:
	var d := pos - _last
	_last = pos
	if not _drag and (pos - _start).length() >= START_DIST:
		_drag = true
		# Release whatever child thinks it's being pressed (BaseButton
		# cancels its press attempt on this notification).
		propagate_notification(NOTIFICATION_SCROLL_BEGIN)
	if _drag:
		_scroll_by(d)
		_vel = d / maxf(get_process_delta_time(), 0.001)
		get_viewport().set_input_as_handled()


func _end() -> void:
	if _drag:
		get_viewport().set_input_as_handled()   # a drag is not a click
	_tracking = false
	_drag = false
	_touch_idx = -1


## Swallow whatever pointer events bubble up to us so the engine's own pan
## logic can't double-scroll — we already did the scrolling above.
func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		accept_event()


func _process(delta: float) -> void:
	if _tracking:
		return
	if _vel.length() < 24.0:
		_vel = Vector2.ZERO
		return
	_scroll_by(_vel * delta)
	_vel = _vel.lerp(Vector2.ZERO, minf(FRICTION * delta, 1.0))


func _scroll_by(d: Vector2) -> void:
	_acc += d
	if vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
		var dy := int(_acc.y)
		if dy != 0:
			scroll_vertical -= dy
			_acc.y -= dy
	else:
		_acc.y = 0.0
	if horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
		var dx := int(_acc.x)
		if dx != 0:
			scroll_horizontal -= dx
			_acc.x -= dx
	else:
		_acc.x = 0.0

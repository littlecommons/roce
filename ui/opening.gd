extends CanvasLayer
## The opening, once per cold start: the little commons bird draws itself, then
## a ship writes "roce" with the three-colour trail and the word glides to its
## place on the menu. A tap or any key skips it. A copy of the approved
## opening.html, moment for moment: everything is a function of time.

const R := preload("res://ui/roce.gd")
const W := preload("res://ui/word.gd")
const PT := preload("res://ui/word_points.gd")
const P := preload("res://ui/pieces.gd")

const PAPER := Color("f7f0e2")
const INK := Color("2a2521")
const BIRD_DRAWN := 0.9
const NAMED := 1.35
const LEAVE := 1.85
const NIGHT := 2.1
const WRITE := 2.15
const WROTE := 3.65
const GONE := 4.0
const END := 4.35
const GLIDE := 0.5
const SHIP := 5.9              # the ring, in the units of the word: 6.4% of its width
const EASE := 0.016            # the ship turns into the tips of the letters, no snapping

static var played := false

signal finished

var t := 0.0
var home: Control              # where the word ends up (the menu's logo)
var _c: Control
var _name: Control
var _still := false
var _sounded := false


## Only on a cold start, never in tests.
static func wanted() -> bool:
	return not played and not OS.has_environment("ROCE_SHOT") and DisplayServer.get_name() != "headless"


func _ready() -> void:
	played = true
	layer = 90
	_still = R.calm()
	_c = Control.new()
	_c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_c.mouse_filter = Control.MOUSE_FILTER_STOP
	_c.draw.connect(_paint)
	add_child(_c)
	_name = Control.new()          # clips "little commons" while it slides open
	_name.clip_contents = true
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name.draw.connect(_paint_name)
	_c.add_child(_name)
	if home:
		home.modulate.a = 0.0      # one word on screen, not two
	if _still:
		t = END


func _input(e: InputEvent) -> void:
	if (e is InputEventMouseButton or e is InputEventScreenTouch or e is InputEventKey or e is InputEventJoypadButton) and e.is_pressed():
		get_viewport().set_input_as_handled()
		_end()


func _process(dt: float) -> void:
	t += minf(0.05, dt)              # only time you have seen counts
	if t >= WRITE and not _sounded and not _still:
		_sounded = true
		Sfx.play("dash", -15.0)
	if t >= END + (0.9 if _still else GLIDE):
		_end()
		return
	_c.queue_redraw()


func _end() -> void:
	if is_queued_for_deletion():
		return
	if is_instance_valid(home):
		home.modulate.a = 1.0
	finished.emit()
	queue_free()


## 0..1 while the word glides home.
func glide() -> float:
	return 0.0 if _still else smooth(span(END, END + GLIDE))


func span(a: float, b: float) -> float:
	return clampf((t - a) / (b - a), 0.0, 1.0)


static func smooth(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


func _paint() -> void:
	var s := _c.size
	var night := smooth(span(LEAVE, NIGHT))
	var go := glide()
	_c.draw_rect(Rect2(Vector2.ZERO, s), Color(PAPER if night < 1.0 else R.NIGHT, 1.0 - go))
	_name.visible = night < 1.0
	if night < 1.0:
		_bird(s)
	_name.modulate.a = 1.0 - night
	if night > 0.0 and night < 1.0:
		_c.draw_rect(Rect2(Vector2.ZERO, s), Color(R.NIGHT, night))
	if t < LEAVE + 0.08:
		return
	var k := minf(minf(s.x * 0.72, s.y * 1.5), 620.0 * _unit(s)) / 92.0
	var o := s * 0.5 - Vector2(49.5, 31.5) * k
	var u := span(WRITE, WROTE)
	var i := W.at(u) if u > 0.0 else 0
	if go > 0.0 and home != null and home.is_inside_tree():
		var hk: float = home.fit()
		var r := home.get_global_rect()
		var ho := r.position + r.size * 0.5 - W.BOX.get_center() * hk
		o = o.lerp(ho, go)
		k = lerpf(k, hk, go)
	W.paint(_c, o, k, i, [], R.NIGHT)
	if t >= GONE:
		return
	var p := PT.LINE[i]
	var d := PT.DIR[i]
	var far := s.x / k * 0.5 + 14.0
	if u <= 0.0:
		p -= d * (1.0 - span(LEAVE + 0.08, WRITE)) * far
	if u >= 1.0:
		var q := span(WROTE, GONE)
		p += d * q * (0.6 + 0.4 * q) * far * 1.3
	P.badge_ship(_c, o + p * k, heading(u), SHIP * k)


static var _turn := PackedFloat32Array()     # the way the line runs, without jumps at PI


## Which way the ship points when `u` (0..1) of the writing time has passed: the
## way of the line, averaged over the moments around it.
static func heading(u: float) -> float:
	if _turn.is_empty():
		_turn.append(PT.DIR[0].angle())
		for i in range(1, PT.DIR.size()):
			_turn.append(_turn[-1] + wrapf(PT.DIR[i].angle() - _turn[-1], -PI, PI))
	var ease := clampf(minf(u, 1.0 - u) * 0.35, 0.0015, EASE)     # flies in and out straight
	var sum := 0.0
	var all := 0.0
	for i in range(1, _turn.size()):
		var off: float = (PT.WHEN[i] - u) / ease
		if absf(off) < 3.0:
			var w: float = exp(-off * off * 0.5) * (PT.WHEN[i] - PT.WHEN[i - 1])
			sum += _turn[i] * w
			all += w
	return sum / all if all > 0.0 else (_turn[0] if u < 0.5 else _turn[-1])


## Canvas units per point, so "at most 620 wide" means the same as on the web.
func _unit(s: Vector2) -> float:
	var win := Vector2(get_window().size) / maxf(1.0, DisplayServer.screen_get_scale())
	return s.x / maxf(1.0, win.x)


var _h := 0.0
var _tw := 0.0


func _bird(s: Vector2) -> void:
	_h = minf(s.x * 0.075, 46.0 * _unit(s))
	var k := _h / 42.0
	var open := smooth(span(BIRD_DRAWN, NAMED))
	var f := R.serif()
	var fs := int(round(_h * 0.85))
	_tw = f.get_string_size("little commons", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + _h * 0.3
	var o := Vector2(s.x * 0.5 - (61.4 * k + _tw * open) * 0.5, s.y * 0.5 - _h * 0.5)
	var n := int(smooth(span(0.0, BIRD_DRAWN)) * (PT.BIRD.size() - 1))
	_c.draw_set_transform(o - Vector2(1.5, 11.9) * k, 0.0, Vector2(k, k))
	if n >= 1:
		_c.draw_polyline(PT.BIRD.slice(0, n + 1), INK, 5.0, true)
	for q in PT.BIRD.slice(0, n + 1):         # round ends and corners
		_c.draw_circle(q, 2.5, INK, true, -1.0, true)
	_c.draw_set_transform(Vector2.ZERO)
	_name.position = o + Vector2(61.4 * k, -_h)
	_name.size = Vector2(_tw * open, _h * 3.0)
	_name.queue_redraw()


func _paint_name() -> void:
	var open := smooth(span(BIRD_DRAWN, NAMED))
	_name.draw_string(R.serif(), Vector2(_h * 0.3, _h * 1.8), "little commons", HORIZONTAL_ALIGNMENT_LEFT, -1,
		int(round(_h * 0.85)), Color(INK, open))

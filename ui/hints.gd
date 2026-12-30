extends PanelContainer
## Learning while driving: one short line at a time, only the first times, gone
## as soon as you have done it. Shared by every mode, so nothing is taught twice.

const D := preload("res://arcade/arcade_data.gd")
const R := preload("res://ui/roce.gd")

const LINES := {
	"steer": "hold the left or right side to turn",
	"steer_keys": "turn with a and d, or the arrow keys",
	"wall": "touch walls with the smooth part of your ring: you go faster",
	"teeth": "the part of the ring with teeth crashes. keep it off the walls",
	"empty": "the smooth part shrinks while you ride. let go to fill it again",
	"brake": "hold both sides to brake",
	"brake_keys": "hold s or the down arrow to brake",
	"pick": "drive over a striped coin to draw a power-up",
	"use": "tap your power-up to use it",
	"use_keys": "press shift or up to use it",
}
const TIME := {"steer": 5.5, "wall": 7.0, "teeth": 6.0, "empty": 6.5, "brake": 5.0, "pick": 7.0, "use": 9.0}

var touch := false
var now := ""
var _left := 0.0
var _text: Label
var _gripped := 0.0
var _rest := 0.0


func _init() -> void:
	add_theme_stylebox_override("panel", R.flat(R.CREAM, 24, 18))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_text = R.label(self, "", R.T_BODY, R.NIGHT)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func seen(k: String) -> bool:
	return D.hint_seen(k)


func offer(k: String) -> void:
	if now != "" or _rest > 0.0 or D.hint_seen(k):
		return
	now = k
	_left = TIME[k]
	_text.text = LINES[k + "_keys"] if not touch and LINES.has(k + "_keys") else LINES[k]
	visible = true
	seat()


## Any other line, said once: what a power-up does, the first time you hold it.
func tell(k: String, text: String, secs := 6.0) -> void:
	if now != "" or _rest > 0.0 or D.hint_seen(k):
		return
	now = k
	_left = secs
	_text.text = text
	visible = true
	seat()


func done(k: String) -> void:
	D.hint_done(k)
	if now == k:
		now = ""
		_rest = 1.0
		visible = false


func tick(dt: float, gripping: bool) -> void:
	_rest -= dt
	if gripping:
		_gripped += dt
		if _gripped > 0.6:
			done("wall")
	if now != "":
		_left -= dt
		if _left <= 0.0:
			done(now)


func seat() -> void:
	var vs := get_viewport_rect().size
	_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_text.custom_minimum_size.x = 0
	reset_size()
	if size.x > vs.x - 60:
		_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_text.custom_minimum_size.x = vs.x - 100
		reset_size()
	position = Vector2((vs.x - size.x) * 0.5, vs.y - size.y - maxf(40.0, R.safe(self).w + 12))

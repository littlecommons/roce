extends RefCounted
## When a rival in live qualifying gives up a lap and goes back for a fresh one.
## It is the same move as your "new lap": back to the run-up at the same speed,
## with the same ring, and nothing is gained by it but the clock. So a rival only
## does it when the lap can no longer beat its best AND going back buys a lap it
## would not otherwise start in time. High levels read both well; low levels look
## less often and misjudge, some too soon (the bold), some too late (the steady).

const PARTS := 32             # a lap is compared with the best one this often
const GO := 0                 # carry on
const LOST := 1               # this lap cannot beat the best any more
const FIRST := 2              # no time yet, and an early crash ruined the first try
const RING := 3               # crossed the line with an empty ring, and there is time

var smart := 0.5              # 0..1: how well it reads the lap and the clock
var mood := 0.0               # seconds: below zero gives up early, above holds on
var why := GO
var lost := 0.0               # seconds behind its best, as it saw it

var _rng: RandomNumberGenerator
var _road := 12000.0          # how long the lap is
var _run_up := 5.7            # seconds from the drop point to the line, learned
var _dropped := -1.0
var _best := INF
var _trace := PackedFloat32Array()     # best lap: seconds at each part
var _speed := PackedFloat32Array()     # ...and how fast it was going there
var _now := PackedFloat32Array()
var _fast := PackedFloat32Array()
var _part := -1
var _misread := 0.0
var _again := false           # already went back once since its last whole lap
var _worn := 0.0              # every time back makes the next one harder to justify
var _clean := 0.0             # its usual speed, to feel what a first-lap crash cost
var _spilt := 0.0


func setup(level: int, drv: Dictionary, road: float, rng: RandomNumberGenerator) -> void:
	_rng = rng
	_road = road
	smart = clampf(0.10 + 0.80 * level / 14.0 + 1.5 * (float(drv["skill"]) - 0.95), 0.08, 0.97)
	mood = (float(drv["cons"]) - float(drv["aggr"])) * 1.6 * (1.0 - smart)
	_new_lap()


func _new_lap() -> void:
	_now = PackedFloat32Array()
	_fast = PackedFloat32Array()
	_now.resize(PARTS)
	_fast.resize(PARTS)
	_part = -1
	_spilt = 0.0
	_misread = _rng.randfn(0.0, 0.7 * (1.0 - smart))


## The timed lap begins: `run_up` when it comes from the drop point.
func line(run_up: bool, time: float) -> void:
	if run_up and _dropped >= 0.0:
		_run_up = time - _dropped
	_dropped = -1.0
	_new_lap()


## A whole lap is in. Keep it if it is the best.
func lap_done(t: float) -> void:
	_again = false
	_worn = maxf(0.0, _worn - 0.25)
	if t < _best:
		_best = t
		_worn = 0.0
		_trace = _now
		_speed = _fast


func went_back(time: float) -> void:
	_again = true
	_worn += 1.0
	_dropped = time


## Every step of a timed lap: `s` how much of it is done (0..1), `t` seconds since
## the line, `left` seconds on the clock. True when it is time to go back.
func give_up(s: float, t: float, left: float, speed: float, dt: float) -> bool:
	if s > 0.9 and t < 3.0:                 # not quite over the line yet
		return false
	if _best >= INF:                        # what a crash costs shows in the speed
		if speed > _clean * 0.93:
			_clean = lerpf(_clean, speed, 0.02) if _clean > 0.0 else speed
		elif t > 1.0:
			_spilt += dt * (1.0 - speed / maxf(_clean, 1.0))
	var p := int(s * PARTS)
	if p <= _part:
		return false
	for q in range(_part + 1, p + 1):
		_now[q] = t
		_fast[q] = speed
	_part = p
	if _again or p < 2 or p % (1 if smart > 0.65 else 3 if smart > 0.35 else 5) != 0:
		return false
	why = _judge(s, t, left, speed)
	return why != GO


func _judge(s: float, t: float, left: float, speed: float) -> int:
	if _best >= INF:
		# A time on the board comes first: only an early disaster, with room for a
		# whole lap after the new one, is worth starting over.
		var whole := t / maxf(s, 0.05)
		lost = _spilt + _misread
		if s < 0.4 and lost > 0.07 * _road / 760.0 and left > _run_up + whole * 1.1 + 1.0 \
				and _starts(left - _run_up, whole) > _starts(left - whole * (1.0 - s), whole):
			return FIRST
		return GO
	# The speed it has not got back yet still has to cost it something.
	var short := clampf(1.0 - speed / maxf(_speed[_part], 1.0), 0.0, 1.0)
	lost = t - _trace[_part] + short * 1.2
	var rest := _best - _trace[_part]
	var worth_it := 1.0 + 0.7 * _worn
	if lost + _misread - mood < (0.12 + 0.02 * rest) * worth_it or lost < 0.15 * worth_it:
		return GO                           # it could still win that back
	if left < _run_up * 1.15 + 1.0 or rest < _run_up:
		return GO                           # no time to start another, or quicker to finish
	if _starts(left - _run_up, _best) > _starts(left - rest - lost, _best):
		return LOST
	return LOST if left > _best * 3.0 and rest - _run_up > _best * 0.25 else GO


## Over the line with a lap done. Carry straight on, at speed, unless the ring is
## empty and the clock gives as many laps after a run-up as without one.
func ring_empty(lock: float, left: float) -> bool:
	if _again or lock < 1.5 or smart < 0.4 or _best >= INF or left < _run_up * 1.15 + 1.0:
		return false
	why = RING
	lost = lock
	return _starts(left - _run_up, _best) >= _starts(left, _best)


## How many laps can still begin before the clock runs out.
func _starts(left: float, lap: float) -> int:
	return 0 if left <= 0.0 else 1 + int(left / lap)

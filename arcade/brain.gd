extends RefCounted
## Drives a rival: follows the ship's short line at the level's pace, steps off it
## to fetch a box, pass or lean on someone, keeps out of trouble on the road, and
## slips like a person would, more often when somebody is right behind.

const D := preload("res://arcade/arcade_data.gd")
const ACROSS := 190.0         # px/s a ship can move sideways without losing its way
const LOOK := 1.1             # seconds ahead a rival sees that it is catching somebody

var ship
var race                      # race.gd: who is where, and what lies on the road
var who: Dictionary = {}
var lvl: Dictionary = {}
var cons := 0.8
var rng := RandomNumberGenerator.new()
var hands: Hands              # at full speed only

var _lat := PackedFloat32Array()
var _nose := PackedFloat32Array()
var _shift := 0.0
var _flat := PackedFloat32Array()      # no line at all: to hold a place on the road instead
var _at := 0.0                # that place
var _holding := false
var _ease := false            # lift for a moment: there is no way round
var _slip := 0.0
var _slip_turn := 0.0
var _slip_kind := 0
var _held := 0.0
var _wait := 0.0
var _taste := 0.0
var _bumped := 0
var _awake := true            # noticed that its ring was turned inside out
var _was_in := false
var _lean := 0.0              # seconds of leaning on someone left; below zero, resting
var _on = null                # and who that is
var _side := 0.0              # which way it chose to go round


func setup(s, r, cast: Dictionary, level: Dictionary, steady: float, map: String) -> void:
	ship = s
	race = r
	who = cast
	lvl = level
	cons = steady
	rng.randomize()
	var n: int = s.track.samples
	var nm := String(Game.char_stats(s.char_idx)["name"])
	_lat = RaceLines.lat_for(map, nm, n)
	_nose = RaceLines.nose_for(map, nm, n)
	if _lat.size() != n:                    # no short line yet: the road's ideal line
		_lat = s.track.get_racing_line(20.0)
		_nose.resize(n)
		var pts: PackedVector2Array = s.track.get_centerline()
		var nr: PackedVector2Array = s.track.get_normals()
		for i in n:
			var j := (i + 1) % n
			var way: Vector2 = pts[j] + nr[j] * _lat[j] - pts[i] - nr[i] * _lat[i]
			_nose[i] = wrapf(way.angle() - Vector2(-nr[i].y, nr[i].x).angle(), -PI, PI)
	_flat.resize(n)
	s.pace = float(level["pace"])
	if s.pace < 1.0:
		s.pace *= rng.randf_range(0.985, 1.0)
	elif level.has("hands"):                # never held back: a good day is in the hands
		hands = Hands.new(clampf(float(level["hands"]) + 0.3 * (1.0 - float(level["skill"])), 0.017, 0.07), rng)
	_taste = rng.randf_range(-14.0, 14.0)


func think(dt: float) -> void:
	var i: int = ship.idx
	var lim: float = ship.track.track_width * 0.5 - ship.RADIUS
	var inside: bool = ship.inside > 0.0 or ship.inside_in > 0.0
	if inside and not _was_in:              # quicker wits see it in time more often
		_awake = rng.randf() < 0.35 + 0.6 * float(lvl["wits"])
	elif inside and not _awake and ship.stats["crashes"] > _bumped:
		_awake = true                       # one crash is enough to notice
	_was_in = inside
	_bumped = ship.stats["crashes"]
	var want := _road_sense(i, _taste + _fetch(), lim)
	var hold := false
	_ease = false
	if _leaning(dt):
		_at = clampf(race._lat_of(_on), -lim, lim)      # straight at them, even as they move over
		hold = true
		want = _at - _lat[i]
	elif race.tag_on(ship).is_empty():      # with a countdown it wants to touch somebody
		var line := clampf(_lat[i] + want, -lim, lim)
		var room := _give_room(line, lim)
		if room != line:
			room = clampf(_lat[i] + _paint_sense(i, room - _lat[i]), -lim - 8.0, lim + 8.0)
			_at = room if not _holding else lerpf(_at, room, clampf(12.0 * dt, 0.0, 1.0))
			hold = true
			want = room - _lat[i]
	_holding = hold
	_shift = lerpf(_shift, want, clampf((9.0 if race._bird_t[i] > 0.0 else 6.0) * dt, 0.0, 1.0))
	_slips(dt)
	if _ease and hands == null:
		ship.lazy = minf(ship.lazy, 0.75)
	var g: float = 1.0 if ship.green > 0.0 else ship.grip
	var shut: float = ship.lock
	if inside and _awake and ship.green <= 0.0:
		shut = 1.0                          # keep off the walls, as with an empty ring
	var to := LineSteer.aim(ship.global_position, i, ship.track.get_centerline(),
		ship.track.get_normals(), lim, _flat if hold else _lat, _flat if hold else _nose,
		g, shut, _at if hold else _shift, 0.0 if hands == null else hands.care())
	to = _kerb_sense(to, g, shut)
	if hands != null:
		to = _wall_ahead(to, i, lim, g, shut)
	if _slip > 0.0 and _slip_kind == 0:
		to += _slip_turn
	var off := wrapf(to - ship.heading, -PI, PI)
	ship.steer = clampf(off / (ship.TURN * dt), -1.0, 1.0)
	if hands != null:
		hands.steer(off, dt)
		ship.steer = hands.turn
	_use(dt)


## What lies ahead on the road: the bird's line to follow, a painted kerb to ride
## or keep clear of, somebody's undertow to leave, a countdown to pass on or flee.
func _road_sense(i: int, shift: float, lim: float) -> float:
	var n := _lat.size()
	var j := (i + 5) % n
	var here: float = race._lat_of(ship)
	var tag: Dictionary = race.tag_on(ship)
	if not tag.is_empty():                  # hand it to somebody: go and touch them
		var o = race.ahead(ship)
		if o != null and race.gap(ship, o) < 600.0:
			shift = race._lat_of(o) - _lat[i]
		elif race.behind(ship) < 260.0 and ship.lazy >= 1.0 and hands == null:
			ship.lazy = 0.8
	else:
		for t in race.tags:                 # or stay away from whoever has it
			if t["from"] == ship:            # it never comes back
				continue
			var d: float = t["on"].global_position.distance_to(ship.global_position)
			if d < 170.0:
				shift += 60.0 * signf(here - race._lat_of(t["on"]) + 0.01)
	if race._bird_t[j] > 0.0 and tag.is_empty():
		shift = race._bird[j] - _lat[j]
	elif ship.caught and lvl["wits"] > 0.4:
		shift += 75.0 if here < 0.0 else -75.0
	elif ship.magnet > 0.0 and ship.grip > 0.15 and ship.lock <= 0.0:
		shift = ship.wall_side() * (lim + 4.0) - _lat[i]
	if (ship.inside > 0.0 or ship.inside_in > 0.0) and _awake and ship.green <= 0.0:
		for q in [i, j, (i + 14) % n]:      # down the middle until the ring is itself again
			shift = clampf(shift, -lim + 34.0 - _lat[q], lim - 34.0 - _lat[q])
	return _paint_sense(i, shift)


## Keep clear of a painted kerb, or ride it.
func _paint_sense(i: int, shift: float) -> float:
	var n := _lat.size()
	var here: float = race._lat_of(ship)
	var far := 2 + int((160.0 + 260.0 * float(lvl["wits"])) / race.px)       # sharper eyes see wet paint sooner
	for q in range(0, far, 2):
		var k := (i + q) % n
		if race._paint_t[k] <= 0.0:
			continue
		var p: float = race._paint[k]
		var line: float = _lat[k] + shift
		var side := signf(here - p) if q < 6 or absf(here - p) > 60.0 and signf(here - p) != signf(p) else -signf(p)
		if side == 0.0:
			side = 1.0
		var ride: bool = q < 4 and ship.grip > 0.5 and ship.lock <= 0.0 and ship.inside <= 0.0 and ship.inside_in <= 0.0
		var off := 21.0 if ride else 42.0
		if (line - p) * side < off:
			shift = p + side * off - _lat[k]
		break
	return shift


## Never meet the painted kerb with teeth, just like the walls.
func _kerb_sense(to: float, g: float, shut: float) -> float:
	var k: Array = race.kerb_at(ship)
	if k.is_empty() or lvl["wits"] < rng.randf() * 0.25:
		return to
	var along := (k[0] as Vector2).orthogonal()
	var road := Vector2(-ship.track.get_normals()[ship.idx].y, ship.track.get_normals()[ship.idx].x)
	if along.dot(road) < 0.0:
		along = -along
	var most := maxf(g * PI * 0.5 - 0.12, 0.0) if shut <= 0.0 and g > 0.08 else -0.10
	var turn := wrapf(to - along.angle(), -PI, PI)
	var into := -1.0 if along.rotated(0.1).dot(k[0]) > 0.0 else 1.0     # which way turns into it
	if turn * into > most:
		turn = most * into
	elif hands != null and most > 0.0 and -turn * into > most:
		turn = -most * into                 # nor leave it so sharply that the tail is red
	return along.angle() + turn


## At full speed the wall comes too quickly to look only when it is there: see where
## this way of pointing meets it, and start turning while there is still time. And a
## ship slides on along a wall while its nose already points away: no sharper than
## the green reaches, or the red behind it touches.
func _wall_ahead(to: float, i: int, lim: float, g: float, shut: float) -> float:
	var pts: PackedVector2Array = ship.track.get_centerline()
	var nr: PackedVector2Array = ship.track.get_normals()
	var n := pts.size()
	var fast: float = ship.velocity.length()
	var way := Vector2.from_angle(ship.heading) * fast
	var most := maxf(g * PI * 0.5 - 0.12 - hands.care(), 0.0) if shut <= 0.0 and g > 0.08 else -0.10
	var here: float = (ship.global_position - pts[i]).dot(nr[i])
	if most > 0.0 and absf(here) + maxf(0.0, _drift(ship) * signf(here)) * 0.05 > lim - 4.0:
		var along := Vector2(-nr[i].y, nr[i].x).angle()
		if wrapf(to - along, -PI, PI) * signf(here) > most:
			return along + most * signf(here)
	for q in range(1, 9):
		var t := 0.035 * q
		var k := (i + int(round(fast * t / race.px))) % n
		var dev: float = (ship.global_position + way * t - pts[k]).dot(nr[k])
		if absf(dev) < lim:
			continue
		var side := signf(dev)
		var road := Vector2(-nr[k].y, nr[k].x).angle()
		var out := -wrapf(ship.heading - road, -PI, PI) * side      # how steeply it would meet it
		if out > most and t < (out - most) / ship.TURN + hands.now() + 0.05:
			if -wrapf(to - road, -PI, PI) * side > most:
				return road - most * side
		break
	return to


func _slips(dt: float) -> void:
	ship.lazy = 1.0
	if _slip > 0.0:
		_slip -= dt
		if _slip_kind == 1:
			ship.lazy = 0.62
		return
	var chased: bool = race.behind(ship) < 190.0
	var rate: float = float(lvl["slip"]) * (1.7 - cons)
	if chased:
		rate *= 1.0 + 2.2 * (1.0 - float(who["nerve"]))
	if ship.spin <= 0.0 and ship.safe <= 0.0 and rng.randf() < rate * dt:
		_slip_kind = 0 if rng.randf() < 0.62 or lvl["pace"] >= 1.0 else 1        # at full speed nobody lifts by mistake
		_slip = rng.randf_range(0.35, 0.7) if _slip_kind == 0 else rng.randf_range(0.5, 0.9)
		_slip_turn = rng.randf_range(0.28, 0.5) * (1.0 if rng.randf() < 0.5 else -1.0)
		ship.oops = _slip + 0.7
		ship.stats["slips"] += 1


## Sideways pull towards the nearest box in the next row. Some go out of their way
## for one, and the one who never leaves the wall only takes what is on the way.
func _fetch() -> float:
	if ship.item != D.NONE or ship.drawing > 0.0 or int(who.get("only", -1)) == 0:
		return 0.0
	var row: Array = race.next_row(ship)
	if row.is_empty():
		return 0.0
	var ahead: float = row[0]["ahead"]
	if ahead < 0.0 or ahead > 620.0:
		return 0.0
	var best := 95.0 if who["use"] == "wall" else 90.0 + 90.0 * float(lvl["wits"])
	var pull := 0.0
	for p in row:
		if not p["up"]:
			continue
		var way: float = float(p["lat"]) - _lat[int(p["idx"]) % _lat.size()]
		if absf(way) < best and not _taken(p, ahead):
			best = absf(way)
			pull = way
	return pull * clampf((620.0 - ahead) / 260.0, 0.0, 1.0)


## Will somebody else be at this box first? Then it is theirs: try another one.
func _taken(p: Dictionary, ahead: float) -> bool:
	var mine: float = ahead / maxf(ship.velocity.length(), 200.0)
	for o in race.ships:
		if o == ship or o.item != D.NONE or o.drawing > 0.0 or o.spin > 0.0 or o in race.done:
			continue
		var far: float = wrapf(float(int(p["idx"]) - o.idx), -_lat.size() * 0.5, _lat.size() * 0.5) * race.px
		if far < -20.0 or far > 620.0:
			continue
		var when: float = far / maxf(o.velocity.length(), 200.0)
		var off: float = absf(float(p["lat"]) - race._lat_of(o) - clampf(_drift(o) * minf(when, 0.4), -60.0, 60.0))
		if off < 40.0 and when < mine and mine - when < 0.6:
			return true
	return false


## Leaning on whoever is just in front, for the ones who do that. It is short and
## then rests, so a race has real bumps but never a rolling pile-up.
func _leaning(dt: float) -> bool:
	_lean -= dt
	if _lean > 0.0 and _on != null and _on.safe <= 0.0 \
			and _on.global_position.distance_to(ship.global_position) < 130.0:
		return true                         # level with them already: see it through
	var o = race.ahead(ship)
	if o == null or race.gap(ship, o) > 240.0:
		_on = null
		return false
	if _lean < -3.5 and rng.randf() < float(who["bump"]) * 0.5 * dt:
		_lean = 0.5
		_on = o
	return _lean > 0.0 and _on != null and _on.safe <= 0.0


## Where to drive, given everyone near: in front, beside and coming through. `want`
## and the answer are places across the road. Every ship close enough to matter
## blocks its own width and a bit; the nearest free place wins, so a slower ship is
## passed, not followed, and nobody turns into someone they can see. You are
## looked at exactly like a rival.
func _give_room(want: float, lim: float) -> float:
	var here: float = race._lat_of(ship)
	var fast: float = ship.velocity.length()
	var wide: float = 2.0 * ship.RADIUS + 3.0 + float(lvl.get("room", 14.0))
	var n := _lat.size()
	var spots := []                         # [where, how wide, how much it matters, beside]
	for o in race.ships:
		if o == ship:
			continue
		var along: float = wrapf(race._far(o) - race._far(ship), -n * race.px * 0.5, n * race.px * 0.5)
		if absf(along) > 460.0:
			continue
		var gone: bool = o in race.done
		var there: float = race._lat_of(o)
		var closing: float = fast - o.velocity.length()
		if along < -14.0 and along > -wide and absf(there - here) < 26.0:
			continue                        # right behind me: that one looks out for both
		var beside: bool = absf(along) < wide
		var weight := 1.0
		var soon := 9.0                     # seconds until we would meet
		if not beside:
			if along > 0.0:                 # in front: only if I am catching it
				soon = maxf(0.0, along - 38.0) / maxf(closing, 1.0)
				if closing < 12.0 or soon > LOOK:
					continue
				weight = clampf(1.6 - soon / LOOK, 0.3, 1.0)
			else:                           # coming through: do not turn across it
				if closing > -25.0 or (-along - 38.0) / -closing > 0.7 or absf(there - here) < wide * 0.6:
					continue                # (already in its way: hold the line, it goes round)
				weight = 0.8
			# Where it will be by the time we meet.
			there = clampf(there + clampf(_drift(o) * clampf(soon * 0.7, 0.2, 0.45), -80.0, 80.0), -lim, lim)
		spots.append([there, wide * (0.8 if gone else 1.0), weight, beside, 0.0 if beside else soon])
	if spots.is_empty():
		_side = 0.0
		return want
	var best := want
	var least := INF
	# A wall is where the speed is, so the other wall is a good way round.
	var rides: bool = ship.lock <= 0.0 and ship.grip > 0.3 and ship.inside <= 0.0 and ship.inside_in <= 0.0
	var tries := [want, here, -lim, lim]
	for p in spots:
		tries.append(p[0] - p[1])
		tries.append(p[0] + p[1])
	for t in tries:
		var at := clampf(t, -lim, lim)
		var cost := absf(at - want) + absf(at - here) * 0.35
		if rides and absf(at) > lim - 1.0:
			cost -= 34.0
		if _side != 0.0 and signf(at - here) != _side and absf(at - here) > 8.0:
			cost += 12.0                    # made up its mind already
		for p in spots:
			var over: float = p[1] - absf(at - p[0])
			if over > 0.5:
				cost += over * 6.0 * p[2]
			if (at - p[0]) * (here - p[0]) < 0.0 and p[4] * ACROSS < absf(at - here):
				cost += 400.0               # no time left to cross behind it
		if cost < least:
			least = cost
			best = at
	for p in spots:                         # no way through: lift, rather than run into it
		if p[4] > 0.0 and p[4] < 0.45 and absf(p[0] - here) < 34.0 and absf(best - here) > p[4] * ACROSS:
			_ease = true
	_side = signf(best - here) if absf(best - here) > 8.0 else 0.0
	return best + signf(best) * 8.0 if rides and absf(best) > lim - 1.0 else best      # lean on it


## How fast a ship moves across the road, px/s along the normal.
func _drift(o) -> float:
	return (o.velocity + o.knock).dot(ship.track.get_normals()[o.idx])


func _use(dt: float) -> void:
	if ship.item == D.NONE:
		_held = 0.0
		_wait = rng.randf_range(0.4, 1.6) * (1.6 - float(lvl["wits"]))
		return
	_held += dt
	if _held < _wait or ship.spin > 0.0 or _slip > 0.0:
		return
	var smart := float(lvl["wits"])
	var aim: bool = who["use"] == "aim"
	var o = race._target(ship, ship.item) if ship.item in [D.BOLT, D.INSIDE, D.BORROW] else race.ahead(ship)
	var gap: float = INF if o == null else minf(race.gap(ship, o), race.gap(o, ship))
	# Is there somebody worth using it on?
	var open: bool = o != null and o.safe <= 0.0 and (o.shield <= 0.0 or rng.randf() > smart)
	var now := false
	match int(ship.item):
		D.BOLT:
			now = open and gap < (900.0 if aim else 1250.0)
		D.INSIDE:                       # best on a full ring: more of it turns to teeth
			now = open and o.green <= 0.0 and gap < (800.0 if aim else 1050.0) and (o.grip > 0.5 or rng.randf() > smart)
		D.BORROW:
			now = open and o.green <= 0.0 and gap < 1050.0 and (ship.grip < 0.5 or ship.lock > 0.0 or _held > (4.0 if aim else 1.5))
		D.PASS:
			var t = race._target(ship, D.PASS)
			now = t != null and (t.global_position.distance_to(ship.global_position) > 90.0 or _held > 3.0)
		D.SHIELD:
			now = (ship.warned > 0.0 and rng.randf() < smart * dt * 9.0) \
				or _held > (9.0 if who["use"] == "keep" else 3.5)
		D.UNDERTOW, D.PAINT:            # for somebody close behind
			now = race.behind(ship) < (260.0 if ship.item == D.UNDERTOW else 420.0) or _held > (8.0 if who["use"] == "keep" else 5.0)
		D.DASH:
			now = _straight() or _held > 5.0
		D.GREEN:
			now = ship.gripping or ship.grip < 0.45 or _held > 5.0
		D.MAGNET:
			now = ship.grip > 0.6 and ship.lock <= 0.0 or _held > 6.0
		D.GOLD, D.BIRD:
			now = who["use"] == "wall" or _straight() or _held > 3.0
	now = now or _held > 9.0
	if now and (smart > 0.6 or rng.randf() < 0.06 + smart * 0.2):
		race.use_item(ship)


func _straight() -> bool:
	var f: PackedFloat32Array = ship.track.get_speed_factors()
	for k in range(0, 22, 3):
		if f[(ship.idx + k) % f.size()] < 0.93:
			return false
	return true

extends CharacterBody2D
## An arcade ship. Handling, boost and the ring are the normal game's; on top
## come bumps, one power-up slot, spins and a short protection after a big hit.
## The person's ship and the rivals are the same thing with a different driver.

const D := preload("res://arcade/arcade_data.gd")
const R := preload("res://ui/roce.gd")
const TRAIL := preload("res://arcade/trail.gd")

const RADIUS := 18.0
const TURN := 3.8
const ACCEL := 1400.0
const LOCK_TIME := 1.8          # an empty ring, shorter than in the other modes
const REFILL := 1.3             # and it fills faster
const CRASH_COST := 0.4         # of the boost, for a full-on crash (all of it elsewhere)
const KNOCK_FADE := 5.0       # how fast a bump wears off, per second
const SPIN_TIME := 0.6
const SPIN_KEEP := 0.65         # of the boost
const SAFE_TIME := 2.0        # protection after a spin
const BREATHER := 7.0         # after any hit, this long before another can land
const DASH_TIME := 2.2
const DASH_SPEED := 1.36      # times the ship's own top speed
const GREEN_TIME := 7.0
const GREEN_GAIN := 2.0
const GREEN_TOP := 1.2         # all green may fill the boost a little past its top
const SHIELD_TIME := 10.0
const DRAFT := 1.15           # slipstream, the same for everyone
const INSIDE_WARN := 0.8      # a clear sign before the ring swaps
const INSIDE_TIME := 3.0
const PAINT_TIME := 4.0
const PAINT_GAIN := 0.25       # the painter rubs along its own kerb
const GOLD_TIME := 4.5
const BIRD_TIME := 4.5
const GOLD_GAIN := 2.2
const GOLD_TOP := 1.5        # and gold may fill the boost past its usual top
const BORROW_TIME := 4.0
const BORROW_PART := 0.4
const BIRD_SPEED := 1.38
const BIRD_GAIN := 0.7         # and the boost fills a little, as on a wall
const TOW_TIME := 5.0
const TOW_SLOW := 0.87        # caught in an undertow
const TOW_GAIN := 1.05        # for whoever makes it, while somebody is caught
const MAGNET_TIME := 4.0
const MAGNET_PULL := 130.0
const MAGNET_DRAIN := 0.45

signal hurt(ship, by, blocked, what)
signal crashed_wall(ship, how_hard)

var track
var race                      # race.gd: what lies on the road
var driver                    # brain.gd for rivals, null for the person
var id := 0
var label := ""
var tint := Color.WHITE
var char_idx := 0
var mass := 1.0

var base := 430.0
var bmax := 430.0
var gain := 320.0
var decay := 60.0
var gmax := 1.0
var drain := 0.5
var refill := 0.7

var heading := 0.0
var boost := 0.0
var grip := 1.0
var lock := 0.0
var pace := 1.0
var lazy := 1.0               # a rival easing off by mistake
var knock := Vector2.ZERO
var frozen := true
var steer := 0.0
var braking := false

var item := D.NONE
var spin := 0.0
var rest := 0.0                # a breather: nothing aimed can land yet
var safe := 0.0
var dash := 0.0
var green := 0.0
var shield := 0.0
var inside_in := 0.0          # seconds until the ring swaps
var inside := 0.0             # smooth is teeth, and teeth are smooth
var golden := 0.0             # the walls beside this ship are gold
var birding := 0.0            # a bird flies ahead of it
var painting := 0.0
var brush := 0.0              # where across the road the paint comes out
var paint_to := 0             # road points painted so far
var more := 0.0               # has borrowed a piece of ring
var less := 0.0               # has lent one
var lent_by = null
var tow := 0.0
var towing := false           # somebody is caught in it
var caught := false           # caught in somebody else's
var magnet := 0.0
var on_bird := false
var on_gold := false
var coming := D.NONE          # what the draw will give
var drawing := 0.0
var last := D.NONE
var drafting := false
var warned := 0.0             # a bolt is on its way to this ship
var oops := 0.0               # shows a slip mark

var idx := 0
var steps := 0                # road points covered since the line
var gripping := false
var _touch: Array = []
var _latched := false
var _stuck := 0.0
var _turned := 0.0
var _clock := 0.0
var trail: Node2D
var stats := {"grabbed": 0, "used": 0, "hits": 0, "hit": 0, "blocked": 0, "bumps": 0, "crashes": 0, "slips": 0, "rescued": 0}


func setup(t, ship: int, nm: String, colour: Color) -> void:
	track = t
	char_idx = ship
	label = nm
	tint = colour
	var c := Game.char_stats(ship)
	base = c["base"]; bmax = c["bmax"]; gain = c["gain"]; decay = c["decay"]
	gmax = c["gmax"]; drain = c["drain"]; refill = c["refill"]
	grip = gmax
	mass = [1.0, 1.1, 1.1, 0.95, 0.9, 1.35, 0.8][clampi(ship, 0, 6)]
	collision_layer = 2
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	wall_min_slide_angle = 0.0
	var s := CollisionShape2D.new()
	var c2 := CircleShape2D.new()
	c2.radius = RADIUS
	s.shape = c2
	add_child(s)
	trail = TRAIL.new()             # the race adds it, so it lies under every ship


func place(at: Dictionary, road: int, line_steps: int) -> void:
	global_position = at["pos"]
	heading = at["heading"]
	rotation = heading
	velocity = Vector2.ZERO
	idx = road
	steps = line_steps


func protected() -> bool:
	return safe > 0.0


func top() -> float:
	return base + bmax


## How full the ring can be right now.
func ring_max() -> float:
	if more > 0.0:
		return 1.0
	return maxf(0.25, gmax - BORROW_PART) if less > 0.0 else gmax


## Smooth or teeth where a wall touches?
func smooth_at(a: float) -> bool:
	if green > 0.0 or spin > 0.0:
		return true
	return Game.contact_is_green(a, grip) != (inside > 0.0)


func _physics_process(dt: float) -> void:
	_clock += dt
	if frozen:
		queue_redraw()
		return
	for k in ["rest", "safe", "dash", "green", "shield", "warned", "oops", "inside", "painting", "golden", "birding", "more", "less", "tow", "magnet"]:
		set(k, maxf(0.0, float(get(k)) - dt))

	if inside_in > 0.0:
		inside_in -= dt
		if inside_in <= 0.0:
			inside_in = 0.0
			inside = INSIDE_TIME

	if driver != null:
		driver.think(dt)
	if spin > 0.0:
		spin = maxf(0.0, spin - dt)
		_turned += dt * 15.0
		if spin <= 0.0:
			_turned = 0.0
			safe = SAFE_TIME
	else:
		heading = wrapf(heading + clampf(steer, -1.0, 1.0) * TURN * dt, -PI, PI)
	var pull := _magnet(dt) if magnet > 0.0 and spin <= 0.0 else Vector2.ZERO
	rotation = heading + _turned

	var want := (base + boost) * minf(1.0, pace) * lazy * (DRAFT if drafting else 1.0)
	if on_bird:
		want *= BIRD_SPEED
	if caught:
		want *= TOW_SLOW
	if towing:
		want *= TOW_GAIN
	var push := ACCEL
	if dash > 0.0:
		want = top() * DASH_SPEED
		push = ACCEL * 2.2
	if braking:
		want = base * 0.25
	if spin > 0.0:
		want = base * 0.75
	velocity = velocity.move_toward(Vector2.from_angle(heading) * want, push * dt)

	var own := velocity
	velocity += knock + pull
	knock = knock.lerp(Vector2.ZERO, clampf(KNOCK_FADE * dt, 0.0, 1.0))
	var before := velocity
	move_and_slide()
	velocity = own

	gripping = false
	_touch.clear()
	var hit := false
	var out := Vector2.ZERO
	for i in get_slide_collision_count():
		var n := get_slide_collision(i).get_normal()
		var a := Game.contact_angle(n, heading)
		var ok := smooth_at(a)
		_touch.append([Vector2.from_angle(a) * RADIUS, ok])
		if ok:
			gripping = spin <= 0.0
		else:
			hit = true
			out += n
	var kerb: Array = race.kerb_at(self) if race != null else []
	if not kerb.is_empty():                          # wet paint is a wall you can touch from both sides
		var kn: Vector2 = kerb[0]
		var ka := Game.contact_angle(kn, heading)
		var kok := smooth_at(ka)
		_touch.append([Vector2.from_angle(ka) * RADIUS, kok])
		if kerb[1] > 0.0:
			move_and_collide(kn * minf(kerb[1], 6.0 + maxf(0.0, -before.dot(kn)) * dt))
		if kok:
			gripping = spin <= 0.0
		elif before.dot(kn) < 0.0:
			hit = true
			out += kn
	if hit:
		var n2 := out.normalized()
		var vn := before.dot(n2)
		var hard := clampf(absf(vn) / maxf(before.length(), 1.0), 0.0, 1.0)
		velocity = (before - n2 * vn) * 0.97 - n2 * vn * 0.35
		boost *= 1.0 - hard * CRASH_COST
		if not _latched and hard > 0.08:
			stats["crashes"] += 1
			if race != null:
				race.watch["why"]["inside out" if inside > 0.0 else ("wet paint" if not kerb.is_empty() else ("magnet" if magnet > 0.0 else ("borrowed" if less > 0.0 else "wall")))] += 1
			crashed_wall.emit(self, hard)
	elif gripping:
		var g := gain * (GREEN_GAIN if green > 0.0 else maxf(grip, 0.0) if inside <= 0.0 else 1.0 - grip)
		on_gold = race != null and race.is_gold(idx) and kerb.is_empty()
		if on_gold:
			boost = minf(bmax * GOLD_TOP, boost + g * GOLD_GAIN * dt)
		elif green > 0.0:
			boost = minf(bmax * GREEN_TOP, boost + g * dt)
		elif boost > bmax:
			boost = maxf(bmax, boost - decay * dt)
		else:
			boost = minf(bmax, boost + g * dt)
	elif painting > 0.0 and boost < bmax:
		boost = minf(bmax, boost + gain * PAINT_GAIN * dt)
	elif on_bird and boost < bmax:
		boost = minf(bmax, boost + gain * BIRD_GAIN * dt)
	else:
		boost = maxf(0.0, boost - decay * dt)
	if not gripping:
		on_gold = false
	_latched = hit

	if green > 0.0:
		grip = gmax
		lock = 0.0
	elif gripping:
		if inside <= 0.0 and not on_gold:            # a swapped ring stays as it is, and gold is free
			grip = maxf(0.0, grip - drain * (0.5 if more > 0.0 else 1.0) * (MAGNET_DRAIN if magnet > 0.0 else 1.0) * dt)
		if grip <= 0.0 and lock <= 0.0:
			lock = LOCK_TIME
	elif lock > 0.0:
		lock = maxf(0.0, lock - dt)
	elif inside <= 0.0:
		grip = minf(maxf(ring_max(), grip - 0.5 * dt), grip + refill * REFILL * (1.3 - 0.6 * grip) * dt)

	_follow_road(dt)
	trail.lay(global_position, Vector2.from_angle(heading))
	queue_redraw()


func _follow_road(dt: float) -> void:
	var pts: PackedVector2Array = track.get_centerline()
	var n := pts.size()
	var b := idx
	var bd := INF
	var bk := 0
	for k in range(-6, 30):
		var d := global_position.distance_squared_to(pts[(idx + k + n) % n])
		if d < bd:
			bd = d
			bk = k
			b = (idx + k + n) % n
	idx = b
	steps += bk
	# Wedged, or facing the wrong way for too long: lift it back onto the road.
	var ahead: Vector2 = (pts[(idx + 1) % n] - pts[(idx - 1 + n) % n]).normalized()
	var fwd := (velocity + knock).dot(ahead)
	var off := bd > pow(track.track_width * 0.5 + 40.0, 2)
	if spin <= 0.0 and not braking and (fwd < 70.0 or off):
		_stuck += dt * (3.0 if off else 1.0)
	else:
		_stuck = maxf(0.0, _stuck - dt * 2.0)
	if _stuck > 1.1:
		rescue()


func rescue() -> void:
	_stuck = 0.0
	stats["rescued"] += 1
	var at: Dictionary = track.slot(idx, race.clear_spot(idx) if race != null else 0.0)
	global_position = at["pos"]
	heading = at["heading"]
	velocity = Vector2.from_angle(heading) * base
	knock = Vector2.ZERO
	spin = 0.0
	_turned = 0.0
	safe = SAFE_TIME
	trail.clear()


## Whether something aimed at this ship gets through: not while it is spinning or
## protected, and a shield takes it.
func takes(by, what: int) -> bool:
	if safe > 0.0 or spin > 0.0 or rest > 0.0:
		return false
	warned = 0.0
	if shield > 0.0:
		shield = 0.0
		safe = 0.6
		stats["blocked"] += 1
		hurt.emit(self, by, true, what)
		return false
	return true


## A spin. True if it landed.
func strike(by, what := D.BOLT) -> bool:
	if not takes(by, what):
		return false
	spin = SPIN_TIME
	dash = 0.0
	inside = 0.0
	inside_in = 0.0
	magnet = 0.0
	boost *= SPIN_KEEP
	rest = BREATHER
	stats["hit"] += 1
	hurt.emit(self, by, false, what)
	return true


func turn_inside_out(by) -> bool:
	if green > 0.0 or not takes(by, D.INSIDE):
		return false
	inside_in = INSIDE_WARN
	inside = 0.0
	rest = BREATHER
	stats["hit"] += 1
	hurt.emit(self, by, false, D.INSIDE)
	return true


func lend_to(by) -> bool:
	if green > 0.0 or not takes(by, D.BORROW):
		return false
	less = BORROW_TIME
	more = 0.0
	grip = maxf(minf(grip, 0.12), grip - BORROW_PART)
	by.more = BORROW_TIME
	by.less = 0.0
	by.lent_by = self
	by.lock = 0.0
	by.grip = minf(1.0, by.grip + BORROW_PART)
	rest = BREATHER
	stats["hit"] += 1
	hurt.emit(self, by, false, D.BORROW)
	return true


## A soft pull to the nearest wall, and a hand on the wheel that keeps the smooth
## side to it. Steering is always stronger, and it lets go when the ring is empty.
func _magnet(dt: float) -> Vector2:
	var side := wall_side()
	var nr: Vector2 = track.get_normals()[idx]
	var room := grip > 0.12 and lock <= 0.0 and inside <= 0.0 or green > 0.0
	if driver == null:
		var road := Vector2(-nr.y, nr.x).angle()
		var to := road - side * (0.10 if room else -0.12)
		heading += clampf(wrapf(to - heading, -PI, PI), -1.0, 1.0) * dt * (5.0 if absf(steer) < 0.1 else 0.0)
	return nr * side * MAGNET_PULL if room else Vector2.ZERO


func wall_side() -> float:
	return 1.0 if (global_position - track.get_centerline()[idx]).dot(track.get_normals()[idx]) >= 0.0 else -1.0


func use() -> int:
	if item == D.NONE or spin > 0.0 or frozen:
		return D.NONE
	var k := item
	item = D.NONE
	stats["used"] += 1
	match k:
		D.SHIELD: shield = SHIELD_TIME
		D.DASH: dash = DASH_TIME
		D.GREEN:
			green = GREEN_TIME
			inside = 0.0
			inside_in = 0.0
		D.GOLD: golden = GOLD_TIME
		D.BIRD: birding = BIRD_TIME
		D.PAINT: painting = PAINT_TIME
		D.UNDERTOW: tow = TOW_TIME
		D.MAGNET: magnet = MAGNET_TIME
	return k


func _draw() -> void:
	var a := 1.0
	if safe > 0.0:                                   # protected: see-through
		a = 0.55 if R.calm() else 0.45 + 0.25 * sin(_clock * 22.0)
	var t := clampf(boost / bmax, 0.0, 1.0)
	if (t > 0.04 or dash > 0.0) and spin <= 0.0 and not frozen:
		var l := RADIUS * (0.7 + 1.8 * t) * (0.9 + 0.1 * sin(_clock * 40.0))
		if dash > 0.0:
			l = RADIUS * 4.2
		draw_colored_polygon(PackedVector2Array([Vector2(-RADIUS, 9), Vector2(-RADIUS - l, 0), Vector2(-RADIUS, -9)]),
			Color(R.SUN if dash > 0.0 else tint, 0.85 * a))
	draw_circle(Vector2.ZERO, RADIUS, Color(tint, a), true, -1.0, true)
	Game.draw_class_icon(self, char_idx, RADIUS * 0.6, Color(R.NIGHT, a))
	if green > 0.0:
		var w := 6.0 if green > 1.2 or fmod(green, 0.3) > 0.15 else 2.5
		draw_arc(Vector2.ZERO, RADIUS + 6.0, 0, TAU, 40, R.SAFE, w, true)
	elif inside > 0.0:
		_draw_inside_out(RADIUS + 5.0)
	else:
		R.draw_ring(self, RADIUS + 5.0, grip, lock / LOCK_TIME)
	if inside_in > 0.0:
		draw_arc(Vector2.ZERO, RADIUS + 17.0, -PI * 0.5, -PI * 0.5 + TAU * inside_in / INSIDE_WARN, 40, D.ITEM_COL[D.INSIDE], 6.0, true)
	if more > 0.0 or less > 0.0:
		draw_arc(Vector2.ZERO, RADIUS + 13.0, -PI * 0.5, -PI * 0.5 + TAU * maxf(more, less) / BORROW_TIME, 40,
			Color(D.ITEM_COL[D.BORROW], 0.95 if more > 0.0 else 0.4), 3.0, true)
	if shield > 0.0:
		var c: Color = D.ITEM_COL[D.SHIELD]
		draw_circle(Vector2.ZERO, RADIUS + 15.0, Color(c, 0.16))
		draw_arc(Vector2.ZERO, RADIUS + 15.0, 0, TAU, 40, Color(c, 0.95 if shield > 2.0 or fmod(shield, 0.4) > 0.2 else 0.3), 3.0, true)
	for c2 in _touch:
		draw_circle(c2[0], 4.0, R.SAFE if c2[1] else R.CRASH)


## The ring swapped: smooth at nose and tail, teeth along the sides.
func _draw_inside_out(r: float) -> void:
	var gw := grip * PI * 0.5
	draw_arc(Vector2.ZERO, r + 10.0, 0, TAU, 40, Color(D.ITEM_COL[D.INSIDE], 0.8), 2.5, true)
	for side in [0.0, PI]:
		if PI * 0.5 - gw > 0.02:
			draw_arc(Vector2.ZERO, r, side - PI * 0.5 + gw, side + PI * 0.5 - gw, 24, R.SAFE, 5.0, true)
	for side in [PI * 0.5, -PI * 0.5]:
		if gw < 0.03:
			continue
		draw_arc(Vector2.ZERO, r - 1.0, side - gw, side + gw, 20, R.CRASH, 2.0, true)
		var teeth := maxi(1, int(gw * 2.0 * r / 9.0))
		for k in teeth:
			var d := Vector2.from_angle(side - gw + (k + 0.5) * 2.0 * gw / teeth)
			var t := d.orthogonal() * 2.6
			draw_colored_polygon(PackedVector2Array([d * (r - 1.0) + t, d * (r + 6.0), d * (r - 1.0) - t]), R.CRASH)

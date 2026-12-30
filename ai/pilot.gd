extends CharacterBody2D
## An AI pilot that PLAYS THE GAME — no scripted pace, no ghost replay. It runs
## the exact same physics as the player (auto-thrust, rate-limited steering,
## the grip gauge, boost build/decay, red-zone crashes, lockouts) and drives one
## of the same ship classes. All it controls is what the player controls:
## where to steer and when to brake.
##
## Why not machine learning? The mechanic has a clean structure — grip on
## straights, release before corners, never touch a wall steeply — so a
## utility controller over the shared physics gets expert play with tunable
## skill, runs in microseconds on an iPhone, and stays debuggable. Variance
## comes from the driver model, not from scripts: per-race form, slow form
## drift during a race, per-session release depth, and stochastic mistakes
## whose CONSEQUENCES (crashes, lockouts, flat-spotted laps) emerge from the
## physics rather than being staged. Skill differences are decision-quality
## differences; the field's spread stays tight, like a real grid.
##
## Tuned against real driving:
## free-running pilots steer along the shared curvature-limited racing line,
## commit to a chosen wall (no wall-to-wall flapping), press shallower, and
## elite hands never lift. No speed assist at ANY difficulty — the
## combined pace x form multiplier is capped at 1.0, so the AI can never go
## faster than its ship physically allows. Form only ever slows it down.

# --- Shared physics constants (mirror player.gd exactly) ---
const P := preload("res://ui/pieces.gd")
const TRAIL := preload("res://arcade/trail.gd")
const TURN_SPEED := 3.8
const ACCEL := 1400.0
const BRAKE_FACTOR := 0.25
const WALL_RESTITUTION := 0.45
const WALL_FRICTION := 0.06
const CRASH_BOOST_KEEP := 0.0
const GRIP_LOCK_TIME := 3.0

# --- Plan follower (levels 11-15) ---
const PLAN_HOVER := 6.0    # px off the wall while the gauge recovers
const PLAN_REL := 0.12     # release a pressed wall at this gauge level...
const PLAN_REARM := 0.10   # ...re-arm this much higher
const PLAN_PRESS := 18.0   # press depth beyond the wall

# --- Ship class (set from Game.CHARACTERS via setup) ---
var speed_multiplier: float = 1.0
var base_speed := 430.0
var max_boost := 430.0
var boost_gain := 320.0
var boost_decay := 60.0
var grip_max := 1.0
var grip_drain := 0.5
var grip_refill := 0.7
var char_color: Color = Color(0.4, 0.85, 1.0)
var char_idx := 0

# --- Driver model ---
var skill := 0.8         ## decision quality 0..~1.05 (roster skill x difficulty)
var aggression := 0.7    ## how deep into the gauge before letting go
var consistency := 0.8   ## dampens mistake frequency
var mistake_rate := 0.05 ## expected mistakes per second (pre-consistency)
var pace := 1.0          ## cruise handicap from difficulty, capped at 1.0 (legal)
var grip_use := 0.7      ## fraction of grip opportunities actually taken
var form_swing := 1.0    ## per-class result variance (harder ships swing more)
var event_form := 1.0    ## this event's pace form — same value that seeded the grid

var racer_name := "AI"
var color := Color.WHITE
var frozen := true

# Session telemetry (read by the race director for post-race data)
var crashes := 0
var lockouts := 0
var grip_time := 0.0
var top_speed := 0.0

# --- Live state (identical fields to the player) ---
var heading := 0.0
var boost := 0.0
var grip := 1.0
var grip_lock := 0.0
var is_gripping := false

# --- Internals ---
var rng := RandomNumberGenerator.new()
var _track
var _pts: PackedVector2Array
var _normals: PackedVector2Array
var _facs: PackedFloat32Array
var _rline: PackedFloat32Array   # racing-line lat offsets (px) from the track
var _rlim := 80.0                # corridor half-width the line was solved for
var _n := 0
var _hw := 100.0
var _radius := 17.0
var _idx := 0
var _seek_side := 0.0      # ±1 while hunting/holding a wall, 0 = ride the line
var _press := false        # true = pressing the wall, false = hovering off it
var _hold_t := 0.0         # commitment timer on the current wall
var _release_at := 0.25    # gauge level where this press ends
var _cool := 0.0           # pause between grip sessions
var _form := 1.0           # today's + right-now's pace (drifts during the race)
var _form_t := 0.0
var _mistake_t := 0.0
var _mistake_steer := 0.0
var _reckless := false     # during some mistakes the safety reflex loosens
var _wob := 0.0
var _stuck := 0.0
var _trail
var _contacts: Array = []  # local contact points for drawing sparks
var _plan := PackedFloat32Array()  # optimized lat (px) per centerline point
var _plan_on := false
var _line_lat := PackedFloat32Array()   # recorded line: where to be (ai/race_lines.gd)
var _line_nose := PackedFloat32Array()  # ...and which way to point
var _line_on := false
var _plan_press := false
var _armed := true


func _ready() -> void:
	collision_layer = 2

	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	wall_min_slide_angle = 0.0
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = _radius
	shape.shape = circle
	add_child(shape)

	_trail = TRAIL.new()
	_trail.setup([Color(color, 0.6)], 10.0, false, 16)
	_trail.z_index = 1
	z_index = 2                      # ship above trail above road
	add_child(_trail)


func setup(track, ch: Dictionary, drv: Dictionary, ds: Dictionary) -> void:
	_track = track
	_pts = track.get_centerline()
	_normals = track.get_normals()
	_facs = track.get_speed_factors()
	_n = _pts.size()
	_hw = track.track_width * 0.5

	base_speed = float(ch["base"])
	max_boost = float(ch["bmax"])
	boost_gain = float(ch["gain"])
	boost_decay = float(ch["decay"])
	grip_max = float(ch["gmax"])
	grip_drain = float(ch["drain"])
	grip_refill = float(ch["refill"])
	char_color = ch["color"]
	grip = grip_max
	for i in Game.CHARACTERS.size():
		if String(Game.CHARACTERS[i]["name"]) == String(ch["name"]):
			char_idx = i
			break

	# Class balance uses ONE legal lever: skill (decision quality). A pilot in
	# a harder ship is modeled as a proportionally better driver (AI_COMP).
	skill = clampf(float(drv["skill"]) * float(ds["quality"]) * Game.ai_comp(char_idx),
		0.0, 1.50)
	aggression = float(drv["aggr"])
	consistency = float(drv["cons"])
	mistake_rate = float(ds["mistake"]) * (1.6 - consistency)
	# LEGAL: the AI never cruises faster than the player's ship could.
	pace = minf(1.0, float(ds["pace"]))
	grip_use = clampf(0.35 + 0.65 * skill, 0.0, 1.0)
	# Harder ships swing more from race to race (same average pace).
	form_swing = Game.form_swing(char_idx)
	# The shared racing line: curvature-limited shortest path through the
	# corridor (see ai/quali_sim.gd). Free-running pilots steer along it.
	_rline = track.get_racing_line(_radius + 2.0)
	_rlim = _hw - (_radius + 2.0)
	# Levels 11-15: drive this map x ship's machine-optimized plan.
	_plan_on = false
	_line_on = false
	if bool(ds.get("plan", false)):
		var map_name := String(Game.current_map()["name"])
		_line_lat = RaceLines.lat_for(map_name, String(ch["name"]), _n)
		_line_nose = RaceLines.nose_for(map_name, String(ch["name"]), _n)
		_line_on = _line_lat.size() == _n and _line_nose.size() == _n
		if _line_on:
			pace = Game.plan_pace(ds, drv, map_name, String(ch["name"]))
	if bool(ds.get("plan", false)) and not _line_on:
		var map_name := String(Game.current_map()["name"])
		_plan = RacePlans.lat_for(map_name, String(ch["name"]), _n)
		_plan_on = _plan.size() == _n
		if _plan_on:
			pace = Game.plan_pace(ds, drv, map_name, String(ch["name"]))

	rng.randomize()
	_form = 1.0 + rng.randfn(0.0, 0.02 * form_swing)   # today's form: qualifies the whole race
	_wob = rng.randf_range(0.0, TAU)


func _physics_process(delta: float) -> void:
	if Game.is_mp_session() and multiplayer.has_multiplayer_peer() \
			and not is_multiplayer_authority():
		return
	if frozen or _track == null:
		velocity = Vector2.ZERO
		queue_redraw()
		return

	_update_form_and_mistakes(delta)
	_update_nearest()
	var spd := velocity.length()

	# --- Read the road ahead ---
	var fmin := 1.0
	var fmin_at := 0
	for k in 30:
		var f: float = _facs[(_idx + k) % _n]
		if f < fmin:
			fmin = f
			fmin_at = k
	var corner_dist := fmin_at * 26.0
	# Elite pilots (skill ≳ 1.0) trust the walls completely: no sharp-corner
	# bail-out (the reversal check + safety reflex protect them) and they'll
	# hold a wall through almost any curvature — the expert technique of
	# riding the outside wall straight through a corner at full boost.
	var elite := clampf((skill - 0.90) * 4.0, 0.0, 1.0)
	var sharp_close := fmin < 0.60 and corner_dist < 60.0 + spd * 0.35 and elite < 0.99
	var f12 := 1.0
	for k in 12:
		f12 = minf(f12, _facs[(_idx + k) % _n])
	var grippable := f12 > 0.55 - 0.13 * elite
	# Release early if the gripped wall becomes the INSIDE of an upcoming bend
	# (curvature-weighted so tangent noise doesn't trigger it). Experts hold a
	# wall through mild counter-bends; novices bail early.
	var rev := false
	if _seek_side != 0.0:
		var sev := 0.0
		for k in range(4, 18):
			var i2 := (_idx + k) % _n
			sev += _turn_sign(i2) * (1.0 - _facs[i2])
		rev = sev * _seek_side > 0.4 + 0.9 * skill

	if _line_on:
		var want := LineSteer.aim(global_position, _idx, _pts, _normals, _hw - _radius,
			_line_lat, _line_nose, grip, grip_lock)
		if _mistake_t > 0.0:
			want += _mistake_steer
		heading += clampf(wrapf(want - heading, -PI, PI), -TURN_SPEED * delta, TURN_SPEED * delta)
	elif _plan_on:
		_plan_steer(spd, delta)
	else:
		# --- Grip session management ---
		# Press the wall, HOVER just off it while the gauge refills, then press
		# again — a human pulsing the grip. Bursty ships cycle faster. A wall,
		# once chosen, is COMMITTED to for a beat: sim showed indecisive pilots
		# flapping wall-to-wall ~86 times a lap, bleeding ~8% average speed into
		# steering wiggle.
		var cool_scale := clampf(60.0 / boost_decay, 0.5, 1.0)
		_cool = maxf(_cool - delta, 0.0)
		if _seek_side != 0.0:
			_hold_t += delta
		if _seek_side == 0.0:
			if grippable and not sharp_close and grip_lock <= 0.0 \
					and grip > _release_floor() + 0.12 and _cool <= 0.0:
				_seek_side = _pick_side()
				_press = true
				_hold_t = 0.0
				_release_at = _release_floor() + rng.randf_range(-0.03, 0.06)
		elif sharp_close or grip_lock > 0.0 or (rev and _hold_t >= 0.55):
			var chord_glide := 0.30 if rev and grip_lock <= 0.0 else 0.0
			_seek_side = 0.0
			_press = false
			# Worse drivers react slower and hesitate longer before re-gripping;
			# elite hands are back on the wall almost immediately. After a clean
			# chord release, glide briefly so the crossing is one smooth line.
			_cool = chord_glide + (rng.randf_range(0.15, 0.4) * (1.0 - 0.7 * elite)
				+ (1.0 - grip_use) * rng.randf_range(0.6, 1.8)) * cool_scale
		elif _press and grip <= _release_at:
			_press = false   # let the gauge breathe, stay by the wall
		elif not _press and grip >= _release_at + 0.10 - 0.05 * elite + (1.0 - grip_use) * 0.15:
			_press = true
			_release_at = _release_floor() + rng.randf_range(-0.03, 0.06)

		# --- Steering target ---
		var look := clampi(int(6.0 + spd * 0.016), 6, 14)
		if _seek_side != 0.0 and _press:
			# Short lookahead while pressing: a long chord cuts away from a curved
			# wall and breaks contact.
			look = clampi(int(4.0 + spd * 0.007), 4, 11)
		var ti := (_idx + look) % _n
		var lat := 0.0
		if _seek_side != 0.0:
			if _press:
				# Aim slightly BEYOND the wall so the press is continuous. Sim
				# note (v1.7): a SHALLOW press (6px + 4*elite, was 12+10) holds
				# contact just as reliably but lands and leaves at a flatter
				# angle, scrubbing less speed at every wall joint.
				lat = _seek_side * (_hw - _radius + 18.0) / _hw
			else:
				lat = _seek_side * 0.80   # hover a few px off the wall
		else:
			# Free running: steer along the RACING LINE — the curvature-limited
			# shortest path through the corridor (drivable flat-out by
			# construction; solved in ai/quali_sim.gd, cached by the track).
			# This replaces the old inside-drift + apex-dive heuristics: one
			# continuous line, no mode switches, no wiggle. Sloppy hands still
			# wobble around it.
			_wob += delta * 1.3
			if _rline.size() == _n:
				lat = _rline[ti] / maxf(_rlim, 0.001) \
					+ sin(_wob) * 0.05 * (1.0 - elite)
				lat = clampf(lat, -0.98, 0.98)
			else:   # fallback if the line isn't available (direct scene launch)
				lat = _turn_sign(ti) * (1.0 - _facs[ti]) * 0.9 + sin(_wob) * 0.06 * (1.0 - elite)
				lat = clampf(lat, -0.62, 0.62)
		var target: Vector2 = _pts[ti] + _normals[ti] * (lat * _hw)

		var desired := (target - global_position).angle()
		if _mistake_t > 0.0:
			desired += _mistake_steer
		var dh := wrapf(desired - heading, -PI, PI)
		heading += clampf(dh, -TURN_SPEED * delta, TURN_SPEED * delta)

	# --- Wall-safety reflex: keep the approach shallow so contact lands on the
	# green sides, not the red nose. Loosened while a reckless mistake is live —
	# that's when real crashes happen.
	var dev := (global_position - _pts[_idx]).dot(_normals[_idx])
	if not _line_on and absf(dev) > _hw - _radius - 14.0:   # LineSteer has its own guard
		var t_ang := _tangent(_idx).angle()
		var wall_sign := signf(dev)
		# Godot's normals are tangent.orthogonal() = (t.y, -t.x), so a POSITIVE
		# heading offset turns toward -normal. This sign used to be inverted:
		# the reflex blocked steering AWAY from walls and, in a lockout,
		# pinned the ship 0.1 rad INTO the wall — a crash every frame.
		var toward := -wrapf(heading - t_ang, -PI, PI) * wall_sign
		# Approach steepness scales with gauge health relative to THIS ship's
		# window, so small-window ships reach the wall just as fast.
		var max_in := lerpf(0.10, 0.14, clampf(grip / grip_max, 0.0, 1.0))
		if _plan_on:
			var can := grip_lock <= 0.0 and grip > 0.08
			if not _plan_press:
				max_in = 0.0 if (can and _armed) else -0.10
			if not can:
				max_in = -0.10
		else:
			if _seek_side != 0.0 and not _press:
				max_in = 0.0     # hovering: run parallel so we actually detach
			if grip_lock > 0.0 or grip < 0.08 or (_seek_side == 0.0 and grip < 0.25):
				max_in = -0.10   # can't hold a wall safely: angle away from it
		if _reckless:
			max_in = 0.65
		if toward > max_in:
			heading = t_ang - wall_sign * max_in
	rotation = heading

	# --- Throttle / braking (player rules: brake = crawl toward base*0.25) ---
	# Pace and form can only HOLD the AI back: a good day means it drives at
	# its ship's true limit, never past it.
	var pace_mult := minf(1.0, pace * _form * event_form)
	if _line_on:   # a very good day reaches the level's pace, never the next level's
		pace_mult = pace * minf(1.0, _form * event_form * LineSteer.DAY)
	var target_speed := ((base_speed + boost) * pace_mult) * speed_multiplier
	# ELITE pilots never lift: the racing line is flat-out by construction and
	# wall catches land on green (real driving: corner speed == straight
	# speed). Braking is a novice/mid-skill protection.
	var wall_held := _seek_side != 0.0 and _press
	if _line_on or _plan_on or elite >= 0.99 or (wall_held and skill > 0.95):
		pass   # flat out (plans are optimized flat-out)
	elif fmin < 0.98:
		var margin := lerpf(0.90, 1.06, skill)
		var vmax := 650.0 * fmin * fmin * TURN_SPEED * margin
		if wall_held:
			vmax *= 1.35   # partially confident: the wall does most of the work
		var brake_dist := (spd * spd - vmax * vmax) / (2.0 * ACCEL)
		if spd > vmax and brake_dist > corner_dist - 40.0 - 30.0 * elite:
			target_speed = (base_speed * BRAKE_FACTOR) * speed_multiplier   # elite brakes later
		elif corner_dist < 140.0:
			target_speed = minf(target_speed, vmax * speed_multiplier)    # feather through

	var forward := Vector2.RIGHT.rotated(heading)
	velocity = velocity.move_toward(forward * target_speed, ACCEL * delta)
	var pre_vel := velocity
	move_and_slide()

	# --- Contact classification + resolution: identical to the player ---
	is_gripping = false
	_contacts.clear()
	var crashed := false
	var crash_normal := Vector2.ZERO
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var ang := Game.contact_angle(c.get_normal(), heading)
		var green := Game.contact_is_green(ang, grip)
		_contacts.append({"pos": Vector2.from_angle(ang) * _radius, "green": green})
		if green:
			is_gripping = true
		else:
			crashed = true
			crash_normal += c.get_normal()

	if crashed:
		var nrm := crash_normal.normalized()
		var vn := pre_vel.dot(nrm)
		var v_normal := nrm * vn
		var v_tangent := pre_vel - v_normal
		velocity = v_tangent * (1.0 - WALL_FRICTION) - v_normal * WALL_RESTITUTION
		var severity := clampf(absf(vn) / maxf(pre_vel.length(), 1.0), 0.0, 1.0)
		boost *= lerpf(1.0, CRASH_BOOST_KEEP, severity)
		crashes += 1
		_seek_side = 0.0
		_press = false
		_cool = rng.randf_range(0.5, 1.2)   # gather yourself after a shunt
	elif is_gripping:
		boost = minf(boost + boost_gain * grip * delta, max_boost)
	else:
		boost = maxf(boost - boost_decay * delta, 0.0)

	if is_gripping:
		grip_time += delta
		grip = maxf(grip - grip_drain * delta, 0.0)
		if grip <= 0.0 and grip_lock <= 0.0:
			grip_lock = GRIP_LOCK_TIME
			lockouts += 1
	elif grip_lock > 0.0:
		grip_lock = maxf(grip_lock - delta, 0.0)
	else:
		grip = minf(grip + grip_refill * (1.3 - 0.6 * grip) * delta, grip_max)
	if _plan_on:
		if crashed:
			_armed = false
		if _plan_press and grip <= PLAN_REL:
			_armed = false
		if not _armed and grip >= PLAN_REL + PLAN_REARM:
			_armed = true

	# --- Anti-stuck: wedged against geometry -> shove back onto the line ---
	if velocity.length() < 45.0:
		_stuck += delta
		if _stuck > 0.6:
			var esc: Vector2 = _pts[(_idx + 5) % _n] - global_position
			heading = esc.angle()
			velocity = esc.normalized() * 300.0
			_stuck = 0.0
			_seek_side = 0.0
	else:
		_stuck = 0.0

	top_speed = maxf(top_speed, velocity.length())

	_trail.lay(global_position, Vector2.from_angle(rotation))
	queue_redraw()


# --- Driver model helpers ------------------------------------------------------

## Levels 11-15: follow the optimized plan. A plan value beyond the wall means
## "press the wall here"; anything else is a line to ride. If a press zone is
## anywhere within the long lookahead, head for that wall now (so contact
## lands where the plan wants it); release at PLAN_REL and hover until the
## gauge re-arms.
func _plan_steer(spd: float, delta: float) -> void:
	var lim := _hw - _radius
	var can := grip_lock <= 0.0 and grip > 0.08
	var look_s := clampi(int(4.0 + spd * 0.007), 4, 11)
	var look_l := clampi(int(6.0 + spd * 0.016), 6, 14)
	var zc := 0
	var zs := 0.0
	for k in look_l + 1:
		var v: float = _plan[(_idx + k) % _n]
		if absf(v) > lim:
			zc += 1
			zs += signf(v)
	var side := 1.0 if zs >= 0.0 else -1.0
	_plan_press = zc > 0 and can and _armed
	var ti: int
	var tlat: float
	if _plan_press:
		ti = (_idx + look_s) % _n
		tlat = side * (lim + PLAN_PRESS)
	else:
		ti = (_idx + look_l) % _n
		var cap := lim if (can and _armed) else lim - PLAN_HOVER
		tlat = clampf(_plan[ti], -cap, cap)
	_seek_side = side if _plan_press else 0.0
	_press = _plan_press
	var target: Vector2 = _pts[ti] + _normals[ti] * tlat
	var desired := (target - global_position).angle()
	if _mistake_t > 0.0:
		desired += _mistake_steer
	var dh := wrapf(desired - heading, -PI, PI)
	heading += clampf(dh, -TURN_SPEED * delta, TURN_SPEED * delta)


## How low this driver is willing to run the gauge. Aggressive drivers flirt
## with the lockout; elite hands run it deeper still (their re-grips are
## near-instant, so the risk is real but managed).
func _release_floor() -> float:
	var f := lerpf(0.38, 0.10, aggression)
	return f * (1.0 - 0.15 * clampf((skill - 0.90) * 4.0, 0.0, 1.0))

func _update_form_and_mistakes(delta: float) -> void:
	# Slow form drift: nobody strings identical laps together.
	_form_t -= delta
	if _form_t <= 0.0:
		_form_t = rng.randf_range(7.0, 14.0)
		_form = clampf(_form + rng.randfn(0.0, 0.012 * form_swing),
			1.0 - 0.05 * form_swing, 1.0 + 0.04 * form_swing)

	if _mistake_t > 0.0:
		_mistake_t -= delta
		if _mistake_t <= 0.0:
			_mistake_steer = 0.0
			_reckless = false
	elif rng.randf() < mistake_rate * delta:
		# Pick an error. Consequences fall out of the physics.
		match rng.randi_range(0, 2):
			0:   # snap of oversteer / missed marker
				_mistake_t = rng.randf_range(0.3, 0.7)
				_mistake_steer = rng.randf_range(-0.28, 0.28)
			1:   # greed: ride the gauge to the wire (lockout risk)
				_mistake_t = 1.0
				_release_at = 0.02
			_:   # reckless entry: safety reflex loosens (crash risk)
				_mistake_t = rng.randf_range(0.5, 1.0)
				_reckless = true

func _pick_side() -> float:
	# The wall on the OUTSIDE of the dominant upcoming curvature: stable to
	# hold through gentle bends, and releasing there lines up a wide entry.
	# When the road ahead is only mildly bent, take the NEAREST wall instead —
	# crossing the full track costs more boost than any line advantage.
	var acc := 0.0
	for k in 20:
		var i := (_idx + k) % _n
		acc += _turn_sign(i) * (1.0 - _facs[i])
	var dev := (global_position - _pts[_idx]).dot(_normals[_idx])
	if absf(acc) < 1.5 and absf(dev) > _hw * 0.15:
		return 1.0 if dev > 0.0 else -1.0
	if absf(acc) > 0.05:
		return -1.0 if acc > 0.0 else 1.0
	return 1.0 if rng.randf() < 0.5 else -1.0

## Which lateral side the track bends toward at i (+1 = toward +normal).
## Measured geometrically so it's independent of loop winding direction.
func _turn_sign(i: int) -> float:
	var ahead: Vector2 = _pts[(i + 8) % _n]
	var straight: Vector2 = _pts[i] + _tangent(i) * _pts[i].distance_to(ahead)
	return signf((ahead - straight).dot(_normals[i]))

func _tangent(i: int) -> Vector2:
	return (_pts[(i + 1) % _n] - _pts[(i - 1 + _n) % _n]).normalized()

func _update_nearest() -> void:
	# Windowed forward search so progress only moves around the loop.
	var best := _idx
	var best_d := INF
	for k in range(-4, 30):
		var i := (_idx + k + _n) % _n
		var d := global_position.distance_squared_to(_pts[i])
		if d < best_d:
			best_d = d
			best = i
	_idx = best


# --- Drawing: same visual language as the player, so you can READ the AI ------

func _draw() -> void:
	P.paint_ship(self, _radius, char_idx, color, grip, grip_lock / GRIP_LOCK_TIME,
		0.0 if frozen or max_boost <= 0.0 else boost / max_boost, 0.0, _contacts)


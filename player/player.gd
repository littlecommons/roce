extends CharacterBody2D
## The player ship: a circle that auto-thrusts forward and steers with two touch
## zones (left half / right half of the screen).
##
## GRIP STAMINA. The rim is a gauge that rotates with the ship. It starts fully
## GREEN (full grip). While you grip a wall the green drains and RED grows from
## the front and back, squeezing the green toward the sides:
##   * Touch a wall on a GREEN part -> you GRIP: build boost, drain green.
##   * Touch a wall on a RED part   -> CRASH: pushed off the wall, lose boost.
## If green runs out completely you're forced off the wall and locked out for a
## few seconds before it refills. Release with any green left and it refills
## right away (a little faster when low). Boost gained scales with green left.
##
## Keyboard fallback for desktop testing: A/Left and D/Right to steer,
## Down/Space to brake.

# --- Movement (tweak live in the Inspector to dial in the feel) ---
const P := preload("res://ui/pieces.gd")
const D := preload("res://arcade/arcade_data.gd")
const TRAIL := preload("res://arcade/trail.gd")

@export var base_speed: float = 430.0      ## cruising speed with no boost
@export var turn_speed: float = 3.8        ## steering rate, radians/sec
@export var accel: float = 1400.0          ## how quickly we reach target speed
@export var brake_factor: float = 0.25     ## speed multiplier while braking

@export_group("Boost & crash")
@export var max_boost: float = 430.0       ## max extra speed from gripping
@export var boost_gain: float = 320.0      ## boost/sec while gripping (scaled by green)
@export var boost_decay: float = 60.0      ## boost lost per second off the wall
@export_range(0.0, 1.0) var wall_restitution: float = 0.45  ## bounciness of the
										   ## into-wall (normal) part of a crash
@export_range(0.0, 1.0) var wall_friction: float = 0.06     ## speed scrubbed from
										   ## the along-wall (tangent) part of a crash
@export_range(0.0, 1.0) var crash_boost_keep: float = 0.0   ## boost kept on a fully
										   ## head-on crash (glancing hits keep more)

@export_group("Grip stamina")
@export var grip_drain: float = 0.5        ## green drained per second while gripping
@export var grip_refill: float = 0.7       ## base green refilled per second (off wall)
@export var grip_lock_time: float = 3.0    ## seconds locked out after fully draining

@export_group("Appearance")
@export var radius: float = 18.0
@export var body_color: Color = Color(0.20, 0.22, 0.28)

var grip_max: float = 1.0      ## ship class caps the green window (RAZOR: 0.68)
var char_color: Color = Color(0.40, 0.85, 1.00)
var char_idx: int = 0          ## which class we fly (for the cockpit glyph)
var is_local: bool = false     ## true if this is the player's own ship

var speed_multiplier: float = 1.0
var heading: float = 0.0       ## facing angle in radians (0 = pointing right)
var boost: float = 0.0
var grip: float = 1.0          ## green fraction of the rim, 1 = all green
var grip_lock: float = 0.0     ## lockout timer after a full drain
var is_gripping: bool = false
var is_braking: bool = false
var frozen: bool = false       ## held still during the race countdown

# Multiplayer smooth sync variables
var sync_position: Vector2 = Vector2.ZERO
var sync_rotation: float = 0.0

# Wall contacts this frame: each is {pos: Vector2 (local), green: bool}
var _contacts: Array[Dictionary] = []

# Active touches, keyed by finger index -> screen position.
var _touches: Dictionary = {}

var _trail
var _flicker: float = 0.0       ## boost-flame animation clock

# Session telemetry (read + reset by the race director)
var crashes: int = 0           ## red-zone wall hits this session
var lockouts: int = 0          ## full gauge drains this session
var grip_time: float = 0.0     ## seconds spent gripping
var top_speed: float = 0.0     ## fastest px/s reached
var dist_px: float = 0.0       ## distance covered

# Juice: camera shake + particles
var _cam: Camera2D
var _shake: float = 0.0
## One-shot crash FEEDBACK (haptic / sound / hit-stop / particles) is latched
## for the whole contact and lightly debounced after separation. Physics
## response is NOT gated by this.
const CRASH_FEEDBACK_CD := 0.25
var _crash_cd: float = 0.0
var _crash_contact_active := false
var _crash_burst: CPUParticles2D
var _grip_sparks: CPUParticles2D


func _enter_tree() -> void:
	if Game.is_mp_session() and multiplayer.has_multiplayer_peer():
		var nid := str(name).to_int()
		if nid > 0:
			set_multiplayer_authority(nid)
			if Network.lobby_data.has(nid):
				speed_multiplier = float(Network.lobby_data[nid].get("speed_mult", 1.0))

func _ready() -> void:
	# driver_char(0) resolves to the season's locked-in ship during a season,
	# or the free pick everywhere else.
	if Game.is_mp_session() and multiplayer.has_multiplayer_peer():
		var nid := str(name).to_int()
		if Network.lobby_data.has(nid):
			char_idx = clampi(int(Network.lobby_data[nid].get("ship_idx", 0)), 0, Game.CHARACTERS.size() - 1)
		_apply_character(Game.char_stats(char_idx))
	else:
		char_idx = Game.driver_char_index(0)
		_apply_character(Game.driver_char(0))
	rotation = heading
	# Collide with walls (layer 1) but not other racers (layer 2).
	collision_layer = 2
	collision_mask = 1
	var tr: Dictionary = D.trail()
	_trail = TRAIL.new()
	_trail.setup((tr["cols"] as Array).map(func(c): return Color(c)), 17.0, tr.get("dash", false), 30)
	_trail.z_index = 1
	z_index = 2                      # ship above trail above road
	add_child(_trail)

	_cam = get_node_or_null("Camera2D")
	_build_particles()

	# --- Networked play (LAN multiplayer) ---
	# The host names each human car after that peer's unique id, so authority can
	# be derived from the node name identically on every peer (the name replicates
	# through the MultiplayerSpawner; explicit set_multiplayer_authority does not).
	# The authority peer simulates and its transform replicates to the others; only
	# the locally-controlled car keeps a live camera.
	if Game.is_mp_session() and multiplayer.has_multiplayer_peer():
		if _cam != null:
			if is_multiplayer_authority():
				# Claim the view explicitly — "enabled" alone doesn't steal
				# currency from whichever camera entered the tree first.
				_cam.enabled = true
				_cam.make_current()
			else:
				_cam.enabled = false


## Load a ship class: same mechanic, different envelope. The Inspector export
## values act as the VECTOR baseline; classes override them at spawn.
func _apply_character(ch: Dictionary) -> void:
	base_speed = float(ch["base"])
	max_boost = float(ch["bmax"])
	boost_gain = float(ch["gain"])
	boost_decay = float(ch["decay"])
	grip_max = float(ch["gmax"])
	grip_drain = float(ch["drain"])
	grip_refill = float(ch["refill"])
	char_color = ch["color"]
	grip = grip_max
	Sfx.engine_voice(char_idx)   # each class hums in its own register


func _exit_tree() -> void:
	Sfx.engine_stop()
	Sfx.grip_update(false, 0.0)


func _build_particles() -> void:
	_crash_burst = CPUParticles2D.new()
	_crash_burst.emitting = false
	_crash_burst.one_shot = true
	_crash_burst.amount = 26
	_crash_burst.lifetime = 0.45
	_crash_burst.explosiveness = 1.0
	_crash_burst.direction = Vector2.RIGHT
	_crash_burst.spread = 180.0
	_crash_burst.initial_velocity_min = 120.0
	_crash_burst.initial_velocity_max = 420.0
	_crash_burst.damping_min = 260.0
	_crash_burst.damping_max = 420.0
	_crash_burst.scale_amount_min = 1.6
	_crash_burst.scale_amount_max = 3.4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(P.R.CRASH, 1.0))
	ramp.set_color(1, Color(P.R.CRASH, 0.0))
	_crash_burst.color_ramp = ramp
	_crash_burst.top_level = true
	add_child(_crash_burst)

	_grip_sparks = CPUParticles2D.new()
	_grip_sparks.emitting = false
	_grip_sparks.amount = 20
	_grip_sparks.lifetime = 0.30
	_grip_sparks.direction = Vector2.RIGHT
	_grip_sparks.spread = 60.0
	_grip_sparks.initial_velocity_min = 80.0
	_grip_sparks.initial_velocity_max = 220.0
	_grip_sparks.damping_min = 120.0
	_grip_sparks.damping_max = 240.0
	_grip_sparks.scale_amount_min = 1.0
	_grip_sparks.scale_amount_max = 2.2
	var gr := Gradient.new()
	gr.set_color(0, Color(P.R.SAFE, 0.9))
	gr.set_color(1, Color(P.R.SAFE, 0.0))
	_grip_sparks.color_ramp = gr
	add_child(_grip_sparks)


func _unhandled_input(event: InputEvent) -> void:
	# Unhandled so taps on HUD buttons (pause, results) never steer the ship.
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position


## Forget held fingers: one lifted while the game is paused never says so.
func let_go() -> void:
	_touches.clear()


func _physics_process(delta: float) -> void:
	if Game.is_mp_session() and multiplayer.has_multiplayer_peer() \
			and not is_multiplayer_authority():
		# Remote players receive irregular network packets. We smoothly interpolate 
		# their visual position toward the latest known synced position to eliminate lag/stutter.
		if sync_position != Vector2.ZERO:
			# If we just spawned, snap to it immediately to avoid flying across the map
			if global_position == Vector2.ZERO:
				global_position = sync_position
				rotation = sync_rotation
			else:
				global_position = global_position.lerp(sync_position, 15.0 * delta)
				rotation = lerp_angle(rotation, sync_rotation, 15.0 * delta)
				heading = rotation

		# Keep audio, trails, and redraws running for remote players
		_trail.lay(global_position, Vector2.from_angle(rotation))
		_update_audio_and_juice(delta)
		queue_redraw()
		return
		
	if frozen:
		velocity = Vector2.ZERO
		Sfx.engine_update(0.0)
		Sfx.grip_update(false, 0.0)
		queue_redraw()
		return

	var left := _left_held()
	var right := _right_held()
	var braking := (left and right) or _brake_held()
	is_braking = braking

	# --- Steering (no turn while braking with both zones) ---
	var turn := 0.0
	if not braking:
		if left:
			turn -= 1.0
		if right:
			turn += 1.0
	heading += turn * turn_speed * delta
	rotation = heading

	# --- Forward thrust toward target speed ---
	var forward := Vector2.RIGHT.rotated(heading)
	var target_speed := (base_speed + boost) * speed_multiplier
	if braking:
		target_speed = (base_speed * brake_factor) * speed_multiplier
	velocity = velocity.move_toward(forward * target_speed, accel * delta)

	# Remember the incoming velocity BEFORE the slide consumes it, so a crash can
	# reflect the real into-wall motion for a proper push-back.
	var pre_vel := velocity
	move_and_slide()
	
	# Authority continuously pushes its real state into the sync variables
	sync_position = global_position
	sync_rotation = rotation

	# --- Classify every wall contact against the CURRENT grip gauge ---
	# Green occupies an arc of half-width grip*90 deg around each side (+/-90 deg);
	# red fills the rest around the front/back. As grip drains, the green shrinks
	# toward the sides and a side contact eventually becomes red -> crash.
	is_gripping = false
	_contacts.clear()
	var crashed := false
	var crash_normal := Vector2.ZERO

	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var ang := Game.contact_angle(c.get_normal(), heading)
		var green := Game.contact_is_green(ang, grip)
		_contacts.append({"pos": Vector2.from_angle(ang) * radius, "green": green})
		if green:
			is_gripping = true
		else:
			crashed = true
			crash_normal += c.get_normal()

	# --- Resolve boost / crash ---
	if crashed:
		# Split the incoming velocity into the part going INTO the wall (normal)
		# and the part ALONG it (tangent). Only the normal part is reflected and
		# damped; the tangent part is kept. Glancing hits barely slow you.
		var n := crash_normal.normalized()
		var vn := pre_vel.dot(n)
		var v_normal := n * vn
		var v_tangent := pre_vel - v_normal
		velocity = v_tangent * (1.0 - wall_friction) - v_normal * wall_restitution
		var severity := clampf(absf(vn) / maxf(pre_vel.length(), 1.0), 0.0, 1.0)
		boost *= lerpf(1.0, crash_boost_keep, severity)
		# A continuous red-wall contact is one impact, not a new crash every
		# physics frame.  Re-arm only after the ship is no longer crashing.
		if not _crash_contact_active:
			_on_crash(severity, n)
		_crash_contact_active = true
	elif is_gripping:
		_crash_contact_active = false
		boost = minf(boost + boost_gain * grip * delta, max_boost)
	else:
		_crash_contact_active = false
		boost = maxf(boost - boost_decay * delta, 0.0)

	_crash_cd = maxf(_crash_cd - delta, 0.0)

	# --- Grip gauge: drain while gripping, refill (or lock out) otherwise ---
	if is_gripping:
		grip_time += delta
		grip = maxf(grip - grip_drain * delta, 0.0)
		if grip <= 0.0 and grip_lock <= 0.0:
			grip_lock = grip_lock_time   # fully drained -> lockout
			lockouts += 1
			if is_local:
				Sfx.play("lockout", -6.0)
				Prefs.haptic(25)
	elif grip_lock > 0.0:
		grip_lock = maxf(grip_lock - delta, 0.0)
	else:
		# Refill a touch faster when low (10-20% fills faster than 20-30%, etc.),
		# up to this ship's green-window cap.
		grip = minf(grip + grip_refill * (1.3 - 0.6 * grip) * delta, grip_max)

	_trail.lay(global_position, Vector2.from_angle(rotation))

	var spd_now := velocity.length()
	top_speed = maxf(top_speed, spd_now)
	dist_px += spd_now * delta

	_flicker += delta * 30.0
	_update_audio_and_juice(delta)
	queue_redraw()


# --- Sound, haptics, camera, particles ----------------------------------------

func _on_crash(severity: float, n: Vector2) -> void:
	# The contact latch makes a wall impact edge-triggered.  Keep the short
	# cooldown as debounce for collision-manifold jitter after separating.
	if _crash_cd > 0.0:
		return
	_crash_cd = CRASH_FEEDBACK_CD
	crashes += 1
	if severity > 0.08:
		# Hit-stop effect for extreme impact (only if it's the local player crashing)
		if is_local:
			Engine.time_scale = 0.05
			var tw := create_tween().set_ignore_time_scale(true)
			tw.tween_property(Engine, "time_scale", 1.0, 0.2).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			
			Sfx.crash(severity)
			if not P.R.calm():
				_shake = maxf(_shake, severity * 9.0)
		
		_crash_burst.global_position = global_position
		_crash_burst.direction = n
		_crash_burst.restart()
		_crash_burst.emitting = true

func _update_audio_and_juice(delta: float) -> void:
	var spd := velocity.length()
	var frac := clampf(spd / (base_speed + max_boost), 0.0, 1.0)
	
	if is_local:
		Sfx.engine_update(frac)
		Sfx.grip_update(is_gripping, grip)

	# Grip sparks follow the contact point.
	if is_gripping and _contacts.size() > 0:
		var cp: Vector2 = _contacts[0]["pos"]
		_grip_sparks.position = cp
		_grip_sparks.direction = (-cp.normalized()).rotated(randf_range(-0.4, 0.4))
		_grip_sparks.emitting = true
	else:
		_grip_sparks.emitting = false

	# Camera: gentle zoom-out at speed, decaying shake on crashes.
	if _cam:
		var z := lerpf(0.86, 0.72, frac)
		_cam.zoom = _cam.zoom.lerp(Vector2(z, z), 3.0 * delta)
		if _shake > 0.01:
			_shake = maxf(_shake - 40.0 * delta * _shake, 0.0)
			_cam.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
		else:
			_cam.offset = Vector2.ZERO


# --- Input helpers -----------------------------------------------------------

func _zone_held(is_right_zone: bool) -> bool:
	var half := get_viewport().get_visible_rect().size.x * 0.5
	for pos in _touches.values():
		if (pos.x >= half) == is_right_zone:
			return true
	return false

func _left_held() -> bool:
	return _zone_held(false) or Input.is_action_pressed("steer_left")

func _right_held() -> bool:
	return _zone_held(true) or Input.is_action_pressed("steer_right")

func _brake_held() -> bool:
	return Input.is_action_pressed("brake")


# --- Drawing -----------------------------------------------------------------

func _draw() -> void:
	P.paint_ship(self, radius, char_idx, P.R.CREAM, grip, grip_lock / grip_lock_time,
		0.0 if frozen or max_boost <= 0.0 else boost / max_boost, _flicker, _contacts)

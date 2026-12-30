class_name Game
extends RefCounted
## Global game data: the map list, the selected map, per-map records, and the
## track generator. Tracks are defined as WAYPOINTS with corner radii — the
## generator rounds each corner and connects them with straights, so tracks have
## real straights, hairpins, chicanes and zig-zags (not just wobbly ovals).

# Each map: waypoints [x, y, corner_radius], half-width `hw`, race lap count,
# and a neon color theme {out, in, road}. All layouts machine-validated for
# length, pinch clearance and no wall self-intersection.
const MAPS := [
	{
		"name": "Halo", "diff": "Easy", "len": 8473, "hw": 120.0, "laps": 5,
		"theme": {"out": Color("ff3d8e"), "in": Color("35d6ff"), "road": Color("15181f")},
		"wp": [[900, 300, 260], [2400, 250, 260], [3350, 700, 300], [3450, 1600, 280],
			[2700, 2300, 260], [1400, 2400, 260], [500, 1900, 300], [450, 800, 280]],
	},
	{
		"name": "Ribbon", "diff": "Easy", "len": 8950, "hw": 115.0, "laps": 5,
		"theme": {"out": Color("ff8a3d"), "in": Color("ffd24a"), "road": Color("18150f")},
		"wp": [[500, 600, 250], [1200, 950, 230], [1900, 500, 230], [2600, 950, 230],
			[3300, 550, 250], [3700, 1300, 270], [3150, 2050, 250], [2350, 2350, 230],
			[1550, 2050, 230], [750, 2350, 250], [300, 1500, 270]],
	},
	{
		"name": "Viper", "diff": "Medium", "len": 14046, "hw": 105.0, "laps": 3,
		"theme": {"out": Color("4dff6e"), "in": Color("b8ff3d"), "road": Color("101812")},
		"wp": [[500, 500, 210], [1700, 350, 220], [3200, 450, 230], [3500, 1050, 190],
			[2500, 1250, 160], [1450, 1150, 160], [900, 1600, 170], [1500, 2000, 160],
			[2600, 1900, 160], [3400, 2200, 200], [3100, 2900, 220], [1700, 3050, 230],
			[500, 2800, 230], [300, 1600, 230]],
	},
	{
		# Replaces Anvil (rest in peace: it was Viper with worse corners).
		# A true snake: fast top run, then deep alternating lobes all the way
		# home — rhythm track, nothing repeats.
		"name": "Sidewinder", "diff": "Medium", "len": 13358, "hw": 100.0, "laps": 3,
		"theme": {"out": Color("2ee6a8"), "in": Color("1fb2ff"), "road": Color("0f1a16")},
		"wp": [[350, 450, 200], [1300, 300, 180], [2300, 300, 180], [3300, 400, 200],
			[3650, 1100, 200], [3400, 1900, 160], [3500, 2700, 180], [2950, 3150, 170],
			[2550, 2500, 130], [2450, 1500, 140], [1950, 1250, 130], [1800, 2000, 130],
			[1750, 2800, 140], [1200, 3100, 160], [750, 2750, 150], [850, 1900, 130],
			[900, 1250, 140], [450, 1050, 170]],
	},
	{
		"name": "Scythe", "diff": "Hard", "len": 12923, "hw": 100.0, "laps": 3,
		"theme": {"out": Color("ff4444"), "in": Color("ffb347"), "road": Color("191212")},
		"wp": [[700, 350, 240], [2500, 250, 260], [3550, 800, 300], [3350, 1650, 160],
			[2650, 1500, 120], [2250, 1900, 120], [2700, 2300, 120], [3400, 2150, 140],
			[3600, 2800, 200], [2500, 3200, 240], [1100, 3100, 240], [400, 2300, 260],
			[700, 1400, 200], [1500, 1000, 130], [900, 700, 140]],
	},
	{
		"name": "Hive", "diff": "Hard", "len": 11418, "hw": 95.0, "laps": 4,
		"theme": {"out": Color("ffc93d"), "in": Color("ff7847"), "road": Color("18150d")},
		"wp": [[500, 2400, 190], [450, 1000, 170], [1000, 450, 130], [1500, 950, 110],
			[1500, 1600, 110], [2050, 1600, 110], [2050, 950, 110], [2600, 450, 130],
			[3150, 950, 110], [3150, 1600, 110], [3700, 1650, 150], [3800, 2450, 180],
			[2900, 2800, 160], [2100, 2500, 140], [1300, 2800, 160]],
	},
	{
		# Three deep talons torn out of a fast outer loop: commit to each
		# claw, get spat back onto the rim. Grip management hell, on purpose.
		"name": "Talon", "diff": "Hard", "len": 12553, "hw": 98.0, "laps": 3,
		"theme": {"out": Color("ff6a2e"), "in": Color("ffd9a0"), "road": Color("1a130e")},
		"wp": [[500, 400, 240], [2200, 250, 240], [3500, 450, 220], [3700, 1250, 170],
			[3050, 1600, 130], [3550, 2000, 140], [3650, 2650, 170], [2950, 3000, 150],
			[2650, 2300, 130], [2250, 2800, 140], [1800, 3150, 160], [1200, 2800, 150],
			[1500, 2200, 130], [900, 1950, 140], [550, 2400, 150], [280, 1700, 180],
			[650, 1050, 190], [1250, 900, 150]],
	},
	{
		"name": "Fang", "diff": "Expert", "len": 13053, "hw": 95.0, "laps": 3,
		"theme": {"out": Color("b44dff"), "in": Color("ff5da2"), "road": Color("15101d")},
		"wp": [[400, 500, 180], [1600, 300, 190], [2200, 750, 130], [2900, 350, 150],
			[3600, 750, 190], [3450, 1500, 140], [2800, 1250, 110], [2400, 1700, 110],
			[2900, 2100, 110], [3500, 1900, 120], [3750, 2600, 180], [2800, 3000, 170],
			[2100, 2600, 130], [1400, 3000, 160], [600, 2700, 180], [900, 1900, 140],
			[400, 1400, 150]],
	},
	{
		# tight zig-zags over and over: chicane rows top + bottom, a switchback
		# complex down the right — never a moment of rest
		"name": "Switchback", "diff": "Expert", "len": 20548, "hw": 94.0, "laps": 2,
		"theme": {"out": Color("7cff3d"), "in": Color("39d0ff"), "road": Color("101711")},
		"wp": [[700, 600, 150], [1400, 300, 120], [2100, 650, 120], [2800, 300, 120],
			[3500, 650, 120], [4200, 300, 120], [4900, 650, 120], [5600, 300, 120],
			[6300, 650, 120], [7200, 500, 190], [7500, 1300, 150], [6900, 1750, 110],
			[7500, 2200, 110], [6900, 2650, 150], [7200, 3200, 190], [6300, 3050, 120],
			[5600, 3400, 120], [4900, 3050, 120], [4200, 3400, 120], [3500, 3050, 120],
			[2800, 3400, 120], [2100, 3050, 120], [1400, 3400, 120], [600, 3200, 190],
			[300, 2400, 150], [900, 1950, 110], [300, 1500, 150]],
	},
	{
		# A giant S carved around a nested pocket: two horseshoes that share a
		# spine, an inner labyrinth loop, and a kinked western wall. The line
		# through the pocket is never the one you think it is.
		"name": "Mirage", "diff": "Expert", "len": 14018, "hw": 92.0, "laps": 3,
		"theme": {"out": Color("c9a7ff"), "in": Color("40f0e0"), "road": Color("141020")},
		"wp": [[1800, 300, 220], [3000, 400, 200], [3600, 900, 220], [3550, 1800, 170],
			[2900, 1400, 130], [2350, 1750, 130], [2900, 2050, 130], [3450, 2400, 150],
			[3100, 3000, 180], [2250, 3300, 190], [1350, 3150, 170], [850, 2750, 160],
			[1350, 2350, 140], [1900, 2600, 130], [2150, 2100, 130], [1600, 1800, 130],
			[950, 2050, 140], [450, 1650, 170], [350, 900, 190], [1000, 600, 170]],
	},
	{
		# the bullring: tiny, dense, zero rest
		"name": "Pit", "diff": "Hard", "len": 10047, "hw": 98.0, "laps": 5,
		"theme": {"out": Color("ff5233"), "in": Color("ffe14a"), "road": Color("190f0a")},
		"wp": [[500, 400, 170], [1700, 300, 180], [2500, 700, 140], [3200, 400, 150],
			[3600, 1100, 140], [3000, 1500, 120], [3500, 2000, 140], [2700, 2450, 150],
			[1900, 2050, 130], [1200, 2500, 150], [500, 2100, 150], [800, 1300, 130],
			[350, 800, 150]],
	},
	{
		# one giant launch straight into a hairpin, esses home
		"name": "Dart", "diff": "Easy", "len": 10186, "hw": 112.0, "laps": 4,
		"theme": {"out": Color("4d9fff"), "in": Color("b8ff3d"), "road": Color("0e131c")},
		"wp": [[400, 450, 180], [2200, 320, 600], [4000, 450, 190], [4450, 1100, 190],
			[3900, 1750, 150], [3100, 1450, 150], [2300, 1900, 160], [1500, 1500, 150],
			[700, 1950, 170], [300, 1150, 190]],
	},
	{
		# a staggered zigzag under a flat-out roof — the long snake
		"name": "Serpent", "diff": "Medium", "len": 23699, "hw": 105.0, "laps": 2,
		"theme": {"out": Color("9dff3d"), "in": Color("2ee6a8"), "road": Color("121a0e")},
		"wp": [[400, 500, 260], [2000, 350, 280], [4000, 300, 280], [6000, 350, 280],
			[7600, 500, 260], [7800, 1500, 240], [7000, 3600, 190], [6575, 1900, 170],
			[6150, 2600, 170], [5725, 3400, 190], [5300, 3600, 190], [4875, 1900, 170],
			[4450, 2600, 170], [4025, 3400, 190], [3600, 3600, 190], [3175, 1900, 170],
			[2750, 2600, 170], [2325, 3400, 190], [350, 2600, 240], [250, 1400, 240]],
	},
	{
		# an out-and-back river canyon: hairpin turnarounds, no two kinks alike
		"name": "Canyon", "diff": "Medium", "len": 17063, "hw": 108.0, "laps": 2,
		"theme": {"out": Color("ff9e4d"), "in": Color("e6c98a"), "road": Color("1a140c")},
		"wp": [[500, 700, 240], [1800, 500, 220], [3200, 800, 200], [4600, 500, 220],
			[6000, 800, 200], [7300, 550, 230], [7900, 1250, 210], [7300, 1950, 230],
			[6000, 2250, 200], [4600, 1950, 220], [3200, 2250, 200], [1800, 1950, 220],
			[700, 2300, 230], [300, 1500, 230]],
	},
	{
		# the staircase: three descending steps, then the long perimeter blast home
		"name": "Gauntlet", "diff": "Hard", "len": 17286, "hw": 100.0, "laps": 2,
		"theme": {"out": Color("ff4d5e"), "in": Color("9fb4cc"), "road": Color("16121a")},
		"wp": [[500, 450, 230], [1700, 400, 230], [2300, 1100, 170], [3200, 1150, 170],
			[3800, 1900, 170], [4700, 1950, 170], [5300, 2700, 170], [6200, 2750, 170],
			[6900, 3450, 220], [6600, 3950, 220], [3600, 4050, 260], [900, 3900, 260],
			[400, 2200, 280]],
	},
	{
		# a spiral: wind in, tight core, thread back out through the gap
		"name": "Cochlea", "diff": "Expert", "len": 19680, "hw": 96.0, "laps": 2,
		"theme": {"out": Color("b06cff"), "in": Color("ffd24a"), "road": Color("150f1d")},
		"wp": [[6300, 1900, 240], [5600, 950, 300], [4200, 600, 320], [2750, 950, 300],
			[2050, 2000, 300], [2200, 3300, 300], [3300, 4250, 300], [4800, 4350, 300],
			[6050, 3750, 280], [6400, 3150, 220], [5150, 2950, 180], [4300, 3250, 170],
			[3500, 2800, 170], [3450, 2000, 170], [4250, 1550, 170], [5050, 2050, 170],
			[5200, 2550, 150], [6000, 2450, 160], [6900, 2350, 200]],
	},
	{
		# a flowing grand circuit: long top sweep, a fast right-hand horseshoe,
		# then a technical lower section of kinks and a hairpin
		"name": "Colossus", "diff": "Medium", "len": 18927, "hw": 106.0, "laps": 2,
		"theme": {"out": Color("e8f0ff"), "in": Color("4d7bff"), "road": Color("0f1420")},
		"wp": [[600, 800, 280], [3600, 500, 560], [6500, 800, 300], [7000, 1800, 220],
			[6300, 2450, 150], [6950, 3100, 240], [5300, 3400, 320], [3600, 3250, 260],
			[4200, 2450, 150], [3000, 2150, 160], [3600, 1520, 170], [2300, 1450, 200],
			[1450, 2150, 230], [900, 2950, 260], [450, 1800, 300]],
	},
	{
		# a scalloped star ring: six bulging bays pinched by six tight capes
		"name": "Atoll", "diff": "Hard", "len": 17595, "hw": 98.0, "laps": 2,
		"theme": {"out": Color("6de6ff"), "in": Color("c9f2ff"), "road": Color("0d151a")},
		"wp": [[7150, 2700, 320], [5932, 3700, 150], [5675, 5255, 320], [4200, 4700, 150],
			[2725, 5255, 320], [2468, 3700, 150], [1250, 2700, 320], [2468, 1700, 150],
			[2725, 145, 320], [4200, 700, 150], [5675, 145, 320], [5932, 1700, 150]],
	},
	{
		# two round bowls pinched through a tight central waist
		"name": "Hourglass", "diff": "Medium", "len": 17955, "hw": 104.0, "laps": 2,
		"theme": {"out": Color("ff3dc8"), "in": Color("ffb347"), "road": Color("1a0f18")},
		"wp": [[1100, 900, 360], [2700, 700, 300], [4200, 1650, 150], [5700, 700, 300],
			[7300, 900, 360], [7700, 2000, 360], [7300, 3100, 360], [5700, 3300, 300],
			[4200, 2350, 150], [2700, 3300, 300], [1100, 3100, 360], [700, 2000, 360]],
	},
	{
		# two colossal straights; both short ends are hard zig-zag hairpin complexes
		"name": "Lance", "diff": "Medium", "len": 19391, "hw": 108.0, "laps": 2,
		"theme": {"out": Color("ff2e2e"), "in": Color("f2f2f2"), "road": Color("190f0f")},
		"wp": [[700, 500, 200], [4000, 360, 760], [7300, 500, 200], [7720, 1000, 150],
			[7180, 1450, 110], [7760, 1950, 110], [7180, 2450, 110], [7500, 2900, 190],
			[4000, 3060, 760], [700, 2900, 190], [300, 2400, 120], [880, 1950, 110],
			[300, 1450, 110], [880, 1000, 120]],
	},
	{
		# three huge lobes visited in sequence — commit and swing
		"name": "Clover", "diff": "Hard", "len": 19411, "hw": 100.0, "laps": 2,
		"theme": {"out": Color("3dff8e"), "in": Color("ff5da2"), "road": Color("0f1a12")},
		"wp": [[3400, 2100, 200], [3000, 900, 280], [4000, 300, 300], [5000, 900, 280],
			[4600, 2100, 200], [5600, 2900, 200], [6800, 2900, 280], [7200, 3900, 300],
			[6300, 4600, 280], [5100, 4300, 200], [4400, 3300, 180], [3600, 3300, 180],
			[2900, 4300, 200], [1700, 4600, 280], [800, 3900, 300], [1200, 2900, 280],
			[2400, 2900, 200]],
	},
	{
		# one giant crescent: flat-out blade, two center peaks spiking deep inside
		"name": "Sickle", "diff": "Expert", "len": 19511, "hw": 95.0, "laps": 2,
		"theme": {"out": Color("d63a5e"), "in": Color("e8e0d0"), "road": Color("170e10")},
		"wp": [[886, 2662, 452], [1248, 1860, 452], [1802, 1174, 452], [2510, 650, 452],
			[3326, 322, 452], [4200, 210, 452], [5074, 322, 452], [5890, 650, 452],
			[6598, 1174, 452], [7152, 1860, 452], [7514, 2662, 452], [7455, 3465, 231],
			[6930, 2835, 210], [6090, 3412, 168], [5250, 1900, 150], [4410, 3360, 168],
			[3570, 1900, 150], [2730, 3308, 168], [1890, 2678, 189], [1050, 3465, 231]],
	},
	{
		# fast ring segments alternating with dense technical pockets
		"name": "Warren", "diff": "Expert", "len": 19116, "hw": 94.0, "laps": 2,
		"theme": {"out": Color("ffc93d"), "in": Color("b06cff"), "road": Color("17130d")},
		"wp": [[500, 600, 280], [2500, 350, 300], [3300, 900, 140], [4000, 500, 140],
			[4700, 950, 140], [6300, 500, 280], [7700, 1000, 260], [7600, 2300, 240],
			[6900, 2800, 150], [6300, 2300, 130], [5700, 2850, 150], [4400, 3500, 260],
			[2600, 3550, 260], [2000, 2900, 140], [1500, 3350, 130], [900, 2850, 150],
			[350, 1700, 260]],
	},
	{
		# the world tour: esses, peninsula hooks, carousel, chicane row
		"name": "Meridian", "diff": "Hard", "len": 20415, "hw": 99.0, "laps": 2,
		"theme": {"out": Color("35d6ff"), "in": Color("ff8a3d"), "road": Color("0e1519")},
		"wp": [[500, 500, 240], [1900, 350, 260], [2700, 800, 170], [3500, 450, 170],
			[4300, 850, 170], [5600, 400, 260], [7200, 500, 260], [7800, 1300, 240],
			[7000, 1900, 150], [7650, 2500, 150], [7100, 3300, 220], [6187, 2859, 320],
			[5903, 3280, 320], [5454, 3519, 320], [4946, 3519, 320], [4497, 3280, 320],
			[4213, 2859, 320], [3400, 3550, 220], [2700, 3000, 140], [2000, 3500, 140],
			[1300, 2950, 140], [400, 2400, 230], [300, 1200, 250]],
	},
]

static var selected_map: int = 0
static var difficulty: int = 4   # index 0..14 = difficulty level 1..15

# Plain numbers, no labels.
const DIFF_NAMES := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10",
	"11", "12", "13", "14", "15"]

# Game modes.
const QUICK := 0
const TIME_TRIAL := 1
const SEASON_RACE := 2
const SEASON_QUALI := 3
const QUICK_QUALI := 4
const MULTIPLAYER_SETUP := 5
const MULTIPLAYER := 6
const MULTIPLAYER_QUALI := 7
static var mode: int = QUICK
static var dl_ghost: Dictionary = {}
static var dl_ghost_who := ""           # whose lap that is

# =============================================================================
# DAILY CIRCUIT — one featured map per day, resetting at midnight EST
# (UTC-5, fixed) for everyone at once. The rotation is DETERMINISTIC from the
# day number, so every device worldwide agrees without a server: each cycle
# shuffles the full roster with the cycle number as seed (every map appears
# once per cycle, each cycle in a different order), and a cycle never OPENS
# with the map the previous one CLOSED on.
# =============================================================================

static func daily_day() -> int:
	return int(floor((Time.get_unix_time_from_system() - 5.0 * 3600.0) / 86400.0))

static func _daily_order_raw(cycle: int) -> Array:
	var n := MAPS.size()
	var order: Array = []
	for i in n:
		order.append(i)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("apex-daily-%d" % cycle)
	for i in range(n - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	return order

static func daily_order(cycle: int) -> Array:
	var order := _daily_order_raw(cycle)
	# No back-to-back repeat across the cycle seam. (The swap touches only
	# slots 0/1, so a cycle's LAST entry is stable for the next check.)
	if cycle > 0 and order.size() > 1:
		var prev := _daily_order_raw(cycle - 1)
		if int(order[0]) == int(prev[prev.size() - 1]):
			var tmp = order[0]
			order[0] = order[1]
			order[1] = tmp
	return order

static func daily_map() -> int:
	var n := MAPS.size()
	var day := daily_day()
	@warning_ignore("integer_division")
	var cycle := day / n
	return int(daily_order(cycle)[day % n])

static func daily_secs_left() -> int:
	var now := Time.get_unix_time_from_system() - 5.0 * 3600.0
	return int(ceil((floor(now / 86400.0) + 1.0) * 86400.0 - now))

# Best daily time already sent this session (server also guards, this just
# avoids spamming the function every improving lap).
static var _daily_sent: Dictionary = {}
static var _daily_pending: Dictionary = {}
static var _daily_inflight: Dictionary = {}

## Called on every completed player lap: if it's on TODAY's circuit and beats
## what we already sent, push it to the daily board.
static func maybe_submit_daily(map_nm: String, t: float, ship_idx: int = 0) -> void:
	if not Prefs.share_times:
		return
	if String(MAPS[daily_map()]["name"]) != map_nm or t <= 0.5:
		return
	var key := "%d|%s" % [daily_day(), map_nm]
	if _daily_sent.has(key) and float(_daily_sent[key]) <= t:
		return
	var pending: Dictionary = _daily_pending.get(key, {})
	if pending.is_empty() or t < float(pending.get("time", INF)):
		_daily_pending[key] = {
			"map": map_nm, "time": t, "day": daily_day(), "ship": ship_idx}
	var ml := Engine.get_main_loop()
	if ml and ml.root.has_node("Api"):
		ml.root.get_node("Api").note_daily_lap(map_nm, t, daily_day(), ship_idx)
		_drain_daily(key)

## A daily lap is considered sent only after the cloud function acknowledges
## it. Failed login/network attempts remain pending and are retried.
static func _drain_daily(key: String) -> void:
	if _daily_inflight.has(key) or not _daily_pending.has(key):
		return
	var ml := Engine.get_main_loop()
	if not ml or not ml.root.has_node("Api"):
		return
	_daily_inflight[key] = true
	while _daily_pending.has(key):
		var req: Dictionary = _daily_pending[key]
		var attempt_time := float(req["time"])
		var ok: bool = await ml.root.get_node("Api").upload_daily(
			String(req["map"]), attempt_time, int(req["day"]), int(req["ship"]))
		if not ok:
			break
		_daily_sent[key] = minf(float(_daily_sent.get(key, INF)), attempt_time)
		# A faster lap may have arrived while this request was in flight.
		if float((_daily_pending[key] as Dictionary).get("time", INF)) >= float(_daily_sent[key]):
			_daily_pending.erase(key)
	_daily_inflight.erase(key)

static func forget_pending_daily() -> void:
	_daily_pending.clear()
	_daily_sent.clear()

static func retry_pending_daily() -> void:
	for key in _daily_pending.keys():
		_drain_daily(String(key))


# --- Downloaded-ghost display names (filename -> label) -----------------------
# Raw ghost files are named <uid>_<map>.dat — unreadable. Labels are set
# automatically on download (from the leaderboard name) and editable in the
# ghost sheet.

const GHOST_NAMES_PATH := "user://ghost_names.dat"
static var _ghost_names: Dictionary = {}
static var _ghost_names_loaded := false

static func _ghost_names_load() -> void:
	if _ghost_names_loaded:
		return
	_ghost_names_loaded = true
	if FileAccess.file_exists(GHOST_NAMES_PATH):
		var f := FileAccess.open(GHOST_NAMES_PATH, FileAccess.READ)
		if f:
			var d = f.get_var()
			if d is Dictionary:
				_ghost_names = d

static func ghost_label(file_name: String) -> String:
	_ghost_names_load()
	if _ghost_names.has(file_name):
		return String(_ghost_names[file_name])
	# Fallback: the chunk before the map suffix (usually a uid — ugly, which
	# is why labels exist).
	return file_name.get_basename().substr(0, 10)

static func set_ghost_label(file_name: String, label: String) -> void:
	_ghost_names_load()
	_ghost_names[file_name] = label.strip_edges().substr(0, 18)
	var f := FileAccess.open(GHOST_NAMES_PATH, FileAccess.WRITE)
	if f:
		f.store_var(_ghost_names)


## TRUE only when the CURRENT session is a LAN multiplayer one. Never gate
## solo logic on multiplayer.has_multiplayer_peer() alone: the ENet peer can
## outlive a lobby (host backs out, race ends), and a stale peer made solo
## sessions take multiplayer code paths — ships defaulting to VECTOR in time
## trials was exactly this.
static func is_mp_session() -> bool:
	return mode in [MULTIPLAYER, MULTIPLAYER_QUALI]

# --- Playable characters (ship classes) --------------------------------------
# Every racer — you AND the AI — drives one of these. What varies: cruise speed,
# boost ceiling, how fast boost builds while gripping, how fast it bleeds once
# off the wall, the size of the green grip window (some ships are never fully
# green), how fast the green drains against a wall, and how fast it refills.
# Balance rule: rough parity in potential pace — the fast ones are harder to
# drive (smaller windows, faster decay), the easy ones have a lower ceiling.
const CHARACTERS := [
	{
		"name": "VECTOR", "tag": "The all-rounder", "hard": 2,
		"color": Color(0.40, 0.85, 1.00),
		"base": 430.0, "bmax": 430.0, "gain": 320.0, "decay": 60.0,
		"gmax": 1.00, "drain": 0.50, "refill": 0.70,
	},
	{
		"name": "ANCHOR", "tag": "Grips forever, forgiving", "hard": 1,
		"color": Color(0.45, 1.00, 0.55),
		"base": 420.0, "bmax": 410.0, "gain": 300.0, "decay": 45.0,
		"gmax": 1.00, "drain": 0.34, "refill": 0.95,
	},
	{
		"name": "CRUISER", "tag": "Quick to gain, slow to fade", "hard": 2,
		"color": Color(1.00, 0.84, 0.25),
		"base": 485.0, "bmax": 330.0, "gain": 430.0, "decay": 18.0,
		"gmax": 0.88, "drain": 0.42, "refill": 0.72,
	},
	{
		"name": "PULSE", "tag": "Grip-release rhythm", "hard": 4,
		"color": Color(0.75, 0.50, 1.00),
		"base": 435.0, "bmax": 460.0, "gain": 500.0, "decay": 95.0,
		"gmax": 0.85, "drain": 0.52, "refill": 0.90,
	},
	{
		"name": "RAZOR", "tag": "Tiny window, huge burst", "hard": 5,
		"color": Color(1.00, 0.35, 0.45),
		"base": 425.0, "bmax": 480.0, "gain": 620.0, "decay": 90.0,
		"gmax": 0.68, "drain": 0.45, "refill": 1.05,
	},
	{
		"name": "TITAN", "tag": "Slow to wake, huge top end", "hard": 3,
		"color": Color(0.55, 0.75, 1.00),
		"base": 415.0, "bmax": 460.0, "gain": 230.0, "decay": 45.0,
		"gmax": 1.00, "drain": 0.40, "refill": 0.60,
	},
	{
		"name": "WISP", "tag": "Featherlight flicker, lingering charge", "hard": 4,
		"color": Color(0.70, 1.00, 0.85),
		"base": 410.0, "bmax": 470.0, "gain": 560.0, "decay": 42.0,
		"gmax": 0.72, "drain": 0.55, "refill": 1.15,
	},
]
static var character: int = 0   # the player's chosen ship (persisted by Prefs)

# --- Wall contact: the ONE rule, shared by the player, the AI and the quali sim.
# A ship is a circle, so it touches a wall exactly opposite the wall's normal.
# Don't measure from KinematicCollision2D.get_position() instead: that point is
# where the touch BEGAN, and by the time it's read the ship has slid 10-16 px
# past it, so a clean side contact looks up to ~45 deg too far back and crashes
# on a gauge that is still green.

## Where the ship touches a wall, as an angle from its nose (+-PI/2 = its sides).
static func contact_angle(wall_normal: Vector2, heading: float) -> float:
	return wrapf((-wall_normal).angle() - heading, -PI, PI)

## Green (grip) or red (crash)? The green arc reaches grip x 90 deg around each side.
static func contact_is_green(angle: float, grip: float) -> bool:
	return grip > 0.0 and absf(absf(angle) - PI * 0.5) <= grip * (PI * 0.5)

const KMH := 0.36   # px/s -> km/h, same factor the HUD speedo uses

static func kmh(px_per_s: float) -> int:
	return int(round(px_per_s * KMH))

static func char_stats(i: int) -> Dictionary:
	return CHARACTERS[clampi(i, 0, CHARACTERS.size() - 1)]

## Human-readable spec sheet for a class, real units.
## top: flat-out with full boost · cruise: no boost · charge: boost build rate
## fade: boost bleed off-wall · window: usable grip time from full · refill time.
static func char_numbers(i: int) -> Dictionary:
	var ch := char_stats(i)
	return {
		"top": kmh(float(ch["base"]) + float(ch["bmax"])),
		"cruise": kmh(float(ch["base"])),
		"charge": kmh(float(ch["gain"])),
		"fade": kmh(float(ch["decay"])),
		"window": float(ch["gmax"]) / maxf(float(ch["drain"]), 0.01),
		"refill": float(ch["gmax"]) / maxf(float(ch["refill"]), 0.01),
	}

## Each class has its own cockpit glyph so ships are readable at a glance:
## VECTOR chevron · ANCHOR ring · CRUISER speed dashes · PULSE heartbeat ·
## RAZOR crossed blades. Drawn centered on the canvas origin, sized by `r`.
static func draw_class_icon(ci: CanvasItem, char_idx: int, r: float, col: Color) -> void:
	match clampi(char_idx, 0, CHARACTERS.size() - 1):
		1:   # ANCHOR — ring: holds on
			ci.draw_arc(Vector2.ZERO, r * 0.60, 0.0, TAU, 24, col, r * 0.34, true)
		5:   # TITAN — solid block: mass
			ci.draw_rect(Rect2(-r * 0.62, -r * 0.62, r * 1.24, r * 1.24), col)
		6:   # WISP — fading trail of three dots
			ci.draw_circle(Vector2(r * 0.55, 0), r * 0.34, col)
			ci.draw_circle(Vector2(-r * 0.10, 0), r * 0.24,
				Color(col.r, col.g, col.b, col.a * 0.7))
			ci.draw_circle(Vector2(-r * 0.60, 0), r * 0.16,
				Color(col.r, col.g, col.b, col.a * 0.45))
		2:   # CRUISER — twin speed dashes
			ci.draw_rect(Rect2(-r * 0.85, -r * 0.52, r * 1.7, r * 0.32), col)
			ci.draw_rect(Rect2(-r * 0.85, r * 0.20, r * 1.7, r * 0.32), col)
		3:   # PULSE — heartbeat zigzag
			ci.draw_polyline(PackedVector2Array([
				Vector2(-r, 0), Vector2(-r * 0.42, 0), Vector2(-r * 0.14, -r * 0.62),
				Vector2(r * 0.14, r * 0.62), Vector2(r * 0.42, 0), Vector2(r, 0),
			]), col, r * 0.26)
		4:   # RAZOR — crossed blades
			ci.draw_line(Vector2(-r * 0.7, -r * 0.7), Vector2(r * 0.7, r * 0.7), col, r * 0.3)
			ci.draw_line(Vector2(-r * 0.7, r * 0.7), Vector2(r * 0.7, -r * 0.7), col, r * 0.3)
		_:   # VECTOR — the classic forward chevron
			ci.draw_colored_polygon(PackedVector2Array([
				Vector2(r, 0), Vector2(-r * 0.55, r * 0.55),
				Vector2(-r * 0.22, 0), Vector2(-r * 0.55, -r * 0.55),
			]), col)

static func driver_char_index(id: int) -> int:
	if id < race_chars.size():
		return int(race_chars[id])
	return character if id == 0 else 0

## One-character class mark for TEXT surfaces (standings boards, record
## lines, toasts) where the drawn cockpit glyph can't go. Mirrors the icon
## language: chevron, ring, dashes, wave, blades, block, wisp.
const CLASS_GLYPHS := ["▲", "●", "≡", "≈", "×", "■", "○"]

static func class_glyph(i: int) -> String:
	if i < 0 or i >= CLASS_GLYPHS.size():
		return ""
	return CLASS_GLYPHS[i]

## "Vex ×" — a racer's name with their ship mark, for text rows.
static func driver_tag(id: int) -> String:
	return "%s %s" % [driver_name(id), class_glyph(driver_char_index(id))]

# The AI roster (driver id 1..7; id 0 is the player "YOU"). Like a real field
# the spread is noticeable but tight — skill 0.90..1.00 plus day-to-day form.
# aggr = how deep they run the grip gauge · cons = consistency (fewer mistakes).
const DRIVERS := [
	{"name": "Vex",  "color": Color("ff5a4f"), "skill": 1.00, "aggr": 0.80, "cons": 0.85},
	{"name": "Nox",  "color": Color("ff9a3d"), "skill": 0.98, "aggr": 0.95, "cons": 0.55},
	{"name": "Kit",  "color": Color("ffd93b"), "skill": 0.97, "aggr": 0.60, "cons": 0.90},
	{"name": "Rhea", "color": Color("7ddc6a"), "skill": 0.95, "aggr": 0.75, "cons": 0.70},
	{"name": "Zane", "color": Color("59b8ff"), "skill": 0.94, "aggr": 0.50, "cons": 0.95},
	{"name": "Iris", "color": Color("b088ff"), "skill": 0.92, "aggr": 0.85, "cons": 0.60},
	{"name": "Bolt", "color": Color("ff8fc4"), "skill": 0.90, "aggr": 0.65, "cons": 0.75},
]
const FIELD := 8   # player + 7 AI
const POINTS := [15, 11, 8, 6, 4, 3, 2, 1]   # championship points for positions 1..8

# --- Event configuration (quick race / time trial) ----------------------------
static var cfg_laps: int = 0        # 0 = use the map's default lap count
static var cfg_quali_laps: int = 0  # legacy lap-based quali (unused by time quali)
static var cfg_quali_time: float = 0.0  # QUICK quali session length, seconds (0 = off)
static var session_only := false    # qualifying as a mode of its own: no race after it
static var cfg_alt_laps: int = 0    # time trial: auto-rotate ship every N laps (0 = off)
static var tt_return_season := false  # this time trial is season PRACTICE: exit back to the hub

# Time-based qualifying: a fixed-length live session where everyone hotlaps and
# the grid is set by best lap. Presets in seconds; custom runs 60..600 in 15s
# steps. 0 = no qualifying (straight to the race).
const QUALI_PRESETS := [0, 60, 90, 120]         # Off · 1:00 · 1:30 · 2:00
const QUALI_CUSTOM_MIN := 60
const QUALI_CUSTOM_MAX := 600
const QUALI_CUSTOM_STEP := 15

## Active qualifying length for the current mode (seconds), 0 = off.
static func quali_seconds() -> float:
	if mode == SEASON_QUALI or mode == SEASON_RACE:
		return float(season.get("quali_time", 0.0))
	if mode == MULTIPLAYER_QUALI:
		# FIXED duration for LAN quali: cfg_quali_time is solo leftover state
		# and differs per peer — one peer's 0 would run a lap-based "quali"
		# while the host runs a timed one. Same constant everywhere = same
		# session everywhere.
		return 90.0
	return cfg_quali_time

## True when the pending event includes a (time-based) qualifying session.
static func has_quali() -> bool:
	return quali_seconds() > 0.0

static func fmt_quali(secs: float) -> String:
	if secs <= 0.0:
		return "Off"
	@warning_ignore("integer_division")
	var m := int(secs) / 60
	var s := int(secs) % 60
	return "%d:%02d" % [m, s]
static var quick_grid: Array = []   # driver ids in grid order after a quick quali
static var race_chars: Array = []   # per-driver-id character index for this event
static var race_forms: Dictionary = {}   # driver_id -> this event's pace form (~0.94..1.06)
static var race_seed: int = 0            # seeds the quali sim (deterministic per event)

## Assign ships for an event: the player keeps their pick, each AI draws at
## random (seasons instead pass their season-long assignment through this).
static func roll_race_chars() -> void:
	race_chars = [character]
	for i in DRIVERS.size():
		race_chars.append(randi() % CHARACTERS.size())
	roll_event_forms()

## Roll each AI's form for ONE event. Built from a season-long baseline (so form
## is coherent across a season) times a small per-event wobble. The SAME value
## seeds both qualifying pace and race pace, so the grid predicts the race —
## a good day means a strong grid slot AND a strong race — with only mild
## scatter, enough for the occasional organic upset but never pole-to-last.
static func roll_event_forms(base: Array = []) -> void:
	race_forms = {}
	race_seed = randi()
	for i in DRIVERS.size():
		var did := i + 1
		var season_base: float = float(base[did]) if did < base.size() else 1.0
		race_forms[did] = clampf(season_base * (1.0 + randfn(0.0, 0.02)), 0.94, 1.06)

static func driver_char(id: int) -> Dictionary:
	if id < race_chars.size():
		return char_stats(int(race_chars[id]))
	return char_stats(character if id == 0 else 0)

static func driver_name(id: int) -> String:
	return "YOU" if id == 0 else String(DRIVERS[id - 1]["name"])

static func driver_color(id: int) -> Color:
	return Color("f7ead2") if id == 0 else DRIVERS[id - 1]["color"]

static func driver_color_by_name(nm: String) -> Color:
	if nm == "YOU":
		return Color(0.30, 1.0, 0.5)
	for d in DRIVERS:
		if String(d["name"]) == nm:
			return d["color"]
	return Color(0.86, 0.89, 0.95)

# --- Career cups (v1.9) --------------------------------------------------------
# A six-cup single-player ladder, rookie to apex. Each cup is a short
# championship at a fixed difficulty; your OVERALL finish earns the medal
# (P1 gold · P2 silver · P3 bronze) and any medal opens the next cup.
# TITAN and WISP are career rewards. Medals persist (Prefs.cup_medals);
# an in-progress cup lives for the app session.
const CUPS := [
	{"name": "IGNITION CUP", "lvl": 2, "races": [0, 1],
		"tag": "Two easy circuits. Learn the walls."},
	{"name": "VECTOR TROPHY", "lvl": 4, "races": [0, 2, 3],
		"tag": "The medium tier arrives."},
	{"name": "TALON SERIES", "lvl": 6, "races": [4, 6, 5],
		"tag": "Hard tier. Grip discipline required.", "reward_ship": 5},
	{"name": "MIRAGE MASTERS", "lvl": 8, "races": [7, 9, 8],
		"tag": "Expert circuits, expert field."},
	{"name": "OVERDRIVE OPEN", "lvl": 11, "races": [2, 5, 6, 9],
		"tag": "No assists — the field at its very best.", "reward_ship": 6},
	{"name": "APEX GRAND PRIX", "lvl": 13, "races": [3, 4, 5, 7, 8, 9],
		"tag": "The full gauntlet, every race on the calendar."},
]

static var cup_active: int = -1   # cup index, -1 = none running
static var in_cup := false          # this race belongs to the running cup (a quick race never does)
static var cup_race: int = 0      # next race within the cup
static var cup_points: Array = []

static func cup_start(ci: int) -> void:
	cup_active = ci
	cup_race = 0
	cup_points = []
	for i in FIELD:
		cup_points.append(0)
	difficulty = clampi(int(CUPS[ci]["lvl"]) - 1, 0, DIFF_NAMES.size() - 1)

static func cup_award(order_ids: Array) -> void:
	if cup_active < 0:
		return
	for pos in order_ids.size():
		if pos < POINTS.size():
			cup_points[order_ids[pos]] += POINTS[pos]
	cup_race += 1

static func cup_done() -> bool:
	return cup_active >= 0 and cup_race >= (CUPS[cup_active]["races"] as Array).size()

static func cup_standings() -> Array:
	var arr: Array = []
	for id in FIELD:
		arr.append({"id": id, "pts": int(cup_points[id])})
	arr.sort_custom(func(a, b): return a["pts"] > b["pts"])
	return arr

## Medal for an overall finishing place: 3 gold · 2 silver · 1 bronze · 0 none.
static func cup_medal_for_place(place: int) -> int:
	return maxi(0, 4 - place)

static func cup_unlocked(ci: int) -> bool:
	return ci <= 0 or Prefs.cup_medal(ci - 1) > 0

## Ships are career rewards where a cup names them; everything else is open.
static func ship_unlocked(i: int) -> bool:
	for c in CUPS.size():
		if int((CUPS[c] as Dictionary).get("reward_ship", -1)) == i:
			return Prefs.cup_medal(c) > 0
	return true

## Next unlocked ship after `from` (wraps; the player always owns VECTOR).
static func next_unlocked_ship(from: int) -> int:
	for k in range(1, CHARACTERS.size() + 1):
		var i := (from + k) % CHARACTERS.size()
		if ship_unlocked(i):
			return i
	return 0

## "TALON SERIES medal" — where a locked ship comes from.
## The cup that opens this ship, -1 when it is open from the start.
static func ship_cup(i: int) -> int:
	for c in CUPS.size():
		if int((CUPS[c] as Dictionary).get("reward_ship", -1)) == i:
			return c
	return -1


static func ship_unlock_hint(i: int) -> String:
	for c in CUPS.size():
		if int((CUPS[c] as Dictionary).get("reward_ship", -1)) == i:
			return String(CUPS[c]["name"]) + " medal"
	return ""


# --- Seasons --------------------------------------------------------------------
# Up to three at once, each in its own place, each of its own kind:
#   race    qualifying if you like, then a race; the finish gives the points
#   arcade  an arcade race with power-ups; the finish gives the points
#   quali   one timed session; the order of best laps gives the points
# `season` is the one being looked at or driven: the same dictionary as the one
# in its place, so writing to it is writing there.
# stage 0 = next up is qualifying (or the race itself when quali is off)
# stage 1 = grid is set, race pending (the hub shows the starting grid)
const SEASONS := 3
static var seasons: Array = [{}, {}, {}]
static var season_slot := 0
static var season: Dictionary = {}
static var career_seasons: Array = []        # finished ones, oldest first
static var level_before := -1                # your own level while a season borrows `difficulty`
static var arcade_for := 0                   # arcade race: 0 on its own, 1 a season round, 2 season practice

const SEASON_PATH := "user://season.dat"

## `level` counts from 0: a difficulty for race and quali, an arcade level for arcade.
static func season_new(rounds: Array, quali_time_s: float, len_scale: float, prev_forms: Array = [],
		kind := "race", level := difficulty, ship := character) -> void:
	var pts: Array = []
	for i in FIELD:
		pts.append(0)
	var chars: Array = [ship]
	var forms: Array = [1.0]                 # index by driver id; id 0 = you (unused)
	for i in DRIVERS.size():
		chars.append(randi() % CHARACTERS.size())
		if prev_forms.size() == DRIVERS.size() + 1:
			forms.append(prev_forms[i + 1] + randfn(0.0, 0.01))
		else:
			forms.append(1.0 + randfn(0.0, 0.02))   # each driver's season-long form tendency
	season = {
		"kind": kind,
		"round": 0, "stage": 0,
		"rounds": rounds, "points": pts, "grid": [],
		"results": [],                       # one entry per completed round
		"quali_time": quali_time_s,          # time-based quali length, seconds (0 = off)
		"quali_laps": 0,                     # legacy (kept for older save compatibility)
		"len_scale": len_scale,              # sprint 0.6 · standard 1.0 · endurance 1.7
		"difficulty": level,
		"ai_chars": chars,                   # ships are fixed for the whole season, yours first
		"form": forms,                       # season-long per-driver form baselines
		"champ_counted": false,
	}
	seasons[season_slot] = season
	season_save()

## Look at one of the three places.
static func season_open(slot: int) -> void:
	season_slot = clampi(slot, 0, SEASONS - 1)
	season = seasons[season_slot]

static func season_kind(s: Dictionary = season) -> String:
	return String(s.get("kind", "race"))

static func season_place(s: Dictionary = season) -> int:
	var st := season_standings(s)
	for i in st.size():
		if int(st[i]["id"]) == 0:
			return i + 1
	return 1

## The rivals' form for this round. Kept with the season, so qualifying and its
## race share it whatever you drive in between.
static func season_forms() -> void:
	var e: Dictionary = season.get("event", {})
	if int(e.get("round", -1)) == int(season["round"]):
		race_forms = (e["forms"] as Dictionary).duplicate()
		race_seed = int(e["seed"])
		return
	roll_event_forms(season.get("form", []))
	season["event"] = {"round": int(season["round"]), "forms": race_forms.duplicate(), "seed": race_seed}

## A season sets `difficulty` for its races only; your own level comes back after.
static func borrow_level(level: int) -> void:
	if level_before < 0:
		level_before = difficulty
	difficulty = level

static func level_back() -> void:
	if level_before >= 0:
		difficulty = level_before
	level_before = -1

static func season_exists() -> bool:
	return season.has("rounds")

static func season_done() -> bool:
	return season_exists() and int(season["round"]) >= (season["rounds"] as Array).size()

static func season_in_progress() -> bool:
	return season_exists() and not season_done()

static func season_map() -> Dictionary:
	var rounds: Array = season["rounds"]
	return MAPS[int(rounds[clampi(int(season["round"]), 0, rounds.size() - 1)])]

static func season_race_laps() -> int:
	return maxi(2, int(round(race_laps(season_map()) * float(season["len_scale"]))))

## Points for each place of a finished round. In a qualifying season nobody
## scores without a lap.
static func round_points(e: Dictionary) -> Array:
	var times: Array = e.get("times", [])
	var out: Array = []
	for k in (e["order"] as Array).size():
		out.append(POINTS[k] if k < POINTS.size() and (times.is_empty() or float(times[k]) < INF) else 0)
	return out

## Record a finished round: points, the archived result, the next round, and
## the title if that was the last one. `more` adds what a kind keeps besides.
static func season_award(order: Array, fast_id: int, fast_lap: float, more: Dictionary = {}) -> void:
	var e := {
		"map": (season["rounds"] as Array)[int(season["round"])],
		"order": order.duplicate(),
		"fast_id": fast_id,
		"fast_lap": fast_lap,
		"player_pos": order.find(0) + 1,
		# Archive the qualifying result so the season data hub can show grid vs
		# finish, poles and quali trends per round (empty when quali was off).
		"grid": (season.get("grid", []) as Array).duplicate(),
		"grid_times": (season.get("grid_times", []) as Array).duplicate(),
	}
	e.merge(more)
	var pts := round_points(e)
	for pos in order.size():
		season["points"][order[pos]] += pts[pos]
	(season["results"] as Array).append(e)
	season["round"] = int(season["round"]) + 1
	season["stage"] = 0
	season["grid"] = []
	season["grid_times"] = []
	# Drift each driver's season-long form a touch, so form ebbs and flows across
	# the calendar (a driver on a hot streak stays strong for a while) but always
	# reverts toward the mean rather than running away.
	if season.has("form"):
		var f: Array = season["form"]
		for i in range(1, f.size()):
			f[i] = clampf(float(f[i]) * 0.85 + 1.0 * 0.15 + randfn(0.0, 0.012), 0.93, 1.07)
	if season_done() and not bool(season.get("champ_counted", false)):
		season["champ_counted"] = true
		if season_place() == 1:
			Prefs.record_championship()
	season_save()

## The table. Level on points: more wins first, then more seconds, and so on.
static func season_standings(s: Dictionary = season) -> Array:
	var places: Dictionary = {}
	for id in FIELD:
		places[id] = []
		places[id].resize(FIELD)
		places[id].fill(0)
	for r in (s.get("results", []) as Array):
		for k in (r["order"] as Array).size():
			places[int(r["order"][k])][k] += 1
	var arr: Array = []
	for id in FIELD:
		arr.append({"id": id, "pts": int(s["points"][id])})
	arr.sort_custom(func(a, b):
		if a["pts"] != b["pts"]:
			return a["pts"] > b["pts"]
		if places[a["id"]] != places[b["id"]]:
			return places[a["id"]] > places[b["id"]]
		return a["id"] < b["id"])
	return arr

## Per-driver season aggregates from the archived results: wins, podiums, poles
## and fastest laps. Returns a Dictionary keyed by driver id.
static func season_agg(s: Dictionary = season) -> Dictionary:
	var out: Dictionary = {}
	for id in FIELD:
		out[id] = {"wins": 0, "podiums": 0, "poles": 0, "fl": 0}
	for r in (s.get("results", []) as Array):
		var order: Array = r["order"]
		for pos in order.size():
			var did: int = int(order[pos])
			if pos == 0:
				out[did]["wins"] += 1
			if pos < 3:
				out[did]["podiums"] += 1
		var grid: Array = r.get("grid", [])
		if not grid.is_empty():
			out[int(grid[0])]["poles"] += 1
		var fid: int = int(r.get("fast_id", -1))
		if out.has(fid):
			out[fid]["fl"] += 1
	return out

## Written beside the old file and then swapped in, so a phone that dies halfway
## never loses three seasons at once.
static func season_save() -> void:
	var f := FileAccess.open(SEASON_PATH + ".new", FileAccess.WRITE)
	if f:
		f.store_var({"v": 4, "seasons": seasons, "career_seasons": career_seasons})
		f.close()
		DirAccess.rename_absolute(SEASON_PATH + ".new", SEASON_PATH)

## Read the saved seasons. A save from before there were three opens as the
## first of them.
static func season_load() -> void:
	seasons = [{}, {}, {}]
	career_seasons = []
	season_open(0)
	if not FileAccess.file_exists(SEASON_PATH):
		return
	var f := FileAccess.open(SEASON_PATH, FileAccess.READ)
	if not f:
		return
	var d = f.get_var()
	f.close()
	if not d is Dictionary:
		return
	if d.get("career_seasons") is Array:
		career_seasons = d["career_seasons"]
	var from: Array = d["seasons"] if d.get("seasons") is Array else ([d.get("season")] if int(d.get("v", 0)) >= 2 else [])
	for i in mini(from.size(), SEASONS):
		if from[i] is Dictionary and (from[i] as Dictionary).has("rounds"):
			seasons[i] = from[i]
			if not seasons[i].has("difficulty"):
				seasons[i]["difficulty"] = int(d.get("difficulty", difficulty))
	season_open(0)

## Empty the open season's place. A finished one goes to your past seasons.
static func season_clear() -> void:
	if season_done():
		career_seasons.append(season)
	seasons[season_slot] = {}
	season_open(season_slot)
	season_save()

## Settings, erase everything.
static func season_erase() -> void:
	seasons = [{}, {}, {}]
	career_seasons = []
	season_open(0)
	level_back()
	for p in [SEASON_PATH, SEASON_PATH + ".new"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)

## Classification of the last simulated qualifying session, pole first:
## [{id, time, zones: [4], laps: Array}]. The player's row carries their REAL
## driven time; AI rows come from ai/quali_sim.gd — the same driver model,
## ship, event form, difficulty and assist they will race with, so the grid
## genuinely predicts the race.
static var last_quali: Array = []

## Grid from a qualifying session: the player's real best lap vs each AI's
## SIMULATED session (real decision model, corridor physics). Returns driver
## ids, pole first, and fills `last_quali` for the classification screen.
static func build_grid(player_best_lap: float, chars: Array,
		quali_laps_n: int = 2, player_zones: Array = []) -> Array:
	if race_forms.is_empty():
		roll_event_forms()
	var rows: Array = QualiSim.run(current_map(), chars,
		maxi(1, quali_laps_n), race_seed)
	var entries: Array = []
	var pz := player_zones.duplicate()
	while pz.size() < 4:
		pz.append(INF)
	entries.append({"id": 0, "time": player_best_lap, "zones": pz, "laps": []})
	for i in rows.size():
		var r: Dictionary = rows[i]
		entries.append({"id": i + 1, "time": float(r["time"]),
			"zones": r["zones"], "laps": r["laps"]})
	entries.sort_custom(func(a, b): return float(a["time"]) < float(b["time"]))
	last_quali = entries
	var g: Array = []
	for e in entries:
		g.append(e["id"])
	return g

## Grid without qualifying: championship order (round 1: shuffled), like a
## sprint-race grid.
static func standings_grid() -> Array:
	var ids: Array = []
	if season_exists() and int(season["round"]) > 0:
		for e in season_standings():
			ids.append(e["id"])
	else:
		for i in FIELD:
			ids.append(i)
		ids.shuffle()
	return ids


## v2.0: the roster splits into SHORT classics (~8-14k) and LONG tours
## (~17-24k, 2 laps). Selector tabs and season pools build on these.
static func map_is_long(i: int) -> bool:
	return float(MAPS[clampi(i, 0, MAPS.size() - 1)]["len"]) >= 16000.0

## Map indices for a pool: 0 = all · 1 = short · 2 = long.
static func map_pool(kind: int) -> Array:
	var out: Array = []
	for i in MAPS.size():
		if kind == 0 or (kind == 1 and not map_is_long(i)) \
				or (kind == 2 and map_is_long(i)):
			out.append(i)
	return out

## Is this map excluded from random draws? (Manual selection ignores this.)
static func map_disabled(i: int) -> bool:
	return Prefs.maps_disabled.has(String(MAPS[clampi(i, 0, MAPS.size() - 1)]["name"]))

## Toggle a map's random-draw eligibility, but never let the pool empty out.
static func toggle_map_disabled(i: int) -> void:
	var nm := String(MAPS[clampi(i, 0, MAPS.size() - 1)]["name"])
	if Prefs.maps_disabled.has(nm):
		Prefs.maps_disabled.erase(nm)
	elif enabled_count() > 1:
		Prefs.maps_disabled.append(nm)
	Prefs.save_prefs()

static func enabled_count() -> int:
	var c := 0
	for i in MAPS.size():
		if not map_disabled(i):
			c += 1
	return c

## A pool with disabled maps removed. Falls back to the full pool if excluding
## would leave it empty (so a random season can always be built).
static func enabled_pool(kind: int) -> Array:
	var pool: Array = map_pool(kind)
	var out: Array = []
	for i in pool:
		if not map_disabled(int(i)):
			out.append(i)
	return out if not out.is_empty() else pool

## A random map index that respects the disabled set (for the featured circuit).
static func random_enabled_map() -> int:
	var e := enabled_pool(0)
	return int(e[randi() % e.size()]) if not e.is_empty() else randi() % MAPS.size()


static func current_map() -> Dictionary:
	return MAPS[clampi(selected_map, 0, MAPS.size() - 1)]

## Race distance for a map: shorter circuits run more laps.
static func race_laps(m: Dictionary) -> int:
	return int(m.get("laps", 4))

## Difficulty shapes the AI's DRIVING, not its speed: quality scales how well
## the pilot uses the grip mechanic and the racing line; mistake is the base
## error rate per second; pace is a low-level handicap that reaches (and is
## capped at) 1.0. No level ever gets a speed assist.
## Levels 11-15 drive the machine-optimized racing PLANS (ai/race_plans.gd
## and ai/race_lines.gd): the fastest line + wall-press schedule found for each
## map x ship under the real physics. Each plan carries its own per-level
## cruise pace (solved ahead of time) so L11..L15 land
## 20/40/60/80/100% of the way from the rule-based L10 lap to the plan's best,
## on every track. PLAN_PACE is only the fallback for an uncalibrated plan.
## Plans that don't beat the rule-based pilot by 0.5% aren't shipped; those
## combos drive rule-based at every level.
const PLAN_FIRST := 10                                    # difficulty index of level 11
const PLAN_PACE := [0.985, 0.989, 0.993, 0.997, 1.000]   # levels 11..15

static func diff_scale(lvl_idx: int = -1) -> Dictionary:
	if lvl_idx < 0:
		lvl_idx = difficulty
	lvl_idx = clampi(lvl_idx, 0, DIFF_NAMES.size() - 1)
	# v1.8: the whole ladder sits two steps higher (lvl + 2) — L10 drives
	# like the old L12 (the legal ceiling), L1 like the old L3.
	var lvl := lvl_idx + 2
	var k := lvl_idx - PLAN_FIRST
	return {
		"quality": 0.50 + 0.12 * lvl,
		"pace": minf(1.0, 0.90 + 0.025 * lvl),
		"mistake": maxf(0.0, 0.085 - 0.0095 * lvl),
		"plan": k >= 0,
		"plan_k": clampi(k, 0, PLAN_PACE.size() - 1),
		"plan_pace": float(PLAN_PACE[clampi(k, 0, PLAN_PACE.size() - 1)]) if k >= 0 else 1.0,
	}

## Plan-mode cruise for one driver: this map x ship's calibrated pace for the
## level (RacePlans.pace_for — each level an equal step from the rule-based
## L10 lap to the plan's best), falling back to the generic PLAN_PACE for an
## uncalibrated plan; then shaded by the driver's roster skill (Vex 1.00 at
## full, Bolt 0.90 1% off) so the field still spreads. Always <= 1.0.
static func plan_pace(ds: Dictionary, drv: Dictionary, map_name: String, ship: String) -> float:
	var base := RaceLines.pace_for(map_name, ship, int(ds.get("plan_k", 0)))
	if base <= 0.0:
		base = RacePlans.pace_for(map_name, ship, int(ds.get("plan_k", 0)))
	if base <= 0.0:
		base = float(ds["plan_pace"])
	return minf(1.0, base * (1.0 - 0.10 * (1.0 - float(drv["skill"]))))

## Per-class AI compensation (indexed by character), applied to the pilot's
## effective SKILL — never its speed. Harder ships demand more driver quality,
## so the AI in a RAZOR/PULSE is a proportionally better driver.
const AI_COMP := [1.030, 1.015, 1.000, 1.100, 1.060, 1.040, 1.080]

static func ai_comp(i: int) -> float:
	return AI_COMP[clampi(i, 0, AI_COMP.size() - 1)]

## HONEST SPEED POLICY. Every level is LEGAL: the AI's speed comes
## from decision quality alone — the racing-line string, wall-rail cornering,
## boost extraction and crash discipline — and no multiplier it sees ever
## exceeds 1.0. (Earlier builds gave levels 11-15 a corner-weighted "OVERDRIVE"
## speed assist of up to +30%; it was removed because being out-dragged by a
## ship that can't legally go that fast just isn't fun.)

## Per-race form SWING by class: the harder ships (RAZOR "tiny window, huge
## burst", PULSE) are compensated up to the same AVERAGE pace, but their results
## should spread more — brilliant one race, a scrappy lockout the next — so they
## win AND lose more often instead of sitting mid-pack. Scaled off the class's
## "hard" rating; ~1.0 = calm (ANCHOR), higher = swingier (RAZOR).
static func form_swing(i: int) -> float:
	var ch := char_stats(i)
	return 1.0 + 0.15 * maxf(0.0, float(ch.get("hard", 1)) - 1.0)


# --- Track generator: rounded-corner polygon from waypoints ------------------

static func gen_centerline(wp: Array) -> PackedVector2Array:
	var n := wp.size()
	var pos: Array = []
	var rad: Array = []
	for w in wp:
		pos.append(Vector2(w[0], w[1]))
		rad.append(float(w[2]))

	# Per-corner fillet: tangent points, arc center and effective radius.
	var t_in: Array = []
	var t_out: Array = []
	var centers: Array = []
	var reff: Array = []
	for i in n:
		var p: Vector2 = pos[i]
		var prev: Vector2 = pos[(i - 1 + n) % n]
		var nxt: Vector2 = pos[(i + 1) % n]
		var d1 := (prev - p).normalized()
		var d2 := (nxt - p).normalized()
		var half := acos(clampf(d1.dot(d2), -1.0, 1.0)) * 0.5
		if half < 0.001:
			half = 0.001
		var tan_len: float = rad[i] / tan(half)
		tan_len = min(tan_len, min(p.distance_to(prev), p.distance_to(nxt)) * 0.48)
		var r_eff := tan_len * tan(half)
		t_in.append(p + d1 * tan_len)
		t_out.append(p + d2 * tan_len)
		centers.append(p + (d1 + d2).normalized() * (r_eff / sin(half)))
		reff.append(r_eff)

	var pts := PackedVector2Array()
	var straight_step := 26.0
	for i in n:
		# Straight from this corner's exit to the next corner's entry.
		var a: Vector2 = t_out[i]
		var b: Vector2 = t_in[(i + 1) % n]
		var steps: int = max(1, int(a.distance_to(b) / straight_step))
		for s in steps:
			pts.append(a.lerp(b, float(s) / float(steps)))
		# Arc of the next corner.
		var ci := (i + 1) % n
		var ctr: Vector2 = centers[ci]
		var pin: Vector2 = t_in[ci]
		var pout: Vector2 = t_out[ci]
		var ang1 := (pin - ctr).angle()
		var ang2 := (pout - ctr).angle()
		var d := ang2 - ang1
		while d > PI:
			d -= TAU
		while d < -PI:
			d += TAU
		var rr: float = reff[ci]
		var asteps: int = max(2, int(absf(d) * rr / straight_step))
		for s in asteps:
			var ang := ang1 + d * (float(s) / float(asteps))
			pts.append(ctr + Vector2(cos(ang), sin(ang)) * rr)
	return pts


## Outline of a map fitted into `box` with padding, for menu previews.
static func map_outline(m: Dictionary, box: Vector2, pad: float) -> PackedVector2Array:
	var raw := gen_centerline(m["wp"])
	var mn := raw[0]
	var mx := raw[0]
	for p in raw:
		mn.x = min(mn.x, p.x); mn.y = min(mn.y, p.y)
		mx.x = max(mx.x, p.x); mx.y = max(mx.y, p.y)
	var w := mx - mn
	var avail := box - Vector2(pad, pad) * 2.0
	var sc: float = min(avail.x / w.x, avail.y / w.y)
	var origin := (box - w * sc) * 0.5 - mn * sc
	var out := PackedVector2Array()
	for p in raw:
		out.append(origin + p * sc)
	return out


static func diff_color(diff: String) -> Color:
	match diff:
		"Easy": return Color(0.45, 0.95, 0.55)
		"Medium": return Color(1.0, 0.82, 0.30)
		"Hard": return Color(1.0, 0.55, 0.25)
		_: return Color(1.0, 0.35, 0.40)   # Expert


# --- Per-map records ---------------------------------------------------------
# Two layers of all-time records per map, matching the timing tiers:
#   best_lap / zone_best        — YOUR all-time bests            (silver)
#   any_best_lap / any_zone_best — best by ANYONE incl. the AI   (gold)
# plus the ghost replay of your best lap for time trial.

# Timing tiers, worst to best. Coloring priority: gold > silver > purple > green.
const TIER_NONE := 0
const TIER_GREEN := 1    # your best of this session
const TIER_PURPLE := 2   # best of anyone this session
const TIER_SILVER := 3   # your all-time best on this track
const TIER_GOLD := 4     # all-time best on this track by anyone

static func tier_color(tier: int) -> Color:
	match tier:
		TIER_GOLD: return Color("ffb81c")
		TIER_SILVER: return Color("f7ead2")
		TIER_PURPLE: return Color("c3a6ff")
		TIER_GREEN: return Color("4fd0c1")
		_: return Color(0.65, 0.68, 0.78)

static func _rec_path(map_name: String) -> String:
	return "user://rec_%s.dat" % map_name.to_lower().replace(" ", "_")

## Your best lap here as others may have it: the path, the time and the ship.
## Not the rest of the record file (past laps, other names on this device).
static func replay_bytes(map_name: String) -> PackedByteArray:
	var rec := load_rec(map_name)
	var b := var_to_bytes({"timing_schema": 2, "best_lap": rec["best_lap"], "best_class": rec["best_class"],
		"zone_best": [INF, INF, INF, INF], "ghost_pos": rec["ghost_pos"], "ghost_rot": rec["ghost_rot"]})
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, b.size())        # the same shape as FileAccess.store_var
	return out + b

static func _dl_ghost_path(map_name: String) -> String:
	return "user://dl_ghost_" + map_name.to_lower().replace(" ", "_") + ".dat"

static func load_dl_ghost(map_name: String) -> void:
	dl_ghost = {}
	var path := _dl_ghost_path(map_name)
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			var d = null
			if f.get_length() >= 4:
				d = f.get_var()
			f.close()
			if d is Dictionary and d.has("ghost_pos"):
				dl_ghost = d

static func clear_dl_ghosts() -> void:
	dl_ghost.clear()
	dl_ghost_who = ""
	var dir = DirAccess.open("user://")
	if dir:
		dir.list_dir_begin()
		var file = dir.get_next()
		while file != "":
			if not dir.current_is_dir() and file.begins_with("dl_ghost_") and file.ends_with(".dat"):
				dir.remove(file)
			file = dir.get_next()

## One per-class record block: your bests + anyone's bests, laps and zones.
static func _fresh_class_rec() -> Dictionary:
	return {
		"p_best": INF, "p_zones": [INF, INF, INF, INF], "p_laps": 0,
		"any_best": INF, "any_name": "", "any_zones": [INF, INF, INF, INF],
	}

static func fresh_rec() -> Dictionary:
	var cls: Array = []
	for i in CHARACTERS.size():
		cls.append(_fresh_class_rec())
	return {
		# Bumped whenever the gate-validation authority changes.  Zone records
		# from older schemes cannot be proven valid and are migrated explicitly.
		"timing_schema": 2,
		# Overall (any class). *_class = which ship set it, -1 = unknown/none.
		"best_lap": INF, "best_class": -1,
		"zone_best": [INF, INF, INF, INF],
		"any_best_lap": INF, "any_name": "", "any_class": -1, "any_diff": -1,
		"any_zone_best": [INF, INF, INF, INF],
		"any_zone_name": ["", "", "", ""],
		"any_zone_diff": [-1, -1, -1, -1],
		"ghost_pos": PackedVector2Array(),
		"ghost_rot": PackedFloat32Array(),
		# Per-class layers (index = character index).
		"cls": cls,
		# Your recent laps here: [{"t": time, "c": class idx, "m": mode}], newest last.
		"history": [],
		# All-time top-8 leaderboard, best lap per driver: [{t, name, c}].
		"board": [],
		# Your activity on this map.
		"p_laps": 0, "p_races": 0, "p_wins": 0,
	}

static func load_rec(map_name: String) -> Dictionary:
	var path := _rec_path(map_name)
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			var d = null
			if f.get_length() >= 4:
				d = f.get_var()
			f.close()
			if d is Dictionary and d.has("best_lap") and d.has("zone_best"):
				return _migrate_rec(d)
	return fresh_rec()

## Bring any older record file up to the current schema, preserving data.
static func _migrate_rec(d: Dictionary) -> Dictionary:
	if not d.has("ghost_pos"):
		d["ghost_pos"] = PackedVector2Array()
		d["ghost_rot"] = PackedFloat32Array()
	if not d.has("any_best_lap"):        # v1 -> v2
		d["any_best_lap"] = d["best_lap"]
		d["any_name"] = "YOU" if float(d["best_lap"]) < INF else ""
		d["any_zone_best"] = (d["zone_best"] as Array).duplicate()
	if not d.has("cls"):                 # v2 -> v3
		d["best_class"] = -1
		d["any_class"] = -1
		d["any_zone_name"] = ["", "", "", ""]
		var cls: Array = []
		for i in CHARACTERS.size():
			cls.append(_fresh_class_rec())
		d["cls"] = cls
		d["history"] = []
		d["p_laps"] = 0
		d["p_races"] = 0
		d["p_wins"] = 0
	# v1.8: the roster grew (TITAN, WISP) — pad older files' per-class tables
	# so new-class laps index safely, keeping all existing class records.
	while (d["cls"] as Array).size() < CHARACTERS.size():
		(d["cls"] as Array).append(_fresh_class_rec())
	if not d.has("board"):               # v3 -> v3.1
		d["board"] = []
	if not d.has("any_diff"):            # v3.1 -> v3.2: record the difficulty too
		d["any_diff"] = -1
		d["any_zone_diff"] = [-1, -1, -1, -1]
	# The old authority inferred gates from a global nearest-track lookup.  On
	# close parallel sections it could jump ahead, so none of its zone records
	# have trustworthy provenance.  Invalidate that whole category once, by
	# schema, instead of guessing that any particular number is "too fast".
	if int(d.get("timing_schema", 0)) < 2:
		d["zone_best"] = [INF, INF, INF, INF]
		d["any_zone_best"] = [INF, INF, INF, INF]
		d["any_zone_name"] = ["", "", "", ""]
		d["any_zone_diff"] = [-1, -1, -1, -1]
		for cl in (d["cls"] as Array):
			cl["p_zones"] = [INF, INF, INF, INF]
			cl["any_zones"] = [INF, INF, INF, INF]
		d["timing_schema"] = 2
	return d

static func save_rec(map_name: String, data: Dictionary) -> void:
	var f := FileAccess.open(_rec_path(map_name), FileAccess.WRITE)
	if f:
		f.store_var(data)
		f.close()
	if Engine.get_main_loop() and Engine.get_main_loop().root.has_node("Api"):
		var api = Engine.get_main_loop().root.get_node("Api")
		if api != null and data.has("best_lap") and data["best_lap"] < INF:
			api.upload_time(map_name, float(data["best_lap"]), data.get("best_class", 0), difficulty, _rec_path(map_name))

static func fmt_time(t: float) -> String:
	if t == INF:
		return "–"
	var minutes := int(t / 60.0)
	var seconds := int(t) % 60
	var millis := int(round((t - int(t)) * 1000.0))
	if millis >= 1000:   # guard against 59.9996 -> "0:59.1000"
		millis = 0
		seconds += 1
		if seconds >= 60:
			seconds = 0
			minutes += 1
	return "%d:%02d.%03d" % [minutes, seconds, millis] if minutes > 0 else "%d.%03d" % [seconds, millis]

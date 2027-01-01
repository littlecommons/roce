class_name Hands
extends RefCounted
## A rival's thumbs on levels 11-15. They work like yours: left, right or nothing,
## all or none, on a ship at full speed. `quick` is how long (seconds) a thumb needs
## before it can change its mind again, and it is all that separates those levels and
## the drivers. Slow hands turn in late, run wide and meet the wall with the wrong
## side, and that costs a rival exactly what it costs you. Nothing slows a rival down
## and nothing speeds it up. Shared by ai/pilot.gd, ai/quali_sim.gd and, for arcade's
## fastest level, arcade/brain.gd.

const TURN := 3.8           # as the player's turn_speed
const CARE := 0.8           # a driver knows their own hands and leaves some green free for them

## Who dares to drive a ship with a small ring has quicker hands for it. It still
## slips more: the ring forgives less.
const FOR_SHIP := {"VECTOR": 0.85, "ANCHOR": 0.9, "CRUISER": 0.85, "PULSE": 0.85, "RAZOR": 0.75, "TITAN": 1.0, "WISP": 0.65}

const USUAL := [0.15, 0.13, 0.11, 0.09, 0.07]       # a circuit that is not in the list
## Levels 11..15, per circuit, found by running many races.
const QUICK := {
	"Atoll": [0.096, 0.0878, 0.0798, 0.0717, 0.0636],
	"Canyon": [0.1114, 0.0971, 0.0832, 0.0692, 0.0552],
	"Clover": [0.1518, 0.1397, 0.1278, 0.1154, 0.1025],
	"Cochlea": [0.0784, 0.0721, 0.0663, 0.0603, 0.0542],
	"Colossus": [0.1431, 0.1345, 0.1264, 0.1188, 0.1114],
	"Dart": [0.1456, 0.1332, 0.1218, 0.1107, 0.1001],
	"Fang": [0.1752, 0.1593, 0.1439, 0.1278, 0.1107],
	"Gauntlet": [0.0636, 0.0573, 0.0515, 0.0464, 0.0417],
	"Halo": [0.195, 0.1762, 0.1583, 0.1397, 0.1211],
	"Hive": [0.1546, 0.1372, 0.1211, 0.1037, 0.0862],
	"Hourglass": [0.1233, 0.1062, 0.0888, 0.0708, 0.0496],
	"Lance": [0.1555, 0.1439, 0.1332, 0.1218, 0.1107],
	"Meridian": [0.1509, 0.1419, 0.1332, 0.1247, 0.1161],
	"Mirage": [0.1518, 0.1422, 0.1332, 0.124, 0.1148],
	"Pit": [0.1483, 0.1324, 0.1168, 0.1013, 0.0857],
	"Ribbon": [0.195, 0.1826, 0.171, 0.1583, 0.1465],
	"Scythe": [0.1255, 0.1101, 0.0943, 0.0784, 0.061],
	"Serpent": [0.0675, 0.0635, 0.0597, 0.0561, 0.0526],
	"Sickle": [0.127, 0.1148, 0.1025, 0.0904, 0.0789],
	"Sidewinder": [0.1583, 0.1456, 0.1332, 0.1211, 0.1088],
	"Switchback": [0.195, 0.1641, 0.1324, 0.0995, 0.0603],
	"Talon": [0.1893, 0.1773, 0.165, 0.1527, 0.1414],
	"Viper": [0.167, 0.1509, 0.1356, 0.1204, 0.1056],
	"Warren": [0.1107, 0.0966, 0.0832, 0.0692, 0.0555],
}

var quick := 0.07           # on an ordinary day
var day := 1.0              # form, around 1: a good day means quicker hands
var turn := 0.0             # -1 left, 0 nothing, 1 right
var _wait := 0.0
var _rng: RandomNumberGenerator


func _init(seconds: float, rng: RandomNumberGenerator) -> void:
	quick = seconds
	_rng = rng


## `k` counts from level 11.
static func seconds_for(map_name: String, ship: String, k: int, skill: float) -> float:
	var v: Array = QUICK.get(map_name, USUAL)
	return float(v[clampi(k, 0, v.size() - 1)]) * fit(ship, skill)


static func fit(ship: String, skill: float) -> float:
	return float(FOR_SHIP.get(ship, 1.0)) * (1.0 + 2.5 * (1.0 - skill))


func now() -> float:
	return quick * clampf(1.0 + 5.0 * (1.0 - day), 0.7, 1.4)


## How much more of the green to leave free (rad).
func care() -> float:
	return CARE * TURN * now()


## One step. `off` is how far the nose is from where it should point. Returns the turn.
func steer(off: float, dt: float) -> float:
	_wait -= dt
	if _wait <= 0.0:
		var want := 0.0 if absf(off) < TURN * maxf(now(), dt) * 0.5 else signf(off)
		if want != turn:
			turn = want
			_wait = now() * _rng.randf_range(0.5, 1.5)
	return turn * TURN * dt

extends Control
## Race together, on the same wi-fi. One makes a room, the others knock, the one
## who made it lets them in. The network itself lives in core/network.gd.

const R := preload("res://ui/roce.gd")
const P := preload("res://ui/pieces.gd")
const C := preload("res://ui/circuits.gd")

var _pg: Dictionary
var _body: VBoxContainer
var _say: Label
var _rooms: VBoxContainer
var _found: Dictionary = {}      # address -> name
var _joined := false
var _level := 4                  # 0-based level for added rivals


func _ready() -> void:
	Sfx.music(true)
	_joined = not Network.is_hosting and Network.peer != null and Network.lobby_data.has(Network.my_id)
	_pg = R.page(self, "race together", _leave)
	_say = R.words(_pg["body"], "")
	_body = R.col(_pg["body"], 14)
	R.grow(_body, true)
	Network.lan_game_found.connect(_room)
	Network.player_connected.connect(func(_i = 0, _d = null): _show())
	Network.player_disconnected.connect(func(_i = 0): _show())
	Network.join_request.connect(func(_i, _d): _show())
	Network.join_accepted_signal.connect(func():
		_joined = true
		_show())
	Network.join_denied_signal.connect(func():
		_joined = false
		_show()
		_say.text = "not this time: the room is full or closed.")
	Network.start_lan_scan()
	_show()
	if Network.is_hosting:
		Network.request_map_change.rpc(Game.selected_map)


func _show() -> void:
	R.clear(_body)
	_rooms = null
	if Network.is_hosting:
		_say.text = "your room is open. friends on this wi-fi can see it."
		_inside(true)
	elif _joined:
		_say.text = "you are in. %s starts the race." % str(Network.lobby_data.get(1, {}).get("name", "the host"))
		_inside(false)
	else:
		_say.text = "for up to %d people on the same wi-fi." % Network.MAX_PLAYERS
		_door()


# --- Outside --------------------------------------------------------------------------------

func _door() -> void:
	var two := R.split(_body)
	var a := R.area(two)
	(a.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	R.label(a, "make a room", R.T_BIG, R.CREAM, true)
	R.words(a, "you pick the circuit and who comes in. you race as %s." % Prefs.player_name.split("#")[0], R.T_BODY, R.CREAM)
	var pad := Control.new()
	R.grow(pad, true)
	a.add_child(pad)
	R.focus(R.go(a, "make a room", _host))

	var b := R.area(two)
	(b.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	R.label(b, "join a room", R.T_BIG, R.CREAM, true)
	_rooms = R.col(b, 10)
	R.grow(_rooms, true)
	_list_rooms()
	var r := R.row(b, 12)
	var e := R.field(r, "", 40)
	e.placeholder_text = "or type an address"
	R.grow(e)
	R.button(r, "join", func(): _join(e.text), R.NIGHT_LINE, Vector2(110, R.TOUCH))


func _list_rooms() -> void:
	R.clear(_rooms)
	if _found.is_empty():
		R.words(_rooms, "looking for rooms… they show up here by themselves.")
	for ip in _found:
		R.button(_rooms, "%s's room" % _found[ip], func(): _join(ip), R.TEAL, Vector2(0, R.TOUCH))


func _room(ip: String, who: String) -> void:
	if _found.get(ip, "") == who:
		return
	_found[ip] = who
	if _rooms != null and is_instance_valid(_rooms):
		_list_rooms()


func _host() -> void:
	if Network.host_game() != OK:
		_say.text = "that did not work. maybe another room is already open on this device."
		return
	_show()


func _join(ip: String) -> void:
	if ip.strip_edges() == "":
		return
	_say.text = "knocking… the person who made the room lets you in."
	Network.join_game(ip.strip_edges())


# --- Inside ---------------------------------------------------------------------------------

func _inside(mine: bool) -> void:
	var two := R.split(_body)
	var m := Game.current_map()
	var left := R.col(two, 14)
	R.grow(left, true)
	left.size_flags_stretch_ratio = 0.8
	var a := R.area(left, R.TEAL)
	(a.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var t := P.Track.new(m, R.CREAM, 11.0)
	t.custom_minimum_size = Vector2(200, 90)
	R.grow(t, true)
	a.add_child(t)
	var h := R.row(a, 12)
	var n := R.label(h, "%s, %d laps" % [m["name"], Game.race_laps(m)], 30, R.NIGHT, true)
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	R.grow(n)
	if mine:
		R.button(h, "change", func():
			C.open(self, "circuits", {
				"note": func(i): return String(Game.MAPS[i]["diff"]).to_lower(),
				"lit": func(i): return i == Game.selected_map,
				"pick": func(i):
					Network.request_map_change.rpc(i)
					_show()}), R.NIGHT, Vector2(150, R.TOUCH))
		R.toggle(left, "qualifying first", Network.mp_quali, func(on): Network.request_toggle_quali.rpc(on))
	else:
		R.words(left, "qualifying first, then the race." if Network.mp_quali else "straight to the race.", R.T_BODY, R.CREAM)

	var right := R.col(two, 10)
	R.grow(right, true)
	var v := R.col(R.scroll(right), 10)
	R.grow(v)
	if mine:
		for id in Network.pending_peers:
			_knock(v, id, Network.pending_peers[id])
	var ids: Array = Network.lobby_data.keys()
	ids.sort_custom(func(x, y): return (x > 0) if (x > 0) != (y > 0) else absi(x) < absi(y))
	for id in ids:
		_racer(v, id, Network.lobby_data[id], mine)
	if not mine:
		return
	var foot := R.row(_body, 14)
	R.button(foot, "–", func(): _set_level(-1), R.NIGHT_UP, Vector2(R.TOUCH, 88), R.T_BIG).tooltip_text = "easier"
	R.button(foot, "add a rival, level %d" % (_level + 1), func(): Network.request_add_ai.rpc(_level + 1), R.NIGHT_UP, Vector2(300, 88)).disabled = Network.lobby_data.size() >= Network.MAX_PLAYERS
	R.button(foot, "+", func(): _set_level(1), R.NIGHT_UP, Vector2(R.TOUCH, 88), R.T_BIG).tooltip_text = "harder"
	var pad := Control.new()
	R.grow(pad)
	foot.add_child(pad)
	R.go(foot, "start", func(): start_race_rpc.rpc(Game.selected_map, Network.mp_quali))


func _set_level(d: int) -> void:
	_level = clampi(_level + d, 0, Game.DIFF_NAMES.size() - 1)
	_show()


func _knock(parent: Node, id: int, d: Dictionary) -> void:
	var r := R.row(R.area(parent, R.SUN, 14), 12)
	var l := R.label(r, "%s wants to come in" % str(d.get("name", "someone")), R.T_BODY, R.NIGHT, true)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.clip_text = true
	R.grow(l)
	R.button(r, "no", func():
		Network.deny_join(id)
		_show(), R.SUN.lerp(R.NIGHT, 0.2), Vector2(90, 66))
	R.button(r, "let in", func(): Network.accept_join(id), R.NIGHT, Vector2(130, 66))


## One racer: ship, name, and what can be changed: your own ship, a head start
## or a handicap in steps, or taking someone out.
func _racer(parent: Node, id: int, d: Dictionary, mine: bool) -> void:
	var me := id == multiplayer.get_unique_id()
	var ai := bool(d.get("is_ai", false))
	var r := R.row(R.area(parent, R.NIGHT_UP, 12), 12)
	var ship := clampi(int(d.get("ship_idx", 0)), 0, Game.CHARACTERS.size() - 1)
	var s := P.Ship.new(ship, 56)
	s.ring = false
	r.add_child(s)
	var l := R.label(r, str(d.get("name", "someone")).split("#")[0] + (" (you)" if me else ""), R.T_BODY, R.SUN if me else R.CREAM)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.clip_text = true
	R.grow(l)
	if me:
		R.button(r, P.ship_name(ship), func(): Network.request_change_ship.rpc(Game.next_unlocked_ship(ship)), R.NIGHT_LINE, Vector2(130, 60), R.T_SMALL).tooltip_text = "change ship"
	if not ai:
		var pct := roundi(float(d.get("speed_mult", 1.0)) * 100.0)
		if mine:
			R.button(r, "–", func(): _speed(id, pct - 5), R.NIGHT_LINE, Vector2(56, 60)).tooltip_text = "slower"
		R.label(r, "%d%%" % pct, R.T_SMALL, R.CREAM if pct != 100 else R.SOFT).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if mine:
			R.button(r, "+", func(): _speed(id, pct + 5), R.NIGHT_LINE, Vector2(56, 60)).tooltip_text = "faster"
	if mine and id != 1:
		R.button(r, "out", func(): (Network.request_remove_ai if ai else Network.request_kick_player).rpc(id), R.NIGHT_LINE, Vector2(84, 60), R.T_SMALL)


func _speed(id: int, pct: int) -> void:
	Network.request_speed_change.rpc(id, clampi(pct, 50, 110) / 100.0)


@rpc("call_local", "reliable")
func start_race_rpc(map_idx: int, quali: bool) -> void:
	Game.selected_map = clampi(map_idx, 0, Game.MAPS.size() - 1)
	Game.session_only = false
	Game.in_cup = false
	Game.mode = Game.MULTIPLAYER_QUALI if quali else Game.MULTIPLAYER
	Network.stop_lan_scan()
	get_tree().change_scene_to_file("res://main.tscn")


func _leave() -> void:
	Network.stop_lan_scan()
	if Network.is_hosting:
		Network.cancel_lobby.rpc()
	Network.leave_game()
	get_tree().change_scene_to_file("res://main_menu.tscn")

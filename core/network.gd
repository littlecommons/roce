extends Node

signal player_connected(peer_id, player_info)
signal player_disconnected(peer_id)
signal server_disconnected

signal lan_game_found(ip, host_name)

signal join_request(peer_id, player_info)
signal join_accepted_signal
signal join_denied_signal

const OTHERS := preload("res://ui/others.gd")
const PORT = 7531
const BROADCAST_PORT = 7532
const MAX_PLAYERS = 10

var peer: ENetMultiplayerPeer
var is_hosting := false
var my_id := 0

# Contains info about players:
# id -> { "name": String, "speed_mult": float, "is_ai": bool, "difficulty": int, "ship_idx": int }
var lobby_data: Dictionary = {}

# Pending join requests
var pending_peers: Dictionary = {}

var mp_quali: bool = false
var mp_grid: Array = []

var udp_broadcaster: PacketPeerUDP
var udp_listener: PacketPeerUDP
var broadcast_timer: Timer

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_player_connected)
	multiplayer.peer_disconnected.connect(_on_player_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_ok)
	multiplayer.connection_failed.connect(_on_connected_fail)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	
	broadcast_timer = Timer.new()
	broadcast_timer.wait_time = 1.0
	broadcast_timer.autostart = false
	broadcast_timer.timeout.connect(_on_broadcast_tick)
	add_child(broadcast_timer)


func start_lan_scan() -> void:
	if udp_listener == null:
		udp_listener = PacketPeerUDP.new()
		for p in range(BROADCAST_PORT, BROADCAST_PORT + 11):
			if udp_listener.bind(p) == OK:
				break
	set_process(true)


func stop_lan_scan() -> void:
	set_process(false)
	if udp_listener != null:
		udp_listener.close()
		udp_listener = null


func host_game() -> int:
	my_id = 1
	peer = ENetMultiplayerPeer.new()
	var error = peer.create_server(PORT, MAX_PLAYERS)
	if error != OK:
		print("Failed to host game: ", error)
		return error
	
	multiplayer.multiplayer_peer = peer
	is_hosting = true
	lobby_data[1] = {
		"name": Prefs.player_name if Prefs.player_name != "" else "Host",
		"speed_mult": 1.0,
		"is_ai": false,
		"difficulty": 0,
		"ship_idx": Game.driver_char_index(0)
	}
	
	# Start UDP broadcasting
	udp_broadcaster = PacketPeerUDP.new()
	udp_broadcaster.set_broadcast_enabled(true)
	broadcast_timer.start()
	return OK


func join_game(ip: String) -> void:
	peer = ENetMultiplayerPeer.new()
	var error = peer.create_client(ip, PORT)
	if error != OK:
		print("Failed to join game: ", error)
		return
	
	multiplayer.multiplayer_peer = peer
	is_hosting = false


func _process(_delta: float) -> void:
	if udp_listener != null and udp_listener.get_available_packet_count() > 0:
		var array_bytes = udp_listener.get_packet()
		var packet_string = array_bytes.get_string_from_utf8()
		var ip = udp_listener.get_packet_ip()
		if packet_string.begins_with("APEX_LAN:"):
			var host_name = OTHERS.shown(packet_string.split(":")[1])
			lan_game_found.emit(ip, host_name)


func _on_broadcast_tick() -> void:
	if not is_hosting or udp_broadcaster == null: return
	
	var tree = get_tree()
	if tree == null or tree.current_scene == null: return
	if tree.current_scene.scene_file_path != "res://ui/multiplayer_lobby.tscn":
		return
		
	var msg = "APEX_LAN:" + str(lobby_data[1]["name"])
	var buf = msg.to_utf8_buffer()
		
	# Get local subnets for Unicast spraying (iOS blocks 255.255.255.255)
	var ips = IP.get_local_addresses()
	var subnets = []
	for ip in ips:
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and ip.split(".").size() == 4):
			var parts = ip.split(".")
			var subnet = parts[0] + "." + parts[1] + "." + parts[2] + "."
			if not subnets.has(subnet):
				subnets.append(subnet)
				
	if subnets.is_empty():
		subnets.append("192.168.1.")
	
	for p in range(BROADCAST_PORT, BROADCAST_PORT + 11):
		# Standard broadcast (works on PC/Android)
		udp_broadcaster.set_dest_address("255.255.255.255", p)
		udp_broadcaster.put_packet(buf)
		
		# iOS Unicast Bypass
		for subnet in subnets:
			for i in range(1, 255):
				udp_broadcaster.set_dest_address(subnet + str(i), p)
				udp_broadcaster.put_packet(buf)


func leave_game() -> void:
	if peer != null:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = null
	is_hosting = false
	lobby_data.clear()
	pending_peers.clear()
	broadcast_timer.stop()
	if udp_broadcaster:
		udp_broadcaster.close()
		udp_broadcaster = null


func _on_player_connected(id: int) -> void:
	pass # Host waits for request_join_game.rpc


func _on_player_disconnected(id: int) -> void:
	if lobby_data.has(id):
		lobby_data.erase(id)
	if pending_peers.has(id):
		pending_peers.erase(id)
	player_disconnected.emit(id)
	if is_hosting:
		update_lobby_to_all.rpc(lobby_data)


func _on_connected_ok() -> void:
	my_id = multiplayer.get_unique_id()
	var my_data = {
		"name": Prefs.player_name if Prefs.player_name != "" else "Player " + str(multiplayer.get_unique_id()),
		"speed_mult": 1.0,
		"is_ai": false,
		"difficulty": 0,
		"ship_idx": Game.driver_char_index(0)
	}
	request_join_game.rpc_id(1, my_data)


func _on_connected_fail() -> void:
	multiplayer.multiplayer_peer = null


func _on_server_disconnected() -> void:
	# Host migration logic
	var humans = []
	for pid in lobby_data:
		if pid != 1 and not bool(lobby_data[pid].get("is_ai", false)):
			humans.append(int(pid))
	
	humans.sort()
	var new_host = humans[0] if humans.size() > 0 else 0
	
	leave_game()
	
	if my_id > 0 and my_id == new_host:
		host_game()
		get_tree().change_scene_to_file("res://ui/multiplayer_lobby.tscn")
	else:
		get_tree().change_scene_to_file("res://ui/multiplayer_lobby.tscn")
		# Give the new host a moment to start before scanning
		await get_tree().create_timer(1.0).timeout
		start_lan_scan()
	server_disconnected.emit()


@rpc("any_peer", "call_remote")
func request_join_game(data: Dictionary) -> void:
	var sender_id = multiplayer.get_remote_sender_id()
	if not is_hosting: return
	
	if lobby_data.size() >= MAX_PLAYERS:
		# Check if we can kick an AI
		var ai_id_to_kick = -1
		for pid in lobby_data:
			if lobby_data[pid]["is_ai"]:
				ai_id_to_kick = pid
				break
		
		if ai_id_to_kick != -1:
			lobby_data.erase(ai_id_to_kick)
		else:
			join_denied.rpc_id(sender_id)
			if peer: peer.disconnect_peer(sender_id)
			return
			
	data["name"] = OTHERS.shown(data.get("name", ""))      # another phone may not have checked it
	pending_peers[sender_id] = data
	join_request.emit(sender_id, data)


func accept_join(peer_id: int) -> void:
	if pending_peers.has(peer_id):
		lobby_data[peer_id] = pending_peers[peer_id]
		pending_peers.erase(peer_id)
		update_lobby_to_all.rpc(lobby_data)
		# Late joiners never saw the host's earlier map change — sync it now,
		# or they'd build a DIFFERENT track and see everyone "outside the map".
		sync_map.rpc_id(peer_id, Game.selected_map)
		sync_quali.rpc_id(peer_id, mp_quali)
		join_accepted.rpc_id(peer_id)
		player_connected.emit(peer_id, lobby_data[peer_id])


func deny_join(peer_id: int) -> void:
	if pending_peers.has(peer_id):
		join_denied.rpc_id(peer_id)
		if peer: peer.disconnect_peer(peer_id)
		pending_peers.erase(peer_id)


@rpc("authority", "call_remote", "reliable")
func join_accepted() -> void:
	join_accepted_signal.emit()


@rpc("authority", "call_remote", "reliable")
func join_denied() -> void:
	join_denied_signal.emit()
	leave_game()


@rpc("authority", "call_local", "reliable")
func update_lobby_to_all(data: Dictionary) -> void:
	for id in data:
		if id != multiplayer.get_unique_id() and data[id] is Dictionary:
			data[id]["name"] = OTHERS.shown(data[id].get("name", ""))
	lobby_data = data
	player_connected.emit(1, null) # Emit to refresh UI


# --- Admin Controls ---

@rpc("authority", "call_local", "reliable")
func sync_quali(enabled: bool) -> void:
	mp_quali = enabled

@rpc("any_peer", "call_local", "reliable")
func request_change_ship(ship_idx: int) -> void:
	var sender_id = multiplayer.get_remote_sender_id()
	if is_hosting and lobby_data.has(sender_id):
		lobby_data[sender_id]["ship_idx"] = ship_idx
		update_lobby_to_all.rpc(lobby_data)

@rpc("any_peer", "call_local", "reliable")
func request_toggle_ready() -> void:
	var sender_id = multiplayer.get_remote_sender_id()
	if is_hosting and lobby_data.has(sender_id):
		lobby_data[sender_id]["ready"] = not lobby_data[sender_id].get("ready", false)
		update_lobby_to_all.rpc(lobby_data)

@rpc("any_peer", "call_local", "reliable")
func request_toggle_quali(enabled: bool) -> void:
	var sender_id = multiplayer.get_remote_sender_id()
	if is_hosting and sender_id == 1:
		mp_quali = enabled
		sync_quali.rpc(enabled)

@rpc("any_peer", "call_local", "reliable")
func request_map_change(idx: int) -> void:
	if is_hosting:
		Game.selected_map = idx
		sync_map.rpc(idx)

@rpc("authority", "call_local", "reliable")
func sync_map(idx: int) -> void:
	Game.selected_map = idx

@rpc("any_peer", "call_local", "reliable")
func request_speed_change(player_id: int, new_speed: float) -> void:
	if is_hosting:
		if lobby_data.has(player_id):
			lobby_data[player_id]["speed_mult"] = new_speed
			update_lobby_to_all.rpc(lobby_data)


@rpc("any_peer", "call_local", "reliable")
func request_add_ai(difficulty: int) -> void:
	if is_hosting:
		if lobby_data.size() >= MAX_PLAYERS:
			return
		
		# Use a negative ID for AI bots to avoid colliding with ENet peers
		var ai_id = -1
		while lobby_data.has(ai_id):
			ai_id -= 1
			
		var ai_names = ["RoceBot", "VexBot", "ZenBot", "Nitro", "Turbo", "Glitch"]
		
		lobby_data[ai_id] = {
			"name": ai_names[abs(ai_id) % ai_names.size()] + ", level " + str(difficulty),
			"speed_mult": 1.0,
			"is_ai": true,
			"difficulty": difficulty,
			"ship_idx": randi() % Game.CHARACTERS.size()   # bots draw a random class
		}
		
		update_lobby_to_all.rpc(lobby_data)


@rpc("any_peer", "call_local", "reliable")
func request_remove_ai(player_id: int) -> void:
	if is_hosting:
		if lobby_data.has(player_id) and lobby_data[player_id]["is_ai"]:
			lobby_data.erase(player_id)
			update_lobby_to_all.rpc(lobby_data)


@rpc("any_peer", "call_local", "reliable")
func request_kick_player(player_id: int) -> void:
	if is_hosting:
		if lobby_data.has(player_id) and not lobby_data[player_id]["is_ai"] and player_id != 1:
			kicked_from_lobby.rpc_id(player_id)
			if peer: peer.disconnect_peer(player_id)
			lobby_data.erase(player_id)
			update_lobby_to_all.rpc(lobby_data)
			player_disconnected.emit(player_id)


@rpc("authority", "call_remote", "reliable")
func kicked_from_lobby() -> void:
	leave_game()
	get_tree().change_scene_to_file("res://ui/multiplayer_lobby.tscn")


@rpc("authority", "call_remote", "reliable")
func cancel_lobby() -> void:
	leave_game()
	get_tree().change_scene_to_file("res://ui/multiplayer_lobby.tscn")

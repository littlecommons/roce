extends RefCounted
## Other players: how their names are shown, and hiding or reporting one.
## Hiding goes by the id their times carry, since a name can change, and is
## kept only on this device.

const R := preload("res://ui/roce.gd")
const NAMES := preload("res://ui/username_screen.gd")
const MAIL := "hello@littlecommons.org"
const SUBJECT := "roce, report a player"        # the inbox is shared by all the apps


## A name typed by someone else, as it may appear here: no tag, no line breaks,
## not endless, and "someone" if it holds a word we would not let you choose.
static func shown(raw: Variant) -> String:
	var n := ""
	for c in str(raw).split("#")[0].left(60):
		if c.unicode_at(0) >= 32 and c.unicode_at(0) != 127:
			n += c
	n = n.strip_edges().left(24).strip_edges()
	return n if n != "" and NAMES.is_name_clean(n) else "someone"


## Short enough to stand inside a sentence.
static func short(raw: Variant, most := 16) -> String:
	var n := shown(raw)
	return n if n.length() <= most else n.left(most - 1).strip_edges() + "…"


static func is_hidden(id: Variant) -> bool:
	return str(id) != "" and Prefs.hidden.has(str(id))


static func hide(id: String, who: String) -> void:
	if id == "" or id == Prefs.online_id:
		return
	Prefs.hidden[id] = who
	Prefs.save_prefs()


static func show_again(id: String) -> void:
	Prefs.hidden.erase(id)
	Prefs.save_prefs()


## A list from the server without the players you hid.
static func visible(rows: Array) -> Array:
	return rows.filter(func(d): return not (d is Dictionary and is_hidden(d.get("uid", ""))))


## Whose replay file this is: "ghosts/<id>_<circuit>.dat".
static func owner(file: String) -> String:
	return file.get_file().get_slice("_", 0)


## The page behind "more" next to someone's time. `gone` runs once they are hidden.
static func open(host: Node, d: Dictionary, circuit: String, today: bool, gone: Callable) -> void:
	var who := shown(d.get("player_name", ""))
	var id := str(d.get("uid", ""))
	var pg := R.over(host, who)
	var shut := func():
		hide(id, who)
		pg["close"].call()
		gone.call()
	R.words(pg["body"], "%s on %s%s." % [Game.fmt_time(float(d.get("time_seconds", INF))), circuit, ", today" if today else ""], R.T_BIG, R.CREAM)
	R.words(pg["body"], "hide: their times, replays and name no longer show on this device. you can undo it in settings.")
	R.words(pg["body"], "report: tell us about a bad name or a time that can't be real.")
	var r := R.row(pg["body"], 18)
	R.button(r, "hide player", shut, R.SUN, Vector2(230, 88))
	R.button(r, "report player", func(): _report(host, d, circuit, today, shut), R.NIGHT_UP, Vector2(250, 88))


## What the email says by itself. Nothing about you is in it.
static func letter(d: Dictionary, circuit: String, today: bool) -> String:
	return "player: %s\nid: %s\ncircuit: %s\ntime: %s\nlist: %s\n\nwhat is wrong:\n" % [
		str(d.get("player_name", "")).split("#")[0].left(60), str(d.get("uid", "")), circuit,
		Game.fmt_time(float(d.get("time_seconds", INF))), "today" if today else "everyone"]


static func _report(host: Node, d: Dictionary, circuit: String, today: bool, shut: Callable) -> void:
	var pg := R.over(host, "report player")
	R.words(pg["body"], "this writes an email to %s with the player's name and id, the circuit and the time. add what is wrong, then send it." % MAIL, R.T_BIG, R.CREAM)
	var say := {}
	var r := R.row(pg["body"], 18)
	var text := letter(d, circuit, today)
	R.button(r, "write the email", func():
		OS.shell_open("mailto:%s?subject=%s&body=%s" % [MAIL, SUBJECT.uri_encode(), text.uri_encode()])
		say["l"].text = "no mail app? copy it and send it to %s your own way." % MAIL, R.SUN, Vector2(260, 88))
	R.button(r, "copy", func():
		DisplayServer.clipboard_set("to: %s\nsubject: %s\n\n%s" % [MAIL, SUBJECT, text])
		say["l"].text = "copied. paste it into a message to %s." % MAIL, R.NIGHT_UP, Vector2(140, 88))
	R.button(r, "hide player", func():
		pg["close"].call()
		shut.call(), R.NIGHT_UP, Vector2(230, 88))
	say["l"] = R.words(pg["body"], "")


## Settings: who is hidden, and bringing them back.
static func hidden(host: Node) -> void:
	var pg := R.over(host, "hidden players")
	var v := R.col(R.scroll(pg["body"]), 10)
	R.grow(v)
	var fill := {}
	fill["f"] = func():
		R.clear(v)
		if Prefs.hidden.is_empty():
			R.words(v, "nobody is hidden. to hide or report a player, choose \"more\" next to their time in best times.", R.T_BIG, R.CREAM)
		for id in Prefs.hidden.keys():
			var r := R.row(R.area(v, R.NIGHT_UP, 12), 14)
			var l := R.label(r, String(Prefs.hidden[id]))
			l.clip_text = true
			l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			R.grow(l)
			R.button(r, "show again", func():
				show_again(id)
				fill["f"].call(), R.NIGHT_LINE, Vector2(190, 64), R.T_SMALL)
	fill["f"].call()
	pg["self"].tree_exiting.connect(func(): fill.clear())      # it points at itself

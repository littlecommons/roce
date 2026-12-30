extends RefCounted
## Names: making one up, checking one, and the page to change yours.

const R := preload("res://ui/roce.gd")

# adjectiveNoun### generator (curiousGiraffe384-style), used for the initial
# suggestion AND whenever someone saves an empty name.
const ADJS := ["curious", "gentle", "fierce", "neon", "cosmic", "hyper",
	"swift", "solar", "lunar", "turbo", "brave", "quiet", "sneaky", "mighty",
	"rapid", "shiny", "smooth", "wild", "zesty", "bold"]
const NOUNS := ["Giraffe", "Racer", "Pilot", "Falcon", "Hawk", "Wolf",
	"Tiger", "Comet", "Shark", "Viper", "Otter", "Panda", "Rhino", "Lynx",
	"Mantis", "Raven"]

static func made_up() -> String:
	return ADJS[randi() % ADJS.size()] + NOUNS[randi() % NOUNS.size()] + str(randi_range(100, 999))

# Local profanity gate — the server re-checks on upload, but nothing should
# LOOK wrong in the app either. Normalizes leetspeak before matching.
const BAD_WORDS := ["fuck", "shit", "bitch", "cunt", "asshole", "dick", "cock",
	"pussy", "nigger", "nigga", "faggot", "fag", "whore", "slut", "retard",
	"bastard", "wanker", "twat", "prick", "puta", "mierda", "polla", "cabron",
	"gilipollas", "conasse", "putain", "scheisse", "arsch", "hurensohn"]

static func _normalized(n: String) -> String:
	var t := n.to_lower()
	for pair in [["0", "o"], ["1", "i"], ["3", "e"], ["4", "a"], ["5", "s"],
			["7", "t"], ["@", "a"], ["$", "s"], ["!", "i"], ["_", ""],
			[".", ""], ["-", ""], [" ", ""]]:
		t = t.replace(pair[0], pair[1])
	return t

static func is_name_clean(n: String) -> bool:
	var t := _normalized(n)
	for w in BAD_WORDS:
		if t.contains(w):
			return false
	return true

static func open(host: Node, done: Callable) -> void:
	var pg := R.over(host, "your name", done)
	R.words(pg["body"], "other players see it next to your best laps. you can change it any time.")
	var r := R.row(pg["body"], 14)
	var e := R.field(r, Prefs.player_name.split("#")[0])
	R.grow(e)
	var say := R.words(pg["body"], "", R.T_BODY, R.CREAM)
	R.button(r, "another", func(): e.text = made_up().left(15), R.NIGHT_UP, Vector2(170, R.TOUCH))
	var save := func():
		var n := e.text.strip_edges()
		if n == "":
			n = made_up()
		if not is_name_clean(n):
			say.text = "that name is not allowed. please try another one."
			return
		Prefs.player_name = n
		Prefs.save_prefs()
		pg["close"].call()
	R.button(r, "save", save, R.SUN, Vector2(170, R.TOUCH))
	e.text_submitted.connect(func(_t): save.call())
	e.grab_focus()

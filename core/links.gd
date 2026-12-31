class_name Links
## Every web page and mail the game opens goes through here.
## Only the released game really opens them. Run from the project (the editor, and
## every test) the address is only written down, so a test can never open the
## browser or the mail app, whatever it presses.

static var asked: Array[String] = []


static func open(url: String) -> void:
	if OS.has_feature("template"):
		OS.shell_open(url)
		return
	asked.append(url)
	print("link, not opened outside the released game: ", url)

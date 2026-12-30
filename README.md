# roce

A racing game where the walls make you faster. For iPhone and iPad, by [little commons](https://littlecommons.org), built with [Godot](https://godotengine.org). No ads, no purchases and no sign-up, and it can be played without internet.

roce is Spanish for a light touch. Brush a wall with the smooth side of your ship and you speed up. Touch it with the part that has teeth and you crash. The smooth part shrinks while you ride. Hold the left or right side of the screen to turn, and both to brake. You always go forward.

There are arcade races with bumps and power-ups, plain races, qualifying, time trials, seasons and cups, on 24 circuits with seven ships. Rivals follow the same rules as you at every level, with no hidden speed. The higher levels drive better, and the top five are never held back: they go flat out and make real mistakes, fewer the higher you go.

## Run it

1. Open `project.godot` in Godot 4.8. The first time takes a moment, while it prepares the pictures.
2. Press Play. On a computer, steer with A and D or the arrow keys, and brake with S, the down arrow or space.

## Put it on your iPhone

You need a Mac with Xcode, Godot's export templates (Editor > Manage Export Templates) and an Apple developer team.

1. Copy `export_presets.example.cfg` to `export_presets.cfg`, which git ignores.
2. In it, put your Apple team ID in `application/app_store_team_id` and your own `application/bundle_identifier`.
3. Export the Xcode project:

```sh
mkdir -p build && godot --headless --path . --export-release iOS build/game.ipa
```

4. Open `build/game.xcodeproj` in Xcode, choose your iPhone and press Run.

## Best times online

The game runs without this. The shared best times of the App Store version live in a private [Firebase](https://firebase.google.com) project, and its settings are not in this repository. To have your own list, make a Firebase project, copy `core/online_config.example.gd` to `core/online_config.gd` (git ignores it) and fill it in. Please don't point your version at the App Store version's list.

Your project needs:

- Anonymous sign-in.
- Two callable functions, `submitTime` and `submitDaily`, that check a time and save it. `core/api.gd` shows what each one receives. Never trust what they are sent: check it on the server.
- Two Firestore collections, `leaderboards` and `daily`, that anyone may read and only those functions may write.
- Storage for replays under `ghosts/`, where a player can write only their own files.

Races with friends use the same Wi-Fi, without any server.

## Layout

| Path | Purpose |
| --- | --- |
| `game.gd` | Circuits, ships, levels, cups, seasons, records and replays. |
| `player/` | Your ship: steering, walls and speed. |
| `race/` | Races, qualifying and time trials, and what is drawn over them. |
| `arcade/` | Arcade mode: its own rules, power-ups, rivals, stars and trails. |
| `ai/` | The rivals. `pilot.gd` drives. `race_lines.gd` and `race_plans.gd` hold the lines for levels 11 to 15, worked out ahead of time, and `hands.gd` steers like a player's thumbs there. |
| `track/` | Turns a circuit's points into a road with walls. |
| `ui/` | The menus. `roce.gd` has every color, type size and button. |
| `core/` | Settings, sound, races over Wi-Fi and best times online. |
| `addons/` | Two add-ons by other people. See below. |

If you change a circuit's shape, rivals on it stop using the lines worked out for levels 11 to 15 and drive by their usual rules. The program that finds those lines is not here.

## What it is made of

- **Music and sounds:** none are files. `core/sfx.gd` makes them with code when the game starts.
- **Circuits and ships:** drawn with code. There are no 3D models or textures.
- **Type:** the device's own serif (New York on Apple devices). No font files are included.
- **[GodotFirebase](https://github.com/GodotNuts/GodotFirebase)** and its **HTTPSSEClient**, for best times online: MIT license, Copyright (c) 2019 Kyle Szklenski. The licenses are in their folders in `addons/`. `auth.gd` has a small change.

## License

The code is under the [MIT license](LICENSE). You can use, change and share it, including in paid apps. The add-ons keep their own licenses.

The name "roce", its drawn word (`ui/word_points.gd`), the app icon and its drawings (`art/roce`), the other apps' logos (`art/family`) and the little commons bird are not included. If you publish your own version, give it another name and icon.

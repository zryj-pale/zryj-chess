extends SceneTree

# Integration: each place in the game asks the Muzyka autoload for its own
# music, tracks change without overlapping, and the match playlist keeps going.
#   godot --headless --path . --script res://tests/test_muzyka.gd

var failures := 0
var muzyka: Node

func _init() -> void:
	run.call_deferred()

func check(label: String, value: bool) -> void:
	if not value:
		failures += 1
		print("FAIL: ", label)

# Lets the fade-out of the previous track finish so the new one has started.
func _settle() -> void:
	await create_timer(0.6, true, false, true).timeout

func _open(path: String) -> Node:
	var scene: Node = load(path).instantiate()
	root.add_child(scene)
	await process_frame
	return scene

func _player() -> AudioStreamPlayer:
	return muzyka.get_child(0)

func run() -> void:
	muzyka = root.get_node("Muzyka")
	check("music plays on the Music bus", _player().bus == &"Music")

	var lobby := await _open("res://scenes/lobby.tscn")
	await _settle()
	check("lobby plays chess ost (%s)" % muzyka.aktualny(), muzyka.aktualny() == "lobby")
	lobby.queue_free()

	var kreator := await _open("res://scenes/ustawianie.tscn")
	await _settle()
	check("army creator plays jolly beat (%s)" % muzyka.aktualny(), muzyka.aktualny() == "kreator")
	var stream_before: AudioStream = _player().stream
	var position_before := _player().get_playback_position()
	kreator.queue_free()
	var karty := await _open("res://scenes/karty.tscn")
	await _settle()
	check("card collection keeps the creator's track running, no restart",
		muzyka.aktualny() == "kreator" and _player().stream == stream_before and _player().get_playback_position() > position_before)
	check("a looping track loops", _player().stream.get("loop") == true)
	karty.queue_free()

	# Local versus: the coin toss plays bruno phonk, then the match playlist.
	var game = await _open("res://scenes/main.tscn")
	for child in game.get_children():
		if child is PanelContainer and child != game.promotion_picker:
			child.queue_free()
	game.start_local_match()
	await process_frame
	await _settle()
	check("coin toss plays bruno phonk (%s)" % muzyka.aktualny(), muzyka.aktualny() == "moneta")
	check("coin music runs at its old tempo", is_equal_approx(_player().pitch_scale, 1.3))
	game._on_coin_result("orzel")
	game._on_coin_finished()
	await _settle()
	var first: String = muzyka.aktualny()
	check("the match plays from its playlist (%s)" % first, first in muzyka.MECZ)
	check("playlist tracks don't loop on their own", _player().stream.get("loop") == false)
	_player().stop()
	_player().finished.emit()
	await process_frame
	check("the playlist moves on to another track (%s -> %s)" % [first, muzyka.aktualny()],
		muzyka.aktualny() in muzyka.MECZ and muzyka.aktualny() != first and _player().playing)
	game.queue_free()
	await process_frame

	# Boss fights skip the coin and play the boss's own track.
	for boss_index in 2:
		var fight = await _open("res://scenes/main.tscn")
		for child in fight.get_children():
			if child is PanelContainer and child != fight.promotion_picker:
				child.queue_free()
		fight._begin_boss_fight(fight.BOSSES[boss_index], 0)
		await _settle()
		var expected: String = ["beat3", "termofor"][boss_index]
		check("%s plays %s (%s)" % [fight.BOSSES[boss_index]["name"], expected, muzyka.aktualny()], muzyka.aktualny() == expected)
		fight.queue_free()
		await process_frame

	# Every track the player knows about is in the project.
	for nazwa in muzyka.UTWORY:
		var utwor: Dictionary = muzyka.UTWORY[nazwa]
		check("track %s exists" % nazwa, ResourceLoader.exists(str(utwor["plik"])))
	print("Music integration: ", failures, " failures")
	quit(1 if failures else 0)

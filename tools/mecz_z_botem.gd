extends SceneTree

# Szybki mecz z bossem: losowa karta dla każdej strony, losowe armie, boss
# gra czarnymi. Kto zaczyna, rozstrzyga zwykły rzut monetą.
#   godot --path . --script res://tools/mecz_z_botem.gd

const TYPES := ["P", "P", "P", "S", "G", "W", "H"]

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	for child in game.get_children():
		if child is PanelContainer and child != game.promotion_picker:
			child.queue_free() # loadout picker - this match is set up here instead
	var ids := CardRegistry.all_ids()
	game.bot_color = "c"
	game.active_cards = {"b": ids[rng.randi_range(0, ids.size() - 1)], "c": ids[rng.randi_range(0, ids.size() - 1)]}
	game._apply_active_cards_setup()
	# White fills rows 5-6, black rows 1-2 of the 6x6 start, like loadouts do.
	for side in [["b", [5, 6]], ["c", [1, 2]]]:
		var squares: Array[Vector2i] = []
		for y in side[1]:
			for x in range(1, 7):
				squares.append(Vector2i(x, y))
		squares.shuffle()
		game.dodaj("K", side[0], squares.pop_back())
		for i in rng.randi_range(5, 9):
			game.dodaj(TYPES[rng.randi_range(0, TYPES.size() - 1)], side[0], squares.pop_back())
	print("Karty: biale = %s, czarne (boss) = %s" % [CardRegistry.display_name(game.active_cards["b"]), CardRegistry.display_name(game.active_cards["c"])])
	game._refresh_player_colors()
	game._refresh_match_tint()
	game.start_local_match()

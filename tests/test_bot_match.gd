extends SceneTree

# Integration: a boss playing black inside the real match scene answers on its
# own through the normal turn flow, including promotion and the duck.
#   godot --headless --path . --script res://tests/test_bot_match.gd

var failures := 0

func _init() -> void:
	run.call_deferred()

func check(label: String, value: bool) -> void:
	if not value:
		failures += 1
		print("FAIL: ", label)

func _new_match(cards: Dictionary, white: Array, black: Array):
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	for child in game.get_children():
		if child is PanelContainer and child != game.promotion_picker:
			child.queue_free() # the loadout picker; the test sets the match up itself
	game.bot_color = "c"
	game.bot_osobowosc = {"czas_ms": 150, "max_glebokosc": 2}
	game.active_cards = cards
	game._apply_active_cards_setup()
	for p in white:
		game.dodaj(p[0], "b", p[1])
	for p in black:
		game.dodaj(p[0], "c", p[1])
	game.input_enabled = true
	return game

func _wait_for_turn(game, color: String) -> bool:
	for i in 600:
		await process_frame
		if game.kolor_posuniecia == color or game.game_finished:
			return true
	return false

# Stands in for the human: whatever the first legal move is.
func _play_any_legal_move(game, color: String) -> bool:
	var pieces: Array = game._rules_pieces()
	for index in pieces.size():
		if pieces[index]["color"] != color:
			continue
		var moves: Array[Vector2i] = GameRules.legal_moves(pieces, game.dostepne_pola, index, game.active_cards, game.duck_position)
		if not moves.is_empty():
			return game.ruch(game.stoi_figura(Vector2i(pieces[index]["x"], pieces[index]["y"])), moves[0])
	return false

func run() -> void:
	var game = await _new_match({"b": "", "c": ""},
		[["K", Vector2i(4, 6)], ["W", Vector2i(1, 6)], ["P", Vector2i(2, 5)], ["P", Vector2i(5, 5)]],
		[["K", Vector2i(4, 1)], ["S", Vector2i(2, 1)], ["P", Vector2i(2, 2)], ["P", Vector2i(5, 2)]])
	check("bot pieces are drawn as blueprints", game.stoi_figura(Vector2i(4, 1)).blueprint and not game.stoi_figura(Vector2i(4, 6)).blueprint)
	var replies := 0
	for turn in 3:
		if game.game_finished or not _play_any_legal_move(game, "b"):
			break
		var before: Array = game._rules_pieces()
		if await _wait_for_turn(game, "b") and not game.game_finished:
			if game._rules_pieces() != before:
				replies += 1
	check("bot answered each human move (%d/3)" % replies, replies == 3)
	check("bot never left a promotion or duck hanging", not game.promotion_pending and not game.duck_pending)
	game.queue_free()
	await process_frame

	# Promotion: black's pawn one step from its edge (row 6).
	var promo = await _new_match({"b": "", "c": ""},
		[["K", Vector2i(1, 1)]],
		[["K", Vector2i(6, 1)], ["P", Vector2i(4, 5)]])
	promo.kolor_posuniecia = "c"
	await _wait_for_turn(promo, "b")
	var promoted = promo.stoi_figura(Vector2i(4, 6))
	check("bot promotes on its own", promoted != null and promoted.typ != "P" and not promo.promotion_pending and not promo.promotion_picker.visible)
	promo.queue_free()
	await process_frame

	# Duck chess: the bot also places the duck, legally.
	var duck = await _new_match({"b": "duck_chess", "c": ""},
		[["K", Vector2i(4, 6)], ["P", Vector2i(2, 5)]],
		[["K", Vector2i(4, 1)], ["P", Vector2i(2, 2)]])
	duck.duck_position = Vector2i(6, 3)
	duck.kolor_posuniecia = "c"
	await _wait_for_turn(duck, "b")
	check("bot moved and placed the duck", duck.kolor_posuniecia == "b" and not duck.duck_pending and duck.duck_position != Vector2i(6, 3) and duck.stoi_figura(duck.duck_position) == null)
	duck.queue_free()
	await process_frame

	# Boss "Mur": the bot slides the whole wall and crushes a free queen.
	var wall_army := [["M", Vector2i(2, 1)], ["M", Vector2i(3, 1)], ["M", Vector2i(4, 1)], ["M", Vector2i(5, 1)]]
	var wall = await _new_match({"b": "", "c": "boss_mur"},
		[["K", Vector2i(1, 6)], ["H", Vector2i(3, 4)], ["P", Vector2i(6, 6)]], wall_army)
	wall.bot_osobowosc = {"czas_ms": 300, "losowosc": 0.0}
	wall.kolor_posuniecia = "c"
	await _wait_for_turn(wall, "b")
	var segments_now: Array[Vector2i] = GameRules.wall_segments(wall._rules_pieces(), "c")
	check("the wall moved as one and crushed the queen (%s)" % [segments_now], segments_now == [Vector2i(2, 4), Vector2i(3, 4), Vector2i(4, 4), Vector2i(5, 4)] and wall.figury.size() == 6)
	wall.queue_free()
	await process_frame

	# A boxed-in wall (no columns beside it, holes below) passes its turn.
	var boxed = await _new_match({"b": "", "c": "boss_mur"},
		[["K", Vector2i(2, 6)], ["P", Vector2i(4, 6)]], wall_army)
	var narrow: Array[Vector2i] = []
	for square in boxed.dostepne_pola:
		if square.x >= 2 and square.x <= 5 and square.y != 2:
			narrow.append(square)
	boxed.dostepne_pola = narrow
	boxed.kolor_posuniecia = "b"
	_play_any_legal_move(boxed, "b")
	await process_frame
	check("a stuck wall hands the turn straight back", boxed.kolor_posuniecia == "b" and not boxed.game_finished)
	boxed.queue_free()
	await process_frame
	# No check rule: a move leaving the own king hanging is stopped once with
	# a warning, and the same move tried again is played.
	var warn = await _new_match({"b": "", "c": ""},
		[["K", Vector2i(4, 6)], ["P", Vector2i(1, 6)]],
		[["K", Vector2i(4, 1)], ["W", Vector2i(6, 5)]])
	warn.bot_color = ""
	warn.kolor_posuniecia = "b"
	var king = warn.stoi_figura(Vector2i(4, 6))
	check("first try into the rook's line is stopped", not warn.ruch(king, Vector2i(4, 5)) and warn.move_was_warned and warn.stoi_figura(Vector2i(4, 6)) == king)
	check("a different move in between resets the warning", not warn.ruch(king, Vector2i(3, 5)) and warn.move_was_warned)
	check("trying the same move again plays it", warn.ruch(king, Vector2i(3, 5)) and warn.kolor_posuniecia == "c")
	var rook = warn.stoi_figura(Vector2i(6, 5))
	warn.ruch(rook, Vector2i(3, 5))
	await process_frame
	check("taking the last king ends the match", warn.game_finished)
	warn.queue_free()
	await process_frame

	# A boss lays a tile from its own stock when it pays off: here the missing
	# (3,1) is all that keeps its rook off the queen.
	var bridge = await _new_match({"b": "", "c": ""},
		[["K", Vector2i(6, 6)], ["H", Vector2i(4, 1)]],
		[["K", Vector2i(1, 4)], ["W", Vector2i(2, 1)]])
	bridge.dostepne_pola.erase(Vector2i(3, 1))
	bridge.tiles[Vector2i(3, 1)].queue_free()
	bridge.tiles.erase(Vector2i(3, 1))
	bridge.bot_osobowosc = {"czas_ms": 1500, "max_glebokosc": 3}
	bridge.czarny_tiles = 2
	bridge.kolor_posuniecia = "c"
	await _wait_for_turn(bridge, "b")
	check("the boss laid the tile at (3,1)", Vector2i(3, 1) in bridge.dostepne_pola and bridge.tiles.has(Vector2i(3, 1)))
	check("...spending one of its tiles", bridge.czarny_tiles == 1)
	var taker = bridge.stoi_figura(Vector2i(4, 1))
	check("...and took the queen across it", taker != null and taker.kolor == "c")
	bridge.queue_free()
	await process_frame

	# A boss fight skips the coin toss and every boss opens with its own move.
	for boss_index in range(5):
		var fight = load("res://scenes/main.tscn").instantiate()
		root.add_child(fight)
		await process_frame
		for child in fight.get_children():
			if child is PanelContainer and child != fight.promotion_picker:
				child.queue_free()
		fight.kolor_posuniecia = "b"
		var boss: Dictionary = fight.BOSSES[boss_index]
		fight._begin_boss_fight(boss_index, 0)
		var name := str(boss["name"])
		if str(boss["card"]) == "boss_goniec_kolorow":
			check(name + ": the first coin has frozen one colour", fight.active_cards.has(CardHooks.FROZEN_KEY) and fight.frozen_overlays.size() > 0)
		if not fight.game_finished:
			check(name + ": no coin, the boss moves first", fight.coin_window == null and fight.input_enabled and fight.kolor_posuniecia == "c")
			check(name + ": only Kat spares the first reply", fight._kat_grace == (str(boss["card"]) == "boss_kat"))
			check(name + ": gets its own stock of tiles", fight.czarny_tiles == int(boss["tiles"]))
			for i in range(600):
				await process_frame
				if fight.kolor_posuniecia == "b" or fight.game_finished:
					break
			check(name + ": the boss's opening move lands, then it's the player's turn", fight.kolor_posuniecia == "b" or fight.game_finished)
		fight.queue_free()
		await process_frame
	print("Bot match integration: ", failures, " failures")
	quit(1 if failures else 0)

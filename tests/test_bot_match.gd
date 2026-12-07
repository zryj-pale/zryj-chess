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
	print("Bot match integration: ", failures, " failures")
	quit(1 if failures else 0)

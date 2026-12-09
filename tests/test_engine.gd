class_name TestEngine
extends RefCounted

# The bot engine (SilnikBota) plus the fast check detection it relies on.

const TYPES := ["P", "S", "G", "W", "H", "K"]

static func run() -> TestSuite:
	var t := TestSuite.new("engine")
	var board := GameRules.initial_board() # 6x6, coords 1..6
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261208

	# --- fast check detection matches the full attack generation ---
	var mismatches := 0
	for i in 300:
		var setup := _random_position(rng, board)
		for color in ["b", "c"]:
			if GameRules.is_in_check(setup["pieces"], board, color, setup["cards"], setup["duck"]) != _slow_in_check(setup["pieces"], board, color, setup["cards"], setup["duck"]):
				mismatches += 1
	t.case("is_in_check agrees with full attack generation (300 random positions)", mismatches, 0)

	# --- finds a mate in one ---
	var mate := _state([["K", "c", 1, 1], ["K", "b", 2, 3], ["W", "b", 6, 3]], board, {}, "b")
	var mate_move := SilnikBota.wybierz_ruch(mate, {"czas_ms": 400, "losowosc": 0.0})
	t.case("delivers mate in one", mate_move.get("to"), Vector2i(6, 1))
	t.check("knows it is mate", int(mate_move.get("score", 0)) >= SilnikBota.WIN - 100)

	# --- grabs a free queen ---
	var hanging := _state([["K", "b", 6, 6], ["W", "b", 1, 6], ["K", "c", 6, 1], ["H", "c", 1, 2]], board, {}, "b")
	t.case("captures an undefended queen", SilnikBota.wybierz_ruch(hanging, {"czas_ms": 400, "losowosc": 0.0}).get("to"), Vector2i(1, 2))

	# --- plays to the card's own win condition ---
	var race := _state([["K", "b", 3, 2], ["K", "c", 6, 6], ["P", "c", 1, 5]], board, {"b": "racing_kings", "c": ""}, "b")
	t.case("racing_kings: runs the king to the far edge", SilnikBota.wybierz_ruch(race, {"czas_ms": 300}).get("to", Vector2i.ZERO).y, 1)

	# --- no legal move: nothing to choose ---
	var boxed_board: Array[Vector2i] = []
	for square in board:
		if not square in [Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, 2)]:
			boxed_board.append(square)
	var stuck := _state([["K", "c", 1, 1], ["K", "b", 3, 2], ["H", "b", 2, 3]], boxed_board, {}, "c")
	t.case("returns nothing when stalemated", SilnikBota.wybierz_ruch(stuck, {"czas_ms": 100}), {})

	# --- no check rule: takes a hanging king, never leaves its own hanging ---
	var hanging_king := _state([["K", "c", 1, 1], ["K", "b", 6, 6], ["W", "b", 1, 5], ["H", "c", 6, 2]], board, {}, "b")
	t.case("takes a hanging king at once", SilnikBota.wybierz_ruch(hanging_king, {"czas_ms": 300, "losowosc": 0.0}).get("to"), Vector2i(1, 1))
	var exposed := _state([["K", "c", 1, 1], ["W", "b", 1, 6], ["K", "b", 6, 6], ["S", "c", 2, 1]], board, {}, "c")
	var reply := SilnikBota.wybierz_ruch(exposed, {"czas_ms": 300, "losowosc": 0.0})
	var after := GameRules.move_result(exposed["pieces"], board, GameRules.piece_index_at(exposed["pieces"], reply["from"]), reply["to"])
	t.check("gets its own king out of danger", not GameRules.is_in_check(after, board, "c"))

	# --- every move it ever picks is legal, under random card mixes ---
	var illegal := 0
	var tried := 0
	for i in 40:
		var setup := _random_position(rng, board)
		var state := {"pieces": setup["pieces"], "board": board, "cards": setup["cards"], "duck": setup["duck"], "turn": setup["turn"]}
		if GameRules.is_in_check(setup["pieces"], board, GameRules.other_color(setup["turn"]), setup["cards"], setup["duck"]):
			continue
		var move := SilnikBota.wybierz_ruch(state, {"czas_ms": 40, "max_glebokosc": 2})
		if move.is_empty():
			continue
		tried += 1
		var index := GameRules.piece_index_at(setup["pieces"], move["from"])
		if index == -1 or str(setup["pieces"][index]["color"]) != setup["turn"] or not GameRules.is_legal_move(setup["pieces"], board, index, move["to"], setup["cards"], setup["duck"]):
			illegal += 1
			continue
		var result := GameRules.move_result(setup["pieces"], board, index, move["to"], setup["cards"], setup["duck"])
		var landed: Dictionary = result[GameRules.piece_index_at(result, move["to"])]
		var target: Vector2i = move["to"]
		var should_promote: bool = str(landed["type"]) == "P" and target.y == GameRules.edge_row(board, setup["turn"])
		if should_promote != (str(move["promote"]) != ""):
			illegal += 1
		# A move that wins outright (racing_kings) ends the game before the duck step.
		var wins_now := not CardHooks.win_condition_winner(setup["cards"], result, board, setup["turn"]).is_empty()
		if CardHooks.needs_extra_step_after_move(setup["cards"]) and not wins_now:
			var duck: Vector2i = move["duck"]
			if duck == setup["duck"] or not duck in board or GameRules.piece_index_at(result, duck) != -1 or GameRules.is_in_check(result, board, setup["turn"], setup["cards"], duck):
				illegal += 1
	t.check("fuzz actually exercised the bot", tried >= 20)
	t.case("never picks an illegal move, promotion or duck square", illegal, 0)

	# --- tiles: laid only when they clearly pay off ---
	# A missing square (3,1) keeps the rook off the queen; a tile there wins it.
	var gap_board: Array[Vector2i] = []
	for square in board:
		if square != Vector2i(3, 1):
			gap_board.append(square)
	var gap := _state([["W", "c", 2, 1], ["K", "c", 1, 4], ["H", "b", 4, 1], ["K", "b", 6, 6]], gap_board, {}, "c")
	gap["tiles"] = 2
	gap["tile_squares"] = [Vector2i(3, 1), Vector2i(7, 7), Vector2i(1, 7)]
	var bridge := SilnikBota.wybierz_ruch(gap, {"czas_ms": 1500, "losowosc": 0.0})
	t.case("lays the tile that opens the way to the queen", bridge.get("tile", SilnikBota.NO_TILE), Vector2i(3, 1))
	t.case("...and takes the queen across it", bridge.get("to"), Vector2i(4, 1))
	gap["tile_squares"] = [Vector2i(7, 7), Vector2i(1, 7)]
	t.check("no tile when none of the free squares helps", not SilnikBota.wybierz_ruch(gap, {"czas_ms": 1500, "losowosc": 0.0}).has("tile"))
	gap["tiles"] = 0
	gap["tile_squares"] = [Vector2i(3, 1)]
	t.check("no tile when the boss has none left", not SilnikBota.wybierz_ruch(gap, {"czas_ms": 1500, "losowosc": 0.0}).has("tile"))
	return t

static func _state(raw: Array, board: Array[Vector2i], cards: Dictionary, turn: String) -> Dictionary:
	var pieces: Array = []
	for p in raw:
		pieces.append({"type": p[0], "color": p[1], "x": p[2], "y": p[3]})
	return {"pieces": pieces, "board": board, "cards": cards if not cards.is_empty() else {"b": "", "c": ""}, "duck": SilnikBota.NO_DUCK, "turn": turn}

# The pre-optimisation definition of check: generate every enemy attack.
static func _slow_in_check(pieces: Array, board: Array[Vector2i], color: String, cards: Dictionary, duck: Vector2i) -> bool:
	if GameRules.king_count(pieces, color) != 1:
		return false
	var king_pos := Vector2i.ZERO
	for piece in pieces:
		if str(piece["type"]) == "K" and str(piece["color"]) == color:
			king_pos = Vector2i(int(piece["x"]), int(piece["y"]))
	for piece in pieces:
		if str(piece["color"]) != color and king_pos in GameRules.attack_squares(pieces, board, piece, cards, duck):
			return true
	return false

static func _random_position(rng: RandomNumberGenerator, board: Array[Vector2i]) -> Dictionary:
	var squares: Array[Vector2i] = board.duplicate()
	for i in range(squares.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := squares[i]
		squares[i] = squares[j]
		squares[j] = tmp
	var pieces: Array = []
	var next := 0
	for color in ["b", "c"]:
		pieces.append({"type": "K", "color": color, "x": squares[next].x, "y": squares[next].y})
		next += 1
		for k in rng.randi_range(2, 7):
			var type: String = TYPES[rng.randi_range(0, TYPES.size() - 1)]
			pieces.append({"type": type, "color": color, "x": squares[next].x, "y": squares[next].y})
			next += 1
	var cards := {"b": [], "c": []}
	for id in CardRegistry.all_ids():
		if rng.randf() < 0.25:
			cards["b" if rng.randf() < 0.5 else "c"].append(id)
	var duck := SilnikBota.NO_DUCK
	if CardRegistry.any_has(cards, "duck_chess"):
		duck = squares[next]
	return {"pieces": pieces, "cards": cards, "duck": duck, "turn": "b" if rng.randf() < 0.5 else "c"}

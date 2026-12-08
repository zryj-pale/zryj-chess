class_name TestNewBosses
extends RefCounted

# Three lean bosses, none with a king or any army besides the pieces they
# start with: boss_kat (a lone knight that executes the player if they end
# their own turn out of check), boss_goniec_kolorow (a lone bishop that wipes
# half the board's squares - and whatever stood on them - at setup) and
# boss_horda (six pawns whose captures convert the victim into one of their
# own instead of removing it).

static func run() -> TestSuite:
	var t := TestSuite.new("new bosses")
	var board := GameRules.initial_board() # 6x6, coords 1..6

	# --- boss_kat: executes the player if they end their turn out of check ---
	var kat_cards := {"b": "", "c": "boss_kat"}
	var safe := _pieces([["K", "b", 1, 6], ["S", "c", 4, 4]])
	t.case("not in check at the end of your own turn: the boss wins", CardHooks.win_condition_winner(kat_cards, safe, board, "b"), "c")
	var checked := _pieces([["K", "b", 1, 6], ["S", "c", 3, 5]])
	t.check("that knight does give check from (3,5)", GameRules.is_in_check(checked, board, "b", kat_cards))
	t.case("in check at the end of your turn: no winner yet", CardHooks.win_condition_winner(kat_cards, checked, board, "b"), "")
	t.case("out of check after the BOSS's own move doesn't trigger it", CardHooks.win_condition_winner(kat_cards, safe, board, "c"), "")
	var kat_dead := _pieces([["K", "b", 1, 6]])
	t.case("kill the lone piece and the player wins outright", CardHooks.win_condition_winner(kat_cards, kat_dead, board, "b"), "b")
	t.check("boss_kat plays without a king", CardHooks.plays_without_king(kat_cards, "c"))
	t.check("boss_kat passes instead of being stalemated", CardHooks.passes_when_stuck(kat_cards, "c"))
	t.case("a stalemated player still loses to boss_kat", CardHooks.stalemate_winner(kat_cards, "b"), "c")

	# --- boss_goniec_kolorow: coin flip picks a home colour and nukes the rest ---
	var heads := GameRules.color_bishop_setup([], board, "orzeł")
	t.case("heads: the bishop starts on a light square", (heads["bishop_at"].x + heads["bishop_at"].y) % 2, 0)
	t.check("heads: only dark squares are doomed", heads["destroy"].all(func(sq): return (sq.x + sq.y) % 2 == 1))
	t.case("heads: exactly half the board is doomed", heads["destroy"].size(), 18)
	t.check("heads: the bishop's own square survives", not heads["bishop_at"] in heads["destroy"])
	t.case("heads: the bishop lands on the boss's own far edge, not the player's", heads["bishop_at"], Vector2i(1, 1))
	var tails := GameRules.color_bishop_setup([], board, "reszka")
	t.case("tails: the bishop starts on a dark square", (tails["bishop_at"].x + tails["bishop_at"].y) % 2, 1)
	t.check("tails: only light squares are doomed", tails["destroy"].all(func(sq): return (sq.x + sq.y) % 2 == 0))
	# --- and it skips a square some other piece already stands on ---
	var crowded := GameRules.color_bishop_setup(_pieces([["K", "b", 1, 1]]), board, "orzeł")
	t.check("a square someone's already standing on is skipped", crowded["bishop_at"] != Vector2i(1, 1))
	t.case("the next free light square on that edge is used instead", crowded["bishop_at"], Vector2i(3, 1))
	var packed_row := [["K", "b", 1, 1], ["P", "b", 3, 1], ["P", "b", 5, 1]]
	var still_free := GameRules.color_bishop_setup(_pieces(packed_row), board, "orzeł")
	t.case("with the whole far edge's light squares taken, it moves to the next row in", still_free["bishop_at"], Vector2i(2, 2))

	# --- boss_horda: captures convert the victim instead of removing it ---
	var horda_cards := {"b": "", "c": "boss_horda"}
	var attacker := _pieces([["P", "c", 2, 2], ["S", "b", 3, 3]])
	t.check("a horde pawn's capture converts its victim", CardHooks.capture_converts_target(horda_cards, attacker[0], attacker[1]))
	t.check("but never a king - that always ends the game outright", not CardHooks.capture_converts_target(horda_cards, attacker[0], {"type": "K", "color": "b"}))
	var converted := GameRules.move_result(attacker, board, 0, Vector2i(3, 3), horda_cards)
	t.case("the attacker stays put", GameRules.piece_index_at(converted, Vector2i(2, 2)), 0)
	var new_pawn := GameRules.piece_index_at(converted, Vector2i(3, 3))
	t.check("the victim's square now holds a horde pawn", new_pawn != -1 and str(converted[new_pawn]["type"]) == "P" and str(converted[new_pawn]["color"]) == "c")
	var king_victim := _pieces([["P", "c", 2, 2], ["K", "b", 3, 3]])
	var king_taken := GameRules.move_result(king_victim, board, 0, Vector2i(3, 3), horda_cards)
	t.case("capturing the king removes it as normal, no conversion", GameRules.king_count(king_taken, "b"), 0)
	t.check("boss_horda plays without a king", CardHooks.plays_without_king(horda_cards, "c"))
	var horda_dead := _pieces([["K", "b", 1, 6]])
	t.case("every horde pawn gone: the player wins", CardHooks.win_condition_winner(horda_cards, horda_dead, board, "b"), "b")
	var horda_cornered := _pieces([["P", "c", 1, 1], ["K", "b", 1, 6]])
	t.case("nothing but a king left still plays on - no bare-king shortcut for the horde", CardHooks.win_condition_winner(horda_cards, horda_cornered, board, "b"), "")
	return t

static func _pieces(raw: Array) -> Array:
	var pieces: Array = []
	for p in raw:
		pieces.append({"type": p[0], "color": p[1], "x": p[2], "y": p[3]})
	return pieces

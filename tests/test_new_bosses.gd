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

	# --- boss_kat: executes the player unless they end their turn attacking it ---
	var kat_cards := {"b": "", "c": "boss_kat"}
	var unguarded := _pieces([["K", "b", 1, 6], ["W", "b", 6, 6], ["S", "c", 4, 4]])
	t.case("Kat not attacked at the end of your own turn: the boss wins", CardHooks.win_condition_winner(kat_cards, unguarded, board, "b"), "c")
	var rook_on_it := _pieces([["K", "b", 1, 6], ["W", "b", 4, 6], ["S", "c", 4, 4]])
	t.check("a rook on Kat's file does attack it", GameRules.is_square_attacked(rook_on_it, board, Vector2i(4, 4), "b", kat_cards))
	t.case("Kat attacked by a rook at the end of your turn: play on", CardHooks.win_condition_winner(kat_cards, rook_on_it, board, "b"), "")
	t.case("your own king being in check doesn't matter, only Kat being attacked", CardHooks.win_condition_winner(kat_cards, _pieces([["K", "b", 1, 6], ["W", "b", 4, 6], ["S", "c", 3, 5]]), board, "b"), "c")
	t.case("Kat unattacked after the BOSS's own move doesn't trigger it", CardHooks.win_condition_winner(kat_cards, unguarded, board, "c"), "")
	t.case("nothing but a king left: Kat wins", CardHooks.win_condition_winner(kat_cards, _pieces([["K", "b", 1, 6], ["S", "c", 4, 4]]), board, "c"), "c")
	var kat_dead := _pieces([["K", "b", 1, 6], ["W", "b", 6, 6]])
	t.case("kill the lone piece and the player wins outright", CardHooks.win_condition_winner(kat_cards, kat_dead, board, "b"), "b")
	t.check("boss_kat plays without a king", CardHooks.plays_without_king(kat_cards, "c"))
	t.check("a boxed-in Kat doesn't pass - it's a real stalemate", not CardHooks.passes_when_stuck(kat_cards, "c"))
	t.case("stalemating Kat is a draw", CardHooks.stalemate_winner(kat_cards, "c"), "")
	t.case("a stalemated player still loses to boss_kat", CardHooks.stalemate_winner(kat_cards, "b"), "c")
	# Kat's two indestructible pawns: a shield, not part of the executioner.
	t.check("Kat's pawns are indestructible", CardHooks.is_piece_neutralized(kat_cards, {"type": "P", "color": "c"}))
	t.check("...the player's own pawns are not", not CardHooks.is_piece_neutralized(kat_cards, {"type": "P", "color": "b"}))
	var shielded := _pieces([["K", "b", 1, 6], ["W", "b", 4, 6], ["S", "c", 3, 1], ["P", "c", 4, 2], ["P", "c", 3, 2]])
	var rook_index := GameRules.piece_index_at(shielded, Vector2i(4, 6))
	t.check("a rook can't take Kat's pawn", not Vector2i(4, 2) in GameRules.legal_moves(shielded, board, rook_index, kat_cards))
	t.check("...and the pawn stops the rook's line", not Vector2i(4, 1) in GameRules.legal_moves(shielded, board, rook_index, kat_cards))
	t.case("attacking only a pawn doesn't count: Kat executes", CardHooks.win_condition_winner(kat_cards, shielded, board, "b"), "c")
	var kat_gone := _pieces([["K", "b", 1, 6], ["W", "b", 6, 6], ["P", "c", 3, 2], ["P", "c", 4, 2]])
	t.case("knight taken, pawns still standing: the player wins", CardHooks.win_condition_winner(kat_cards, kat_gone, board, "b"), "b")
	var breaker_cards := {"b": "tower_breaker", "c": "boss_kat"}
	var cracked := GameRules.move_result(shielded, board, rook_index, Vector2i(4, 2), breaker_cards)
	var hit_pawn := GameRules.piece_index_at(cracked, Vector2i(4, 2))
	t.check("tower_breaker cracks Kat's pawn like any indestructible one", hit_pawn != -1 and bool(cracked[hit_pawn].get("cracked", false)))

	# Kat moves first; the player's first reply is spared the execution.
	t.case("first turn: unattacked Kat doesn't execute yet", CardHooks.win_condition_winner(kat_cards, unguarded, board, "b", false), "")
	t.case("first turn: a bare king still loses", CardHooks.win_condition_winner(kat_cards, _pieces([["K", "b", 1, 6], ["S", "c", 4, 4]]), board, "b", false), "c")
	t.case("first turn: killing Kat still wins", CardHooks.win_condition_winner(kat_cards, kat_dead, board, "b", false), "b")
	# The bot knows about the grace too: from a spot where the player can't
	# reach Kat in one move, it sees the execution one reply later than without it.
	var kat_open := {"pieces": _pieces([["K", "b", 1, 6], ["P", "b", 1, 5], ["S", "c", 6, 1]]), "board": board, "cards": kat_cards, "turn": "c"}
	var bot_cfg := {"czas_ms": 4000, "max_glebokosc": 4, "losowosc": 0.0}
	var without_grace: Dictionary = SilnikBota.wybierz_ruch(kat_open, bot_cfg)
	kat_open["kat_grace"] = true
	var with_grace: Dictionary = SilnikBota.wybierz_ruch(kat_open, bot_cfg)
	t.case("bot without the grace: execution right after the player's first reply", int(without_grace.get("score", 0)), SilnikBota.WIN - 1)
	t.check("bot with the grace: no execution on the player's first reply", int(with_grace.get("score", 0)) < SilnikBota.WIN - 1)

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
	t.case("nothing but a king left: the horde wins", CardHooks.win_condition_winner(horda_cards, horda_cornered, board, "b"), "c")
	t.check("a boxed-in horde doesn't pass either", not CardHooks.passes_when_stuck(horda_cards, "c"))
	var goniec_cards := {"b": "", "c": "boss_goniec_kolorow"}
	t.case("nothing but a king left: the bishop wins", CardHooks.win_condition_winner(goniec_cards, _pieces([["G", "c", 1, 1], ["K", "b", 1, 6]]), board, "c"), "c")
	return t

static func _pieces(raw: Array) -> Array:
	var pieces: Array = []
	for p in raw:
		pieces.append({"type": p[0], "color": p[1], "x": p[2], "y": p[3]})
	return pieces

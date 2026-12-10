class_name TestNewBosses
extends RefCounted

# Three lean bosses: boss_kat (a knight behind a row of ordinary pawns that
# executes the player if they end their own turn without attacking it),
# boss_goniec_kolorow (two bishops; before every move a coin freezes all
# light or all dark squares) and boss_horda (a king and six pawns whose
# captures convert the victim into one of their own instead of removing it).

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
	# Kat's pawns are ordinary pawns now: capturable, and only the knight counts.
	t.check("Kat's pawns are ordinary", not CardHooks.is_piece_neutralized(kat_cards, {"type": "P", "color": "c"}))
	var shielded := _pieces([["K", "b", 1, 6], ["W", "b", 4, 6], ["S", "c", 3, 1], ["P", "c", 4, 2], ["P", "c", 2, 2]])
	var rook_index := GameRules.piece_index_at(shielded, Vector2i(4, 6))
	t.check("a rook can take Kat's pawn", Vector2i(4, 2) in GameRules.legal_moves(shielded, board, rook_index, kat_cards))
	t.case("attacking only a pawn doesn't count: Kat executes", CardHooks.win_condition_winner(kat_cards, shielded, board, "b"), "c")
	var kat_gone := _pieces([["K", "b", 1, 6], ["W", "b", 6, 6], ["P", "c", 2, 2], ["P", "c", 4, 2]])
	t.case("knight taken, pawns still standing: the player wins", CardHooks.win_condition_winner(kat_cards, kat_gone, board, "b"), "b")
	var two_kats := _pieces([["K", "b", 1, 6], ["W", "b", 3, 6], ["S", "c", 3, 1], ["S", "c", 5, 1]])
	t.case("two Kats, only one attacked: the other executes", CardHooks.win_condition_winner(kat_cards, two_kats, board, "b"), "c")
	var both_attacked := _pieces([["K", "b", 1, 6], ["W", "b", 3, 6], ["W", "b", 5, 6], ["S", "c", 3, 1], ["S", "c", 5, 1]])
	t.case("two Kats, both attacked: play on", CardHooks.win_condition_winner(kat_cards, both_attacked, board, "b"), "")
	var one_kat_left := _pieces([["K", "b", 1, 6], ["W", "b", 6, 6], ["S", "c", 5, 1]])
	t.case("one Kat taken, the other still standing: no win yet", CardHooks.win_condition_winner(kat_cards, one_kat_left, board, "c"), "")
	var pawns_gone := _pieces([["K", "b", 1, 6], ["W", "b", 3, 6], ["S", "c", 3, 1]])
	t.case("pawns gone, knight attacked: play on", CardHooks.win_condition_winner(kat_cards, pawns_gone, board, "b"), "")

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

	# --- boss_goniec_kolorow: a coin freezes one square colour per move ---
	var light_frozen := {"b": "", "c": "boss_goniec_kolorow", CardHooks.FROZEN_KEY: 0}
	t.check("parity 0 freezes light squares", CardHooks.is_square_frozen(light_frozen, Vector2i(3, 3)))
	t.check("...and leaves dark ones", not CardHooks.is_square_frozen(light_frozen, Vector2i(3, 4)))
	var no_freeze := {"b": "", "c": "boss_goniec_kolorow"}
	t.check("nothing frozen before the first coin", not CardHooks.is_square_frozen(no_freeze, Vector2i(3, 3)))
	# A rook on a dark square: every orthogonal neighbour is light, so frozen.
	var rook_dark := _pieces([["K", "b", 6, 5], ["W", "b", 2, 5], ["G", "c", 3, 1], ["G", "c", 4, 1]])
	t.check("a rook can't step onto or slide through frozen squares", GameRules.legal_moves(rook_dark, board, 1, light_frozen).is_empty())
	t.check("...and with its own colour frozen it can't leave either", GameRules.legal_moves(rook_dark, board, 1, {"b": "", "c": "boss_goniec_kolorow", CardHooks.FROZEN_KEY: 1}).is_empty())
	var knight := _pieces([["K", "b", 6, 5], ["S", "b", 2, 5], ["G", "c", 3, 1], ["G", "c", 4, 1]])
	t.check("a knight always lands on the other colour: frozen in place", GameRules.legal_moves(knight, board, 1, light_frozen).is_empty())
	# Pieces on frozen squares can't move, attack or be captured.
	var on_ice := _pieces([["K", "b", 6, 5], ["G", "b", 5, 5], ["G", "c", 3, 3], ["G", "c", 4, 1]])
	t.check("a piece on a frozen square can't move", GameRules.legal_moves(on_ice, board, 2, light_frozen).is_empty())
	t.check("...and doesn't attack anything", not GameRules.is_square_attacked(on_ice, board, Vector2i(5, 5), "c", light_frozen))
	var bishop_ray := _pieces([["K", "b", 6, 5], ["G", "b", 6, 6], ["G", "c", 4, 4], ["G", "c", 4, 1]])
	t.check("a frozen bishop can't be captured", not Vector2i(4, 4) in GameRules.legal_moves(bishop_ray, board, 1, light_frozen))
	var dark_bishops := _pieces([["K", "b", 6, 6], ["G", "b", 1, 6], ["G", "c", 4, 3], ["G", "c", 4, 1]])
	t.check("an unfrozen diagonal works as usual", Vector2i(4, 3) in GameRules.legal_moves(dark_bishops, board, 1, light_frozen))
	var pawn_cap := _pieces([["K", "b", 6, 6], ["P", "b", 2, 5], ["G", "c", 3, 4], ["G", "c", 4, 1]])
	var dark_frozen := {"b": "", "c": "boss_goniec_kolorow", CardHooks.FROZEN_KEY: 1}
	t.check("a pawn can't capture onto a frozen square", not Vector2i(3, 4) in GameRules.legal_moves(pawn_cap, board, 1, dark_frozen))
	t.check("anyone stuck by the freeze just waits", CardHooks.passes_when_stuck(light_frozen, "b") and CardHooks.passes_when_stuck(light_frozen, "c"))
	t.case("both bishops gone: the player wins", CardHooks.win_condition_winner(light_frozen, _pieces([["K", "b", 6, 6], ["G", "b", 1, 6]]), board, "b"), "b")
	t.case("one bishop left: play on", CardHooks.win_condition_winner(light_frozen, _pieces([["K", "b", 6, 6], ["G", "b", 1, 6], ["G", "c", 4, 1]]), board, "b"), "")
	# The bot only obeys the freeze for the move it is choosing.
	var bot_state := {"pieces": _pieces([["K", "b", 6, 6], ["W", "b", 1, 6], ["G", "c", 3, 3], ["G", "c", 4, 1]]), "board": board, "cards": light_frozen, "turn": "c"}
	var bot_move: Dictionary = SilnikBota.wybierz_ruch(bot_state, {"czas_ms": 500, "max_glebokosc": 2, "losowosc": 0.0})
	t.check("the bot moves only the unfrozen bishop, onto unfrozen squares", bot_move.get("from") == Vector2i(4, 1) and not CardHooks.is_square_frozen(light_frozen, bot_move.get("to")))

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
	t.case("every horde pawn gone: the player wins", CardHooks.win_condition_winner(horda_cards, _pieces([["K", "b", 1, 6]]), board, "b"), "b")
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

class_name TestWall
extends RefCounted

# Boss "Mur": four rook segments that move as one wall (GameRules "M") and
# the boss_mur card's win/lose rules.

const WALL_TOP := [["M", "c", 2, 1], ["M", "c", 3, 1], ["M", "c", 4, 1], ["M", "c", 5, 1]]
const BOSS := {"b": "", "c": "boss_mur"}

static func run() -> TestSuite:
	var t := TestSuite.new("wall")
	var board := GameRules.initial_board() # 6x6, coords 1..6

	# --- slides like a rook, all at once, and stops on the crushing step ---
	var pieces := _pieces(WALL_TOP + [["K", "b", 1, 6], ["P", "b", 3, 5]])
	var moves := GameRules.legal_moves(pieces, board, 0, BOSS)
	t.check("slides down to the first piece it hits", Vector2i(2, 5) in moves and Vector2i(2, 4) in moves and Vector2i(2, 2) in moves)
	t.check("never slides past what it crushed", not Vector2i(2, 6) in moves)
	t.check("strafes only as far as the board allows", Vector2i(3, 1) in moves and Vector2i(1, 1) in moves and not Vector2i(4, 1) in moves and not Vector2i(0, 1) in moves)
	t.check("never moves diagonally", not Vector2i(3, 2) in moves)
	t.case("any segment moves the same wall", GameRules.legal_moves(pieces, board, 2, BOSS).size(), moves.size())
	var crushed := GameRules.move_result(pieces, board, 0, Vector2i(2, 5), BOSS)
	t.case("crushing removes the piece under a segment", GameRules.piece_index_at(crushed, Vector2i(3, 5)) != -1 and str(crushed[GameRules.piece_index_at(crushed, Vector2i(3, 5))]["type"]) == "M", true)
	t.case("every segment moved with it", GameRules.wall_segments(crushed, "c"), [Vector2i(2, 5), Vector2i(3, 5), Vector2i(4, 5), Vector2i(5, 5)])

	# --- crushes several pieces in one step ---
	var many := _pieces(WALL_TOP + [["K", "b", 1, 6], ["P", "b", 2, 4], ["S", "b", 5, 4]])
	var double := GameRules.move_result(many, board, 0, Vector2i(2, 4), BOSS)
	t.case("crushes everything under it at once", double.size(), 5)

	# --- the wall gives check, and can't crush the last king ---
	var check := _pieces(WALL_TOP + [["K", "b", 4, 4], ["P", "b", 1, 6]])
	t.check("a king the wall can land on is in check", GameRules.is_in_check(check, board, "b", BOSS))
	t.check("the wall may crush the last king", Vector2i(2, 4) in GameRules.legal_moves(check, board, 0, BOSS))
	t.case("crushing the last king wins", GameRules.king_capture_winner(GameRules.move_result(check, board, 0, Vector2i(2, 4), BOSS), BOSS), "c")
	t.case("the kingless wall never loses for lack of a king", GameRules.king_capture_winner(_pieces([["K", "b", 1, 6]]), BOSS), "")
	var king_index := GameRules.piece_index_at(check, Vector2i(4, 4))
	t.check("the king may step into the wall's path - no check rule", Vector2i(4, 3) in GameRules.legal_moves(check, board, king_index, BOSS))

	# --- holes: at least two segments must stand on real squares, every step ---
	var holed := _without(board, [Vector2i(2, 3), Vector2i(3, 3), Vector2i(4, 3)])
	var lone := _pieces(WALL_TOP + [["K", "b", 1, 6], ["P", "b", 6, 6]])
	var holed_moves := GameRules.legal_moves(lone, holed, 0, BOSS)
	t.check("one segment on solid ground can't hold the wall up", Vector2i(2, 2) in holed_moves and not Vector2i(2, 3) in holed_moves and not Vector2i(2, 4) in holed_moves)
	var two_holes := _without(board, [Vector2i(2, 3), Vector2i(3, 3)])
	var bridge_moves := GameRules.legal_moves(lone, two_holes, 0, BOSS)
	t.check("two segments on solid ground carry it over holes", Vector2i(2, 3) in bridge_moves and Vector2i(2, 4) in bridge_moves)
	var corner := _without(board, [Vector2i(6, 1)])
	t.check("a missing square inside the bounds counts as a hole", Vector2i(3, 1) in GameRules.legal_moves(lone, corner, 0, BOSS))

	# --- gaps: what's left still moves together ---
	var gapped := _pieces([["M", "c", 2, 1], ["M", "c", 5, 1], ["K", "b", 1, 6], ["P", "b", 6, 6]])
	var gap_board := _without(board, [Vector2i(5, 3)])
	t.check("two segments left: both must stand on squares", not Vector2i(2, 3) in GameRules.legal_moves(gapped, gap_board, 0, BOSS) and Vector2i(2, 2) in GameRules.legal_moves(gapped, gap_board, 0, BOSS))
	var single := _pieces([["M", "c", 2, 1], ["K", "b", 1, 6], ["P", "b", 6, 6]])
	t.check("a single segment still moves", Vector2i(2, 5) in GameRules.legal_moves(single, board, 0, BOSS))
	var gap_target := _pieces([["M", "c", 2, 1], ["M", "c", 5, 1], ["K", "b", 1, 6], ["P", "b", 3, 4]])
	t.check("a gap neither crushes nor stops the wall", Vector2i(2, 6) in GameRules.legal_moves(gap_target, board, 0, BOSS))

	# --- cracks an indestructible piece instead of being blocked by it ---
	var cards_indestructible := {"b": "indestructible_pawns", "c": "boss_mur"}
	var cracking := _pieces(WALL_TOP + [["K", "b", 1, 6], ["P", "b", 2, 4]])
	var crack_moves := GameRules.legal_moves(cracking, board, 0, cards_indestructible)
	t.check("stops one row short of an indestructible piece instead of being fully blocked",
		Vector2i(2, 3) in crack_moves and not Vector2i(2, 4) in crack_moves)
	var after_crack := GameRules.move_result(cracking, board, 0, Vector2i(2, 3), cards_indestructible)
	var pawn_index := GameRules.piece_index_at(after_crack, Vector2i(2, 4))
	t.check("ramming into it cracks it instead of destroying it",
		pawn_index != -1 and bool(after_crack[pawn_index].get("cracked", false)))
	t.check("the wall itself stops short, not on top of it",
		Vector2i(2, 3) in GameRules.wall_segments(after_crack, "c"))
	var second_ram := GameRules.legal_moves(after_crack, board, 0, cards_indestructible)
	t.check("once cracked, a second ram can finally reach its square",
		Vector2i(2, 4) in second_ram)
	var destroyed := GameRules.move_result(after_crack, board, 0, Vector2i(2, 4), cards_indestructible)
	var destroyed_index := GameRules.piece_index_at(destroyed, Vector2i(2, 4))
	t.check("the second ram crushes it for good",
		destroyed_index != -1 and str(destroyed[destroyed_index]["type"]) == "M")

	# --- blocked by the duck, like a rook ---
	var ducked := GameRules.legal_moves(lone, board, 0, {"b": "duck_chess", "c": "boss_mur"}, Vector2i(4, 3))
	t.check("the duck stops it before that step", Vector2i(2, 2) in ducked and not Vector2i(2, 3) in ducked)

	# --- boss_mur win and lose rules ---
	t.case("all segments gone: the player wins", CardHooks.win_condition_winner(BOSS, _pieces([["K", "b", 1, 6], ["P", "b", 2, 6]]), board, "b"), "b")
	t.case("only a king left: the wall wins", CardHooks.win_condition_winner(BOSS, _pieces(WALL_TOP + [["K", "b", 1, 6]]), board, "c"), "c")
	t.case("both sides still standing: play on", CardHooks.win_condition_winner(BOSS, lone, board, "c"), "")
	t.case("a stalemated player loses to the wall", CardHooks.stalemate_winner(BOSS, "b"), "c")
	t.check("a stuck wall passes instead", CardHooks.passes_when_stuck(BOSS, "c") and not CardHooks.passes_when_stuck(BOSS, "b"))

	# --- the bot drives the wall ---
	var feast := {"pieces": _pieces(WALL_TOP + [["K", "b", 1, 6], ["H", "b", 3, 4], ["P", "b", 6, 6]]), "board": board, "cards": BOSS, "duck": SilnikBota.NO_DUCK, "turn": "c"}
	var bot_move := SilnikBota.wybierz_ruch(feast, {"czas_ms": 400, "losowosc": 0.0})
	t.case("the bot crushes a free queen with the wall", Vector2i(bot_move.get("to", Vector2i.ZERO) - bot_move.get("from", Vector2i.ZERO)), Vector2i(0, 3))
	var boxed_board := _without(board, [Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2), Vector2i(5, 2), Vector2i(6, 2)])
	var boxed := {"pieces": _pieces([["M", "c", 2, 1], ["M", "c", 3, 1], ["M", "c", 4, 1], ["M", "c", 5, 1], ["P", "c", 1, 1], ["P", "c", 6, 1], ["K", "b", 1, 6], ["P", "b", 6, 6]]), "board": boxed_board, "cards": BOSS, "duck": SilnikBota.NO_DUCK, "turn": "c"}
	t.check("a boxed-in wall has no move", GameRules.legal_moves(boxed["pieces"], boxed_board, 0, BOSS).is_empty())
	return t

static func _pieces(raw: Array) -> Array:
	var pieces: Array = []
	for p in raw:
		pieces.append({"type": p[0], "color": p[1], "x": p[2], "y": p[3]})
	return pieces

static func _without(board: Array[Vector2i], removed: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for square in board:
		if not square in removed:
			result.append(square)
	return result

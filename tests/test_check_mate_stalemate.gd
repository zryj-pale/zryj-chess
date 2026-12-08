class_name TestCheckMateStalemate
extends RefCounted

static func run() -> TestSuite:
	var t := TestSuite.new("check/mate/stalemate")
	var board := GameRules.initial_board() # 6x6, coords 1..6

	# --- Plain check ---
	var check_pieces := [
		{"type": "K", "color": "c", "x": 3, "y": 1},
		{"type": "W", "color": "b", "x": 3, "y": 6},
		{"type": "K", "color": "b", "x": 1, "y": 1},
	]
	t.check("rook on the same file gives check", GameRules.is_in_check(check_pieces, board, "c"))
	t.check("the checking side is not itself in check", not GameRules.is_in_check(check_pieces, board, "b"))

	# --- Checkmate: rook checks along the back rank, queen covers every escape ---
	var mate_pieces := [
		{"type": "K", "color": "c", "x": 1, "y": 1},
		{"type": "H", "color": "b", "x": 3, "y": 2},
		{"type": "W", "color": "b", "x": 6, "y": 1},
	]
	t.check("mated king is in check", GameRules.is_in_check(mate_pieces, board, "c"))
	# No check rule: a "mated" king may still move - it is simply taken next.
	t.check("a king with every square attacked may still move", GameRules.has_legal_move(mate_pieces, board, "c"))
	var taken := GameRules.move_result(mate_pieces, board, 2, Vector2i(1, 1))
	t.case("the last king can be taken", GameRules.king_count(taken, "c"), 0)

	# --- Stalemate: king boxed in but not in check ---
	var stalemate_pieces := [
		{"type": "K", "color": "c", "x": 1, "y": 1},
		{"type": "H", "color": "b", "x": 3, "y": 2},
		{"type": "K", "color": "b", "x": 5, "y": 5},
	]
	t.check("stalemated king is not in check", not GameRules.is_in_check(stalemate_pieces, board, "c"))
	t.check("attacked squares no longer stalemate a king", GameRules.has_legal_move(stalemate_pieces, board, "c"))
	var boxed_board: Array[Vector2i] = []
	for square in board:
		if not square in [Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, 2)]:
			boxed_board.append(square)
	t.check("a king with no square to step on at all is stalemated", not GameRules.has_legal_move(stalemate_pieces, boxed_board, "c"))

	# --- Neither: a king with a free square is not mated or stalemated ---
	var free_pieces := [
		{"type": "K", "color": "c", "x": 3, "y": 3},
		{"type": "K", "color": "b", "x": 1, "y": 1},
	]
	t.check("a king with open squares has a legal move", GameRules.has_legal_move(free_pieces, board, "c"))

	# --- Dead position: nothing left but the two last kings ---
	t.check("bare king vs bare king is a dead position", GameRules.is_dead_position(free_pieces))
	var one_extra_piece := [
		{"type": "K", "color": "c", "x": 3, "y": 3},
		{"type": "K", "color": "b", "x": 1, "y": 1},
		{"type": "P", "color": "b", "x": 5, "y": 5},
	]
	t.check("a single extra piece is enough to keep it alive",
		not GameRules.is_dead_position(one_extra_piece))

	# --- Dead position: kings plus pawns indestructible_pawns can never let
	# --- anyone touch again (nothing left to crack them with) ---
	var indestructible_cards := {"b": "indestructible_pawns", "c": ""}
	var with_a_rook := [
		{"type": "K", "color": "c", "x": 3, "y": 3},
		{"type": "K", "color": "b", "x": 1, "y": 1},
		{"type": "W", "color": "b", "x": 5, "y": 5},
	]
	t.check("a piece the card doesn't touch still keeps it alive",
		not GameRules.is_dead_position(with_a_rook, indestructible_cards))
	var frozen_pawns := [
		{"type": "K", "color": "c", "x": 3, "y": 3},
		{"type": "K", "color": "b", "x": 1, "y": 1},
		{"type": "P", "color": "b", "x": 5, "y": 5},
		{"type": "P", "color": "c", "x": 6, "y": 6},
	]
	t.check("kings with nothing but uncracked indestructible pawns is dead",
		GameRules.is_dead_position(frozen_pawns, indestructible_cards))
	t.check("the same pieces are not dead without the card",
		not GameRules.is_dead_position(frozen_pawns))
	var one_cracked: Array = frozen_pawns.duplicate(true)
	one_cracked[2]["cracked"] = true
	t.check("a single cracked pawn is still capturable, so the game stays alive",
		not GameRules.is_dead_position(one_cracked, indestructible_cards))

	return t

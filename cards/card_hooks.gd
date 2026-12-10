class_name CardHooks
extends RefCounted

# Generic hook dispatch for active cards. game_rules.gd and main.gd call the
# functions below and never mention a card id themselves; only this file
# (plus CardRegistry's data) knows which id implements which hook. Adding a
# card means adding/extending a branch here, not touching the call sites in
# move generation or turn handling.

## moves / capture / attacks: does an active card remove this piece from
## play entirely (indestructible_pawns: pawns can't move, attack or be
## captured)?
static func is_piece_neutralized(cards: Dictionary, piece: Dictionary) -> bool:
	if str(piece.get("type", "")) != "P":
		return false
	return CardRegistry.any_has(cards, "indestructible_pawns")

## boss_goniec_kolorow: before every move a coin decides which square colour
## is frozen for that move; main.gd stores it as cards["frozen"] (the parity
## (x + y) % 2 of the frozen squares; absent = nothing frozen). Nothing may
## enter, leave, slide through or capture onto a frozen square.
const FROZEN_KEY := "frozen"

static func is_square_frozen(cards: Dictionary, square: Vector2i) -> bool:
	return cards.has(FROZEN_KEY) and posmod(square.x + square.y, 2) == int(cards[FROZEN_KEY])

## A piece standing on a frozen square can't move or attack anything.
static func is_piece_frozen(cards: Dictionary, piece: Dictionary) -> bool:
	return cards.has(FROZEN_KEY) and is_square_frozen(cards, Vector2i(int(piece.get("x", 0)), int(piece.get("y", 0))))

## capture: is `piece` currently protected from being captured? Same as
## is_piece_neutralized(), except a piece that has already been cracked (see
## can_break_indestructible()) has lost that protection - anything that would
## normally capture it can finish it off, tower_breaker or not.
static func is_capture_blocked(cards: Dictionary, piece: Dictionary) -> bool:
	return is_piece_neutralized(cards, piece) and not bool(piece.get("cracked", false))

## capture: can `attacker` crack an indestructible piece instead of being
## stopped by it outright (tower_breaker)? Mur's wall can always do this too,
## but as a boss ability, not a card - see GameRules._wall_move_result().
static func can_break_indestructible(cards: Dictionary, attacker: Dictionary) -> bool:
	return str(attacker.get("type", "")) == "W" and CardRegistry.has(cards, str(attacker.get("color", "")), "tower_breaker")

## blocked_squares: is this square currently off-limits to movement/attacks
## (duck_chess: the duck's square; boss_goniec_kolorow: a frozen square)?
static func is_square_blocked(cards: Dictionary, square: Vector2i, duck_position: Vector2i) -> bool:
	if CardRegistry.any_has(cards, "duck_chess") and square == duck_position:
		return true
	return is_square_frozen(cards, square)

## win_condition: has `mover` already won outright from the board state
## alone (racing_kings: a king reached the far edge)? Returns the winner
## color, or "" if no active card ends the game this way.
# executioner_armed: false for the player's very first turn against boss_kat -
# Kat (like every boss) moves first, and the player gets that one turn to come after it before
# the execution rule starts counting.
static func win_condition_winner(cards: Dictionary, pieces: Array, board: Array[Vector2i], mover: String, executioner_armed := true) -> String:
	if CardRegistry.has(cards, mover, "racing_kings") and GameRules.reached_opposite_edge(pieces, board, mover):
		return mover
	for boss in [GameRules.WHITE, GameRules.BLACK]:
		var hero := GameRules.other_color(boss)
		var is_mur := CardRegistry.has(cards, boss, "boss_mur")
		var is_kat := CardRegistry.has(cards, boss, "boss_kat")
		var is_lean_boss := is_kat or CardRegistry.has(cards, boss, "boss_goniec_kolorow") or CardRegistry.has(cards, boss, "boss_horda")
		if not is_mur and not is_lean_boss:
			continue
		# boss_mur: the wall falls once all its segments are captured.
		# boss_kat falls with its knight, whatever pawns are left; the other
		# lean bosses (boss_goniec_kolorow, boss_horda) once every piece they
		# have is gone (the horde, having a king, usually falls with it
		# first). Against any of them the player falls once nothing but their
		# king is left.
		if is_mur:
			if GameRules.wall_segments(pieces, boss).is_empty():
				return hero
		else:
			var boss_alive := false
			for piece in pieces:
				if str(piece["color"]) == boss and (not is_kat or str(piece["type"]) == "S"):
					boss_alive = true
					break
			if not boss_alive:
				return hero
		var hero_pieces := 0
		var hero_kings := 0
		for piece in pieces:
			if str(piece["color"]) == hero:
				hero_pieces += 1
				if str(piece["type"]) == "K":
					hero_kings += 1
		if hero_kings > 0 and hero_pieces == hero_kings:
			return boss
		# boss_kat: if, right after the player's own turn, none of the player's
		# pieces is attacking the executioner (the knight - its pawns don't
		# count), it takes the player's king.
		if executioner_armed and mover == hero and is_kat:
			var under_attack := false
			for piece in pieces:
				if str(piece["color"]) == boss and str(piece["type"]) == "S" and GameRules.is_square_attacked(pieces, board, Vector2i(int(piece["x"]), int(piece["y"])), hero, cards):
					under_attack = true
					break
			if not under_attack:
				return boss
	return ""

## Does `color` play without a king at all, so losing every king is not a
## loss (boss_mur: the wall has none - it falls when its segments do; the
## same goes for the lean bosses boss_kat and boss_goniec_kolorow, which never
## had a king to begin with; boss_horda has one and plays by the usual rule)?
static func plays_without_king(cards: Dictionary, color: String) -> bool:
	return CardRegistry.has(cards, color, "boss_mur") or CardRegistry.has(cards, color, "boss_kat") or CardRegistry.has(cards, color, "boss_goniec_kolorow")

## pass: may `color`, having no legal move, simply skip its turn instead of
## being stalemated (boss_mur: a wall boxed in by holes just waits)? Against
## boss_goniec_kolorow both sides do: a freeze that leaves nothing able to
## move only lasts until the next coin. The other lean bosses don't - boxing
## one in is an ordinary stalemate.
static func passes_when_stuck(cards: Dictionary, color: String) -> bool:
	return CardRegistry.has(cards, color, "boss_mur") or CardRegistry.any_has(cards, "boss_goniec_kolorow")

## after_move: does the move that just landed require an extra input step
## before the turn can be considered finished (duck_chess: place the duck)?
static func needs_extra_step_after_move(cards: Dictionary) -> bool:
	return CardRegistry.any_has(cards, "duck_chess")

## after_move: does anything else need to happen once `mover`'s move (and any
## required extra step) has fully landed? `context` carries the state a card
## might need to re-check (pieces/board/duck position).
## Returns {"grant_tile_to": String}.
static func after_move(cards: Dictionary, mover: String, context: Dictionary) -> Dictionary:
	var result := {"grant_tile_to": ""}
	if CardRegistry.has(cards, mover, "check_adds_tile"):
		var pieces: Array = context.get("pieces", [])
		var board: Array = context.get("board", [])
		var duck_position: Vector2i = context.get("duck_position", Vector2i(-99, -99))
		var opponent := GameRules.other_color(mover)
		if GameRules.king_count(pieces, opponent) == 1 and GameRules.is_in_check(pieces, board, opponent, cards, duck_position):
			result["grant_tile_to"] = mover
	return result

## stalemate: `stalemated_color` has no legal move. Returns the winner color,
## or "" for a draw.
static func stalemate_winner(cards: Dictionary, stalemated_color: String) -> String:
	var other := GameRules.other_color(stalemated_color)
	# A stalemated player loses to any boss that plays without a king.
	if plays_without_king(cards, other):
		return other
	var stalled_has := CardRegistry.has(cards, stalemated_color, "pat_win")
	var other_has := CardRegistry.has(cards, other, "pat_win")
	if stalled_has and other_has:
		return stalemated_color
	if other_has:
		return other
	if stalled_has:
		return stalemated_color
	return ""

## moves/capture: does this piece swap places with whatever it lands on -
## friend or foe - instead of capturing (knight_swap)? Global like
## indestructible_pawns: active for every knight once either player has it.
static func piece_swaps_on_contact(cards: Dictionary, piece: Dictionary) -> bool:
	return CardRegistry.any_has(cards, "knight_swap") and str(piece.get("type", "")) == "S"

## attacks: does this piece never threaten a king, i.e. never contributes to
## check (knight_swap: its knights can reposition freely but can't deliver
## check)?
static func piece_gives_no_check(cards: Dictionary, piece: Dictionary) -> bool:
	return piece_swaps_on_contact(cards, piece)

## capture: does `attacker` convert `victim` into a new pawn of its own
## colour instead of capturing it outright (boss_horda)? The attacker stays
## put rather than landing on the converted square (see
## GameRules.move_result()). Kings are exempt - capturing one always ends
## the game via king_capture_winner(), never a conversion.
static func capture_converts_target(cards: Dictionary, attacker: Dictionary, victim: Dictionary) -> bool:
	if str(victim.get("type", "")) == "K":
		return false
	return str(attacker.get("type", "")) == "P" and CardRegistry.has(cards, str(attacker.get("color", "")), "boss_horda")

## moves: does the bishop bounce off board edges and indestructible pieces
## instead of stopping there (bouncing_bishop)?
static func bishop_bounces(cards: Dictionary) -> bool:
	return CardRegistry.any_has(cards, "bouncing_bishop")

## moves: castling options for the king at `king_index` (castling). No
## move-history is tracked and there's no once-per-game limit: any king and
## same-color rook sharing a row/column with at least one clear, unblocked
## square between them can castle. The king ends up adjacent to the rook's
## old square and the rook ends up adjacent to the king's old square, same
## relative arrangement as standard chess, generalized to any distance.
## Returns an Array of {rook_index, king_to, rook_to}.
static func castle_options(cards: Dictionary, pieces: Array, board: Array[Vector2i], king_index: int, duck: Vector2i = Vector2i(-99, -99)) -> Array:
	var options: Array = []
	if not CardRegistry.any_has(cards, "castling"):
		return options
	if king_index < 0 or king_index >= pieces.size():
		return options
	var king: Dictionary = pieces[king_index]
	if str(king["type"]) != "K":
		return options
	var color := str(king["color"])
	var king_pos := Vector2i(int(king["x"]), int(king["y"]))
	var directions: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for direction in directions:
		var probe: Vector2i = king_pos + direction
		var gap := 0
		while probe in board:
			if is_square_blocked(cards, probe, duck):
				break
			var occupant := GameRules.piece_index_at(pieces, probe)
			if occupant != -1:
				var occ: Dictionary = pieces[occupant]
				if gap >= 1 and str(occ["type"]) == "W" and str(occ["color"]) == color:
					options.append({
						"rook_index": occupant,
						"king_to": probe - direction,
						"rook_to": king_pos + direction,
					})
				break
			gap += 1
			probe += direction
	return options

## moves: do pawns move one square in any of the 4 orthogonal directions
## instead of just forward (omni_pawns)? Captures stay forward-diagonal only.
static func pawns_move_omnidirectionally(cards: Dictionary) -> bool:
	return CardRegistry.any_has(cards, "omni_pawns")

## moves: can a pawn push two squares in whichever direction(s) it's
## otherwise allowed to move (double_step_pawns)? Composable with
## pawns_move_omnidirectionally - each is an independent modifier.
static func pawns_can_double_step(cards: Dictionary) -> bool:
	return CardRegistry.any_has(cards, "double_step_pawns")

## How many permanent "holes" (board_hole) does `color` start the match with?
## Per-owner, not global: only the player holding the card gets one.
static func starting_holes(cards: Dictionary, color: String) -> int:
	return 1 if CardRegistry.has(cards, color, "board_hole") else 0

## The board's coordinate range is centered on the fixed 1..6 starting
## squares and grows symmetrically: 0..7 by default (one extra ring on each
## side, 8x8 total), or -1..8 with board_10x10 (two extra rings on each
## side, 10x10 total).
static func board_min(cards: Dictionary) -> int:
	return -1 if CardRegistry.any_has(cards, "board_10x10") else 0

static func board_max(cards: Dictionary) -> int:
	return 8 if CardRegistry.any_has(cards, "board_10x10") else 7

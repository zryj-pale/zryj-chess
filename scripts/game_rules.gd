class_name GameRules
extends RefCounted

const WHITE := "b"
const BLACK := "c"
const KNIGHT: Array[Vector2i] = [Vector2i(1, 2), Vector2i(-1, 2), Vector2i(1, -2), Vector2i(-1, -2), Vector2i(2, 1), Vector2i(-2, 1), Vector2i(2, -1), Vector2i(-2, -1)]
const DIAGONAL: Array[Vector2i] = [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
const STRAIGHT: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
# Boss "Mur": every "M" piece of one colour is a segment of a single wall that
# always moves together (see _wall_steps()).
const WALL := "M"

static func other_color(color: String) -> String:
	return BLACK if color == WHITE else WHITE

static func king_count(pieces: Array, color: String) -> int:
	var count := 0
	for piece in pieces:
		if str(piece["type"]) == "K" and str(piece["color"]) == color:
			count += 1
	return count

# Bare king vs bare king: neither side can force the other king off the
# board, so the match is a dead draw regardless of whose turn it is. Deliberately narrow -
# only the exact "nothing left but the two last kings" case, or kings plus
# pawns that indestructible_pawns has made permanently immobile and
# uncapturable - rather than a full insufficient-material table, since
# those are the scenarios actually reachable by playing the game out.
# A cracked pawn has lost that protection (can_break_indestructible already
# finished it off for good), so it keeps the game alive: a king can still
# walk up and take it, same as a normal pawn.
static func is_dead_position(pieces: Array, cards: Dictionary = {}) -> bool:
	if pieces.size() == 2 and str(pieces[0]["type"]) == "K" and str(pieces[1]["type"]) == "K":
		return true
	if not CardRegistry.any_has(cards, "indestructible_pawns"):
		return false
	for piece in pieces:
		var type := str(piece["type"])
		if type == "K":
			continue
		if type == "P" and CardHooks.is_capture_blocked(cards, piece):
			continue
		return false
	return true

## Could the opponent capture `color`'s last king right now? There is no
## check rule - any move is legal and taking the last king wins (see
## king_capture_winner()) - so this only drives the warning before a move
## that leaves the king hanging, the "check" sound, the starting position and
## cards such as check_adds_tile.
static func is_in_check(pieces: Array, board: Array[Vector2i], color: String, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> bool:
	# Additional kings are normal capturable units. Only the final king counts.
	if king_count(pieces, color) != 1:
		return false
	var king_pos := Vector2i.ZERO
	for piece in pieces:
		if str(piece["type"]) == "K" and str(piece["color"]) == color:
			king_pos = _position(piece)
			break
	return is_square_attacked(pieces, board, king_pos, other_color(color), cards, duck)

## Could any piece of `by_color` capture whatever stands on `square` right now?
static func is_square_attacked(pieces: Array, board: Array[Vector2i], square: Vector2i, by_color: String, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> bool:
	var wall_checked := false
	for piece in pieces:
		if str(piece["color"]) != by_color:
			continue
		if str(piece["type"]) == WALL:
			# Every segment shares the same moves - one look covers the wall.
			if wall_checked:
				continue
			wall_checked = true
		if _attacks_square(pieces, board, piece, square, cards, duck):
			return true
	return false

# Same answer as `target in attack_squares(...)`, but only walks the one ray
# or offset that could reach `target` instead of generating every move. The
# bot asks this for nearly every node it searches.
static func _attacks_square(pieces: Array, board: Array[Vector2i], piece: Dictionary, target: Vector2i, cards: Dictionary, duck: Vector2i) -> bool:
	if CardHooks.is_piece_neutralized(cards, piece) or CardHooks.piece_gives_no_check(cards, piece):
		return false
	if not target in board or CardHooks.is_square_blocked(cards, target, duck):
		return false
	var from := _position(piece)
	var delta := target - from
	var type := str(piece["type"])
	match type:
		"P":
			var direction := -1 if str(piece["color"]) == WHITE else 1
			return delta.y == direction and absi(delta.x) == 1
		"S":
			return delta in KNIGHT
		"K":
			return delta != Vector2i.ZERO and absi(delta.x) <= 1 and absi(delta.y) <= 1
		"G":
			if CardHooks.bishop_bounces(cards):
				return target in attack_squares(pieces, board, piece, cards, duck)
			return absi(delta.x) == absi(delta.y) and _ray_clear(pieces, board, from, target, cards, duck)
		"W":
			return (delta.x == 0) != (delta.y == 0) and _ray_clear(pieces, board, from, target, cards, duck)
		"H":
			var aligned := (delta.x == 0) != (delta.y == 0) or (delta != Vector2i.ZERO and absi(delta.x) == absi(delta.y))
			return aligned and _ray_clear(pieces, board, from, target, cards, duck)
		WALL:
			for step in _wall_steps(pieces, board, str(piece["color"]), cards, duck):
				if target in step["squares"]:
					return true
			return false
	return target in attack_squares(pieces, board, piece, cards, duck)

# Every square strictly between `from` and `target` is on the board, unblocked
# and empty - exactly what _line_moves() requires to keep sliding.
static func _ray_clear(pieces: Array, board: Array[Vector2i], from: Vector2i, target: Vector2i, cards: Dictionary, duck: Vector2i) -> bool:
	var step := Vector2i(signi(target.x - from.x), signi(target.y - from.y))
	var square := from + step
	while square != target:
		if not square in board or CardHooks.is_square_blocked(cards, square, duck) or piece_index_at(pieces, square) != -1:
			return false
		square += step
	return true

static func legal_moves(pieces: Array, board: Array[Vector2i], index: int, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if index < 0 or index >= pieces.size():
		return result
	for target in pseudo_moves(pieces, board, index, cards, duck):
		if not move_result(pieces, board, index, target, cards, duck).is_empty():
			result.append(target)
	return result

static func has_legal_move(pieces: Array, board: Array[Vector2i], color: String, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> bool:
	for index in range(pieces.size()):
		if str(pieces[index]["color"]) == color and not legal_moves(pieces, board, index, cards, duck).is_empty():
			return true
	return false

static func is_legal_move(pieces: Array, board: Array[Vector2i], index: int, target: Vector2i, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> bool:
	if index < 0 or index >= pieces.size() or not target in pseudo_moves(pieces, board, index, cards, duck):
		return false
	return not move_result(pieces, board, index, target, cards, duck).is_empty()

## The pieces after the piece at `index` moves to `target` (a pseudo-move:
## pass only targets from pseudo_moves()), as a new array - castling moves the
## rook too, knight_swap trades places, anything else captures. A rook under
## tower_breaker attacking an indestructible piece that isn't cracked yet
## neither moves to `target` nor captures it: it halts one square short and
## marks it "cracked" (see CardHooks.is_capture_blocked()), capturable by
## anything from then on. Returns [] when the move is illegal: capturing its
## own or a still-protected indestructible piece. Leaving the own king hanging
## is legal - there is no check rule.
## This is the one place a move is applied, for the rules and the bot alike.
## Promotion is not applied here; the moved piece keeps its type.
static func move_result(pieces: Array, board: Array[Vector2i], index: int, target: Vector2i, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> Array:
	var moving: Dictionary = pieces[index]
	var color := str(moving["color"])
	if str(moving["type"]) == WALL:
		return _wall_move_result(pieces, color, target - _position(moving), cards)
	var simulated: Array = pieces.duplicate(true)
	var castle := find_castle_move(cards, pieces, board, index, target, duck)
	if not castle.is_empty():
		simulated[index]["x"] = target.x
		simulated[index]["y"] = target.y
		var rook_index := piece_index_at(simulated, castle["rook_from"])
		simulated[rook_index]["x"] = castle["rook_to"].x
		simulated[rook_index]["y"] = castle["rook_to"].y
		return simulated
	var occupant_index := piece_index_at(pieces, target)
	if occupant_index != -1:
		var occupant: Dictionary = pieces[occupant_index]
		if CardHooks.piece_swaps_on_contact(cards, moving):
			# Trade places instead of capturing.
			var start := _position(moving)
			simulated[index]["x"] = target.x
			simulated[index]["y"] = target.y
			simulated[occupant_index]["x"] = start.x
			simulated[occupant_index]["y"] = start.y
			return simulated
		if str(occupant["color"]) == color:
			return []
		if CardHooks.capture_converts_target(cards, moving, occupant):
			# boss_horda: the attacker stays put; the victim becomes one of
			# its pawns instead of being removed.
			simulated[occupant_index]["type"] = "P"
			simulated[occupant_index]["color"] = color
			simulated[occupant_index]["cracked"] = false
			return simulated
		if CardHooks.is_capture_blocked(cards, occupant):
			if not CardHooks.can_break_indestructible(cards, moving):
				return []
			# Cracks it instead of capturing: too tough to actually land on,
			# so the attacker only gets as far as the square just before it.
			var step := Vector2i(signi(target.x - _position(moving).x), signi(target.y - _position(moving).y))
			simulated[occupant_index]["cracked"] = true
			simulated[index]["x"] = target.x - step.x
			simulated[index]["y"] = target.y - step.y
			return simulated
		simulated.remove_at(occupant_index)
		if occupant_index < index:
			index -= 1
	simulated[index]["x"] = target.x
	simulated[index]["y"] = target.y
	return simulated

## Does a side lose by having no king left? Returns the winner, or "" - every
## side that starts with a king loses the moment its last one is captured.
## Only a boss built without one (boss_mur) plays on kingless.
static func king_capture_winner(pieces: Array, cards: Dictionary) -> String:
	for color in [WHITE, BLACK]:
		if king_count(pieces, color) == 0 and not CardHooks.plays_without_king(cards, color):
			return other_color(color)
	return ""

## Is `target` one of the king at `index`'s castling destinations right now
## (castling card)? Returns {} if not, else {"rook_from", "rook_to"} so the
## caller can also reposition the rook.
static func find_castle_move(cards: Dictionary, pieces: Array, board: Array[Vector2i], index: int, target: Vector2i, duck: Vector2i = Vector2i(-99, -99)) -> Dictionary:
	if index < 0 or index >= pieces.size() or str(pieces[index]["type"]) != "K":
		return {}
	for option in CardHooks.castle_options(cards, pieces, board, index, duck):
		if option["king_to"] == target:
			var rook: Dictionary = pieces[option["rook_index"]]
			return {"rook_from": _position(rook), "rook_to": option["rook_to"]}
	return {}

static func pseudo_moves(pieces: Array, board: Array[Vector2i], index: int, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if index < 0 or index >= pieces.size():
		return result
	var piece: Dictionary = pieces[index]
	var start := _position(piece)
	var color := str(piece["color"])
	if CardHooks.is_piece_neutralized(cards, piece):
		return result
	match str(piece["type"]):
		"S":
			if CardHooks.piece_swaps_on_contact(cards, piece):
				result.append_array(_knight_swap_moves(board, start, cards, duck))
			else:
				result.append_array(_step_moves(pieces, board, start, color, KNIGHT, cards, duck))
		"K":
			result.append_array(_step_moves(pieces, board, start, color, STRAIGHT, cards, duck))
			result.append_array(_step_moves(pieces, board, start, color, DIAGONAL, cards, duck))
			for option in CardHooks.castle_options(cards, pieces, board, index, duck):
				result.append(option["king_to"])
		"G":
			if CardHooks.bishop_bounces(cards):
				result.append_array(_bouncing_diagonal_moves(pieces, board, start, color, cards, duck))
			else:
				result.append_array(_line_moves(pieces, board, start, color, DIAGONAL, cards, duck))
		"W": result.append_array(_line_moves(pieces, board, start, color, STRAIGHT, cards, duck))
		WALL:
			for step in _wall_steps(pieces, board, color, cards, duck):
				result.append(start + step["delta"])
		"H":
			result.append_array(_line_moves(pieces, board, start, color, STRAIGHT, cards, duck))
			result.append_array(_line_moves(pieces, board, start, color, DIAGONAL, cards, duck))
		"P":
			var direction := -1 if color == WHITE else 1
			var move_dirs: Array[Vector2i] = [Vector2i(0, direction)]
			if CardHooks.pawns_move_omnidirectionally(cards):
				move_dirs = STRAIGHT
			for move_dir in move_dirs:
				var step1: Vector2i = start + move_dir
				if step1 in board and piece_index_at(pieces, step1) == -1 and not CardHooks.is_square_blocked(cards, step1, duck):
					result.append(step1)
					if CardHooks.pawns_can_double_step(cards):
						var step2: Vector2i = start + move_dir * 2
						if step2 in board and piece_index_at(pieces, step2) == -1 and not CardHooks.is_square_blocked(cards, step2, duck):
							result.append(step2)
			for dx in [-1, 1]:
				var capture := start + Vector2i(dx, direction)
				var target_index := piece_index_at(pieces, capture)
				if capture in board and target_index != -1 and str(pieces[target_index]["color"]) != color and not CardHooks.is_piece_neutralized(cards, pieces[target_index]):
					result.append(capture)
	return result

static func attack_squares(pieces: Array, board: Array[Vector2i], piece: Dictionary, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> Array[Vector2i]:
	if CardHooks.is_piece_neutralized(cards, piece) or CardHooks.piece_gives_no_check(cards, piece):
		return []
	if str(piece["type"]) == WALL:
		var crushed: Array[Vector2i] = []
		for step in _wall_steps(pieces, board, str(piece["color"]), cards, duck):
			for square in step["squares"]:
				if not square in crushed:
					crushed.append(square)
		return crushed
	if str(piece["type"]) != "P":
		return pseudo_moves(pieces, board, pieces.find(piece), cards, duck)
	var result: Array[Vector2i] = []
	var direction := -1 if str(piece["color"]) == WHITE else 1
	for dx in [-1, 1]:
		var target := _position(piece) + Vector2i(dx, direction)
		if target in board and not CardHooks.is_square_blocked(cards, target, duck):
			result.append(target)
	return result

static func piece_index_at(pieces: Array, target: Vector2i) -> int:
	for index in range(pieces.size()):
		if _position(pieces[index]) == target:
			return index
	return -1

static func resolve_start_position(white: Array, black: Array, rng: RandomNumberGenerator) -> Dictionary:
	var pieces: Array = []
	for raw_piece in white:
		pieces.append({"type": str(raw_piece[0]), "color": WHITE, "x": int(raw_piece[1]), "y": int(raw_piece[2])})
	for raw_piece in black:
		pieces.append({"type": str(raw_piece[0]), "color": BLACK, "x": int(raw_piece[1]), "y": int(raw_piece[2])})
	var board := initial_board()
	if king_count(pieces, WHITE) == 1 and king_count(pieces, BLACK) == 1 and is_in_check(pieces, board, WHITE) and is_in_check(pieces, board, BLACK):
		for _attempt in range(500):
			_shuffle_positions(pieces, board, rng)
			if not is_in_check(pieces, board, WHITE) and not is_in_check(pieces, board, BLACK):
				break
	return {"white": _wire_pieces(pieces, WHITE), "black": _wire_pieces(pieces, BLACK)}

static func starting_turn(white: Array, black: Array, coin_result: String) -> String:
	var pieces: Array = []
	for raw_piece in white:
		pieces.append({"type": str(raw_piece[0]), "color": WHITE, "x": int(raw_piece[1]), "y": int(raw_piece[2])})
	for raw_piece in black:
		pieces.append({"type": str(raw_piece[0]), "color": BLACK, "x": int(raw_piece[1]), "y": int(raw_piece[2])})
	var board := initial_board()
	if is_in_check(pieces, board, WHITE):
		return WHITE
	if is_in_check(pieces, board, BLACK):
		return BLACK
	return BLACK if coin_result == "reszka" else WHITE

static func initial_board() -> Array[Vector2i]:
	var board: Array[Vector2i] = []
	for x in range(1, 7):
		for y in range(1, 7):
			board.append(Vector2i(x, y))
	return board

# Boss "Goniec Kolorów": at the start of the fight its own coin flip decides
# which square colour it stands on, and wipes every square of the OTHER
# colour off the board - whatever was standing on them included. Pure
# square-bookkeeping only; the caller (main.gd) is the one that actually
# removes any piece caught on a doomed square and plays the visuals.
# bishop_at is the first free square of the surviving colour, scanning from
# the boss's own far edge (low y) so it never lands in the player's half and
# never picks a square some already-placed piece is standing on - otherwise
# it could land on an occupied square and simply fail to appear at all.
# Vector2i(-99, -99) if every square of that colour is already taken.
static func color_bishop_setup(pieces: Array, board: Array[Vector2i], coin_result: String) -> Dictionary:
	var light_home := coin_result != "reszka"
	var doomed_parity := 1 if light_home else 0
	var survive_parity := 1 - doomed_parity
	var occupied := {}
	for piece in pieces:
		occupied[_position(piece)] = true
	var bishop_at := Vector2i(-99, -99)
	for y in range(1, 7):
		for x in range(1, 7):
			var square := Vector2i(x, y)
			if (square.x + square.y) % 2 == survive_parity and square in board and not occupied.has(square):
				bishop_at = square
				break
		if bishop_at != Vector2i(-99, -99):
			break
	var destroy: Array[Vector2i] = []
	for square in board:
		if (square.x + square.y) % 2 == doomed_parity:
			destroy.append(square)
	return {"bishop_at": bishop_at, "destroy": destroy}

static func edge_row(board: Array[Vector2i], color: String) -> int:
	var target_y := board[0].y
	for square in board:
		if color == WHITE:
			target_y = min(target_y, square.y)
		else:
			target_y = max(target_y, square.y)
	return target_y

static func reached_opposite_edge(pieces: Array, board: Array[Vector2i], color: String) -> bool:
	if board.is_empty():
		return false
	var target_y := edge_row(board, color)
	for piece in pieces:
		if str(piece["color"]) == color and str(piece["type"]) == "K" and int(piece["y"]) == target_y:
			return true
	return false

static func _shuffle_positions(pieces: Array, board: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	var positions: Array[Vector2i] = board.duplicate()
	for index in range(positions.size() - 1, 0, -1):
		var swap_index := rng.randi_range(0, index)
		var temp := positions[index]
		positions[index] = positions[swap_index]
		positions[swap_index] = temp
	for index in range(pieces.size()):
		pieces[index]["x"] = positions[index].x
		pieces[index]["y"] = positions[index].y

static func _wire_pieces(pieces: Array, color: String) -> Array:
	var result: Array = []
	for piece in pieces:
		if str(piece["color"]) == color:
			result.append([piece["type"], piece["x"], piece["y"]])
	return result

static func _position(piece: Dictionary) -> Vector2i:
	return Vector2i(int(piece["x"]), int(piece["y"]))

static func _step_moves(pieces: Array, board: Array[Vector2i], start: Vector2i, color: String, directions: Array, cards: Dictionary, duck: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for direction in directions:
		var target: Vector2i = start + direction
		var occupant := piece_index_at(pieces, target)
		if target in board and not CardHooks.is_square_blocked(cards, target, duck) and (occupant == -1 or str(pieces[occupant]["color"]) != color):
			result.append(target)
	return result

static func _line_moves(pieces: Array, board: Array[Vector2i], start: Vector2i, color: String, directions: Array, cards: Dictionary, duck: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for direction in directions:
		var target: Vector2i = start + direction
		while target in board:
			if CardHooks.is_square_blocked(cards, target, duck):
				break
			var occupant := piece_index_at(pieces, target)
			if occupant != -1:
				if str(pieces[occupant]["color"]) != color:
					result.append(target)
				break
			result.append(target)
			target += direction
	return result

# knight_swap: every knight-offset square in bounds is a candidate, occupied
# or not - landing on an empty one is a normal move, landing on a piece
# (either color) is a swap, resolved in is_legal_move().
static func _knight_swap_moves(board: Array[Vector2i], start: Vector2i, cards: Dictionary, duck: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for offset in KNIGHT:
		var target: Vector2i = start + offset
		if target in board and not CardHooks.is_square_blocked(cards, target, duck):
			result.append(target)
	return result

# bouncing_bishop: reflects off the board's own edges and off indestructible
# pieces instead of stopping there; still stops (and captures if appropriate)
# on any ordinary piece. A generous step budget guards against a direction
# that never finds anything to stop it on an irregular (holed) board.
static func _bouncing_diagonal_moves(pieces: Array, board: Array[Vector2i], start: Vector2i, color: String, cards: Dictionary, duck: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for route in _bouncing_routes(pieces, board, start, color, cards, duck):
		result.append(route[route.size() - 1])
	return result

## The squares a piece really passes through on its way to `target`, for
## animation: every square where its direction changes, ending at `target`.
## A plain move is just [target]; a bouncing bishop adds each bounce point.
static func move_path(pieces: Array, board: Array[Vector2i], index: int, target: Vector2i, cards: Dictionary = {}, duck: Vector2i = Vector2i(-99, -99)) -> Array[Vector2i]:
	var direct: Array[Vector2i] = [target]
	if index < 0 or index >= pieces.size():
		return direct
	var piece: Dictionary = pieces[index]
	if str(piece["type"]) != "G" or not CardHooks.bishop_bounces(cards):
		return direct
	# The same square can be reachable along several bounce routes; show the shortest.
	var best: Array[Vector2i] = direct
	var best_steps := -1
	for route in _bouncing_routes(pieces, board, _position(piece), str(piece["color"]), cards, duck):
		if route[route.size() - 1] != target:
			continue
		var steps := 0
		var from := _position(piece)
		for square in route:
			steps += maxi(absi(square.x - from.x), absi(square.y - from.y))
			from = square
		if best_steps == -1 or steps < best_steps:
			best_steps = steps
			best.assign(route)
	return best

# Each reachable square as a route: the bounce points on the way, then the
# square itself.
static func _bouncing_routes(pieces: Array, board: Array[Vector2i], start: Vector2i, color: String, cards: Dictionary, duck: Vector2i) -> Array:
	var result: Array = []
	if board.is_empty():
		return result
	var min_x := board[0].x
	var max_x := board[0].x
	var min_y := board[0].y
	var max_y := board[0].y
	for square in board:
		min_x = mini(min_x, square.x)
		max_x = maxi(max_x, square.x)
		min_y = mini(min_y, square.y)
		max_y = maxi(max_y, square.y)
	var max_steps := (max_x - min_x + max_y - min_y + 4) * 4
	for start_dir in DIAGONAL:
		var pos := start
		var dir: Vector2i = start_dir
		var bounces: Array[Vector2i] = []
		var steps := 0
		while steps < max_steps:
			steps += 1
			var next: Vector2i = pos + dir
			var turned := false
			if next.x < min_x or next.x > max_x:
				dir.x = -dir.x
				turned = true
			if next.y < min_y or next.y > max_y:
				dir.y = -dir.y
				turned = true
			if turned and pos != start:
				bounces.append(pos)
			next = pos + dir
			if next.x < min_x or next.x > max_x or next.y < min_y or next.y > max_y:
				break
			if not (next in board) or CardHooks.is_square_blocked(cards, next, duck):
				break
			var occupant := piece_index_at(pieces, next)
			if occupant != -1:
				var occ: Dictionary = pieces[occupant]
				if CardHooks.is_capture_blocked(cards, occ):
					dir = -dir
					if pos != start:
						bounces.append(pos)
					continue
				if str(occ["color"]) != color:
					result.append(bounces + [next])
				break
			result.append(bounces + [next])
			pos = next
	return result

## Where `color`'s wall segments ("M") stand.
static func wall_segments(pieces: Array, color: String) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for piece in pieces:
		if str(piece["type"]) == WALL and str(piece["color"]) == color:
			result.append(_position(piece))
	return result

# Boss "Mur": all of a colour's segments slide together like one rook - any
# distance up, down or sideways, never rotating. Rules:
#  - no segment may leave the board's outer bounds, but a segment may hang
#    over a hole (or a missing square) as long as at least two segments (or
#    every one left, if fewer) stand on real squares - at every step on the
#    way, not just where it stops;
#  - the duck, a piece of its own colour or an indestructible piece that
#    isn't cracked yet stops it before that step, like a rook - but ramming up
#    against the latter cracks it in place (see _wall_move_result()), so a
#    second push through the same spot crushes it like any other piece;
#  - the step on which any segment lands on enemy pieces crushes all of them
#    at once and ends the slide. Gaps left by captured segments neither crush
#    nor support.
# Returns one {"delta": Vector2i, "squares": Array[Vector2i]} per reachable
# stop; "squares" are the real squares the segments would then stand on.
static func _wall_steps(pieces: Array, board: Array[Vector2i], color: String, cards: Dictionary, duck: Vector2i) -> Array:
	var steps: Array = []
	var segments := wall_segments(pieces, color)
	if segments.is_empty() or board.is_empty():
		return steps
	var on_board := {}
	var min_corner := board[0]
	var max_corner := board[0]
	for square in board:
		on_board[square] = true
		min_corner = Vector2i(mini(min_corner.x, square.x), mini(min_corner.y, square.y))
		max_corner = Vector2i(maxi(max_corner.x, square.x), maxi(max_corner.y, square.y))
	var occupants := {}
	for piece in pieces:
		occupants[_position(piece)] = piece
	var support_needed := mini(2, segments.size())
	for direction in STRAIGHT:
		var delta: Vector2i = direction
		while true:
			var squares: Array[Vector2i] = []
			var crushes := false
			var stopped := false
			for segment in segments:
				var square: Vector2i = segment + delta
				if square.x < min_corner.x or square.x > max_corner.x or square.y < min_corner.y or square.y > max_corner.y:
					stopped = true
					break
				if not on_board.has(square):
					continue # hanging over a hole, held up by the rest
				if CardHooks.is_square_blocked(cards, square, duck):
					stopped = true
					break
				squares.append(square)
				var occupant = occupants.get(square)
				if occupant == null or (str(occupant["type"]) == WALL and str(occupant["color"]) == color):
					continue # empty, or a square its own wall is just leaving
				if str(occupant["color"]) == color or CardHooks.is_capture_blocked(cards, occupant):
					stopped = true
					break
				crushes = true
			if stopped or squares.size() < support_needed:
				break
			steps.append({"delta": delta, "squares": squares})
			if crushes:
				break
			delta += direction
	return steps

# move_result() for the wall: every segment shifts by `delta`, and everything
# under a segment that lands on a real square is crushed.
static func _wall_move_result(pieces: Array, color: String, delta: Vector2i, cards: Dictionary) -> Array:
	var landing: Array[Vector2i] = []
	for segment in wall_segments(pieces, color):
		landing.append(segment + delta)
	var victims: Array[int] = []
	for index in pieces.size():
		var piece: Dictionary = pieces[index]
		if str(piece["type"]) == WALL and str(piece["color"]) == color:
			continue
		if not _position(piece) in landing:
			continue
		if str(piece["color"]) == color or CardHooks.is_capture_blocked(cards, piece):
			return []
		victims.append(index)
	var simulated: Array = pieces.duplicate(true)
	for piece in simulated:
		if str(piece["type"]) == WALL and str(piece["color"]) == color:
			piece["x"] = int(piece["x"]) + delta.x
			piece["y"] = int(piece["y"]) + delta.y
	victims.reverse()
	for index in victims:
		simulated.remove_at(index)
	# The wall is an OP boss ability: it can always crack an indestructible
	# piece it rams up against, even where it can't actually land on it (see
	# _wall_steps() - that's exactly what stopped it here). The square just
	# past where it comes to rest is that piece; a second ram, once it's
	# already cracked, crushes it normally through the branch above instead.
	var direction := Vector2i(signi(delta.x), signi(delta.y))
	if direction != Vector2i.ZERO:
		for square in landing:
			var beyond := square + direction
			var occ_index := piece_index_at(simulated, beyond)
			if occ_index != -1 and str(simulated[occ_index]["color"]) != color and CardHooks.is_capture_blocked(cards, simulated[occ_index]):
				simulated[occ_index]["cracked"] = true
	return simulated

class_name SilnikBota
extends RefCounted

# Silnik bossów: przeszukiwanie alpha-beta prosto na GameRules. Ruchy, ich
# legalność i wykonanie (GameRules.pseudo_moves / move_result) oraz koniec
# gry (CardHooks) pochodzą z tych samych funkcji, którymi gra sędziuje ludzi,
# więc każda nowa karta w regułach od razu działa też dla bota.
#
# Stan gry to słownik:
#   {"pieces": Array (jak GameRules), "board": Array[Vector2i],
#    "cards": Dictionary, "duck": Vector2i, "turn": "b" | "c",
#    "tiles": int (ile pól bot może jeszcze dołożyć),
#    "tile_squares": Array[Vector2i] (gdzie wolno dołożyć pole),
#    "kat_grace": bool}
# Bot dokłada pole (przed ruchem, jak gracz), gdy to mu wyraźnie pomaga - patrz
# _choose_tile(). Dziur nie wybija.

const WIN := 100000
const NO_DUCK := Vector2i(-99, -99)
const NO_TILE := Vector2i(-99, -99)
# Tile placement: how deep each candidate square is searched, the share of the
# thinking time it may use, and how much better (in hundredths of a pawn) the
# position must get before a tile is worth spending.
const TILE_DEPTH := 2
const TILE_TIME_SHARE := 0.4
const TILE_MIN_GAIN := 50
const PIECE_VALUES := {"P": 100, "S": 300, "G": 320, "W": 500, "H": 900, "K": 350, "M": 500}
const PROMOTIONS := ["H", "S"]
const QUIESCENCE_DEPTH := 4
const KING_CAPTURE_ORDER := 100000

## czas_ms: ile bot myśli; max_glebokosc: ile półruchów naprzód najwyżej;
## losowosc: w setnych piona - ruchy aż tyle gorsze od najlepszego też
## wchodzą w grę, żeby boss nie grał zawsze identycznie.
const DOMYSLNA_OSOBOWOSC := {"czas_ms": 1200, "max_glebokosc": 5, "losowosc": 12.0}

var _board: Array[Vector2i] = []
var _cards: Dictionary = {}
# boss_goniec_kolorow: the cards as they stand for the move being chosen,
# frozen squares included. A fresh coin decides every later move, so the
# search below the root plays as if nothing were frozen (_cards).
var _root_cards: Dictionary = {}
var _center := Vector2.ZERO
var _deadline := 0
var _aborted := false
var _may_abort := false
var _root_eval := 0
var _nodes := 0
var _rng := RandomNumberGenerator.new()
# boss_kat: the ply of the player's spared first reply (-1 = none).
# Kat opens the fight, so that reply is the ply right after the root.
var _kat_grace_ply := -1

## Zwraca {"from", "to", "promote", "duck", "score", "depth", "nodes"}
## (plus "tile", jeśli bot dokłada przed ruchem pole)
## albo {} gdy strona na ruchu nie ma legalnego ruchu.
static func wybierz_ruch(state: Dictionary, osobowosc: Dictionary = {}) -> Dictionary:
	return new()._wybierz(state, osobowosc)

func _wybierz(state: Dictionary, osobowosc: Dictionary) -> Dictionary:
	var cfg := DOMYSLNA_OSOBOWOSC.duplicate()
	cfg.merge(osobowosc, true)
	_board.assign(state["board"])
	_root_cards = state["cards"]
	_cards = _root_cards.duplicate()
	_cards.erase(CardHooks.FROZEN_KEY)
	_kat_grace_ply = 1 if bool(state.get("kat_grace", false)) else -1
	for square in _board:
		_center += Vector2(square)
	_center /= maxf(1.0, _board.size())
	_rng.randomize()
	var pieces: Array = state["pieces"]
	var duck: Vector2i = state.get("duck", NO_DUCK)
	var color := str(state["turn"])
	if _root_moves(pieces, duck, color).is_empty():
		return {}
	var budget := int(cfg["czas_ms"])
	var tile := NO_TILE
	var tile_squares: Array = state.get("tile_squares", [])
	if int(state.get("tiles", 0)) > 0 and not tile_squares.is_empty():
		var started := Time.get_ticks_msec()
		tile = _choose_tile(pieces, duck, color, tile_squares, int(budget * TILE_TIME_SHARE))
		budget = maxi(budget - (Time.get_ticks_msec() - started), 1)
		if tile != NO_TILE:
			_board.append(tile)
	var result := _search_root(pieces, duck, color, cfg, budget)
	if tile != NO_TILE:
		result["tile"] = tile
	return result

# Tile placement, like the player's: one extra square before the move, free
# of charge. Each free square gets a shallow search; a tile goes down only if
# it beats playing on the current board by TILE_MIN_GAIN - it wins material,
# opens an escape or a win - never just to spend one. Squares nearest the
# bot's own pieces are tried first, so a tight budget still covers those.
func _choose_tile(pieces: Array, duck: Vector2i, color: String, squares: Array, budget_ms: int) -> Vector2i:
	var stop := Time.get_ticks_msec() + budget_ms
	var base := _shallow_best(pieces, duck, color)
	if base >= WIN - 100:
		return NO_TILE
	var own: Array[Vector2i] = []
	for piece in pieces:
		if str(piece["color"]) == color:
			own.append(Vector2i(int(piece["x"]), int(piece["y"])))
	var near: Array = squares.duplicate()
	var reach := func(square: Vector2i) -> int:
		var best := 99
		for at in own:
			best = mini(best, maxi(absi(at.x - square.x), absi(at.y - square.y)))
		return best
	near.sort_custom(func(a, b): return reach.call(a) < reach.call(b))
	var best_tile := NO_TILE
	var best_score := base + TILE_MIN_GAIN - 1
	for square in near:
		if Time.get_ticks_msec() > stop:
			break
		_board.append(square)
		var score := _shallow_best(pieces, duck, color)
		_board.pop_back()
		if score > best_score:
			best_score = score
			best_tile = square
	return best_tile

func _shallow_best(pieces: Array, duck: Vector2i, color: String) -> int:
	_may_abort = false
	_aborted = false
	var best := -WIN * 2
	for move in _root_moves(pieces, duck, color):
		best = maxi(best, _score_move(move, duck, color, TILE_DEPTH, best, WIN * 2, 0))
	return best

# The moves open right now, under the current freeze (if any).
func _root_moves(pieces: Array, duck: Vector2i, color: String) -> Array:
	var deeper := _cards
	_cards = _root_cards
	var moves := _moves(pieces, duck, color, false)
	_cards = deeper
	return moves

func _search_root(pieces: Array, duck: Vector2i, color: String, cfg: Dictionary, budget_ms: int) -> Dictionary:
	_aborted = false
	var root := _root_moves(pieces, duck, color)
	if root.is_empty():
		return {}
	_root_eval = _evaluate(pieces, color)
	for move in root:
		move["color"] = color
	var margin := float(cfg["losowosc"]) * 2.0 + 1.0
	_deadline = Time.get_ticks_msec() + budget_ms
	var scores: Array = []
	var depth_done := 0
	for depth in range(1, int(cfg["max_glebokosc"]) + 1):
		# Depth 1 always finishes, however short the budget, so there is a move.
		_may_abort = depth > 1
		var depth_scores: Array = []
		var best := -WIN * 2
		for move in root:
			var alpha := maxi(best - int(margin), -WIN * 2)
			var score := _score_move(move, duck, color, depth, alpha, WIN * 2, 0)
			if _aborted:
				break
			depth_scores.append(score)
			best = maxi(best, score)
		if _aborted:
			break
		scores = depth_scores
		depth_done = depth
		# Best-first ordering makes the next, deeper pass prune much more.
		var order := range(root.size())
		order.sort_custom(func(a, b): return scores[a] > scores[b])
		var sorted_root: Array = []
		var sorted_scores: Array = []
		for i in order:
			sorted_root.append(root[i])
			sorted_scores.append(scores[i])
		root = sorted_root
		scores = sorted_scores
		if scores[0] >= WIN - 100:
			break
	var chosen := _pick_with_noise(root, scores, float(cfg["losowosc"]))
	var move: Dictionary = root[chosen]
	var after := _after_move(move["result"], duck, color, true, 0)
	return {
		"from": move["from"],
		"to": move["to"],
		"promote": move["promote"],
		"duck": after["duck"] if CardHooks.needs_extra_step_after_move(_cards) else NO_DUCK,
		"score": scores[chosen],
		"depth": depth_done,
		"nodes": _nodes,
	}

func _pick_with_noise(root: Array, scores: Array, noise: float) -> int:
	var best := 0
	if absi(scores[0]) >= WIN - 100:
		return best
	var best_value := -INF
	for i in root.size():
		if scores[i] < scores[0] - noise * 2.0:
			break
		# Equal search scores often just mean "this gain can wait a move" -
		# then take it now, before the horizon lets it slip away for good.
		var gained_now: float = (_evaluate(root[i]["result"], str(root[i]["color"])) - _root_eval) / 20.0
		var value: float = scores[i] + gained_now + _rng.randf_range(-noise, noise)
		if value > best_value:
			best_value = value
			best = i
	return best

# Score of `move` (made by `color`) from `color`'s point of view.
func _score_move(move: Dictionary, duck: Vector2i, color: String, depth: int, alpha: int, beta: int, ply: int) -> int:
	var after := _after_move(move["result"], duck, color, false, ply)
	if after.has("terminal"):
		return _terminal_score(int(after["terminal"]), ply)
	return -_search(move["result"], after["duck"], GameRules.other_color(color), depth - 1, -beta, -alpha, ply + 1)

func _terminal_score(outcome: int, ply: int) -> int:
	# outcome: 1 the mover won, -1 the mover lost, 0 draw. Sooner wins score higher.
	if outcome > 0:
		return WIN - ply
	if outcome < 0:
		return -WIN + ply
	return 0

func _search(pieces: Array, duck: Vector2i, color: String, depth: int, alpha: int, beta: int, ply: int) -> int:
	_nodes += 1
	if _may_abort and _nodes & 255 == 0 and Time.get_ticks_msec() > _deadline:
		_aborted = true
	if _aborted:
		return 0
	if depth <= 0:
		return _quiesce(pieces, duck, color, alpha, beta, ply, QUIESCENCE_DEPTH)
	var moves := _moves(pieces, duck, color, false)
	if moves.is_empty():
		if CardHooks.passes_when_stuck(_cards, color):
			return -_search(pieces, duck, GameRules.other_color(color), depth - 1, -beta, -alpha, ply + 1)
		return _no_moves_score(pieces, duck, color, ply)
	var best := -WIN * 2
	for move in moves:
		var score := _score_move(move, duck, color, depth, alpha, beta, ply)
		if _aborted:
			return 0
		if score > best:
			best = score
		if score > alpha:
			alpha = score
		if alpha >= beta:
			break
	return best

# Only captures (and promotions) past the horizon, so the search never stops
# in the middle of an exchange and misjudges a hanging piece.
func _quiesce(pieces: Array, duck: Vector2i, color: String, alpha: int, beta: int, ply: int, left: int) -> int:
	_nodes += 1
	var stand_pat := _evaluate(pieces, color)
	if stand_pat >= beta or left <= 0:
		return stand_pat
	alpha = maxi(alpha, stand_pat)
	for move in _moves(pieces, duck, color, true):
		var after := _after_move(move["result"], duck, color, false, ply)
		var score: int
		if after.has("terminal"):
			score = _terminal_score(int(after["terminal"]), ply)
		else:
			score = -_quiesce(move["result"], after["duck"], GameRules.other_color(color), -beta, -alpha, ply + 1, left - 1)
		if score >= beta:
			return score
		alpha = maxi(alpha, score)
	return alpha

func _no_moves_score(pieces: Array, duck: Vector2i, color: String, ply: int) -> int:
	# `color` is to move and cannot: stalemated (pat_win may hand that win to
	# either side). There is no mate - a hanging king is simply taken.
	var winner := CardHooks.stalemate_winner(_cards, color)
	if winner.is_empty():
		return 0
	return WIN - ply if winner == color else -WIN + ply

# What main.gd does once a move has landed: card win conditions, the duck,
# and the bare-kings draw. Mate and stalemate show up as "no moves" at the
# next node instead.
func _after_move(pieces: Array, duck: Vector2i, mover: String, careful_duck: bool, ply: int) -> Dictionary:
	var winner := GameRules.king_capture_winner(pieces, _cards)
	if winner.is_empty():
		winner = CardHooks.win_condition_winner(_cards, pieces, _board, mover, ply != _kat_grace_ply)
	if not winner.is_empty():
		return {"terminal": 1 if winner == mover else -1, "duck": duck}
	if CardHooks.needs_extra_step_after_move(_cards):
		duck = _place_duck(pieces, duck, mover, careful_duck)
	if GameRules.is_dead_position(pieces, _cards):
		return {"terminal": 0, "duck": duck}
	return {"duck": duck}

# duck_chess: the duck goes on an empty square other than its current one,
# never leaving the mover's own king in check. Inside the search it simply
# crowds the enemy's last king; for the move actually played it picks the
# square that leaves the opponent the fewest legal moves.
func _place_duck(pieces: Array, duck: Vector2i, mover: String, careful: bool) -> Vector2i:
	var opponent := GameRules.other_color(mover)
	var enemy_king := _last_king(pieces, opponent)
	var best := duck
	var best_value := INF
	for square in _board:
		if square == duck or GameRules.piece_index_at(pieces, square) != -1:
			continue
		var value: float
		if careful:
			value = _moves(pieces, square, opponent, false).size()
		elif enemy_king != NO_DUCK:
			value = Vector2(square - enemy_king).length()
		else:
			value = Vector2(square).distance_to(_center)
		if value < best_value:
			best_value = value
			best = square
	return best

func _last_king(pieces: Array, color: String) -> Vector2i:
	if GameRules.king_count(pieces, color) != 1:
		return NO_DUCK
	for piece in pieces:
		if str(piece["type"]) == "K" and str(piece["color"]) == color:
			return Vector2i(int(piece["x"]), int(piece["y"]))
	return NO_DUCK

# Every legal move of `color` (or just captures and promotions), best guesses
# first: big captures by small pieces, then promotions.
func _moves(pieces: Array, duck: Vector2i, color: String, noisy_only: bool) -> Array:
	var moves: Array = []
	var edge := GameRules.edge_row(_board, color) if not _board.is_empty() else 0
	var wall_done := false
	for index in pieces.size():
		var piece: Dictionary = pieces[index]
		if str(piece["color"]) != color:
			continue
		var type := str(piece["type"])
		if type == GameRules.WALL:
			# One segment speaks for the whole wall - the others would only
			# repeat the same moves.
			if not wall_done:
				wall_done = true
				_wall_moves(pieces, duck, index, noisy_only, moves)
			continue
		var from := Vector2i(int(piece["x"]), int(piece["y"]))
		var swaps := CardHooks.piece_swaps_on_contact(_cards, piece)
		for target in GameRules.pseudo_moves(pieces, _board, index, _cards, duck):
			var victim := GameRules.piece_index_at(pieces, target)
			var captured := 0
			if victim != -1 and not swaps and str(pieces[victim]["color"]) != color:
				captured = int(PIECE_VALUES.get(str(pieces[victim]["type"]), 100))
				if str(pieces[victim]["type"]) == "K" and GameRules.king_count(pieces, str(pieces[victim]["color"])) == 1:
					captured = KING_CAPTURE_ORDER # the game itself - look at it first
			var promotes := type == "P" and target.y == edge
			if noisy_only and captured == 0 and not promotes:
				continue
			var result := GameRules.move_result(pieces, _board, index, target, _cards, duck)
			if result.is_empty():
				continue
			var order := captured * 10 - int(PIECE_VALUES.get(type, 100)) / 10 if captured > 0 else -10000
			if promotes:
				for promotion in PROMOTIONS:
					var promoted: Array = result if promotion == PROMOTIONS[0] else result.duplicate(true)
					promoted[GameRules.piece_index_at(promoted, target)]["type"] = promotion
					moves.append({"from": from, "to": target, "promote": promotion, "result": promoted,
						"order": order + int(PIECE_VALUES[promotion]) * 5})
			else:
				moves.append({"from": from, "to": target, "promote": "", "result": result, "order": order})
	moves.sort_custom(func(a, b): return a["order"] > b["order"])
	return moves

# The wall's moves, judged by everything it would crush at once.
func _wall_moves(pieces: Array, duck: Vector2i, index: int, noisy_only: bool, moves: Array) -> void:
	var from := Vector2i(int(pieces[index]["x"]), int(pieces[index]["y"]))
	for target in GameRules.pseudo_moves(pieces, _board, index, _cards, duck):
		var result := GameRules.move_result(pieces, _board, index, target, _cards, duck)
		if result.is_empty():
			continue
		var captured := 0
		if result.size() < pieces.size():
			var left := {}
			for piece in result:
				left[Vector2i(int(piece["x"]), int(piece["y"]))] = true
			for piece in pieces:
				if str(piece["type"]) != GameRules.WALL and not left.has(Vector2i(int(piece["x"]), int(piece["y"]))):
					captured += int(PIECE_VALUES.get(str(piece["type"]), 100))
			if not GameRules.king_capture_winner(result, _cards).is_empty():
				captured = KING_CAPTURE_ORDER
		if noisy_only and captured == 0:
			continue
		moves.append({"from": from, "to": target, "promote": "", "result": result,
			"order": captured * 10 - 50 if captured > 0 else -10000})

# Static evaluation from `color`'s point of view, in hundredths of a pawn.
func _evaluate(pieces: Array, color: String) -> int:
	var score := 0
	var king_counts := {"b": GameRules.king_count(pieces, "b"), "c": GameRules.king_count(pieces, "c")}
	for piece in pieces:
		var side := str(piece["color"])
		var type := str(piece["type"])
		var square := Vector2(int(piece["x"]), int(piece["y"]))
		var value := 0
		if CardHooks.is_piece_neutralized(_cards, piece):
			value = 0
		elif type == "K":
			# The last king is the game itself (mate is scored separately);
			# spare kings are ordinary, capturable material.
			value = int(PIECE_VALUES["K"]) if int(king_counts[side]) > 1 else 0
			if CardRegistry.has(_cards, side, "racing_kings"):
				value += _rows_towards_edge(square, side) * 70
		else:
			value = int(PIECE_VALUES.get(type, 100))
			if type == "P":
				value += _rows_towards_edge(square, side) * 10
			elif type == "S" or type == "G":
				value -= int(square.distance_to(_center) * 8.0)
		score += value if side == color else -value
	return score

func _rows_towards_edge(square: Vector2, side: String) -> int:
	var edge := GameRules.edge_row(_board, side)
	var far := GameRules.edge_row(_board, GameRules.other_color(side))
	return absi(far - edge) - absi(edge - int(square.y))

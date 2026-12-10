class_name CardRegistry
extends RefCounted

# One small, data-first registry.  Rules code only asks about card ids/hooks,
# which keeps future cards out of the UI and networking layers.
const NONE := ""
const CARDS := {
	"pat_win": {"name": "Pat to wygrana", "description": "Gdy przeciwnik ma pat, wygrywasz.", "hooks": ["stalemate"]},
	"racing_kings": {"name": "Wyścig królów", "description": "Doprowadź króla do przeciwległej krawędzi planszy.", "hooks": ["win_condition"]},
	"indestructible_pawns": {"name": "Niezniszczalne piony", "description": "Wszystkie piony są nieruchome, nie atakują i nie mogą być bite.", "hooks": ["moves", "capture", "attacks"]},
	"duck_chess": {"name": "Kacze szachy", "description": "Po ruchu figury ustaw kaczkę na wolnym polu.", "hooks": ["blocked_squares", "after_move"]},
	"check_adds_tile": {"name": "Szach daje pole", "description": "Szach - postawienie ostatniego króla przeciwnika pod biciem - daje dodatkowe pole.", "hooks": ["after_move"]},
	"knight_swap": {"name": "Zamiana skoczkiem", "description": "Skoczek zamienia się miejscami z dowolną figurą (własną lub wroga) zamiast ją bić - więc nigdy nie zbija też króla.", "hooks": ["moves", "capture", "attacks"]},
	"bouncing_bishop": {"name": "Odbijający się goniec", "description": "Goniec odbija się od krawędzi planszy i od niezniszczalnych figur zamiast się zatrzymywać - ale tylko raz na ruch.", "hooks": ["moves"]},
	"castling": {"name": "Roszada", "description": "Król i wieża tego samego koloru w jednej linii (bez figur między nimi) mogą się roszować w dowolnym momencie, bez limitu i bez względu na wcześniejsze ruchy.", "hooks": ["moves"]},
	"double_step_pawns": {"name": "Piony na dwa pola", "description": "Piony mogą ruszać się o dwa pola do przodu przy każdym ruchu.", "hooks": ["moves"]},
	"omni_pawns": {"name": "Wszechkierunkowe piony", "description": "Piony mogą ruszać się o jedno pole w dowolną stronę (góra/dół/lewo/prawo), ale nadal biją tylko po skosie do przodu.", "hooks": ["moves"]},
	"board_hole": {"name": "Dziura w planszy", "description": "Na klawisz X zamieniasz jedno wolne pole w trwałą, niezniszczalną dziurę — przeciwieństwo dokładania pola. Masz jedną dziurę na mecz.", "hooks": ["blocked_squares"]},
	"board_10x10": {"name": "Wielka plansza", "description": "Plansza może zostać rozszerzona aż do 10×10 zamiast standardowego 8×8.", "hooks": ["board_bounds"]},
	"tower_breaker": {"name": "Łamacz wież", "description": "Twoja wieża potrafi niszczyć niezniszczalne figury - pierwsze starcie tylko je pęka (wieża zatrzymuje się pole wcześniej), dopiero drugie je faktycznie niszczy.", "hooks": ["capture"]},
}

# Boss-only rule sets. They work through the same hooks as cards, but are
# never offered in loadouts, the sandbox or online - all_ids() skips them.
const BOSS_CARDS := {
	"boss_mur": {"name": "Mur", "description": "Cztery wieże złączone w jeden mur: suną razem i miażdżą wszystko, na czym staną. Zbij wszystkie 4 części, zanim zostanie ci sam król.", "hooks": ["win_condition", "stalemate", "pass"]},
	"boss_kat": {"name": "Kat", "description": "Dwa skoczki-katy, bez pionów i bez króla. Zaczynają pierwsze. Od twojej drugiej tury: jeśli na koniec twojej tury któryś kat nie jest atakowany, ścina twojego króla - musisz trzymać oba pod atakiem. Zbij oba, żeby wygrać. Przegrywasz też, gdy zostanie ci sam król.", "hooks": ["win_condition", "stalemate"]},
	"boss_goniec_kolorow": {"name": "Goniec Kolorów", "description": "Dwa gońce, jeden na białych, drugi na czarnych polach, bez króla. Przed każdym ruchem moneta zamraża wszystkie białe albo wszystkie czarne pola: nie można na nie wejść, zejść z nich, przejść przez nie ani bić na nich. Kto nie ma ruchu, czeka na następny rzut. Zbij oba gońce. Przegrywasz, gdy zostanie ci sam król.", "hooks": ["win_condition", "stalemate", "pass", "blocked_squares"]},
	"boss_horda": {"name": "Horda", "description": "Dwanaście pionów w dwóch pełnych rzędach, bez króla. Bicie pionem nie usuwa twoich figur - zamienia je w kolejne piony hordy. Zbij wszystkie piony, żeby wygrać. Przegrywasz, gdy zostanie ci sam król.", "hooks": ["win_condition", "capture"]},
}

static func all_ids() -> Array[String]:
	var ids: Array[String] = []
	for id in CARDS:
		ids.append(id)
	return ids

static func is_valid(id: String) -> bool:
	return id.is_empty() or CARDS.has(id)

static func display_name(id: String) -> String:
	return str(CARDS.get(id, BOSS_CARDS.get(id, {})).get("name", "Brak karty"))

static func description(id: String) -> String:
	return str(CARDS.get(id, BOSS_CARDS.get(id, {})).get("description", "Bez aktywnej karty."))

static func has(cards: Dictionary, color: String, id: String) -> bool:
	# Sandbox can enable several independent cards per side.
	if cards.get(color) is Array:
		return id in cards[color]
	return str(cards.get(color, "")) == id

static func any_has(cards: Dictionary, id: String) -> bool:
	return has(cards, "b", id) or has(cards, "c", id)

# Card id pairs that must never both be active in the same match. Each entry
# is a 2-element Array of ids; order does not matter. Empty for now — none of
# the current cards conflict, but a match can be rejected before it starts by
# listing a pair here without touching any rules/UI/network call sites.
const INCOMPATIBLE_PAIRS: Array = []

static func is_compatible(white_id: String, black_id: String) -> bool:
	if white_id.is_empty() or black_id.is_empty() or white_id == black_id:
		return true
	for pair in INCOMPATIBLE_PAIRS:
		if (pair[0] == white_id and pair[1] == black_id) or (pair[0] == black_id and pair[1] == white_id):
			return false
	return true

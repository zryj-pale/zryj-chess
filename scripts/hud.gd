extends CanvasLayer

@onready var bialy_label: Label = $BialyLabel
@onready var czarny_label: Label = $CzarnyLabel
@onready var cards_label: Label = $CardsLabel
@onready var tura_label: Label = $TuraLabel

const AKTYWNY_KOLOR := Color.WHITE
const NIEAKTYWNY_KOLOR := Color(0.55, 0.55, 0.55)
const NAZWY_STRON := {"b": "Białe", "c": "Czarne"}

func _process(_delta: float) -> void:
	var main = get_tree().get_first_node_in_group("game_main")
	if not main:
		return
	if main.sandbox:
		visible = true
		bialy_label.text = ""
		czarny_label.text = ""
		bialy_label.modulate = AKTYWNY_KOLOR
		czarny_label.modulate = AKTYWNY_KOLOR
		tura_label.text = "Sandbox — bez tur"
		cards_label.text = "Aktywne karty: Białe %d · Czarne %d" % [main.active_cards["b"].size(), main.active_cards["c"].size()]
		return
	# The coin toss sets kolor_posuniecia only once it lands, but this HUD
	# draws above that whole presentation (see PROJECT_KNOWLEDGE.md), so
	# staying visible before coin_finished showed the "b" default as if the
	# toss had already decided it - and, online, each side reaches
	# coin_finished at a different real time (the host resolves instantly,
	# the guest only after replaying the throw), so the two screens briefly
	# disagreed. Hiding the whole HUD until the toss is truly over avoids both.
	if not main.coin_finished:
		visible = false
		return
	visible = true
	var na_ruchu := str(main.kolor_posuniecia)
	bialy_label.text = _wiersz_strony(main, "b")
	czarny_label.text = _wiersz_strony(main, "c")
	bialy_label.modulate = AKTYWNY_KOLOR if na_ruchu == "b" else NIEAKTYWNY_KOLOR
	czarny_label.modulate = AKTYWNY_KOLOR if na_ruchu == "c" else NIEAKTYWNY_KOLOR
	tura_label.text = "Ruch: " + _nazwa_strony(main, na_ruchu)
	# Each player's nickname hashes to their own colour (see
	# PozycjaOsobista.nickname_color), the same one tinting the background -
	# so whose turn it is reads at a glance without parsing any text.
	tura_label.modulate = main.player_colors.get(na_ruchu, Color.WHITE)
	if main.game_finished:
		# The final position stays on screen under the result bar.
		tura_label.text = "Koniec partii"
		tura_label.modulate = AKTYWNY_KOLOR
	cards_label.text = "Białe: " + CardRegistry.display_name(str(main.active_cards.get("b", ""))) \
		+ "\nCzarne: " + CardRegistry.display_name(str(main.active_cards.get("c", "")))
	if main.duck_pending:
		cards_label.text += "\nUstaw kaczkę, aby zakończyć turę."

func _nazwa_strony(main, kolor: String) -> String:
	var nick := str(main.player_nicknames.get(kolor, ""))
	var nazwa := str(NAZWY_STRON.get(kolor, kolor))
	return nazwa if nick.is_empty() else "%s (%s)" % [nazwa, nick]

# "▶" marks the side to move, on top of the brightness difference - the
# counters themselves stay readable for both sides either way.
func _wiersz_strony(main, kolor: String) -> String:
	var prefiks := "▶ " if str(main.kolor_posuniecia) == kolor else "   "
	var pola: int = main.bialy_tiles if kolor == "b" else main.czarny_tiles
	var wiersz := "%s%s — pola: %d" % [prefiks, _nazwa_strony(main, kolor), pola]
	# The hole counter only makes sense for a side actually holding
	# board_hole; showing "dziury: 0" for them is the point (it says the one
	# hole is already spent), showing it for everyone else is just noise.
	if CardHooks.starting_holes(main.active_cards, kolor) > 0:
		var dziury: int = main.bialy_holes if kolor == "b" else main.czarny_holes
		wiersz += " · dziury: %d" % dziury
	return wiersz

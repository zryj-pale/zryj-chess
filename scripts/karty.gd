extends Control

# Card collection screen. Pagination is sized for a large future collection
# (8 cards per page in a 4x2 grid) even though only a handful of cards exist
# today - adding cards to CardRegistry never requires touching this screen,
# pages are derived purely from CardRegistry.all_ids().size(). The grid also
# sits in a vertical-only ScrollContainer so a page that still doesn't fit a
# short window scrolls instead of pushing the header/footer buttons
# off-screen.
const CARDS_PER_PAGE := 8
const GRID_COLUMNS := 4
const CARD_SIZE := Vector2(108, 144) # 3:4 aspect ratio

@onready var grid: GridContainer = $Margin/VBox/GridScroll/GridPad/Grid
@onready var page_label: Label = $Margin/VBox/Footer/PageLabel
@onready var prev_button: Button = $Margin/VBox/Footer/PrevButton
@onready var next_button: Button = $Margin/VBox/Footer/NextButton
@onready var back_button: Button = $Margin/VBox/Header/BackButton
@onready var no_card_button: Button = $Margin/VBox/NoCardButton

# Opened over the position editor that itself sits over a finished match
# (see ustawianie.gd): going back closes this overlay instead of loading the
# editor scene, which would drop the match behind it.
signal powrot
var nad_meczem := false

var current_page := 0
var card_buttons: Dictionary = {}

func _ready() -> void:
	Muzyka.graj("kreator")
	grid.columns = GRID_COLUMNS
	back_button.pressed.connect(_on_back_pressed)
	prev_button.pressed.connect(_on_prev_pressed)
	next_button.pressed.connect(_on_next_pressed)
	no_card_button.pressed.connect(_on_no_card_pressed)
	_render_page()

func _on_no_card_pressed() -> void:
	PozycjaOsobista.wybrana_karta = ""
	_refresh_selection()

func _total_pages() -> int:
	var count := CardRegistry.all_ids().size()
	return maxi(1, ceili(float(count) / float(CARDS_PER_PAGE)))

func _on_prev_pressed() -> void:
	if current_page > 0:
		current_page -= 1
		_render_page()

func _on_next_pressed() -> void:
	if current_page < _total_pages() - 1:
		current_page += 1
		_render_page()

func _render_page() -> void:
	for child in grid.get_children():
		child.queue_free()
	card_buttons.clear()
	var ids := CardRegistry.all_ids()
	var start := current_page * CARDS_PER_PAGE
	var end := mini(start + CARDS_PER_PAGE, ids.size())
	for i in range(start, end):
		var id: String = ids[i]
		var button := _make_card_button(id)
		grid.add_child(button)
		card_buttons[id] = button
	var total_pages := _total_pages()
	page_label.text = "Strona %d/%d" % [current_page + 1, total_pages]
	prev_button.disabled = current_page <= 0
	next_button.disabled = current_page >= total_pages - 1
	_refresh_selection()

func _make_card_button(id: String) -> Button:
	var button := Button.new()
	button.custom_minimum_size = CARD_SIZE
	button.toggle_mode = true
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.text = CardRegistry.display_name(id) + "\n\n" + CardRegistry.description(id)
	button.add_theme_font_size_override("font_size", 11)
	# Tilts hard and catches a sheen on hover (see ui_efekty.gd).
	button.set_meta("karta", true)
	var zloto := Color(0.82, 0.66, 0.32)
	button.add_theme_stylebox_override("normal", _styl_karty(Color(0.13, 0.12, 0.18), zloto.darkened(0.35), 2, Color(0, 0, 0, 0.45)))
	button.add_theme_stylebox_override("hover", _styl_karty(Color(0.17, 0.15, 0.23), zloto, 2, Color(0, 0, 0, 0.55)))
	button.add_theme_stylebox_override("pressed", _styl_karty(Color(0.22, 0.18, 0.12), zloto.lightened(0.3), 3, Color(1.0, 0.8, 0.35, 0.55)))
	button.add_theme_stylebox_override("hover_pressed", _styl_karty(Color(0.25, 0.2, 0.13), zloto.lightened(0.4), 3, Color(1.0, 0.8, 0.35, 0.7)))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for stan in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(stan, Color(0.92, 0.88, 0.8))
	for stan in ["font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(stan, Color(1.0, 0.93, 0.7))
	button.pressed.connect(_on_card_pressed.bind(id))
	return button

func _styl_karty(tlo: Color, ramka: Color, grubosc: int, cien: Color) -> StyleBoxFlat:
	var styl := StyleBoxFlat.new()
	styl.bg_color = tlo
	styl.border_color = ramka
	styl.set_border_width_all(grubosc)
	styl.set_corner_radius_all(10)
	styl.shadow_color = cien
	styl.shadow_size = 8
	styl.shadow_offset = Vector2(0, 3)
	styl.set_content_margin_all(8)
	return styl

func _on_card_pressed(id: String) -> void:
	PozycjaOsobista.wybrana_karta = "" if PozycjaOsobista.wybrana_karta == id else id
	_refresh_selection()

func _refresh_selection() -> void:
	no_card_button.button_pressed = PozycjaOsobista.wybrana_karta.is_empty()
	for id in card_buttons:
		var button: Button = card_buttons[id]
		button.button_pressed = PozycjaOsobista.wybrana_karta == id

func _on_back_pressed() -> void:
	if nad_meczem:
		PozycjaOsobista.save_loadouts()
		powrot.emit()
		return
	get_tree().change_scene_to_file("res://scenes/ustawianie.tscn")

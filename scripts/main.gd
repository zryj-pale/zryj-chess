extends Node2D

# The board is 3D content, but everything else in this scene (HUD, the
# animated menu background, the promotion/loadout pickers) is plain 2D and
# needs to stay layerable with z_index the normal way - 2D CanvasItems always
# draw on top of ANY 3D World content in a shared viewport, with no way to
# put one "behind" the other. So the 3D board lives inside its own
# SubViewport, displayed through a fullscreen SubViewportContainer, which is
# itself just an ordinary CanvasItem the 2D background/HUD can layer against.
@onready var board_container: SubViewportContainer = $BoardViewportContainer
@onready var board_viewport: SubViewport = $BoardViewportContainer/BoardViewport
@onready var board_root: Node3D = $BoardViewportContainer/BoardViewport/BoardRoot
@onready var camera_rig: Node3D = $BoardViewportContainer/BoardViewport/CameraRig
@onready var camera: Camera3D = $BoardViewportContainer/BoardViewport/CameraRig/Camera3D

const TILE_SIZE_3D := 1.0
const PIECE_Y := TILE_SIZE_3D * 0.5 # lifts pieces/marker so they stand on the tile plane instead of poking through it
# How close (along its route) a capturing piece gets before its sprite starts
# to cover the captured one.
const CAPTURE_OVERLAP_DISTANCE := TILE_SIZE_3D * 1.0
const Dym := preload("res://scripts/dym.gd")
const PIECE_HEIGHT := TILE_SIZE_3D # a billboard piece is one tile tall; the camera has to keep its top in frame too
const CAMERA_TILT_DEG := 55.0 # degrees down from horizontal - the "old 3D game" angled look
const CAMERA_MIN_DISTANCE := 1.0
const CAMERA_FRAMING_MARGIN := 1.05 # extra breathing room so the board doesn't touch the viewport edges
const INVALID_POLE := Vector2i(-9999, -9999)

enum Stany { IDLE, GRAB, SELECT, PLACEMENT, DUCK, PROMOTION, HOLE_PLACEMENT }
const OKNO = preload("res://scenes/okno_rzutu.tscn")
const DUCK_TEXTURE = preload("res://assets/duck.png")
const MAIN_MENU_BACKGROUND = preload("res://scenes/tlo_ekranu_glownego.tscn")
const MATERIAL_VALUES := {"P": 1, "S": 2, "G": 2, "W": 4, "H": 6, "K": 6, "M": 4}
# Local -> Boss fight. The player always takes white at the bottom; the boss
# plays black (as bot_color) with its own army and its own boss card, which
# carries its special rules. "army": "mirror" fields the player's own
# loadout, flipped to the top.
const BOSSES := [
	{"name": "Bot", "card": "", "army": "mirror", "music": "beat3", "tiles": 2,
		"description": "Zwykłe figury - twoje własne, w lustrzanym ustawieniu. Przewagę bierze z liczenia ruchów naprzód."},
	{"name": "Mur", "card": "boss_mur", "music": "termofor", "tiles": 3,
		"army": [["M", Vector2i(2, 1)], ["M", Vector2i(3, 1)], ["M", Vector2i(4, 1)], ["M", Vector2i(5, 1)]],
		"description": "Cztery wieże złączone w jeden mur. Suną razem jak wieża i miażdżą wszystko, na czym staną. Zbij wszystkie 4 części - przegrywasz, gdy zostanie ci sam król albo gdy nie masz ruchu."},
	# Two executioners and nothing else - both must be kept under attack.
	{"name": "Kat", "card": "boss_kat", "music": "termofor", "tiles": 3,
		"army": [["S", Vector2i(2, 1)], ["S", Vector2i(5, 1)]],
		"description": "Dwa skoczki-katy, bez pionów. Zaczynają pierwsze. Od twojej drugiej tury na koniec każdej z nich musisz atakować OBA katy, inaczej nieatakowany ścina twojego króla. Zbij oba - przegrywasz też, gdy zostanie ci sam król."},
	# One bishop on each square colour: (3,1) is light, (4,1) dark.
	{"name": "Goniec Kolorów", "card": "boss_goniec_kolorow", "music": "termofor", "tiles": 4,
		"army": [["G", Vector2i(3, 1)], ["G", Vector2i(4, 1)]],
		"description": "Dwa gońce - jeden na białych, drugi na czarnych polach. Przed każdym ruchem moneta zamraża wszystkie białe albo wszystkie czarne pola: nie można na nie wejść, zejść z nich ani przez nie przejść. Zbij oba gońce - przegrywasz, gdy zostanie ci sam król."},
	# Two full rows of pawns, no king.
	{"name": "Horda", "card": "boss_horda", "music": "termofor", "tiles": 2,
		"army": [["P", Vector2i(1, 2)], ["P", Vector2i(2, 2)], ["P", Vector2i(3, 2)], ["P", Vector2i(4, 2)], ["P", Vector2i(5, 2)], ["P", Vector2i(6, 2)], ["P", Vector2i(1, 1)], ["P", Vector2i(2, 1)], ["P", Vector2i(3, 1)], ["P", Vector2i(4, 1)], ["P", Vector2i(5, 1)], ["P", Vector2i(6, 1)]],
		"description": "Dwanaście pionów w dwóch pełnych rzędach, bez króla. Ich bicie nie usuwa twoich figur - zamienia je w kolejne piony hordy. Zbij wszystkie - przegrywasz, gdy zostanie ci sam król."},
]
const PROMOTION_CHOICES := ["H", "W", "G", "S"]
const PROMOTION_LABELS := {"H": "Hetman", "W": "Wieża", "G": "Goniec", "S": "Skoczek"}
# Green would be the chess convention, but these have to stay legible on BOTH
# the light and the dark plate, which are close enough in tone that a subtle
# tint would wash out on one of them.
const MOVE_HINT_COLOR := Color(0.2, 0.62, 1.0, 0.62)
const CAPTURE_HINT_COLOR := Color(1.0, 0.25, 0.2, 0.66)
const PLACE_HINT_COLOR := Color(1.0, 0.82, 0.2, 0.6)
const HINT_Y := 0.02 # a hair above the tile plane, so the quad wins the depth test
const HINT_SIZE := 0.88 # slightly inset, so neighbouring hints stay visually separate
# boss_goniec_kolorow: the icy sheet over a frozen square. It sits just under
# the move hints so those still read on top of it.
const FROZEN_COLOR := Color(0.55, 0.85, 1.0, 0.5)
const FROZEN_Y := 0.012
const FROZEN_SIZE := 0.96
const HINT_KEY_STALE := "!stale" # sentinel _hint_signature() can never return
# Seconds the final position shows on its own before the result bar appears
# (counted from the end of the last slide).
const RESULT_DELAY := 0.5
# How long the executed king's explosion plays before the result bar shows.
const KING_EXPLOSION_TIME := 1.6
# The red edge flash when a move would leave the own king hanging.
const KING_WARNING_SHADER := preload("res://shaders/winieta_ostrzezenia.gdshader")
const KING_WARNING_TIME := 0.45

var stan := Stany.IDLE
var figury: Array = []
var dostepne_pola: Array[Vector2i] = []
var tiles: Dictionary = {} # Vector2i -> BoardTile, mirrors dostepne_pola visually
var move_hint_material: StandardMaterial3D
var capture_hint_material: StandardMaterial3D
var place_hint_material: StandardMaterial3D
var hints: Array[MeshInstance3D] = []
# What the currently drawn hints describe. Recomputing legal targets means
# running the rules engine once per candidate square, so it only happens when
# this changes - not every frame.
var _hint_key := ""
var chwycona = null
# Where a hand-dropped piece was released (Vector3), until its move consumes it.
var _drop_visual = null
var wybrana = null
var poczatkowe_pole := Vector2i.ZERO
var kolor_posuniecia := "b"
var my_color := ""
var bialy_tiles: int = PozycjaOsobista.TILE_COUNT
var czarny_tiles: int = PozycjaOsobista.TILE_COUNT
var game_finished := false
var input_enabled := false
var coin_window = null
var coin_finished := false
var queued_board_actions: Array[Dictionary] = []
var _prev_mouse_pressed := false
var active_cards := {"b": "", "c": ""}
var duck_position := Vector2i(-99, -99)
var duck_pending := false
var duck_marker: Sprite3D
var promotion_pending := false
var promotion_figure = null
var promotion_picker: Control
var match_background = null
var player_nicknames := {"b": "", "c": ""}
var player_colors := {"b": Color.WHITE, "c": Color.WHITE}
var board_flipped := false
var white_loadout_choice := 0
var black_loadout_choice := 0
var board_min := 0 # 0..7 by default; board_10x10 widens this to -1..8
var board_max := 7
var bialy_holes := 0
var czarny_holes := 0
var holes: Array[Vector2i] = []
var sandbox := false
var sandbox_rules := false
var sandbox_piece := ""
var sandbox_color := "b"
var sandbox_ui: CanvasLayer
# Local versus only: the colour a boss (SilnikBota) plays, "" for none. It
# thinks on its own thread and then plays through the same ruch()/promotion/
# duck paths a human does, so animations, sounds and game-end checks match.
var bot_color := ""
var bot_osobowosc := {}
var _bot_thread: Thread
# The [from, to] a warning just stopped (see ruch()) - trying it again plays it.
var _warned_move: Array = []
# Set by ruch() when it refused only to warn, so callers skip the "forbidden" sound.
var move_was_warned := false
var king_warning: ColorRect
# The boss's own track (BOSSES[...]["music"]); empty plays the match playlist.
var boss_music := ""
# The fight being played, so the result bar can offer the same one again;
# empty outside boss fights.
var boss_fight_setup := {}
# boss_kat: true until the player's first move has landed - Kat opens the
# fight and that first reply doesn't trigger the execution.
var _kat_grace := false
# Extra seconds the result bar waits, e.g. for the king's explosion to play.
var _extra_result_delay := 0.0
var frozen_material: StandardMaterial3D
var frozen_overlays: Array[MeshInstance3D] = []
var _king_warning_tween: Tween

func _unhandled_input(event: InputEvent) -> void:
	if not sandbox or Ustawienia.is_open() or promotion_pending or sandbox_ui.blocks_board():
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		sandbox_remove_at(_pole_pod_myszka())
		get_viewport().set_input_as_handled()

func sandbox_remove_at(pole: Vector2i) -> void:
	if not sandbox:
		return
	_cancel_grab()
	var target = stoi_figura(pole)
	if target:
		zbicie(target)
	if pole == duck_position:
		duck_position = Vector2i(-99, -99)
		duck_marker.hide()
	_refresh_match_tint()
	odswiez_podpowiedzi()

func sandbox_set_card(color: String, id: String, enabled: bool) -> void:
	if not sandbox or color not in ["b", "c"] or not CardRegistry.CARDS.has(id):
		return
	_cancel_grab()
	if enabled and id not in active_cards[color]:
		active_cards[color].append(id)
	elif not enabled:
		active_cards[color].erase(id)
	board_min = CardHooks.board_min(active_cards)
	board_max = CardHooks.board_max(active_cards)
	# Preserve edited outer squares when disabling the expansion card.
	if not CardRegistry.any_has(active_cards, "duck_chess"):
		duck_position = Vector2i(-99, -99)
		duck_marker.hide()
	_center_camera()
	odswiez_podpowiedzi()

func _ready() -> void:
	sandbox = PozycjaOsobista.local_sandbox and not NetworkManager.is_online
	PozycjaOsobista.local_sandbox = false
	var boss_fight: bool = PozycjaOsobista.local_boss and not NetworkManager.is_online
	PozycjaOsobista.local_boss = false
	var boss_retry: Dictionary = PozycjaOsobista.boss_retry
	PozycjaOsobista.boss_retry = {}
	add_to_group("game_main")
	_add_menu_background()
	_init_tile_materials()
	BoardTile.setup_board(board_viewport, board_root)
	generacja_pol(6)
	_on_window_resized()
	get_viewport().size_changed.connect(_on_window_resized)
	# Pays a tile collapse's one-time setup now, so the first hole of the
	# match doesn't hitch.
	if not tiles.is_empty():
		tiles.get(Vector2i(3, 3), tiles.values()[0]).warm_up_collapse()
	_create_duck_marker()
	_create_promotion_picker()
	get_viewport().size_changed.connect(func(): _center_screen_control(promotion_picker, Vector2(300, 70)))
	if NetworkManager.is_online:
		my_color = "b" if NetworkManager.is_host else "c"
		# White already renders with its home rows at the bottom by default;
		# only the guest (black) needs its own view mirrored so its own side
		# is always at the bottom of ITS screen. Local play (my_color == "")
		# is shared by both players on one screen, so it never flips.
		board_flipped = my_color == "c"
		active_cards = {"b": NetworkManager.white_card, "c": NetworkManager.black_card}
		player_nicknames = {"b": NetworkManager.white_nickname, "c": NetworkManager.black_nickname}
		_apply_active_cards_setup()
		NetworkManager.action_received.connect(_on_network_action)
		NetworkManager.player_disconnected.connect(_on_player_disconnected)
		_poloz_pola_startowe(NetworkManager.white_tiles, "b")
		_poloz_pola_startowe(NetworkManager.black_tiles, "c")
		ustawienie_z_pozycji(NetworkManager.white_pieces, NetworkManager.black_pieces)
		_refresh_player_colors()
		_refresh_match_tint()
		start_online_match()
	elif sandbox:
		active_cards = {"b": [], "c": []}
		player_nicknames = {"b": PozycjaOsobista.nickname, "c": PozycjaOsobista.nickname}
		_refresh_player_colors()
		_refresh_match_tint()
		input_enabled = true
		_play_match_music()
		sandbox_ui = preload("res://scripts/sandbox_panel.gd").new()
		sandbox_ui.game = self
		add_child(sandbox_ui)
	elif not boss_retry.is_empty() and not NetworkManager.is_online:
		white_loadout_choice = int(boss_retry["loadout"])
		_begin_boss_fight(int(boss_retry["boss"]), white_loadout_choice)
	elif boss_fight:
		_show_boss_picker()
	else:
		_show_loadout_picker()

# Board size (board_10x10) and hole allowance (board_hole) depend on which
# cards are active, so this only runs once active_cards is actually known -
# right away for online, or once the local loadout picker's choice is made.
func _apply_active_cards_setup() -> void:
	board_min = CardHooks.board_min(active_cards)
	board_max = CardHooks.board_max(active_cards)
	_center_camera()
	bialy_holes = CardHooks.starting_holes(active_cards, "b")
	czarny_holes = CardHooks.starting_holes(active_cards, "c")

# Anchor percentages (0.5 = center) only resolve correctly once a Control is
# actually inside the tree with a settled size - for one built and added at
# runtime (the loadout and promotion pickers) that can be stale/wrong on the
# first frame, same class of problem control.gd already works around for the
# coin-toss overlay. Sidestep it entirely: leave anchors at their 0 default
# and set position/size directly from the actual viewport rect.
func _center_screen_control(control: Control, size: Vector2) -> void:
	control.size = size
	control.position = ((get_viewport_rect().size - size) / 2.0).round()

# A Control parented to a Node2D anchors against an EMPTY rect, so "full
# rect" anchors silently collapse the container to 0x0 and none of the board
# is ever drawn - the same trap _center_screen_control() works around for the
# runtime-built pickers. Size the container by hand instead; its `stretch`
# then keeps the SubViewport (and with it the Camera3D's aspect ratio) matched
# to the container. Viewport3D.fit_to_pixels() is what decides how big that
# actually is in pixels, and why it is not simply the 2D size.
func _on_window_resized() -> void:
	var area := Rect2(Vector2.ZERO, get_viewport_rect().size)
	if sandbox:
		area.position.y = 76
		area.size.y = maxf(1, area.size.y - 214)
	Viewport3D.fit_to_pixels(board_container, area)
	_center_camera()

func _init_tile_materials() -> void:
	move_hint_material = _hint_material(MOVE_HINT_COLOR)
	capture_hint_material = _hint_material(CAPTURE_HINT_COLOR)
	place_hint_material = _hint_material(PLACE_HINT_COLOR)
	frozen_material = _hint_material(FROZEN_COLOR)

func _hint_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	return material

# Frames the camera so the whole active board (span ranges 8..10 depending on
# board_10x10) fits inside the viewport, and rotates it 180 degrees for the
# flipped (guest) view instead of mirroring every board coordinate the way
# the old 2D _view() helper used to.
func _center_camera() -> void:
	var center := (board_min + board_max) / 2.0
	camera_rig.position = Vector3(center, 0.0, center) * TILE_SIZE_3D
	camera_rig.rotation = Vector3(0.0, PI if board_flipped else 0.0, 0.0)
	var half := (board_max - board_min + 1) * TILE_SIZE_3D * 0.5
	if sandbox:
		for pole in dostepne_pola:
			half = maxf(half, maxf(absf(pole.x - center), absf(pole.y - center)) + 0.5)
	BoardTile.focus_lighting(board_root, Vector3(center, 0.0, center) * TILE_SIZE_3D, half)
	_place_camera(half, half)

# Pulls the camera back along its fixed tilt until every corner of the board
# - and the top of a piece standing on it - is inside the frustum. The
# distance is solved per corner rather than measured from the camera's
# ground footprint: for a tilted perspective camera that footprint is a
# trapezoid running off toward the horizon, so its bounding box claims a far
# larger view than the part of it the board can actually use.
func _place_camera(half_x: float, half_z: float) -> void:
	var tilt := deg_to_rad(CAMERA_TILT_DEG)
	var viewport_size := Vector2(board_viewport.size)
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		viewport_size = get_viewport_rect().size
	# Camera3D keeps the vertical FOV by default, so the horizontal
	# half-angle is the one derived from the aspect ratio.
	var tan_v := tan(deg_to_rad(camera.fov) * 0.5) / CAMERA_FRAMING_MARGIN
	var tan_h := tan_v * (viewport_size.x / viewport_size.y)
	var distance := CAMERA_MIN_DISTANCE
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for corner_y in [0.0, PIECE_HEIGHT]:
				# The corner expressed along the camera's own axes, with the
				# camera still sitting on the pivot: backing it off by
				# `distance` then simply adds `distance` to the depth, which
				# turns each fit condition into a one-line solve for it.
				var corner := Vector3(sx * half_x, corner_y, sz * half_z)
				var right := corner.x
				var up := corner.y * cos(tilt) - corner.z * sin(tilt)
				var depth := corner.y * sin(tilt) + corner.z * cos(tilt)
				distance = maxf(distance, depth + absf(right) / tan_h)
				distance = maxf(distance, depth + absf(up) / tan_v)
	camera.position = Vector3(0.0, sin(tilt), cos(tilt)) * distance
	camera.rotation = Vector3(-tilt, 0.0, 0.0)

func _add_menu_background() -> void:
	match_background = MAIN_MENU_BACKGROUND.instantiate()
	# The source scene uses positive local z-indices, so place its root well
	# behind the board, pieces and HUD while retaining its menu animation.
	match_background.z_index = -10
	add_child(match_background)

func _refresh_player_colors() -> void:
	player_colors = {
		"b": PozycjaOsobista.nickname_color(str(player_nicknames.get("b", ""))),
		"c": PozycjaOsobista.nickname_color(str(player_nicknames.get("c", "")))
	}

# The blend of the two players' colours, weighted by how much material each
# still has on the board. It tints the animated background AND the board's own
# lights, so the two read as one scene rather than a grey board sitting on a
# coloured backdrop - and losing material visibly drains the board of your
# colour.
func _refresh_match_tint() -> void:
	var white_points := _material_points("b")
	var black_points := _material_points("c")
	var total := white_points + black_points
	var black_weight := 0.5 if total == 0 else float(black_points) / float(total)
	var tint: Color = player_colors["b"].lerp(player_colors["c"], black_weight)
	BoardTile.tint_lighting(board_root, tint)
	if match_background:
		match_background.set_match_tint(tint)

func _material_points(color: String) -> int:
	var total := 0
	for figura in figury:
		if figura.kolor == color:
			total += int(MATERIAL_VALUES.get(str(figura.typ), 0))
	return total

func ustawienie_z_pozycji(white: Array, black: Array) -> void:
	for piece in white:
		dodaj(str(piece[0]), "b", Vector2i(int(piece[1]), int(piece[2])))
	for piece in black:
		dodaj(str(piece[0]), "c", Vector2i(int(piece[1]), int(piece[2])))

# Local versus lets white and black each pick which of the two saved
# loadouts (army + card) they play with, before the coin toss. Online skips
# this entirely and always uses loadouts[0] (see lobby.gd), since there's
# only one of you connecting - nothing to choose between.
func _show_loadout_picker() -> void:
	# menu_glowne.gd already refuses to reach local play unless at least one
	# loadout has a king, so this is never -1 in practice.
	var default_index := 0 if PozycjaOsobista.loadout_has_king(0) else 1
	white_loadout_choice = default_index
	black_loadout_choice = default_index
	var picker := PanelContainer.new()
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	picker.add_child(vbox)
	var title := Label.new()
	title.text = "Wybierzcie loadouty przed rzutem monetą"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(title)
	var white_buttons: Array[Button] = []
	var black_buttons: Array[Button] = []
	vbox.add_child(_build_loadout_row("Białe:", white_buttons, 0))
	vbox.add_child(_build_loadout_row("Czarne:", black_buttons, 1))
	var boss_toggle := CheckBox.new()
	boss_toggle.text = "Czarnymi gra boss (bot)"
	vbox.add_child(boss_toggle)
	var start_button := Button.new()
	start_button.text = "Rozpocznij mecz"
	start_button.pressed.connect(func():
		bot_color = "c" if boss_toggle.button_pressed else ""
		picker.queue_free()
		_begin_local_match(white_loadout_choice, black_loadout_choice)
	)
	vbox.add_child(start_button)
	add_child(picker)
	_center_screen_control(picker, Vector2(340, 225))

func _build_loadout_row(label_text: String, buttons_out: Array[Button], which: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	var label := Label.new()
	label.text = label_text
	label.custom_minimum_size = Vector2(50, 0)
	row.add_child(label)
	var current_choice := white_loadout_choice if which == 0 else black_loadout_choice
	for i in range(PozycjaOsobista.loadouts.size()):
		var button := Button.new()
		button.text = "Loadout %d" % (i + 1)
		button.toggle_mode = true
		button.button_pressed = i == current_choice
		# A loadout without a king can't field a playable side, so it can't
		# be picked for either color.
		button.disabled = not PozycjaOsobista.loadout_has_king(i)
		button.pressed.connect(_on_loadout_choice_pressed.bind(which, i, buttons_out))
		row.add_child(button)
		buttons_out.append(button)
	return row

func _on_loadout_choice_pressed(which: int, index: int, buttons: Array[Button]) -> void:
	if which == 0:
		white_loadout_choice = index
	else:
		black_loadout_choice = index
	for i in range(buttons.size()):
		buttons[i].button_pressed = i == index

func _begin_local_match(white_index: int, black_index: int) -> void:
	var white_loadout: Dictionary = PozycjaOsobista.loadouts[white_index]
	var black_loadout: Dictionary = PozycjaOsobista.loadouts[black_index]
	active_cards = {"b": str(white_loadout.get("karta", "")), "c": str(black_loadout.get("karta", ""))}
	player_nicknames = {"b": PozycjaOsobista.nickname, "c": PozycjaOsobista.nickname}
	_apply_active_cards_setup()
	_poloz_pola_startowe(_pola_loadoutu(white_index, false), "b")
	_poloz_pola_startowe(_pola_loadoutu(black_index, true), "c")
	for piece in white_loadout.get("ustawienie", []):
		dodaj(str(piece[0]), "b", piece[1])
	for piece in black_loadout.get("ustawienie", []):
		dodaj(str(piece[0]), "c", Vector2i(piece[1].x, 7 - piece[1].y))
	_refresh_player_colors()
	_refresh_match_tint()
	start_local_match()

# A loadout's extra squares in board coordinates; black's are mirrored onto
# the top half the same way its pieces are (y -> 7 - y).
func _pola_loadoutu(index: int, mirror: bool) -> Array:
	var result: Array = []
	for pole in PozycjaOsobista.loadout_tiles(index):
		result.append([pole.x, 7 - pole.y if mirror else pole.y])
	return result

# Lays a side's pre-placed squares (from the setup screen) before any piece
# stands on them, and takes them out of that side's TILE_COUNT pool. Input is
# wire-format [[x, y], ...] (online it comes straight off the network), so it
# is re-checked here: own half only, inside the size limit, at most
# TILE_COUNT of them.
func _poloz_pola_startowe(pola: Array, kolor: String) -> void:
	var placed := 0
	for raw in pola:
		if placed >= PozycjaOsobista.TILE_COUNT:
			break
		if not (raw is Array) or raw.size() < 2:
			continue
		var pole := Vector2i(int(raw[0]), int(raw[1]))
		var own_half := pole.y >= 4 if kolor == "b" else pole.y <= 3
		if not own_half or not pole_w_granicach(pole) or pole_na_planszy(pole):
			continue
		dodaj_pole(pole)
		placed += 1
	var left := maxi(0, PozycjaOsobista.TILE_COUNT - placed)
	if kolor == "b":
		bialy_tiles = left
	else:
		czarny_tiles = left

func _show_boss_picker() -> void:
	white_loadout_choice = 0 if PozycjaOsobista.loadout_has_king(0) else 1
	var boss_choice := [0]
	var picker := PanelContainer.new()
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	picker.add_child(vbox)
	var title := Label.new()
	title.text = "Boss fight - wybierz bossa i swój loadout"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var boss_row := HBoxContainer.new()
	boss_row.alignment = BoxContainer.ALIGNMENT_CENTER
	boss_row.add_theme_constant_override("separation", 6)
	vbox.add_child(boss_row)
	var description := Label.new()
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(380, 72)
	var boss_buttons: Array[Button] = []
	for i in BOSSES.size():
		var button := Button.new()
		button.text = str(BOSSES[i]["name"])
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(90, 0)
		button.pressed.connect(func():
			boss_choice[0] = i
			description.text = str(BOSSES[i]["description"])
			for j in boss_buttons.size():
				boss_buttons[j].button_pressed = j == i
		)
		boss_row.add_child(button)
		boss_buttons.append(button)
	boss_buttons[0].button_pressed = true
	description.text = str(BOSSES[0]["description"])
	vbox.add_child(description)
	var loadout_buttons: Array[Button] = []
	vbox.add_child(_build_loadout_row("Ty:", loadout_buttons, 0))
	var start_button := Button.new()
	start_button.text = "Walcz"
	start_button.pressed.connect(func():
		picker.queue_free()
		_begin_boss_fight(boss_choice[0], white_loadout_choice)
	)
	vbox.add_child(start_button)
	add_child(picker)
	_center_screen_control(picker, Vector2(420, 260))

func _begin_boss_fight(boss_index: int, loadout_index: int) -> void:
	var boss: Dictionary = BOSSES[boss_index]
	boss_fight_setup = {"boss": boss_index, "loadout": loadout_index}
	var loadout: Dictionary = PozycjaOsobista.loadouts[loadout_index]
	bot_color = "c"
	boss_music = str(boss.get("music", ""))
	active_cards = {"b": str(loadout.get("karta", "")), "c": str(boss["card"])}
	player_nicknames = {"b": PozycjaOsobista.nickname, "c": str(boss["name"])}
	_apply_active_cards_setup()
	_poloz_pola_startowe(_pola_loadoutu(loadout_index, false), "b")
	for piece in loadout.get("ustawienie", []):
		dodaj(str(piece[0]), "b", piece[1])
	if str(boss["army"]) == "mirror":
		# The mirrored boss gets the mirrored squares too; its own tile stock
		# is set from BOSSES below either way.
		_poloz_pola_startowe(_pola_loadoutu(loadout_index, true), "c")
		for piece in loadout.get("ustawienie", []):
			dodaj(str(piece[0]), "c", Vector2i(piece[1].x, 7 - piece[1].y))
	else:
		# Squares the boss brings with it, laid before its army stands on them.
		for pole in boss.get("extra_tiles", []):
			dodaj_pole(pole)
		for piece in boss["army"]:
			dodaj(str(piece[0]), "c", piece[1])
	_refresh_player_colors()
	_refresh_match_tint()
	# No coin toss against a boss: the boss always opens. Kat spares the
	# player's first reply, so its execution can't strike before the player
	# has had a single move.
	input_enabled = false
	kolor_posuniecia = "c"
	_kat_grace = str(boss["card"]) == "boss_kat"
	_flip_freeze()
	# Each boss has its own stock of tiles to add (SilnikBota spends them only
	# when a tile clearly helps).
	czarny_tiles = int(boss.get("tiles", czarny_tiles))
	coin_finished = true
	_try_finish_coin()

# Starts once the board is open for play: a boss's own track, otherwise the
# shuffled match playlist (the coin toss plays its own music until then).
# The result bar's shortcut to the position editor. It opens on top of the
# finished match rather than replacing it, so its "powrót" button can bring
# the very same result screen back. After a boss fight it edits the loadout
# that fight used, and a retry afterwards plays whichever slot was left open.
func _open_setup_over_result(result_layer: CanvasLayer) -> void:
	if not boss_fight_setup.is_empty():
		PozycjaOsobista.editing_loadout_index = int(boss_fight_setup["loadout"])
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.3, 0.3, 0.3)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The editor reads its clicks in _unhandled_input - a backdrop that
	# swallowed them would let pieces be picked up but never put down.
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(backdrop)
	var editor = preload("res://scenes/ustawianie.tscn").instantiate()
	editor.nad_meczem = true
	result_layer.visible = false
	editor.powrot.connect(func():
		if not boss_fight_setup.is_empty():
			boss_fight_setup["loadout"] = PozycjaOsobista.editing_loadout_index
		layer.queue_free()
		result_layer.visible = true
		_play_match_music())
	layer.add_child(editor)

# boss_kat: the player ended a turn without keeping every executioner under
# attack (a bare king is a plain loss, no explosion). As soon as that last
# move has landed, the king suddenly bursts into flying pieces.
func _execute_king(victim_color: String) -> void:
	var pieces := _rules_pieces()
	var hero_pieces := 0
	var king = null
	for figura in figury:
		if figura.kolor == victim_color:
			hero_pieces += 1
			if figura.typ == "K":
				king = figura
	if king == null or hero_pieces <= 1 or GameRules.king_count(pieces, victim_color) == 0:
		return
	var wait := 0.0
	for figura in figury:
		wait = maxf(wait, figura.czas_do_konca_przesuniecia())
	wait += 0.15
	_extra_result_delay = wait + KING_EXPLOSION_TIME
	var tween := create_tween()
	tween.tween_interval(wait)
	tween.tween_callback(func():
		if is_instance_valid(king):
			_spawn_explosion_floor()
			king.eksploduj(TILE_SIZE_3D)
			$dzwiek/kruszenie.play())

# Solid ground for the king's flying chunks: one box per square, its top at
# the plates' resting plane, so chunks bounce on the board and fall off where
# it ends. Removed once they are gone.
func _spawn_explosion_floor() -> void:
	var floor_body := StaticBody3D.new()
	for pole in dostepne_pola:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(TILE_SIZE_3D, 0.2 * TILE_SIZE_3D, TILE_SIZE_3D)
		shape.shape = box
		shape.position = _tile_to_world(pole) + Vector3(0.0, -0.1 * TILE_SIZE_3D, 0.0)
		floor_body.add_child(shape)
	board_root.add_child(floor_body)
	get_tree().create_timer(5.0).timeout.connect(floor_body.queue_free)

func _play_match_music() -> void:
	if boss_music.is_empty():
		Muzyka.graj_playliste(Muzyka.MECZ)
	else:
		Muzyka.graj(boss_music)

func start_local_match() -> void:
	_show_coin(true)

func start_online_match() -> void:
	_show_coin(NetworkManager.is_host)
	NetworkManager.submit_action({"type": "coin_ready"})

func _show_coin(can_launch: bool) -> void:
	input_enabled = false
	coin_finished = false
	coin_window = OKNO.instantiate()
	coin_window.configure(can_launch, NetworkManager.is_online)
	coin_window.snapshot_ready.connect(func(snapshot: Dictionary):
		NetworkManager.submit_action({"type": "coin_snapshot", "snapshot": snapshot}))
	coin_window.result_ready.connect(_on_coin_result)
	coin_window.koniec_rzutu.connect(_on_coin_finished)
	add_child(coin_window)

func _on_coin_result(result: String) -> void:
	kolor_posuniecia = GameRules.starting_turn(_wire_pieces("b"), _wire_pieces("c"), result, dostepne_pola)
	if NetworkManager.is_online:
		NetworkManager.coin_result = result
		NetworkManager.initial_turn = kolor_posuniecia

func _on_coin_finished() -> void:
	coin_finished = true
	coin_window = null
	if NetworkManager.is_online:
		NetworkManager.submit_action({"type": "coin_finished"})
	_try_finish_coin()

func _try_finish_coin() -> void:
	if input_enabled or not coin_finished:
		return
	if NetworkManager.is_online and not NetworkManager.coin_peer_finished:
		return
	input_enabled = true
	_play_match_music()
	if czy_szach(kolor_posuniecia):
		$dzwiek/szach.play()
	var actions := queued_board_actions.duplicate()
	queued_board_actions.clear()
	for action in actions:
		_on_network_action(action)

func _process(_delta: float) -> void:
	# Kept ahead of every early-out below: the board keeps floating while the
	# settings panel is open or the match is over, so the pieces standing on
	# it have to keep up regardless.
	_sync_levitation()
	# Board input is polled from Input directly rather than read off events,
	# so the settings overlay swallowing GUI clicks isn't enough - it has to
	# be checked explicitly. A piece held mid-drag when the panel opens is
	# put back on its own square instead of being left floating.
	if Ustawienia.is_open():
		if stan == Stany.GRAB:
			_cancel_grab()
		_update_hints()
		_prev_mouse_pressed = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		return
	if game_finished:
		_update_hints()
		return
	if not input_enabled:
		_update_hints()
		_prev_mouse_pressed = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		return
	if sandbox and sandbox_ui.blocks_board():
		_cancel_grab()
		_prev_mouse_pressed = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		return
	if not bot_color.is_empty() and kolor_posuniecia == bot_color:
		_drive_bot()
		_prev_mouse_pressed = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		_update_hints()
		return
	var pole := _pole_pod_myszka()
	var pressed := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	match stan:
		Stany.IDLE: stan_idle(pole, pressed)
		Stany.GRAB: stan_grab(pole, pressed)
		Stany.SELECT: stan_select(pole, pressed)
		Stany.PLACEMENT: stan_placement(pole, pressed)
		Stany.DUCK: stan_duck(pole, pressed)
		Stany.HOLE_PLACEMENT: stan_hole_placement(pole, pressed)
	_prev_mouse_pressed = pressed
	_update_hints()

func _drive_bot() -> void:
	if _bot_thread == null:
		var state := {
			"pieces": _rules_pieces(),
			"board": dostepne_pola.duplicate(),
			"cards": active_cards.duplicate(true),
			"duck": duck_position,
			"turn": kolor_posuniecia,
			"kat_grace": _kat_grace,
			"tiles": bialy_tiles if kolor_posuniecia == "b" else czarny_tiles,
			"tile_squares": _free_tile_squares(),
		}
		_bot_thread = Thread.new()
		_bot_thread.start(SilnikBota.wybierz_ruch.bind(state, bot_osobowosc))
	elif not _bot_thread.is_alive():
		var move: Dictionary = _bot_thread.wait_to_finish()
		_bot_thread = null
		_play_bot_move(move)

func _play_bot_move(move: Dictionary) -> void:
	# A side without moves has already been declared mated/stalemated.
	if move.is_empty():
		return
	# Like the player, the boss lays its tile first and then moves.
	if move.has("tile"):
		var tile: Vector2i = move["tile"]
		if tile in _free_tile_squares():
			_apply_tile(tile)
		else:
			push_error("Bot chose a tile the rules reject: %s" % tile)
	var figura = stoi_figura(move["from"])
	if figura == null or not ruch(figura, move["to"]):
		push_error("Bot chose a move the rules reject: %s" % move)
		return
	if promotion_pending:
		_on_promotion_chosen(str(move["promote"]) if str(move["promote"]) != "" else "H")
	if duck_pending:
		_apply_duck(move["duck"])
		_finish_after_move(kolor_posuniecia)

func _exit_tree() -> void:
	if _bot_thread != null:
		_bot_thread.wait_to_finish()

func _cancel_grab() -> void:
	if chwycona:
		chwycona.position = _piece_position(poczatkowe_pole)
	chwycona = null
	wybrana = null
	stan = Stany.IDLE

# Called from the settings overlay. Online this is a surrender rather than a
# silent disconnect: the opponent is told they won, so they get the normal
# result screen instead of waiting for a move that will never come. Locally
# there is no winner to declare, so it just drops back to the menu.
func opusc_mecz() -> void:
	if not game_finished and NetworkManager.is_online and not my_color.is_empty():
		koniec_gry(GameRules.other_color(my_color))
	game_finished = true
	if NetworkManager.is_online:
		NetworkManager.reset()
	get_tree().change_scene_to_file("res://scenes/menu glowne.tscn")

func stan_idle(pole: Vector2i, pressed: bool) -> void:
	if duck_pending:
		stan = Stany.DUCK
		return
	if NetworkManager.is_online and kolor_posuniecia != my_color:
		return
	if Input.is_action_just_pressed("space"):
		var tiles_left := bialy_tiles if kolor_posuniecia == "b" else czarny_tiles
		if sandbox or tiles_left > 0:
			stan = Stany.PLACEMENT
			return
	if Input.is_action_just_pressed("hole"):
		var holes_left := bialy_holes if kolor_posuniecia == "b" else czarny_holes
		if sandbox or holes_left > 0:
			stan = Stany.HOLE_PLACEMENT
			return
	if pressed and not _prev_mouse_pressed:
		if sandbox and not sandbox_piece.is_empty():
			if sandbox_piece == "duck":
				if _can_place_duck(pole):
					_apply_duck(pole)
			else:
				dodaj(sandbox_piece, sandbox_color, pole)
			_refresh_match_tint()
			return
		var figura = stoi_figura(pole)
		if figura and (sandbox or figura.kolor == kolor_posuniecia):
			_begin_grab(figura)

func _begin_grab(figura) -> void:
	if sandbox:
		kolor_posuniecia = figura.kolor
	figura.zakoncz_przesuniecie()
	chwycona = figura
	poczatkowe_pole = pozycja(figura)
	stan = Stany.GRAB

func stan_grab(pole: Vector2i, pressed: bool) -> void:
	if pressed:
		var hit = _mouse_ground_point()
		if hit != null:
			chwycona.position = hit + Vector3(0.0, PIECE_Y, 0.0)
		return
	# Restore before taking a rules snapshot; dragged pixels must never affect chess logic.
	# The piece was already under the cursor, so it glides from there - to its
	# new square, or back home after an illegal drop - not from its old square.
	var drop: Vector3 = chwycona.position
	_drop_visual = drop
	chwycona.position = _piece_position(poczatkowe_pole)
	if pole == poczatkowe_pole:
		wybrana = chwycona
		stan = Stany.SELECT
	elif ruch(chwycona, pole):
		if not duck_pending and not promotion_pending:
			stan = Stany.IDLE
	else:
		if not move_was_warned:
			$dzwiek/zakaz.play()
		wybrana = null
		if not duck_pending and not promotion_pending:
			stan = Stany.IDLE
	if _drop_visual != null:
		chwycona.animuj_przesuniecie(drop, TILE_SIZE_3D)
		_drop_visual = null
	chwycona = null

func stan_select(pole: Vector2i, pressed: bool) -> void:
	if not pressed or _prev_mouse_pressed:
		return
	var figura = stoi_figura(pole)
	if figura and (sandbox or figura.kolor == kolor_posuniecia):
		_begin_grab(figura)
		return
	if not ruch(wybrana, pole):
		wybrana = null
		if not move_was_warned:
			$dzwiek/zakaz.play()
	if not duck_pending and not promotion_pending:
		stan = Stany.IDLE

func stan_placement(pole: Vector2i, pressed: bool) -> void:
	if Input.is_action_just_pressed("space"):
		stan = Stany.IDLE
		return
	if pressed and not _prev_mouse_pressed:
		if not pole_na_planszy(pole) and pole_w_granicach(pole) and (sandbox or not (pole in holes)):
			_apply_tile(pole)
			if NetworkManager.is_online:
				NetworkManager.submit_action({"type": "tile", "x": pole.x, "y": pole.y})
			$dzwiek/ruch.play()
		else:
			$dzwiek/zakaz.play()
		stan = Stany.IDLE

func stan_hole_placement(pole: Vector2i, pressed: bool) -> void:
	if Input.is_action_just_pressed("hole"):
		stan = Stany.IDLE
		return
	if pressed and not _prev_mouse_pressed:
		if pole_na_planszy(pole) and stoi_figura(pole) == null and pole != duck_position:
			_apply_hole(pole)
			if NetworkManager.is_online:
				NetworkManager.submit_action({"type": "hole", "x": pole.x, "y": pole.y})
			$dzwiek/ruch.play()
		else:
			$dzwiek/zakaz.play()
		stan = Stany.IDLE

func stan_duck(pole: Vector2i, pressed: bool) -> void:
	if NetworkManager.is_online and kolor_posuniecia != my_color:
		return
	if pressed and not _prev_mouse_pressed:
		if _can_place_duck(pole):
			if NetworkManager.is_online:
				NetworkManager.submit_action({"type": "duck", "x": pole.x, "y": pole.y})
			_apply_duck(pole)
			_finish_after_move(kolor_posuniecia)
		else:
			$dzwiek/zakaz.play()

func ruch(figura, cel: Vector2i, from_network := false) -> bool:
	move_was_warned = false
	if sandbox and not from_network and figura and not game_finished:
		if not pole_na_planszy(cel) or cel == pozycja(figura):
			return false
		kolor_posuniecia = figura.kolor
		if sandbox_rules:
			if not moze_ruszyc(figura, cel):
				return false
			_apply_move(figura, cel)
		else:
			var occupant = stoi_figura(cel)
			_przesun(figura, cel)
			if occupant:
				zbicie(occupant, figura)
			_refresh_match_tint()
		return true
	if not figura or game_finished or duck_pending or figura.kolor != kolor_posuniecia:
		return false
	if not from_network and NetworkManager.is_online and figura.kolor != my_color:
		return false
	var start := pozycja(figura)
	if not moze_ruszyc(figura, cel):
		return false
	# There is no check rule, but a move that leaves the own last king
	# hanging is stopped once with a warning; trying the same move again
	# plays it. Only for a human at this screen - never the bot or the network.
	if not from_network and figura.kolor != bot_color and _leaves_king_hanging(figura, cel):
		var attempt := [start, cel]
		if _warned_move != attempt:
			_warned_move = attempt
			move_was_warned = true
			_flash_king_warning()
			return false
	_warned_move = []
	if not from_network and NetworkManager.is_online:
		NetworkManager.submit_action({"type": "move", "from_x": start.x, "from_y": start.y, "to_x": cel.x, "to_y": cel.y})
	_apply_move(figura, cel)
	return true

func _apply_move(figura, cel: Vector2i) -> void:
	if figura.typ == GameRules.WALL:
		_apply_wall_move(figura, cel)
		return
	# Castling and knight_swap (both clients compute these identically and
	# deterministically from the synced board state, so neither needs its
	# own network message): detect them before figura actually moves.
	var pieces_before := _rules_pieces()
	var mover_index := GameRules.piece_index_at(pieces_before, pozycja(figura))
	var mover_piece: Dictionary = pieces_before[mover_index] if mover_index != -1 else {}
	var castle := GameRules.find_castle_move(active_cards, pieces_before, dostepne_pola, mover_index, cel, duck_position)
	var occupant = stoi_figura(cel)
	var occupant_index := GameRules.piece_index_at(pieces_before, cel) if occupant != null else -1
	var occupant_piece: Dictionary = pieces_before[occupant_index] if occupant_index != -1 else {}
	var is_swap := occupant != null and CardHooks.piece_swaps_on_contact(active_cards, mover_piece)
	# tower_breaker: a rook attacking an indestructible, not-yet-cracked piece
	# neither swaps nor captures - it only cracks it (see
	# GameRules.move_result()), so it has to stop one square short instead of
	# landing on a square that's still occupied.
	var is_crack := occupant != null and not is_swap and CardHooks.is_capture_blocked(active_cards, occupant_piece) and CardHooks.can_break_indestructible(active_cards, mover_piece)
	# boss_horda: a horde pawn converts its victim into a new pawn of its own
	# colour instead of capturing it - it stays put rather than landing on it.
	var is_convert := occupant != null and not is_swap and not is_crack and CardHooks.capture_converts_target(active_cards, mover_piece, occupant_piece)
	var rook_figure = stoi_figura(castle["rook_from"]) if not castle.is_empty() else null
	var start := pozycja(figura)
	if is_swap:
		# knight_swap: the occupant (friend or foe, even a color's last
		# king) trades places instead of being captured - by teleporting in a
		# puff of smoke rather than walking through each other. A knight
		# dropped by hand is already in place, so only the occupant vanishes.
		var dropped: bool = figura == chwycona and _drop_visual != null
		if dropped:
			_przesun(figura, cel)
		else:
			_teleportuj(figura, cel, false)
		_teleportuj(occupant, start, dropped)
	elif is_crack:
		var step := Vector2i(signi(cel.x - start.x), signi(cel.y - start.y))
		_przesun(figura, cel - step)
		occupant.cracked = true
		occupant.odswiez_wyglad()
		$dzwiek/kruszenie.play()
	elif is_convert:
		zbicie(occupant, figura)
		dodaj("P", figura.kolor, cel)
	else:
		_przesun(figura, cel, GameRules.move_path(pieces_before, dostepne_pola, mover_index, cel, active_cards, duck_position))
	if occupant and not is_swap and not is_crack and not is_convert:
		zbicie(occupant, figura)
	if rook_figure:
		_przesun(rook_figure, castle["rook_to"])
	var mover := kolor_posuniecia
	# boss_horda: a conversion leaves the attacker where it was - the piece
	# that may have reached the last row is the new pawn on the target square.
	var landed = stoi_figura(cel) if is_convert else figura
	if landed and moze_promowac(landed):
		_begin_promotion(landed, mover)
		return
	_continue_after_move(mover)

# Boss "Mur": moving one segment moves them all by the same offset, and each
# crushes whatever stands where it lands (GameRules._wall_move_result()).
func _apply_wall_move(figura, cel: Vector2i) -> void:
	var pieces_before := _rules_pieces()
	var delta := cel - pozycja(figura)
	var moves: Array = [] # [segment, target]
	for segment in figury:
		if segment.typ == GameRules.WALL and segment.kolor == figura.kolor:
			moves.append([segment, pozycja(segment) + delta])
	var crushed: Array = [] # [victim, segment landing on it]
	for other in figury:
		for move in moves:
			if other != move[0] and other.typ != GameRules.WALL and pozycja(other) == move[1]:
				crushed.append([other, move[0]])
	# The wall is an OP boss ability: ramming up against an indestructible
	# piece it can't actually reach cracks it instead (see
	# GameRules._wall_move_result()) - the square just past where each
	# segment lands.
	var direction := Vector2i(signi(delta.x), signi(delta.y))
	var cracked_now: Array = []
	if direction != Vector2i.ZERO:
		for move in moves:
			var victim = stoi_figura(move[1] + direction)
			if victim == null or victim.kolor == figura.kolor:
				continue
			var victim_index := GameRules.piece_index_at(pieces_before, pozycja(victim))
			if victim_index != -1 and CardHooks.is_capture_blocked(active_cards, pieces_before[victim_index]):
				cracked_now.append(victim)
	for move in moves:
		_przesun(move[0], move[1])
	for pair in crushed:
		zbicie(pair[0], pair[1])
	for victim in cracked_now:
		victim.cracked = true
		victim.odswiez_wyglad()
	if not cracked_now.is_empty():
		$dzwiek/kruszenie.play()
	_continue_after_move(kolor_posuniecia)

func _begin_promotion(figura, mover: String) -> void:
	promotion_pending = true
	promotion_figure = figura
	if NetworkManager.is_online and figura.kolor != my_color:
		# The other client is choosing; wait for their "promote" action.
		# Their own turn hasn't ended yet, so our existing turn-based input
		# checks already keep us from touching the board meanwhile.
		return
	if figura.kolor == bot_color:
		return # _play_bot_move() picks the piece itself
	stan = Stany.PROMOTION
	promotion_picker.visible = true

func _on_promotion_chosen(piece_type: String) -> void:
	if not promotion_pending:
		return
	var figura = promotion_figure
	figura.promocja(piece_type)
	promotion_pending = false
	promotion_figure = null
	promotion_picker.visible = false
	if NetworkManager.is_online:
		NetworkManager.submit_action({"type": "promote", "piece": piece_type})
	stan = Stany.IDLE
	_continue_after_move(kolor_posuniecia)

func _continue_after_move(mover: String) -> void:
	_refresh_match_tint()
	$dzwiek/ruch.play()
	if sandbox:
		stan = Stany.IDLE
		return
	var winner := GameRules.king_capture_winner(_rules_pieces(), active_cards)
	# boss_kat: the player's first reply is spared the execution rule.
	var executioner_armed := not (_kat_grace and mover != bot_color)
	if mover != bot_color:
		_kat_grace = false
	if winner.is_empty():
		winner = CardHooks.win_condition_winner(active_cards, _rules_pieces(), dostepne_pola, mover, executioner_armed)
		if winner == bot_color and mover != bot_color and CardRegistry.has(active_cards, winner, "boss_kat"):
			_execute_king(mover)
	if not winner.is_empty():
		koniec_gry(winner)
		return
	if CardHooks.needs_extra_step_after_move(active_cards):
		duck_pending = true
		stan = Stany.DUCK
		return
	_finish_after_move(mover)

func _finish_after_move(mover: String) -> void:
	duck_pending = false
	stan = Stany.IDLE
	var move_effects := CardHooks.after_move(active_cards, mover, {
		"pieces": _rules_pieces(),
		"board": dostepne_pola,
		"duck_position": duck_position,
	})
	match str(move_effects["grant_tile_to"]):
		"b": bialy_tiles += 1
		"c": czarny_tiles += 1
	koniec_tury()
	if GameRules.is_dead_position(_rules_pieces(), active_cards):
		koniec_gry("")
		return
	# No check rule: the sound only tells the side to move its king is hanging.
	if czy_szach(kolor_posuniecia):
		$dzwiek/szach.play()
	if not GameRules.has_legal_move(_rules_pieces(), dostepne_pola, kolor_posuniecia, active_cards, duck_position):
		if not CardHooks.passes_when_stuck(active_cards, kolor_posuniecia):
			koniec_gry(CardHooks.stalemate_winner(active_cards, kolor_posuniecia))
			return
		# A boxed-in boss just waits; the turn goes straight back. Against
		# Goniec Kolorów it's the freeze that boxes a side in, and every pass
		# brings a fresh coin, so it takes a few in a row to call it stuck.
		var tries := 6 if CardRegistry.any_has(active_cards, "boss_goniec_kolorow") else 1
		for i in tries:
			koniec_tury()
			if GameRules.has_legal_move(_rules_pieces(), dostepne_pola, kolor_posuniecia, active_cards, duck_position):
				return
		koniec_gry(CardHooks.stalemate_winner(active_cards, kolor_posuniecia))

func _apply_tile(pole: Vector2i) -> void:
	if sandbox:
		holes.erase(pole)
	dodaj_pole(pole, true)
	_refresh_frozen_overlay()
	if sandbox:
		return
	if kolor_posuniecia == "b":
		bialy_tiles -= 1
	else:
		czarny_tiles -= 1

# board_hole: the opposite of adding a tile - permanently removes a currently
# playable, empty square from the board. Once removed it can never be added
# back via dodaj_pole(), so it stays an indestructible obstacle for the rest
# of the match.
func _apply_hole(pole: Vector2i) -> void:
	dostepne_pola.erase(pole)
	holes.append(pole)
	if tiles.has(pole):
		tiles[pole].play_collapse()
		tiles.erase(pole)
		$dzwiek/kruszenie.play()
	_hint_key = HINT_KEY_STALE
	if sandbox:
		return
	if kolor_posuniecia == "b":
		bialy_holes -= 1
	else:
		czarny_holes -= 1

func _on_network_action(action: Dictionary) -> void:
	var action_type := str(action.get("type", ""))
	if action_type == "coin_snapshot":
		if not NetworkManager.is_host and coin_window and action.get("snapshot") is Dictionary:
			coin_window.receive_snapshot(action["snapshot"])
		return
	if action_type == "coin_finished":
		_try_finish_coin()
		return
	if action_type == "coin_ready":
		return
	# Reliable UDP may deliver the first move before the peer's finish message.
	if not input_enabled:
		queued_board_actions.append(action)
		return
	match action_type:
		"move":
			var from := Vector2i(int(action.get("from_x", -99)), int(action.get("from_y", -99)))
			var to := Vector2i(int(action.get("to_x", -99)), int(action.get("to_y", -99)))
			var figura = stoi_figura(from)
			if figura and figura.kolor != my_color:
				ruch(figura, to, true)
		"tile":
			var pole := Vector2i(int(action.get("x", -99)), int(action.get("y", -99)))
			if kolor_posuniecia != my_color and not pole_na_planszy(pole) and pole_w_granicach(pole) and not (pole in holes):
				_apply_tile(pole)
		"hole":
			var hole_target := Vector2i(int(action.get("x", -99)), int(action.get("y", -99)))
			if kolor_posuniecia != my_color and pole_na_planszy(hole_target) and stoi_figura(hole_target) == null and hole_target != duck_position:
				_apply_hole(hole_target)
		"duck":
			var duck_target := Vector2i(int(action.get("x", -99)), int(action.get("y", -99)))
			if kolor_posuniecia != my_color and duck_pending and _can_place_duck(duck_target):
				_apply_duck(duck_target)
				_finish_after_move(kolor_posuniecia)
		"promote":
			if promotion_pending and promotion_figure:
				var piece_type := str(action.get("piece", "H"))
				promotion_figure.promocja(piece_type)
				promotion_pending = false
				promotion_figure = null
				_continue_after_move(kolor_posuniecia)
		"game_over":
			koniec_gry(str(action.get("winner", "")), true)

func _on_player_disconnected(_reason: String) -> void:
	if game_finished:
		return # the room closing after the result is expected
	_end_board_play()
	NetworkManager.reset()
	_show_result("Przeciwnik rozłączył się", "")

# Would `figura` going to `cel` leave its side's last king where the opponent
# can take it (and not win on the spot by taking the other king)?
func _leaves_king_hanging(figura, cel: Vector2i) -> bool:
	var pieces := _rules_pieces()
	var index := GameRules.piece_index_at(pieces, pozycja(figura))
	var after := GameRules.move_result(pieces, dostepne_pola, index, cel, active_cards, duck_position)
	if after.is_empty() or GameRules.king_capture_winner(after, active_cards) == figura.kolor:
		return false
	return GameRules.is_in_check(after, dostepne_pola, figura.kolor, active_cards, duck_position)

func _flash_king_warning() -> void:
	if king_warning == null:
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		king_warning = ColorRect.new()
		king_warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var material := ShaderMaterial.new()
		material.shader = KING_WARNING_SHADER
		king_warning.material = material
		layer.add_child(king_warning)
	king_warning.position = Vector2.ZERO
	king_warning.size = get_viewport_rect().size
	if _king_warning_tween:
		_king_warning_tween.kill()
	var material: ShaderMaterial = king_warning.material
	_king_warning_tween = create_tween()
	_king_warning_tween.tween_method(func(v: float): material.set_shader_parameter("strength", v), 0.0, 1.0, KING_WARNING_TIME * 0.2)
	_king_warning_tween.tween_method(func(v: float): material.set_shader_parameter("strength", v), 1.0, 0.0, KING_WARNING_TIME * 0.8)
	$dzwiek/szach.play()

func moze_ruszyc(figura, cel: Vector2i) -> bool:
	var pieces := _rules_pieces()
	var index := GameRules.piece_index_at(pieces, pozycja(figura))
	return GameRules.is_legal_move(pieces, dostepne_pola, index, cel, active_cards, duck_position)

func czy_szach(kolor: String) -> bool:
	return GameRules.is_in_check(_rules_pieces(), dostepne_pola, kolor, active_cards, duck_position)

func _rules_pieces() -> Array:
	var result: Array = []
	for figura in figury:
		result.append({"type": str(figura.typ), "color": str(figura.kolor), "x": pozycja(figura).x, "y": pozycja(figura).y, "cracked": figura.cracked})
	return result

func _wire_pieces(color: String) -> Array:
	var result: Array = []
	for figura in figury:
		if figura.kolor == color:
			var pole := pozycja(figura)
			result.append([figura.typ, pole.x, pole.y])
	return result

func stoi_figura(pole: Vector2i):
	for figura in figury:
		if pozycja(figura) == pole:
			return figura
	return null

func pozycja(figura) -> Vector2i:
	return _world_to_tile(figura.position)

func dodaj(typ: String, kolor: String, pole: Vector2i) -> void:
	if not pole_na_planszy(pole) or stoi_figura(pole):
		return
	var figura = preload("res://scenes/figura.tscn").instantiate()
	figura.typ = typ
	figura.kolor = kolor
	figura.blueprint = kolor == bot_color
	figura.niezniszczalny = typ == "P" and CardRegistry.any_has(active_cards, "indestructible_pawns")
	figura.zombie = typ == "P" and CardRegistry.has(active_cards, kolor, "boss_horda")
	board_root.add_child(figura)
	figury.append(figura)
	figura.position = _piece_position(pole)

# Logically the piece is gone at once; visually it waits for the capturer, so
# the opponent can already answer while the capture still plays. The smoke is
# already thick by the time the two sprites would start to overlap, and the
# victim vanishes under it then, so they are never seen standing in each other.
func zbicie(figura, capturer = null) -> void:
	figury.erase(figura)
	var arrival: float = capturer.czas_do_konca_przesuniecia() if capturer else 0.0
	if arrival <= 0.0:
		figura.queue_free()
		$dzwiek/zbicie.play()
		return
	var overlap: float = capturer.czas_do_zblizenia(CAPTURE_OVERLAP_DISTANCE)
	var smoke_at := maxf(overlap - Dym.COVER_TIME, 0.0)
	figura.zbij_wizualnie(smoke_at, overlap, TILE_SIZE_3D)
	create_tween().tween_callback($dzwiek/zbicie.play).set_delay(arrival)

# `path` is GameRules.move_path(): the bounce points on the way, then `cel`.
func _przesun(figura, cel: Vector2i, path: Array[Vector2i] = []) -> void:
	var skad: Vector3 = figura.position
	var przez: Array[Vector3] = []
	if figura == chwycona and _drop_visual != null:
		# Dropped by hand: it was carried there, so it skips the route.
		skad = _drop_visual
		_drop_visual = null
	else:
		for pole in path.slice(0, path.size() - 1):
			przez.append(_piece_position(pole))
	figura.position = _piece_position(cel)
	figura.animuj_przesuniecie(skad, TILE_SIZE_3D, przez)

func _teleportuj(figura, cel: Vector2i, smoke_at_target: bool) -> void:
	var skad: Vector3 = figura.position
	figura.position = _piece_position(cel)
	figura.teleportuj(skad, TILE_SIZE_3D, smoke_at_target)

func generacja_pol(rozmiar: int) -> void:
	for x in range(1, rozmiar + 1):
		for y in range(1, rozmiar + 1):
			var pole := Vector2i(x, y)
			dostepne_pola.append(pole)
			_spawn_tile(pole)

func pole_w_granicach(pole: Vector2i) -> bool:
	return pole.x >= board_min and pole.x <= board_max and pole.y >= board_min and pole.y <= board_max

# Every square a tile may go on right now - the same test stan_placement()
# applies to the player's click: inside the size limit, not yet on the board,
# not a permanent hole.
func _free_tile_squares() -> Array[Vector2i]:
	var squares: Array[Vector2i] = []
	for y in range(board_min, board_max + 1):
		for x in range(board_min, board_max + 1):
			var pole := Vector2i(x, y)
			if not pole_na_planszy(pole) and not (pole in holes):
				squares.append(pole)
	return squares

func pole_na_planszy(pole: Vector2i) -> bool:
	return pole in dostepne_pola

func dodaj_pole(pole: Vector2i, animate: bool = false) -> void:
	if not pole_w_granicach(pole) or pole_na_planszy(pole) or pole in holes:
		return
	dostepne_pola.append(pole)
	_spawn_tile(pole, animate)

func _spawn_tile(pole: Vector2i, animate: bool = false) -> void:
	var is_light := (pole.x + pole.y) % 2 == 0
	var tile := BoardTile.create(pole, _tile_to_world(pole), TILE_SIZE_3D, is_light)
	board_root.add_child(tile)
	tiles[pole] = tile
	if animate:
		tile.play_rise_in()

# Casts a ray from the camera through the mouse position onto the board's
# ground plane (y=0) and returns the world hit point, or null if the ray
# never crosses it (shouldn't happen with a downward-tilted camera).
func _mouse_ground_point():
	# Rebase onto the board's own viewport, which need not start at (0, 0) and
	# is not drawn at 1:1 - it renders at real screen pixels and is scaled back
	# down to fit the 2D layout, so undo that scale too (Viewport3D.fit_to_pixels).
	var mouse := (get_viewport().get_mouse_position() - board_container.position) / board_container.scale
	var origin := camera.project_ray_origin(mouse)
	var dir := camera.project_ray_normal(mouse)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, dir)

func _pole_pod_myszka() -> Vector2i:
	var hit = _mouse_ground_point()
	return _world_to_tile(hit) if hit != null else INVALID_POLE

func _tile_to_world(pole: Vector2i) -> Vector3:
	return Vector3(pole.x, 0.0, pole.y) * TILE_SIZE_3D

func _world_to_tile(point: Vector3) -> Vector2i:
	return Vector2i(roundi(point.x / TILE_SIZE_3D), roundi(point.z / TILE_SIZE_3D))

# Pieces/markers stand on top of the tile plane instead of being centered
# inside it - see PIECE_Y.
func _piece_position(pole: Vector2i) -> Vector3:
	return _tile_to_world(pole) + Vector3(0.0, PIECE_Y, 0.0)

# Legal-move hints (settings -> "Podświetlaj legalne ruchy"). Beyond ordinary
# moves this also covers the card mechanics that are otherwise impossible to
# guess at: where a new tile may be dropped, where a hole may be punched and
# where the duck may stand.
func odswiez_podpowiedzi() -> void:
	_hint_key = HINT_KEY_STALE # force the next _update_hints() to rebuild
	_update_hints()

func _update_hints() -> void:
	var key := _hint_signature()
	if key == _hint_key:
		return
	_hint_key = key
	_clear_hints()
	match stan:
		Stany.GRAB:
			_draw_move_hints(chwycona, poczatkowe_pole)
		Stany.SELECT:
			_draw_move_hints(wybrana, pozycja(wybrana) if wybrana else Vector2i.ZERO)
		Stany.PLACEMENT:
			for pole in _tile_placement_targets():
				_spawn_hint(pole, place_hint_material)
		Stany.HOLE_PLACEMENT:
			for pole in dostepne_pola:
				if stoi_figura(pole) == null and pole != duck_position:
					_spawn_hint(pole, capture_hint_material)
		Stany.DUCK:
			for pole in dostepne_pola:
				if _can_place_duck(pole):
					_spawn_hint(pole, place_hint_material)

# Cheap stand-in for "would the hints look any different now?" - the board
# can't change while any of these states is active, so the state plus the
# square being asked about is enough to tell.
func _hint_signature() -> String:
	if not PozycjaOsobista.show_legal_moves or game_finished or not input_enabled:
		return ""
	match stan:
		Stany.GRAB:
			return "grab:%s" % poczatkowe_pole
		Stany.SELECT:
			if not wybrana:
				return ""
			return "select:%s" % pozycja(wybrana)
		Stany.PLACEMENT:
			return "tile:%d" % dostepne_pola.size()
		Stany.HOLE_PLACEMENT:
			return "hole:%d" % dostepne_pola.size()
		Stany.DUCK:
			return "duck:%s" % duck_position
	return ""

func _draw_move_hints(figura, from: Vector2i) -> void:
	if not figura:
		return
	if sandbox and not sandbox_rules:
		for cel in dostepne_pola:
			if cel != from:
				_spawn_hint(cel, move_hint_material)
		return
	# The rules snapshot is built with the moved piece pinned to `from`, not
	# to wherever it currently sits: while it's being dragged its node is
	# under the cursor, which would otherwise poison every legality check.
	var pieces: Array = []
	var index := -1
	for other in figury:
		if other == figura:
			index = pieces.size()
			pieces.append({"type": str(other.typ), "color": str(other.kolor), "x": from.x, "y": from.y})
		else:
			var pole := pozycja(other)
			pieces.append({"type": str(other.typ), "color": str(other.kolor), "x": pole.x, "y": pole.y})
	if index == -1:
		return
	for cel in dostepne_pola:
		if cel == from:
			continue
		if not GameRules.is_legal_move(pieces, dostepne_pola, index, cel, active_cards, duck_position):
			continue
		_spawn_hint(cel, capture_hint_material if _zajete_poza(cel, figura) else move_hint_material)

func _zajete_poza(pole: Vector2i, ignorowana) -> bool:
	for figura in figury:
		if figura != ignorowana and pozycja(figura) == pole:
			return true
	return false

func _tile_placement_targets() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for x in range(board_min, board_max + 1):
		for y in range(board_min, board_max + 1):
			var pole := Vector2i(x, y)
			if not pole_na_planszy(pole) and (sandbox or not (pole in holes)):
				result.append(pole)
	return result

func _spawn_hint(pole: Vector2i, material: StandardMaterial3D) -> void:
	var mesh_instance := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(HINT_SIZE, HINT_SIZE) * TILE_SIZE_3D
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	# Hints are unshaded overlays, not objects: letting them cast would drop a
	# dark square on the plate right under each highlighted move.
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Parented to the tile itself where there is one, so the quad rides along
	# with the plate's levitation and stays exactly HINT_Y above its top face
	# instead of sinking into a plate that has drifted up. PLACEMENT hints
	# mark squares that have no tile yet, so those hang off the board root at
	# the plane the plates rest on.
	var tile = tiles.get(pole)
	if tile != null:
		mesh_instance.position = Vector3(0.0, HINT_Y, 0.0)
		tile.add_child(mesh_instance)
	else:
		mesh_instance.position = _tile_to_world(pole) + Vector3(0.0, HINT_Y, 0.0)
		board_root.add_child(mesh_instance)
	hints.append(mesh_instance)

# Pieces and the duck are placed on the fixed grid, not on the plates, so
# without this they would stand still while the plate under them floats out
# from under their feet. A piece's own node position is what pozycja() reads
# back to tell which square it is on, so that must not be nudged - the drift
# goes on the sprite child instead, where it is purely visual.
func _sync_levitation() -> void:
	for figura in figury:
		if figura == null:
			continue
		# A held piece hangs off the cursor rather than off any one square.
		var tile = tiles.get(pozycja(figura)) if figura != chwycona else null
		figura.ustaw_lewitacje(tile.levitation_offset() if tile != null else Vector3.ZERO,
			tile.basis if tile != null else Basis.IDENTITY)
	if duck_marker != null and duck_marker.visible:
		duck_marker.position = _piece_position(duck_position) + _levitation_at(duck_position)

func _levitation_at(pole: Vector2i) -> Vector3:
	var tile = tiles.get(pole)
	return tile.levitation_offset() if tile != null else Vector3.ZERO

func _clear_hints() -> void:
	for hint in hints:
		hint.queue_free()
	hints.clear()

func _create_duck_marker() -> void:
	duck_marker = Sprite3D.new()
	duck_marker.texture = DUCK_TEXTURE
	duck_marker.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	duck_marker.shaded = false
	duck_marker.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	# Same reason as the hints: an unshaded quad has no business casting, and
	# with a cutout alpha it would cast its whole square, not a duck.
	duck_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The 3D texture-filter enum is not the CanvasItem one - nearest is 0 here.
	duck_marker.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	duck_marker.pixel_size = (TILE_SIZE_3D / 64.0) * 0.28
	duck_marker.visible = false
	board_root.add_child(duck_marker)

func _create_promotion_picker() -> void:
	promotion_picker = PanelContainer.new()
	promotion_picker.visible = false
	promotion_picker.z_index = 10
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	promotion_picker.add_child(box)
	for typ in PROMOTION_CHOICES:
		var button := Button.new()
		button.text = str(PROMOTION_LABELS[typ])
		button.custom_minimum_size = Vector2(68, 54)
		button.pressed.connect(_on_promotion_chosen.bind(typ))
		box.add_child(button)
	add_child(promotion_picker)
	_center_screen_control(promotion_picker, Vector2(300, 70))

func _can_place_duck(pole: Vector2i) -> bool:
	return pole_na_planszy(pole) and pole != duck_position and stoi_figura(pole) == null

func _apply_duck(pole: Vector2i) -> void:
	duck_position = pole
	duck_marker.position = _piece_position(pole)
	duck_marker.visible = true
	$dzwiek/ruch.play()

func koniec_tury() -> void:
	kolor_posuniecia = GameRules.other_color(kolor_posuniecia)
	_warned_move = []
	_flip_freeze()

# boss_goniec_kolorow: before every move a coin freezes all light or all dark
# squares for that move (see CardHooks.is_square_frozen()).
func _flip_freeze() -> void:
	if not CardRegistry.any_has(active_cards, "boss_goniec_kolorow"):
		return
	active_cards[CardHooks.FROZEN_KEY] = randi() % 2
	_refresh_frozen_overlay()

func _refresh_frozen_overlay() -> void:
	for overlay in frozen_overlays:
		if is_instance_valid(overlay):
			overlay.queue_free()
	frozen_overlays.clear()
	if not active_cards.has(CardHooks.FROZEN_KEY):
		return
	for pole in dostepne_pola:
		var tile = tiles.get(pole)
		if tile == null or not CardHooks.is_square_frozen(active_cards, pole):
			continue
		var mesh_instance := MeshInstance3D.new()
		var mesh := PlaneMesh.new()
		mesh.size = Vector2(FROZEN_SIZE, FROZEN_SIZE) * TILE_SIZE_3D
		mesh_instance.mesh = mesh
		mesh_instance.material_override = frozen_material
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh_instance.position = Vector3(0.0, FROZEN_Y, 0.0)
		tile.add_child(mesh_instance)
		frozen_overlays.append(mesh_instance)

func moze_promowac(figura) -> bool:
	if figura.typ != "P" or dostepne_pola.is_empty():
		return false
	return pozycja(figura).y == GameRules.edge_row(dostepne_pola, figura.kolor)

func koniec_gry(kolor_wygranej := "", from_network := false) -> void:
	if sandbox:
		return
	if game_finished:
		return
	_end_board_play()
	if NetworkManager.is_online:
		if not from_network:
			NetworkManager.submit_action({"type": "game_over", "winner": kolor_wygranej})
		if NetworkManager.is_host:
			NetworkManager.close_room()
		else:
			NetworkManager.reset()
	# Online shows a big "W FAPS"/"L FAPS" from this viewer's own perspective;
	# local just names the winner - both players watch the same screen, so
	# there's no "you" to call out.
	if kolor_wygranej.is_empty():
		_show_result("Remis", "")
	else:
		var big := ""
		if NetworkManager.is_online:
			big = "W FAPS" if kolor_wygranej == my_color else "L FAPS"
		_show_result(str(player_nicknames.get(kolor_wygranej, "")) + " wygrywa", big)

# The match is over: the board stays up exactly as it ended, but nothing on it
# can be touched any more (_process stops reading input once game_finished).
func _end_board_play() -> void:
	game_finished = true
	_cancel_grab()
	promotion_picker.visible = false
	if coin_window:
		coin_window.queue_free()
		coin_window = null

# The result sits in a bar along the bottom over the final position, and only
# "Powrót do menu" leaves it. It waits for the last move's slide and smoke to
# finish, so that move is seen before the verdict covers anything.
func _show_result(message: String, big_text: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var bar := PanelContainer.new()
	bar.visible = false
	layer.add_child(bar)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 28)
	bar.add_child(row)
	var message_label := Label.new()
	message_label.text = message
	message_label.add_theme_font_size_override("font_size", 24)
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(message_label)
	if not big_text.is_empty():
		var big_label := Label.new()
		big_label.text = big_text
		big_label.add_theme_font_size_override("font_size", 36)
		big_label.modulate = Color(0.3, 1.0, 0.3) if big_text.begins_with("W") else Color(1.0, 0.3, 0.3)
		row.add_child(big_label)
	if not boss_fight_setup.is_empty():
		var retry_button := Button.new()
		retry_button.text = "Spróbuj ponownie"
		retry_button.pressed.connect(func():
			PozycjaOsobista.boss_retry = boss_fight_setup.duplicate()
			get_tree().reload_current_scene()
		)
		row.add_child(retry_button)
	if not NetworkManager.is_online:
		var setup_button := Button.new()
		setup_button.text = "Ustawianie pozycji"
		setup_button.pressed.connect(_open_setup_over_result.bind(layer))
		row.add_child(setup_button)
	var back_button := Button.new()
	back_button.text = "Powrót do menu"
	back_button.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/menu glowne.tscn"))
	row.add_child(back_button)
	var place := func():
		var screen := get_viewport_rect().size
		var size := Vector2(maxf(520.0, bar.get_combined_minimum_size().x + 48.0), maxf(56.0, bar.get_combined_minimum_size().y))
		bar.size = size
		bar.position = Vector2(((screen.x - size.x) / 2.0), screen.y - size.y - 12.0).round()
	get_viewport().size_changed.connect(place)
	var delay := RESULT_DELAY + _extra_result_delay
	for figura in figury:
		delay = maxf(delay, figura.czas_do_konca_przesuniecia() + RESULT_DELAY + _extra_result_delay)
	# A tween on the bar's own layer dies with the scene if it is left first.
	var reveal := layer.create_tween()
	reveal.tween_interval(delay)
	reveal.tween_callback(func():
		place.call()
		bar.visible = true)

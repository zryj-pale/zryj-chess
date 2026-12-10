extends Node3D

@export var typ: String
@export var kolor: String
# Figury botów i bossów: negatyw jasnego drewna ("blueprint"), w każdym kolorze.
# Ustawiać przed dodaniem do sceny, albo wywołać promocja(typ), żeby odświeżyć.
@export var blueprint := false
# indestructible_pawns: czy ta figura jest niezniszczalna (stalowy wygląd).
# Ustawiać przed dodaniem do sceny - nie zmienia się w trakcie meczu.
@export var niezniszczalny := false
# boss_horda: pion hordy - pozszywany z łat materiału zombie zamiast drewna.
# Ustawiać przed dodaniem do sceny, jak niezniszczalny.
@export var zombie := false
# tower_breaker/Mur: pierwsze starcie z niezniszczalną figurą tylko ją kruszy
# zamiast zbijać (patrz CardHooks.is_capture_blocked()) - main.gd ustawia to
# i wywołuje odswiez_wyglad().
var cracked := false

# Modele stoją podstawą na kafelku. Ich rzeczywisty widok perspektywiczny
# jest renderowany ze wspólną gęstością pikseli, także podczas ruchu.
const PIECE_Y := 0.5 # main.gd/ustawianie.gd stawiają figurę pół kratki nad płytą
const MODEL_SPRITE := preload("res://scripts/piece_pixel_render.gd")
# indestructible_pawns: niezniszczalny pionek dostaje osobną, mocno
# zdecymowaną (108 trójkątów zamiast ~900) bryłę zamiast zwykłego modelu -
# jej duże, płaskie ściany czytają się jako przyspawane płyty pancerza,
# czego gęsta, drobna siatka zwykłego modelu nigdy by nie dała (patrz
# STEEL_TRIANGLE_EDGE_* w piece_pixel_render.gd). Na razie tylko pionek -
# inne figury (uszy skoczka, mitra gońca...) straciłyby sylwetkę przy
# podobnej decymacji.
const PIONEK_SKORUPA := preload("res://assets/nowe modele 3.10.2026/pionek_skorupa.glb")
# boss_horda: lekko krzywe piony zszyte z łat tkanin, z czarnymi szwami.
# Każdy pion hordy losuje jeden wariant, żeby horda nie była klonami.
const PIONKI_ZOMBIE: Array[PackedScene] = [
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_1.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_2.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_3.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_4.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_5.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_6.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_7.glb"),
	preload("res://assets/nowe modele 3.10.2026/zombie/pionek_zombie_8.glb"),
]

# Node3D nie ma własnego modulate; kolor przekazujemy gotowym sprite'om.
var modulate: Color = Color.WHITE:
	get:
		return _modulate
	set(value):
		_modulate = value
		_odswiez_zabarwienie()

var _modulate := Color.WHITE

const WSPOLRZEDNE_SPRITE = {
	"b_pionkler" : Rect2(0, 0, 64, 64),
	"b_skoczek" : Rect2(64, 0, 64, 64),
	"b_goniec" : Rect2(128, 0, 64, 64),
	"b_wieza" : Rect2(192, 0, 64, 64),
	"b_hetman" : Rect2(256, 0, 64, 64),
	"b_krol" : Rect2(320, 0, 64, 64),
	"c_pionkler" : Rect2(0, 64, 64, 64),
	"c_skoczek" : Rect2(64, 64, 64, 64),
	"c_goniec" : Rect2(128, 64, 64, 64),
	"c_wieza" : Rect2(192, 64, 64, 64),
	"c_hetman" : Rect2(256, 64, 64, 64),
	"c_krol" : Rect2(320, 64, 64, 64)
	}

const NAZWY = {
	"Sb":"b_skoczek",
	"Gb":"b_goniec",
	"Pb":"b_pionkler",
	"Wb":"b_wieza",
	"Hb":"b_hetman",
	"Kb":"b_krol",
	"Sc":"c_skoczek",
	"Gc":"c_goniec",
	"Pc":"c_pionkler",
	"Wc":"c_wieza",
	"Hc":"c_hetman",
	"Kc":"c_krol",
	# Boss "Mur": its segments are drawn as rooks.
	"Mb":"b_wieza",
	"Mc":"c_wieza"
	}

const SLIDE_MIN_TIME := 0.16
const SLIDE_TIME_PER_TILE := 0.045
const SLIDE_MAX_TIME := 0.4
const SLIDE_MAX_TIME_WITH_BOUNCES := 0.65
const KNIGHT_HOP_HEIGHT := 0.6
const Dym := preload("res://scripts/dym.gd")

# Czarne mają te same drewniane modele co białe, tylko przyciemnione.
const PRZYCIEMNIENIE_CZARNYCH := 0.42

var _model_sprite: Sprite3D
# Przesunięcie jest czysto wizualne: position (czytane przez logikę) jest już
# na polu docelowym, a zawartość dogania je od starego miejsca. Dzięki temu
# animacja nigdy nie blokuje tury - kolejny ruch można wykonać od razu.
var _slide_offset := Vector3.ZERO
var _slide_lift := 0.0
var _slide_duration := 0.0
var _slide_length := 0.0
var _slide_ease_power := 3.0 # TRANS_CUBIC / TRANS_QUAD with EASE_OUT
var _slide_tween: Tween
var _lev_offset := Vector3.ZERO
var _lev_basis := Basis.IDENTITY

func _ready() -> void:
	_utworz_segment_muru()
	# Must happen before _posadz_modele(), which measures the model it finds
	# on the tile to sit it on its feet - swapping afterwards would leave it
	# floating/sunk by whatever the decimated shell's bounds differ by.
	if zombie and typ == "P":
		_podmien_model_pionka(model_dla("P", kolor), PIONKI_ZOMBIE.pick_random())
	elif niezniszczalny and typ == "P":
		_podmien_model_pionka(model_dla("P", kolor), PIONEK_SKORUPA)
	_posadz_modele()
	_zastosuj_typ()

# Boss "Mur": każdy segment to ścięty ostrosłup - kwadratowa podstawa, mniejszy
# kwadrat u góry, ściany boczne to wysokie trapezy. Budowany w kodzie i
# podpinany jak modele z plików, więc przechodzi przez ten sam pikselowy render.
const MUR_DOL := 0.9 # bok podstawy, w polach
const MUR_GORA := 0.55 # bok górnej ściany
const MUR_WYSOKOSC := 0.95
const DREWNO := preload("res://assets/skoczek czarny_wood texture.jpg")

func _utworz_segment_muru() -> void:
	# A cylinder with 4 sides is exactly a square frustum; Godot builds its
	# faces, normals and UVs. Its corners sit on a circle, so the radius is
	# half the diagonal, and a 45 degree turn lines the sides up with the board.
	var bryla := CylinderMesh.new()
	bryla.radial_segments = 4
	bryla.rings = 1
	bryla.bottom_radius = MUR_DOL * 0.5 * sqrt(2.0)
	bryla.top_radius = MUR_GORA * 0.5 * sqrt(2.0)
	bryla.height = MUR_WYSOKOSC
	bryla.cap_bottom = false # never seen on the board
	var material := StandardMaterial3D.new()
	material.albedo_texture = DREWNO
	bryla.material = material
	var siatka := MeshInstance3D.new()
	siatka.name = "Bryla"
	siatka.mesh = bryla
	siatka.rotation = Vector3(0.0, PI / 4.0, 0.0)
	var model := Node3D.new()
	model.name = "MurSegment"
	model.add_child(siatka)
	$Zawartosc.add_child(model)

# Pozycja figury jest tym, co czyta logika szachowa, więc dryf płyty nie może jej
# ruszać - dlatego przesuwa się tylko zawartość.
func ustaw_lewitacje(offset: Vector3, tile_basis := Basis.IDENTITY) -> void:
	_lev_offset = offset
	_lev_basis = tile_basis
	_odswiez_transform()

func _odswiez_transform() -> void:
	# Rotate around the foot, half a tile below the logical piece origin.
	var pivot := Vector3(0, -PIECE_Y, 0)
	var orientation := _lev_basis if model_dla(typ, kolor) != null else Basis.IDENTITY
	var visual := _lev_offset + _slide_offset + Vector3(0, _slide_lift, 0)
	($Zawartosc as Node3D).transform = Transform3D(orientation, visual + pivot - orientation * pivot)

# Wywoływane PO ustawieniu position na nowym polu; `skad` to miejsce, w którym
# figurę było widać przed ruchem, a `przez` - punkty po drodze (np. odbicia
# gońca), w tych samych współrzędnych co position. Ruch w trakcie trwającej
# animacji rusza z miejsca, w którym figura akurat jest, więc nic nie przeskakuje.
func animuj_przesuniecie(skad: Vector3, tile_size := 1.0, przez: Array[Vector3] = []) -> void:
	var punkty: Array[Vector3] = [skad + _slide_offset - position]
	for punkt in przez:
		punkty.append(punkt - position)
	punkty.append(Vector3.ZERO)
	_przerwij_tween()
	var dlugosc := 0.0
	for i in range(1, punkty.size()):
		dlugosc += punkty[i - 1].distance_to(punkty[i])
	var tiles := dlugosc / tile_size
	if tiles < 0.01:
		zakoncz_przesuniecie()
		return
	var max_czas := SLIDE_MAX_TIME if przez.is_empty() else SLIDE_MAX_TIME_WITH_BOUNCES
	_slide_duration = clampf(SLIDE_MIN_TIME + tiles * SLIDE_TIME_PER_TILE, SLIDE_MIN_TIME, max_czas)
	var hop := KNIGHT_HOP_HEIGHT * tile_size if typ == "S" and tiles > 1.0 else 0.0
	_slide_tween = create_tween()
	_slide_tween.tween_method(func(t: float) -> void:
		_slide_offset = _punkt_na_lamanej(punkty, t * dlugosc)
		_slide_lift = sin(t * PI) * hop
		_odswiez_transform()
	, 0.0, 1.0, _slide_duration).set_trans(Tween.TRANS_CUBIC if przez.is_empty() else Tween.TRANS_QUAD)\
		.set_ease(Tween.EASE_OUT)
	_slide_tween.tween_callback(zakoncz_przesuniecie)
	_slide_length = dlugosc
	_slide_ease_power = 3.0 if przez.is_empty() else 2.0
	_slide_offset = punkty[0]
	_odswiez_transform()

static func _punkt_na_lamanej(punkty: Array[Vector3], droga: float) -> Vector3:
	for i in range(1, punkty.size()):
		var odcinek := punkty[i - 1].distance_to(punkty[i])
		if droga <= odcinek and odcinek > 0.0:
			return punkty[i - 1].lerp(punkty[i], droga / odcinek)
		droga -= odcinek
	return punkty[punkty.size() - 1]

# Teleportacja (zamiana skoczkiem): figurę nadal widać w starym miejscu, aż
# kłąb dymu ją zasłoni, a wtedy przeskakuje bez żadnego ruchu.
func teleportuj(skad: Vector3, tile_size := 1.0, dym_u_celu := true) -> void:
	_przerwij_tween()
	Dym.spawn(get_parent(), skad + _slide_offset + _srodek_figury(tile_size), tile_size)
	if dym_u_celu:
		Dym.spawn(get_parent(), position + _srodek_figury(tile_size), tile_size)
	_slide_offset = skad + _slide_offset - position
	_slide_duration = Dym.COVER_TIME
	_slide_length = 0.0
	_slide_tween = create_tween()
	_slide_tween.tween_interval(Dym.COVER_TIME)
	_slide_tween.tween_callback(zakoncz_przesuniecie)
	_odswiez_transform()

func _srodek_figury(tile_size: float) -> Vector3:
	return _lev_offset + Vector3(0.0, -0.05 * tile_size, 0.0)

func _przerwij_tween() -> void:
	if _slide_tween != null:
		_slide_tween.kill()
		_slide_tween = null

func zakoncz_przesuniecie() -> void:
	_przerwij_tween()
	_slide_offset = Vector3.ZERO
	_slide_lift = 0.0
	_odswiez_transform()

# Zbita figura znika w kłębie dymu: dym wybucha po `dym_za` sekundach, a sama
# figura znika pod nim po `znika_za`.
func zbij_wizualnie(dym_za: float, znika_za: float, tile_size := 1.0) -> void:
	var tween := create_tween()
	tween.tween_interval(dym_za)
	tween.tween_callback(func() -> void:
		Dym.spawn(get_parent(), position + _slide_offset + _srodek_figury(tile_size), tile_size))
	tween.tween_interval(maxf(znika_za - dym_za, 0.0))
	tween.tween_callback(queue_free)

# boss_kat: the executed king bursts apart. Its current pixel-rendered image
# is snapshotted and cut into small square chunks, each its own quad placed
# exactly where that part of the king was, so for one frame nothing changes -
# then every chunk flies outward (away from the king's centre, plus a kick
# towards the camera and upward), tumbles, falls under gravity and fades.
const WYBUCH_KAWALEK := 5 # texels per chunk side
const WYBUCH_CZAS := 1.1
const WYBUCH_PREDKOSC := 2.6 # world units/s at the outer rim
const WYBUCH_GRAWITACJA := 6.0

func eksploduj(tile_size := 1.0) -> void:
	_przerwij_tween()
	if _model_sprite == null or _model_sprite.texture == null:
		visible = false
		return
	var image := _model_sprite.texture.get_image()
	if image == null or image.is_empty():
		visible = false
		return
	var snapshot := ImageTexture.create_from_image(image)
	var source_transform := _model_sprite.global_transform
	var px := _model_sprite.pixel_size
	var size := image.get_size()
	var parent := get_parent() as Node3D
	var right := source_transform.basis.x.normalized()
	var up := source_transform.basis.y.normalized()
	var toward_camera := source_transform.basis.z.normalized()
	var radius := maxf(size.x, size.y) * 0.5
	for cy in range(0, size.y, WYBUCH_KAWALEK):
		for cx in range(0, size.x, WYBUCH_KAWALEK):
			var cell := Rect2i(cx, cy, mini(WYBUCH_KAWALEK, size.x - cx), mini(WYBUCH_KAWALEK, size.y - cy))
			if not _ma_piksele(image, cell):
				continue
			var chunk := Sprite3D.new()
			chunk.texture = snapshot
			chunk.region_enabled = true
			chunk.region_rect = Rect2(cell)
			chunk.pixel_size = px
			chunk.shaded = false
			chunk.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk.modulate = _model_sprite.modulate
			# Offset of this cell's centre from the image centre, in texels
			# (image y grows downward, the sprite's up axis the other way).
			var from_center := Vector2(cx + cell.size.x * 0.5 - size.x * 0.5, size.y * 0.5 - (cy + cell.size.y * 0.5))
			parent.add_child(chunk)
			chunk.global_transform = Transform3D(source_transform.basis, source_transform.origin + (right * from_center.x + up * from_center.y) * px)
			var outward := (right * from_center.x + up * from_center.y).normalized() if from_center.length() > 0.01 else up
			var speed := WYBUCH_PREDKOSC * tile_size * (0.45 + 0.75 * clampf(from_center.length() / radius, 0.0, 1.0)) * randf_range(0.7, 1.3)
			var velocity := outward * speed + toward_camera * randf_range(-0.4, 1.2) * tile_size + Vector3.UP * randf_range(0.8, 2.2) * tile_size
			var spin := randf_range(-14.0, 14.0)
			var start := chunk.global_transform
			var tween := chunk.create_tween()
			tween.tween_method(func(t: float) -> void:
				var offset := velocity * t + Vector3.DOWN * 0.5 * WYBUCH_GRAWITACJA * tile_size * t * t
				var basis := start.basis.rotated(toward_camera, spin * t)
				chunk.global_transform = Transform3D(basis, start.origin + offset)
				chunk.modulate.a = clampf(1.0 - (t / WYBUCH_CZAS - 0.55) / 0.45, 0.0, 1.0)
			, 0.0, WYBUCH_CZAS * randf_range(0.8, 1.0), WYBUCH_CZAS)
			tween.tween_callback(chunk.queue_free)
	Dym.spawn(parent, position + _srodek_figury(tile_size), tile_size)
	visible = false

func _ma_piksele(image: Image, cell: Rect2i) -> bool:
	for y in range(cell.position.y, cell.end.y):
		for x in range(cell.position.x, cell.end.x):
			if image.get_pixel(x, y).a > 0.5:
				return true
	return false

func czas_do_konca_przesuniecia() -> float:
	if _slide_tween == null or not _slide_tween.is_valid():
		return 0.0
	return maxf(_slide_duration - _slide_tween.get_total_elapsed_time(), 0.0)

# Za ile sekund do celu zostanie mniej niż `odleglosc` drogi - odwrócona
# krzywa EASE_OUT z animuj_przesuniecie(): pozostała droga = L * (1 - x)^p.
func czas_do_zblizenia(odleglosc: float) -> float:
	if czas_do_konca_przesuniecia() <= 0.0 or _slide_length <= odleglosc:
		return 0.0
	var x := 1.0 - pow(odleglosc / _slide_length, 1.0 / _slide_ease_power)
	return maxf(x * _slide_duration - _slide_tween.get_total_elapsed_time(), 0.0)

# Re-runs the model/texture setup without changing typ/kolor - for `cracked`
# taking effect after it's flipped from outside (main.gd).
func odswiez_wyglad() -> void:
	_zastosuj_typ()

func promocja(typ_figury) -> void:
	typ = typ_figury
	_zastosuj_typ()

func _modele() -> Array[Node3D]:
	return [$Zawartosc/SkoczekBialy, $Zawartosc/SkoczekCzarny,
		$Zawartosc/PionekBialy, $Zawartosc/PionekCzarny,
		$Zawartosc/KrolowaBiala, $Zawartosc/KrolowaCzarna,
		$Zawartosc/KrolBialy, $Zawartosc/KrolCzarny,
		$Zawartosc/GoniecBialy, $Zawartosc/GoniecCzarny,
		$Zawartosc/WiezaBiala, $Zawartosc/WiezaCzarna,
		$Zawartosc/MurSegment]

# Czarny kolor dostaje model czarny, każdy inny biały - figura nigdy nie zostaje
# bez bryły, nawet gdyby kiedyś doszedł typ bez własnego modelu.
func model_dla(typ_figury: String, kolor_figury: String) -> Node3D:
	match typ_figury:
		"S":
			return $Zawartosc/SkoczekCzarny if kolor_figury == "c" else $Zawartosc/SkoczekBialy
		"P":
			return $Zawartosc/PionekCzarny if kolor_figury == "c" else $Zawartosc/PionekBialy
		"H":
			return $Zawartosc/KrolowaCzarna if kolor_figury == "c" else $Zawartosc/KrolowaBiala
		"K":
			return $Zawartosc/KrolCzarny if kolor_figury == "c" else $Zawartosc/KrolBialy
		"G":
			return $Zawartosc/GoniecCzarny if kolor_figury == "c" else $Zawartosc/GoniecBialy
		"W":
			return $Zawartosc/WiezaCzarna if kolor_figury == "c" else $Zawartosc/WiezaBiala
		"M":
			return get_node_or_null("Zawartosc/MurSegment")
	return null

# indestructible_pawns / boss_horda: swaps the pawn wrapper's Model child for
# the steel shell or the zombie patchwork. Called once from _ready(), before
# _posadz_modele() measures feet - niezniszczalny/zombie/typ are fixed at
# spawn (see the exports above), so there is no later point where this needs
# to run again or be undone.
func _podmien_model_pionka(wrapper: Node3D, scena: PackedScene) -> void:
	if wrapper == null:
		return
	var stary := wrapper.get_node_or_null("Model")
	if stary != null:
		wrapper.remove_child(stary)
		stary.queue_free()
	var nowy: Node3D = scena.instantiate()
	nowy.name = "Model"
	wrapper.add_child(nowy)

func _zastosuj_typ() -> void:
	var model := model_dla(typ, kolor)
	for wezel in _modele():
		wezel.visible = false
	if _model_sprite != null:
		_model_sprite.visible = false
		_model_sprite.queue_free()
		_model_sprite = null
	if model != null:
		_model_sprite = MODEL_SPRITE.new()
		$Zawartosc.add_child(_model_sprite)
		# The knight's broad faces read brighter than the other wooden models.
		var wood_tint := Color(0.88, 0.88, 0.88) if typ == "S" else Color.WHITE
		if niezniszczalny:
			# Steel instead of wood: a cold grey, dirtied and darkened a touch
			# once cracked, so the damage reads even before it's finished off.
			wood_tint = Color(0.5, 0.53, 0.56) if not cracked else Color(0.4, 0.37, 0.34)
		var jasnosc := PRZYCIEMNIENIE_CZARNYCH if kolor == "c" and not blueprint else 1.0
		# The fabric colours are the whole look: no dark-side dimming or
		# blueprint negative, which would turn pink stripes green.
		var patchwork := zombie and typ == "P"
		if patchwork:
			jasnosc = 1.0
		_model_sprite.configure(model, true, wood_tint, blueprint and not patchwork, jasnosc, niezniszczalny, patchwork)
	($Zawartosc/tekstura as Sprite3D).visible = model == null
	if model == null:
		var nazwa: String = NAZWY.get(typ + kolor, NAZWY["Pb"])
		($Zawartosc/tekstura as Sprite3D).region_rect = WSPOLRZEDNE_SPRITE[nazwa]
	_ustaw_cien(model)
	_odswiez_zabarwienie()

# Origin modelu nie leży w jego stopach, więc figura postawiona na PIECE_Y
# wisiałaby pół kratki nad swoim polem. Mierzone z bryły i wyrównywane dla
# każdego modelu osobno, żeby podmiana modelu nie przesuwała figury.
func _posadz_modele() -> void:
	for model in _modele():
		var dol := INF
		var gora := -INF
		var punkty: Array[Vector3] = []
		for siatka in _siatki(model):
			var wzgledem: Transform3D = global_transform.affine_inverse() * siatka.global_transform
			for surface in siatka.mesh.get_surface_count():
				var vertices: PackedVector3Array = siatka.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
				for vertex in vertices:
					var punkt: Vector3 = wzgledem * vertex
					punkty.append(punkt)
					dol = minf(dol, punkt.y)
					gora = maxf(gora, punkt.y)
		if dol == INF:
			continue
		# The imported base is slightly uneven: its opposite edge is higher
		# than the lowest one. Include the bottom 5% of the model so the
		# footprint contains the entire plinth, not only its lowest edge.
		var base_height := (gora - dol) * 0.05
		var base_min := Vector2(INF, INF)
		var base_max := Vector2(-INF, -INF)
		for punkt in punkty:
			if punkt.y <= dol + base_height:
				base_min = base_min.min(Vector2(punkt.x, punkt.z))
				base_max = base_max.max(Vector2(punkt.x, punkt.z))
		var center := (base_min + base_max) * 0.5
		model.position -= Vector3(center.x, dol + PIECE_Y, center.y)

func _siatki(wezel: Node) -> Array[MeshInstance3D]:
	var wynik: Array[MeshInstance3D] = []
	for dziecko in wezel.get_children():
		if dziecko is MeshInstance3D:
			wynik.append(dziecko)
		wynik.append_array(_siatki(dziecko))
	return wynik

func _odswiez_zabarwienie() -> void:
	var sprite := get_node_or_null("Zawartosc/tekstura") as Sprite3D
	if sprite != null:
		sprite.modulate = _modulate
	if _model_sprite != null:
		_model_sprite.modulate = _modulate

# Cień rzuca niewidoczna kopia modelu, zamiast prostokąta sprite'a.
func _ustaw_cien(model: Node3D) -> void:
	var cien := $Zawartosc/Cien as Node3D
	for dziecko in cien.get_children():
		dziecko.queue_free()
	if model == null:
		return
	for siatka in _siatki(model):
		var kopia := MeshInstance3D.new()
		kopia.mesh = siatka.mesh
		kopia.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		kopia.layers = 1
		cien.add_child(kopia)
		# Transformacja GLOBALNA, a nie lokalna mesha: mesh siedzi wewnątrz
		# modelu, który ma własną skalę 0.04, więc skopiowanie samego jego
		# transformu dawało cień 25 razy za duży - zalewał całą planszę.
		# Rodzicem jest Zawartość, więc kopia jedzie razem z lewitacją płyty.
		kopia.global_transform = siatka.global_transform

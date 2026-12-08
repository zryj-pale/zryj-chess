extends Node

# Jedna muzyka dla całej gry (autoload "Muzyka"). Sceny mówią tylko, co ma
# grać - graj() albo graj_playliste() - a odtwarzacz przeżywa zmiany scen.
# Dzięki temu utwory nigdy się na siebie nie nakładają, a ekrany grające to
# samo (kreator armii i kolekcja kart) przechodzą jeden w drugi bez restartu.
# Gra na szynie "Music", którą wycisza przełącznik w ustawieniach.

# Głośność, do której wyrównane są wszystkie utwory. "lufs" to zmierzona
# głośność pliku (ffmpeg -af ebur128); utwór gra z wzmocnieniem CEL - lufs,
# więc przejście między utworami nie skacze głośnością. -15, a nie głośniej:
# termofor ma szczyty na 0 dB i każde podgłośnienie by go przesterowało.
const CEL_LUFS := -15.0
const UTWORY := {
	"menu": {"plik": "res://audio/untitled.wav", "lufs": -11.4, "petla": true},
	"lobby": {"plik": "res://audio/chess ost.wav", "lufs": -16.1, "petla": true},
	"kreator": {"plik": "res://audio/jolly beat na jolly dzien vaporwave version.mp3", "lufs": -5.5, "petla": true},
	"moneta": {"plik": "res://audio/bruno phonk.wav", "lufs": -3.9, "petla": true, "tempo": 1.3},
	"starbucks": {"plik": "res://audio/starbucks phonk.mp3", "lufs": -6.1, "tempo": 0.8},
	"pies": {"plik": "res://audio/pies.ogg", "lufs": -6.3},
	"beat2": {"plik": "res://audio/beat2.ogg", "lufs": -2.9},
	# Wycięte z dłuższego nagrania: trzy powtórzenia dwutaktowego wzoru,
	# z przenikaniem na styku, więc zapętla się bez trzasku.
	"beat3": {"plik": "res://audio/beat3.ogg", "lufs": -7.4, "petla": true},
	"termofor": {"plik": "res://audio/termofor.mp3", "lufs": -14.6, "petla": true},
}
# Zwykłe mecze (lokalne, online, sandbox): losowa kolejność, utwór po utworze.
const MECZ: Array[String] = ["pies", "beat2", "starbucks"]
const WYCISZENIE := 0.35 # sekundy wyciszania poprzedniego utworu przy zmianie

var _player: AudioStreamPlayer
var _aktualny := ""
var _playlista: Array[String] = []
var _kolejka: Array[String] = []
var _zmiana: Tween

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = &"Music"
	_player.finished.connect(_on_finished)
	add_child(_player)

## Gra jeden utwór w pętli. Gdy właśnie on już gra, nic nie robi.
func graj(nazwa: String) -> void:
	if _playlista.is_empty() and _aktualny == nazwa and _player.playing:
		return
	_playlista.clear()
	_kolejka.clear()
	_zmien_na(nazwa)

## Gra utwory z listy w losowej kolejności, jeden po drugim, bez końca.
## Gdy ta sama lista już gra, nic nie robi.
func graj_playliste(nazwy: Array[String]) -> void:
	if _playlista == nazwy and _player.playing:
		return
	_playlista = nazwy.duplicate()
	_kolejka.clear()
	_zmien_na(_nastepny())

func zatrzymaj() -> void:
	_playlista.clear()
	_kolejka.clear()
	_zmien_na("")

func aktualny() -> String:
	return _aktualny

func _nastepny() -> String:
	if _kolejka.is_empty():
		_kolejka = _playlista.duplicate()
		_kolejka.shuffle()
		# Nowa runda nie zaczyna się od utworu, który właśnie się skończył.
		if _kolejka.size() > 1 and _kolejka[0] == _aktualny:
			_kolejka.append(_kolejka.pop_front())
	return _kolejka.pop_front()

func _on_finished() -> void:
	if not _playlista.is_empty():
		_start(_nastepny())

# Poprzedni utwór szybko cichnie, dopiero potem rusza nowy.
func _zmien_na(nazwa: String) -> void:
	if _zmiana != null and _zmiana.is_valid():
		_zmiana.kill()
	if not _player.playing:
		_start(nazwa)
		return
	_zmiana = create_tween()
	_zmiana.tween_property(_player, "volume_db", -40.0, WYCISZENIE)
	_zmiana.tween_callback(_start.bind(nazwa))

func _start(nazwa: String) -> void:
	_aktualny = nazwa
	_player.stop()
	if nazwa.is_empty() or not UTWORY.has(nazwa):
		_aktualny = ""
		return
	var utwor: Dictionary = UTWORY[nazwa]
	var stream: AudioStream = load(str(utwor["plik"]))
	var petla := bool(utwor.get("petla", false))
	if stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		stream.loop = petla
	elif stream is AudioStreamWAV:
		# A WAV already imported as a loop keeps its own loop points.
		var wav := stream as AudioStreamWAV
		if not petla:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
		elif wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * wav.mix_rate)
	_player.stream = stream
	_player.pitch_scale = float(utwor.get("tempo", 1.0))
	_player.volume_db = CEL_LUFS - float(utwor["lufs"])
	_player.play()

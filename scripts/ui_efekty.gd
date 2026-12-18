extends Node

# Hover juice for every Button in the game: as one enters the tree it gets a
# tilt shader (shaders/przechyl_ui.gdshader) and a small driver node that
# springs the tilt and scale towards the cursor while it is hovered, squishes
# it on press, and lets it wobble back to rest afterwards.
#
# Buttons flagged with the "karta" meta (the card collection) lean harder and
# catch a moving sheen. A button opts out with the "bez_przechylu" meta, and
# one that already carries its own material is left alone.

const SHADER := preload("res://shaders/przechyl_ui.gdshader")

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if not node is Button or node is CheckBox or node is CheckButton:
		return
	# The button's own children and metas are usually set up right after
	# add_child (code-built buttons), so decide on the next idle frame.
	_podlacz.call_deferred(node)

func _podlacz(button: Button) -> void:
	if not is_instance_valid(button) or not button.is_inside_tree():
		return
	if button.material != null or button.has_meta("bez_przechylu"):
		return
	if button.has_node("PrzechylUi"):
		return
	var driver := PrzechylUi.new()
	driver.name = "PrzechylUi"
	button.add_child(driver, false, Node.INTERNAL_MODE_BACK)

class PrzechylUi extends Node:
	# Spring constants: stiff enough to follow the cursor, damped just under
	# critical so letting go overshoots once.
	const SPREZYSTOSC := 260.0
	const TLUMIENIE := 18.0

	var button: Button
	var mat: ShaderMaterial
	var karta := false

	var przechyl := Vector2.ZERO
	var przechyl_v := Vector2.ZERO
	var skala := 1.0
	var skala_v := 0.0
	var blask := 0.0
	var blask_punkt := Vector2(0.5, 0.5)
	var wcisniety := false

	func _ready() -> void:
		button = get_parent() as Button
		karta = button.has_meta("karta")
		mat = ShaderMaterial.new()
		mat.shader = SHADER
		button.material = mat
		button.resized.connect(_odswiez_rozmiar)
		button.button_down.connect(func(): wcisniety = true)
		button.button_up.connect(func(): wcisniety = false)
		_odswiez_rozmiar()

	func _odswiez_rozmiar() -> void:
		mat.set_shader_parameter("rozmiar", button.size)

	func _process(delta: float) -> void:
		delta = minf(delta, 1.0 / 30.0)
		var aktywny := button.is_hovered() and not button.disabled
		var max_kat := deg_to_rad(16.0 if karta else 7.0)
		var cel_przechyl := Vector2.ZERO
		var cel_skala := 1.0
		var cel_blask := 0.0
		if aktywny:
			var rel := button.get_local_mouse_position() / button.size
			rel = rel.clamp(Vector2.ZERO, Vector2.ONE)
			cel_przechyl = (rel - Vector2(0.5, 0.5)) * 2.0 * max_kat
			cel_skala = 1.08 if karta else 1.05
			cel_blask = 1.0 if karta else 0.35
			blask_punkt = blask_punkt.lerp(rel, minf(1.0, delta * 14.0))
		if karta and button.toggle_mode and button.button_pressed:
			cel_skala = maxf(cel_skala, 1.04)
		if wcisniety:
			cel_skala *= 0.94

		przechyl_v += (cel_przechyl - przechyl) * SPREZYSTOSC * delta
		przechyl_v *= exp(-TLUMIENIE * delta)
		przechyl += przechyl_v * delta
		skala_v += (cel_skala - skala) * SPREZYSTOSC * delta
		skala_v *= exp(-TLUMIENIE * delta)
		skala += skala_v * delta
		blask = move_toward(blask, cel_blask, delta * 4.0)

		var spoczynek := przechyl.length() < 0.0005 and absf(skala - 1.0) < 0.0005 \
				and przechyl_v.length() < 0.001 and absf(skala_v) < 0.001 and blask <= 0.0
		# Draw above neighbours while lifted, so a growing card isn't cut by
		# the next one in its grid.
		button.z_index = 0 if spoczynek else 1
		mat.set_shader_parameter("przechyl", przechyl)
		mat.set_shader_parameter("skala", skala)
		mat.set_shader_parameter("blask", blask)
		mat.set_shader_parameter("blask_punkt", blask_punkt)

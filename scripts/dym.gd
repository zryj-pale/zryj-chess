extends RefCounted

# Kłąb dymu zasłaniający figurę - przy zbiciu i przy teleportacji skoczka.
# Gęstnieje w ciągu COVER_TIME, więc podmiana figury pod nim w tym momencie
# jest niewidoczna, potem się rozwiewa.
const COVER_TIME := 0.09
const LIFETIME := 0.6
const PUFFS := 24
const COLOR := Color(0.86, 0.84, 0.82)

static var _mesh: QuadMesh

static func spawn(parent: Node, at: Vector3, size := 1.0) -> void:
	var puffs := CPUParticles3D.new()
	puffs.mesh = _puff_mesh()
	puffs.amount = PUFFS
	puffs.lifetime = LIFETIME
	puffs.one_shot = true
	puffs.explosiveness = 1.0
	puffs.local_coords = true
	puffs.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puffs.emission_sphere_radius = 0.32 * size
	puffs.direction = Vector3.UP
	puffs.spread = 180.0
	puffs.initial_velocity_min = 0.25 * size
	puffs.initial_velocity_max = 0.7 * size
	puffs.damping_min = 1.5
	puffs.damping_max = 2.5
	puffs.gravity = Vector3(0.0, 0.5 * size, 0.0)
	puffs.angle_min = -180.0
	puffs.angle_max = 180.0
	puffs.scale_amount_min = 0.7 * size
	puffs.scale_amount_max = 1.2 * size
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.7))
	grow.add_point(Vector2(COVER_TIME / LIFETIME, 1.0))
	grow.add_point(Vector2(1.0, 1.25))
	puffs.scale_amount_curve = grow
	var fade := Gradient.new()
	fade.set_color(0, COLOR)
	fade.set_color(1, Color(COLOR, 0.0))
	fade.add_point(0.45, COLOR)
	puffs.color_ramp = fade
	puffs.position = at
	parent.add_child(puffs)
	puffs.emitting = true
	puffs.finished.connect(puffs.queue_free)

static func _puff_mesh() -> QuadMesh:
	if _mesh != null:
		return _mesh
	# Niska rozdzielczość + nearest, żeby dym miał tę samą pikselową fakturę co figury.
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.55, Color(1, 1, 1, 0.9))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 12
	texture.height = 12
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	# Piece sprites are flat billboards: puffs spawned behind that plane would
	# be hidden by the very piece they are meant to hide.
	material.no_depth_test = true
	_mesh = QuadMesh.new()
	_mesh.size = Vector2.ONE * 0.5
	_mesh.material = material
	return _mesh

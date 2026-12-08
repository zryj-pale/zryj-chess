class_name BoardTile
extends Node3D

# One board square, built from the artist's beveled plate model instead of the
# flat PlaneMesh the board used to be made of.
#
# The node itself stays UNSCALED and is placed so the plate's top face sits at
# its local y = 0. That keeps every assumption the rest of the board math
# already makes about the old plane intact: mouse picking still ray-casts
# against the y = 0 ground plane, pieces still stand at PIECE_Y, and move
# hints still hover HINT_Y above the square. The scaled mesh lives on a child
# node, so anything parented to a tile (the hints) rides along with the
# levitation below without inheriting the plate's scale.

const MODEL := preload("res://assets/POLA/pole.glb")
const TEXTURE_LIGHT := preload("res://assets/POLA/pole_biale.jpg")
const TEXTURE_DARK := preload("res://assets/POLA/pole_czarne.jpg")

# Tiles no longer meet edge to edge: they are separate floating plates, so
# each one is inset inside its cell. The gap doubles as the headroom the
# sideways drift needs - without it neighbouring plates would intersect, so
# raising this means lowering LEV_DRIFT. At 0.97 the gap is 0.03 of a cell
# and two neighbours drifting toward each other close at most 0.018 of it.
const TILE_FILL := 0.97

# Levitation: every plate drifts along its own slow, endless loop, as if the
# board were floating on water. Amplitudes are in cell units and deliberately
# tiny - which square a plate belongs to has to stay unambiguous at a glance,
# and picking still happens against the fixed grid, so a plate must never
# wander far enough from its cell for the two to visibly disagree.
const LEVITATION := true
const LEV_SPEED := 0.42 # global rate; one full bob takes about 15s at 0.42
const LEV_RISE := 0.022 # +/- vertical travel
const LEV_DRIFT := 0.009 # +/- sideways travel
const LEV_TILT := 0.018 # +/- rocking, in radians (~1 degree)
# Per-axis rates, kept mutually irrational-ish so a plate's motion never
# settles into a short repeating loop and neighbours never sync up.
const RATE_RISE := 1.0
const RATE_DRIFT_X := 0.73
const RATE_DRIFT_Z := 0.61
const RATE_TILT_X := 0.83
const RATE_TILT_Z := 0.67

# Board lighting. Two directionals give the plates their shape (without them
# the bevel and the sides read exactly as bright as the top); the lamp is a
# point light hung over the middle of the board, and it is what makes one
# plate brighter than another instead of the whole board being evenly washed.
# Plates riding high on their levitation come nearer to it and pick up a
# little more light, which is free and reads nicely.
const KEY_LIGHT := "BoardKeyLight"
const FILL_LIGHT := "BoardFillLight"
const LAMP := "BoardLamp"
const KEY_ENERGY := 0.16
const FILL_ENERGY := 0.12
const LAMP_ENERGY := 1.0
const LAMP_HEIGHT := 0.65 # how high the lamp hangs, in board half-spans
const LAMP_REACH := 2.7 # lamp range, in multiples of that height
# How far each light is dragged from white toward the two players' mixed
# colour. Nickname colours are strongly saturated, so lighting the board with
# them neat would drown the plates' own texture - the lamp carries most of the
# tint because that is where the light actually pools.
const LAMP_TINT := 0.55
const KEY_TINT := 0.22

static var _mesh: Mesh = null
# The model normalized to a 1.0-wide cell: the scale that gets it there, plus
# where its top face and centre land once scaled. Derived from the mesh's own
# AABB rather than hard-coded, so re-exporting pole.glb at a different size or
# thickness keeps working.
static var _unit_scale := Vector3.ONE
static var _unit_top := 0.0
static var _unit_center := Vector3.ZERO
static var _unit_flip := false # see _load_model()
static var _unit_height := 0.1 # the plate's thickness once scaled to a 1.0-wide cell
# Footprint (in 1.0-wide cell units, centred) -> UV of the plate's top face.
static var _top_uv_map := Transform2D(Vector2.RIGHT, Vector2.DOWN, Vector2(0.5, 0.5))
# Per side wall (see _rim_side()): (along the wall, height) -> UV.
static var _side_uv_maps := {}
# How far the plate's top and bottom faces reach, as a fraction of its width:
# the model is a frustum, its walls sloping between the two.
static var _unit_top_reach := 1.0
static var _unit_bottom_reach := 1.0
static var _materials := {} # bool (is_light) -> StandardMaterial3D

# Entrance animation: a tile placed mid-match rises up out of the void
# instead of popping into existence. Measured from the moment it starts;
# negative means "not currently rising" (the common case).
const RISE_DURATION := 0.45
const RISE_DROP := 1.1 # how far below its resting height the plate starts, in cell units

# Collapse animation: played instead of a plain queue_free() when a hole is
# punched through the square. The plate cracks the way a slab does when
# something lands on it: cracks radiate out from an impact point and are
# crossed by rings that only partly break through (see _crack_pattern()), so
# the pieces are small at the impact and larger further out. The pieces sit
# assembled with hairline gaps and tremble for CRACK_DURATION, the ones at the
# impact sinking a little, then fall away into the void - nearest the impact
# first - fading out as they go. The plate itself is freed at once; every
# piece animates itself on its own tween.
const CRACK_DURATION := 0.16 # how long the cracked plate trembles before pieces let go
const CRACK_SHAKE := 0.008 # tremble amplitude, as a fraction of the plate
const CRACK_DENT := 0.03 # how far the pieces at the impact sink while cracking, same units
const CRACK_GAP := 0.012 # crack width, same units
const IMPACT_SPREAD := 0.2 # how far off centre the impact may land, same units
const RAYS_MIN := 7
const RAYS_MAX := 8
const RING_RADII: Array[float] = [0.14, 0.32, 0.55] # same units
const RING_BREAK_CHANCE := 0.45 # odds a ring cracks through between two neighbouring rays
const RAY_JITTER := 0.35 # ray angle jitter, as a fraction of the even spacing
const RING_JITTER := 0.25 # ring radius jitter, as a fraction of the radius
const RAY_BEND := 0.07 # radians a ray may bend where it crosses a ring
const WAVE_DELAY := 0.16 # extra wait before the piece farthest from the impact lets go
const FALL_DURATION := 0.6
const FALL_DISTANCE := 2.0 # how far a piece drops, in cell units
const OUTWARD := 0.12 # sideways drift away from the impact, as a fraction of the plate
const SPIN := 1.4 # how far a piece tips over during its fall, radians
const FADE_START := 0.45 # fraction of the fall after which a piece starts to fade

# The exposed break surface (the pieces' inner side walls) is given its own
# flat, duller material instead of reusing the plate's photo texture there - a
# freshly broken edge reads as raw stone/mortar, not as more of the same
# weathered top finish.
const BROKEN_EDGE_COLOR := Color(0.56, 0.5, 0.45)

static var _broken_material: StandardMaterial3D = null

var pole := Vector2i.ZERO
var base_position := Vector3.ZERO
var _phases := PackedFloat32Array()
var _plate_size := 1.0
var _plate_material: StandardMaterial3D = null

var _rise_elapsed := -1.0
var _collapsed := false

# `light` picks which of the two textures the plate wears; `tile_size` is the
# full cell size, inside which the plate is then inset (see TILE_FILL).
static func create(square: Vector2i, world_position: Vector3, tile_size: float, light: bool) -> BoardTile:
	_load_model()
	var tile := BoardTile.new()
	tile.pole = square
	tile.base_position = world_position
	tile.position = world_position
	tile._phases = PackedFloat32Array([
		_phase(square, 0.0), _phase(square, 11.3), _phase(square, 27.1),
		_phase(square, 43.7), _phase(square, 61.9)])
	var plate := MeshInstance3D.new()
	plate.name = "Plate"
	plate.mesh = _mesh
	plate.material_override = _material(light)
	tile._plate_material = plate.material_override
	var size := tile_size * TILE_FILL
	tile._plate_size = size
	plate.scale = _unit_scale * size
	if _unit_flip:
		plate.rotation = Vector3(PI, 0.0, 0.0)
	plate.position = Vector3(-_unit_center.x, -_unit_top, -_unit_center.z) * size
	tile.add_child(plate)
	if not LEVITATION:
		tile.set_process(false)
	return tile

# Called right after create() for a tile appearing mid-match (a newly placed
# square) rather than at board setup, so it visibly climbs up out of the void
# instead of just appearing.
func play_rise_in() -> void:
	_rise_elapsed = 0.0

# Called instead of queue_free() when a hole is punched through this square.
# Spawns the shatter effect and frees the tile right away - the shards are
# independent nodes that go on animating themselves, so the tile itself has
# nothing left to do. The caller just forgets about it (and should drop it
# from any lookup table immediately, since the square is already gone from
# play).
func play_collapse() -> void:
	if _collapsed:
		return
	_collapsed = true
	_shatter()
	queue_free()

# How far this plate currently sits from its resting spot. Pieces standing on
# it borrow this so they drift with their square instead of hovering over a
# plate that has floated out from under them.
func levitation_offset() -> Vector3:
	return position - base_position

func _process(delta: float) -> void:
	# Driven off the shared engine clock rather than an accumulated per-node
	# delta, so every plate agrees on the phase of the motion - including
	# across the two clients of an online match, where both players are
	# supposed to be looking at the same board.
	var t := float(Time.get_ticks_msec()) / 1000.0 * LEV_SPEED
	var rise_y := 0.0
	if _rise_elapsed >= 0.0:
		_rise_elapsed += delta
		var p := clampf(_rise_elapsed / RISE_DURATION, 0.0, 1.0)
		rise_y = (_ease_out_back(p) - 1.0) * RISE_DROP
		if p >= 1.0:
			_rise_elapsed = -1.0
	position = base_position + Vector3(
		sin(t * RATE_DRIFT_X + _phases[1]) * LEV_DRIFT,
		sin(t * RATE_RISE + _phases[0]) * LEV_RISE + rise_y,
		sin(t * RATE_DRIFT_Z + _phases[2]) * LEV_DRIFT)
	rotation = Vector3(
		sin(t * RATE_TILT_X + _phases[3]) * LEV_TILT,
		0.0,
		sin(t * RATE_TILT_Z + _phases[4]) * LEV_TILT)

func _shatter() -> void:
	var parent := get_parent()
	if parent == null or _plate_material == null or _plate_size <= 0.0:
		return
	var impact := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * IMPACT_SPREAD * _plate_size
	var pieces := _crack_pattern(impact, _plate_size)
	var centroids: Array[Vector2] = []
	var farthest := 0.0
	for piece in pieces:
		var centroid := _centroid(piece)
		centroids.append(centroid)
		farthest = maxf(farthest, centroid.distance_to(impact))
	for i in pieces.size():
		var chunk := _build_chunk(pieces[i], centroids[i])
		if chunk == null:
			continue
		chunk.position = position + Vector3(centroids[i].x, 0.0, centroids[i].y)
		parent.add_child(chunk)
		var wave := centroids[i].distance_to(impact) / farthest if farthest > 0.0 else 0.0
		_animate_chunk(chunk, centroids[i] - impact, wave)

# Builds one piece out of sight under this plate for a moment - once as it
# cracks (opaque), once as it fades (transparent) - so the first real collapse
# of a match does not stall on preparing those for the first time.
func warm_up_collapse() -> void:
	var quarter := _plate_size * 0.15
	var piece := PackedVector2Array([
		Vector2(-quarter, -quarter), Vector2(quarter, -quarter), Vector2(quarter, quarter), Vector2(-quarter, quarter)])
	var depth := _plate_size * _unit_height
	for transparent in [false, true]:
		var chunk := _build_chunk(piece, Vector2.ZERO)
		if chunk == null:
			return
		chunk.position = Vector3(0.0, -depth * 2.5, 0.0)
		chunk.transparency = 0.5 if transparent else 0.0
		add_child(chunk)
		chunk.get_tree().create_timer(0.3).timeout.connect(chunk.queue_free)

# The plate's footprint (centred on the tile, +/- size/2) cracked from
# `impact`: rays run out of it, crossed by rings that crack through only
# between some pairs of neighbouring rays - which is what merges cells into
# the larger, irregular pieces away from the impact. Each piece comes back
# shrunk by half the crack width, so the plate shows hairline gaps.
static func _crack_pattern(impact: Vector2, size: float) -> Array[PackedVector2Array]:
	var rays := randi_range(RAYS_MIN, RAYS_MAX)
	var base := randf() * TAU
	var angles: Array[float] = []
	for i in rays:
		angles.append(base + (i + randf_range(-RAY_JITTER, RAY_JITTER)) * TAU / rays)
	angles.sort()
	# One point per ray on every ring. The outermost "ring" lies far outside
	# the plate, so the last band reaches the plate's edges and is clipped there.
	var radii: Array[float] = [0.0]
	for radius in RING_RADII:
		radii.append(radius * size)
	radii.append(size * 3.0)
	var last := radii.size() - 1
	var points: Array = [] # [ring][ray] -> Vector2
	for k in radii.size():
		var row: Array[Vector2] = []
		for angle in angles:
			var radius: float = radii[k]
			var bend := 0.0
			if k > 0 and k < last:
				radius *= 1.0 + randf_range(-RING_JITTER, RING_JITTER)
			if k > 0:
				bend = randf_range(-RAY_BEND, RAY_BEND)
			row.append(impact + Vector2.from_angle(angle + bend) * radius)
		points.append(row)
	var half := size * 0.5
	var square := PackedVector2Array([Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)])
	var pieces: Array[PackedVector2Array] = []
	for i in rays:
		var j := (i + 1) % rays
		var rings: Array[int] = [0]
		for k in range(1, last):
			if randf() < RING_BREAK_CHANCE:
				rings.append(k)
		rings.append(last)
		for n in rings.size() - 1:
			var inner := rings[n]
			var outer := rings[n + 1]
			var cell := PackedVector2Array()
			if inner == 0:
				cell.append(impact)
			for k in range(maxi(inner, 1), outer + 1):
				cell.append(points[k][i])
			for k in range(outer, maxi(inner, 1) - 1, -1):
				cell.append(points[k][j])
			for clipped in Geometry2D.intersect_polygons(cell, square):
				for shrunk in Geometry2D.offset_polygon(clipped, -CRACK_GAP * size * 0.5, Geometry2D.JOIN_MITER):
					if shrunk.size() >= 3 and absf(_signed_area(shrunk)) > size * size * 0.0005:
						pieces.append(shrunk)
	return pieces

static func _centroid(poly: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in poly:
		sum += p
	return sum / poly.size()

static func _signed_area(poly: PackedVector2Array) -> float:
	var area := 0.0
	for i in poly.size():
		area += poly[i].cross(poly[(i + 1) % poly.size()])
	return area * 0.5

# One piece as a full-thickness slab of the plate, in piece-local space
# (centred on its own centroid, for clean tumbling). `piece` is cut from the
# plate's full width; its top and bottom are drawn in to the plate's own top
# and bottom widths, so the walls that were the plate's outer edge keep its
# slope. Those, the top and the bottom wear the plate's material with the
# plate's own UVs; the walls along the cracks wear BROKEN_EDGE_COLOR.
func _build_chunk(piece: PackedVector2Array, centroid: Vector2) -> MeshInstance3D:
	var local := PackedVector2Array()
	for p in piece:
		local.append(p - centroid)
	var triangles := Geometry2D.triangulate_polygon(local)
	if triangles.is_empty():
		return null
	var thickness := _plate_size * _unit_height
	var tops: Array[Vector3] = []
	var bottoms: Array[Vector3] = []
	for p in piece:
		var top := p * _unit_top_reach - centroid
		var bottom := p * _unit_bottom_reach - centroid
		tops.append(Vector3(top.x, 0.0, top.y))
		bottoms.append(Vector3(bottom.x, -thickness, bottom.y))
	var plate := _Surface.new()
	var broken := _Surface.new()
	for t in range(0, triangles.size(), 3):
		var a := triangles[t]
		var b := triangles[t + 1]
		var c := triangles[t + 2]
		plate.triangle(tops[a], tops[b], tops[c], Vector3.UP,
			_top_uv(piece[a] * _unit_top_reach), _top_uv(piece[b] * _unit_top_reach), _top_uv(piece[c] * _unit_top_reach))
		plate.triangle(bottoms[a], bottoms[b], bottoms[c], Vector3.DOWN,
			_top_uv(piece[a]), _top_uv(piece[b]), _top_uv(piece[c]))
	var winding := signf(_signed_area(local))
	var half := _plate_size * 0.5
	var edge_band := CRACK_GAP * _plate_size
	for i in piece.size():
		var j := (i + 1) % piece.size()
		var direction := (local[j] - local[i]).normalized()
		var outward := Vector3(direction.y, 0.0, -direction.x) * winding
		var normal := (tops[j] - tops[i]).cross(bottoms[i] - tops[i]).normalized()
		if normal.dot(outward) < 0.0:
			normal = -normal
		var side := _rim_edge_side(piece[i], piece[j], half, edge_band)
		if side < 0:
			var none := Vector2.ZERO
			broken.triangle(tops[i], tops[j], bottoms[i], normal, none, none, none)
			broken.triangle(tops[j], bottoms[j], bottoms[i], normal, none, none, none)
			continue
		var uv_top_i := _side_uv(side, piece[i] * _unit_top_reach, 0.0)
		var uv_top_j := _side_uv(side, piece[j] * _unit_top_reach, 0.0)
		var uv_bottom_i := _side_uv(side, piece[i] * _unit_bottom_reach, -thickness)
		var uv_bottom_j := _side_uv(side, piece[j] * _unit_bottom_reach, -thickness)
		plate.triangle(tops[i], tops[j], bottoms[i], normal, uv_top_i, uv_top_j, uv_bottom_i)
		plate.triangle(tops[j], bottoms[j], bottoms[i], normal, uv_top_j, uv_bottom_j, uv_bottom_i)
	var mesh := ArrayMesh.new()
	plate.commit(mesh, _plate_material)
	broken.commit(mesh, _get_broken_material())
	var chunk := MeshInstance3D.new()
	chunk.mesh = mesh
	chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return chunk

# Which side of the plate's outer edge (see _rim_side()) the edge a-b runs
# along, or -1 for a crack.
static func _rim_edge_side(a: Vector2, b: Vector2, half: float, band: float) -> int:
	for axis in 2:
		for toward in [-1.0, 1.0]:
			if absf(a[axis] - toward * half) < band and absf(b[axis] - toward * half) < band:
				return axis * 2 + (1 if toward > 0.0 else 0)
	return -1

# UV of a point on the plate's top face, from its footprint position.
func _top_uv(at: Vector2) -> Vector2:
	return _top_uv_map * (at / _plate_size)

# UV of a point on side wall `side`, from its footprint position and height.
func _side_uv(side: int, at: Vector2, height: float) -> Vector2:
	var map: Transform2D = _side_uv_maps.get(side, _top_uv_map)
	return map * _side_coords(side, at / _plate_size, height / _plate_size)

# Crack: the piece trembles and, near the impact, sinks a little. Then it
# waits its turn in the wave (pieces farther from the impact go later), drops
# into the void while tipping away from the impact, and fades out.
func _animate_chunk(chunk: MeshInstance3D, away: Vector2, wave: float) -> void:
	var out := away.normalized() if away.length() > 0.001 else Vector2.from_angle(randf() * TAU)
	var start := chunk.position
	var dent := Vector3(0.0, -CRACK_DENT * _plate_size * (1.0 - wave), 0.0)
	var shake := CRACK_SHAKE * _plate_size
	var tween := chunk.create_tween()
	const TREMBLES := 4
	for step in TREMBLES:
		var jitter := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)) * shake
		tween.tween_property(chunk, "position", start + dent * float(step + 1) / TREMBLES + jitter, CRACK_DURATION / TREMBLES)
	tween.tween_property(chunk, "position", start + dent, 0.0)
	if wave > 0.0:
		tween.tween_interval(WAVE_DELAY * wave)
	var drift := Vector3(out.x, 0.0, out.y) * OUTWARD * _plate_size * randf_range(0.6, 1.4)
	var drop := Vector3(0.0, -FALL_DISTANCE * _plate_size * randf_range(0.85, 1.2), 0.0)
	tween.tween_property(chunk, "position", start + dent + drift + drop, FALL_DURATION)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# Turning about this axis tips the piece's impact-side edge down first.
	var tip_axis := Vector3(-out.y, 0.0, out.x)
	var tumble := Quaternion(tip_axis, SPIN * randf_range(0.6, 1.3)) \
		* Quaternion(Vector3.UP, randf_range(-0.4, 0.4))
	tween.parallel().tween_property(chunk, "quaternion", tumble, FALL_DURATION)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(chunk, "transparency", 1.0, FALL_DURATION * (1.0 - FADE_START))\
		.set_delay(FALL_DURATION * FADE_START)
	tween.tween_callback(chunk.queue_free)

static func _get_broken_material() -> StandardMaterial3D:
	if _broken_material != null:
		return _broken_material
	var material := StandardMaterial3D.new()
	material.albedo_color = BROKEN_EDGE_COLOR
	material.roughness = 1.0
	material.metallic = 0.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_broken_material = material
	return material

# Triangles of one mesh surface, collected before it is committed.
class _Surface:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()

	func triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2) -> void:
		# Godot draws clockwise triangles as front faces; flip any whose
		# winding disagrees with the normal it is meant to have.
		if (b - a).cross(c - a).dot(normal) > 0.0:
			var swap := b
			b = c
			c = swap
			var swap_uv := uv_b
			uv_b = uv_c
			uv_c = swap_uv
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		for i in 3:
			normals.append(normal)
		uvs.append(uv_a)
		uvs.append(uv_b)
		uvs.append(uv_c)

	func commit(mesh: ArrayMesh, material: Material) -> void:
		if vertices.is_empty():
			return
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)

static func _ease_out_back(x: float) -> float:
	const C1 := 1.70158
	const C3 := C1 + 1.0
	var y := x - 1.0
	return 1.0 + C3 * y * y * y + C1 * y * y

# A stable pseudo-random offset per square, so the board looks irregular while
# every plate keeps the same character for the whole match (and looks the same
# to both players online) instead of being reshuffled whenever it respawns.
static func _phase(square: Vector2i, salt: float) -> float:
	return fposmod(sin(square.x * 12.9898 + square.y * 78.233 + salt) * 43758.5453, TAU)

# One-time setup of the viewport the board renders into. Call from _ready().
static func setup_board(viewport: SubViewport, board_root: Node3D) -> void:
	Viewport3D.setup(viewport)
	_add_lighting(board_root)

# The board's SubViewport renders its own world and starts out with no lights
# at all, which is why every other 3D thing in it (piece billboards, hints,
# the duck) is unshaded. Flat-lit plates would waste the model, so the lights
# the tiles need are added here. Nothing else in the viewport is shaded, so
# they affect the tiles and only the tiles.
#
# There is deliberately no WorldEnvironment: the board viewport is transparent
# so the animated 2D background shows through behind it, and an environment
# would paint over that. The ambient term that keeps the plates' shaded sides
# off pure black comes from the material's own emission instead.
static func _add_lighting(board_root: Node3D) -> void:
	if board_root.has_node(KEY_LIGHT):
		return
	var key := DirectionalLight3D.new()
	key.name = KEY_LIGHT
	key.rotation_degrees = Vector3(-52.0, -34.0, 0.0)
	key.light_energy = KEY_ENERGY
	# The key light is the board's only shadow caster. Plates are coplanar, so
	# they cannot shadow each other in any way that shows; what does show is a
	# piece standing a tile tall, whose shadow now falls across its square.
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.shadow_bias = 0.04
	key.shadow_normal_bias = 1.0
	board_root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.name = FILL_LIGHT
	fill.rotation_degrees = Vector3(-18.0, 146.0, 0.0)
	fill.light_energy = FILL_ENERGY
	fill.light_color = Color(0.84, 0.88, 1.0)
	fill.shadow_enabled = false
	board_root.add_child(fill)
	var lamp := OmniLight3D.new()
	lamp.name = LAMP
	lamp.light_energy = LAMP_ENERGY
	lamp.shadow_enabled = false
	# Attenuation 0 turns off the physical 1/d^2 term and leaves only the
	# range window, which is what makes the falloff across the board something
	# that can be aimed by hand rather than something that collapses into a
	# hotspot over the middle four squares.
	lamp.omni_attenuation = 0.0
	board_root.add_child(lamp)

# Hangs the lamp over the middle of the board. `half_span` is the board's
# half-width in world units, so the pool of light keeps the same shape
# relative to the board whether it is 8x8 or grown to 10x10 by a card.
static func focus_lighting(board_root: Node3D, center: Vector3, half_span: float) -> void:
	var lamp := board_root.get_node_or_null(LAMP) as OmniLight3D
	if lamp == null:
		return
	var height := maxf(half_span, 1.0) * LAMP_HEIGHT
	lamp.position = center + Vector3(0.0, height, 0.0)
	lamp.omni_range = height * LAMP_REACH
	# The key light's shadow window has to cover the whole board including the
	# camera's slant across it, or pieces on the far edge would lose their
	# shadow; it scales with the board so a 10x10 still fits.
	var key := board_root.get_node_or_null(KEY_LIGHT) as DirectionalLight3D
	if key != null:
		key.directional_shadow_max_distance = maxf(half_span, 1.0) * 6.0

# Colours the board with the two players' mixed colour - the same mix the
# animated background behind it is tinted with, so board and background read
# as one scene. The mix arrives at whatever brightness the nickname hash
# produced; only its hue and saturation are wanted here, since how BRIGHT the
# board is has already been decided by the light energies above.
static func tint_lighting(board_root: Node3D, tint: Color) -> void:
	var hue := Color.from_hsv(tint.h, tint.s, 1.0)
	var key := board_root.get_node_or_null(KEY_LIGHT) as DirectionalLight3D
	if key != null:
		key.light_color = Color.WHITE.lerp(hue, KEY_TINT)
	var lamp := board_root.get_node_or_null(LAMP) as OmniLight3D
	if lamp != null:
		lamp.light_color = Color.WHITE.lerp(hue, LAMP_TINT)

static func _material(light: bool) -> StandardMaterial3D:
	if _materials.has(light):
		return _materials[light]
	var material := StandardMaterial3D.new()
	material.albedo_texture = TEXTURE_LIGHT if light else TEXTURE_DARK
	material.roughness = 1.0
	material.metallic = 0.0
	# A closed, opaque, convex plate: with depth testing on, drawing its back
	# faces too is invisible in the result and costs 12 extra triangles per
	# tile, but it makes the board immune to a re-export coming back with its
	# winding the other way round - which is exactly the failure this model
	# already shipped with once.
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# The plates are matte plastic and there is no environment to reflect, so
	# a specular lobe would only ever show up as a hotspot sliding across them
	# as they rock.
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	# Stands in for ambient light - see add_lighting(). MULTIPLY, not the
	# default ADD: ADD would add the emission colour to the texture rather
	# than scaling it, i.e. glow every plate by the same flat amount, which
	# lifts the dark squares far more than the light ones and all but erases
	# the checkerboard.
	material.emission_enabled = true
	material.emission = Color.WHITE
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.emission_energy_multiplier = 0.08
	material.emission_texture = material.albedo_texture
	_materials[light] = material
	return material

static func _load_model() -> void:
	if _mesh != null:
		return
	var scene: Node = MODEL.instantiate()
	var source := _find_mesh_instance(scene)
	if source == null:
		push_error("pole.glb contains no MeshInstance3D")
		scene.free()
		return
	_mesh = source.mesh
	# Blender exported this plate upside down, as a NEGATIVE scale on its node
	# - a MIRRORED transform, not a rotation. A mirror reverses triangle
	# winding, and the renderer culls on winding, so used as-is the plate
	# loses its side walls: only its inside-out back faces survive and it
	# reads as a flat quad. The plate is a square frustum, symmetric about its
	# own vertical axis, so the mirror can be replaced by an honest 180-degree
	# rotation: same orientation the artist intended (the wider face up),
	# winding left alone.
	var model_transform := _relative_transform(scene, source)
	var model_scale := model_transform.basis.get_scale().abs()
	_unit_flip = model_transform.basis.determinant() < 0.0
	var aabb := _mesh.get_aabb()
	var width := maxf(aabb.size.x * model_scale.x, aabb.size.z * model_scale.z)
	_unit_scale = model_scale / width if width > 0.0 else model_scale
	# Where the plate's top face and its horizontal centre end up once scaled
	# (and flipped, which turns the model's bottom into its top).
	var low := aabb.position * _unit_scale
	var high := (aabb.position + aabb.size) * _unit_scale
	_unit_top = -low.y if _unit_flip else high.y
	_unit_height = absf(high.y - low.y)
	_unit_center = Vector3((low.x + high.x) * 0.5, 0.0, (low.z + high.z) * 0.5)
	if _unit_flip:
		_unit_center.z = -_unit_center.z
	_fit_plate_uv()
	scene.free()

# The model is unwrapped like a cube net, so its top face shows only a small
# patch of the texture - which is what gives the plates their soft look - and
# each sloped side wall a patch of its own. The pieces of a collapsing plate
# have to sample those same patches, and slope their outer walls the same
# way: the model, placed the way create() places the plate, gives the top and
# bottom widths and, per face, the affine map from position to UV.
static func _fit_plate_uv() -> void:
	var arrays := _mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_TEX_UV] == null or vertices.is_empty():
		return
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var placed: Array[Vector3] = []
	var top := -INF
	var bottom := INF
	for vertex in vertices:
		var scaled := vertex * _unit_scale
		if _unit_flip:
			scaled = Vector3(scaled.x, -scaled.y, -scaled.z)
		var at := scaled - Vector3(_unit_center.x, _unit_top, _unit_center.z)
		placed.append(at)
		top = maxf(top, at.y)
		bottom = minf(bottom, at.y)
	var top_half := 0.0
	var bottom_half := 0.0
	for at in placed:
		var reach := maxf(absf(at.x), absf(at.z))
		if absf(at.y - top) < 0.0001:
			top_half = maxf(top_half, reach)
		elif absf(at.y - bottom) < 0.0001:
			bottom_half = maxf(bottom_half, reach)
	if top_half > 0.0 and bottom_half > 0.0:
		_unit_top_reach = top_half / 0.5
		_unit_bottom_reach = bottom_half / 0.5
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if indices.is_empty():
		for i in vertices.size():
			indices.append(i)
	# Whole triangles, not loose vertices: faces meeting at an edge share its
	# positions but not its UVs.
	for t in range(0, indices.size() - 2, 3):
		var triangle: Array[int] = [indices[t], indices[t + 1], indices[t + 2]]
		var heights: Array[float] = []
		var middle := Vector3.ZERO
		for i in triangle:
			heights.append(placed[i].y)
			middle += placed[i] / 3.0
		var on_top := true
		for height in heights:
			on_top = on_top and absf(height - top) < 0.0001
		if on_top:
			_top_uv_map = _fit_affine(triangle, placed, uvs, func(at: Vector3) -> Vector2: return Vector2(at.x, at.z))
			continue
		if heights.max() - heights.min() < 0.0001:
			continue # the bottom face
		var side := _rim_side(Vector2(middle.x, middle.z))
		if not _side_uv_maps.has(side):
			_side_uv_maps[side] = _fit_affine(triangle, placed, uvs, func(at: Vector3) -> Vector2: return _side_coords(side, Vector2(at.x, at.z), at.y))

static func _fit_affine(triangle: Array[int], placed: Array[Vector3], uvs: PackedVector2Array, coords: Callable) -> Transform2D:
	var p0: Vector2 = coords.call(placed[triangle[0]])
	var spans := Transform2D(coords.call(placed[triangle[1]]) - p0, coords.call(placed[triangle[2]]) - p0, Vector2.ZERO)
	var uv_spans := Transform2D(uvs[triangle[1]] - uvs[triangle[0]], uvs[triangle[2]] - uvs[triangle[0]], Vector2.ZERO)
	var linear := uv_spans * spans.affine_inverse()
	return Transform2D(linear.x, linear.y, uvs[triangle[0]] - linear.basis_xform(p0))

# Which of the plate's four sides a footprint point lies toward: 0/1 = -x/+x,
# 2/3 = -z/+z.
static func _rim_side(at: Vector2) -> int:
	if absf(at.x) >= absf(at.y):
		return 0 if at.x < 0.0 else 1
	return 2 if at.y < 0.0 else 3

# A point on side wall `side`, as (position along the wall, height).
static func _side_coords(side: int, footprint: Vector2, height: float) -> Vector2:
	return Vector2(footprint.y if side < 2 else footprint.x, height)

static func _find_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node
	for child in node.get_children():
		var found := _find_mesh_instance(child)
		if found != null:
			return found
	return null

# global_transform is meaningless for a scene that was instantiated but never
# added to the tree, so the chain up to the root is walked by hand instead.
static func _relative_transform(root: Node, node: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var current: Node = node
	while current is Node3D:
		result = (current as Node3D).transform * result
		if current == root:
			break
		current = current.get_parent()
	return result

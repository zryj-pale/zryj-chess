extends Node3D

# Shared by every wooden model without its own wood texture (see pawn_model.gd).
const WOOD := preload("res://assets/skoczek czarny_wood texture.jpg")

# wieża.glb's export also carries the knight meshes it was duplicated from;
# drop everything but the actual rook mesh so figura.gd's bounding-box and
# shadow code (which walks every MeshInstance3D under the model) ignores them.
func _ready() -> void:
	var model := get_node_or_null("Model")
	if model == null:
		return
	for child in model.get_children():
		if child.name != "rook":
			model.remove_child(child)
			child.free()
	var rook := model.get_node_or_null("rook") as MeshInstance3D
	if rook == null:
		return
	# The rook's own surface has real UVs but ships with no texture and a
	# baked-in dark albedo, so it rendered solid black regardless of colour -
	# give it its own copy of the shared wood grain instead.
	var mesh: ArrayMesh = rook.mesh.duplicate()
	var material := StandardMaterial3D.new()
	material.albedo_texture = WOOD
	material.roughness = 0.85
	mesh.surface_set_material(0, material)
	rook.mesh = mesh

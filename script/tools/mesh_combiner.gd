@tool
extends Node3D

@export var save_path: String = "res://models/game_ready/*.tres"
@export var combine_and_save: bool = false:
	set(val):
		if val:
			_combine_meshes()
			combine_and_save = false

func _combine_meshes() -> void:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	var has_mesh = false
	for child in get_children():
		if child is MeshInstance3D and child.mesh:
			# Append mesh data and bake its local transform (rotation/scale/position)
			st.append_from(child.mesh, 0, child.transform)
			has_mesh = true
			
	if not has_mesh:
		print("No mesh children found to combine!")
		return
		
	var combined_mesh = st.commit()
	
	# Ensure directory exists and save resource
	var err = ResourceSaver.save(combined_mesh, save_path)
	if err == OK:
		print("Successfully saved combined mesh to: ", save_path)
	else:
		print("Failed to save mesh, error code: ", err)

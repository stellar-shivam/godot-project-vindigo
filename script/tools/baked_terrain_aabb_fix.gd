@tool
extends Node3D

@export var snap_children_to_chunks: bool = false:
	set(val):
		if val:
			_snap_all()

func _snap_all() -> void:
	for chunk in get_children():
		# Loop through each child inside the chunk (Collision, Instances, etc.)
		for child in chunk.get_children():
			if child is Node3D:
				# Reset local transform so they sit dead-center on the mesh origin
				child.position = Vector3.ZERO
				child.rotation = Vector3.ZERO
				
	print("All child collision and instance nodes snapped to their chunk origins!")

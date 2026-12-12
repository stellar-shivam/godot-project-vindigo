
@tool
extends SceneTree

func _init():
    var main_scene: PackedScene = load("res://scene/main.tscn")
    var root = main_scene.instantiate()
    var space_state: PhysicsDirectSpaceState3D = null
    
    # We can inspect terrain height by finding terrain chunks or raycasting
    var terrain = root.get_node_or_null("terrain12x12")
    print("Terrain found: ", terrain != null)
    
    # Let's inspect House node
    var house = root.get_node_or_null("House")
    if house:
        print("House pos: ", house.global_position, " scale: ", house.scale)
        print("House material_override: ", house.material_override)
        if house is MultiMeshInstance3D and house.multimesh != null:
            print("House multimesh mesh: ", house.multimesh.mesh)
            print("House instances: ", house.multimesh.instance_count)
            for i in house.multimesh.instance_count:
                print("  inst ", i, ": ", house.multimesh.get_instance_transform(i))
    
    var campfire = root.get_node_or_null("Campfire")
    if campfire:
        print("Campfire pos: ", campfire.global_position)
        
    # Check dirt path
    var dirt_path = root.get_node_or_null("DirtTrailPath")
    if dirt_path and dirt_path is Path3D:
        var c = dirt_path.curve
        print("DirtTrailPath point count: ", c.point_count)
        for i in c.point_count:
            print("  pt ", i, ": ", c.get_point_position(i))
            
    quit(0)

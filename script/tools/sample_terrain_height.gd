@tool
extends SceneTree

func _init():
    var main_scene: PackedScene = load("res://scene/main.tscn")
    var root = main_scene.instantiate()
    
    # Check terrain mesh or chunks to find elevation
    var terrain = root.get_node_or_null("terrain12x12")
    var sample_pts = [
        Vector2(-17.0, -16.5),
        Vector2(-17.5, -17.0),
        Vector2(-17.5, -18.0),
        Vector2(-16.5, -17.5),
        Vector2(-18.0, -16.0),
        Vector2(-16.0, -16.0),
        Vector2(-19.5, -15.0),
        Vector2(-21.0, -21.0)
    ]
    
    # We can inspect Chunk_0_0_col or raycast in physics
    # Let's inspect StaticBody3D under terrain12x12
    var col_nodes = []
    _find_cols(terrain, col_nodes)
    print("Found terrain collision bodies: ", col_nodes.size())
    
    # Let's inspect Chunk_0_0 vertices
    var chunk_0_0 = root.find_child("Chunk_0_0", true, false)
    if chunk_0_0 and chunk_0_0 is MeshInstance3D and chunk_0_0.mesh != null:
        var m: Mesh = chunk_0_0.mesh
        print("Chunk_0_0 mesh aabb: ", m.get_aabb())
        var m_data = m.surface_get_arrays(0)
        var verts: PackedVector3Array = m_data[Mesh.ARRAY_VERTEX]
        print("Chunk_0_0 vert count: ", verts.size())
        for pt in sample_pts:
            var best_d := 9999.0
            var best_y := 0.0
            for v in verts:
                # v is relative to Chunk_0_0 transform
                var wv = chunk_0_0.transform * v
                var d = Vector2(wv.x - pt.x, wv.z - pt.y).length()
                if d < best_d:
                    best_d = d
                    best_y = wv.y
            print("Point (%.1f, %.1f) -> nearest vert Y: %.3f (dist: %.2fm)" % [pt.x, pt.y, best_y, best_d])

    quit(0)

func _find_cols(node: Node, out_arr: Array):
    if node == null:
        return
    if node is CollisionShape3D:
        out_arr.append(node)
    for c in node.get_children():
        _find_cols(c, out_arr)

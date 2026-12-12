extends Node

func _ready():
    await get_tree().physics_frame
    var w3d: World3D = get_viewport().find_world_3d()
    var ss := w3d.direct_space_state
    
    var house = get_tree().current_scene.get_node_or_null("House")
    var house_body = house.get_node_or_null("StaticBody3D") if house != null else null
    var excludes = [house_body.get_rid()] if house_body != null else []
    
    var cands = [
        Vector2(-19.5, -18.5),
        Vector2(-19.0, -18.0),
        Vector2(-18.5, -17.5),
        Vector2(-18.0, -18.0),
        Vector2(-20.0, -17.0),
        Vector2(-17.5, -18.0),
        Vector2(-19.0, -21.0),
        Vector2(-18.0, -21.0),
        Vector2(-20.0, -20.0),
        Vector2(-16.5, -19.0)
    ]
    
    print("=== CAMPFIRE CANDIDATE CHECK ===")
    for c in cands:
        var q := PhysicsRayQueryParameters3D.create(Vector3(c.x, 90.0, c.y), Vector3(c.x, -40.0, c.y))
        q.collision_mask = 1
        q.exclude = excludes
        var hit := ss.intersect_ray(q)
        if not hit.is_empty():
            var p: Vector3 = hit["position"]
            var n: Vector3 = hit["normal"]
            print("Cand (%.1f, %.1f) -> Pos: (%.3f, %.3f, %.3f) Normal: (%.2f, %.2f, %.2f)" % [c.x, c.y, p.x, p.y, p.z, n.x, n.y, n.z])
    get_tree().quit(0)

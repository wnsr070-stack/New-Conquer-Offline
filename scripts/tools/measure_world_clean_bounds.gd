extends SceneTree

const WORLD_SCENE := "res://assets/world_clean/Coast.tscn"

func _initialize() -> void:
    call_deferred("_measure_world")

func _measure_world() -> void:
    var packed := load(WORLD_SCENE) as PackedScene
    if packed == null:
        push_error("WORLD_BOUNDS_SCENE_LOAD_FAILED: " + WORLD_SCENE)
        quit(1)
        return
    var instance := packed.instantiate()
    if instance == null:
        push_error("WORLD_BOUNDS_SCENE_INSTANTIATE_FAILED")
        quit(1)
        return
    root.add_child(instance)
    await process_frame
    await process_frame
    var acc := {"min": Vector3(INF, INF, INF), "max": Vector3(-INF, -INF, -INF), "count": 0}
    _collect_bounds(instance, acc)
    var bounds_min: Vector3 = acc["min"]
    var bounds_max: Vector3 = acc["max"]
    var visual_count: int = int(acc["count"])
    if visual_count <= 0:
        push_error("WORLD_BOUNDS_NO_VISUAL_INSTANCES_FOUND")
        quit(1)
        return
    var size_x := bounds_max.x - bounds_min.x
    var size_z := bounds_max.z - bounds_min.z
    print("WORLD_BOUNDS_METERS: Min_X=", bounds_min.x, " Max_X=", bounds_max.x,
        " Min_Z=", bounds_min.z, " Max_Z=", bounds_max.z,
        " Length_X=", size_x, " Width_Z=", size_z,
        " VisualInstances=", visual_count)
    quit(0)

func _collect_bounds(node: Node, acc: Dictionary) -> void:
    if node is VisualInstance3D:
        var visual := node as VisualInstance3D
        var aabb := visual.get_aabb()
        if aabb.size.length() > 0.0001:
            for corner_index in range(8):
                var corner := Vector3(
                    aabb.position.x + (aabb.size.x if (corner_index & 1) != 0 else 0.0),
                    aabb.position.y + (aabb.size.y if (corner_index & 2) != 0 else 0.0),
                    aabb.position.z + (aabb.size.z if (corner_index & 4) != 0 else 0.0)
                )
                var world_point := visual.global_transform * corner
                var lo: Vector3 = acc["min"]
                var hi: Vector3 = acc["max"]
                lo.x = minf(lo.x, world_point.x)
                lo.y = minf(lo.y, world_point.y)
                lo.z = minf(lo.z, world_point.z)
                hi.x = maxf(hi.x, world_point.x)
                hi.y = maxf(hi.y, world_point.y)
                hi.z = maxf(hi.z, world_point.z)
                acc["min"] = lo
                acc["max"] = hi
            acc["count"] = int(acc["count"]) + 1
    for child in node.get_children():
        _collect_bounds(child, acc)

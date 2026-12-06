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
    var bounds_min := Vector3(INF, INF, INF)
    var bounds_max := Vector3(-INF, -INF, -INF)
    var visual_count := _collect_bounds(instance, bounds_min, bounds_max)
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

func _collect_bounds(node: Node, initial_min: Vector3, initial_max: Vector3) -> int:
    var count := 0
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
                initial_min.x = minf(initial_min.x, world_point.x)
                initial_min.y = minf(initial_min.y, world_point.y)
                initial_min.z = minf(initial_min.z, world_point.z)
                initial_max.x = maxf(initial_max.x, world_point.x)
                initial_max.y = maxf(initial_max.y, world_point.y)
                initial_max.z = maxf(initial_max.z, world_point.z)
            count += 1
    for child in node.get_children():
        count += _collect_bounds(child, initial_min, initial_max)
    return count

extends Node3D
## Safe Market destination scene. Market services can be registered here independently.
func _ready() -> void:
 add_to_group("safe_zone")
 _build_market_floor_and_perimeter()
 print("SAFE_MARKET_SCENE_READY: pvp=false city_id=Market")

func _build_market_floor_and_perimeter() -> void:
 var floor_material := StandardMaterial3D.new()
 floor_material.albedo_color = Color(0.28, 0.22, 0.16, 1.0)
 floor_material.roughness = 0.92
 var floor_mesh := MeshInstance3D.new()
 floor_mesh.name = "MarketVisibleGround"
 var plane := PlaneMesh.new()
 plane.size = Vector2(120.0, 120.0)
 floor_mesh.mesh = plane
 floor_mesh.material_override = floor_material
 floor_mesh.position = Vector3.ZERO
 add_child(floor_mesh)
 _add_market_collider("MarketGroundCollider", Vector3(120.0, 0.2, 120.0), Vector3(0.0, -0.1, 0.0))
 _add_market_collider("MarketNorthSafetyWall", Vector3(120.0, 4.0, 1.0), Vector3(0.0, 2.0, -59.5))
 _add_market_collider("MarketSouthSafetyWall", Vector3(120.0, 4.0, 1.0), Vector3(0.0, 2.0, 59.5))
 _add_market_collider("MarketEastSafetyWall", Vector3(1.0, 4.0, 120.0), Vector3(59.5, 2.0, 0.0))
 _add_market_collider("MarketWestSafetyWall", Vector3(1.0, 4.0, 120.0), Vector3(-59.5, 2.0, 0.0))
 print("MARKET_PHYSICS_READY: floor=120x0.2x120 perimeter_walls=4 layer=1")

func _add_market_collider(collider_name: String, size: Vector3, position: Vector3) -> void:
 var body := StaticBody3D.new()
 body.name = collider_name
 body.collision_layer = 1
 body.collision_mask = 1
 body.position = position
 var collision := CollisionShape3D.new()
 collision.name = collider_name + "Shape"
 var shape := BoxShape3D.new()
 shape.size = size
 collision.shape = shape
 body.add_child(collision)
 add_child(body)
 if collider_name == "MarketGroundCollider":
  body.set_meta("city_ground_collider", true)

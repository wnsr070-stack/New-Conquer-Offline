extends SceneTree

const ASSASSIN_MODEL := "res://assets/mounts/hero_assassin.glb"

func _initialize() -> void:
    call_deferred("_validate_native_assassin_animations")

func _validate_native_assassin_animations() -> void:
    if not ResourceLoader.exists(ASSASSIN_MODEL):
        push_error("NATIVE_ASSASSIN_ANIMATION_SOURCE_MISSING: " + ASSASSIN_MODEL)
        quit(2)
        return
    var packed := ResourceLoader.load(ASSASSIN_MODEL) as PackedScene
    if packed == null:
        push_error("NATIVE_ASSASSIN_ANIMATION_SCENE_INVALID: " + ASSASSIN_MODEL)
        quit(3)
        return
    var model := packed.instantiate() as Node3D
    if model == null:
        push_error("NATIVE_ASSASSIN_ANIMATION_MODEL_INSTANCE_FAILED")
        quit(4)
        return
    var players := model.find_children("*", "AnimationPlayer", true, false)
    if players.is_empty():
        push_error("NATIVE_ASSASSIN_ANIMATION_PLAYER_MISSING")
        model.free()
        quit(5)
        return
    var player := players[0] as AnimationPlayer
    var clips := player.get_animation_list()
    var walk_ready := false
    var run_ready := false
    for clip_value in clips:
        var clip := String(clip_value).to_lower().replace("_", "").replace("-", "").replace(" ", "")
        walk_ready = walk_ready or clip.contains("walk") or clip.contains("locomotion")
        run_ready = run_ready or clip.contains("run") or clip.contains("sprint")
    if clips.is_empty() or not walk_ready or not run_ready:
        push_error("NATIVE_ASSASSIN_EMBEDDED_WALK_RUN_CLIPS_MISSING: " + str(clips))
        model.free()
        quit(6)
        return
    print("NATIVE_ASSASSIN_ANIMATION_SOURCE_OK: model=", ASSASSIN_MODEL, " embedded_clips=", clips, " retarget_library=disabled")
    model.free()
    quit(0)

extends SceneTree
const MODEL_PATH := "res://assets/mounts/hero_assassin.glb"
const OUTPUT_PATH := "res://artifacts/hero_pose_review.png"
const TOKENS := ["idle", "walk", "run", "attack"]
const LABELS := ["NATIVE IDLE", "NATIVE WALK", "NATIVE RUN", "NATIVE ATTACK"]
const X_POS := [-2.25, -0.75, 0.75, 2.25]

func _initialize() -> void:
    call_deferred("_render")

func _find_clip(player: AnimationPlayer, token: String) -> String:
    var aliases := [token]
    if token == "idle":
        aliases = ["idle", "stand", "breath", "rest"]
    elif token == "walk":
        aliases = ["walk", "locomotion", "move"]
    elif token == "run":
        aliases = ["run", "sprint", "jog", "locomotion"]
    elif token == "attack":
        aliases = ["attack", "strike", "slash", "combat", "hit"]
    for clip_value in player.get_animation_list():
        var clip := String(clip_value).to_lower().replace("_", "").replace("-", "").replace(" ", "")
        for alias in aliases:
            if clip.contains(alias):
                return String(clip_value)
    return ""

func _render() -> void:
    var window := get_root()
    window.size = Vector2i(1920, 1080)
    window.title = "Native Oriental Assassin Animation Review"
    var scene := Node3D.new()
    scene.name = "NativeAssassinReview"
    window.add_child(scene)
    var world := WorldEnvironment.new()
    var environment := Environment.new()
    environment.background_mode = Environment.BG_COLOR
    environment.background_color = Color(0.055, 0.075, 0.12)
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color(0.78, 0.82, 0.92)
    environment.ambient_light_energy = 0.95
    world.environment = environment
    scene.add_child(world)
    var camera := Camera3D.new()
    camera.position = Vector3(2.0, 2.25, 7.8)
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 4.7
    camera.current = true
    scene.add_child(camera)
    camera.look_at(Vector3(0, 1.0, 0), Vector3.UP)
    var key := DirectionalLight3D.new()
    key.rotation_degrees = Vector3(-38, -25, 0)
    key.light_energy = 1.45
    key.shadow_enabled = true
    scene.add_child(key)
    var fill := OmniLight3D.new()
    fill.position = Vector3(-4, 4, 4)
    fill.light_energy = 1.2
    fill.omni_range = 20
    scene.add_child(fill)
    var model_scene := ResourceLoader.load(MODEL_PATH) as PackedScene
    if model_scene == null:
        push_error("NATIVE_ASSASSIN_MODEL_LOAD_FAILED: " + MODEL_PATH)
        quit(2)
        return
    for i in range(TOKENS.size()):
        var model := model_scene.instantiate() as Node3D
        if model == null:
            push_error("NATIVE_ASSASSIN_MODEL_INSTANCE_FAILED")
            quit(3)
            return
        model.name = "NativeAssassin_%s" % TOKENS[i]
        model.position = Vector3(X_POS[i], 0, 0)
        model.scale = Vector3.ONE * 0.82
        scene.add_child(model)
        var players := model.find_children("*", "AnimationPlayer", true, false)
        if players.is_empty():
            push_error("NATIVE_ASSASSIN_ANIMATION_PLAYER_MISSING")
            quit(4)
            return
        var player := players[0] as AnimationPlayer
        if not is_instance_valid(player):
            push_error("NATIVE_ASSASSIN_ANIMATION_PLAYER_INVALID")
            quit(5)
            return
        var clip := _find_clip(player, TOKENS[i])
        if clip.is_empty():
            var clips := player.get_animation_list()
            if clips.is_empty():
                push_error("NATIVE_ASSASSIN_EMBEDDED_ANIMATIONS_EMPTY")
                quit(6)
                return
            clip = String(clips[0])
        player.play(clip)
        var animation := player.get_animation(clip)
        player.seek(animation.length * 0.35, true)
        player.pause()
        var label := Label3D.new()
        label.text = LABELS[i] + "\n" + clip
        label.font_size = 28
        label.pixel_size = 0.0028
        label.modulate = Color(0.98, 0.84, 0.52)
        label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
        label.position = Vector3(X_POS[i], 0.12, 0.5)
        scene.add_child(label)
        print("NATIVE_ASSASSIN_POSE_SLOT_OK: requested=", TOKENS[i], " selected=", clip, " model=", MODEL_PATH)
    for frame in range(12):
        await process_frame
    await RenderingServer.frame_pre_draw
    var image := window.get_texture().get_image()
    if image.is_empty() or image.get_width() != 1920 or image.get_height() != 1080:
        push_error("NATIVE_ASSASSIN_POSE_CAPTURE_INVALID")
        quit(7)
        return
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts"))
    var output := ProjectSettings.globalize_path(OUTPUT_PATH)
    var err := image.save_png(output)
    if err != OK:
        push_error("NATIVE_ASSASSIN_PNG_SAVE_FAILED: " + str(err))
        quit(8)
        return
    print("NATIVE_ASSASSIN_POSE_RENDER_OK: ", OUTPUT_PATH, " bytes=", FileAccess.get_file_as_bytes(output).size())
    quit(0)

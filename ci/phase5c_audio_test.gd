extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var audio := root.get_node_or_null("AudioManager")
	if audio == null:
		_fail("audio_manager_autoload_missing")
		return
	for bus_name in ["Master", "BGM", "SFX"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			_fail("audio_bus_missing:" + bus_name)
			return
	if audio.get_sfx_pool_size() != 8:
		_fail("sfx_pool_size_invalid")
		return
	audio.play_bgm("TwinCity")
	await process_frame
	if audio.get_current_bgm_name() != "TwinCity":
		_fail("city_bgm_not_selected")
		return
	audio.play_bgm("PhoenixCastle")
	await process_frame
	if audio.get_current_bgm_name() != "PhoenixCastle":
		_fail("bgm_crossfade_target_not_selected")
		return
	audio.play_bgm("Combat")
	await process_frame
	if audio.get_current_bgm_name() != "Combat":
		_fail("combat_bgm_not_selected")
		return
	audio.play_bgm("Boss")
	await process_frame
	if audio.get_current_bgm_name() != "Boss":
		_fail("boss_bgm_not_selected")
		return
	if not audio.play_sfx("weapon_hit") or audio.get_last_sfx_name() != "weapon_hit":
		_fail("weapon_sfx_failed")
		return
	if not audio.play_sfx("skill_cast") or audio.get_last_sfx_name() != "skill_cast":
		_fail("skill_sfx_failed")
		return
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		_fail("game_settings_missing")
		return
	settings.set_setting("music_muted", true)
	settings.set_setting("sfx_muted", true)
	if not AudioServer.is_bus_mute(audio.get_bgm_bus_index()):
		_fail("bgm_mute_not_applied")
		return
	if not AudioServer.is_bus_mute(audio.get_sfx_bus_index()):
		_fail("sfx_mute_not_applied")
		return
	settings.set_setting("music_muted", false)
	settings.set_setting("sfx_muted", false)
	if AudioServer.is_bus_mute(audio.get_bgm_bus_index()) or AudioServer.is_bus_mute(audio.get_sfx_bus_index()):
		_fail("audio_unmute_not_applied")
		return
	print("PHASE5C_AUDIO_PASS=true bgm=true sfx=true mute=true pool=8 buses=Master,BGM,SFX")
	quit(0)

func _fail(reason: String) -> void:
	push_error("PHASE5C_AUDIO_FAIL: " + reason)
	quit(1)

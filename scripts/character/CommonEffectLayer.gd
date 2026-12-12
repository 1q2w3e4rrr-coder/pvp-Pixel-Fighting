extends Node2D

# 原版 EffectCtrler / EffectModel 的 Godot 侧最小复刻层：
# - doHitEffect(hitvo, hitRect)：按 hitType 查 hit_X 特效
# - doDefenseEffect(hitvo, hitRect)：按 hitType 查 defense_X 特效
# - break_def：破防特效
# 资源来自 OpenBleachVsNaruto/swf_source/assets/effect/effect.xfl。

const MANIFEST_PATH: String = "res://assets/effects/common/common_effect_manifest.json"
const FRAME_BASE: String = "res://assets/effects/common/"

const HIT_EFFECT_BY_TYPE := {
	1: "hit_1", # KAN -> XG_kan
	2: "hit_2", # DA -> XG_qdj
	3: "hit_3", # DA_HEAVY -> XG_qdjx
	4: "hit_4", # MAGIC -> XG_mfdj
	5: "hit_5", # MAGIC_HEAVY -> XG_mfdjx
	6: "hit_6", # KAN_HEAVY -> XG_kanx
	7: "hit_7",
	8: "hit_8",
	9: "electric_hit", # ELECTRIC -> XG_leidian
	11: "catch_hit"
}

const DEFENSE_EFFECT_BY_TYPE := {
	1: "defense_1", # XG_fykan
	2: "defense_2", # XG_fyq
	3: "defense_3", # XG_fyqx
	4: "defense_4", # XG_mffy
	5: "defense_5", # XG_mffyx
	6: "defense_6", # XG_fykanx
	7: "defense_5",
	8: "defense_5",
	9: "defense_9",
	11: "defense_2"
}

# 原版 EffectCtrler.doSteelHitEffect：钢体命中特效不是新贴图，
# 而是 EffectModel.initSteelHitEffect 中复用 XG_kan / XG_qdj / XG_mfdj 三个 linkage，
# 但声音、freeze、shine、randRotate 与普通 hit effect 不同。
const STEEL_EFFECT_BY_TYPE := {
	1: "steel_hit_kan",
	6: "steel_hit_kan",
	2: "steel_hit_qdj",
	3: "steel_hit_qdj"
}

const HIT_SOUND_BY_TYPE := {
	1: "snd_kan1",
	2: "snd_hit2",
	3: "snd_hit_heavy",
	4: "snd_hit2",
	5: "snd_mfdjx",
	6: "snd_kan2",
	7: "snd_hit_fire",
	8: "snd_hit_ice",
	9: "snd_hit_dian",
	11: "snd_hit_cache"
}

const DEF_SOUND_BY_TYPE := {
	1: "snd_fykan",
	2: "snd_def",
	3: "snd_defx",
	4: "snd_def",
	5: "snd_defx",
	6: "snd_fykanx",
	7: "snd_defx",
	8: "snd_defx",
	9: "snd_defx",
	11: "snd_def"
}

var manifest: Dictionary = {}
var active_items: Array[Dictionary] = []
var original_time_scale: float = 1.0
var hard_light_material := ShaderMaterial.new()
var additive_material: Material
var frame_effect_count: Dictionary = {}
var frame_effect_count_reset_queued: bool = false


func _ready() -> void:
	z_index = 80
	hard_light_material.shader = preload("res://scripts/character/FlashHardLight.gdshader")
	additive_material = _create_original_flash_add_material()
	load_manifest()


func _create_original_flash_add_material() -> CanvasItemMaterial:
	# Flash ADD on a straight-alpha texture: add the source color weighted by its alpha once.
	var material_add := CanvasItemMaterial.new()
	material_add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material_add.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	return material_add


func set_original_time_scale(value: float) -> void:
	original_time_scale = clampf(value, 0.01, 4.0)


func load_manifest() -> void:
	var file: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		push_warning("Common effect manifest not found: " + MANIFEST_PATH)
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	if typeof(data) == TYPE_DICTIONARY:
		manifest = data
	else:
		push_warning("Common effect manifest parse failed: " + MANIFEST_PATH)


func play_hit_effect(hit_vo: Dictionary, hit_rect: Rect2, _facing: int = 1) -> void:
	var hit_type: int = int(hit_vo.get("hitType", 0))
	var effect_id: String = str(HIT_EFFECT_BY_TYPE.get(hit_type, "hit_4"))
	var sound_id: String = str(HIT_SOUND_BY_TYPE.get(hit_type, "snd_hit2"))
	var original_rand_rotate: bool = hit_type in [1, 2, 3, 4, 5, 6]
	play_effect(effect_id, hit_rect.get_center(), 1, 1.0, hit_type != 9 and hit_type != 11, original_rand_rotate)
	AudioManager.play_effect_sfx(sound_id)


func play_defense_effect(hit_type: int, hit_rect: Rect2, facing: int = 1) -> void:
	var effect_id: String = str(DEFENSE_EFFECT_BY_TYPE.get(hit_type, "defense_5"))
	var sound_id: String = str(DEF_SOUND_BY_TYPE.get(hit_type, "snd_def"))
	play_effect(effect_id, hit_rect.get_center(), facing, 1.0, true)
	AudioManager.play_effect_sfx(sound_id)


func play_steel_hit_effect(hit_vo: Dictionary, hit_rect: Rect2, facing: int = 1) -> void:
	# 对照 EffectCtrler.doSteelHitEffect + EffectModel.initSteelHitEffect；原版 sound=snd_hit11。
	# hitType=0 原版直接 return，不播放特效。
	var hit_type: int = int(hit_vo.get("hitType", 0))
	if hit_type == 0:
		return
	var effect_id: String = str(STEEL_EFFECT_BY_TYPE.get(hit_type, "steel_hit_mfdj"))
	play_effect(effect_id, hit_rect.get_center(), facing, 1.0, true, true)
	AudioManager.play_effect_sfx("snd_hit11")


func play_dash_effect(pos: Vector2, facing: int = 1, is_air: bool = false) -> void:
	# 原版 EffectModel.as:
	#   dash     -> EffectVO("XG_rush",     {sound:"snd_dash_air"})
	#   dash_air -> EffectVO("XG_rush_air", {sound:"snd_dash_air"})
	# 原版 FighterEffectCtrler.dash():
	#   空中 doEffectById("dash_air", x, y, direct)
	#   地面 doEffectById("dash",     x, y, direct)
	var effect_id: String = "dash_air" if is_air else "dash"
	play_effect(effect_id, pos, facing, 1.0, false, false)
	AudioManager.play_effect_sfx("snd_dash_air")


func play_break_defense(hit_rect: Rect2, facing: int = 1) -> void:
	play_effect("break_def", hit_rect.get_center(), facing, 1.0, true)
	AudioManager.play_effect_sfx("snd_mfdjx")


func play_ko_hit_end(pos: Vector2, facing: int = 1) -> void:
	# FightUI.playKO: EffectCtrler.doEffectById("hit_end", loser.x, loser.y).
	# 如果当前资源包尚未导出 xg_hitover/hit_end，则使用已存在的重击魔法效果作为安全 fallback，避免 KO 流程报错。
	var effects: Dictionary = manifest.get("effects", {}) as Dictionary
	if effects.has("hit_end"):
		play_effect("hit_end", pos, facing, 1.0, true)
	elif effects.has("hit_5"):
		play_effect("hit_5", pos, facing, 1.0, true)
	else:
		print("KO hit_end effect missing; skipped")


func _reset_frame_effect_count() -> void:
	# 原版 EffectCtrl.doEffectVO 每个 render 帧同一种 EffectVO 最多保留 3 个，
	# 防止同帧多段命中把 ADD 光效叠成噪点。这里按 effect_id 复刻这个上限。
	frame_effect_count.clear()
	frame_effect_count_reset_queued = false


func play_effect(effect_id: String, pos: Vector2, facing: int = 1, effect_scale: float = 1.0, additive: bool = true, rand_rotate: bool = false) -> void:
	if not manifest.has("effects"):
		return
	var effects: Dictionary = manifest.get("effects", {}) as Dictionary
	if not effects.has(effect_id):
		print("Common effect not found:", effect_id)
		return
	var data: Dictionary = effects[effect_id] as Dictionary
	var frames: Array = data.get("frames", [])
	if frames.is_empty():
		return

	if not frame_effect_count_reset_queued:
		frame_effect_count_reset_queued = true
		call_deferred("_reset_frame_effect_count")
	var effect_count: int = int(frame_effect_count.get(effect_id, 0)) + 1
	frame_effect_count[effect_id] = effect_count
	if effect_count > 3:
		print("原版 EffectCtrl.doEffectVO 同帧同特效上限：skip visual effect_id=", effect_id, " count=", effect_count)
		return

	var sprite := Sprite2D.new()
	sprite.centered = true
	# 原版 common hit effect 来自 Flash/XFL 光效位图，带抗锯齿和 ADD/HARDLIGHT 混合。
	# 使用 LINEAR 避免命中光效边缘出现方块状“白色马赛克”；角色本体仍由 ManifestFighter 保持 NEAREST。
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.position = pos
	sprite.scale = Vector2(effect_scale, effect_scale)
	sprite.flip_h = facing < 0
	if rand_rotate or bool(data.get("rand_rotate", false)) or bool(data.get("randRotate", false)):
		sprite.rotation = randf_range(-PI, PI)
	var visual: Node2D = sprite
	if data.get("blend_mode") == "hardlight":
		var copy := BackBufferCopy.new()
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		copy.add_child(sprite)
		sprite.material = hard_light_material
		visual = copy
	elif additive or bool(data.get("additive", false)):
		sprite.material = additive_material
	add_child(visual)

	var item: Dictionary = {
		"visual": visual,
		"sprite": sprite,
		"effect_id": effect_id,
		"frames": frames,
		"flash_origins": data.get("flash_origins", []),
		"fps": float(data.get("fps", 30.0)),
		"timer": 0.0,
		"index": 0
	}
	active_items.append(item)
	_update_item_frame(active_items.size() - 1)


func _process(delta: float) -> void:
	var i: int = active_items.size() - 1
	while i >= 0:
		var item: Dictionary = active_items[i]
		var fps: float = float(item.get("fps", 30.0))
		var timer: float = float(item.get("timer", 0.0)) + delta * original_time_scale
		var frame_time: float = 1.0 / maxf(1.0, fps)
		var idx: int = int(item.get("index", 0))
		while timer + 0.0000001 >= frame_time:
			timer = maxf(0.0, timer - frame_time)
			idx += 1
		item["timer"] = timer
		item["index"] = idx
		active_items[i] = item
		var frames: Array = item.get("frames", [])
		if idx >= frames.size():
			var visual: Node2D = item.visual
			visual.queue_free()
			active_items.remove_at(i)
		else:
			_update_item_frame(i)
		i -= 1


func _update_item_frame(item_index: int) -> void:
	if item_index < 0 or item_index >= active_items.size():
		return
	var item: Dictionary = active_items[item_index]
	var sprite: Sprite2D = item.get("sprite") as Sprite2D
	if sprite == null or not is_instance_valid(sprite):
		return
	var frames: Array = item.get("frames", [])
	var idx: int = int(item.get("index", 0))
	if idx < 0 or idx >= frames.size():
		return
	var frame_path: String = FRAME_BASE + str(frames[idx])
	var tex: Texture2D = load(frame_path)
	if tex != null:
		sprite.texture = tex
		var origins: Array = item.flash_origins
		if not origins.is_empty():
			var pt: Array = origins[idx]
			sprite.centered = false
			# Mirror the entire registered frame around the contact point.
			var left := float(pt[0])
			if sprite.flip_h: left = -left - tex.get_width()
			sprite.offset = Vector2(left,float(pt[1]))

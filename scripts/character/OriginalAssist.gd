extends Node2D

# Assister.as / AssisterCtrler.as; native SWF poses and interpolated hit rectangles.
const IDS := ["kenpachi", "hinata", "uryuu", "minato"]
const NAMES := ["更木剑八", "日向雏田", "石田雨龙", "波风水门"]
const MOVES := ["斩击", "柔拳", "光箭", "飞雷神连击"]
const FOOT := 138.75
static var portraits: Dictionary = {}

static func portrait(which: int) -> Texture2D:
	which = clampi(which,0,IDS.size()-1)
	if not portraits.has(which): portraits[which] = load("res://assets/assistants/"+IDS[which]+"/face.png")
	return portraits[which]

var kind: int
var data: Dictionary
var art: Node2D
var layers: Node2D
var shadow: Node2D
var status: TextureRect
var bisha: Control
var sprite: Sprite2D
var fighter: Node2D
var opponent: Node2D
var battle: Node
var second := false
var facing := 1
var frame_index := 0
var frame_timer := 0.0
var cinematic_animation_only := false
var ticks := 0
var remainder := 0.0
var velocity := Vector2.ZERO
var damping := Vector2.ZERO
var apply_g := true
var fall_speed := 4.0
var attacking := false
var last_hit := ""
var cooldown := 0.0
var last_step_tick := -1
var resume_phase := 0.0
var stage_platforms: Array[Rect2] = []
var platform_contact := -1

func setup(id: int, is_second: bool, hud: Control) -> void:
	kind = clampi(id,0,IDS.size()-1)
	second = is_second
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 12
	var path: String = "res://assets/assistants/"+IDS[kind]+"/manifest.json"
	data = JSON.parse_string(FileAccess.get_file_as_string(path))
	art = preload("res://scripts/character/EffectPlayer.gd").new()
	add_child(art)
	art.setup(path)
	art.set_process(false)
	sprite = art.sprite
	layers = preload("res://scripts/character/FlashPoseLayers.gd").new()
	add_child(layers)
	layers.position.y = FOOT
	shadow = preload("res://scripts/character/ShadowEffectLayer.gd").new()
	get_parent().add_child(shadow)
	status = hud.p2_qi_face_image if second else hud.p1_qi_face_image
	# Each native assister owns its bisha effect; simultaneous casts must not
	# overwrite the other player's world flash or end its presentation.
	bisha = preload("res://scripts/character/BishaEffectPlayer.gd").new()
	hud.get_parent().add_child(bisha)
	bisha.setup_world_effect(get_parent())
	reset()

func reset() -> void:
	hide()
	attacking = false
	frame_timer = 0.0
	remainder = 0.0
	cinematic_animation_only = false
	if shadow: shadow.end_shadow()
	if bisha: bisha.end_bisha()
	update_status()

func update_status() -> void:
	var ready := 100.0 if not is_instance_valid(fighter) else float(fighter.fzqi)
	cooldown = maxf(0.0,(100.0-ready)/6.0)

func step(delta: float, pressed: bool, owner_fighter, target, arena, _second: bool) -> void:
	fighter = owner_fighter
	opponent = target
	battle = arena
	if is_instance_valid(fighter): stage_platforms.assign(fighter.get_stage_platforms())
	if bisha: bisha.set_original_time_scale(battle.get_original_slow_time_scale())
	if not is_instance_valid(fighter) or not fighter.has_method("apply_original_hit"): return
	if battle.original_bisha_stage_mode_active and self not in battle.cinematic_casters and battle.cinematic_begin_tick != Engine.get_process_frames(): return
	update_status()
	if visible and (not fighter.is_alive or not opponent.is_alive):
		finish()
		return
	# FighterMcCtrler.renderAssist: NORMAL/DEFENCE_ING, floor, full fzqi.
	if pressed and not visible and fighter.fzqi >= 99.999 and not fighter.in_air and not fighter.in_hitstun and fighter.current_action in ["idle","walk","defend"]:
		fighter.fzqi = 0.0
		facing = fighter.facing
		position = fighter.position + Vector2(-30*facing,0)
		velocity = Vector2.ZERO
		damping = Vector2.ZERO
		apply_g = true
		fall_speed = 4.0
		attacking = true
		last_hit = ""
		ticks = 0
		remainder = 0.0
		frame_timer = fighter.movieclip_phase
		frame_index = 1
		show()
		art.play_effect("assist",Vector2.ZERO,facing)
		entry_effect()
		enter_frame()
		update_status()
		if cinematic_animation_only:
			step(1.0/60.0,false,fighter,opponent,battle,second)
		return
	if not visible: return
	if delta <= 0.0 or last_step_tick == Engine.get_process_frames(): return
	last_step_tick = Engine.get_process_frames()
	remainder += delta
	while visible and remainder + 0.00000001 >= 1.0/60.0:
		remainder -= 1.0/60.0
		ticks += 1
		var was_cinematic := cinematic_animation_only
		if not was_cinematic: motion_tick()
		frame_timer += 1.0/60.0
		var animation_tick := false
		while visible and frame_timer + 0.00000001 >= 1.0/30.0:
			frame_timer -= 1.0/30.0
			frame_index += 1
			animation_tick = true
			if frame_index >= int(data.total)-2:
				finish()
				return
			enter_frame()
		if was_cinematic and not cinematic_animation_only:
			if battle.original_bisha_stage_mode_active: return
			motion_tick()
		if animation_tick and not cinematic_animation_only and visible: contact()

func motion_tick() -> void:
	# GameMainLogicCtrler: map limits / floor contact, gravity, then renderVelocity.
	position.x = clampf(position.x, battle.ORIGINAL_MAP_LEFT + 10.0, battle.ORIGINAL_MAP_RIGHT - 10.0)
	position.y = minf(position.y, battle.ORIGINAL_MAP_BOTTOM - FOOT)
	var in_air_now := true
	if velocity.y >= 0.0:
		if position.y > battle.GROUND_Y - 12.0:
			position.y = battle.GROUND_Y
			in_air_now = false
		elif velocity.y < 2.5:
			# GameLogic._floorContact retains the touched platform. Losing it
			# returns airborne this tick, before looking up another platform.
			if platform_contact >= 0 and platform_contact < stage_platforms.size():
				var floor_rect: Rect2 = stage_platforms[platform_contact]
				if _touches_platform(floor_rect):
					position.y = floor_rect.position.y
					in_air_now = false
				else:
					platform_contact = -1
			else:
				for i in stage_platforms.size():
					var floor_rect: Rect2 = stage_platforms[i]
					if _touches_platform(floor_rect):
						platform_contact = i
						position.y = floor_rect.position.y
						in_air_now = false
						break
	if in_air_now:
		if not apply_g or velocity.y < 0.0:
			fall_speed = 0.0
		else:
			fall_speed = minf(12.0,fall_speed+0.6)
			position.y += fall_speed*0.5
	else:
		fall_speed = 4.0
	position += velocity*0.5
	velocity.x = move_toward(velocity.x,0,damping.x)
	velocity.y = move_toward(velocity.y,0,damping.y)

func _touches_platform(floor_rect: Rect2) -> bool:
	return position.x > floor_rect.position.x and position.x < floor_rect.end.x and position.y > floor_rect.position.y - 5.0 and position.y < floor_rect.position.y + 5.0

func enter_frame() -> void:
	for event in data.calls.get(str(frame_index),[]):
		var a: Array = event[1]
		match str(event[0]):
			"endAct": attacking = false
			"finish": finish(); return
			"move":
				velocity = Vector2(float(a[0])*facing,float(a[1]))
				damping = Vector2.ZERO
			"damping": damping = Vector2(float(a[0]),float(a[1]))
			"setApplyG": apply_g = bool(a[0])
			"moveToTarget":
				position = opponent.position + Vector2(float(a[0])*facing,float(a[1]))
				if a.size()<3 or bool(a[2]): facing = 1 if position.x<opponent.position.x else -1
			"justHit":
				if opponent.original_just_hit(str(a[0]), bool(a[2]) if a.size() > 2 else false):
					jump_to(str(a[1]))
					return
			"gotoAndPlay": jump_to(str(a[0])); return
			"effect.bisha":
				# A frame-2 cinematic starts inside renderAssist, before the normal
				# animation pass. Restore that pending half-tick when endBisha resumes it.
				resume_phase = 1.0/60.0 if frame_index==1 and fighter.movieclip_phase<0.000001 else 0.0
				battle.begin_original_bisha_stage_mode(false,self)
				bisha.play_bisha(false,"",false,position+Vector2(0,FOOT),battle.camera_zoom)
			"effect.endBisha":
				var shared_cinematic: bool = battle.cinematic_casters.size() + battle.cinematic_waiting_casters.size() > 1
				battle.end_original_bisha_stage_mode(self)
				if not battle.original_bisha_stage_mode_active:
					frame_timer += 1.0/60.0 if shared_cinematic else resume_phase
				resume_phase = 0.0
				bisha.end_bisha()
			"effect.shadow": shadow.start_shadow(self,int(a[0]),int(a[1]),int(a[2]))
			"effect.endShadow": shadow.end_shadow()
			"effect.shine": battle.flash_shine(Color.hex(int(a[0])*256+51),0.2)
			"effect.dash": battle.common_effects.play_dash_effect(position+Vector2(0,FOOT),facing)
			"effect.playSoundHit2": battle.play_original_timeline_asset_sound("se_hit2", "assist_" + IDS[kind], frame_index)
			_: push_error("Unhandled original assist call: "+str(event))
	for path in data.sounds.get(str(frame_index),[]):
		var player := AudioStreamPlayer.new()
		add_child(player)
		player.stream = load("res://assets/assistants/"+IDS[kind]+"/"+str(path))
		player.bus = "SFX" if AudioServer.get_bus_index("SFX")>=0 else "Master"
		player.finished.connect(player.queue_free)
		player.play()
	art.frame_index = frame_index
	art.facing = facing
	art.update_frame()
	sprite.position.y += FOOT
	var parts: Array = data.effects.assist.flash_layers.get(str(frame_index),[])
	sprite.visible = parts.is_empty()
	layers.show_layers(parts,art.manifest_base_dir,facing)

func jump_to(label: String) -> void:
	if not data.labels.has(label):
		push_error("Missing assistant label: "+label)
		finish()
		return
	frame_index = int(data.labels[label])
	enter_frame()

func contact() -> void:
	if not attacking: return
	for box in data.boxes.get(str(frame_index),[]):
		var id := str(box[0])
		if not data.hits.has(id): continue
		var rect: Rect2 = battle.make_directed_rect(position,Rect2(float(box[1]),float(box[2]),float(box[3]),float(box[4])),facing)
		var body: Rect2 = battle.get_p1_hurt_rect() if second else battle.get_target_hurt_rect()
		if not body.has_area() or not rect.intersects(body): continue
		var hit: Dictionary = data.hits[id]
		var result: Dictionary = opponent.apply_original_hit(hit,facing,position.x)
		if result.get("result","") in ["","dead","ignored"]: continue
		if result.result not in ["defense","steel","counter"]: last_hit = id
		battle.settle_combat_hit(fighter,opponent,hit,result,rect.intersection(body),second,"assister",facing)

func entry_effect() -> void:
	if battle.common_effects.manifest.get("effects",{}).has("fz_naruto"):
		battle.common_effects.play_effect("fz_naruto" if int(data.comic)==1 else "fz_bleach",position+Vector2(0,FOOT),facing,1.0,false)
	AudioManager.play_effect_sfx("snd_fz" if int(data.comic)==1 else "snd_dash")

func finish() -> void:
	if cinematic_animation_only:
		battle.end_original_bisha_stage_mode(self)
		bisha.end_bisha()
	entry_effect()
	reset()

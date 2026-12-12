extends Node2D

signal frame_event(action_name: String, event_data: Dictionary)
signal action_finished(action_name: String)

var sprite: Sprite2D
var visual_root := Node2D.new()
var published_position := Vector2.ZERO
var pending_air_bisha_stop := false
# Retain recently displayed frames so short loops do not reopen textures every cycle.
const FRAME_CACHE_CAPACITY := 48
var frame_textures: Dictionary[String, Texture2D] = {}
var frame_slots: Array[String] = []
var next_frame_slot := 0

var manifest_path: String = ""
var manifest_base_dir: String = "res://assets/characters/aizen/"
var character_id: String = "aizen"
var manifest: Dictionary = {}

var current_action: String = "idle"
var frame_index: int = 0
const ORIGINAL_AIZEN_WIN_STOP_FRAME: int = 33  # Aizen Step75：按用户要求，最终停在 win/0033.png，不进入 0034 之后。Naruto 不套用这个值。
var frame_timer: float = 0.0
var fps: float = 30.0

var combat_frozen := false
var cinematic_animation_only := false
var original_transforming := false
var original_last_process_tick := -1
var original_external_motion_tick := -1
var original_action_grants: Dictionary = {}
var facing: int = 1

var ground_y: float = 350.0
var velocity_y: float = 0.0
var gravity: float = 1350.0
var jump_power := 15.0
var move_speed := 180.0
var heavy := 2.0
var original_wall_velocity := 0.0
var opponent: Node2D
var idle_turn_time := 0.0
var jump_active := false
var jump_delay_ticks := 0
var jump_tick_remainder := 0.0
var jump_fall_speed := 0.0
var in_air: bool = false

# 原版 FighterMain.as: jumpTimes=2, airHitTimes=1。
# FighterMcCtrler.doJump / doAirJump 每次真正起跳会让 jumpTimes--；
# doAirAttack / doAirSkill / doAirBisha / doDashAir 会把 jumpTimes 清零。
var original_jump_times_max: int = 2
var original_jump_times_left: int = 2
var original_air_hit_times_max: int = 1
var original_air_hit_times_left: int = 1

var action_locked: bool = false
var fired_event_keys: Dictionary = {}

# Step44：保留 Step43 的原版 HP / qi / energy / HitVO 伤害公式。
# fzqi 辅助气条暂时回退到上个可用版本：当前 Demo 不做 O 支援/换人，避免 HUD 下方出现额外 fzqibar/readymc。
# 依据：GameConfig.FIGHTER_HP_MAX=1000；FighterTester.as 里 fighterHP=2，所以当前 Demo 初始 HP=2000。
# HitVO.getDamage：damage = (power + power * powerAdd / 100) * powerRate。
var hp_max: float = 2000.0
var hp: float = 2000.0
var is_alive: bool = true

# 原版 FighterMain：qi 用于普通必杀/上必杀/空中必杀 100，超必杀 300；初始 qi=0。
var qi: float = 0.0
var qi_max: float = 300.0
# 当前项目按你的要求忽略 O 支援/换人；fzqi 不强行填满，避免显示辅助气条多余部件。
var fzqi: float = 0.0
var fzqi_max: float = 100.0
var energy: float = 100.0
var energy_max: float = 100.0
var energy_overload: bool = false
var energy_add_gap: float = 0.0

# 防御命中/破防的最小实现。原版防御时受击会扣少量 HP、消耗 energy，并短暂停住。
var defense_hold_timer: float = 0.0
var original_defense_input_held := false
var original_defense_frame_delay := 0
var original_defense_hitting := false
var defense_hit_timer: float = 0.0

var velocity_x: float = 0.0
var damping_x: float = 0.0
var hurt_timer: float = 0.0
var in_hitstun: bool = false

# 原版 FighterMain.isAllowBeHit / FighterMcCtrler._beHitGap。
# 受击、防御、钢体命中后会短暂禁止再次被命中，之后按 _beHitGap 恢复。
var is_allow_be_hit: bool = true
var be_hit_gap_timer: float = 0.0

# 原版 FighterMC.playHurtFly / renderHurtFly 的最小状态机。
# 0=无击飞；1=击飞中；2=落地过渡“击飞_落”；3=弹起“击飞_弹”；4=倒地等待起身。
var hurt_fly_state: int = 0
var hurt_fly_delay_timer: float = 0.0
var hurt_fly_min_timer: float = 0.0
var hurt_fall_timer: float = 0.0
var hurt_down_timer: float = 0.0
var hurt_y_min: float = 0.0
var hurt_is_heavy_down_attack: bool = false
var hurt_fly_hitx: float = 0.0
var hurt_fly_hity: float = 0.0

# 原版 setHurtAction：当前动作被打时不进入普通受击，而是转入指定反击动作。
var original_hurt_action: String = ""
var original_just_hurt_resume := false
var original_hurt_hit_id := ""
var original_defense_hit_id := ""

func original_just_hit(hit_id: String, include_defense: bool = false) -> bool:
	if original_hurt_hit_id != "": return original_hurt_hit_id == hit_id
	return include_defense and original_defense_hit_id == hit_id

# 原版 FighterMcCtrler.setSteelBody(v, isSuper)：钢体/霸体状态。
# 普通钢体被打时不打断当前动作，按 doSteelHurt 扣 65% 伤害并耗 energy；
# superSteelBody 扣 30% 伤害。遇到必杀/抓取/energyOverLoad 时普通钢体会退回 doHurt。
var is_steel_body: bool = false
var is_super_steel_body: bool = false
var apply_gravity_enabled: bool = true
var is_cross: bool = false
var original_air_move_enabled: bool = false
var original_animation_stopped: bool = false
var original_time_scale: float = 1.0
var original_move_target_bound: bool = false
var original_caught_by_throw: bool = false
# Step27：原版 U/招1 时间轴没有 move / movePercent / dash；为避免 Godot 残留速度或碰撞分离造成“先后撤再回来”，
# 对地面 skill1/skill2/skill3 做动作期间世界坐标锁定。
var original_no_world_move_anchor_active: bool = false
var original_no_world_move_anchor_pos: Vector2 = Vector2.ZERO
# Step126：原版 setTouchFloor(label, breakAct)；Naruto 空中 U / S+I 落地必须切到对应 TF 动作，不能滑地或卡空中。
var original_touch_floor_action: String = ""
var original_touch_floor_break_act: bool = true
# Step19：原版防御/破防审计状态。
var original_last_hit_result: String = ""
var original_last_damage_taken: float = 0.0
# Step67：原版 KO 后败者进入 DEAD，停在击飞_倒，不再自动起身。
var original_round_end_dead_lock: bool = false
var original_round_end_dead_announced: bool = false
# Step68：记录 KO 最后一击攻击者朝向，用于普通受击死亡后继续按原版 hurtFly / playHurtDown 方向处理。
var original_round_end_attacker_facing: int = 1
# Step71：缓存“目标实际收到的最后一击”。原版 doHurt() 在扣血后仍会按该 HitVO 的 hurtType/hitx/hity 进入 HURT_ING / HURT_FLYING；
# BattlePlaceholder 只从攻击者侧 last_hit_id 反查 HitVO 时，可能丢掉 doHurt 内已经修正过的 hity（地面 hity<0 会再 -6）或在持续攻击面 KO 时拿到空值，
# 导致 KO 时直接 playHurtDown，看起来没有原版击飞过程。
var original_last_received_hit_vo: Dictionary = {}
var original_last_received_attacker_facing: int = 1
var original_last_received_adjusted_hitx: float = 0.0
var original_last_received_adjusted_hity: float = 0.0
var original_last_received_hurt_type: int = 0
var original_last_received_action_before_hit: String = ""
var original_last_received_time_sec: float = 9999.0
# Step70：胜利动作是回合结束展示动作，原版 GameEndCtrl 调 winner.win() 后不会再把世界坐标交给移动/碰撞分离。
var original_round_end_winner_hold_lock: bool = false
var original_round_end_winner_hold_position: Vector2 = Vector2.ZERO
var original_guard_break_timer: float = 0.0
var original_can_hurt_break_timer: float = 0.0

# Step49：原版 EffectModel.shock_ing = xg_dian_ing，并由 SpecialEffectView 对目标执行
# targetColorOffset [50, -75, 255]。Godot 侧用 Sprite2D ShaderMaterial 做颜色 offset，
# 避免用普通 modulate 乘色替代。
var original_special_color_active: bool = false
var original_special_color_time_left: float = 0.0
var original_special_color_material: ShaderMaterial
var original_special_color_previous_material: Material

const ORIGINAL_FPS := 30.0
const ORIGINAL_GAME_RENDER_FPS := 60.0
const HURT_FRAME_OFFSET := 3
const HIT_SPEED_SCALE := 30.0
const DEFENSE_LOSE_HP_RATE := 0.05
const STEEL_BODY_DAMAGE_RATE := 0.65
const SUPER_STEEL_BODY_DAMAGE_RATE := 0.30
const STEEL_BODY_ENERGY_RATE := 0.40
const STEEL_BODY_BREAK_DEF_ENERGY_RATE := 1.00
const SUPER_STEEL_BODY_ENERGY_RATE := 0.20
const ENERGY_ADD_NORMAL_PER_FRAME := 2.0
const ENERGY_ADD_DEFENSE_PER_FRAME := 0.8
const ENERGY_ADD_ATTACKING_PER_FRAME := 1.1
const ENERGY_ADD_OVERLOAD_PER_FRAME := 0.6
const USE_ENERGY_CD := 0.8
const ENERGY_ADD_OVERLOAD_RESUME := 30.0


func setup(path: String) -> void:
	manifest_path = path
	var slash_idx: int = manifest_path.rfind("/")
	if slash_idx >= 0:
		manifest_base_dir = manifest_path.substr(0, slash_idx + 1)
	ensure_sprite()
	load_manifest()
	play_action("idle")


func ensure_sprite() -> void:
	if sprite != null:
		return

	sprite = Sprite2D.new()
	sprite.centered = true
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(visual_root)
	visual_root.add_child(sprite)


func load_manifest() -> void:
	var file := FileAccess.open(manifest_path, FileAccess.READ)

	if file == null:
		push_error("Cannot open manifest: " + manifest_path)
		return

	var text := file.get_as_text()
	var data: Variant = JSON.parse_string(text)

	if typeof(data) != TYPE_DICTIONARY:
		push_error("Manifest parse failed: " + manifest_path)
		return

	manifest = data
	# Flash BaseGameSprite.move scales velocity by 30 / FPS_GAME each render.
	move_speed = float(manifest.get("speed", 6.0)) * ORIGINAL_FPS
	jump_power = float(manifest.get("jump_power", 15.0))
	heavy = float(manifest.get("heavy", 2.0))
	character_id = str(manifest.get("character", character_id))
	set_meta("character_id", character_id)
	print("Loaded fighter manifest:", manifest_path, " character=", character_id)


func has_original_action(action_name: String) -> bool:
	return manifest.has("actions") and manifest["actions"].has(action_name)


func get_original_character_id() -> String:
	return character_id


func get_action_frame_count(action_name: String) -> int:
	if not manifest.has("actions"):
		return 0
	if not manifest["actions"].has(action_name):
		return 0
	var action: Dictionary = manifest["actions"].get(action_name, {})
	var frames: Array = action.get("frames", [])
	return frames.size()


func get_action_fps(action_name: String) -> float:
	if not manifest.has("actions"):
		return 30.0
	if not manifest["actions"].has(action_name):
		return 30.0
	var action: Dictionary = manifest["actions"].get(action_name, {})
	return maxf(1.0, float(action.get("fps", 30.0)))


func get_action_duration_seconds(action_name: String) -> float:
	var count: int = get_action_frame_count(action_name)
	if count <= 0:
		return 0.0
	return float(count) / get_action_fps(action_name)


func get_original_win_stop_frame(frames: Array) -> int:
	if character_id == "aizen":
		return min(ORIGINAL_AIZEN_WIN_STOP_FRAME, max(0, frames.size() - 1))
	if manifest.has("actions") and manifest["actions"].has("win"):
		var action: Dictionary = manifest["actions"].get("win", {})
		if action.has("win_stop_frame"):
			return clampi(int(action.get("win_stop_frame", frames.size() - 1)), 0, max(0, frames.size() - 1))
	return -1


func play_action(action_name: String) -> void:
	if not manifest.has("actions"):
		return

	if not manifest["actions"].has(action_name):
		print("Action not found:", action_name)
		return

	# Step67：胜利/倒地属于回合结束展示状态。原版 FighterMain.resumeColor()/Bitmap 渲染不会把
	# 前一次 shock_ing ColorTransform 或其他临时材质带进胜利帧；否则透明边缘会被错误显示成黑边。
	if action_name == "win" or action_name == "knock_down" or action_name == "knock_fall" or action_name == "knock_bounce" or action_name == "lose":
		resume_original_special_color()
		if sprite != null:
			sprite.material = null
			sprite.modulate = Color.WHITE

	# Step27/Step53：原版 mc_023 的 招1/招2/招3 没有根移动；超必杀也没有 move/moveToTarget 事件。
	# Step70：win 是 GameEndCtrl 的展示动作，也不应再被玩家移动、剩余 velocity 或碰撞分离改变世界坐标。
	# W+I / 空中 I 仍由原版 moveToTarget 事件控制，不在这里锁死。
	original_no_world_move_anchor_active = false
	if action_name != "win":
		original_round_end_winner_hold_lock = false
	if action_name == "win":
		resume_original_special_color()
		if sprite != null:
			sprite.material = null
			sprite.modulate = Color.WHITE
			sprite.self_modulate = Color.WHITE
		velocity_x = 0.0
		damping_x = 0.0
		velocity_y = 0.0
		original_no_world_move_anchor_active = true
		original_no_world_move_anchor_pos = position
		original_round_end_winner_hold_lock = true
		original_round_end_winner_hold_position = position

	var should_anchor_world: bool = false
	if character_id == "aizen":
		# Aizen 保留已校准的地面无根移动锁定；这是 Aizen 专用逻辑，不能套给 Naruto。
		should_anchor_world = action_name == "skill1" or action_name == "skill2" or action_name == "skill3" or action_name == "super_special" or action_name == "super"
	elif character_id == "naruto":
		# Naruto 原版普通 U/S+U 是 mc_ctrler.fire() 子弹，释放者只清残留速度；S+I/W+I/skill3 有原版根移动或 addAttacker，不能锁世界坐标。
		should_anchor_world = action_name == "skill1" or action_name == "skill2"
	else:
		# Sasuke skill1 uses native moveToTarget; preserve its timeline displacement.
		should_anchor_world = false

	if should_anchor_world:
		velocity_x = 0.0
		damping_x = 0.0
		if not in_air:
			velocity_y = 0.0
			if character_id == "aizen" and action_name == "super":
				position.y = ground_y
			original_no_world_move_anchor_active = true
			original_no_world_move_anchor_pos = position
	elif action_name in ["super","super_up","super_special","super_air"]:
		# W+I / S+I 进入必杀时只清掉自由移动残留；位移交给原版 moveToTarget / moveOnce / setTouchFloor。
		velocity_x = 0.0
		damping_x = 0.0

	if action_name == "idle":
		idle_turn_time = 0.0
		original_hurt_hit_id = ""
		original_defense_hit_id = ""
	else:
		idle_turn_time = 0.0
	if action_name not in ["jump_start", "jump", "jump_mid", "fall"]:
		jump_active = false
		jump_delay_ticks = 0
	original_air_move_enabled = action_name in ["jump", "jump_mid", "fall"]
	original_action_grants.clear()
	current_action = action_name
	if action_name == "defend": original_defense_frame_delay = 1
	original_defend_recover_ticks = 2 if action_name == "defend_recover" else 0
	pending_air_bisha_stop = action_name == "super_air"
	frame_index = 0
	# The fighter's MovieClip shares the 30 Hz render phase across action changes.
	frame_timer = 0.0
	if action_name in ["super_special_tf", "super_check"]:
		frame_timer = 1.0 / ORIGINAL_GAME_RENDER_FPS
	if uses_native_timing(action_name) and action_name not in ["super_up_hit","super_0","super_special_l","super_special_tf","super_special_hit","super_check"]:
		frame_timer = fmod(movieclip_phase, 1.0 / ORIGINAL_FPS)
	original_animation_stopped = false
	fired_event_keys.clear()
	original_hurt_action = ""

	var action: Dictionary = manifest["actions"][current_action]
	fps = float(action.get("fps", 30))

	action_locked = not (action.get("loop", false) == true)
	if action_name != "super_air":
		apply_gravity_enabled = true

	update_frame()
	emit_events_for_current_frame()


func play_action_from_original_frame(action_name: String, start_frame: int) -> void:
	# 原版 FighterMcCtrler.doHurt 对普通 hitType 不是从“被打”第 0 帧开始，
	# 而是 _mc.goFrame("被打", true, 7)。hurtType=1 的 playHurtFly 才从第 0 帧起手，
	# 延迟 1 帧进入“击飞”。这里只调整 Sprite 时间轴起始帧，不改伤害、硬直、hitx/hity。
	play_action(action_name)
	if start_frame <= 0:
		return
	if not manifest.has("actions"):
		return
	if not manifest["actions"].has(current_action):
		return
	var action: Dictionary = manifest["actions"].get(current_action, {})
	var frames: Array = action.get("frames", [])
	if frames.is_empty():
		return
	frame_index = clampi(start_frame, 0, frames.size() - 1)
	frame_timer = 0.0
	fired_event_keys.clear()
	update_frame()
	emit_events_for_current_frame()


func is_busy() -> bool:
	return action_locked or in_hitstun


func is_grounded() -> bool:
	return not in_air


func can_ground_action() -> bool:
	return is_grounded() and not is_busy() and current_action not in ["defend","defend_recover"]


func can_air_action() -> bool:
	return in_air and not is_busy()


func can_original_air_action() -> bool:
	# 原版 FighterMcCtrler.doAirAttack/doAirSkill/doAirBisha：
	# if (_doingAction == null && _action.airHitTimes <= 0) return;
	# 跳跃/下落本身不应因为 Godot action_locked 而阻止空中 J/U/I。
	return in_air and not in_hitstun and original_air_hit_times_left > 0


func can_original_air_mobility() -> bool:
	# 原版 renderAirAction：doAirJump/doDashAir/doAirMove 在空中动作流程中处理；
	# 不能因为 jump/fall 的 PNG 动作 locked 就完全禁止。
	return in_air and not in_hitstun


func set_facing(new_facing: int) -> void:
	facing = new_facing

	if sprite != null:
		sprite.flip_h = facing < 0
		if manifest.get("actions", {}).has(current_action):
			apply_pose_registration(manifest.actions[current_action])


func start_jump() -> bool:
	if in_hitstun or jump_delay_ticks > 0:
		return false
	if in_air:
		if original_jump_times_left <= 0:
			return false
		jump_delay_ticks = 1  # One native animation tick before an air jump.
	else:
		if is_busy():
			return false
		play_action("jump_start")
		jump_delay_ticks = 2  # Two native animation ticks before leaving the ground.
		jump_tick_remainder = 0.0
	jump_active = true
	return true


func can_original_air_dash() -> bool:
	# 原版 doDashAir：if (_action.jumpTimes < 1) return; energy=30; jumpTimes=0。
	# 不能因为 jump/fall 的 action_locked 阻止空中瞬步。
	return in_air and original_jump_times_left >= 1 and not in_hitstun


func try_start_original_air_dash() -> bool:
	if not can_original_air_dash():
		return false
	original_jump_times_left = 0
	velocity_x = 0.0
	damping_x = 0.0
	velocity_y = 0.0
	play_action("dash")
	apply_gravity_enabled = false
	return true


func consume_original_air_action_limits() -> void:
	# 原版 doAirAttack / doAirSkill / doAirBisha 会消耗空中攻击次数并清空 jumpTimes。
	original_air_hit_times_left = 0
	original_jump_times_left = 0


func prepare_original_air_action() -> void:
	# GameMainLogic applies motion before FighterMcCtrler.doAction clears velocity.
	if original_external_motion_tick == Engine.get_process_frames() or original_last_process_tick == Engine.get_process_frames(): return
	update_physics(1.0/ORIGINAL_GAME_RENDER_FPS)
	update_horizontal_motion(1.0/ORIGINAL_GAME_RENDER_FPS)
	original_external_motion_tick = Engine.get_process_frames()
	velocity_x = 0.0
	velocity_y = 0.0

func start_air_attack() -> void:
	if not can_original_air_action():
		return

	update_physics(1.0/ORIGINAL_GAME_RENDER_FPS)
	update_horizontal_motion(1.0/ORIGINAL_GAME_RENDER_FPS)
	original_external_motion_tick = Engine.get_process_frames()
	flash_vertical_damping += 3.0 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
	velocity_x = 0.0
	velocity_y = 0.0
	original_air_hit_times_left -= 1
	original_jump_times_left = 0
	play_action("jump_attack")


var original_defend_recover_ticks := 0
var movieclip_phase := 1.0 / ORIGINAL_GAME_RENDER_FPS
var original_emitting_timeline_frame := false
var original_timeline_control_tick_pending := false
var original_root_animation_stepped := false
var original_body_cached_frames: Dictionary = {}

func _process(delta: float) -> void:
	original_last_process_tick = Engine.get_process_frames()
	if combat_frozen:
		return
	original_root_animation_stepped = false
	var scaled_delta: float = delta * original_time_scale
	var native_animation_tick := movieclip_phase + scaled_delta >= 1.0/ORIGINAL_FPS - 0.000001
	movieclip_phase = fmod(movieclip_phase + scaled_delta, 1.0 / ORIGINAL_FPS)
	if cinematic_animation_only:
		update_animation(scaled_delta)
		if original_root_animation_stepped: sample_original_body_frame()
		if not cinematic_animation_only:
			update_horizontal_motion(scaled_delta)
		sync_flash_display()
		return
	set_meta("ghost_step_cooldown", maxf(0.0, float(get_meta("ghost_step_cooldown", 0.0)) - scaled_delta))
	original_last_received_time_sec += scaled_delta
	# FighterMain.renderAnimate: FUZHU_QU_ADD_PERFRAME=0.2 at 30 Hz.
	update_be_hit_gap(scaled_delta)
	update_original_guard_break_timer(scaled_delta)
	update_original_can_hurt_break_timer(scaled_delta)
	update_original_special_color(scaled_delta)
	var motion_first: bool = uses_native_timing(current_action)
	if not motion_first:
		update_animation(scaled_delta)
	if original_map_bounds_resolver.is_valid():
		original_map_bounds_resolver.call()
	if original_external_motion_tick != Engine.get_process_frames():
		update_physics(scaled_delta)
		update_horizontal_motion(scaled_delta)
	published_position = position
	if pending_air_bisha_stop:
		pending_air_bisha_stop = false
		velocity_y = 0.0
		flash_fall_speed = 0.0
	# FighterMain.render clamps before the following 30 Hz renderAnimate increment.
	energy = clampf(energy,0.0,energy_max)
	fzqi = clampf(fzqi,0.0,fzqi_max)
	if native_animation_tick:
		if fzqi < fzqi_max: fzqi += 0.2
		update_energy(1.0/ORIGINAL_FPS)
	if original_just_hurt_resume and native_animation_tick:
		original_just_hurt_resume = false
		is_allow_be_hit = true
	if motion_first:
		update_animation(scaled_delta)
	if native_animation_tick or original_root_animation_stepped:
		sample_original_body_frame()
	if original_timeline_control_tick_pending:
		original_timeline_control_tick_pending = false
		native_animation_tick = true
	if native_animation_tick:
		update_hurt_fly_state(1.0/ORIGINAL_FPS)
		update_hurt_timer(1.0/ORIGINAL_FPS)
		update_native_jump_animation()
		update_defense_hold(1.0/ORIGINAL_FPS)
		update_original_defense_animation()
		if current_action == "idle" and is_instance_valid(opponent):
			idle_turn_time += 1.0/ORIGINAL_FPS
			if idle_turn_time >= 6.0/ORIGINAL_FPS - 0.000001:
				set_facing(-1 if position.x > opponent.position.x else 1)
				idle_turn_time = 0.0
	apply_original_no_world_move_anchor()
	sync_flash_display()

# BaseGameSprite.render publishes the display coordinates before renderAnimate.
# A timeline teleport can therefore change collision coordinates while the
# previous display position remains visible until the next unpaused render.
func sync_flash_display() -> void:
	if uses_native_timing(current_action):
		visual_root.position = (published_position-position)/scale
	else:
		visual_root.position = Vector2.ZERO

func uses_native_timing(action: String) -> bool:
	# Timing belongs to the simulation, independent of the texture export format.
	return manifest.actions.has(action)

func displayed_fighter_position() -> Vector2:
	return position + visual_root.position*scale


func apply_original_special_color_offset(offset: Vector3, min_time: float = 0.40) -> void:
	# 对照原版 SpecialEffectView.setTarget：把 EffectVO.targetColorOffset 写到目标 FighterMain 的 ColorTransform。
	# 这里 offset 仍使用原版 0..255 的 red/green/blue offset。
	ensure_sprite()
	if original_special_color_material == null:
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
uniform vec3 color_offset = vec3(0.0, 0.0, 0.0);

void fragment() {
	vec4 tex = COLOR;
	if (tex.a > 0.0) {
		tex.rgb = clamp(tex.rgb + color_offset, vec3(0.0), vec3(1.0));
	}
	COLOR = tex;
}
"""
		original_special_color_material = ShaderMaterial.new()
		original_special_color_material.shader = shader

	if not original_special_color_active:
		original_special_color_previous_material = sprite.material

	original_special_color_active = true
	original_special_color_time_left = maxf(original_special_color_time_left, min_time)
	original_special_color_material.set_shader_parameter(
		"color_offset",
		Vector3(offset.x / 255.0, offset.y / 255.0, offset.z / 255.0)
	)
	sprite.material = original_special_color_material


func resume_original_special_color() -> void:
	if not original_special_color_active:
		return
	original_special_color_active = false
	original_special_color_time_left = 0.0
	if sprite != null:
		sprite.material = original_special_color_previous_material
	original_special_color_previous_material = null


func update_original_special_color(delta: float) -> void:
	if not original_special_color_active:
		return

	if original_special_color_time_left > 0.0:
		original_special_color_time_left -= delta
		if original_special_color_time_left > 0.0:
			return

	# Step61：一比一修复 P2 Num4 / 招1 命中 P1 后紫色 ColorTransform 永久残留。
	# 原版依据：SpecialEffectView.as::render()
	#   switch (_fighter.actionState) {
	#     HURT_DOWN / HURT_DOWN_TAN / NORMAL:
	#       gotoAndPlay("finish");
	#       _fighter.resumeColor();
	#       break;
	#     default:
	#       setPos(_fighter.x, _fighter.y);
	#   }
	# 也就是说，原版不是等角色动作名必须回到 idle/walk 才恢复颜色，
	# 而是目标脱离 HURT_ING / HURT_FLYING 后进入 NORMAL 或倒地态就恢复。
	# 当前 Godot 旧逻辑只允许 idle/walk/jump/fall 恢复，P2 打 P1 后 P1 可能停在 hurt/defend_recover 等动作名，
	# 导致 shader ColorTransform 一直不被清理。
	if is_original_special_effect_finish_state():
		resume_original_special_color()


func is_original_special_effect_finish_state() -> bool:
	# 原版 NORMAL 在 FighterActionState 中是“非受击流程”的广义状态，不能简单等价为 current_action == idle。
	# 当前复刻中只要普通受击硬直结束、击飞状态结束，就等价于可恢复 ColorTransform。
	if not in_hitstun and hurt_fly_state == 0:
		return true

	# 原版 HURT_DOWN / HURT_DOWN_TAN 也会立即恢复颜色；Godot 侧这些状态对应 knock_down/getup/land 一类动作。
	if current_action == "knock_down" or current_action == "getup" or current_action == "land":
		return true

	return false


func apply_original_no_world_move_anchor() -> void:
	if not original_no_world_move_anchor_active:
		return
	if in_air:
		original_no_world_move_anchor_active = false
		return
	# 只锁原版无根移动的地面技能/必杀 FighterMain 世界坐标；动作本身的帧动画仍正常播放。
	# Step126：Naruto 的 S+I / W+I / skill3 有原版 moveOnce / addAttacker / setTouchFloor，不能继续吃 Aizen 的锁坐标。
	var action_allows_anchor: bool = current_action == "win"
	if character_id == "aizen":
		action_allows_anchor = action_allows_anchor or current_action == "skill1" or current_action == "skill2" or current_action == "skill3" or current_action == "super_special" or current_action == "super"
	elif character_id == "naruto":
		action_allows_anchor = action_allows_anchor or current_action == "skill1" or current_action == "skill2"
	else:
		action_allows_anchor = action_allows_anchor or current_action == "skill1" or current_action == "skill2"
	if not action_allows_anchor:
		original_no_world_move_anchor_active = false
		return
	if current_action == "win" and original_round_end_winner_hold_lock:
		position = original_round_end_winner_hold_position
	else:
		position = original_no_world_move_anchor_pos
	velocity_x = 0.0
	damping_x = 0.0
	velocity_y = 0.0


func is_original_world_position_locked() -> bool:
	# Step71：回合结束展示状态也属于原版世界坐标锁定。
	# 否则 BattlePlaceholder 的身体分离逻辑会在 KO 输入锁结束后把胜者/败者推开，表现为 win 动作结束瞬移。
	if original_round_end_winner_hold_lock and current_action == "win":
		return true
	if original_round_end_dead_lock:
		return true
	return original_no_world_move_anchor_active


func update_animation(delta: float) -> void:
	if original_animation_stopped:
		return
	if current_action == "knock_fly" and hurt_fly_state == 1:
		return

	if not manifest.has("actions"):
		return

	if not manifest["actions"].has(current_action):
		return

	var action: Dictionary = manifest["actions"][current_action]
	var frames: Array = action.get("frames", [])

	if frames.is_empty():
		return

	# 受击硬直没结束时，普通“被打”动作停在最后一帧，避免提前回 idle。
	if in_hitstun and current_action == "hurt" and frame_index >= frames.size() - 1:
		return

	frame_timer += delta
	var frame_duration: float = 1.0 / fps

	while frame_timer + 0.00000001 >= frame_duration:
		frame_timer = maxf(0.0, frame_timer - frame_duration)
		original_root_animation_stepped = true
		if current_action == "defend_recover":
			original_defend_recover_ticks -= 1
			if original_defend_recover_ticks <= 0:
				return_to_neutral_from_timeline()
			return
		if current_action == "defend" and frame_index >= mini(3,frames.size()-1):
			return
		frame_index += 1

		# Step75/Step131：Aizen 仍按用户确认停在 win/0033；Naruto 不套 Aizen 截停，
		# 而是读取 naruto_game_manifest.json 的 win_stop_frame，播放完整 mc_0046 + mc_0047。
		if current_action == "win":
			var original_stop_frame: int = get_original_win_stop_frame(frames)
			if original_stop_frame >= 0 and frame_index >= original_stop_frame:
				frame_index = original_stop_frame
				update_frame()
				stop_original_animation()
				return

		if frame_index >= frames.size():
			if bool(action.get("loop",false)):
				frame_index = 0
				fired_event_keys.clear()
				update_frame()
				emit_events_for_current_frame()
				continue
			if jump_active and current_action in ["jump", "jump_mid", "fall"]:
				frame_index = frames.size() - 1
				return
			# These labels are contiguous on the original MovieClip; reaching the
			# next label is not an idle() call and must preserve velocity/gravity.
			if action.has("next_action") and has_original_action(str(action.next_action)):
				current_action = str(action.next_action)
				frame_index = 0
				fired_event_keys.clear()
				update_frame()
				emit_events_for_current_frame()
				return
			handle_action_finished()
			return

		update_frame()
		emit_events_for_current_frame()


func emit_events_for_current_frame() -> void:
	if not manifest.has("actions"):
		return

	if not manifest["actions"].has(current_action):
		return

	var action: Dictionary = manifest["actions"][current_action]
	var events: Array = action.get("events", [])

	for i in range(events.size()):
		var event_data: Dictionary = events[i]
		var relative_frame: int = int(event_data.get("relative_frame", -999))

		if relative_frame != frame_index:
			continue

		var key: String = current_action + ":" + str(frame_index) + ":" + str(i)

		if fired_event_keys.has(key):
			continue

		fired_event_keys[key] = true
		var emitting_action := current_action
		var emitting_frame := frame_index
		var previous_emitting := original_emitting_timeline_frame
		original_emitting_timeline_frame = true
		frame_event.emit(current_action, event_data)
		original_emitting_timeline_frame = previous_emitting
		if current_action != emitting_action or frame_index != emitting_frame:
			return
		for call_data: Dictionary in event_data.get("calls", []):
			var semantic: Dictionary = call_data.get("semantic", {})
			if semantic.get("type") == "loop_action" and semantic.get("target_label") == action.get("label") and frame_index > 0:
				frame_index = 0
				fired_event_keys.clear()
				update_frame()
				emit_events_for_current_frame()
				return


func return_to_neutral_from_timeline() -> void:
	# 对应原版 parent.$mc_ctrler.idle();
	# 注意：如果人在空中，原版 idle() 不会硬切站立，而是进入下落/跳跃状态。
	# Step77：Aizen 的“击飞_起/getup”时间轴在 relative_frame=11 调 idle();
	# 旧逻辑只切回 idle，但没有清掉 Godot 侧 in_hitstun，导致角色外观看似起身，
	# can_ground_action() 仍被 in_hitstun 阻塞，P2 表现为所有按键失灵。
	# 原版在倒地 _hurtDownFrame 结束后 goFrame("击飞_起", true)，随后 idle()/HURT_RESUME，控制恢复；
	# 因此 getup 的 idle 事件必须同时清理 hurt/knockdown 状态。
	# Step127：原版 FighterMC.renderHurtFly state4 在 _hurtDownFrame 结束后执行
	# goFrame("击飞_起", true)，不是直接播放“起身”。
	# 因此 knock_getup_part 与 getup 都属于恢复控制状态，idle() 事件必须清理 hitstun。
	var was_getup_recovery: bool = current_action == "getup" or current_action == "knock_getup_part"

	if was_getup_recovery and is_alive:
		_clear_hurt_state()
	else:
		action_locked = false

	apply_gravity_enabled = true
	clear_original_timeline_states()
	if in_air:
		# FighterMcCtrler.idle -> fall cancels horizontal skill momentum.
		velocity_x = 0.0
		play_action("fall")
		set_original_touch_floor_action("land")
	else:
		play_action("idle")


func handle_action_finished() -> void:
	var finished_action: String = current_action
	var action_data: Dictionary = manifest["actions"][finished_action]
	var next_air_action: String = action_data.get("next_air_action", "")
	if in_air and not in_hitstun and not next_air_action.is_empty() and has_original_action(next_air_action):
		play_action(next_air_action)
		return

	if in_hitstun and finished_action == "hurt":
		var action: Dictionary = manifest["actions"].get(current_action, {})
		var frames: Array = action.get("frames", [])
		frame_index = max(0, frames.size() - 1)
		frame_timer = 0.0
		update_frame()
		return

	action_locked = false
	apply_gravity_enabled = true
	action_finished.emit(finished_action)

	if finished_action == "jump_start":
		if in_air:
			play_action("jump")
		else:
			play_action("idle")
		return

	# 原版 Flash 从“砍4”会自然继续播放到后面的“砍4_QK”标签。
	# 当前 PNG manifest 是按标签切开的，所以这里显式补上连续播放。
	if finished_action == "atk4" and has_original_action("atk4_extra"):
		play_action("atk4_extra")
		return

	if finished_action == "jump_attack":
		if in_air:
			play_action("fall")
		else:
			play_action("idle")
		return

	if finished_action == "win":
		# Step75：正常情况下 update_animation() 会在 win/0033.png 提前 stop，不会走到这里；
		# 这里只保留兜底。
		_hold_current_frame()
		velocity_x = 0.0
		damping_x = 0.0
		velocity_y = 0.0
		original_no_world_move_anchor_active = true
		original_no_world_move_anchor_pos = original_round_end_winner_hold_position if original_round_end_winner_hold_lock else position
		original_round_end_winner_hold_lock = true
		original_round_end_winner_hold_position = original_no_world_move_anchor_pos
		action_locked = true
		original_animation_stopped = true
		if sprite != null:
			sprite.material = null
			sprite.modulate = Color.WHITE
			sprite.self_modulate = Color.WHITE
		return

	if finished_action == "knock_fly":
		# 击飞动画由 update_hurt_fly_state() 按原版 playHurtFly/renderHurtFly 状态机驱动。
		_hold_last_frame()
		return

	if finished_action == "knock_fall":
		_hold_last_frame()
		return

	if finished_action == "knock_bounce":
		_hold_last_frame()
		return

	if finished_action == "knock_down":
		# 原版倒地会保留一段 _hurtDownFrame 后才播放“击飞_起”。
		_hold_last_frame()
		return

	if finished_action == "knock_getup_part" or finished_action == "getup":
		_clear_hurt_state()
		play_action("idle")
		return

	if finished_action == "land":
		play_action("idle")
		return

	if in_air:
		if velocity_y < 0:
			play_action("jump")
		else:
			play_action("fall")
	else:
		play_action("idle")


# FighterMain.jump, BaseGameSprite.renderVelocity/applayG. Upward damping
# and downward gravity are separate in Flash. Simulate the 60 Hz render ticks.
func update_normal_jump(delta: float) -> void:
	jump_tick_remainder += delta * ORIGINAL_GAME_RENDER_FPS
	while jump_active and jump_tick_remainder >= 1.0:
		jump_tick_remainder -= 1.0
		if in_air:
			if velocity_y < 0.0:
				position.y += velocity_y / ORIGINAL_GAME_RENDER_FPS
				velocity_y = minf(0.0, velocity_y + 0.5 * ORIGINAL_FPS)
			else:
				jump_fall_speed = minf(12.0, jump_fall_speed + 0.6)
				position.y += jump_fall_speed * 0.5
		if in_air and velocity_y >= 0.0 and position.y >= ground_y:
			break


func update_native_jump_animation() -> void:
	if not jump_active: return
	if jump_delay_ticks > 0:
		jump_delay_ticks -= 1
		if jump_delay_ticks == 0:
			original_jump_times_left -= 1
			in_air = true
			jump_fall_speed = 0.0
			flash_fall_speed = 0.0
			velocity_x = 0.0
			damping_x = 0.0
			velocity_y = -jump_power * ORIGINAL_FPS
			play_action("jump")
		return
	if current_action == "jump" and velocity_y > -jump_power*ORIGINAL_FPS*0.35:
		play_action("jump_mid")


var original_map_bounds_resolver: Callable
var stage_platforms: Array[Rect2] = []
var stage_geometry_configured := false
var original_floor_contact := -1
var stage_bottom_y: float
var flash_fall_speed := 4.0
var flash_vertical_damping := 0.0

func configure_stage_geometry(bottom: float, platforms: Array[Rect2]) -> void:
	stage_bottom_y = bottom
	ground_y = bottom
	stage_platforms = platforms.duplicate()
	stage_geometry_configured = true
	original_floor_contact = -1

func get_stage_platforms() -> Array[Rect2]:
	return stage_platforms

func platform_contains(floor: Rect2, point: Vector2) -> bool:
	return point.x > floor.position.x and point.x < floor.end.x and absf(point.y-floor.position.y)<5.0

func find_stage_platform(point: Vector2) -> int:
	var floors := get_stage_platforms()
	for i in floors.size():
		if platform_contains(floors[i],point): return i
	return -1

func find_original_floor_contact() -> int:
	var floors := get_stage_platforms()
	if original_floor_contact >= 0 and original_floor_contact < floors.size():
		if platform_contains(floors[original_floor_contact],position): return original_floor_contact
		original_floor_contact = -1
		return -1
	original_floor_contact = find_stage_platform(position)
	return original_floor_contact

func start_platform_drop() -> bool:
	if in_air or in_hitstun or original_defense_hitting or ground_y >= stage_bottom_y - 0.001:
		return false
	if current_action not in ["idle","walk","defend"]: return false
	clear_original_timeline_states()
	original_jump_times_left = 0
	original_air_hit_times_left = 0
	original_defense_hitting = false
	defense_hit_timer = 0.0
	play_action("fall")
	original_air_move_enabled = false
	velocity_y = 5.0 * ORIGINAL_FPS
	damping_x = 0.0
	flash_vertical_damping = 1.0 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
	position.y += 1.0
	in_air = true
	set_original_touch_floor_action("land")
	return true

func update_physics(delta: float) -> void:
	if original_move_target_bound:
		velocity_y = 0.0
		return
	var native_motion := not jump_active and not pending_air_bisha_stop
	if native_motion:
		update_native_physics(delta)
		return
	var platform_index := find_stage_platform(Vector2(position.x,ground_y))
	var platform_y := ground_y
	var over_platform := platform_index >= 0
	if ground_y < stage_bottom_y and (not over_platform or position.y > platform_y + 5.0 or velocity_y > 2.5 * ORIGINAL_FPS):
		ground_y = stage_bottom_y
		in_air = true

	if jump_active:
		update_normal_jump(delta)
		if not in_air or velocity_y < 0.0:
			return
	else:
		if not in_air:
			flash_fall_speed = 4.0
			return
		var flash_motion := (character_id == "sasuke" or hurt_fly_state != 0 or not apply_gravity_enabled or current_action in ["fall","hurt","knock_fly","super_special","super_special_hit","super_special_l","super_air"]) and not pending_air_bisha_stop
		if flash_motion:
			position.y += velocity_y * delta
			if velocity_y < 0.0 or not apply_gravity_enabled:
				flash_fall_speed = 0.0
			else:
				flash_fall_speed = minf(12.0,flash_fall_speed+36.0*delta)
				position.y += flash_fall_speed * ORIGINAL_FPS * delta
			# GameMainLogicCtrler applies gravity before BaseGameSprite.renderVelocity.
			velocity_y = move_toward(velocity_y,0.0,flash_vertical_damping*delta)
		else:
			position.y += velocity_y * delta
			if apply_gravity_enabled:
				velocity_y += gravity * delta
		if velocity_y >= 0 and current_action == "jump":
			play_action("fall")

	platform_index = find_stage_platform(position)
	over_platform = platform_index >= 0
	if over_platform: platform_y = get_stage_platforms()[platform_index].position.y
	if over_platform and velocity_y>=0.0 and velocity_y<2.5*ORIGINAL_FPS:
		ground_y = platform_y
		position.y = platform_y
	if position.y >= ground_y:
		position.y = ground_y
		velocity_y = 0.0
		in_air = false
		original_jump_times_left = original_jump_times_max
		original_air_hit_times_left = original_air_hit_times_max

		if hurt_fly_state == 1:
			# 原版 renderHurtFly state1 要等 _hurtFlyFrame 倒计时结束后才进入“击飞_落”。
			# 这里只把 in_air 置回地面，实际切阶段在 update_hurt_fly_state() 中按 15 帧窗口处理。
			return
		elif hurt_fly_state == 3:
			# 原版 state3：弹起后再次落地进入“击飞_倒”。
			_start_hurt_down_stage(15, 1)
		elif original_touch_floor_action != "" and not in_hitstun:
			var target_action: String = original_touch_floor_action
			clear_original_touch_floor_action()
			if has_original_action(target_action):
				# FighterMcCtrler.touchFloor -> doAction clears velocity.
				velocity_x = 0.0
				velocity_y = 0.0
				play_action(target_action)
				return
		elif current_action in ["jump","jump_mid","fall","jump_attack","air_skill","super_air"] and not in_hitstun:
			play_action("land")


func update_native_physics(delta: float) -> void:
	# GameLogic.isInAir precedes applayG and renderVelocity. A stage contact
	# is sampled from the pre-movement position; never snap an ascending fighter.
	ground_y = stage_bottom_y
	if velocity_y < 0.0:
		in_air = true
	elif position.y > stage_bottom_y - 12.0:
		position.y = stage_bottom_y
		in_air = false
	else:
		var contact := find_original_floor_contact() if velocity_y < 2.5*ORIGINAL_FPS else -1
		in_air = contact < 0
		if contact >= 0:
			ground_y = get_stage_platforms()[contact].position.y
			position.y = ground_y
	if in_air:
		if velocity_y < 0.0 or not apply_gravity_enabled:
			flash_fall_speed = 0.0
		else:
			flash_fall_speed = minf(12.0,flash_fall_speed+36.0*delta)
			position.y += flash_fall_speed * ORIGINAL_FPS * delta
	else:
		flash_fall_speed = 4.0
	position.y += velocity_y * delta
	velocity_y = move_toward(velocity_y,0.0,flash_vertical_damping*delta)
	if not in_air:
		original_jump_times_left = original_jump_times_max
		original_air_hit_times_left = original_air_hit_times_max
		if original_touch_floor_action != "" and not in_hitstun:
			var action := original_touch_floor_action
			clear_original_touch_floor_action()
			if has_original_action(action):
				# touchFloor follows both axes of renderVelocity.
				update_horizontal_motion(delta)
				velocity_x = 0.0
				velocity_y = 0.0
				play_action(action)
		elif current_action in ["jump","jump_mid","fall","jump_attack","air_skill","super_air"] and not in_hitstun:
			play_action("land")


func update_hurt_timer(delta: float) -> void:
	if not in_hitstun:
		return

	if hurt_timer > 0.000001:
		hurt_timer -= delta
		return

	# hurtType=0 的普通硬直结束后恢复；击飞流程由 update_hurt_fly_state() 处理。
	# Step68：若这次普通硬直已经把 HP 打到 0，原版 renderHurtAnimate 不会恢复 idle，
	# 而是：空中 -> hurtFly(vec.x, vec.y)；地面 -> playHurtDown()，最终停在 DEAD/击飞_倒。
	if current_action == "hurt" and hurt_fly_state == 0:
		if original_round_end_dead_lock or not is_alive:
			if in_air:
				_continue_original_dead_hurt_fly_from_current_velocity()
			else:
				_start_original_dead_hurt_down_tan()
			play_original_hurt_voice()
			return
		_clear_hurt_state()
		original_just_hurt_resume = true
		is_allow_be_hit = false
		if in_air:
			play_action("fall")
		else:
			play_action("idle")


func update_be_hit_gap(delta: float) -> void:
	if be_hit_gap_timer <= 0.0:
		return
	be_hit_gap_timer -= delta
	if be_hit_gap_timer <= 0.000001:
		be_hit_gap_timer = 0.0
		is_allow_be_hit = true


func update_original_guard_break_timer(delta: float) -> void:
	if original_guard_break_timer <= 0.0:
		return
	original_guard_break_timer = maxf(0.0, original_guard_break_timer - delta)


func update_original_can_hurt_break_timer(delta: float) -> void:
	if original_can_hurt_break_timer <= 0.0:
		return
	original_can_hurt_break_timer = maxf(0.0, original_can_hurt_break_timer - delta)


func _set_be_hit_gap(frames: int) -> void:
	is_allow_be_hit = false
	be_hit_gap_timer = float(frames) / ORIGINAL_FPS


func _hold_last_frame() -> void:
	if not manifest.has("actions") or not manifest["actions"].has(current_action):
		return
	var action: Dictionary = manifest["actions"].get(current_action, {})
	var frames: Array = action.get("frames", [])
	if frames.is_empty():
		return
	frame_index = max(0, frames.size() - 1)
	frame_timer = 0.0
	update_frame()


func _hold_current_frame() -> void:
	if not manifest.has("actions") or not manifest["actions"].has(current_action):
		return
	var action: Dictionary = manifest["actions"].get(current_action, {})
	var frames: Array = action.get("frames", [])
	if frames.is_empty():
		return
	frame_index = clampi(frame_index, 0, max(0, frames.size() - 1))
	frame_timer = 0.0
	update_frame()


func play_original_hit_floor_effect(kind: int) -> void:
	# 原版 EffectModel.as: hitFloor(0/1/2) -> snd_hitfloor_low / snd_hitfloor / snd_hitfloor_heavy。
	# playHurtDown() 初始倒地使用 hitFloor(1)。kind < 0 用于避免重复播放。
	if kind < 0:
		return
	var sound_id: String = "snd_hitfloor"
	if kind == 0:
		sound_id = "snd_hitfloor_low"
	elif kind == 2:
		sound_id = "snd_hitfloor_heavy"
	if AudioManager != null and AudioManager.has_method("play_effect_sfx"):
		AudioManager.call("play_effect_sfx", sound_id, -2.0)


func _clear_hurt_state() -> void:
	original_just_hurt_resume = false
	in_hitstun = false
	action_locked = false
	hurt_timer = 0.0
	hurt_fly_state = 0
	hurt_fly_delay_timer = 0.0
	hurt_fly_min_timer = 0.0
	hurt_fall_timer = 0.0
	hurt_down_timer = 0.0
	is_allow_be_hit = true
	be_hit_gap_timer = 0.0
	velocity_x = 0.0
	damping_x = 0.0
	if is_alive:
		original_round_end_dead_lock = false
		original_round_end_dead_announced = false
	if not in_air:
		velocity_y = 0.0


func cache_original_received_hit(hit_vo: Dictionary, attacker_facing: int, adjusted_hitx: float, adjusted_hity: float, hurt_type: int) -> void:
	# 原版 FighterMcCtrler.doHurt() 已经把 hitx 乘以方向、并按地面/空中修正 hity 后，才 setVelocity / playHurtFly。
	# 因此 KO 兜底时必须使用“目标实际收到的最后一击修正值”，不能只用攻击者侧 hit_id 重新查原始 HitVO。
	original_last_received_hit_vo = hit_vo.duplicate(true)
	original_last_received_hit_vo["_adjusted_hitx"] = adjusted_hitx
	original_last_received_hit_vo["_adjusted_hity"] = adjusted_hity
	original_last_received_hit_vo["_attacker_facing"] = attacker_facing
	original_last_received_hit_vo["_hurt_type"] = hurt_type
	original_last_received_hit_vo["_action_before_hit"] = current_action
	original_last_received_attacker_facing = attacker_facing
	original_last_received_adjusted_hitx = adjusted_hitx
	original_last_received_adjusted_hity = adjusted_hity
	original_last_received_hurt_type = hurt_type
	original_last_received_action_before_hit = current_action
	original_last_received_time_sec = 0.0


func _get_original_round_end_effective_hit(last_hit_vo: Dictionary, attacker_facing: int) -> Dictionary:
	var effective: Dictionary = {}
	# 优先使用本角色最近实际收到的 HitVO；它保留了 doHurt 内 hity 修正后的值。
	if not original_last_received_hit_vo.is_empty():
		effective = original_last_received_hit_vo.duplicate(true)
	elif not last_hit_vo.is_empty():
		effective = last_hit_vo.duplicate(true)

	if effective.is_empty():
		return effective

	if not effective.has("_attacker_facing"):
		effective["_attacker_facing"] = attacker_facing
	if not effective.has("_hurt_type"):
		effective["_hurt_type"] = int(effective.get("hurtType", 0))
	if not effective.has("_adjusted_hitx"):
		effective["_adjusted_hitx"] = float(effective.get("hitx", 0.0)) * float(attacker_facing)
	if not effective.has("_adjusted_hity"):
		var raw_hity: float = float(effective.get("hity", 0.0))
		# 复刻 FighterMcCtrler.doHurt 的 hity 修正：地面 hity<0 再 -6；空中 hity<=0 再 -3。
		if in_air:
			if raw_hity <= 0.0:
				raw_hity -= 3.0
		elif raw_hity < 0.0:
			raw_hity -= 6.0
		effective["_adjusted_hity"] = raw_hity
	return effective


var original_voice_player: AudioStreamPlayer

func play_original_hurt_voice() -> void:
	var paths := {
		"aizen":"aizen/swf_sound_1.mp3",
		"naruto":"naruto/swf_sound_3.mp3",
		"naruto_onetail":"naruto/swf_sound_3.mp3",
		"sasuke":"sasuke/swf_sound_2.mp3",
		"sasuke_juin":"sasuke/swf_sound_2.mp3"
	}
	if not paths.has(character_id): return
	if is_instance_valid(original_voice_player) and original_voice_player.playing: return
	if not is_instance_valid(original_voice_player):
		original_voice_player = AudioStreamPlayer.new()
		add_child(original_voice_player)
		original_voice_player.bus = "SFX" if AudioServer.get_bus_index("SFX")>=0 else "Master"
		original_voice_player.volume_db = -2.0
	# FighterVoiceCtrler rejects a new voice while the previous channel is active.
	original_voice_player.stream = load("res://assets/sfx/" + str(paths[character_id]))
	original_voice_player.play()

func _start_original_hurt_fly(hitx: float, hity: float, show_be_hit: bool = true) -> void:
	if original_emitting_timeline_frame:
		# FighterMC.nextFrame executes the script before renderHurtFly in the
		# same renderAnimate call. Continue the controller on that clip clock.
		movieclip_phase = frame_timer
		original_timeline_control_tick_pending = true
	# 对照 FighterMC.playHurtFly(hitx, hity, showBeHit=true)：
	# 先显示“被打”；goFrameDelay.delay=1 在两次动画检查后进入“击飞”。
	if hitx != 0.0:
		set_facing(-1 if hitx > 0.0 else 1)

	# Step85：进入击飞时必须清理普通 hurt 硬直残留，避免 update_hurt_timer 在下一帧把 hurtType=1 又切回 idle。
	hurt_timer = 0.0
	original_animation_stopped = false
	defense_hit_timer = 0.0
	original_guard_break_timer = 0.0

	hurt_fly_state = 1
	hurt_fly_delay_timer = 2.0 / ORIGINAL_FPS if show_be_hit else 0.0
	# 原版 FighterMC.playHurtFly: hity > 5 时 _hurtFlyFrame=0，否则 _hurtFlyFrame=15。
	# 这 15 帧会让横向击飞先滑出一段距离，再进入“击飞_落/弹/倒”。
	hurt_fly_min_timer = 0.0 if hity > 5.0 else 15.0 / ORIGINAL_FPS
	hurt_fall_timer = 0.0
	hurt_down_timer = 0.0
	hurt_y_min = position.y
	hurt_fly_hitx = hitx
	hurt_fly_hity = hity
	hurt_is_heavy_down_attack = hity > 5.0
	flash_vertical_damping = 0.5 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS

	velocity_x = hitx * HIT_SPEED_SCALE
	velocity_y = hity * HIT_SPEED_SCALE
	damping_x = 0.0
	in_air = true
	in_hitstun = true
	action_locked = true
	apply_gravity_enabled = true
	play_action("hurt" if show_be_hit else "knock_fly")


func force_original_hurttype1_knock_fly_if_needed(hit_vo: Dictionary, attacker_facing: int) -> void:
	# BattlePlaceholder 的安全兜底：如果 apply_original_hit 已返回 knock_fly，
	# 但由于动作/状态残留没有真正进入 hurt_fly_state，则在不重复扣血的前提下补进原版 playHurtFly。
	if int(hit_vo.get("hurtType", 0)) != 1:
		return
	if not is_alive:
		return
	if hurt_fly_state != 0:
		return
	if current_action == "knock_fly" or current_action == "knock_fall" or current_action == "knock_bounce" or current_action == "knock_down":
		return

	var hitx: float = float(hit_vo.get("hitx", 0.0)) * float(attacker_facing)
	var hity: float = float(hit_vo.get("hity", 0.0))
	if in_air:
		if hity <= 0.0:
			hity -= 3.0
	elif hity < 0.0:
		hity -= 6.0
	if absf(hity) < 0.1:
		hity = -6.0
	cache_original_received_hit(hit_vo, attacker_facing, hitx, hity, 1)
	_start_original_hurt_fly(hitx, hity)
	mark_original_hit_result("knock_fly", 0.0)
	print("Step87：安全兜底强制进入 playHurtFly，HitVO=", str(hit_vo.get("id", "")), " hitx=", hitx, " hity=", hity)


func _continue_original_dead_hurt_fly_from_current_velocity() -> void:
	# 原版 FighterMcCtrler.renderHurtAnimate：若非存活且仍在空中，取当前 vec2 调 hurtFly(vec.x, vec.y)。
	# 这里把 Godot px/s 速度还原成原版近似 hitx/hity，再直接进入 knock_fly，不再重复播放“被打”起手。
	var hitx: float = velocity_x / HIT_SPEED_SCALE
	var hity: float = velocity_y / HIT_SPEED_SCALE
	if absf(hitx) < 0.1:
		hitx = 7.0 * float(original_round_end_attacker_facing)
	if absf(hity) < 0.1:
		hity = -6.0
	if hitx != 0.0:
		set_facing(-1 if hitx > 0.0 else 1)
	hurt_fly_state = 1
	hurt_fly_delay_timer = 0.0
	hurt_fly_min_timer = 0.0 if hity > 5.0 else 15.0 / ORIGINAL_FPS
	hurt_fall_timer = 0.0
	hurt_down_timer = 0.0
	hurt_y_min = position.y
	hurt_fly_hitx = hitx
	hurt_fly_hity = hity
	hurt_is_heavy_down_attack = hity > 5.0
	velocity_x = hitx * HIT_SPEED_SCALE
	velocity_y = hity * HIT_SPEED_SCALE
	damping_x = 0.0
	in_air = true
	in_hitstun = true
	action_locked = true
	apply_gravity_enabled = true
	play_action("knock_fly")


func _start_original_dead_hurt_down_tan() -> void:
	# 原版 FighterMC.playHurtDown：先 goFrame(击飞_弹)，2 帧后 playHurtDown2 -> 击飞_倒。
	# KO 时保持 original_round_end_dead_lock，进入倒地后不会起身，等同 DEAD。
	hurt_fly_state = 5
	hurt_fly_min_timer = 0.0
	hurt_fall_timer = 2.0 / ORIGINAL_FPS
	hurt_down_timer = 0.0
	in_air = false
	position.y = ground_y
	velocity_y = 0.0
	in_hitstun = true
	action_locked = true
	apply_gravity_enabled = true
	damping_x = 2.0 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
	play_original_hit_floor_effect(1)
	play_action("knock_bounce")


func _start_hurt_fall_stage() -> void:
	# 原版 state2 先 goFrame("击飞_落")，至少渲染 2 帧再弹起/倒地。
	hurt_fly_state = 2
	hurt_fly_min_timer = 0.0
	hurt_fall_timer = 2.0 / ORIGINAL_FPS
	in_hitstun = true
	action_locked = true
	play_action("knock_fall")


func _start_hurt_bounce_stage() -> void:
	# 原版非重下砸：goFrame("击飞_弹") 后按高度差给一个反弹速度。
	var y_diff: float = maxf(0.0, ground_y - hurt_y_min)
	var bounce_v: float = clampf(y_diff / 25.0, 3.0, 8.0)
	hurt_fly_state = 3
	hurt_fly_min_timer = 0.0
	in_air = true
	velocity_y = -bounce_v * HIT_SPEED_SCALE
	# FighterMC.renderHurtFly state 2 does not change horizontal damping.
	# The landing in state 3 sets damping only after the rebound completes.
	play_original_hit_floor_effect(0)
	play_action("knock_bounce")


func _start_hurt_down_stage(frames: int, floor_kind: int = 1) -> void:
	# 原版 playHurtDown2 / renderHurtFly state4：goFrame("击飞_倒")。
	# 若角色已死亡，renderHurtFly state4 会直接进入 DEAD 并停在倒地，不会再“击飞_起”。
	hurt_fly_state = 4
	hurt_fly_min_timer = 0.0
	hurt_down_timer = 9999.0 if original_round_end_dead_lock or not is_alive else float(frames) / ORIGINAL_FPS
	in_air = false
	flash_vertical_damping = 0.0
	damping_x = (4.0 if hurt_is_heavy_down_attack else 2.0) * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
	play_original_hit_floor_effect(floor_kind)
	play_action("knock_down")
	if original_round_end_dead_lock or not is_alive:
		action_locked = true
		is_allow_be_hit = false


func update_hurt_fly_state(delta: float) -> void:
	if hurt_fly_state == 0:
		return

	if hurt_fly_state == 1:
		if hurt_fly_delay_timer > 0.0:
			hurt_fly_delay_timer -= delta
			if hurt_fly_delay_timer <= 0.0 and current_action == "hurt":
				play_action("knock_fly")
		if hurt_fly_min_timer > 0.0:
			hurt_fly_min_timer = maxf(0.0, hurt_fly_min_timer - delta)
		if hurt_y_min > position.y:
			hurt_y_min = position.y
		if not in_air and hurt_fly_min_timer <= 0.000001:
			_start_hurt_fall_stage()
		return

	if hurt_fly_state == 2:
		hurt_fall_timer -= delta
		if hurt_fall_timer > 0.000001:
			return
		if hurt_is_heavy_down_attack:
			_start_hurt_down_stage(30, 2)
		else:
			_start_hurt_bounce_stage()
		return

	if hurt_fly_state == 3:
		if not in_air:
			_start_hurt_down_stage(15,1)
		return

	if hurt_fly_state == 5:
		# 原版 playHurtDown 的 2 帧“击飞_弹”过渡。
		hurt_fall_timer -= delta
		if hurt_fall_timer <= 0.0:
			_start_hurt_down_stage(30, -1)
		return

	if hurt_fly_state == 4:
		# 原版 FighterMC.renderHurtFly state4：如果 !_fighter.isAlive，立刻进入 DEAD 并停在倒地帧。
		if original_round_end_dead_lock or not is_alive:
			hurt_fly_state = 0
			hurt_down_timer = 9999.0
			in_hitstun = false
			action_locked = true
			is_allow_be_hit = false
			be_hit_gap_timer = 9999.0
			if current_action != "knock_down":
				play_action("knock_down")
				action_locked = true
			if not original_round_end_dead_announced:
				original_round_end_dead_announced = true
				print("原版 KO DEAD：败者停在击飞_倒，不进入起身。")
			return
		hurt_down_timer -= delta
		if hurt_down_timer <= 0.000001:
			# 原版 FighterMC.as: renderHurtFly state4 -> goFrame("击飞_起", true)。
			# “起身”只用于 doHurtDownJump() 的耗能倒地受身，不是普通击飞倒地后的恢复。
			hurt_fly_state = 0
			if has_original_action("knock_getup_part"):
				play_action("knock_getup_part")
			else:
				play_action("getup")
		return


func update_horizontal_motion(delta: float) -> void:
	# BaseGameSprite.velocity2 is independent of an action's normal velocity.
	if original_wall_velocity != 0.0 and not original_round_end_winner_hold_lock and not original_round_end_dead_lock:
		var shift := original_wall_velocity * delta
		position.x += shift
		if original_no_world_move_anchor_active: original_no_world_move_anchor_pos.x += shift
		original_wall_velocity = move_toward(original_wall_velocity,0.0,0.9*ORIGINAL_FPS*ORIGINAL_GAME_RENDER_FPS*delta)

	if original_round_end_winner_hold_lock and current_action == "win":
		position = original_round_end_winner_hold_position
		velocity_x = 0.0
		damping_x = 0.0
		return
	if abs(velocity_x) <= 0.1:
		velocity_x = 0.0
		return

	position.x += velocity_x * delta
	if damping_x > 0.0:
		velocity_x = move_toward(velocity_x, 0.0, damping_x * delta)


func update_energy(delta: float) -> void:
	# 原版按帧恢复 energy。这里用 30 FPS 等价换算成 delta，便于 Godot 独立帧率运行。
	if energy_add_gap > 0.000001:
		energy_add_gap = maxf(0.0, energy_add_gap - delta)
		return

	if energy >= energy_max:
		return

	var add_per_frame: float = ENERGY_ADD_NORMAL_PER_FRAME
	if energy_overload:
		add_per_frame = ENERGY_ADD_OVERLOAD_PER_FRAME
	elif current_action in ["defend","defend_recover"]:
		add_per_frame = ENERGY_ADD_DEFENSE_PER_FRAME
	elif is_attacking_action():
		add_per_frame = ENERGY_ADD_ATTACKING_PER_FRAME

	energy += add_per_frame * ORIGINAL_FPS * delta
	if energy_overload and energy > 30.0:
		energy_overload = false



func is_attacking_action() -> bool:
	return (
		current_action.begins_with("atk")
		or current_action.begins_with("skill")
		or current_action.begins_with("attack_skill")
		or current_action.begins_with("super")
		or current_action == "jump_attack"
		or current_action.begins_with("air_skill")
	)


func add_qi(value: float) -> void:
	if value <= 0.0:
		return
	qi = minf(qi_max, qi + value)


func has_qi(value: float) -> bool:
	return qi >= value


func use_qi(value: float) -> bool:
	if value <= 0.0:
		return true
	if qi < value:
		return false
	qi = maxf(0.0, qi - value)
	return true


func has_energy(value: float, allow_overflow: bool = false) -> bool:
	if energy >= value:
		return true
	if allow_overflow and not energy_overload:
		return true
	return false


func use_energy(value: float) -> void:
	energy -= value
	# 原版：_energyAddGap = USE_ENERGY_CD * FPS_ANIMATE；这里用秒计时，所以直接保存 0.8s。
	energy_add_gap = USE_ENERGY_CD
	if energy < 0.0:
		energy = 0.0
		energy_overload = true


func is_defending() -> bool:
	return current_action == "defend" or original_defense_hitting


func is_can_hurt_break() -> bool:
	# 原版 canHurtBreak 只在受击/击飞可中断窗口且辅助气满时成立；当前项目仍忽略 O 键，只供 HUD/SP 状态读取。
	if not is_alive:
		return false
	if fzqi < fzqi_max:
		return false
	if original_move_target_bound or original_caught_by_throw:
		return false
	return in_hitstun or hurt_fly_state != 0 or original_can_hurt_break_timer > 0.0


func update_defense_hold(delta: float) -> void:
	if not original_defense_hitting: return
	if defense_hit_timer > 0.000001:
		defense_hit_timer = maxf(0.0, defense_hit_timer - delta)
	elif absf(velocity_x) < 0.000001:
		original_defense_hitting = false


func update_original_defense_animation() -> void:
	if current_action != "defend" or original_defense_hitting: return
	var previous_delay := original_defense_frame_delay
	original_defense_frame_delay -= 1
	if previous_delay > 0: return
	if original_defense_input_held: return
	if original_defense_frame_delay > -5: return
	play_action("defend_recover")


func unlock_original_action() -> void:
	action_locked = false


func set_apply_gravity_enabled(enabled: bool) -> void:
	apply_gravity_enabled = enabled
	if not enabled:
		velocity_y = 0.0


func set_original_time_scale(value: float) -> void:
	original_time_scale = clampf(value, 0.01, 4.0)


func set_cross_enabled(enabled: bool) -> void:
	is_cross = enabled


func set_air_move_enabled(enabled: bool) -> void:
	original_air_move_enabled = enabled


func stop_original_animation() -> void:
	# MovieClip.stop()：停在当前帧，不继续 advance frame。
	original_animation_stopped = true
	action_locked = true
	if current_action == "win":
		# Step75/Step131：Aizen 停在 win/0033；Naruto 停在展开后的 win_stop_frame。
		# 停住后不切 idle，也不再由物理/碰撞推动。
		_hold_current_frame()
		velocity_x = 0.0
		damping_x = 0.0
		velocity_y = 0.0
		original_round_end_winner_hold_lock = true
		original_round_end_winner_hold_position = position
		original_no_world_move_anchor_active = true
		original_no_world_move_anchor_pos = position
		if sprite != null:
			sprite.material = null
			sprite.modulate = Color.WHITE
			sprite.self_modulate = Color.WHITE


func play_original_round_end_loser_down(attacker_facing: int = 1, last_hit_vo: Dictionary = {}) -> void:
	# 对照原版：FighterMain.die() 只把 isAlive=false；若当前处于受击/击飞流程，
	# FighterMC.renderHurtFly 会继续让角色飞出、落地、弹起/倒地；到 state4 时因 !isAlive 进入 DEAD 并停在倒地。
	# Step71：KO 兜底优先使用“本角色最后实际收到的 HitVO 缓存”，确保 hurtType=1 的最后一击不会被误判成普通倒地。
	hp = 0.0
	is_alive = false
	original_round_end_dead_lock = true
	original_round_end_attacker_facing = attacker_facing
	original_round_end_dead_announced = false
	is_allow_be_hit = false
	be_hit_gap_timer = 9999.0
	defense_hit_timer = 0.0
	original_guard_break_timer = 0.0
	original_can_hurt_break_timer = 0.0
	set_steel_body(false)
	clear_original_timeline_states()
	resume_original_special_color()
	if sprite != null:
		sprite.material = null
		sprite.modulate = Color.WHITE
		sprite.self_modulate = Color.WHITE

	var effective_last_hit_vo: Dictionary = _get_original_round_end_effective_hit(last_hit_vo, attacker_facing)
	var effective_attacker_facing: int = int(effective_last_hit_vo.get("_attacker_facing", attacker_facing)) if not effective_last_hit_vo.is_empty() else attacker_facing
	original_round_end_attacker_facing = effective_attacker_facing
	var effective_hurt_type: int = int(effective_last_hit_vo.get("_hurt_type", effective_last_hit_vo.get("hurtType", 0))) if not effective_last_hit_vo.is_empty() else 0
	var effective_hitx: float = float(effective_last_hit_vo.get("_adjusted_hitx", 0.0)) if not effective_last_hit_vo.is_empty() else 0.0
	var effective_hity: float = float(effective_last_hit_vo.get("_adjusted_hity", 0.0)) if not effective_last_hit_vo.is_empty() else 0.0

	# 如果 KO 命中已经让角色进入击飞/空中流程，继续保留该速度和状态，等落地后自然进入 knock_down/DEAD。
	# 这对应 FighterMC.renderHurtFly state1->2->3->4，而不是直接 playHurtDown。
	if hurt_fly_state != 0 or in_air or current_action in ["knock_fly", "knock_fall", "knock_bounce"]:
		in_hitstun = true
		action_locked = true
		apply_gravity_enabled = true
		print("原版 KO：保留当前击飞/空中流程，败者落地后进入 DEAD。 action=", current_action, " vx=", velocity_x, " vy=", velocity_y)
		return

	# 如果最后一击按原版是 hurtType=1，必须补回 playHurtFly(hitx,hity)。
	# 当前项目之前可能因为 KO 检测晚一帧、active attacker 被清理、或只从攻击者侧 last_hit_id 反查 HitVO，丢失这个分支，表现为败者原地倒地。
	if not effective_last_hit_vo.is_empty() and effective_hurt_type == 1:
		if absf(effective_hitx) < 0.1:
			effective_hitx = 7.0 * float(effective_attacker_facing)
		if absf(effective_hity) < 0.1:
			effective_hity = -6.0
		_start_original_hurt_fly(effective_hitx, effective_hity)
		original_round_end_dead_lock = true
		is_alive = false
		is_allow_be_hit = false
		be_hit_gap_timer = 9999.0
		print("原版 KO：最后一击 hurtType=1，强制保留 playHurtFly。 hitx=", effective_hitx, " hity=", effective_hity, " hit=", str(effective_last_hit_vo.get("id", "")))
		return

	# 如果 KO 命中是 hurtType=0 的普通受击，原版 doHurtAnimate 会先停留 hurtHoldFrame，
	# 等 renderHurtAnimate 发现 !isAlive 后再 playHurtDown，而不是恢复 idle。
	if in_hitstun and current_action == "hurt":
		if absf(velocity_x) < 0.1 and absf(effective_hitx) > 0.0:
			velocity_x = effective_hitx * HIT_SPEED_SCALE
			damping_x = absf(effective_hitx) * HIT_SPEED_SCALE * 3.0 + 180.0
		action_locked = true
		apply_gravity_enabled = true
		print("原版 KO：保留普通受击硬直，hurtHold 结束后 playHurtDown -> DEAD。 vx=", velocity_x, " vy=", velocity_y)
		return

	# 异常兜底：如果 Godot 侧进入 KO 时已不是受击状态，对齐 FighterMain.die()。
	# 原版 FighterMain.die(): 若不在 hurting/dead，就 playHurtDown()。
	_start_original_dead_hurt_down_tan()
	is_alive = false
	original_round_end_dead_lock = true
	is_allow_be_hit = false
	be_hit_gap_timer = 9999.0
	action_locked = true
	print("原版 KO fallback：非受击状态按 FighterMain.die() -> playHurtDown。")

func is_original_round_end_dead_down() -> bool:
	return original_round_end_dead_lock and current_action == "knock_down" and not in_air


func stop_original_motion() -> void:
	set_original_velocity(0.0, 0.0)


func set_original_velocity(vx: float, vy: float) -> void:
	flash_vertical_damping = 0.0
	if in_air and vx != 0.0:
		original_air_move_enabled = false
	velocity_x = vx
	velocity_y = vy
	damping_x = 0.0
	if vy < 0.0 or position.y < ground_y - 0.5:
		in_air = true


func set_original_damping(damping_value: float) -> void:
	damping_x = maxf(0.0, damping_value)


func set_original_touch_floor_action(action_name: String, break_act: bool = true) -> void:
	original_touch_floor_action = action_name
	original_touch_floor_break_act = break_act


func clear_original_touch_floor_action() -> void:
	original_touch_floor_action = ""
	original_touch_floor_break_act = true


func apply_original_dash_motion(speed_plus: float = 3.0) -> void:
	velocity_x = move_speed * speed_plus * float(facing)
	velocity_y = 0.0
	damping_x = 0.0
	is_cross = true
	is_allow_be_hit = false
	be_hit_gap_timer = maxf(be_hit_gap_timer, 2.0 / ORIGINAL_FPS)


func apply_original_dash_stop(lose_spd_percent: float = 0.5) -> void:
	# FighterMcCtrler.dashStop(loseSpdPercent)：
	#   vecx 是原版 px/frame；damping=abs(vecx)*losePercent；BaseGameSprite.setDamping 再按帧衰减。
	# 当前 velocity_x 是 px/s，因此先转回 px/frame，再换算为 px/s^2，避免旧版出现很长滑行。
	var vecx_per_frame: float = velocity_x / ORIGINAL_GAME_RENDER_FPS
	var damping_per_frame: float = absf(vecx_per_frame) * lose_spd_percent
	damping_x = damping_per_frame * ORIGINAL_GAME_RENDER_FPS * ORIGINAL_GAME_RENDER_FPS
	is_cross = false
	is_allow_be_hit = true
	be_hit_gap_timer = 0.0
	action_locked = false


func set_air_state_from_position() -> void:
	var now_air: bool = position.y < ground_y - 0.5
	in_air = now_air
	if not in_air:
		velocity_y = 0.0


func set_original_move_target_bound(enabled: bool) -> void:
	# MoveTargetParamVO 绑定 currentTarget 时，目标位置由 FighterMcCtrler.renderMoveTarget() 控制。
	original_move_target_bound = enabled
	if enabled:
		apply_gravity_enabled = false
		velocity_x = 0.0
		velocity_y = 0.0
		damping_x = 0.0
		in_air = position.y < ground_y - 0.5
	else:
		apply_gravity_enabled = true
		set_air_state_from_position()


func set_original_caught_by_throw(enabled: bool) -> void:
	# HitType.CATCH 命中后目标进入投技控制状态；moveTarget 会进一步绑定位置。
	original_caught_by_throw = enabled
	if enabled:
		in_hitstun = true
		action_locked = true
		velocity_x = 0.0
		velocity_y = 0.0
		damping_x = 0.0
	else:
		original_caught_by_throw = false


func get_damage_from_hitvo(hit_vo: Dictionary) -> float:
	# HitVO.getDamage returns an ActionScript int.
	return int(float(hit_vo.get("power", 0.0)) * float(hit_vo.get("powerRate", 1.0)))


func set_original_hurt_action(action_name: String) -> void:
	original_hurt_action = action_name


func set_steel_body(enabled: bool, is_super: bool = false) -> void:
	is_steel_body = enabled
	is_super_steel_body = enabled and is_super
	# 原版 setSteelBody(false) 同时结束 glow。Godot 当前没有 startGlow/endGlow 资源，
	# 所以这里只保存战斗状态，不伪造光效。
	if not enabled:
		is_super_steel_body = false


func clear_original_timeline_states() -> void:
	original_hurt_action = ""
	set_steel_body(false)
	if original_move_target_bound:
		set_original_move_target_bound(false)
	if original_caught_by_throw:
		set_original_caught_by_throw(false)


func _is_bisha_hit_vo(hit_vo: Dictionary) -> bool:
	var hit_id: String = str(hit_vo.get("id", ""))
	return hit_id.find("bs") != -1 or hit_id.find("sbs") != -1 or hit_id.find("cbs") != -1 or hit_id.find("kbs") != -1


func _is_catch_hit_vo(hit_vo: Dictionary) -> bool:
	return int(hit_vo.get("hitType", 0)) == 11 and hit_vo.get("isBreakDef", false) == true


func _apply_original_steel_hit(hit_vo: Dictionary, attacker_facing: int) -> Dictionary:
	# 对照 FighterMcCtrler.doSteelHurt(hitvo, hitRect)。
	# 普通钢体遇到 energyOverLoad / 必杀 / 抓取时会退回普通 doHurt。
	if (not is_super_steel_body) and (energy_overload or _is_bisha_hit_vo(hit_vo) or _is_catch_hit_vo(hit_vo)):
		set_steel_body(false)
		return {}

	var hit_id: String = str(hit_vo.get("id", ""))
	var damage: float = get_damage_from_hitvo(hit_vo)
	var damage_rate: float = SUPER_STEEL_BODY_DAMAGE_RATE if is_super_steel_body else STEEL_BODY_DAMAGE_RATE
	var actual_damage: float = damage * damage_rate
	hp = maxf(0.0, hp - actual_damage)
	if hp <= 0.0:
		is_alive = false
		set_steel_body(false)
		# 原版钢体被打死时仍转入 doHurt，这里返回 dead 让外层走 KO。
		mark_original_hit_result("dead", actual_damage)
		return {"result":"dead", "damage":actual_damage, "hit_id":hit_id}

	var energy_cost: float = 0.0
	if is_super_steel_body:
		energy_cost = damage * SUPER_STEEL_BODY_ENERGY_RATE
	elif hit_vo.get("isBreakDef", false) == true:
		energy_cost = damage * STEEL_BODY_BREAK_DEF_ENERGY_RATE
	else:
		energy_cost = damage * STEEL_BODY_ENERGY_RATE
	use_energy(energy_cost)

	if not is_super_steel_body:
		var hitx: float = float(hit_vo.get("hitx", 0.0)) * float(attacker_facing)
		var hity: float = float(hit_vo.get("hity", 0.0))
		if hit_vo.get("isBreakDef", false) == true:
			hitx *= 2.0
			hity *= 2.0
		velocity_x = hitx * HIT_SPEED_SCALE
		velocity_y = hity * HIT_SPEED_SCALE
		damping_x = absf(hitx) * HIT_SPEED_SCALE * 3.0 + 180.0

	_set_be_hit_gap(10 if int(hit_vo.get("hurtType", 0)) == 1 else 4)
	print("STEEL HitVO=", hit_id, " damage=", actual_damage, " hp=", hp, "/", hp_max, " energy=", energy, "/", energy_max)
	original_hurt_hit_id = hit_id
	mark_original_hit_result("steel", actual_damage)
	return {"result":"steel", "damage":actual_damage, "hit_id":hit_id}


func get_original_defense_energy_cost(hit_vo: Dictionary, damage: float) -> float:
	if hit_vo.get("isBreakDef", false):
		return int(energy_max * 0.9)
	return mini(50, int(damage / 5.0))


func is_original_hit_guardable(hit_vo: Dictionary, attacker_facing: int, attacker_x: float = NAN) -> bool:
	if not is_defending() or hit_vo.get("isReal", false) or _is_catch_hit_vo(hit_vo):
		return false
	if not hit_vo.get("checkDirect", true):
		return true
	if is_nan(attacker_x) and is_instance_valid(opponent):
		attacker_x = opponent.position.x
	# FighterMcCtrler.checkDefDirect rejects a strike travelling into the defender's back.
	if position.x < attacker_x - 5.0:
		return not (facing < 0 and attacker_facing < 0)
	if position.x > attacker_x + 5.0:
		return not (facing > 0 and attacker_facing > 0)
	return true


func mark_original_hit_result(result: String, damage: float) -> void:
	original_last_hit_result = result
	original_last_damage_taken = damage
	if result in ["hurt", "knock_fly", "break_defense", "catch"]:
		original_can_hurt_break_timer = maxf(original_can_hurt_break_timer, 12.0 / ORIGINAL_FPS)


func apply_original_hit(hit_vo: Dictionary, attacker_facing: int, attacker_x: float = NAN) -> Dictionary:
	if not is_alive:
		return {"result":"dead"}

	var incoming_hurt_type: int = int(hit_vo.get("hurtType", 0))

	if not is_allow_be_hit:
		return {"result":"ignored"}

	# 原版 FighterMcCtrler.beHit：若 _action.hurtAction 存在，先 doAction(hurtAction)，不走普通受击伤害。
	if original_hurt_action != "":
		var counter_action: String = original_hurt_action
		print("原版 hurtAction 触发：", current_action, " 被打时转入 ", counter_action, "，本次 HitVO 不扣血")
		_set_be_hit_gap(4)
		play_action(counter_action)
		mark_original_hit_result("counter", 0.0)
		return {"result":"counter", "action":counter_action}

	if is_steel_body:
		var steel_result: Dictionary = _apply_original_steel_hit(hit_vo, attacker_facing)
		if not steel_result.is_empty():
			return steel_result

	var hit_id: String = str(hit_vo.get("id", ""))
	var damage: float = get_damage_from_hitvo(hit_vo)
	var hit_type: int = int(hit_vo.get("hitType", 0))
	var _is_real: bool = hit_vo.get("isReal", false) == true
	var _is_break_def: bool = hit_vo.get("isBreakDef", false) == true
	var _can_defend_direct: bool = facing == -attacker_facing

	if _is_catch_hit_vo(hit_vo):
		# HitType.CATCH：不可按普通防御处理；原版 doHurt 中使用“被打”不跳到第 7 帧。
		hp = maxf(0.0, hp - damage)
		if hp <= 0.0:
			is_alive = false
		set_steel_body(false)
		set_original_caught_by_throw(true)
		hurt_timer = maxf(0.05, float(hit_vo.get("hurtTime", 1000.0)) / 1000.0)
		in_hitstun = true
		action_locked = true
		velocity_x = 0.0
		velocity_y = 0.0
		damping_x = 0.0
		_set_be_hit_gap(4)
		play_action("hurt")
		original_hurt_hit_id = hit_id
		mark_original_hit_result("catch", damage)
		return {"result":"catch", "damage":damage, "hit_id":hit_id}

	# 原版防御：真实伤害/抓取不可防；破防招消耗大量 energy，不够则破防。
	if is_original_hit_guardable(hit_vo, attacker_facing, attacker_x):
		var def_energy: float = get_original_defense_energy_cost(hit_vo, damage)

		if has_energy(def_energy, false):
			use_energy(def_energy)
			var guard_damage: float = damage * DEFENSE_LOSE_HP_RATE
			hp = maxf(0.0, hp - guard_damage)
			var hold := clampi(int(float(hit_vo.get("hurtTime", 300)) * 60.0 / 5000.0), 5, 10)
			defense_hit_timer = (10.0 if incoming_hurt_type != 0 else float(hold)) / ORIGINAL_FPS
			_set_be_hit_gap(8 if int(hit_vo.get("hurtType", 0)) == 1 else 4)
			velocity_x = float(attacker_facing) * float(hit_vo.get("hitx", 0.0)) * HIT_SPEED_SCALE
			original_defense_hitting = true
			velocity_y = 0.0
			flash_vertical_damping = 0.0
			damping_x = 1.0 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
			print("DEFENSE HitVO=", hit_id, " guard_damage=", guard_damage, " energy=", energy, "/", energy_max)
			if hp <= 0.0:
				is_alive = false
			original_defense_hit_id = hit_id
			mark_original_hit_result("defense", guard_damage)
			return {"result":"defense", "damage":guard_damage}

		# 原版 doBreakDefense：破防时扣约 1/10 伤害，进入受击硬直。
		var break_damage: float = damage * DEFENSE_LOSE_HP_RATE + damage / 10.0
		hp = maxf(0.0, hp - break_damage)
		use_energy(def_energy)
		energy_overload = false
		print("BREAK DEFENSE HitVO=", hit_id, " break_damage=", break_damage, " energy=", energy, "/", energy_max)
		in_hitstun = true
		action_locked = true
		hurt_timer = 42.0 / ORIGINAL_FPS
		_set_be_hit_gap(10 if int(hit_vo.get("hurtType", 0)) == 1 else 4)
		velocity_x = float(attacker_facing) * clampf(float(hit_vo.get("hitx", 5.0)), 5.0, 10.0) * HIT_SPEED_SCALE
		original_defense_hitting = false
		velocity_y = 0.0
		flash_vertical_damping = 0.0
		damping_x = 0.1 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
		if hp <= 0.0:
			is_alive = false
		set_steel_body(false)
		# 原版 doBreakDefense: _mc.goFrame("被打", true, 7)，不是从 0000 开始。
		play_action_from_original_frame("hurt", 7)
		original_guard_break_timer = maxf(original_guard_break_timer, 18.0 / ORIGINAL_FPS)
		original_hurt_hit_id = hit_id
		mark_original_hit_result("break_defense", break_damage)
		return {"result":"break_defense", "damage":break_damage}

	hp = maxf(0.0, hp - damage)
	if hp <= 0.0:
		is_alive = false

	var hitx: float = float(hit_vo.get("hitx", 0.0)) * float(attacker_facing)
	var hity: float = float(hit_vo.get("hity", 0.0))
	var hurt_type: int = incoming_hurt_type
	var hurt_time_ms: float = float(hit_vo.get("hurtTime", 300.0))

	# 对应原版 FighterMcCtrler.doHurt 里的地面/空中 hity 修正。
	if in_air:
		if hity <= 0.0:
			hity -= 3.0
	elif hity < 0.0:
		hity -= 6.0

	cache_original_received_hit(hit_vo, attacker_facing, hitx, hity, hurt_type)

	print("APPLY HitVO id=", hit_id, " damage=", damage, " hp=", hp, "/", hp_max,
		" hitType=", hit_vo.get("hitType", 0), " hurtType=", hurt_type,
		" hitx=", hitx, " hity=", hity, " hurtTime=", hurt_time_ms)

	velocity_x = hitx * HIT_SPEED_SCALE
	damping_x = 0.1 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS

	# 原版 doHurt 会 setSteelBody(false)。
	set_steel_body(false)

	if hurt_type == 0:
		# 原版：_hurtHoldFrame = round(hurtTime / 1000 * 30) + 3，最少 4 帧。
		var hurt_hold_frame: int = maxi(4, int(round(hurt_time_ms / 1000.0 * ORIGINAL_FPS)) + HURT_FRAME_OFFSET)
		hurt_timer = float(hurt_hold_frame) / ORIGINAL_FPS
		in_hitstun = true
		action_locked = true

		velocity_y = hity * HIT_SPEED_SCALE
		flash_vertical_damping = 0.5 * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
		if hity != 0.0:
			in_air = true

		_set_be_hit_gap(4)
		# 原版 doHurt(hurtType=0 且非 CATCH): _mc.goFrame("被打", true, 7)。
		# 第 0 帧只给 playHurtFly / CATCH 使用；普通受击应从相对第 7 帧开始。
		play_action_from_original_frame("hurt", 7)
		apply_gravity_enabled = bool(hit_vo.get("isApplyG",true))
		original_hurt_hit_id = hit_id
		mark_original_hit_result("hurt", damage)
		return {"result":"hurt", "damage":damage}

	# hurtType=1：原版进入 FighterMC.playHurtFly(hitx, hity)，但普通受击间隔仍来自 GameConfig.HURT_GAP_FRAME=4。
	# Step85：此处不再重新判断 hity==0，因为上面已经在 cache 前完成最小上抛修正。
	_set_be_hit_gap(4)
	_start_original_hurt_fly(hitx, hity)
	play_original_hurt_voice()
	original_hurt_hit_id = hit_id
	mark_original_hit_result("knock_fly", damage)
	return {"result":"knock_fly", "damage":damage, "hit_id":hit_id, "hurt_type":hurt_type}



# Step73：A 方案——保持原版胜利时间轴，不替换 0034 之后 终帧，只做本地 Sprite 注册点补偿。
# 原版 mc_023.xml：胜利 label index=1596 duration=46，控制层 global frame 1641 执行 parent.$mc_ctrler.stop()。
# 当前 Godot win/0044.png 与 win/0045.png 的人物 alpha bbox 左边界比 0041~0043 左移约 4px。
# 这不是 Node2D 世界坐标移动，而是预渲染 PNG 帧内注册点/可见区域漂移；按原版 MovieClip 逻辑应停在最后帧，
# 因此只移动 Sprite2D.local_position，不改 Fighter.position / hitbox / hurtbox / 镜头 / 判定。
const ORIGINAL_WIN_VISUAL_OFFSET_X: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
	0.0, 0.0,
	0.0, 4.0, 4.0, 4.0,
	1.0, 1.0, 1.0,
	0.0, 0.0, 0.0,
	4.0, 4.0
]


func get_original_win_visual_offset() -> Vector2:
	if current_action != "win":
		return Vector2.ZERO
	var idx: int = clampi(frame_index, 0, ORIGINAL_WIN_VISUAL_OFFSET_X.size() - 1)
	return Vector2(ORIGINAL_WIN_VISUAL_OFFSET_X[idx] * float(facing), 0.0)


func get_original_frame_visual_offset() -> Vector2:
	# 多个动作可能有独立的 Flash 注册点补偿；都只作用于 Sprite2D 本地显示位置。
	# 不改 Node2D.position，因此不会影响人物世界坐标、攻击框、受击框和相机目标。
	# 这些补偿目前是基于 Aizen 的 mc_023 / 导出帧测得，不能套到 Naruto。
	if character_id != "aizen":
		return Vector2.ZERO
	if current_action == "skill1":
		# 111 is the playable idle foot anchor; the XFL artwork ends 25 px below its origin.
		return Vector2(0.0, 111.0 - 25.0 * 0.8)
	return get_original_win_visual_offset()


func force_reapply_original_no_world_move_anchor() -> void:
	# BattlePlaceholder 在自己 _process 末尾再调用一次，防止任何父级逻辑在本帧最后又改变 skill1 的世界坐标。
	apply_original_no_world_move_anchor()


# Ranges use [first, end) in the same local space as the attack manifests.
# Only the main timeline's attack instances participate in this lookup.
func get_main_hit_window(action_name: String, frame: int) -> Dictionary:
	var action: Dictionary = manifest["actions"].get(action_name, {})
	var measured: Dictionary = action.get("flash_hits", {})
	if facing < 0 and action.get("flash_hits_left",{}).has(str(frame)):
		measured = action.flash_hits_left
	if measured.has(str(frame)):
		var sample: Array = measured[str(frame)]
		if sample.is_empty():
			return {}
		return {"rect":Rect2(sample[1],sample[2],sample[3],sample[4]),"label":action_name+" / "+str(sample[0]),
			"hit":sample[0],"key":action_name+":"+str(sample[0])}
	for span: Array in action.get("attack_frames", []):
		if frame >= int(span[0]) and frame < int(span[1]):
			var id: String = span[2]
			return {"rect": fighter_clip_rect(Rect2(span[3], span[4], span[5], span[6])),
				"label": action_name + " / " + id + "atm", "hit": id, "key": action_name + ":" + id}
	return {}


func fighter_clip_rect(rect: Rect2) -> Rect2:
	# FighterMC's matrix in FighterMain. Flash quantizes each edge to twips.
	var factor := 0.95 if character_id == "aizen" else 1.0
	var registration: Array = manifest.get("clip_offset",[-0.65,-23.7 if character_id == "aizen" else -23.9])
	var offset := Vector2(float(registration[0]),float(registration[1]))
	var start := (offset + rect.position * factor).snapped(Vector2(0.05,0.05))
	var end := (offset + rect.end * factor).snapped(Vector2(0.05,0.05))
	return Rect2(start,end-start)

func sample_original_body_frame() -> void:
	# FighterMC.goFrame does not findBodyArea; renderAnimate populates this
	# per-main-frame cache, retained when a previously visited pose is reused.
	original_body_cached_frames[current_action+":"+str(frame_index)] = true

func get_local_body_rect(fallback: Rect2) -> Rect2:
	if not original_body_cached_frames.has(current_action+":"+str(frame_index)):
		return Rect2()
	var action: Dictionary = manifest.get("actions", {}).get(current_action, {})
	var sample: Array = action.get("flash_bodies",{}).get(str(frame_index),[])
	if not sample.is_empty():
		return Rect2(sample[0],sample[1],sample[2],sample[3])
	if not action.has("body_frames"):
		return fallback
	for span: Array in action["body_frames"]:
		if frame_index >= int(span[0]) and frame_index < int(span[1]):
			return fighter_clip_rect(Rect2(float(span[2]), float(span[3]), float(span[4]), float(span[5])))
	return Rect2()


func update_frame() -> void:
	var action: Dictionary = manifest["actions"][current_action]
	var frames: Array = action.get("frames", [])

	if frame_index < 0 or frame_index >= frames.size():
		return

	var rel_path: String = str(frames[frame_index])
	var full_path: String = manifest_base_dir + rel_path

	var tex: Texture2D = frame_textures.get(full_path)
	if tex == null:
		tex = load(full_path)
		if tex != null:
			if frame_slots.size() < FRAME_CACHE_CAPACITY:
				frame_slots.append(full_path)
			else:
				frame_textures.erase(frame_slots[next_frame_slot])
				frame_slots[next_frame_slot] = full_path
				next_frame_slot = (next_frame_slot + 1) % FRAME_CACHE_CAPACITY
			frame_textures[full_path] = tex

	if tex == null:
		push_warning("Cannot load frame: " + full_path)
		return

	ensure_sprite()
	if current_action == "win" or current_action == "lose" or current_action.begins_with("knock_"):
		sprite.material = null
		sprite.modulate = Color.WHITE
		sprite.self_modulate = Color.WHITE
	sprite.texture = tex
	sprite.flip_h = facing < 0
	apply_pose_registration(action)

func apply_pose_registration(action: Dictionary) -> void:
	var parts: Array = action.get("flash_layers",{}).get(str(frame_index),[])
	sprite.visible = parts.is_empty()
	if not parts.is_empty() and flash_layers == null:
		flash_layers = preload("res://scripts/character/FlashPoseLayers.gd").new()
		visual_root.add_child(flash_layers)
	if flash_layers != null:
		flash_layers.position = Vector2(0,111)
		flash_layers.scale = Vector2.ONE / scale
		flash_layers.show_layers(parts,manifest_base_dir,facing)
	var pose: Array = action.get("pixel_offsets", action.get("flash_offsets", {})).get(str(frame_index), [])
	if pose.is_empty():
		sprite.scale = Vector2.ONE * float(action.get("texture_scale", 1.0))
		sprite.position = get_original_frame_visual_offset()
	else:
		sprite.scale = Vector2.ONE * float(pose[2]) / scale
		sprite.position = Vector2(float(pose[0])*facing,float(pose[1])) / scale + Vector2(0,111)

var flash_layers: Node2D

extends Control

const ManifestFighter = preload("res://scripts/character/ManifestFighter.gd")
const EffectPlayer = preload("res://scripts/character/EffectPlayer.gd")
const SummonedAttacker = preload("res://scripts/character/SummonedAttacker.gd")
const BishaEffectPlayer = preload("res://scripts/character/BishaEffectPlayer.gd")
const CommonEffectLayer = preload("res://scripts/character/CommonEffectLayer.gd")
const ShadowEffectLayer = preload("res://scripts/character/ShadowEffectLayer.gd")
const OriginalMapStageScript = preload("res://scripts/battle/OriginalMapStage.gd")
const FightHud = preload("res://scripts/ui/FightHud.gd")

var preloaded_battle_resources: Array[Resource] = []
var p1
var p2
var summons: Array[SummonedAttacker] = []
var contacts_pending := false

# Flash advances fighters and their nested clips before resolving this tick's contacts.
class ContactPass extends Node:
	func _process(delta: float) -> void:
		get_parent().resolve_frame_contacts(delta)
var cinematic_casters: Array[Node] = []
var cinematic_waiting_casters: Array[Node] = []
var cinematic_begin_tick := -1
var cinematic_caster: Node
var cinematic_frozen_nodes: Array[Node] = []
var p1_effect
var p2_effect
var bisha_effect
var common_effects: CommonEffectLayer
var shadow_effects: ShadowEffectLayer

# 原版 GameStage / GameCamera 显示层。
# HUD 留在根 Control；地图、人物、普通特效放进 game_layer，按原版 camera.scrollRect + scale 逻辑统一移动/缩放。
var map_stage: Node2D
var map_data: Dictionary = {}
var selected_map_id := "GenSe"
var game_layer: Node2D
var map_sprite: Sprite2D
var map_bg_sprite: Sprite2D
var map_front_sprite: Node2D
var camera_zoom: float = 1.0
var camera_rect: Rect2 = Rect2(Vector2.ZERO, Vector2(800, 600))
# Step79：原版 GameCamera.getZoom()/getScreenRect() 默认返回目标值（_zoom / _noTweenRect），
# 不是缓动后的显示值（_stageScale / _rect）。地图边缘限制必须用 target camera。
var camera_target_zoom: float = 1.0
var camera_target_logic_zoom: float = 1.0
var camera_target_rect: Rect2 = Rect2(Vector2.ZERO, Vector2(800, 600))
# GameStage renders its camera once before the frame's sprite updates. All
# boundary corrections share that snapshot, including subsequent body pushes.
var bounds_camera_tick := -1
var bounds_camera_rect := Rect2(Vector2.ZERO, Vector2(800, 600))
var bounds_camera_logic_zoom := 1.0

# Step50：按原版 EffectCtrl.bisha / BlackBackView 复刻必杀黑底阶段。
# 原版做法是隐藏地图、黑底放在 GameStage 底层、只让发动者继续播放必杀动画。
var original_bisha_stage_mode_active: bool = false
var original_ghost_caster: Node2D
var original_ghost_clocks: Dictionary = {}
# Step80：原版 EffectCtrl.bisha(isSuper=true) 会 cameraFocusOne(target)，endBisha() 会 cameraResume()。
var original_bisha_super_camera_focus_active: bool = false
var original_bisha_saved_canvas_states: Array = []
var original_bisha_black_backfill: ColorRect

var dash_distance: float = 180.0

# Step11 原版时间轴控制事件：shine / dash / moveToTarget / movePercent / isApplyG。
# FighterEffectCtrler.shine(color=0xFFFFFF) 会传 alpha=0.3 到 EffectCtrler.shine；
# EffectCtrler.shine 默认 alpha=0.2，但蓝染时间轴使用的是 fighter effect ctrler。
const ORIGINAL_SHINE_WHITE_ALPHA: float = 0.12
const ORIGINAL_SHINE_COLORED_ALPHA: float = 0.20
const ORIGINAL_SHINE_DURATION: float = 0.12
# 原版 Flash 战斗时间轴按 30 fps 计算。move / movePercent / hurtTime 等帧制换算都以此为基准。


# 原版 GenSe.xfl / MapMain.as / GameStage.as / GameCamera.as 依据：
# line_bottom.y=395，line_player_bottom.y=365，GameConfig.GAME_SIZE=800x600，
# MapMain.initlize() offsetY=600-395=205，所以 playerBottom=570，bottom=600。
# p1=(370.1,365)+offsetY，p2=(643.55,365)+offsetY。
# 当前 Godot actions_game PNG 是 normalized centered Sprite2D，idle 非透明底部到纹理中心约 111px；
# 因此在本地 scale=1.25 时，Node2D y = 570 - 111*1.25 = 431.25。
const ORIGINAL_GAME_SIZE := Vector2(800.0, 600.0)
var ORIGINAL_STAGE_SIZE := Vector2(1000.0, 600.0)
var ORIGINAL_MAP_LEFT: float = 0.0
var ORIGINAL_MAP_RIGHT: float = 1000.0
# 原版地图通过 line_left / line_right 限制角色活动范围。
# xianshi.swf 当前已确认 mapLayer 宽 1000；角色不能越过地图可见活动边界，
# 这里用角色可见身体半宽作为边界内缩，避免 camera 到边缘后人物继续走出画面。
const ORIGINAL_FIGHTER_BOUND_MARGIN_X: float = 42.0
# Step78：原版 GameConfig.X_SIDE_OFFSET = 10。角色逻辑脚底点被限制在 line_left+10 / line_right-10；
# 之前的 42 是为了视觉边缘内缩的临时值，不符合原版 GameLogic.fixGameSpritePosition。
const ORIGINAL_MAP_X_SIDE_OFFSET: float = 10.0
var ORIGINAL_PLAYER_BOTTOM: float = 570.0
var ORIGINAL_MAP_BOTTOM: float = 600.0
var ORIGINAL_CAMERA_OFFSET_Y: float = ORIGINAL_MAP_BOTTOM - ORIGINAL_PLAYER_BOTTOM
const ORIGINAL_CAMERA_AUTO_ZOOM_MIN: float = 1.0
const ORIGINAL_CAMERA_AUTO_ZOOM_MAX: float = 2.5
# 原版 GameCamera 仍按 autoZoomMin=1 / autoZoomMax=2.5 / margin=0.8 计算。
# 但当前 Godot 版 xianshi 分层 PNG 与 centered ManifestFighter 的导出基准合成后，实际画面比 3.8.4.3 运行版偏大。
# 这里不改原版公式，只在最终 viewport 显示 zoom 上做一次坐标系校正，让近战最小画面和远景最小画面更接近原版截图。
const GODOT_XIANSHI_CAMERA_VISUAL_SCALE: float = 1.00
const ORIGINAL_CAMERA_TWEEN_SPEED: float = 5.0 # GameStage: 2.5 / SPEED_PLUS_DEFAULT at 60 Hz
const ORIGINAL_CAMERA_MARGIN_RATE: float = 0.8
const ORIGINAL_FIGHTER_SCALE: float = 1.25
const ORIGINAL_IDLE_FOOT_FROM_CENTER: float = 111.0
const ORIGINAL_FIGHTER_FOOT_OFFSET_Y: float = ORIGINAL_IDLE_FOOT_FROM_CENTER * ORIGINAL_FIGHTER_SCALE
# Step27 Hotfix：
# Step25 直接对齐视觉脚底 -> 过低；Step26 用 106.125px 仍偏低。
# 这次把“通用技能/攻击特效”的 SWF 注册点修正为 70px：位于 Godot centered Sprite 原点与脚底之间，
# 对应原版 hit / addAttacker 通常围绕角色上半身/刀光，而不是压到脚下。
# L 瞬步烟尘单独用脚底对齐，不复用这个 70px。
const ORIGINAL_SWF_IDLE_BOTTOM_FROM_REGISTRATION: float = 26.10
const ORIGINAL_SWF_EFFECT_Y_FROM_GODOT_ORIGIN: float = 70.0
# XG_rush / dash 的 PNG bbox 底部比纹理中心低约 7px；为了让灰尘底部贴角色脚底，origin 用 foot - 7。
const ORIGINAL_DASH_DUST_FRAME_BOTTOM_FROM_CENTER: float = 7.0
const ORIGINAL_DASH_EFFECT_Y_FROM_GODOT_ORIGIN: float = ORIGINAL_FIGHTER_FOOT_OFFSET_Y - ORIGINAL_DASH_DUST_FRAME_BOTTOM_FROM_CENTER
const ORIGINAL_DASH_INPUT_MANUAL_DISTANCE: float = 0.0
var GROUND_Y: float = ORIGINAL_PLAYER_BOTTOM - ORIGINAL_FIGHTER_FOOT_OFFSET_Y
var P1_START_POS := Vector2(370.1, GROUND_Y)
var P2_START_POS := Vector2(643.55, GROUND_Y)
var ORIGINAL_XIANSHI_MAP_Y: float = ORIGINAL_MAP_BOTTOM - 397.0
# 原版 xianshi.swf / MapMain.as：frontLayer 在 _playerLayer 上方，render(gameX, gameY, zoom) 时按 0.1 视差移动。
# FFDec 导出的 DefineSprite_18 是 1201x229；mapLayer 宽 1000，所以默认 x 取居中后的 -100.5，
# 默认 y 按 bottom=600 与 frontLayer 高度 229 对齐到 371。
const ORIGINAL_XIANSHI_FRONT_WIDTH: float = 1201.0
const ORIGINAL_XIANSHI_FRONT_HEIGHT: float = 229.0
# v15：不再用“按宽度居中”的猜测值。
# 直接使用 xianshi.swf 根时间轴 PlaceObject2 读取到的 front Matrix：x=430.5, y=166.5。
# MapMain.initlize() 会把 frontLayer.y += offsetY，其中 offsetY = 600 - line_bottom.y = 205。
const ORIGINAL_XIANSHI_FRONT_ROOT_POS := Vector2(430.5, 166.5)
const ORIGINAL_XIANSHI_FRONT_DEFAULT_POS := Vector2(430.5, 166.5 + (ORIGINAL_GAME_SIZE.y - 395.0))
const ORIGINAL_FRONT_OPTICAL_ALPHA: float = 0.5

var pending_action_keys: Dictionary[int, bool] = {}
var prev_j_pressed: bool = false
var prev_k_pressed: bool = false
var prev_l_pressed: bool = false
var prev_u_pressed: bool = false
var prev_i_pressed: bool = false
var prev_p_pressed: bool = false
var prev_t_pressed: bool = false

# Step60：按原版 ConfigVO.as 的 P2 默认键位接入 2P 操作：
# ↑/↓/←/→ + Num1/Num2/Num3/Num4/Num5/Num6。Num6 对应 O/beckons，由 OriginalAssist 处理助战召唤。
var prev_p2_attack_pressed: bool = false
var prev_p2_jump_pressed: bool = false
var prev_p2_dash_pressed: bool = false
var prev_p2_skill_pressed: bool = false
var prev_p2_bisha_pressed: bool = false

# Step22-24 / Step82：输入响应优化。
# 原版 FighterKeyCtrl.initlize(): _justDown=2；GameInputer.JUST_DOWN_DELAY=0.1 秒。
# 也就是攻击/跳跃/瞬步/技能/必杀的 justDown 会保留约 3 帧，
# 时间轴 setAttack / setSkill2 窗口出现时可立即被 renderFloorAction/renderAirAction 消化。
const ORIGINAL_INPUT_BUFFER_TIME: float = 3.0 / 30.0
var p1_attack_buffer_timer: float = 0.0
var p1_skill_buffer_timer: float = 0.0
var p1_bisha_buffer_timer: float = 0.0
var p1_jump_buffer_timer: float = 0.0
var p1_dash_buffer_timer: float = 0.0
var p2_attack_buffer_timer: float = 0.0
var p2_skill_buffer_timer: float = 0.0
var p2_bisha_buffer_timer: float = 0.0
var p2_jump_buffer_timer: float = 0.0
var p2_dash_buffer_timer: float = 0.0

# 原版 FighterAttacker 里 followTargetX / followTargetY 每帧跟随 currentTarget。
# 当前 Demo 是单目标 P2，因此 currentTarget 按原版语义固定映射到 P2；bsmc 每帧跟随 P2 地面坐标。
# Aizen mc_023.xml 原版 addAttacker 位置依据：
#   bsmc  : global frame 804, params={x:{followTarget:true,offset:0}, y:{followTarget:true,offset:-25}, applyG:false}
#   zh3mc : global frame 680, params={applyG:false}, child Matrix tx=28.15, ty=-3466.3
# 当前 zh3mc PNG 来自 FFDec 展平导出，已丢失原始 3466px 注册点画布；
# 因此 visual offset 保持已验证的 FFDec rebased 偏移，攻击面仍使用 XFL 推导出的 ZH3ATM_RECT。
# Step6 报告已确认：
#   mc_023 frame804 bsmc instance Matrix = tx=149.35, ty=-19.65
#   但 FighterAttacker.as 在 params.x/y 为 object 且 offset 存在时，会把 _startX/_startY 改为 offset，
#   renderFollowTarget() 每帧使用 target.x + _startX * direct / target.y + _startY。
#   所以 bsmc 的最终世界原点应来自 raw addAttacker params，而不是 mc_023 的静态 Matrix。
const BSMC_MC023_INSTANCE_MATRIX := Vector2(149.35, -19.65)
const BSMC_ORIGINAL_TARGET_OFFSET := Vector2(0.0, -25.0)
# bsmc 视觉帧来自 FFDec 展平后的 443x377 画布。Step8 已确认 EffectPlayer 缺少注册点逻辑，
# Step9 起视觉注册点不再由 BattlePlaceholder 硬编码，而写入 aizen_effect_manifest.json:
#   bsmc.visual_offset = [6, -5]
# 此常量仅作为原版对照记录，不参与运行逻辑。
const BSMC_FFDEC_CANVAS_TO_ORIGINAL_REGISTRATION := Vector2(6.0, -5.0)

# Step6 报告已确认：
#   mc_023 frame680 zh3mc instance Matrix = tx=28.15, ty=-3466.3
#   mc_015 内 zh3atm Matrix = tx=32.25, ty=4043.9, a=-0.367..., d=-27.270...
#   合成后得到当前 ZH3ATM_RECT 的超高攻击区域。当前 FFDec 视觉 PNG 已丢失原始 -3466 注册点画布，
#   所以视觉仍使用 FFDec-rebased offset；攻击面继续用 XFL 合成矩形，不从截图手调。
const ZH3MC_MC023_INSTANCE_MATRIX := Vector2(28.15, -3466.3)
const ZH3MC_ZH3ATM_MATRIX_IN_MC015 := Vector2(32.25, 4043.9)
# Step9 起 zh3mc 视觉注册点也迁移到 aizen_effect_manifest.json:
#   zh3mc.visual_offset = [118, -118], visual_offset_mirrors_with_facing = true
# 此常量仅作为 Step6/Step8 报告对照记录，不参与运行逻辑。
const ZH3MC_FFDEC_REBASED_VISUAL_OFFSET := Vector2(118.0, -118.0)
var active_attacker_follow_target: bool = false
var active_attacker_effect_name: String = ""
var active_attacker_offset: Vector2 = Vector2.ZERO
var active_attacker_original_origin: Vector2 = Vector2.ZERO
var active_attacker_facing: int = 1

# 第 6 步：原版攻击面调试显示。
# 已确认：mc_024 是基础攻击面，原始 shape 边界为 1319 x 810 XFL 单位；换算为 Flash 像素约 65.95 x 40.5。
# 这些矩形只用于对齐/验证，不是最终伤害系统。后续会接 HitVO、hurtbox、GameLogic.hitTarget。
const DEBUG_ORIGINAL_ATTACK_BOX_DEFAULT := false
const ORIGINAL_DEV_KEYS_ENABLED := false
const XFL_BASE_ATM_SIZE := Vector2(65.95, 40.5)
const BS1ATM_RECT := Rect2(Vector2(-49.75, -63.9), Vector2(107.57, 123.83))
const BSATM_RECT := Rect2(Vector2(-88.9, -84.45), Vector2(174.04, 178.19))
const ZH3ATM_RECT := Rect2(Vector2(36.19, -526.86), Vector2(24.69, 1104.46))

# Step17：原版 moveTarget / setCross。
# MoveTargetParamVO.as: speed number -> speed * GameConfig.SPEED_PLUS；默认 FPS_GAME=60，所以 SPEED_PLUS=30/60=0.5。
# Aizen mc_023.xml: throw2 frame 734: moveTarget({followmc:"move_mc",speed:5});
# move_mc 实例在 frame 734 的 Matrix tx=31.3, ty=-43.5。
const ORIGINAL_GAME_RENDER_FPS: float = 60.0
const ORIGINAL_SPEED_PLUS_DEFAULT: float = 0.5
const ORIGINAL_THROW2_MOVE_MC_LOCAL_POS := Vector2(31.3, -43.5)
const ORIGINAL_FIGHTER_BODY_SEPARATION_X: float = 54.0
var original_move_target_active: bool = false
var original_move_target_follow_mc_name: String = ""
var original_move_target_fixed_pos: Vector2 = Vector2.ZERO
var original_move_target_has_fixed_x: bool = false
var original_move_target_has_fixed_y: bool = false
var original_move_target_speed_per_frame: Vector2 = Vector2.ZERO
var original_move_target_has_speed: bool = false
var original_move_target_target: Variant = null
var original_move_target_actor: Variant = null

# Step18：原版 catch / throw 入口。
# FighterMcCtrler.allowCatch(): 目标不能处于 HURT_ING，双方 body 贴边 disX < 2，脚底 y 差 disY < 1，且必须朝向目标。
# 当前 Godot ManifestFighter 的 Node2D.position 是脚底/地面点，body 宽度用 Step17 分离距离 54px 对齐。
const ORIGINAL_CATCH_MAX_GAP_X: float = 2.0
const ORIGINAL_CATCH_MAX_GAP_Y: float = 1.0
var p1_catch1_ready: bool = true
var p1_catch2_ready: bool = true
var caught_targets: Dictionary = {}
var original_core_battle_audit_printed: bool = false
var original_final_stage_audit_printed: bool = false
# Step19-21：核心战斗整合状态。
# 防御/破防/KO/时间结束都只锁战斗层，不全局暂停 HUD/音频。
var original_round_end_actions_applied: bool = false

# 第 7 步：P2 被打面 + 初步命中反应。
# bdmn 来自 mc_023 “被打面”层，大多数动作使用同一套 mc_024 矩形：
# Matrix(a=0.2702484, d=1.3928070, tx=-8.8, ty=-31.65)。
# mc_024 基础尺寸 65.95 x 40.5，所以换算为舞台像素约 17.82 x 56.41。
const BDMN_DEFAULT_HURT_RECT := Rect2(Vector2(-8.8, -31.65), Vector2(17.82, 56.41))

# 第 8 步：从蓝染 DOMDocument.xml 的 defineAction 抽出原版 HitVO 核心数据。
# FighterHitModel.getHitVOByDisplayName 会把显示对象名 bs1atm / bsatm / zh3atm 映射为 bs1 / bs / zh3。
const AIZEN_HIT_VO := {
	# DOMDocument.xml defineAction：蓝染空中 J / U / I。
	"tk": {"id":"tk", "power":50, "powerRate":1.0, "hitType":6, "hitx":6, "hity":6, "hurtTime":600, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"tz": {"id":"tz", "power":80, "powerRate":1.0, "hitType":5, "hitx":10, "hity":0, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"kbs": {"id":"kbs", "power":200, "powerRate":1.0, "hitType":5, "hitx":15, "hity":8, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},

	# DOMDocument.xml defineAction：蓝染 J 普攻连段。
	"k1": {"id":"k1", "power":30, "powerRate":1.0, "hitType":1, "hitx":1, "hity":0, "hurtTime":300, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"k2": {"id":"k2", "power":30, "powerRate":1.0, "hitType":1, "hitx":3, "hity":0, "hurtTime":400, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"k3": {"id":"k3", "power":50, "powerRate":1.0, "hitType":6, "hitx":4, "hity":0, "hurtTime":600, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"k4": {"id":"k4", "power":50, "powerRate":1.0, "hitType":6, "hitx":5, "hity":0, "hurtTime":400, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"k5": {"id":"k5", "power":30, "powerRate":1.0, "hitType":1, "hitx":5, "hity":-2, "hurtTime":600, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"k52": {"id":"k52", "power":30, "powerRate":1.0, "hitType":1, "hitx":3, "hity":-5, "hurtTime":600, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},

	# 蓝染 S+J / W+J。
	"kj1": {"id":"kj1", "power":100, "powerRate":1.0, "hitType":6, "hitx":3, "hity":0, "hurtTime":500, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"kj12": {"id":"kj12", "power":110, "powerRate":1.0, "hitType":6, "hitx":7, "hity":0, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"kj21": {"id":"kj21", "power":40, "powerRate":1.0, "hitType":6, "hitx":1, "hity":0, "hurtTime":600, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"kj2": {"id":"kj2", "power":120, "powerRate":1.0, "hitType":5, "hitx":10, "hity":-10, "hurtTime":0, "hurtType":1, "isBreakDef":true, "isReal":false, "isApplyG":true},
	"kj22": {"id":"kj22", "power":50, "powerRate":1.0, "hitType":6, "hitx":7, "hity":0, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},

	# 蓝染 U / S+U / W+U。
	"zh1": {"id":"zh1", "power":100, "powerRate":1.0, "hitType":9, "hitx":15, "hity":0, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"zh2": {"id":"zh2", "power":110, "powerRate":1.0, "hitType":5, "hitx":30, "hity":-5, "hurtTime":0, "hurtType":1, "isBreakDef":true, "isReal":false, "isApplyG":true},
	"zh31": {"id":"zh31", "power":100, "powerRate":1.0, "hitType":5, "hitx":20, "hity":-3, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},

	# 已接入的招3/普通必杀 attacker。
	"bs1": {"id":"bs1", "power":20, "powerRate":1.0, "hitType":1, "hitx":0, "hity":0, "hurtTime":500, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"bs": {"id":"bs", "power":80, "powerRate":1.0, "hitType":5, "hitx":10, "hity":0, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},

	# 蓝染 W+I / S+I。
	"sbs": {"id":"sbs", "power":150, "powerRate":1.0, "hitType":5, "hitx":0, "hity":-15, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"sbs1": {"id":"sbs1", "power":30, "powerRate":1.0, "hitType":1, "hitx":5, "hity":0, "hurtTime":500, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"sbs2": {"id":"sbs2", "power":30, "powerRate":1.0, "hitType":1, "hitx":6, "hity":-6, "hurtTime":500, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"sbs3": {"id":"sbs3", "power":30, "powerRate":1.0, "hitType":1, "hitx":6, "hity":6, "hurtTime":500, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"sbs4": {"id":"sbs4", "power":50, "powerRate":1.0, "hitType":6, "hitx":3, "hity":0, "hurtTime":1000, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"cbs2": {"id":"cbs2", "power":15, "powerRate":1.0, "hitType":4, "hitx":1, "hity":-0.1, "hurtTime":500, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"cbs": {"id":"cbs", "power":150, "powerRate":1.0, "hitType":5, "hitx":2, "hity":-10, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":true, "isApplyG":true},

	# 蓝染投技。DOMDocument.xml defineAction:
	# sh1/sh2 为 CATCH 判定，命中后目标进入抓取受击；sh12/sh22 是投技后续伤害。
	"sh1": {"id":"sh1", "power":0, "powerRate":1.0, "hitType":11, "hitx":0, "hity":0, "hurtTime":1000, "hurtType":0, "isBreakDef":true, "isReal":false, "isApplyG":true},
	"sh12": {"id":"sh12", "power":50, "powerRate":1.0, "hitType":6, "hitx":-7, "hity":1, "hurtTime":1000, "hurtType":0, "isBreakDef":false, "isReal":false, "isApplyG":true},
	"sh2": {"id":"sh2", "power":0, "powerRate":1.0, "hitType":11, "hitx":0, "hity":0, "hurtTime":1000, "hurtType":0, "isBreakDef":true, "isReal":false, "isApplyG":true},
	"sh22": {"id":"sh22", "power":150, "powerRate":1.0, "hitType":5, "hitx":10, "hity":-5, "hurtTime":0, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true},

	"zh3": {"id":"zh3", "power":100, "powerRate":1.0, "hitType":5, "hitx":10, "hity":0, "hurtTime":700, "hurtType":1, "isBreakDef":false, "isReal":false, "isApplyG":true}
}


var naruto_hit_vo_stage1: Dictionary = {}
var character_attack_manifests: Dictionary = {}
var character_attacker_manifests: Dictionary = {}


func load_naruto_stage1_hit_vo() -> void:
	# Stage90-95：兼容旧 naruto_hitvo_stage1.json，同时优先读取正式 naruto_hitvo.json。
	var candidates: Array[String] = [
		"res://assets/characters/naruto/naruto_hitvo.json",
		"res://assets/characters/naruto/naruto_hitvo_stage1.json"
	]
	for path in candidates:
		if not FileAccess.file_exists(path):
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var data: Variant = JSON.parse_string(f.get_as_text())
		if typeof(data) == TYPE_DICTIONARY:
			naruto_hit_vo_stage1 = data
			print("Loaded Naruto HitVO: ", path, " count=", naruto_hit_vo_stage1.size())
			return


func load_character_attack_manifest(char_id: String) -> void:
	var id: String = char_id.to_lower()
	if character_attack_manifests.has(id):
		return
	var path: String = "res://assets/characters/" + id + "/" + id + "_attack_manifest.json"
	if not FileAccess.file_exists(path):
		character_attack_manifests[id] = {}
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		character_attack_manifests[id] = {}
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) == TYPE_DICTIONARY:
		character_attack_manifests[id] = data
		var actions: Dictionary = data.get("actions", {}) as Dictionary
		print("Loaded attack manifest: ", id, " actions=", actions.size())
	else:
		character_attack_manifests[id] = {}


func load_character_attacker_manifest(char_id: String) -> void:
	var id: String = char_id.to_lower()
	if character_attacker_manifests.has(id):
		return
	var path: String = "res://assets/characters/" + id + "/" + id + "_attacker_manifest.json"
	if not FileAccess.file_exists(path):
		character_attacker_manifests[id] = {}
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		character_attacker_manifests[id] = {}
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) == TYPE_DICTIONARY:
		character_attacker_manifests[id] = data
		var attackers: Dictionary = data.get("attackers", {}) as Dictionary
		print("Loaded attacker manifest: ", id, " attackers=", attackers.size())
	else:
		character_attacker_manifests[id] = {}


func load_all_character_stage90_data() -> void:
	load_naruto_stage1_hit_vo()
	load_character_attack_manifest("naruto")
	load_character_attacker_manifest("naruto")


var sasuke_hit_vo: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/sasuke/sasuke_hitvo.json"))

var transformed_hit_vo: Dictionary = {}

func get_hit_vo_for_attacker(attacker: Variant, hit_vo_id: String) -> Dictionary:
	var char_id: String = get_fighter_character_id(attacker, "aizen")
	if char_id not in ["aizen","naruto","sasuke"]:
		if not transformed_hit_vo.has(char_id):
			var path := "res://assets/characters/%s/%s_hitvo.json" % [char_id,char_id]
			transformed_hit_vo[char_id] = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
		return transformed_hit_vo[char_id].get(hit_vo_id,{})
	if char_id == "sasuke":
		return sasuke_hit_vo.get(hit_vo_id,{})
	if char_id == "naruto":
		return naruto_hit_vo_stage1.get(hit_vo_id, {}) as Dictionary
	return AIZEN_HIT_VO.get(hit_vo_id, {}) as Dictionary



var p1_hp_bar: ColorRect
var p2_hp_bar: ColorRect
var p1_hp_label: Label
var p2_hp_label: Label
var p1_qi_bar: ColorRect
var p2_qi_bar: ColorRect
var p1_energy_bar: ColorRect
var p2_energy_bar: ColorRect
var p1_qi_label: Label
var p2_qi_label: Label
var p1_combo_label: Label
var p2_combo_label: Label
var ko_label: Label
var fight_hud: Control

var p1_combo_count: int = 0
var p2_combo_count: int = 0
var p1_combo_timer: float = 0.0
var p2_combo_timer: float = 0.0
var p1_score: int = 0
var p2_score: int = 0
var ko_finished: bool = false

# 原版 EffectCtrler 反馈：命中/防御/破防会带 freeze / shine / shake。
# 这里不直接暂停整棵树，避免 Godot 音频/UI 被卡住；用短时间 hit-stop + 画面闪白/震动近似原版效果。
var hit_stop_timer: float = 0.0
# 旧 shake_timer / shake_power 保留为兼容字段，Step14 起实际震动改为 EffectCtrler.as 的 hold + pow + lose 模型。
var shake_timer: float = 0.0
var shake_power: Vector2 = Vector2.ZERO
# EffectCtrler.as:
#   startShake(sx,sy) -> _shakeHoldX/Y
#   shake(powX,powY,time) -> _shakePowX/Y + _shakeLoseX/Y
#   renderShakeX/Y 每帧交替方向，并每 2 帧衰减一次 pow。
var original_shake_hold: Vector2 = Vector2.ZERO
var original_shake_pow: Vector2 = Vector2.ZERO
var original_shake_lose: Vector2 = Vector2.ZERO
var original_shake_direct: Vector2 = Vector2(1.0, 1.0)
var original_shake_frame_x: int = 0
var original_shake_frame_y: int = 0
var original_shake_offset: Vector2 = Vector2.ZERO
var original_shake_accumulator: float = 0.0
const ORIGINAL_SHAKE_FPS: float = 30.0
# Step111：BattlePlaceholder 自身使用的原版动画 FPS。ManifestFighter 里也有同名概念，但脚本作用域不共享。
const ORIGINAL_FPS: float = 30.0
const ORIGINAL_SHAKE_DEFAULT_TIME: float = 0.5
# EffectCtrler.slowDown / GameCtrler.slow 的局部化实现：
# 原版 slow(rate) 会把角色主逻辑速度除以 rate、动画 FPS 改为 30/rate、特效动画 gap 改为 30/rate。
# Godot 侧不使用 Engine.time_scale，避免 HUD、音频、KO 流程被全局拖慢；只给战斗对象/特效对象注入 original_time_scale。
const ORIGINAL_SLOW_DEFAULT_RATE: float = 1.5
var original_slow_active: bool = false
var original_slow_rate: float = 1.0
var original_slow_time_left: float = 0.0
var original_slow_has_auto_resume: bool = false
var shine_overlay: ColorRect
var shine_alpha: float = 0.0

const COMBO_RESET_TIME := 1.25
# Step43：原版 GameConfig.as / FighterMain.as 怒气与 HP 数值。
# GameConfig.FIGHTER_HP_MAX=1000；FighterTester.as 中 fighterHP=2，因此当前测试/课程 Demo 初始 HP=2000。
const ORIGINAL_FIGHTER_HP_MAX := 1000.0
const ORIGINAL_FIGHTER_HP_RATE := 2.0
const ORIGINAL_FIGHTER_DEMO_HP_MAX := ORIGINAL_FIGHTER_HP_MAX * ORIGINAL_FIGHTER_HP_RATE
const ORIGINAL_QI_MAX := 300.0
const ORIGINAL_ENERGY_MAX := 100.0
const ORIGINAL_FZQI_MAX := 100.0
const ORIGINAL_START_QI := 0.0
const ORIGINAL_START_ENERGY := 100.0
const ORIGINAL_START_FZQI := 100.0
# GameConfig.as：命中/受击怒气增量。
const QI_ADD_HIT_BISHA_RATE := 0.0
const QI_ADD_HIT_RATE := 0.16
const QI_ADD_HIT_BULLET_RATE := 0.10
const QI_ADD_HIT_ATTACKER_RATE := 0.15
const QI_ADD_HIT_ASSISTER_RATE := 0.15
const QI_ADD_HIT_MAX := 15.0
const QI_ADD_HURT_RATE := 0.085
const QI_ADD_HURT_MAX := 20.0
# 原版 GameConfig.HURT_GAP_FRAME = 4；持续攻击面每 4 个动画帧可再次命中一次。
const ORIGINAL_REHIT_GAP_FRAMES := 4.0
const ORIGINAL_NARUTO_PROJECTILE_REHIT_FRAMES := 4.0

# Step56：原版 EffectModel.as / EffectCtrl.as 中命中特效的声音来源。
# 原版 doHitEffect(hitvo, hitRect) 会先按 hitType 取得 EffectVO，再由 EffectView.start(playSound=true) 播放 EffectVO.sound。
# Step55 为避免预渲染 PNG common hit 在 bisha 多段命中时形成“电视雪花”，跳过了 bisha common sprite，
# 但不能跳过原版命中声音；因此 bisha 系 HitVO 走 sound-only，视觉仍由 XG_bs / XG_cbs 承担。
const ORIGINAL_HIT_SOUND_BY_TYPE := {
	1: "snd_kan1",       # HitType.KAN -> XG_kan2
	2: "snd_hit2",       # HitType.DA -> XG_qdj
	3: "snd_hit_heavy",  # HitType.DA_HEAVY -> XG_qdjx
	4: "snd_hit2",       # HitType.MAGIC -> XG_mfdj
	5: "snd_mfdjx",      # HitType.MAGIC_HEAVY -> XG_mfdjx
	6: "snd_kan2",       # HitType.KAN_HEAVY -> XG_kanx2
	7: "snd_hit_fire",
	8: "snd_hit_ice",
	9: "snd_hit_dian",
	11: "snd_hit_cache"
}


# Step81：按原版 EffectModel.as 统一还原所有命中特效反馈参数。
# 原版 EffectCtrl.doEffectVO 会在播放 EffectVO 后统一处理 freeze / shake / shine；
# 之前 Godot 只对电击和少数重击做近似，导致 J/连续J、技能、必杀的 hit stop 与震屏偏差。
# 这里不改变 HitVO、攻击面、伤害、怒气，只补齐视觉/反馈层。
const ORIGINAL_HIT_EFFECT_META := {
	1: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0},
	2: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0},
	3: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	4: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0},
	5: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	6: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	7: {"freeze": 0.40, "shine_color": Color(1.0, 1.0, 0.4039, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	8: {"freeze": 0.40, "shine_color": Color(0.6392, 0.8980, 0.9608, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	9: {"freeze": 0.40, "shine_color": Color(0.5098, 0.5333, 0.8235, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	11: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0}
}

const ORIGINAL_DEFENSE_EFFECT_META := {
	1: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0},
	2: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0},
	3: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.10, "shake_pow": 6.0, "shake_time": 0.40},
	4: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0},
	5: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.15, "shake_pow": 6.0, "shake_time": 0.40},
	6: {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.10, "shake_pow": 6.0, "shake_time": 0.40},
	7: {"freeze": 0.40, "shine_color": Color(1.0, 1.0, 0.4039, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	8: {"freeze": 0.40, "shine_color": Color(0.6392, 0.8980, 0.9608, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	9: {"freeze": 0.40, "shine_color": Color(0.5098, 0.5333, 0.8235, 1), "shine_alpha": 0.20, "shake_pow": 6.0, "shake_time": 0.40},
	11: {"freeze": 0.05, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_pow": 0.0, "shake_time": 0.0}
}

const ORIGINAL_STEEL_HIT_META := {"freeze": 0.40, "shine_color": Color(1, 1, 1, 1), "shine_alpha": 0.20, "shake_pow": 0.0, "shake_time": 0.0}
const ORIGINAL_BREAK_DEF_META := {"freeze": 0.50, "shine_color": Color(1, 1, 1, 0.0), "shine_alpha": 0.0, "shake_x": 6.0, "shake_y": 0.0, "shake_time": 0.40}

# 原版 FightUI.showStart：startKOmc.gotoAndStop("start") 从 frame 9 起播。
# AS 事件帧：frame54 = fight_in，frame57 = fight，frame87 = COMPLETE。
# 因为从 label start(frame9) 开始，所以输入锁定应约为 (57-9)/30。
const START_LABEL_FRAME: float = 9.0
const START_FIGHT_IN_FRAME: float = 54.0
const START_FIGHT_FRAME: float = 57.0
const START_COMPLETE_FRAME: float = 87.0
const ROUND_INTRO_TOTAL_TIME: float = (START_COMPLETE_FRAME - START_LABEL_FRAME) / 30.0
const ROUND_INTRO_FIGHT_IN_TIME: float = (START_FIGHT_IN_FRAME - START_LABEL_FRAME) / 30.0
const ROUND_INTRO_FIGHT_TIME: float = (START_FIGHT_FRAME - START_LABEL_FRAME) / 30.0

# 原版 showEnd：KO 前 500ms 先做 hit_end/shine/shake/snd_over_hit；随后 startKOmc 播 ko label。
const KO_PRE_DELAY_TIME: float = 0.5
const KO_ANIM_TIME: float = (189.0 - 144.0) / 30.0
const WINNER_ANIM_TIME: float = (209.0 - 199.0) / 30.0
const TIMEOVER_ANIM_TIME: float = (262.0 - 219.0) / 30.0
const DRAWGAME_ANIM_TIME: float = (308.0 - 266.0) / 30.0
const WINNER_DELAY_AFTER_KO: float = 2.0
const WINNER_DELAY_AFTER_TIMEOVER: float = 1.0

# Step64：原版 GameStartCtrler / GameEndCtrler 审计。
# 开场：cameraFocusOne(P1) -> P1.sayIntro() -> cameraFocusOne(P2) -> P2.sayIntro() -> cameraResume() -> showStart(Round/Fight)。
# 结算：playKO/showEnd 等待败者进入 DEAD/倒地流程后，cameraFocusOne(winner) / showWinner，随后 GameEndCtrler 调 winner.win() 并保持约 3 秒。
const ORIGINAL_CAMERA_FOCUS_ONE_ZOOM: float = 3.5
const ORIGINAL_START_FOCUS_HOLD_TIME: float = 0.5
const ORIGINAL_START_AFTER_INTRO_HOLD_TIME: float = 0.3
const ORIGINAL_START_RESUME_HOLD_TIME: float = 0.1
const ORIGINAL_WINNER_FOCUS_HOLD_TIME: float = 0.5
const ORIGINAL_WIN_ACTION_HOLD_TIME: float = 33.0 / 30.0 # Aizen Step75：胜利动作停在 win/0033.png 后立即弹出结算菜单。Naruto Step131 会按动作帧数计算。
# Step66：原版 cameraFocusOne(display) 聚焦的是 Flash 显示对象；当前 ManifestFighter 使用 centered PNG，
# Node2D.position 不是可见人物中心。以下偏移来自当前 aizen actions_game 的透明 bbox 审计：
# idle 中心约 +82.5px，开场平均 +88.1px，胜利平均 +80.3px；再乘 ORIGINAL_FIGHTER_SCALE。
const ORIGINAL_CAMERA_FOCUS_ONE_IDLE_CENTER_Y_FROM_NODE: float = 82.5 * ORIGINAL_FIGHTER_SCALE
const ORIGINAL_CAMERA_FOCUS_ONE_INTRO_CENTER_Y_FROM_NODE: float = 88.1 * ORIGINAL_FIGHTER_SCALE
const ORIGINAL_CAMERA_FOCUS_ONE_WIN_CENTER_Y_FROM_NODE: float = 80.3 * ORIGINAL_FIGHTER_SCALE
# mc_023.xml 声音层：开场 label index=1537，语音 sound_005 at 1553；声音 sound_013 at 1540；
# 胜利 label index=1596，语音 sound_009 at 1599。
const ORIGINAL_AIZEN_INTRO_SFX_DELAY: float = (1540.0 - 1537.0) / 30.0
const ORIGINAL_AIZEN_INTRO_VOICE_DELAY: float = (1553.0 - 1537.0) / 30.0
const ORIGINAL_AIZEN_WIN_VOICE_DELAY: float = (1599.0 - 1596.0) / 30.0
const ORIGINAL_AIZEN_INTRO_SFX_PATH: String = "res://assets/sfx/aizen/sound_013_intro_sfx.wav"
const ORIGINAL_AIZEN_INTRO_VOICE_PATH: String = "res://assets/sfx/aizen/sound_005_intro_voice.wav"
const ORIGINAL_AIZEN_WIN_VOICE_PATH: String = "res://assets/sfx/aizen/sound_009_win_voice.wav"

# 原版 FightTimeUI 从 GameCtrler.I.gameRunData.gameTime 读取。这里 Demo 默认 99 秒；设 -1 可显示无限。
const DEMO_GAME_TIME_MAX: int = -1

var round_intro_timer: float = 0.0
var fight_input_lock_timer: float = 0.0
var round_intro_phase: int = -1
var ko_sequence_timer: float = 0.0
var ko_winner_id: int = 0
var ko_perfect: bool = false
var ko_winner_shown: bool = false
# Step40：禁用旧 KO/Winner 黑底序列，使用自建结算菜单。
var round_end_menu: Control
var round_end_menu_title: Label
var round_end_menu_subtitle: Label
var round_end_menu_shown: bool = false
var ko_anim_phase: int = 0 # 0 none, 1 pre-delay, 2 ko/timeover anim, 3 winner delay, 4 done
var ko_draw_game: bool = false
var ko_timeover: bool = false
var game_time_left: float = float(DEMO_GAME_TIME_MAX)
var game_time_enabled: bool = DEMO_GAME_TIME_MAX >= 0
var time_over_finished: bool = false
var ko_score_added: bool = false

# Step64：开场 / 胜利镜头特写状态。
var original_start_sequence_active: bool = false
var original_start_step: int = -1
var original_start_hold_timer: float = 0.0
var original_start_intro_started: bool = false
var original_camera_focus_one_active: bool = false
var original_camera_focus_one_target: Node2D = null
var original_round_end_winner_action_started: bool = false
# Step66：按原版时间轴延迟播放“开场/胜利”声音层，不直接用立即播放替代。
var original_timeline_sfx_events: Array = []


# Step45：战斗暂停菜单。按 Esc 暂停战斗，打开半透明界面；战斗对象停止 process，AudioManager 继续播放菜单音效。
var battle_paused: bool = false
var pause_root: Control
var pause_main_panel: Control
var pause_volume_panel: Control
var pause_combo_panel: Control
var pause_volume_slider: HSlider
var pause_volume_percent_label: Label

var attack_debug_layer: Control
var attack_debug_box: ColorRect
var attack_debug_label: Label
var target_hurt_debug_box: ColorRect
var target_hurt_debug_label: Label
var attack_debug_enabled: bool = DEBUG_ORIGINAL_ATTACK_BOX_DEFAULT
var active_original_hitbox: String = ""
var current_attack_world_rect: Rect2 = Rect2()
var current_attack_label: String = ""
var current_hit_vo_id: String = ""
var active_attacker_has_hit: bool = false
var active_attack_key: String = ""

var pending_hit_target_checker: String = ""
var pending_hit_target_source_action: String = ""
var pending_hit_target_action: String = ""
var pending_hit_target_enabled: bool = false
var attack_skill2_1_ready: bool = false
var attack_skill2_next_attack_ready: bool = false
# Step82：原版 setAttack()/setSkill2() 是时间轴打开的连招窗口；
# 玩家提前按下的 justDownDelay 输入会在窗口出现的同一帧被消化，而不是等动作播完。
var p1_next_attack_ready: bool = false
var p1_next_attack_action: String = ""
var p1_chain_skill2_ready: bool = false
# 原版 setZhao1()：允许下一次 U 走招1。当前只在对应窗口内置位，使用后清空。
var p1_zhao1_ready: bool = false

# 第 13 步：空中 J / U / I 的原版衔接窗口。
# 跳砍第 9 帧 setBishaAIR + setSkillAIR 后，原版允许继续接空中 U 或空中 I。
var p1_air_skill_ready: bool = false
var p1_air_bisha_ready: bool = false
var p2_air_skill_ready: bool = false
var p2_air_bisha_ready: bool = false

# 第 10 步补充：P2 最小攻击测试，用来验证原版 setHurtAction 反击逻辑。
# 这不是最终 P2 控制方案，只是为了让 P1 的 S+J “砍技1”能被真实 HitVO 打中后转入 砍技1_HA。
var p2_attack_debug_box: ColorRect
var p2_attack_debug_label: Label
var p1_hurt_debug_box: ColorRect
var p1_hurt_debug_label: Label
var p2_test_attack_has_hit: bool = false
var p2_test_attack_key: String = ""
var p2_active_original_hitbox: String = ""
var p2_active_attacker_follow_target: bool = false
var p2_active_attacker_effect_name: String = ""
var p2_active_attacker_offset: Vector2 = Vector2.ZERO
var p2_active_attacker_original_origin: Vector2 = Vector2.ZERO
var p2_active_attacker_facing: int = -1
var p2_pending_hit_target_checker: String = ""
var p2_pending_hit_target_source_action: String = ""
var p2_pending_hit_target_action: String = ""
var p2_pending_hit_target_enabled: bool = false
var p2_attack_skill2_1_ready: bool = false
var p2_attack_skill2_next_attack_ready: bool = false
var p2_next_attack_ready: bool = false
var p2_next_attack_action: String = ""
var p2_chain_skill2_ready: bool = false
var p2_zhao1_ready: bool = false

# Step126：Naruto mc_ctrler.fire(zh1atm/zh2atm) 原版 Bullet 状态。
# fire() 不是普通主时间轴 hitbox；它会把 zh1atm/zh2atm 转成 Bullet，按 start/hit/hold/hits 移动和重复命中。
var p1_original_bullets: Array = []
var p2_original_bullets: Array = []

# 原版 justHitToPlay：只检查当前动作中刚命中的攻击 ID。
var p1_last_hit_vo_id: String = ""
var p1_last_hit_action: String = ""
var p2_last_hit_vo_id: String = ""
var p2_last_hit_action: String = ""


const Assist = preload("res://scripts/character/OriginalAssist.gd")
var assists: Array = []

func _ready() -> void:
	preloaded_battle_resources.assign(GameData.pending_battle_resources)
	GameData.pending_battle_resources.clear()
	var contact_pass := ContactPass.new()
	contact_pass.process_priority = 1
	add_child(contact_pass)
	print("BattlePlaceholder ready")
	configure_selected_map()
	AudioManager.play_original_fight_music(selected_map_id, GameData.p1_character, GameData.p2_character)
	create_background()
	create_ui()
	create_attack_debug_layer()
	load_naruto_stage1_hit_vo()
	spawn_fighters()
	update_original_camera(0.0, true)
	start_round_intro()
	audit_original_core_battle_once()
	audit_original_final_stage_once()


func configure_selected_map() -> void:
	selected_map_id = GameData.selected_map
	if selected_map_id in ["", "default"]: selected_map_id = "GenSe"
	if selected_map_id == "random":
		var entries: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OriginalMapStageScript.CATALOG)).maps
		selected_map_id = str(entries.keys().pick_random())
	map_data = OriginalMapStageScript.get_map_data(selected_map_id)
	if map_data.is_empty():
		push_warning("Unknown map: " + selected_map_id + "; using GenSe")
		selected_map_id = "GenSe"
		map_data = OriginalMapStageScript.get_map_data(selected_map_id)
	ORIGINAL_STAGE_SIZE = Vector2(float(map_data.stage_size[0]), float(map_data.stage_size[1]))
	ORIGINAL_MAP_LEFT = float(map_data.left)
	ORIGINAL_MAP_RIGHT = float(map_data.right)
	ORIGINAL_MAP_BOTTOM = float(map_data.bottom)
	ORIGINAL_PLAYER_BOTTOM = float(map_data.player_bottom)
	ORIGINAL_CAMERA_OFFSET_Y = float(map_data.camera_offset)
	GROUND_Y = ORIGINAL_PLAYER_BOTTOM - ORIGINAL_FIGHTER_FOOT_OFFSET_Y
	P1_START_POS = Vector2(float(map_data.p1[0]), float(map_data.p1[1]) - ORIGINAL_FIGHTER_FOOT_OFFSET_Y)
	P2_START_POS = Vector2(float(map_data.p2[0]), float(map_data.p2[1]) - ORIGINAL_FIGHTER_FOOT_OFFSET_Y)


func create_background() -> void:
	game_layer = Node2D.new()
	game_layer.name = "OriginalGameLayer"
	game_layer.z_index = 1
	add_child(game_layer)
	map_stage = OriginalMapStageScript.new()
	map_stage.name = "OriginalMapStage"
	add_child(map_stage)
	move_child(map_stage, 0)
	map_stage.setup(selected_map_id, game_layer)


func create_ui() -> void:
	fight_hud = FightHud.new()
	fight_hud.name = "FightHud"
	fight_hud.z_index = 200
	fight_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fight_hud)
	if fight_hud.has_method("setup"):
		fight_hud.call("setup", GameData.p1_character, GameData.p2_character)
	for second in [false,true]:
		var assist := Assist.new()
		game_layer.add_child(assist)
		assist.setup(GameData.p2_assist if second else GameData.p1_assist,second,fight_hud)
		assists.append(assist)


	# 保留一个独立 KO Label，避免旧场景里引用 ko_label 时报空；FightHud 自己也有 show_ko。
	ko_label = Label.new()
	ko_label.position = Vector2(250, 220)
	ko_label.size = Vector2(300, 90)
	ko_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ko_label.add_theme_font_size_override("font_size", 64)
	ko_label.add_theme_color_override("font_color", Color(1, 0.15, 0.05, 1))
	ko_label.visible = false
	ko_label.z_index = 210
	add_child(ko_label)

	create_round_end_menu()
	create_pause_menu()


func create_pause_menu() -> void:
	if pause_root != null:
		return

	pause_root = Control.new()
	pause_root.name = "BattlePauseRoot"
	pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_root.z_index = 1300
	pause_root.visible = false
	pause_root.set_meta("keep_pause_ui", true)
	add_child(pause_root)

	var dim := ColorRect.new()
	dim.name = "PauseDimLayer"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.48)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_root.add_child(dim)

	pause_main_panel = create_pause_main_panel()
	pause_root.add_child(pause_main_panel)

	pause_volume_panel = create_pause_volume_panel()
	pause_volume_panel.visible = false
	pause_root.add_child(pause_volume_panel)

	pause_combo_panel = create_pause_combo_panel()
	pause_combo_panel.visible = false
	pause_root.add_child(pause_combo_panel)


func create_pause_panel(panel_name: String, panel_position: Vector2, panel_size: Vector2) -> Panel:
	var panel := Panel.new()
	panel.name = panel_name
	panel.position = panel_position
	panel.size = panel_size
	panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.01, 0.015, 0.02, 0.84)
	style.border_color = Color(1.0, 0.88, 0.28, 0.94)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func create_pause_main_panel() -> Panel:
	var panel := create_pause_panel("PauseMainPanel", Vector2(250, 82), Vector2(300, 436))

	var title := Label.new()
	title.name = "PauseTitle"
	title.position = Vector2(24, 20)
	title.size = Vector2(252, 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	title.text = "暂停菜单"
	panel.add_child(title)

	var x: float = 44.0
	var y: float = 76.0
	var gap: float = 52.0
	var w: float = 212.0
	var h: float = 38.0
	var buttons := [
		["继续游戏", "_on_pause_continue_pressed"],
		["重新开始本局", "_on_pause_restart_pressed"],
		["返回选人", "_on_pause_character_select_pressed"],
		["返回标题", "_on_pause_main_menu_pressed"],
		["音量", "_on_pause_volume_pressed"],
		["技能连招表", "_on_pause_combo_pressed"]
	]

	for i in range(buttons.size()):
		var item: Array = buttons[i]
		var btn := create_pause_button(String(item[0]), Vector2(x, y + gap * i), Vector2(w, h))
		btn.pressed.connect(Callable(self, String(item[1])))
		panel.add_child(btn)

	return panel


func create_pause_volume_panel() -> Panel:
	var panel := create_pause_panel("PauseVolumePanel", Vector2(145, 128), Vector2(510, 260))
	var back := create_pause_back_button()
	back.pressed.connect(Callable(self, "_on_pause_back_to_main_pressed"))
	panel.add_child(back)

	var title := Label.new()
	title.position = Vector2(64, 20)
	title.size = Vector2(382, 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	title.text = "音量"
	panel.add_child(title)

	var speaker := Label.new()
	speaker.name = "SpeakerIcon"
	speaker.position = Vector2(64, 112)
	speaker.size = Vector2(56, 48)
	speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	speaker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	speaker.add_theme_font_size_override("font_size", 32)
	speaker.add_theme_color_override("font_color", Color(0.95, 0.95, 1.0, 1.0))
	speaker.text = "🔊"
	panel.add_child(speaker)

	pause_volume_slider = HSlider.new()
	pause_volume_slider.name = "MasterVolumeSlider"
	pause_volume_slider.position = Vector2(132, 122)
	pause_volume_slider.size = Vector2(250, 32)
	pause_volume_slider.min_value = 0.0
	pause_volume_slider.max_value = 100.0
	pause_volume_slider.step = 1.0
	pause_volume_slider.value = get_pause_master_volume_percent()
	pause_volume_slider.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_volume_slider.value_changed.connect(Callable(self, "_on_pause_volume_value_changed"))
	panel.add_child(pause_volume_slider)

	pause_volume_percent_label = Label.new()
	pause_volume_percent_label.name = "MasterVolumePercent"
	pause_volume_percent_label.position = Vector2(392, 119)
	pause_volume_percent_label.size = Vector2(68, 34)
	pause_volume_percent_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pause_volume_percent_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	pause_volume_percent_label.add_theme_font_size_override("font_size", 20)
	pause_volume_percent_label.add_theme_color_override("font_color", Color(0.95, 0.95, 1.0, 1.0))
	panel.add_child(pause_volume_percent_label)
	update_pause_volume_label()

	panel.add_child(preload("res://scripts/ui/BackgroundMuteToggle.gd").new())
	return panel


func create_pause_combo_panel() -> Panel:
	var panel := create_pause_panel("PauseComboPanel", Vector2(42, 42), Vector2(716, 516))
	var back := create_pause_back_button()
	back.pressed.connect(Callable(self, "_on_pause_back_to_main_pressed"))
	panel.add_child(back)

	var title := Label.new()
	title.position = Vector2(70, 18)
	title.size = Vector2(576, 36)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	title.text = "技能连招表"
	panel.add_child(title)

	var split := ColorRect.new()
	split.position = Vector2(357, 72)
	split.size = Vector2(2, 405)
	split.color = Color(1.0, 0.9, 0.35, 0.35)
	split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(split)

	var p1_head := create_pause_combo_header("P1", Vector2(68, 70), Vector2(260, 28))
	panel.add_child(p1_head)
	var p2_head := create_pause_combo_header("P2", Vector2(388, 70), Vector2(260, 28))
	panel.add_child(p2_head)

	var p1_text := Label.new()
	p1_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	p1_text.add_theme_font_size_override("font_size", 15)
	p1_text.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 1.0))
	p1_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p1_text.text = get_pause_combo_text_p1()
	var p1_text_scroll := ScrollContainer.new()
	p1_text_scroll.position = Vector2(70, 106)
	p1_text_scroll.size = Vector2(282, 380)
	p1_text_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(p1_text_scroll)
	p1_text_scroll.add_child(p1_text)

	var p2_text := Label.new()
	p2_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p2_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	p2_text.add_theme_font_size_override("font_size", 15)
	p2_text.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 1.0))
	p2_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p2_text.text = get_pause_combo_text_p2()
	var p2_text_scroll := ScrollContainer.new()
	p2_text_scroll.position = Vector2(390, 106)
	p2_text_scroll.size = Vector2(282, 380)
	p2_text_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(p2_text_scroll)
	p2_text_scroll.add_child(p2_text)
	return panel


func create_pause_combo_header(text_value: String, pos: Vector2, size_value: Vector2) -> Label:
	var label := Label.new()
	label.position = pos
	label.size = size_value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	label.text = text_value
	return label


func create_pause_button(text_value: String, pos: Vector2, size_value: Vector2) -> Button:
	var btn := Button.new()
	btn.name = "PauseButton_" + text_value
	btn.text = text_value
	btn.position = pos
	btn.size = size_value
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", Color(0.95, 0.95, 1.0, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.36, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.65, 0.9, 1.0, 1.0))
	btn.add_theme_constant_override("h_separation", 10)
	btn.add_theme_stylebox_override("normal", make_pause_button_style(Color(0.07, 0.08, 0.10, 0.70), Color(0.55, 0.55, 0.60, 0.70)))
	btn.add_theme_stylebox_override("hover", make_pause_button_style(Color(0.12, 0.12, 0.14, 0.88), Color(1.0, 0.95, 0.65, 0.95)))
	btn.add_theme_stylebox_override("pressed", make_pause_button_style(Color(0.08, 0.16, 0.24, 0.92), Color(0.65, 0.9, 1.0, 1.0)))
	btn.mouse_entered.connect(Callable(self, "_play_pause_hover_sfx"))
	btn.focus_entered.connect(Callable(self, "_play_pause_hover_sfx"))
	return btn


func create_pause_back_button() -> Button:
	var btn := create_pause_button("←", Vector2(18, 16), Vector2(42, 34))
	btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.add_theme_font_size_override("font_size", 24)
	return btn


func make_pause_button_style(bg_color: Color, border_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 14.0
	style.content_margin_right = 8.0
	return style


func handle_pause_escape_input() -> void:
	if round_end_menu_shown or ko_finished or original_round_end_actions_applied:
		return
	if not battle_paused:
		set_battle_paused(true)
		return
	if pause_volume_panel != null and pause_volume_panel.visible:
		show_pause_main_panel()
		return
	if pause_combo_panel != null and pause_combo_panel.visible:
		show_pause_main_panel()
		return
	set_battle_paused(false)


func set_battle_paused(paused: bool) -> void:
	if battle_paused == paused:
		return
	battle_paused = paused
	if pause_root == null:
		create_pause_menu()
	if pause_root != null:
		pause_root.visible = battle_paused
	if battle_paused:
		show_pause_main_panel()
		_play_pause_open_sfx()
	else:
		clear_pause_input_edges()
	set_battle_world_processing_disabled(battle_paused)


func set_battle_world_processing_disabled(disabled: bool) -> void:
	for node in [game_layer, fight_hud, p1_effect, bisha_effect, common_effects, shadow_effects]:
		if node == null or not is_instance_valid(node):
			continue
		if disabled:
			(node as Node).process_mode = Node.PROCESS_MODE_DISABLED
		else:
			(node as Node).process_mode = Node.PROCESS_MODE_INHERIT


func clear_pause_input_edges() -> void:
	pending_action_keys.clear()
	sync_p2_input_edge_state()
	p2_attack_buffer_timer = 0.0
	p2_skill_buffer_timer = 0.0
	p2_bisha_buffer_timer = 0.0
	p2_jump_buffer_timer = 0.0
	p2_dash_buffer_timer = 0.0
	prev_j_pressed = false
	prev_k_pressed = false
	prev_l_pressed = false
	prev_u_pressed = false
	prev_i_pressed = false
	prev_p_pressed = false
	prev_t_pressed = false
	p1_attack_buffer_timer = 0.0
	p1_skill_buffer_timer = 0.0
	p1_bisha_buffer_timer = 0.0
	p1_jump_buffer_timer = 0.0
	p1_dash_buffer_timer = 0.0


func show_pause_main_panel() -> void:
	if pause_main_panel != null:
		pause_main_panel.visible = true
	if pause_volume_panel != null:
		pause_volume_panel.visible = false
	if pause_combo_panel != null:
		pause_combo_panel.visible = false


func show_pause_volume_panel() -> void:
	if pause_main_panel != null:
		pause_main_panel.visible = false
	if pause_volume_panel != null:
		pause_volume_panel.visible = true
	if pause_combo_panel != null:
		pause_combo_panel.visible = false
	if pause_volume_slider != null:
		pause_volume_slider.value = get_pause_master_volume_percent()
	update_pause_volume_label()


func show_pause_combo_panel() -> void:
	if pause_main_panel != null:
		pause_main_panel.visible = false
	if pause_volume_panel != null:
		pause_volume_panel.visible = false
	if pause_combo_panel != null:
		pause_combo_panel.visible = true


func _on_pause_continue_pressed() -> void:
	_play_pause_confirm_sfx()
	set_battle_paused(false)


func _on_pause_restart_pressed() -> void:
	_play_pause_confirm_sfx()
	battle_paused = false
	set_battle_world_processing_disabled(false)
	get_tree().reload_current_scene()


func _on_pause_character_select_pressed() -> void:
	_play_pause_confirm_sfx()
	battle_paused = false
	set_battle_world_processing_disabled(false)
	get_tree().change_scene_to_file("res://scenes/ui/CharacterSelect.tscn")


func _on_pause_main_menu_pressed() -> void:
	_play_pause_confirm_sfx()
	battle_paused = false
	set_battle_world_processing_disabled(false)
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _on_pause_volume_pressed() -> void:
	_play_pause_confirm_sfx()
	show_pause_volume_panel()


func _on_pause_combo_pressed() -> void:
	_play_pause_confirm_sfx()
	show_pause_combo_panel()


func _on_pause_back_to_main_pressed() -> void:
	_play_pause_confirm_sfx()
	show_pause_main_panel()


func _on_pause_volume_value_changed(value: float) -> void:
	if AudioManager != null and AudioManager.has_method("set_master_volume_percent"):
		AudioManager.call("set_master_volume_percent", value)
	else:
		apply_pause_master_volume_percent(value)
	update_pause_volume_label()


func get_pause_master_volume_percent() -> float:
	if AudioManager != null and AudioManager.has_method("get_master_volume_percent"):
		return float(AudioManager.call("get_master_volume_percent"))
	return 100.0


func apply_pause_master_volume_percent(value: float) -> void:
	var v: float = clampf(value, 0.0, 100.0)
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx < 0:
		bus_idx = 0
	if v <= 0.0:
		AudioServer.set_bus_mute(bus_idx, true)
		AudioServer.set_bus_volume_db(bus_idx, -80.0)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(v / 100.0))


func update_pause_volume_label() -> void:
	if pause_volume_percent_label == null:
		return
	var value: float = get_pause_master_volume_percent()
	if pause_volume_slider != null:
		value = float(pause_volume_slider.value)
	pause_volume_percent_label.text = str(int(round(value))) + "%"


func _play_pause_hover_sfx() -> void:
	if AudioManager != null and AudioManager.has_method("snd_select"):
		AudioManager.call("snd_select")


func _play_pause_confirm_sfx() -> void:
	if AudioManager != null and AudioManager.has_method("snd_confirm"):
		AudioManager.call("snd_confirm")


func _play_pause_open_sfx() -> void:
	if AudioManager != null and AudioManager.has_method("snd_menu_open"):
		AudioManager.call("snd_menu_open")


func get_pause_combo_text_p1() -> String:
	return preload("res://scripts/ui/CombatMoveList.gd").for_player(false, get_fighter_character_id(p1, GameData.p1_character), GameData.p1_assist)


func get_pause_combo_text_p2() -> String:
	return preload("res://scripts/ui/CombatMoveList.gd").for_player(true, get_fighter_character_id(p2, GameData.p2_character), GameData.p2_assist)


func create_hp_ui() -> void:
	var p1_back := ColorRect.new()
	p1_back.position = Vector2(20, 86)
	p1_back.size = Vector2(260, 14)
	p1_back.color = Color(0.05, 0.05, 0.05, 0.85)
	add_child(p1_back)

	p1_hp_bar = ColorRect.new()
	p1_hp_bar.position = p1_back.position
	p1_hp_bar.size = p1_back.size
	p1_hp_bar.color = Color(0.85, 0.15, 0.15, 0.95)
	add_child(p1_hp_bar)

	p1_hp_label = Label.new()
	p1_hp_label.position = Vector2(20, 102)
	p1_hp_label.size = Vector2(300, 22)
	p1_hp_label.add_theme_font_size_override("font_size", 14)
	p1_hp_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	add_child(p1_hp_label)

	var p2_back := ColorRect.new()
	p2_back.position = Vector2(520, 86)
	p2_back.size = Vector2(260, 14)
	p2_back.color = Color(0.05, 0.05, 0.05, 0.85)
	add_child(p2_back)

	p2_hp_bar = ColorRect.new()
	p2_hp_bar.position = p2_back.position
	p2_hp_bar.size = p2_back.size
	p2_hp_bar.color = Color(0.85, 0.15, 0.15, 0.95)
	add_child(p2_hp_bar)

	p2_hp_label = Label.new()
	p2_hp_label.position = Vector2(520, 102)
	p2_hp_label.size = Vector2(260, 22)
	p2_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_hp_label.add_theme_font_size_override("font_size", 14)
	p2_hp_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	add_child(p2_hp_label)

	var p1_qi_back := ColorRect.new()
	p1_qi_back.position = Vector2(20, 128)
	p1_qi_back.size = Vector2(260, 8)
	p1_qi_back.color = Color(0.05, 0.05, 0.05, 0.85)
	add_child(p1_qi_back)

	p1_qi_bar = ColorRect.new()
	p1_qi_bar.position = p1_qi_back.position
	p1_qi_bar.size = p1_qi_back.size
	p1_qi_bar.color = Color(0.15, 0.35, 1.0, 0.95)
	add_child(p1_qi_bar)

	var p1_energy_back := ColorRect.new()
	p1_energy_back.position = Vector2(20, 140)
	p1_energy_back.size = Vector2(260, 7)
	p1_energy_back.color = Color(0.05, 0.05, 0.05, 0.85)
	add_child(p1_energy_back)

	p1_energy_bar = ColorRect.new()
	p1_energy_bar.position = p1_energy_back.position
	p1_energy_bar.size = p1_energy_back.size
	p1_energy_bar.color = Color(1.0, 0.9, 0.2, 0.95)
	add_child(p1_energy_bar)

	p1_qi_label = Label.new()
	p1_qi_label.position = Vector2(20, 150)
	p1_qi_label.size = Vector2(300, 22)
	p1_qi_label.add_theme_font_size_override("font_size", 13)
	p1_qi_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	add_child(p1_qi_label)

	p1_combo_label = Label.new()
	p1_combo_label.position = Vector2(290, 118)
	p1_combo_label.size = Vector2(150, 42)
	p1_combo_label.add_theme_font_size_override("font_size", 24)
	p1_combo_label.add_theme_color_override("font_color", Color(1, 0.95, 0.2, 1))
	p1_combo_label.visible = false
	add_child(p1_combo_label)

	var p2_qi_back := ColorRect.new()
	p2_qi_back.position = Vector2(520, 128)
	p2_qi_back.size = Vector2(260, 8)
	p2_qi_back.color = Color(0.05, 0.05, 0.05, 0.85)
	add_child(p2_qi_back)

	p2_qi_bar = ColorRect.new()
	p2_qi_bar.position = p2_qi_back.position
	p2_qi_bar.size = p2_qi_back.size
	p2_qi_bar.color = Color(0.15, 0.35, 1.0, 0.95)
	add_child(p2_qi_bar)

	var p2_energy_back := ColorRect.new()
	p2_energy_back.position = Vector2(520, 140)
	p2_energy_back.size = Vector2(260, 7)
	p2_energy_back.color = Color(0.05, 0.05, 0.05, 0.85)
	add_child(p2_energy_back)

	p2_energy_bar = ColorRect.new()
	p2_energy_bar.position = p2_energy_back.position
	p2_energy_bar.size = p2_energy_back.size
	p2_energy_bar.color = Color(1.0, 0.9, 0.2, 0.95)
	add_child(p2_energy_bar)

	p2_qi_label = Label.new()
	p2_qi_label.position = Vector2(480, 150)
	p2_qi_label.size = Vector2(300, 22)
	p2_qi_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_qi_label.add_theme_font_size_override("font_size", 13)
	p2_qi_label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	add_child(p2_qi_label)

	p2_combo_label = Label.new()
	p2_combo_label.position = Vector2(360, 118)
	p2_combo_label.size = Vector2(150, 42)
	p2_combo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_combo_label.add_theme_font_size_override("font_size", 24)
	p2_combo_label.add_theme_color_override("font_color", Color(1, 0.95, 0.2, 1))
	p2_combo_label.visible = false
	add_child(p2_combo_label)

	ko_label = Label.new()
	ko_label.position = Vector2(250, 220)
	ko_label.size = Vector2(300, 90)
	ko_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ko_label.add_theme_font_size_override("font_size", 64)
	ko_label.add_theme_color_override("font_color", Color(1, 0.15, 0.05, 1))
	ko_label.visible = false
	add_child(ko_label)


func get_character_manifest_path(char_id: String) -> String:
	var id := char_id.to_lower()
	var path := "res://assets/characters/%s/%s_game_manifest.json" % [id,id]
	return path if FileAccess.file_exists(path) else ""

func get_character_effect_manifest_path(char_id: String) -> String:
	var id := char_id.to_lower()
	var path := "res://assets/characters/%s/%s_effect_manifest.json" % [id,id]
	return path if FileAccess.file_exists(path) else ""


func get_fighter_character_id(fighter: Variant, fallback: String = "aizen") -> String:
	if fighter != null and is_instance_valid(fighter) and fighter is Object:
		var obj := fighter as Object
		if obj.has_meta("character_id"):
			return str(obj.get_meta("character_id"))
		if obj.has_method("get_original_character_id"):
			return str(obj.call("get_original_character_id"))
	return fallback


func create_manifest_fighter_for_character(char_id: String, pos: Vector2, facing_dir: int):
	var manifest_path: String = get_character_manifest_path(char_id)
	if manifest_path == "" or not FileAccess.file_exists(manifest_path):
		print("Manifest not found for character, fallback placeholder: ", char_id, " path=", manifest_path)
		return create_placeholder_player(char_id, pos)

	var fighter = ManifestFighter.new()
	fighter.set_meta("character_id", char_id.to_lower())
	game_layer.add_child(fighter)
	fighter.position = pos
	fighter.ground_y = GROUND_Y
	fighter.configure_stage_geometry(GROUND_Y, map_stage.get_platforms(ORIGINAL_FIGHTER_FOOT_OFFSET_Y))
	fighter.scale = Vector2(ORIGINAL_FIGHTER_SCALE, ORIGINAL_FIGHTER_SCALE)
	fighter.z_index = 10
	fighter.setup(manifest_path)
	apply_original_default_battle_stats(fighter)
	fighter.set_facing(facing_dir)

	return fighter


func spawn_fighters() -> void:
	p1 = create_manifest_fighter_for_character(GameData.p1_character, P1_START_POS, 1)
	if p1 != null and p1.has_signal("frame_event"):
		p1.frame_event.connect(_on_p1_frame_event)

	p2 = create_manifest_fighter_for_character(GameData.p2_character, P2_START_POS, -1)
	if p2 != null and p2.has_signal("frame_event"):
		p2.frame_event.connect(_on_p2_frame_event)

	if p1 is ManifestFighter:
		p1.opponent = p2 as Node2D
		p1.original_map_bounds_resolver = Callable(self,"clamp_fighter_to_original_map_bounds").bind(p1)
	if p2 is ManifestFighter:
		p2.opponent = p1 as Node2D
		p2.original_map_bounds_resolver = Callable(self,"clamp_fighter_to_original_map_bounds").bind(p2)
	spawn_effect_players()


func apply_original_default_battle_stats(fighter) -> void:
	# 原版来源：GameLogic.resetFighterHP + GameConfig.FIGHTER_HP_MAX + FighterTester.fighterHP=2；
	# FighterMain 默认 qi=0 / qiMax=300 / energy=100 / fzqi=100。
	if fighter == null:
		return
	if not (fighter.has_method("add_qi") and fighter.has_method("use_qi")):
		return
	fighter.set("hp_max", ORIGINAL_FIGHTER_DEMO_HP_MAX)
	fighter.set("hp", ORIGINAL_FIGHTER_DEMO_HP_MAX)
	fighter.set("qi_max", ORIGINAL_QI_MAX)
	fighter.set("qi", ORIGINAL_START_QI)
	fighter.set("energy_max", ORIGINAL_ENERGY_MAX)
	fighter.set("energy", ORIGINAL_START_ENERGY)
	fighter.set("fzqi_max", ORIGINAL_FZQI_MAX)
	fighter.set("fzqi", ORIGINAL_START_FZQI)


func setup_effect_player_for_character(effect_player: EffectPlayer, char_id: String) -> void:
	var path: String = get_character_effect_manifest_path(char_id)
	if path != "" and FileAccess.file_exists(path):
		effect_player.setup(path)
	else:
		print("Effect manifest not found for ", char_id, ", using Aizen fallback only if present. path=", path)
		if FileAccess.file_exists("res://assets/characters/aizen/aizen_effect_manifest.json"):
			effect_player.setup("res://assets/characters/aizen/aizen_effect_manifest.json")


func spawn_effect_players() -> void:
	p1_effect = EffectPlayer.new()
	p1_effect.z_index = 20
	game_layer.add_child(p1_effect)
	p1_effect.setup(get_character_effect_manifest_path(get_fighter_character_id(p1, GameData.p1_character)))

	p2_effect = EffectPlayer.new()
	p2_effect.z_index = 20
	game_layer.add_child(p2_effect)
	p2_effect.setup(get_character_effect_manifest_path(get_fighter_character_id(p2, GameData.p2_character)))

	shadow_effects = ShadowEffectLayer.new()
	shadow_effects.name = "OriginalShadowEffectLayer"
	shadow_effects.z_index = 9
	game_layer.add_child(shadow_effects)

	common_effects = CommonEffectLayer.new()
	common_effects.z_index = 80
	game_layer.add_child(common_effects)

	bisha_effect = BishaEffectPlayer.new()
	add_child(bisha_effect)
	bisha_effect.setup_world_effect(game_layer)
	bisha_effect.z_index = 100

	create_shine_overlay()


func create_shine_overlay() -> void:
	if shine_overlay != null:
		return
	shine_overlay = ColorRect.new()
	shine_overlay.name = "OriginalShineOverlay"
	shine_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	shine_overlay.color = Color(1, 1, 1, 0)
	shine_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shine_overlay.z_index = 190
	add_child(shine_overlay)


func create_placeholder_player(char_id: String, pos: Vector2) -> Label:
	var label := Label.new()
	label.text = char_id
	label.position = pos - Vector2(60, 100)
	label.size = Vector2(160, 50)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.z_index = 10
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	label.set_meta("ground_pos", pos)
	if game_layer != null:
		game_layer.add_child(label)
	else:
		add_child(label)
	return label


func _process(delta: float) -> void:
	contacts_pending = false
	if Input.is_action_just_pressed("ui_cancel"):
		handle_pause_escape_input()
		return

	if battle_paused:
		return

	update_original_timeline_sfx_events(delta)

	if ORIGINAL_DEV_KEYS_ENABLED and Input.is_key_pressed(KEY_H):
		if not has_meta("h_down"):
			set_meta("h_down", true)
			attack_debug_enabled = not attack_debug_enabled
			if not attack_debug_enabled:
				clear_original_attack_box()
	else:
		if has_meta("h_down"):
			remove_meta("h_down")

	update_original_slow_down(delta)
	update_original_visual_feedback(delta)
	update_round_intro(delta)
	update_ko_sequence(delta)
	if ko_finished or original_round_end_actions_applied:
		force_clear_bisha_after_round_end()
		force_hide_legacy_blackout_layers()
		if ko_anim_phase == 6 and not round_end_menu_shown:
			show_round_end_menu()
	# 原版 EffectCtrler.renderAnimate() 每帧 render ShadowEffectView。
	# 即使当前 hit-stop 锁住战斗输入，残影自身仍继续衰减。
	# ShadowEffectLayer 是 Node2D 子节点，会自动 _process；这里不需要手动 tick。

	if p1 == null and p2 == null:
		return

	if original_bisha_stage_mode_active:
		if is_instance_valid(original_ghost_caster):
			step_original_ghost_step(delta * get_original_slow_time_scale())
		# EffectCtrler iterates its live target vector. Removal may defer the next
		# simultaneous caster by one 30 Hz animation tick, as in native Flash.
		var caster_index := 0
		while caster_index < cinematic_casters.size():
			var active_caster: Node = cinematic_casters[caster_index]
			if active_caster in assists:
				var second: bool = active_caster == assists[1]
				active_caster.step(delta * get_original_slow_time_scale(),false,p2 if second else p1,p1 if second else p2,self,second)
			if active_caster not in cinematic_casters and caster_index < cinematic_casters.size():
				# The shifted target misses this shared 30 Hz animation pass.
				cinematic_casters[caster_index].frame_timer = 0.0
			caster_index += 1
		update_original_camera(delta)
		return

	if hit_stop_timer > 0.0:
		hit_stop_timer -= delta
		if hit_stop_timer > 0.000001:
			update_hp_ui()
			update_resource_ui()
			update_original_camera(delta)
			return
		hit_stop_timer = 0.0
		set_hit_stop_nodes(false)

	refresh_original_bounds_camera_snapshot()
	update_attacker_follow_target()
	update_p2_attacker_follow_target()
	update_original_move_target(delta * get_original_slow_time_scale())
	contacts_pending = true
	update_original_naruto_bullets(delta * get_original_slow_time_scale())
	update_hp_ui()
	# 先更新 combo 计时，再刷新 HUD；否则 combo 归零后的这一帧仍会把上一帧 HITS 贴图写回去。
	update_combo_timers(delta)
	update_resource_ui()
	update_fight_timer(delta)
	check_ko_state()
	# Step71：KO 以后原版切到 GameEndCtrl/FightUI 结算流程，战斗输入、持续攻击面、身体分离都不应再运行。
	# 旧逻辑只让 handle_p1_input/handle_p2_input 因 ko_finished return，但后面的 resolve_original_cross_collision 仍可能在输入锁结束后推开胜者，
	# 造成“胜利动作播完后突然移动一段距离”。这里保留相机/KO 序列更新，直接跳过剩余战斗逻辑。
	if ko_finished or original_round_end_actions_applied:
		# Step78：原版 GameMainLogicCtrler 在 GameEndCtrl 结算期间仍会运行 renderGameSprite()，
		# 其中 GameLogic.fixGameSpritePosition() 会把败者夹回地图/镜头边界。
		# 但不再运行身体分离，避免回合结束后胜者被挤动。
		clamp_fighters_to_original_map_bounds()
		force_reapply_original_world_locked_positions()
		update_original_camera(delta)
		return
	if fight_input_lock_timer > 0.0:
		update_original_camera(delta)
		return
	if p1 != null and not as_bool(p1.get("in_air")):
		p1_air_skill_ready = false
		p1_air_bisha_ready = false
	var assist_input_keys := pending_action_keys.duplicate()
	handle_p1_input(delta * get_original_slow_time_scale())
	handle_p2_input(delta * get_original_slow_time_scale())
	assists[0].step(0.0,assist_input_keys.has(KEY_O),p1,p2,self,false)
	assists[1].step(0.0,assist_input_keys.has(KEY_KP_6) or assist_input_keys.has(KEY_6),p2,p1,self,true)
	pending_action_keys.clear()
	# 原版每帧先 fixGameSpritePosition，再 checkBodyHit；这里先夹边界并记录 isTouchSide，
	# 再按原版重叠/速度/重量逻辑做双方身体挤压。
	clamp_fighters_to_original_map_bounds()
	force_reapply_original_world_locked_positions()
	if ORIGINAL_DEV_KEYS_ENABLED:
		handle_p2_debug_input()
	update_original_camera(delta)




func force_reapply_original_world_locked_positions() -> void:
	# Step33：本帧最后兜底，确保 U/招1 这类原版无根移动动作不会被父级逻辑或碰撞分离再次移动。
	if p1 != null and p1.has_method("force_reapply_original_no_world_move_anchor"):
		p1.force_reapply_original_no_world_move_anchor()
	if p2 != null and p2.has_method("force_reapply_original_no_world_move_anchor"):
		p2.force_reapply_original_no_world_move_anchor()


func is_original_aizen_fighter(fighter: Variant) -> bool:
	# 当前 2P Demo 双方都是 Aizen；这里仍按 manifest_path 做保护，避免以后其他角色误播蓝染时间轴语音。
	if fighter == null or not is_instance_valid(fighter):
		return false
	if fighter is Object:
		var manifest_value = (fighter as Object).get("manifest_path")
		if typeof(manifest_value) == TYPE_STRING:
			return String(manifest_value).to_lower().find("aizen") >= 0
	return false


func schedule_original_timeline_sfx(path: String, delay: float, volume_db: float = -2.0, tag: String = "") -> void:
	if path == "":
		return
	var event: Dictionary = {
		"time": maxf(0.0, delay),
		"path": path,
		"volume": volume_db,
		"tag": tag
	}
	original_timeline_sfx_events.append(event)


func clear_original_timeline_sfx_events() -> void:
	original_timeline_sfx_events.clear()


func update_original_timeline_sfx_events(delta: float) -> void:
	for i: int in range(original_timeline_sfx_events.size() - 1, -1, -1):
		var event: Dictionary = original_timeline_sfx_events[i]
		var remain: float = float(event.get("time", 0.0)) - delta
		if remain <= 0.0:
			var path: String = String(event.get("path", ""))
			var volume: float = float(event.get("volume", -2.0))
			if path != "":
				AudioManager.play_sfx(path, volume)
			original_timeline_sfx_events.remove_at(i)
		else:
			event["time"] = remain
			original_timeline_sfx_events[i] = event


func play_original_aizen_intro_timeline_sounds(fighter: Variant) -> void:
	# 原版 mc_023.xml：开场 label index=1537；
	# “声音”层 sound_013 at 1540，“语音”层 sound_005 at 1553。
	if not is_original_aizen_fighter(fighter):
		return
	schedule_original_timeline_sfx(ORIGINAL_AIZEN_INTRO_SFX_PATH, ORIGINAL_AIZEN_INTRO_SFX_DELAY, -3.0, "aizen_intro_sfx_sound_013")
	schedule_original_timeline_sfx(ORIGINAL_AIZEN_INTRO_VOICE_PATH, ORIGINAL_AIZEN_INTRO_VOICE_DELAY, -2.0, "aizen_intro_voice_sound_005")


func play_original_aizen_win_timeline_sounds(fighter: Variant) -> void:
	# 原版 mc_023.xml：胜利 label index=1596；“语音”层 sound_009 at 1599。
	if not is_original_aizen_fighter(fighter):
		return
	schedule_original_timeline_sfx(ORIGINAL_AIZEN_WIN_VOICE_PATH, ORIGINAL_AIZEN_WIN_VOICE_DELAY, -2.0, "aizen_win_voice_sound_009")


func original_camera_focus_one(fighter: Variant, immediate: bool = false) -> void:
	# GameStage.cameraFocusOne(display)：camera.focus([display]); camera.setZoom(3.5); tweenSpd=2.5。
	if fighter != null and is_instance_valid(fighter) and fighter is Node2D:
		original_camera_focus_one_target = fighter as Node2D
		original_camera_focus_one_active = true
		if immediate:
			update_original_camera(0.0, true)


func original_camera_resume() -> void:
	# GameStage.cameraResume()：恢复双人 focus。
	original_camera_focus_one_active = false
	original_camera_focus_one_target = null


func _camera_focus_one_point(node: Variant, fallback: Vector2) -> Vector2:
	# 原版 GameStage.cameraFocusOne(display) 传入的是 FighterMain.getDisplay()，GameCamera.renderY 使用：
	# fy = display.y - screenHalf / zoom - mapBottomDistance。
	# 但当前 Godot 的 ManifestFighter 是 centered PNG：Node2D.position 对应导出帧中心/注册点，
	# 不等价于 Flash 显示对象的视觉中心。若直接聚焦 Node2D.position，会只看到半个人物。
	# 因此这里根据当前动作透明 bbox 的可见人物中心做一次坐标映射，不改变角色世界坐标、hitbox 或镜头公式。
	var pos: Vector2 = get_node_ground_pos(node, fallback)
	var offset: Vector2 = get_original_camera_focus_one_visual_offset(node)
	return pos + offset


func get_original_camera_focus_one_visual_offset(node: Variant) -> Vector2:
	var action_name: String = ""
	if node != null and is_instance_valid(node) and node is Object:
		var action_value = (node as Object).get("current_action")
		if typeof(action_value) == TYPE_STRING:
			action_name = String(action_value)
	match action_name:
		"intro":
			return Vector2(0.0, ORIGINAL_CAMERA_FOCUS_ONE_INTRO_CENTER_Y_FROM_NODE)
		"win":
			return Vector2(0.0, ORIGINAL_CAMERA_FOCUS_ONE_WIN_CENTER_Y_FROM_NODE)
		_:
			return Vector2(0.0, ORIGINAL_CAMERA_FOCUS_ONE_IDLE_CENTER_Y_FROM_NODE)


func update_original_camera_focus_one(_delta: float, immediate: bool = false) -> void:
	if game_layer == null:
		return
	if original_camera_focus_one_target == null or not is_instance_valid(original_camera_focus_one_target):
		original_camera_resume()
		update_original_camera(_delta, immediate)
		return
	var fallback := P1_START_POS
	if original_camera_focus_one_target == p2:
		fallback = P2_START_POS
	var focus_center := _camera_focus_point(original_camera_focus_one_target, fallback) if original_bisha_super_camera_focus_active else _camera_focus_one_point(original_camera_focus_one_target, fallback)
	var target_zoom: float = maxf(0.001, ORIGINAL_CAMERA_FOCUS_ONE_ZOOM * GODOT_XIANSHI_CAMERA_VISUAL_SCALE)
	var view_size := ORIGINAL_GAME_SIZE / target_zoom
	var target_rect := Rect2(Vector2.ZERO, view_size)
	target_rect.position.x = focus_center.x - view_size.x * 0.5
	target_rect.position.y = focus_center.y - view_size.y * 0.5 - ORIGINAL_CAMERA_OFFSET_Y

	var min_x := float(map_data.camera_bounds[0])
	var max_x := maxf(min_x, ORIGINAL_STAGE_SIZE.x - view_size.x)
	var min_y := -1000.0 * target_zoom
	var max_y := maxf(min_y, ORIGINAL_MAP_BOTTOM - view_size.y)
	target_rect.position.x = clampf(target_rect.position.x, min_x, max_x)
	target_rect.position.y = clampf(target_rect.position.y, min_y, max_y)

	camera_target_zoom = target_zoom
	camera_target_logic_zoom = ORIGINAL_CAMERA_FOCUS_ONE_ZOOM
	camera_target_rect = target_rect

	if immediate:
		camera_zoom = target_zoom
		camera_rect = target_rect
	else:
		var camera_tween_speed: float = ORIGINAL_CAMERA_TWEEN_SPEED * original_slow_rate if original_slow_active else ORIGINAL_CAMERA_TWEEN_SPEED
		camera_zoom += (target_zoom - camera_zoom) / camera_tween_speed
		camera_rect.position += (target_rect.position - camera_rect.position) / camera_tween_speed
		camera_rect.size = ORIGINAL_GAME_SIZE / camera_zoom

	game_layer.scale = Vector2(camera_zoom, camera_zoom)
	game_layer.position = -camera_rect.position.round() * camera_zoom
	update_original_front_layer()


func update_original_camera(_delta: float, immediate: bool = false) -> void:
	if original_camera_focus_one_active:
		update_original_camera_focus_one(_delta, immediate)
		return
	if game_layer == null or p1 == null or p2 == null:
		return
	var p1_focus := _camera_focus_point(p1, P1_START_POS)
	var p2_focus := _camera_focus_point(p2, P2_START_POS)
	var left_focus := minf(p1_focus.x, p2_focus.x)
	var right_focus := maxf(p1_focus.x, p2_focus.x)
	var up_focus := minf(p1_focus.y, p2_focus.y)
	var down_focus := maxf(p1_focus.y, p2_focus.y)
	var distance_x: float = maxf(1.0, right_focus - left_focus)
	var distance_y: float = maxf(1.0, down_focus - up_focus)
	var zoom_x: float = ORIGINAL_GAME_SIZE.x / distance_x * ORIGINAL_CAMERA_MARGIN_RATE
	var zoom_y: float = ORIGINAL_GAME_SIZE.y / distance_y * ORIGINAL_CAMERA_MARGIN_RATE
	var original_logic_zoom: float = clampf(minf(zoom_x, zoom_y), ORIGINAL_CAMERA_AUTO_ZOOM_MIN, ORIGINAL_CAMERA_AUTO_ZOOM_MAX)
	var target_zoom: float = maxf(0.001, original_logic_zoom * GODOT_XIANSHI_CAMERA_VISUAL_SCALE)

	var focus_center := Vector2((left_focus + right_focus) * 0.5, (up_focus + down_focus) * 0.5)
	var view_size := ORIGINAL_GAME_SIZE / target_zoom
	var target_rect := Rect2(Vector2.ZERO, view_size)
	target_rect.position.x = focus_center.x - view_size.x * 0.5
	target_rect.position.y = focus_center.y - view_size.y * 0.5 - ORIGINAL_CAMERA_OFFSET_Y

	# 对齐 GameCamera.setStageBounds(new Rectangle(0, -1000, stageSize.x, stageSize.y)) 的边界修正。
	var min_x := float(map_data.camera_bounds[0])
	var max_x := maxf(min_x, ORIGINAL_STAGE_SIZE.x - view_size.x)
	var min_y := -1000.0 * target_zoom
	var max_y := maxf(min_y, ORIGINAL_MAP_BOTTOM - view_size.y)
	target_rect.position.x = clampf(target_rect.position.x, min_x, max_x)
	target_rect.position.y = clampf(target_rect.position.y, min_y, max_y)

	camera_target_zoom = target_zoom
	camera_target_logic_zoom = original_logic_zoom
	camera_target_rect = target_rect

	if immediate:
		camera_zoom = target_zoom
		camera_rect = target_rect
	else:
		var camera_tween_speed: float = ORIGINAL_CAMERA_TWEEN_SPEED * original_slow_rate if original_slow_active else ORIGINAL_CAMERA_TWEEN_SPEED
		camera_zoom += (target_zoom - camera_zoom) / camera_tween_speed
		camera_rect.position += (target_rect.position - camera_rect.position) / camera_tween_speed
		camera_rect.size = ORIGINAL_GAME_SIZE / camera_zoom

	game_layer.scale = Vector2(camera_zoom, camera_zoom)
	game_layer.position = -camera_rect.position.round() * camera_zoom
	update_original_front_layer()


func update_original_front_layer() -> void:
	if map_stage != null:
		var bodies: Array[Rect2] = []
		for actor in [p1, p2]:
			if not is_instance_valid(actor): continue
			get_original_fighter_body_rect(actor)
			# FighterMain.getArea retains its last non-null WORLD body rectangle.
			# A frame without bdmn must not move or clear that cached rectangle.
			var body: Rect2 = actor.get_meta("original_optical_area",Rect2())
			body.position.y += ORIGINAL_FIGHTER_FOOT_OFFSET_Y
			bodies.append(body)
		for assist in assists:
			if is_instance_valid(assist) and assist.visible:
				bodies.append(map_stage.get_sprite_optical_area("assister",assist.IDS[assist.kind],assist.position+Vector2(0,ORIGINAL_FIGHTER_FOOT_OFFSET_Y)))
		for summon in summons:
			if is_instance_valid(summon) and summon.playing and is_instance_valid(summon.fighter):
				bodies.append(map_stage.get_sprite_optical_area("attacker",summon.current_effect,summon.position+Vector2(0,ORIGINAL_FIGHTER_FOOT_OFFSET_Y),summon.fighter.character_id))
		map_stage.render_camera(-camera_rect.position, bodies)
		return
	if map_front_sprite == null:
		return
	# 对齐 MapMain.render(gameX, gameY, zoom)：
	#   gx = gameX; gy = gameY + bottom;
	#   frontLayer.x = gx * 0.1 + _defaultFrontPos.x;
	#   frontLayer.y = max(_defaultFrontPos.y, gy * 0.1 + _defaultFrontPos.y)。
	# GameStage.render() 传入的是 map.render(-rect.x, -rect.y, zoom)，这里 camera_rect.position 对应 rect.x/y。
	var game_x := -camera_rect.position.x
	var game_y := -camera_rect.position.y
	var yy := (game_y + ORIGINAL_MAP_BOTTOM) * 0.1 + ORIGINAL_XIANSHI_FRONT_DEFAULT_POS.y
	if yy < ORIGINAL_XIANSHI_FRONT_DEFAULT_POS.y:
		yy = ORIGINAL_XIANSHI_FRONT_DEFAULT_POS.y
	map_front_sprite.position = Vector2(game_x * 0.1 + ORIGINAL_XIANSHI_FRONT_DEFAULT_POS.x, yy)
	_update_xianshi_front_optical()


func _build_xianshi_front_layer_children() -> void:
	if map_front_sprite == null:
		return
	# 子元件坐标来自 xianshi.swf / DefineSprite_18 的 PlaceObject2 Matrix。
	# char15 = DefineSprite_15，电线杆；char17 = DefineSprite_17，前景栏杆块。
	_add_xianshi_front_child("front_pole_left", "res://assets/maps/xianshi_layers/front_pole.png", Vector2(-270.95, 0.0))
	_add_xianshi_front_child("front_pole_right", "res://assets/maps/xianshi_layers/front_pole.png", Vector2(247.15, 0.0))
	_add_xianshi_front_child("front_fence_1", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(-138.95, 181.6))
	_add_xianshi_front_child("front_fence_2", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(-201.5, 181.6))
	_add_xianshi_front_child("front_fence_3", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(-13.45, 181.6))
	_add_xianshi_front_child("front_fence_4", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(-76.0, 181.6))
	_add_xianshi_front_child("front_fence_5", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(461.05, 181.6))
	_add_xianshi_front_child("front_fence_6", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(398.5, 181.6))
	_add_xianshi_front_child("front_fence_7", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(586.55, 181.6))
	_add_xianshi_front_child("front_fence_8", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(524.0, 181.6))
	_add_xianshi_front_child("front_fence_9", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(-473.45, 181.6))
	_add_xianshi_front_child("front_fence_10", "res://assets/maps/xianshi_layers/front_fence.png", Vector2(-536.0, 181.6))


func _add_xianshi_front_child(child_name: String, texture_path: String, local_pos: Vector2) -> void:
	var tex: Texture2D = load(texture_path)
	if tex == null:
		push_warning("xianshi front 子元件加载失败：" + texture_path)
		return
	var sp := Sprite2D.new()
	sp.name = child_name
	sp.texture = tex
	sp.centered = false
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sp.position = local_pos
	map_front_sprite.add_child(sp)


func _update_xianshi_front_optical() -> void:
	if map_front_sprite == null:
		return
	var areas: Array[Rect2] = []
	areas.append(get_p1_hurt_rect())
	areas.append(get_target_hurt_rect())
	for child in map_front_sprite.get_children():
		if not (child is Sprite2D):
			continue
		var sp := child as Sprite2D
		if sp.texture == null:
			continue
		var child_rect := Rect2(map_front_sprite.position + sp.position, sp.texture.get_size())
		var hit := false
		for area in areas:
			if area.has_area() and child_rect.intersects(area, true):
				hit = true
				break
		# 原版 MapMain.renderOptical：d.alpha = checkHitGameSprite(...) ? 0.5 : 1。
		sp.modulate.a = ORIGINAL_FRONT_OPTICAL_ALPHA if hit else 1.0


func _camera_focus_point(node: Variant, fallback: Vector2) -> Vector2:
	var pos := get_node_ground_pos(node, fallback)
	if node != null and node.has_method("displayed_fighter_position"):
		pos = node.displayed_fighter_position()
	# ManifestFighter 的 Node2D y 是 normalized Sprite 的注册点；原版 camera focus 应接近角色脚底/地面点。
	return Vector2(pos.x, pos.y + ORIGINAL_FIGHTER_FOOT_OFFSET_Y)


func world_to_screen(world_pos: Vector2) -> Vector2:
	return (world_pos - camera_rect.position) * camera_zoom


func start_round_intro() -> void:
	for assist in assists: assist.reset()
	# 原版 GameStartCtrler.start1v1：Round/Fight UI 之前先分别 cameraFocusOne 并播放双方“开场”动作。
	game_time_left = float(DEMO_GAME_TIME_MAX)
	time_over_finished = false
	ko_score_added = false
	round_intro_timer = 0.0
	round_intro_phase = -1
	fight_input_lock_timer = 999.0
	original_start_sequence_active = true
	original_start_step = 0
	original_start_hold_timer = 0.0
	original_start_intro_started = false
	original_round_end_winner_action_started = false
	clear_original_timeline_sfx_events()
	original_camera_resume()
	if fight_hud != null:
		if fight_hud.has_method("fad_in"):
			fight_hud.call("fad_in", true)
		if fight_hud.has_method("qibar_fad_in"):
			fight_hud.call("qibar_fad_in", true)
		if fight_hud.has_method("hide_center_message"):
			fight_hud.call("hide_center_message")
		if fight_hud.has_method("set_time_left"):
			fight_hud.call("set_time_left", DEMO_GAME_TIME_MAX, not game_time_enabled)
	print("原版 GameStartCtrler：cameraFocusOne(P1)->P1.sayIntro()->cameraFocusOne(P2)->P2.sayIntro()->cameraResume()->FightUI.showStart。")


func begin_round_start_ui() -> void:
	# 原版 FightUI.showStart：startKOmc.gotoAndStop("start")；frame54 fight_in，frame57 fight，frame87 complete。
	round_intro_timer = ROUND_INTRO_TOTAL_TIME
	fight_input_lock_timer = ROUND_INTRO_FIGHT_TIME
	round_intro_phase = 0
	if fight_hud != null:
		if fight_hud.has_method("show_round_start"):
			fight_hud.call("show_round_start", 1)
		if fight_hud.has_method("set_time_left"):
			fight_hud.call("set_time_left", DEMO_GAME_TIME_MAX, not game_time_enabled)


func update_original_start_sequence(delta: float) -> void:
	if not original_start_sequence_active:
		return
	fight_input_lock_timer = 999.0
	if original_start_hold_timer > 0.0:
		original_start_hold_timer = maxf(0.0, original_start_hold_timer - delta)
		return

	match original_start_step:
		0:
			# GameStartCtrler.renderStart1v1 case 0：cameraFocusOne(P1)，hold 0.5s。
			original_camera_focus_one(p1, true)
			original_start_hold_timer = ORIGINAL_START_FOCUS_HOLD_TIME
			original_start_step = 1
		1:
			# case 1：P1.sayIntro() -> FighterMcCtrler.sayIntro() -> goFrame("开场")。
			if not original_start_intro_started:
				if p1 != null and p1.has_method("play_action"):
					node_play_action_safe(p1, "intro")
					play_original_aizen_intro_timeline_sounds(p1)
				original_start_intro_started = true
				return
			if p1 == null or str(p1.get("current_action")) != "intro":
				original_start_intro_started = false
				original_start_hold_timer = ORIGINAL_START_AFTER_INTRO_HOLD_TIME
				original_start_step = 2
		2:
			# case 2：cameraFocusOne(P2)，hold 0.5s。
			original_camera_focus_one(p2, true)
			original_start_hold_timer = ORIGINAL_START_FOCUS_HOLD_TIME
			original_start_step = 3
		3:
			# case 3：P2.sayIntro()。
			if not original_start_intro_started:
				if p2 != null and p2.has_method("play_action"):
					node_play_action_safe(p2, "intro")
					play_original_aizen_intro_timeline_sounds(p2)
				original_start_intro_started = true
				return
			if p2 == null or str(p2.get("current_action")) != "intro":
				original_start_intro_started = false
				original_start_hold_timer = ORIGINAL_START_AFTER_INTRO_HOLD_TIME
				original_start_step = 4
		4:
			# case 4：cameraResume()，hold 0.1s。
			original_camera_resume()
			original_start_hold_timer = ORIGINAL_START_RESUME_HOLD_TIME
			original_start_step = 5
		5:
			# case 5：FightUI.showStart，即 Round/Fight UI。
			original_start_sequence_active = false
			original_start_step = -1
			begin_round_start_ui()


func update_round_intro(delta: float) -> void:
	if original_start_sequence_active:
		update_original_start_sequence(delta)
		return
	if fight_input_lock_timer > 0.0:
		fight_input_lock_timer = maxf(0.0, fight_input_lock_timer - delta)
	if round_intro_timer <= 0.0:
		return
	round_intro_timer = maxf(0.0, round_intro_timer - delta)
	var elapsed: float = ROUND_INTRO_TOTAL_TIME - round_intro_timer
	var new_phase: int = 0
	if elapsed >= ROUND_INTRO_FIGHT_TIME:
		new_phase = 2
	elif elapsed >= ROUND_INTRO_FIGHT_IN_TIME:
		new_phase = 1
	else:
		new_phase = 0
	if new_phase != round_intro_phase:
		round_intro_phase = new_phase
		if fight_hud != null:
			if new_phase == 0 and fight_hud.has_method("show_round_start"):
				fight_hud.call("show_round_start", 1)
			elif new_phase == 1 and fight_hud.has_method("show_fight_in"):
				fight_hud.call("show_fight_in")
			elif new_phase == 2 and fight_hud.has_method("show_fight"):
				fight_hud.call("show_fight")
	if round_intro_timer <= 0.0 and fight_hud != null and fight_hud.has_method("hide_center_message"):
		fight_hud.call("hide_center_message")

func update_fight_timer(delta: float) -> void:
	if not game_time_enabled:
		if fight_hud != null and fight_hud.has_method("set_time_left"):
			fight_hud.call("set_time_left", 0, true)
		return
	if ko_finished or time_over_finished or fight_input_lock_timer > 0.0:
		return
	game_time_left = maxf(0.0, game_time_left - delta)
	if fight_hud != null and fight_hud.has_method("set_time_left"):
		fight_hud.call("set_time_left", int(ceil(game_time_left)), false)
	if game_time_left <= 0.0:
		start_time_over_sequence()


func get_original_winner_action_hold_time(winner: Variant) -> float:
	if winner == null:
		return ORIGINAL_WIN_ACTION_HOLD_TIME
	var winner_char_id: String = get_fighter_character_id(winner, "")
	if winner_char_id == "aizen":
		return ORIGINAL_WIN_ACTION_HOLD_TIME
	if winner.has_method("get_action_duration_seconds"):
		var duration: float = float(winner.call("get_action_duration_seconds", "win"))
		if duration > 0.0:
			# 多给 0.05 秒，避免最后一帧与结算菜单同帧抢显示。
			return duration + 0.05
	return ORIGINAL_WIN_ACTION_HOLD_TIME


func update_ko_sequence(delta: float) -> void:
	if not ko_finished:
		return

	# Step40：旧 startKO / winner 序列会留下 663x466 黑底贴图。
	# Step64：保留自建结算菜单，但按原版 GameEndCtrler 在菜单前增加败者倒地、胜者镜头聚焦和胜利动作。
	force_clear_bisha_after_round_end()
	force_hide_legacy_blackout_layers()

	if ko_winner_shown:
		if not round_end_menu_shown:
			show_round_end_menu()
		return

	if ko_sequence_timer > 0.0:
		ko_sequence_timer = maxf(0.0, ko_sequence_timer - delta)
		return

	if ko_anim_phase == 1:
		# FightUI.playKO：500ms 预延迟后播放 ko / timeover 动画与声音。
		# 原版 startKOmc 会进入 ko label：语音播报期间画面上也应出现 KO 字样。
		ko_anim_phase = 2
		ko_sequence_timer = TIMEOVER_ANIM_TIME if ko_timeover else KO_ANIM_TIME
		hide_fight_hud_center_message()

		if not ko_timeover:
			if fight_hud != null and fight_hud.has_method("show_ko"):
				fight_hud.call("show_ko")
			else:
				ko_label.text = "K.O."
				ko_label.visible = true
			var ko_sound: String = "res://assets/sfx/snd_ko.mp3"
			if _is_currently_bisha_ko():
				ko_sound = "res://assets/sfx/snd_ko_bs.mp3"
			AudioManager.play_sfx(ko_sound, -2.0)
		else:
			if fight_hud != null and fight_hud.has_method("show_timeover"):
				fight_hud.call("show_timeover")

		if fight_hud != null and fight_hud.has_method("qibar_fad_out"):
			fight_hud.call("qibar_fad_out", true)
		return

	if ko_anim_phase == 2:
		# FightUI.renderEnd：KO 后等待败者进入 DEAD/倒地，再延迟 1~2 秒展示 Winner。
		ko_anim_phase = 3
		ko_sequence_timer = WINNER_DELAY_AFTER_TIMEOVER if ko_timeover else WINNER_DELAY_AFTER_KO
		hide_fight_hud_center_message()
		if ko_timeover and ko_draw_game and fight_hud != null:
			fight_hud.show_drawgame()
			ko_sequence_timer = (308.0 - 266.0) / 30.0
		return

	if ko_anim_phase == 3:
		if ko_draw_game or ko_winner_id == 0:
			ko_winner_shown = true
			ko_anim_phase = 6
			show_round_end_menu()
			return
		# 原版 FightUI.renderEnd：先等 loser.actionState 进入 DEAD，再延迟展示 winner。
		# 如果败者还在被击飞/弹起，就不要过早切胜者特写。
		if not is_original_loser_dead_ready():
			ko_sequence_timer = 0.05
			return
		# FightUI.renderEnd 到达 _showWinnerDelay 后：cameraFocusOne(winner)，showWinner(winner)。
		var winner = get_original_round_winner()
		if winner != null:
			original_camera_focus_one(winner, false)
		ko_anim_phase = 4
		ko_sequence_timer = ORIGINAL_WINNER_FOCUS_HOLD_TIME
		hide_fight_hud_center_message()
		if fight_hud != null:
			fight_hud.show_winner(ko_winner_id, ko_perfect)
		return

	if ko_anim_phase == 4:
		# GameEndCtrler.renderEND step1：确认可胜利动作后调用 _winner.win()，播放“胜利”动作。
		# Step131：Aizen 仍用 win/0033 的用户确认截停时间；Naruto 按 mc_0046 + mc_0047 展开帧数等待。
		var winner2 = get_original_round_winner()
		if winner2 != null and winner2.has_method("play_action"):
			winner2.play_action("win")
			play_original_aizen_win_timeline_sounds(winner2)
		original_round_end_winner_action_started = true
		ko_anim_phase = 5
		ko_sequence_timer = get_original_winner_action_hold_time(winner2)
		return

	if ko_anim_phase == 5:
		ko_winner_shown = true
		ko_anim_phase = 6
		hide_fight_hud_center_message()
		force_hide_legacy_blackout_layers()
		show_round_end_menu()
		return


func start_time_over_sequence() -> void:
	if ko_finished:
		return
	time_over_finished = true
	ko_finished = true
	for assist in assists: assist.reset()
	ko_timeover = true
	ko_anim_phase = 1
	ko_sequence_timer = 0.0
	ko_winner_shown = false
	var p1_hp_now: float = get_fighter_hp(p1)
	var p2_hp_now: float = get_fighter_hp(p2)
	ko_draw_game = absf(p1_hp_now - p2_hp_now) < 0.01
	ko_winner_id = 0
	ko_perfect = false
	if not ko_draw_game:
		if p1_hp_now > p2_hp_now:
			ko_winner_id = 1
			ko_perfect = p1_hp_now >= get_fighter_hp_max(p1)
		else:
			ko_winner_id = 2
			ko_perfect = p2_hp_now >= get_fighter_hp_max(p2)
	force_clear_bisha_after_round_end()
	apply_original_round_end_actions("timeover")
	print("TIME OVER: p1_hp=", p1_hp_now, " p2_hp=", p2_hp_now, " winner=", ko_winner_id, " draw=", ko_draw_game)


func _is_currently_bisha_ko() -> bool:
	if p1 != null:
		var a1: String = str(p1.get("current_action"))
		if a1.begins_with("super"):
			return true
	if p2 != null:
		var a2: String = str(p2.get("current_action"))
		if a2.begins_with("super"):
			return true
	return false



func refresh_original_camera_target_state() -> void:
	# 对齐原版 GameCamera：fixGameSpritePosition() 使用 getZoom()/getScreenRect() 默认值，
	# 也就是 _zoom / _noTweenRect（目标镜头），不是带 tween 的显示镜头。
	if original_camera_focus_one_active:
		if original_camera_focus_one_target == null or not is_instance_valid(original_camera_focus_one_target):
			return
		var focus_fallback := P1_START_POS
		if original_camera_focus_one_target == p2:
			focus_fallback = P2_START_POS
		var focus_center_one := _camera_focus_one_point(original_camera_focus_one_target, focus_fallback)
		var focus_target_zoom: float = maxf(0.001, ORIGINAL_CAMERA_FOCUS_ONE_ZOOM * GODOT_XIANSHI_CAMERA_VISUAL_SCALE)
		var focus_view_size := ORIGINAL_GAME_SIZE / focus_target_zoom
		var focus_target_rect := Rect2(Vector2.ZERO, focus_view_size)
		focus_target_rect.position.x = focus_center_one.x - focus_view_size.x * 0.5
		focus_target_rect.position.y = focus_center_one.y - focus_view_size.y * 0.5 - ORIGINAL_CAMERA_OFFSET_Y
		var focus_min_x := float(map_data.camera_bounds[0])
		var focus_max_x := maxf(focus_min_x, ORIGINAL_STAGE_SIZE.x - focus_view_size.x)
		var focus_min_y := -1000.0 * focus_target_zoom
		var focus_max_y := maxf(focus_min_y, ORIGINAL_MAP_BOTTOM - focus_view_size.y)
		focus_target_rect.position.x = clampf(focus_target_rect.position.x, focus_min_x, focus_max_x)
		focus_target_rect.position.y = clampf(focus_target_rect.position.y, focus_min_y, focus_max_y)
		camera_target_zoom = focus_target_zoom
		camera_target_logic_zoom = ORIGINAL_CAMERA_FOCUS_ONE_ZOOM
		camera_target_rect = focus_target_rect
		return

	if p1 == null or p2 == null:
		return
	var p1_focus := _camera_focus_point(p1, P1_START_POS)
	var p2_focus := _camera_focus_point(p2, P2_START_POS)
	var left_focus := minf(p1_focus.x, p2_focus.x)
	var right_focus := maxf(p1_focus.x, p2_focus.x)
	var up_focus := minf(p1_focus.y, p2_focus.y)
	var down_focus := maxf(p1_focus.y, p2_focus.y)
	var distance_x: float = maxf(1.0, right_focus - left_focus)
	var distance_y: float = maxf(1.0, down_focus - up_focus)
	var zoom_x: float = ORIGINAL_GAME_SIZE.x / distance_x * ORIGINAL_CAMERA_MARGIN_RATE
	var zoom_y: float = ORIGINAL_GAME_SIZE.y / distance_y * ORIGINAL_CAMERA_MARGIN_RATE
	var original_logic_zoom: float = clampf(minf(zoom_x, zoom_y), ORIGINAL_CAMERA_AUTO_ZOOM_MIN, ORIGINAL_CAMERA_AUTO_ZOOM_MAX)
	var target_zoom: float = maxf(0.001, original_logic_zoom * GODOT_XIANSHI_CAMERA_VISUAL_SCALE)
	var focus_center := Vector2((left_focus + right_focus) * 0.5, (up_focus + down_focus) * 0.5)
	var view_size := ORIGINAL_GAME_SIZE / target_zoom
	var target_rect := Rect2(Vector2.ZERO, view_size)
	target_rect.position.x = focus_center.x - view_size.x * 0.5
	target_rect.position.y = focus_center.y - view_size.y * 0.5 - ORIGINAL_CAMERA_OFFSET_Y
	var min_x := float(map_data.camera_bounds[0])
	var max_x := maxf(min_x, ORIGINAL_STAGE_SIZE.x - view_size.x)
	var min_y := -1000.0 * target_zoom
	var max_y := maxf(min_y, ORIGINAL_MAP_BOTTOM - view_size.y)
	target_rect.position.x = clampf(target_rect.position.x, min_x, max_x)
	target_rect.position.y = clampf(target_rect.position.y, min_y, max_y)
	camera_target_zoom = target_zoom
	camera_target_logic_zoom = original_logic_zoom
	camera_target_rect = target_rect


func refresh_original_bounds_camera_snapshot() -> void:
	var tick := Engine.get_process_frames()
	if bounds_camera_tick == tick: return
	refresh_original_camera_target_state()
	bounds_camera_tick = tick
	bounds_camera_rect = camera_target_rect
	bounds_camera_logic_zoom = camera_target_logic_zoom


func clamp_fighters_to_original_map_bounds() -> void:
	refresh_original_bounds_camera_snapshot()
	clamp_fighter_to_original_map_bounds(p1)
	clamp_fighter_to_original_map_bounds(p2)


func get_original_node_vec_x(node: Variant) -> float:
	if node == null:
		return 0.0
	if not is_instance_valid(node):
		return 0.0
	var value: Variant = node.get("velocity_x")
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		var vx := float(value)
		if absf(vx) > 0.001:
			return vx
	# 当前 Godot 地面 walk 是 BattlePlaceholder 直接改 position，不会写入 ManifestFighter.velocity_x；
	# 但原版 FighterMain.getVecX() 在走路时非 0。这里为边界判断/身体挤压补回 walk 速度。
	if node is Object:
		var action_value: Variant = (node as Object).get("current_action")
		if typeof(action_value) == TYPE_STRING and String(action_value) == "walk":
			var facing_value: Variant = (node as Object).get("facing")
			var facing_dir: float = 1.0
			if typeof(facing_value) == TYPE_INT or typeof(facing_value) == TYPE_FLOAT:
				facing_dir = -1.0 if float(facing_value) < 0.0 else 1.0
			return node.move_speed * facing_dir if node is ManifestFighter else 0.0
	return 0.0


func is_original_node_in_air(node: Variant) -> bool:
	if node == null:
		return false
	if not is_instance_valid(node):
		return false
	var value: Variant = node.get("in_air")
	if typeof(value) == TYPE_BOOL:
		return as_bool(value)
	if node is Node2D:
		return (node as Node2D).position.y < GROUND_Y - 0.5
	return false


func set_original_touch_side(node: Variant, touched: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Object:
		(node as Object).set_meta("original_is_touch_side", touched)


func get_original_touch_side(node: Variant) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node is Object and (node as Object).has_meta("original_is_touch_side"):
		return as_bool((node as Object).get_meta("original_is_touch_side"))
	return false


func clamp_fighter_to_original_map_bounds(fighter: Variant) -> void:
	# 对照原版 GameLogic.fixGameSpritePosition(sp)：
	# left = map.left + GameConfig.X_SIDE_OFFSET; right = map.right - GameConfig.X_SIDE_OFFSET。
	# 如果 FighterMain.getVecX()!=0，且 GameCamera 目标 zoom 已到 autoZoomMin，
	# 使用 GameCamera.getScreenRect() 的默认值 _noTweenRect 再限制一层可见区域。
	if fighter == null or not is_instance_valid(fighter):
		return
	if not (fighter is Node2D):
		return
	refresh_original_bounds_camera_snapshot()
	var node := fighter as Node2D
	var left_limit: float = ORIGINAL_MAP_LEFT + ORIGINAL_MAP_X_SIDE_OFFSET
	var right_limit: float = ORIGINAL_MAP_RIGHT - ORIGINAL_MAP_X_SIDE_OFFSET
	var offset_x: float = ORIGINAL_MAP_X_SIDE_OFFSET

	var original_logic_zoom: float = bounds_camera_logic_zoom
	var target_rect: Rect2 = bounds_camera_rect
	if target_rect.size.x <= 0.0:
		target_rect = camera_rect
	var is_moving_or_air: bool = absf(get_original_node_vec_x(node)) > 0.001 or is_original_node_in_air(node)
	if is_moving_or_air and original_logic_zoom <= ORIGINAL_CAMERA_AUTO_ZOOM_MIN + 0.001:
		# 原版公式：camLeft = camRect.x / camzoom + offsetX; camRight = camLeft + camRect.width - offsetX。
		# 在 autoZoomMin=1 时等价于当前 800px 目标可见区域。
		var cam_left: float = target_rect.position.x / maxf(0.001, original_logic_zoom) + offset_x
		var cam_right: float = cam_left + target_rect.size.x - offset_x
		if left_limit < cam_left:
			left_limit = cam_left
		if right_limit > cam_right:
			right_limit = cam_right

	var is_touch_side: bool = false
	if node.position.x <= left_limit:
		node.position.x = left_limit
		is_touch_side = true
	if node.position.x >= right_limit:
		node.position.x = right_limit
		is_touch_side = true
	set_original_touch_side(node, is_touch_side)


# Preserve short taps that start and end between two battle updates.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if battle_paused or original_bisha_stage_mode_active or ko_finished or fight_input_lock_timer > 0.0 or hit_stop_timer > 0.0:
		return
	var key := event as InputEventKey
	pending_action_keys[key.keycode] = true
	if key.physical_keycode in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_6, KEY_KP_6]:
		pending_action_keys[key.physical_keycode] = true


func handle_p1_input(delta: float) -> void:
	if ko_finished:
		return

	var j_pressed: bool = Input.is_key_pressed(KEY_J)
	var k_pressed: bool = Input.is_key_pressed(KEY_K)
	var l_pressed: bool = Input.is_key_pressed(KEY_L)
	var u_pressed: bool = Input.is_key_pressed(KEY_U)
	var i_pressed: bool = Input.is_key_pressed(KEY_I)
	var p_pressed: bool = Input.is_key_pressed(KEY_P)
	var t_pressed: bool = ORIGINAL_DEV_KEYS_ENABLED and Input.is_key_pressed(KEY_T)

	var j_just: bool = pending_action_keys.has(KEY_J) or (j_pressed and not prev_j_pressed)
	var k_just: bool = pending_action_keys.has(KEY_K) or (k_pressed and not prev_k_pressed)
	var l_just: bool = pending_action_keys.has(KEY_L) or (l_pressed and not prev_l_pressed)
	var u_just: bool = pending_action_keys.has(KEY_U) or (u_pressed and not prev_u_pressed)
	var i_just: bool = pending_action_keys.has(KEY_I) or (i_pressed and not prev_i_pressed)
	var p_just: bool = pending_action_keys.has(KEY_P) or (p_pressed and not prev_p_pressed)
	var t_just: bool = t_pressed and not prev_t_pressed

	prev_j_pressed = j_pressed
	prev_k_pressed = k_pressed
	prev_l_pressed = l_pressed
	prev_u_pressed = u_pressed
	prev_i_pressed = i_pressed
	prev_p_pressed = p_pressed
	prev_t_pressed = t_pressed

	update_p1_input_buffers(delta, j_just, k_just, l_just, u_just, i_just)
	# FighterKeyCtrler: attack/jump exclude each other while held.
	if j_pressed: p1_jump_buffer_timer = 0.0
	if k_pressed and not Input.is_key_pressed(KEY_W) and not Input.is_key_pressed(KEY_S) and not get_node_in_air_safe(p1):
		p1_attack_buffer_timer = 0.0

	if j_pressed and k_pressed and not Input.is_key_pressed(KEY_W) and not Input.is_key_pressed(KEY_S):
		if try_start_original_transformation(p1): return

	if p_just:
		fill_both_players_qi()

	if t_just:
		debug_fill_qi_energy()

	# 原版 FighterMcCtrler.renderFloorAction 的顺序是：bishaSUPER -> bishaUP -> bisha -> skill -> attack -> defense。
	# 旧版先进入防御，导致玩家先按住 S 再按 I 时，角色已经被锁在 defend/defend_recover，S+I 无法释放。
	# 这里在防御判定前先处理 I 缓冲；如果当前正在防御，也允许按原版优先级切入必杀。
	if (p1_attack_buffer_timer > 0.0 or p1_skill_buffer_timer > 0.0) and can_start_catch(p1, p2, Input.is_key_pressed(KEY_A), Input.is_key_pressed(KEY_D)):
		if p1_attack_buffer_timer > 0.0 and fighter_has_action(p1, "throw1"):
			p1_attack_buffer_timer = 0.0
			p1.play_action("throw1")
			return
		if p1_skill_buffer_timer > 0.0 and fighter_has_action(p1, "throw2"):
			p1_skill_buffer_timer = 0.0
			p1.play_action("throw2")
			return
	if p1_bisha_buffer_timer > 0.0 and try_execute_one_p1_buffer("bisha"):
		p1_bisha_buffer_timer = 0.0
		return

	if p1_dash_buffer_timer > 0.0 and (Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_W)):
		p1_dash_buffer_timer = 0.0
		if try_start_original_ghost_step(p1, 1 if Input.is_key_pressed(KEY_W) else (2 if p1.in_air else 0)):
			return

	# 原版 FighterKeyCtrler.defense() = down。这里只在 S 单独按住时进入防御，避免影响 S+J / S+U / S+I。
	var pure_down_defense: bool = Input.is_key_pressed(KEY_S) and not (j_pressed or u_pressed or i_pressed or k_pressed) and not (j_just or u_just or i_just or k_just)
	p1.original_defense_input_held = Input.is_key_pressed(KEY_S)
	if pure_down_defense and get_node_current_action_safe(p1) != "defend" and node_can_ground_action_safe(p1):
		node_play_action_safe(p1, "defend")
		return

	# 先处理一次性动作键，避免按住 A/D 时把技能/攻击覆盖成 walk。
	# 使用原版按键延迟窗口，允许时间轴开放衔接后消费输入。
	try_execute_p1_buffered_actions()

	# 原版 renderAirAction 末尾允许空中水平移动；不切 walk 动画。
	if get_node_in_air_safe(p1):
		handle_p1_air_move(delta)
		return

	# A / D：只在地面空闲时切 walk；攻击/技能/必杀动作中不覆盖当前动画。
	if node_can_ground_action_safe(p1):
		if Input.is_key_pressed(KEY_A) and not Input.is_key_pressed(KEY_D):
			p1.position.x -= p1.move_speed * delta
			clamp_fighter_to_original_map_bounds(p1)
			node_set_facing_safe(p1, -1)
			if get_node_current_action_safe(p1) != "walk":
				node_play_action_safe(p1, "walk")
		elif Input.is_key_pressed(KEY_D) and not Input.is_key_pressed(KEY_A):
			p1.position.x += p1.move_speed * delta
			clamp_fighter_to_original_map_bounds(p1)
			node_set_facing_safe(p1, 1)
			if get_node_current_action_safe(p1) != "walk":
				node_play_action_safe(p1, "walk")
		elif get_node_current_action_safe(p1) != "idle":
			node_play_action_safe(p1, "idle")


func p2_key_up_pressed() -> bool:
	# 原版 ConfigVO.as: P2 up = Keyboard.UP。
	# Step70：方向键不能只读 physical_key；部分系统/Godot 对非字符键的 physical 状态不稳定。
	# 同时读 logical + physical，但不把小键盘 8 的 NumLock 关闭状态映射成 up，避免再次误触发。
	return Input.is_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_UP)


func p2_key_down_pressed() -> bool:
	# 原版 ConfigVO.as: P2 down = Keyboard.DOWN。
	return Input.is_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_DOWN)


func p2_key_left_pressed() -> bool:
	# 原版 ConfigVO.as: P2 left = Keyboard.LEFT。
	return Input.is_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_LEFT)


func p2_key_right_pressed() -> bool:
	# 原版 ConfigVO.as: P2 right = Keyboard.RIGHT。
	return Input.is_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_RIGHT)


func p2_key_attack_pressed() -> bool:
	# 原版 ConfigVO.as: P2 attack = Keyboard.NUMPAD_1。
	# 当前项目额外允许主键盘 1 作为无独立小键盘设备的兜底。
	return Input.is_key_pressed(KEY_KP_1) or Input.is_physical_key_pressed(KEY_KP_1) or Input.is_key_pressed(KEY_1) or Input.is_physical_key_pressed(KEY_1)


func p2_key_jump_pressed() -> bool:
	# 原版 ConfigVO.as: P2 jump = Keyboard.NUMPAD_2。
	return Input.is_key_pressed(KEY_KP_2) or Input.is_physical_key_pressed(KEY_KP_2) or Input.is_key_pressed(KEY_2) or Input.is_physical_key_pressed(KEY_2)


func p2_key_dash_pressed() -> bool:
	# 原版 ConfigVO.as: P2 dash = Keyboard.NUMPAD_3。
	return Input.is_key_pressed(KEY_KP_3) or Input.is_physical_key_pressed(KEY_KP_3) or Input.is_key_pressed(KEY_3) or Input.is_physical_key_pressed(KEY_3)


func p2_key_skill_pressed() -> bool:
	# 原版 ConfigVO.as: P2 skill = Keyboard.NUMPAD_4。
	return Input.is_key_pressed(KEY_KP_4) or Input.is_physical_key_pressed(KEY_KP_4) or Input.is_key_pressed(KEY_4) or Input.is_physical_key_pressed(KEY_4)


func p2_key_bisha_pressed() -> bool:
	# 原版 ConfigVO.as: P2 superKill = Keyboard.NUMPAD_5。
	return Input.is_key_pressed(KEY_KP_5) or Input.is_physical_key_pressed(KEY_KP_5) or Input.is_key_pressed(KEY_5) or Input.is_physical_key_pressed(KEY_5)


func handle_p2_input(delta: float) -> void:
	# 原版 ConfigVO.as P2 默认键位：↑/↓/←/→ + Num1/Num2/Num3/Num4/Num5/Num6。
	# Num6/O 是 beckons/assist，由 OriginalAssist 处理助战召唤。
	if ko_finished:
		return
	if p2 == null or not p2.has_method("play_action"):
		return

	var attack_pressed: bool = p2_key_attack_pressed()
	var jump_pressed: bool = p2_key_jump_pressed()
	var dash_pressed: bool = p2_key_dash_pressed()
	var skill_pressed: bool = p2_key_skill_pressed()
	var bisha_pressed: bool = p2_key_bisha_pressed()

	var attack_just: bool = pending_action_keys.has(KEY_1) or pending_action_keys.has(KEY_KP_1) or (attack_pressed and not prev_p2_attack_pressed)
	var jump_just: bool = pending_action_keys.has(KEY_2) or pending_action_keys.has(KEY_KP_2) or (jump_pressed and not prev_p2_jump_pressed)
	var dash_just: bool = pending_action_keys.has(KEY_3) or pending_action_keys.has(KEY_KP_3) or (dash_pressed and not prev_p2_dash_pressed)
	var skill_just: bool = pending_action_keys.has(KEY_4) or pending_action_keys.has(KEY_KP_4) or (skill_pressed and not prev_p2_skill_pressed)
	var bisha_just: bool = pending_action_keys.has(KEY_5) or pending_action_keys.has(KEY_KP_5) or (bisha_pressed and not prev_p2_bisha_pressed)

	prev_p2_attack_pressed = attack_pressed
	prev_p2_jump_pressed = jump_pressed
	prev_p2_dash_pressed = dash_pressed
	prev_p2_skill_pressed = skill_pressed
	prev_p2_bisha_pressed = bisha_pressed

	update_p2_input_buffers(delta, attack_just, jump_just, dash_just, skill_just, bisha_just)
	if attack_pressed: p2_jump_buffer_timer = 0.0
	if jump_pressed and not p2_key_up_pressed() and not p2_key_down_pressed() and not get_node_in_air_safe(p2):
		p2_attack_buffer_timer = 0.0

	if attack_pressed and jump_pressed and not p2_key_up_pressed() and not p2_key_down_pressed():
		if try_start_original_transformation(p2): return

	# 原版 renderFloorAction 优先级：bishaSUPER -> bishaUP -> bisha -> skill -> attack -> defense。
	if (p2_attack_buffer_timer > 0.0 or p2_skill_buffer_timer > 0.0) and can_start_catch(p2, p1, p2_key_left_pressed(), p2_key_right_pressed()):
		if p2_attack_buffer_timer > 0.0 and fighter_has_action(p2, "throw1"):
			p2_attack_buffer_timer = 0.0
			p2.play_action("throw1")
			return
		if p2_skill_buffer_timer > 0.0 and fighter_has_action(p2, "throw2"):
			p2_skill_buffer_timer = 0.0
			p2.play_action("throw2")
			return
	if p2_bisha_buffer_timer > 0.0 and try_execute_one_p2_buffer("bisha"):
		p2_bisha_buffer_timer = 0.0
		return

	if p2_dash_buffer_timer > 0.0 and (p2_key_down_pressed() or p2_key_up_pressed()):
		p2_dash_buffer_timer = 0.0
		if try_start_original_ghost_step(p2, 1 if p2_key_up_pressed() else (2 if p2.in_air else 0)):
			return

	var pure_down_defense: bool = p2_key_down_pressed() and not (attack_pressed or skill_pressed or bisha_pressed or jump_pressed) and not (attack_just or skill_just or bisha_just or jump_just)
	p2.original_defense_input_held = p2_key_down_pressed()
	if pure_down_defense and get_node_current_action_safe(p2) != "defend" and node_can_ground_action_safe(p2):
		node_play_action_safe(p2, "defend")
		return

	try_execute_p2_buffered_actions()

	# 原版 renderAirAction 末尾允许空中水平移动；不切 walk 动画。
	if get_node_in_air_safe(p2):
		handle_p2_air_move(delta)
		return

	if node_can_ground_action_safe(p2):
		if p2_key_left_pressed() and not p2_key_right_pressed():
			p2.position.x -= p2.move_speed * delta
			clamp_fighter_to_original_map_bounds(p2)
			node_set_facing_safe(p2, -1)
			if get_node_current_action_safe(p2) != "walk":
				node_play_action_safe(p2, "walk")
		elif p2_key_right_pressed() and not p2_key_left_pressed():
			p2.position.x += p2.move_speed * delta
			clamp_fighter_to_original_map_bounds(p2)
			node_set_facing_safe(p2, 1)
			if get_node_current_action_safe(p2) != "walk":
				node_play_action_safe(p2, "walk")
		elif get_node_current_action_safe(p2) != "idle":
			node_play_action_safe(p2, "idle")


func clear_p1_original_attack_chain_window() -> void:
	p1_next_attack_ready = false
	p1_next_attack_action = ""
	p1_chain_skill2_ready = false


func clear_p2_original_attack_chain_window() -> void:
	p2_next_attack_ready = false
	p2_next_attack_action = ""
	p2_chain_skill2_ready = false


func try_consume_p1_original_attack_chain(up_pressed: bool, down_pressed: bool) -> bool:
	if p1 == null:
		return false
	# 原版 setSkill2() 默认打开 W+J / 砍技2。该窗口在 atk2 时间轴第 8 帧出现，
	# 不能等待 can_ground_action()，否则就会体感“按了很久才出”。
	if up_pressed and p1_chain_skill2_ready:
		clear_p1_original_attack_chain_window()
		attack_skill2_1_ready = false
		attack_skill2_next_attack_ready = false
		p1_zhao1_ready = false
		node_play_action_safe(p1, "attack_skill2")
		return true

	# 原版 setAttack(label) 打开下一段 J；J 不能和 W/S 同时走普通连段。
	if not up_pressed and not down_pressed and p1_next_attack_ready and p1_next_attack_action != "":
		var next_action: String = p1_next_attack_action
		p1_zhao1_ready = false
		clear_p1_original_attack_chain_window()
		if next_action == "atk4_extra":
			attack_skill2_next_attack_ready = false
		node_play_action_safe(p1, next_action)
		return true

	return false


func try_consume_p2_original_attack_chain(up_pressed: bool, down_pressed: bool) -> bool:
	if p2 == null:
		return false
	if up_pressed and p2_chain_skill2_ready:
		clear_p2_original_attack_chain_window()
		p2_attack_skill2_1_ready = false
		p2_attack_skill2_next_attack_ready = false
		p2_zhao1_ready = false
		node_play_action_safe(p2, "attack_skill2")
		return true

	if not up_pressed and not down_pressed and p2_next_attack_ready and p2_next_attack_action != "":
		var next_action: String = p2_next_attack_action
		p2_zhao1_ready = false
		clear_p2_original_attack_chain_window()
		if next_action == "atk4_extra":
			p2_attack_skill2_next_attack_ready = false
		node_play_action_safe(p2, next_action)
		return true

	return false


func try_execute_p1_original_chain_window_now() -> void:
	# 时间轴事件和输入处理不一定同一顺序；这里模拟原版同帧 setAttack 后 renderFloorAction 立即消费 justDownDelay。
	if p1_attack_buffer_timer <= 0.0:
		return
	var up_pressed: bool = Input.is_key_pressed(KEY_W)
	var down_pressed: bool = Input.is_key_pressed(KEY_S)
	if try_consume_p1_original_attack_chain(up_pressed, down_pressed):
		p1_attack_buffer_timer = 0.0


func try_execute_p2_original_chain_window_now() -> void:
	if p2_attack_buffer_timer <= 0.0:
		return
	var up_pressed: bool = p2_key_up_pressed()
	var down_pressed: bool = p2_key_down_pressed()
	if try_consume_p2_original_attack_chain(up_pressed, down_pressed):
		p2_attack_buffer_timer = 0.0


func update_p2_input_buffers(delta: float, attack_just: bool, jump_just: bool, dash_just: bool, skill_just: bool, bisha_just: bool) -> void:
	p2_attack_buffer_timer = maxf(0.0, p2_attack_buffer_timer - delta)
	p2_skill_buffer_timer = maxf(0.0, p2_skill_buffer_timer - delta)
	p2_bisha_buffer_timer = maxf(0.0, p2_bisha_buffer_timer - delta)
	p2_jump_buffer_timer = maxf(0.0, p2_jump_buffer_timer - delta)
	p2_dash_buffer_timer = maxf(0.0, p2_dash_buffer_timer - delta)

	if attack_just:
		p2_attack_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if skill_just:
		p2_skill_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if bisha_just:
		p2_bisha_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if jump_just:
		p2_jump_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if dash_just:
		p2_dash_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME


func _did_p2_action_change(before_action: String, before_frame: int) -> bool:
	if p2 == null:
		return false
	return str(get_node_current_action_safe(p2)) != before_action or int(get_node_frame_index_safe(p2)) != before_frame


func try_execute_one_p2_buffer(buffer_name: String) -> bool:
	if p2 == null:
		return false
	if try_original_granted_action(p2, buffer_name): return true
	var before_action: String = str(get_node_current_action_safe(p2))
	var before_frame: int = int(get_node_frame_index_safe(p2))

	match buffer_name:
		"jump":
			if p2_key_down_pressed() and not get_node_in_air_safe(p2):
				if node_can_ground_action_safe(p2): p2.play_action("defend")
				return p2 is ManifestFighter and p2.start_platform_drop()
			return p2 is ManifestFighter and p2.start_jump()
		"dash":
			handle_p2_dash_input()
		"attack":
			handle_p2_attack_input()
		"skill":
			handle_p2_skill_input()
		"bisha":
			handle_p2_bisha_input()
		_:
			return false

	return _did_p2_action_change(before_action, before_frame)


func try_execute_p2_buffered_actions() -> void:
	# 对齐原版 FighterMcCtrler.renderFloorAction 的输入优先级：
	# bishaSUPER / bishaUP / bisha -> skill1/skill2 -> zhao -> attack -> defense -> dash -> move -> jump。
	# 当前 Godot 的 attack 分支同时处理 S+Num1 / ↑+Num1，所以放在 skill 前。
	if p2_bisha_buffer_timer > 0.0 and try_execute_one_p2_buffer("bisha"):
		p2_bisha_buffer_timer = 0.0
		return
	if p2_attack_buffer_timer > 0.0 and try_execute_one_p2_buffer("attack"):
		p2_attack_buffer_timer = 0.0
		return
	if p2_skill_buffer_timer > 0.0 and try_execute_one_p2_buffer("skill"):
		p2_skill_buffer_timer = 0.0
		return
	if p2_dash_buffer_timer > 0.0 and try_execute_one_p2_buffer("dash"):
		p2_dash_buffer_timer = 0.0
		return
	if p2_jump_buffer_timer > 0.0 and try_execute_one_p2_buffer("jump"):
		p2_jump_buffer_timer = 0.0
		return


func sync_p2_input_edge_state() -> void:
	# 清空缓冲时同步 just-pressed 基线，避免暂停/KO/技能锁结束后 P2 因上一帧状态残留出现“按键失效”。
	prev_p2_attack_pressed = p2_key_attack_pressed()
	prev_p2_jump_pressed = p2_key_jump_pressed()
	prev_p2_dash_pressed = p2_key_dash_pressed()
	prev_p2_skill_pressed = p2_key_skill_pressed()
	prev_p2_bisha_pressed = p2_key_bisha_pressed()


func clear_p2_input_buffers() -> void:
	p2_attack_buffer_timer = 0.0
	p2_skill_buffer_timer = 0.0
	p2_bisha_buffer_timer = 0.0
	p2_jump_buffer_timer = 0.0
	p2_dash_buffer_timer = 0.0
	clear_p2_original_attack_chain_window()
	sync_p2_input_edge_state()


func handle_p2_dash_input() -> void:
	if p2 == null:
		return
	# 原版 renderAirAction 末尾允许空中 dash：doDashAir(瞬步)。
	# doDashAir 条件：_action.jumpTimes >= 1，消耗 energy=30，并把 jumpTimes 清零。
	if get_node_in_air_safe(p2):
		if not p2.has_method("can_original_air_dash") or not as_bool(p2.call("can_original_air_dash")):
			return
		if not try_use_p2_energy(30.0, true, "P2 空中瞬步 / air dash"):
			return
		if p2.has_method("try_start_original_air_dash"):
			p2.call("try_start_original_air_dash")
		return

	if not node_can_ground_action_safe(p2):
		return
	if not try_use_p2_energy(20.0, true, "P2 地面瞬步 / dash"):
		return
	node_play_action_safe(p2, "dash")


func handle_p2_attack_input() -> void:
	var up_pressed: bool = p2_key_up_pressed()
	var down_pressed: bool = p2_key_down_pressed()

	if get_node_in_air_safe(p2):
		p2_air_skill_ready = false
		p2_air_bisha_ready = false
		p2.start_air_attack()
		return

	if try_consume_p2_original_attack_chain(up_pressed, down_pressed):
		return

	if get_node_current_action_safe(p2) == "attack_skill2_check" and get_node_frame_index_safe(p2) >= 11 and get_node_frame_index_safe(p2) < 18:
		if up_pressed and p2_attack_skill2_1_ready:
			node_play_action_safe(p2, "attack_skill2_1")
			p2_attack_skill2_1_ready = false
			p2_attack_skill2_next_attack_ready = false
			p2_zhao1_ready = false
			return
		if not up_pressed and not down_pressed and p2_attack_skill2_next_attack_ready:
			play_action_if_available(p2, "atk4_extra", "atk4")
			p2_attack_skill2_next_attack_ready = false
			return

	if down_pressed and (node_can_ground_action_safe(p2) or can_original_defense_action(p2)):
		node_play_action_safe(p2, "attack_skill1")
		return
	if up_pressed and node_can_ground_action_safe(p2):
		p2_attack_skill2_1_ready = false
		p2_attack_skill2_next_attack_ready = false
		clear_p2_original_attack_chain_window()
		node_play_action_safe(p2, "attack_skill2")
		return

	if node_can_ground_action_safe(p2):
		clear_p2_original_attack_chain_window()
		node_play_action_safe(p2, "atk1")


func can_start_p2_ground_bisha() -> bool:
	if p2 == null or get_node_in_air_safe(p2): return false
	if node_can_ground_action_safe(p2): return true
	return p2_key_down_pressed() and can_original_defense_action(p2)


func handle_p2_skill_input() -> void:
	var up_pressed: bool = p2_key_up_pressed()
	var down_pressed: bool = p2_key_down_pressed()

	if get_node_in_air_safe(p2):
		# 原版 skillAIR 不等待 jump/fall 动作结束；airHitTimes 可用即可。
		var followup: bool = p2_air_skill_ready and p2.current_action == "jump_attack" and not p2.in_hitstun
		if not followup and p2.has_method("can_original_air_action") and not as_bool(p2.call("can_original_air_action")):
			return
		p2_air_skill_ready = false
		p2_air_bisha_ready = false
		if p2.has_method("consume_original_air_action_limits"):
			p2.consume_original_air_action_limits()
		var action := "air_skill"
		if down_pressed and p2.current_action in ["jump","jump_mid","fall"] and p2.has_original_action("air_skill_down"):
			action = "air_skill_down"
		if p2.character_id in ["naruto_onetail","naruto_fourtail","sasuke_juin"]:
			p2.prepare_original_air_action()
		node_play_action_safe(p2, action)
		return

	if p2_zhao1_ready:
		p2_zhao1_ready = false
		node_play_action_safe(p2, "skill1")
		return

	if not node_can_ground_action_safe(p2) and not (down_pressed and can_original_defense_action(p2)):
		return
	if down_pressed:
		node_play_action_safe(p2, "skill2")
	elif up_pressed:
		node_play_action_safe(p2, "skill3")
	else:
		node_play_action_safe(p2, "skill1")


func handle_p2_bisha_input() -> void:
	var up_pressed: bool = p2_key_up_pressed()
	var down_pressed: bool = p2_key_down_pressed()

	if get_node_in_air_safe(p2):
		if fighter_has_action(p2, "super_air"):
			var followup: bool = p2_air_bisha_ready and p2.current_action == "jump_attack" and not p2.in_hitstun
			if not followup and p2.has_method("can_original_air_action") and not as_bool(p2.call("can_original_air_action")):
				return
			if not try_use_p2_qi(100.0, "P2 空中必杀 / super_air"):
				return
			p2_air_skill_ready = false
			p2_air_bisha_ready = false
			if p2.has_method("consume_original_air_action_limits"):
				p2.consume_original_air_action_limits()
			node_play_action_safe(p2, "super_air")
		return

	if not can_start_p2_ground_bisha():
		return

	if down_pressed:
		if try_use_p2_qi(300.0, "P2 超必杀 / super_special"):
			node_play_action_safe(p2, "super_special")
	elif up_pressed:
		if try_use_p2_qi(100.0, "P2 上必杀 / super_up"):
			node_play_action_safe(p2, "super_up")
	else:
		if try_use_p2_qi(100.0, "P2 普通必杀 / super"):
			node_play_action_safe(p2, "super")


func update_p1_input_buffers(delta: float, j_just: bool, k_just: bool, l_just: bool, u_just: bool, i_just: bool) -> void:
	p1_attack_buffer_timer = maxf(0.0, p1_attack_buffer_timer - delta)
	p1_skill_buffer_timer = maxf(0.0, p1_skill_buffer_timer - delta)
	p1_bisha_buffer_timer = maxf(0.0, p1_bisha_buffer_timer - delta)
	p1_jump_buffer_timer = maxf(0.0, p1_jump_buffer_timer - delta)
	p1_dash_buffer_timer = maxf(0.0, p1_dash_buffer_timer - delta)

	if j_just:
		p1_attack_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if u_just:
		p1_skill_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if i_just:
		p1_bisha_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if k_just:
		p1_jump_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME
	if l_just:
		p1_dash_buffer_timer = ORIGINAL_INPUT_BUFFER_TIME


func _did_p1_action_change(before_action: String, before_frame: int) -> bool:
	if p1 == null:
		return false
	return str(get_node_current_action_safe(p1)) != before_action or int(get_node_frame_index_safe(p1)) != before_frame


func try_execute_one_p1_buffer(buffer_name: String) -> bool:
	if p1 == null:
		return false
	if try_original_granted_action(p1, buffer_name): return true
	var before_action: String = str(get_node_current_action_safe(p1))
	var before_frame: int = int(get_node_frame_index_safe(p1))

	match buffer_name:
		"jump":
			if Input.is_key_pressed(KEY_S) and not get_node_in_air_safe(p1):
				if node_can_ground_action_safe(p1): p1.play_action("defend")
				return p1 is ManifestFighter and p1.start_platform_drop()
			return p1 is ManifestFighter and p1.start_jump()
		"dash":
			handle_dash_input()
		"attack":
			handle_attack_input()
		"skill":
			handle_skill_input()
		"bisha":
			handle_bisha_input()
		_:
			return false

	return _did_p1_action_change(before_action, before_frame)


func try_execute_p1_buffered_actions() -> void:
	# 对齐原版 FighterMcCtrler.renderFloorAction 的输入优先级：
	# bishaSUPER / bishaUP / bisha -> skill1/skill2 -> zhao -> attack -> defense -> dash -> move -> jump。
	# 当前 Godot 的 attack 分支同时处理 S+J / W+J，所以放在 skill 前。
	if p1_bisha_buffer_timer > 0.0 and try_execute_one_p1_buffer("bisha"):
		p1_bisha_buffer_timer = 0.0
		return
	if p1_attack_buffer_timer > 0.0 and try_execute_one_p1_buffer("attack"):
		p1_attack_buffer_timer = 0.0
		return
	if p1_skill_buffer_timer > 0.0 and try_execute_one_p1_buffer("skill"):
		p1_skill_buffer_timer = 0.0
		return
	if p1_dash_buffer_timer > 0.0 and try_execute_one_p1_buffer("dash"):
		p1_dash_buffer_timer = 0.0
		return
	if p1_jump_buffer_timer > 0.0 and try_execute_one_p1_buffer("jump"):
		p1_jump_buffer_timer = 0.0
		return


func clear_p1_input_buffers() -> void:
	p1_attack_buffer_timer = 0.0
	p1_skill_buffer_timer = 0.0
	p1_bisha_buffer_timer = 0.0
	p1_jump_buffer_timer = 0.0
	p1_dash_buffer_timer = 0.0
	clear_p1_original_attack_chain_window()


func fill_both_players_qi() -> void:
	# 按“p”补满怒气：只补满 qi，不改 HP / energy / fzqi，避免干扰防御、破防和 KO 测试。
	if p1 != null:
		set_node_float_property(p1, "qi", get_node_float_property(p1, "qi_max", 300.0))
	if p2 != null:
		set_node_float_property(p2, "qi", get_node_float_property(p2, "qi_max", 300.0))
	if fight_hud != null and fight_hud.has_method("qibar_fad_in"):
		fight_hud.call("qibar_fad_in", true)
	update_resource_ui()
	print("按 P：P1/P2 怒气已补满。P1 qi=", get_node_float_property(p1, "qi", 0.0), " P2 qi=", get_node_float_property(p2, "qi", 0.0))


func handle_p2_debug_input() -> void:
	if not ORIGINAL_DEV_KEYS_ENABLED:
		return
	var p_pressed: bool = Input.is_key_pressed(KEY_P)
	var p_just: bool = p_pressed and not prev_p_pressed
	prev_p_pressed = p_pressed

	if not p_just:
		return

	if p1 == null or p2 == null:
		return

	if not p2.has_method("play_action"):
		print("P2 test attack skipped: P2 不是 ManifestFighter。")
		return

	if p2.has_method("can_ground_action") and not as_bool(p2.call("can_ground_action")):
		print("P2 test attack skipped: P2 当前不能地面行动。")
		return

	var p1_pos: Vector2 = get_node_ground_pos(p1, P1_START_POS)
	var p2_pos: Vector2 = get_node_ground_pos(p2, P2_START_POS)
	var face_to_p1: int = 1 if p1_pos.x >= p2_pos.x else -1

	if p2.has_method("set_facing"):
		p2.call("set_facing", face_to_p1)

	p2.call("play_action", "atk1")
	p2_test_attack_has_hit = false
	p2_test_attack_key = ""
	print("P2 test attack: 原版 J/砍1 -> k1atm -> HitVO k1，用于验证 P1 S+J setHurtAction。")


func handle_dash_input() -> void:
	# 原版 renderAirAction 末尾允许空中 dash：doDashAir(瞬步)。
	# doDashAir 条件：_action.jumpTimes >= 1，消耗 energy=30，并把 jumpTimes 清零。
	if get_node_in_air_safe(p1):
		if not p1.has_method("can_original_air_dash") or not as_bool(p1.call("can_original_air_dash")):
			return
		if not try_use_p1_energy(30.0, true, "空中瞬步 / air dash"):
			return
		if p1.has_method("try_start_original_air_dash"):
			p1.call("try_start_original_air_dash")
		return

	if not node_can_ground_action_safe(p1):
		return

	# 原版 FighterMcCtrler.doDash：hasEnergy(20, true) 后 useEnergy(20)。
	# 注意这里消耗的是 energy/体力，不是 qi/怒气。
	if not try_use_p1_energy(20.0, true, "地面瞬步 / dash"):
		return

	# 原版“瞬步”不是直接把角色平移 180px；mc_023 瞬步帧为：
	# frame 28: parent.$mc_ctrler.dash(4)
	# frame 33: parent.$mc_ctrler.dashStop()
	# 所以这里只切动作，让时间轴 dash/dashStop 事件驱动位移，避免“过远 + 滑动”。
	node_play_action_safe(p1, "dash")
	if ORIGINAL_DASH_INPUT_MANUAL_DISTANCE != 0.0:
		p1.position.x += ORIGINAL_DASH_INPUT_MANUAL_DISTANCE * get_node_facing(p1)
		clamp_fighter_to_original_map_bounds(p1)


func fighter_has_action(fighter: Variant, action_name: String) -> bool:
	return fighter != null and is_instance_valid(fighter) and fighter.has_method("has_original_action") and as_bool(fighter.call("has_original_action", action_name))


func play_action_if_available(fighter: Variant, action_name: String, fallback_action: String = "") -> bool:
	if fighter == null or not is_instance_valid(fighter) or not fighter.has_method("play_action"):
		return false
	if fighter_has_action(fighter, action_name):
		fighter.play_action(action_name)
		return true
	if fallback_action != "" and fighter_has_action(fighter, fallback_action):
		fighter.play_action(fallback_action)
		return true
	return false


func handle_attack_input() -> void:
	var up_pressed: bool = Input.is_key_pressed(KEY_W)
	var down_pressed: bool = Input.is_key_pressed(KEY_S)

	# 空中 J：原版 attackAIR，蓝染对应“跳砍”。
	if get_node_in_air_safe(p1):
		p1_air_skill_ready = false
		p1_air_bisha_ready = false
		p1.start_air_attack()
		return

	if try_consume_p1_original_attack_chain(up_pressed, down_pressed):
		return

	# 原版“砍技2_CHK”在全局帧 608 同时调用：
	#   setAttack("砍4_QK")
	#   setSkill2("砍技2_1")
	# 因此进入 CHK 且到达原版衔接窗口后：
	#   再按 J 进入 砍4_QK / atk4_extra
	#   再按 W+J 进入 砍技2_1 / attack_skill2_1
	if get_node_current_action_safe(p1) == "attack_skill2_check" and get_node_frame_index_safe(p1) >= 11 and get_node_frame_index_safe(p1) < 18:
		if up_pressed and attack_skill2_1_ready:
			node_play_action_safe(p1, "attack_skill2_1")
			attack_skill2_1_ready = false
			attack_skill2_next_attack_ready = false
			p1_zhao1_ready = false
			return

		if not up_pressed and not down_pressed and attack_skill2_next_attack_ready:
			play_action_if_available(p1, "atk4_extra", "atk4")
			attack_skill2_next_attack_ready = false
			return

	# 地面 S+J：原版 skill1() = down + attack，对应“砍技1”。
	# 注意：砍技1本体是反击准备，真正攻击动作是被打时转入“砍技1_HA”。
	if down_pressed and (node_can_ground_action_safe(p1) or can_original_defense_action(p1)):
		node_play_action_safe(p1, "attack_skill1")
		return

	# 地面 W+J：原版 skill2() = up + attack，对应“砍技2”。
	if up_pressed and node_can_ground_action_safe(p1):
		attack_skill2_1_ready = false
		attack_skill2_next_attack_ready = false
		clear_p1_original_attack_chain_window()
		node_play_action_safe(p1, "attack_skill2")
		return

	# 地面 J 连段。窗口按蓝染 mc_023 时间轴 setAttack / endAct 校正。
	if node_can_ground_action_safe(p1):
		clear_p1_original_attack_chain_window()
		node_play_action_safe(p1, "atk1")


func can_start_p1_ground_bisha() -> bool:
	if p1 == null or get_node_in_air_safe(p1): return false
	if node_can_ground_action_safe(p1): return true
	return Input.is_key_pressed(KEY_S) and can_original_defense_action(p1)


func handle_skill_input() -> void:
	var up_pressed: bool = Input.is_key_pressed(KEY_W)
	var down_pressed: bool = Input.is_key_pressed(KEY_S)

	# 空中 U：原版 skillAIR，蓝染对应“跳招”。
	# 跳砍第 9 帧 setSkillAIR 后，即使 jump_attack 还没播完，也允许接空中 U。
	if get_node_in_air_safe(p1):
		# 原版 skillAIR 不等待 jump/fall 动作结束；airHitTimes 可用即可。
		var followup: bool = p1_air_skill_ready and p1.current_action == "jump_attack" and not p1.in_hitstun
		if not followup and p1.has_method("can_original_air_action") and not as_bool(p1.call("can_original_air_action")):
			return
		p1_air_skill_ready = false
		p1_air_bisha_ready = false
		if p1.has_method("consume_original_air_action_limits"):
			p1.consume_original_air_action_limits()
		var action := "air_skill"
		if down_pressed and p1.current_action in ["jump","jump_mid","fall"] and p1.has_original_action("air_skill_down"):
			action = "air_skill_down"
		if p1.character_id in ["naruto_onetail","naruto_fourtail","sasuke_juin"]:
			p1.prepare_original_air_action()
		node_play_action_safe(p1, action)
		return

	# 原版 setZhao1()：时间轴置位后，下一次 U 允许接“招1”。
	# 旧逻辑用 action+frame 硬编码；Step15 改为吃 manifest 里的 enable_zhao 事件。
	if p1_zhao1_ready:
		p1_zhao1_ready = false
		node_play_action_safe(p1, "skill1")
		return

	if not node_can_ground_action_safe(p1) and not (down_pressed and can_original_defense_action(p1)):
		return

	# 原版 FighterKeyCtrler：
	# U      = zhao1()，对应“招1”
	# S + U  = zhao2()，对应“招2”
	# W + U  = zhao3()，对应“招3”
	# 注意：这里不再手动播放 leihoupao 临时特效，后续要从 XFL 的 addAttacker / hitbox 继续还原。
	if down_pressed:
		node_play_action_safe(p1, "skill2")
	elif up_pressed:
		node_play_action_safe(p1, "skill3")
	else:
		node_play_action_safe(p1, "skill1")


func handle_bisha_input() -> void:
	var up_pressed: bool = Input.is_key_pressed(KEY_W)
	var down_pressed: bool = Input.is_key_pressed(KEY_S)

	# 空中 I：原版 bishaAIR，对应“空中必杀”。
	# FighterMcCtrler.renderAirAction() 在空中每帧先判断 attackAIR / skillAIR / bishaAIR，
	# 不要求当前 jump/fall 动作已经播放结束；只要 airHitTimes 仍可用即可。
	if get_node_in_air_safe(p1):
		# 普通 Naruto(mc_0004) 没有“空中必杀”标签，不能像 Aizen 一样强行调用 super_air 或误耗气。
		if fighter_has_action(p1, "super_air"):
			var followup: bool = p1_air_bisha_ready and p1.current_action == "jump_attack" and not p1.in_hitstun
			if not followup and p1.has_method("can_original_air_action") and not as_bool(p1.call("can_original_air_action")):
				return
			if not try_use_p1_qi(100.0, "空中必杀 / super_air"):
				return
			p1_air_skill_ready = false
			p1_air_bisha_ready = false
			if p1.has_method("consume_original_air_action_limits"):
				p1.consume_original_air_action_limits()
			node_play_action_safe(p1, "super_air")
		return

	if not can_start_p1_ground_bisha():
		return

	# 原版 FighterKeyCtrler：
	# bisha()      = superSkill(justDown) && !(up || down)
	# bishaUP()    = superSkill(justDown) && up
	# bishaSUPER() = superSkill(justDown) && down
	# FighterMcCtrler.renderFloorAction 顺序：bishaSUPER -> bishaUP -> bisha。
	if down_pressed:
		if try_use_p1_qi(300.0, "超必杀 / super_special"):
			print("Step51 S+I super_special accepted: play original label 超必杀 / cbs2+cbs")
			node_play_action_safe(p1, "super_special")
	elif up_pressed:
		if try_use_p1_qi(100.0, "上必杀 / super_up"):
			node_play_action_safe(p1, "super_up")
	else:
		if try_use_p1_qi(100.0, "普通必杀 / super"):
			node_play_action_safe(p1, "super")


func handle_p1_air_move(delta: float) -> void:
	# 原版 FighterMcCtrler.renderAirAction() 最后：if (_action.airMove) doAirMove();
	# doAirMove() 会在空中按 moveLEFT/moveRIGHT 水平移动，不切 walk 动画。
	if p1 == null or not as_bool(p1.get("in_air")):
		return
	if as_bool(p1.get("in_hitstun")) or ko_finished or not p1.original_air_move_enabled:
		return
	var moved: bool = false
	if Input.is_key_pressed(KEY_A) and not Input.is_key_pressed(KEY_D):
		p1.position.x -= p1.move_speed * delta
		moved = true
	elif Input.is_key_pressed(KEY_D) and not Input.is_key_pressed(KEY_A):
		p1.position.x += p1.move_speed * delta
		moved = true
	if moved:
		clamp_fighter_to_original_map_bounds(p1)


func handle_p2_air_move(delta: float) -> void:
	# 同步 P2：原版 P2 输入同样走 FighterKeyCtrler.moveLEFT/moveRIGHT。
	if p2 == null or not as_bool(p2.get("in_air")):
		return
	if as_bool(p2.get("in_hitstun")) or ko_finished or not p2.original_air_move_enabled:
		return
	var moved: bool = false
	if p2_key_left_pressed() and not p2_key_right_pressed():
		p2.position.x -= p2.move_speed * delta
		moved = true
	elif p2_key_right_pressed() and not p2_key_left_pressed():
		p2.position.x += p2.move_speed * delta
		moved = true
	if moved:
		clamp_fighter_to_original_map_bounds(p2)


func _on_p1_frame_event(action_name: String, event_data: Dictionary) -> void:
	var relative_frame: int = int(event_data.get("relative_frame", -1))

	for call_data in event_data.get("calls", []):
		var raw_call: Dictionary = call_data
		var semantic: Dictionary = raw_call.get("semantic", {})
		record_original_action_grant(p1, raw_call)
		if handle_original_native_actor_call(p1, raw_call): continue

		# Step126：Naruto 超必杀原版是 fighter_ctrler.moveOnce(0,-150)，不是 setVelocity(0,-150)。
		# Step125 的解析器把它误归为 movement/move，导致视角被强制拉到空中并长时间无法落地。
		if str(raw_call.get("object", "")) == "fighter_ctrler" and str(raw_call.get("method", "")) == "moveOnce":
			move_fighter_once_by_original_args(p1, action_name, relative_frame, raw_call.get("args", []) as Array)
			continue
		if raw_call.get("object") == "mc_ctrler" and raw_call.get("method") == "hurtFly":
			p1._start_original_hurt_fly(float(raw_call.args[0])*p1.facing,float(raw_call.args[1]),false)
			continue

		if semantic.is_empty():
			handle_aizen_raw_call_event(action_name, relative_frame, raw_call)
			continue

		handle_aizen_semantic_event(action_name, relative_frame, semantic)




func _on_p2_frame_event(action_name: String, event_data: Dictionary) -> void:
	var relative_frame: int = int(event_data.get("relative_frame", -1))

	for call_data in event_data.get("calls", []):
		var raw_call: Dictionary = call_data
		var semantic: Dictionary = raw_call.get("semantic", {})
		record_original_action_grant(p2, raw_call)
		if handle_original_native_actor_call(p2, raw_call): continue

		# Step126：Naruto 超必杀原版是 fighter_ctrler.moveOnce(0,-150)，不是 setVelocity(0,-150)。
		# P2 同步跳过 Step125 解析出来的错误 movement/move 语义。
		if str(raw_call.get("object", "")) == "fighter_ctrler" and str(raw_call.get("method", "")) == "moveOnce":
			move_fighter_once_by_original_args(p2, action_name, relative_frame, raw_call.get("args", []) as Array)
			continue
		if raw_call.get("object") == "mc_ctrler" and raw_call.get("method") == "hurtFly":
			p2._start_original_hurt_fly(float(raw_call.args[0])*p2.facing,float(raw_call.args[1]),false)
			continue

		if semantic.is_empty():
			handle_aizen_p2_raw_call_event(action_name, relative_frame, raw_call)
			continue

		handle_aizen_p2_semantic_event(action_name, relative_frame, semantic)


func handle_aizen_p2_raw_call_event(action_name: String, relative_frame: int, raw_call: Dictionary) -> void:
	if handle_original_transformation_call(p2, raw_call): return
	var object_name: String = str(raw_call.get("object", ""))
	var method_name: String = str(raw_call.get("method", ""))
	var args: Array = raw_call.get("args", []) as Array

	if object_name == "effect_ctrler":
		match method_name:
			"shadow":
				var r: int = int(_raw_args_number(args, 0, 0.0))
				var g: int = int(_raw_args_number(args, 1, 0.0))
				var b: int = int(_raw_args_number(args, 2, 0.0))
				start_fighter_shadow(p2, r, g, b)
			"endShadow":
				end_p2_shadow()
			"shake":
				play_fighter_effect_shake_event(action_name, relative_frame, args)
			"startShake":
				start_fighter_effect_hold_shake_event(action_name, relative_frame, args)
			"endShake":
				end_fighter_effect_hold_shake_event(action_name, relative_frame)
			"playSoundHit1":
				play_original_timeline_asset_sound("se_hit1", action_name, relative_frame)
			"playSoundHit2":
				play_original_timeline_asset_sound("se_hit2", action_name, relative_frame)
			"walk":
				play_original_walk_sound(action_name, relative_frame)
			"slowDown":
				play_original_slow_down_event(action_name, relative_frame, args)
			"slowDownResume":
				play_original_slow_down_resume_event(action_name, relative_frame)
			_:
				pass
		return

	if object_name == "fighter_ctrler":
		match method_name:
			"moveOnce":
				move_fighter_once_by_original_args(p2, action_name, relative_frame, args)
			"justHit":
				handle_original_raw_just_hit_branch(p2, true, action_name, relative_frame, raw_call)
			"setDirectToTarget":
				face_p2_current_target(action_name, relative_frame)
			"setCross":
				var cross_enabled: bool = args.size() > 0 and as_bool(args[0])
				set_fighter_cross_enabled(p2, cross_enabled, action_name, relative_frame, "P2")
			_:
				pass
		return

	if object_name == "mc_ctrler" and method_name == "moveTarget":
		var move_args_raw: String = str(raw_call.get("args_raw", ""))
		handle_original_move_target_event_for_actor(p2, p1, action_name, relative_frame, {"args_raw": move_args_raw}, "P2")
		return

	if object_name == "mc_ctrler" and method_name == "fire":
		start_original_naruto_fire_bullet(p2, args, str(raw_call.get("args_raw", "")), true, action_name, relative_frame)
		return

	if object_name == "mc_ctrler" and method_name == "setTouchFloor":
		handle_original_set_touch_floor_for_fighter(p2, args, action_name, relative_frame, true)
		return

	if object_name != "mc_ctrler" or method_name != "addAttacker":
		return
	if args.is_empty():
		return

	var attacker_name: String = str(args[0])
	if start_character_attacker_for_fighter(p2, attacker_name, true):
		return
	if attacker_name == "bsmc":
		var args_raw: String = str(raw_call.get("args_raw", ""))
		var raw_offset: Vector2 = parse_add_attacker_follow_offset(args_raw, BSMC_ORIGINAL_TARGET_OFFSET)
		play_p2_attacker_at_target("bsmc", raw_offset, 1.0)
		p2_active_original_hitbox = "bsmc"
	elif attacker_name == "zh3mc":
		play_p2_attacker_at_self("zh3mc", Vector2.ZERO, 1.0)
		p2_active_original_hitbox = "zh3mc"


func handle_aizen_p2_semantic_event(action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	var event_type: String = str(semantic.get("type", ""))

	match event_type:
		"timeline_sound":
			play_character_timeline_sound(p2, semantic, action_name, relative_frame)

		"super_effect_start":
			if ko_finished or original_round_end_actions_applied:
				force_clear_bisha_after_round_end()
				return
			var original_face_id: String = str(semantic.get("effect_name", ""))
			var is_super: bool = semantic.get("is_super", false) == true
			if bisha_effect != null:
				# Step80：原版 EffectCtrl.bisha(true) 先 cameraFocusOne(target)，再 doEffectById("bisha_super", target.x, target.y - 50)。
				# 当前 XG_cbs 在 HUD 层播放，所以先更新镜头，再把原版世界坐标换算到屏幕坐标。
				if is_super:
					begin_original_bisha_super_camera_focus(p2)
				var bisha_origin: Vector2 = p2.position + Vector2(0, ORIGINAL_FIGHTER_FOOT_OFFSET_Y)
				begin_original_bisha_stage_mode(is_super, p2)
				bisha_effect.play_bisha(is_super, original_face_id, p2.position.x > p1.position.x, bisha_origin, camera_zoom)

		"super_effect_end":
			if bisha_effect != null:
				bisha_effect.end_bisha()
			end_original_bisha_stage_mode(p2)

		"effect":
			var effect_method: String = str(semantic.get("effect_method", ""))
			if effect_method == "shine":
				play_original_shine_event(action_name, relative_frame, semantic)
			elif effect_method == "dash":
				play_original_dash_effect_for_fighter(p2, action_name, relative_frame)
			elif effect_method == "walk":
				play_original_walk_sound(action_name, relative_frame)
			elif effect_method == "slowDown":
				var slow_args: Array = semantic.get("args", []) as Array
				play_original_slow_down_event(action_name, relative_frame, slow_args)
			elif effect_method == "slowDownResume":
				play_original_slow_down_resume_event(action_name, relative_frame)
			elif effect_method == "shake":
				var shake_args: Array = semantic.get("args", []) as Array
				play_fighter_effect_shake_event(action_name, relative_frame, shake_args)
			elif effect_method == "startShake":
				var hold_args: Array = semantic.get("args", []) as Array
				start_fighter_effect_hold_shake_event(action_name, relative_frame, hold_args)
			elif effect_method == "endShake":
				end_fighter_effect_hold_shake_event(action_name, relative_frame)

		"end_action":
			p2.original_action_grants.clear()
			end_p2_shadow()
			clear_original_move_target_binding("p2 endAct")
			clear_original_catch_target(p2)
			if p2 != null and p2.has_method("set_steel_body"):
				p2.set_steel_body(false, false)
			if action_name == "jump_attack" or action_name.begins_with("air_skill") or action_name == "super_air":
				p2_air_skill_ready = false
				p2_air_bisha_ready = false
				if p2 != null and p2.has_method("unlock_original_action"):
					p2.unlock_original_action()

		"return_idle":
			end_p2_shadow()
			clear_original_move_target_binding("p2 idle")
			clear_original_catch_target(p2)
			p2_air_skill_ready = false
			p2_air_bisha_ready = false
			p2_attack_skill2_1_ready = false
			p2_attack_skill2_next_attack_ready = false
			clear_p2_original_attack_chain_window()
			p2_zhao1_ready = false
			_reset_p2_active_attacker_state()
			if p2 != null and p2.has_method("clear_original_timeline_states"):
				p2.clear_original_timeline_states()
			if p2 != null and p2.has_method("return_to_neutral_from_timeline"):
				p2.return_to_neutral_from_timeline()

		"hit_target_check":
			var checker_name: String = str(semantic.get("checker", semantic.get("hit_mc", "")))
			var target_label: String = str(semantic.get("target_action", semantic.get("success_label", "")))
			var target_action: String = map_original_label_to_action(target_label)
			if target_action == "":
				target_action = target_label
			if checker_name != "" and target_action != "":
				p2_pending_hit_target_source_action = action_name
				p2_pending_hit_target_checker = checker_name
				p2_pending_hit_target_action = target_action
				p2_pending_hit_target_enabled = true

		"set_hurt_action":
			var hurt_label: String = str(semantic.get("target_label", ""))
			var hurt_action: String = map_original_label_to_action(hurt_label)
			if hurt_action == "":
				hurt_action = hurt_label
			if hurt_action != "" and p2 != null and p2.has_method("set_original_hurt_action"):
				p2.set_original_hurt_action(hurt_action)

		"add_qi":
			var qi_value: float = float(semantic.get("value", 0.0))
			if qi_value > 0.0 and p2 != null and p2.has_method("add_qi"):
				p2.add_qi(qi_value)

		"steel_body":
			var steel_enabled: bool = semantic.get("enabled", false) == true
			var steel_super: bool = semantic.get("is_super", false) == true
			if p2 != null and p2.has_method("set_steel_body"):
				p2.set_steel_body(steel_enabled, steel_super)

		"enable_skill":
			var enable_method: String = str(semantic.get("method", ""))
			if enable_method == "setSkillAIR":
				p2_air_skill_ready = true
			elif enable_method == "setSkill2":
				var skill2_label: String = str(semantic.get("target_label", ""))
				var skill2_action: String = map_original_label_to_action(skill2_label)
				if skill2_action == "attack_skill2_1":
					p2_attack_skill2_1_ready = true
				else:
					p2_chain_skill2_ready = true
					try_execute_p2_original_chain_window_now()

		"enable_next_attack":
			var attack_label: String = str(semantic.get("target_label", ""))
			var attack_action: String = map_original_label_to_action(attack_label)
			if attack_action != "":
				p2_next_attack_action = attack_action
				p2_next_attack_ready = true
				if attack_action == "atk4_extra":
					p2_attack_skill2_next_attack_ready = true
				try_execute_p2_original_chain_window_now()

		"enable_zhao":
			p2_zhao1_ready = true

		"set_cross":
			var cross_enabled_sem: bool = semantic.get("enabled", false) == true
			set_fighter_cross_enabled(p2, cross_enabled_sem, action_name, relative_frame, "P2")

		"face_target":
			face_p2_current_target(action_name, relative_frame)

		"air_move":
			var air_move_enabled: bool = semantic.get("enabled", false) == true
			if p2 != null and p2.has_method("set_air_move_enabled"):
				p2.set_air_move_enabled(air_move_enabled)

		"if_last_hit_play":
			handle_original_just_hit_to_play_for_fighter(p2, true, action_name, relative_frame, semantic)

		"stop_animation":
			if p2 != null and p2.has_method("stop_original_animation"):
				p2.stop_original_animation()

		"move_target":
			# 原版 FighterMcCtrler.moveTarget(params) 绑定的是当前施法者的 currentTarget。
			# P2 触发时目标应是 P1；旧实现只给 P1 处理，或全局错误绑定到 P2，
			# 会导致 P2 自己被 original_move_target_bound 锁住，从而特定技能后无法控制。
			handle_original_move_target_event_for_actor(p2, p1, action_name, relative_frame, semantic, "P2")

		"teleport_or_move_to_target":
			var offset_x_value: Variant = semantic.get("x", null)
			var offset_y_value: Variant = semantic.get("y", null)
			var auto_turn: bool = semantic.get("auto_turn", false) == true
			move_fighter_to_target(p2, p1, offset_x_value, offset_y_value, auto_turn)

		"apply_gravity":
			var apply_g: bool = semantic.get("enabled", true) == true
			if p2 != null and p2.has_method("set_apply_gravity_enabled"):
				p2.set_apply_gravity_enabled(apply_g)

		"movement":
			handle_original_movement_event_for_fighter(p2, action_name, relative_frame, semantic)

		"dash_or_stop":
			handle_original_dash_or_stop_event_for_fighter(p2, action_name, relative_frame, semantic)

		"add_attacker":
			var attacker_name: String = str(semantic.get("attacker", ""))
			if start_character_attacker_for_fighter(p2, attacker_name, true):
				pass
			elif attacker_name == "bsmc":
				play_p2_attacker_at_target("bsmc", BSMC_ORIGINAL_TARGET_OFFSET, 1.0)
				p2_active_original_hitbox = "bsmc"
			elif attacker_name == "zh3mc":
				play_p2_attacker_at_self("zh3mc", Vector2.ZERO, 1.0)
				p2_active_original_hitbox = "zh3mc"

		"enable_super":
			var enable_method_super: String = str(semantic.get("method", ""))
			if enable_method_super == "setBishaAIR":
				p2_air_bisha_ready = true

		_:
			pass



func get_character_action_instance_local_rect(fighter: Variant, action_name: String, instance_name: String) -> Rect2:
	var id: String = get_fighter_character_id(fighter, "aizen")
	if not character_attack_manifests.has(id):
		load_character_attack_manifest(id)
	var manifest: Dictionary = character_attack_manifests.get(id, {}) as Dictionary
	var actions: Dictionary = manifest.get("actions", {}) as Dictionary
	var entries: Array = actions.get(action_name, []) as Array
	for item_v in entries:
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_v as Dictionary
		if str(item.get("instance", "")) != instance_name:
			continue
		var r: Array = item.get("rect", []) as Array
		if r.size() < 4:
			continue
		return Rect2(Vector2(float(r[0]), float(r[1])), Vector2(float(r[2]), float(r[3])))
	return Rect2()


func get_original_naruto_fire_spec(mc_name: String, args_raw: String) -> Dictionary:
	# 原版 mc_0004：
	#   fire("zh1atm",{x:{start:15,hit:3},hold:1,hits:3})  -> U / zh1 / Bullet
	#   fire("zh2atm",{x:{start:10,hit:5},hold:1.5,hits:5,hp:200}) -> S+U / zh2 / Bullet
	var spec: Dictionary = {}
	if mc_name == "zh1atm":
		spec = {"hit":"zh1", "action":"skill1", "start":15.0, "hit_speed":3.0, "hold":1.0, "hits":3}
	elif mc_name == "zh2atm":
		spec = {"hit":"zh2", "action":"skill2", "start":10.0, "hit_speed":5.0, "hold":1.5, "hits":5}
	else:
		return {}
	# 保留从 raw 中读取的能力，避免后续重新导出参数变化。
	var start_value: float = parse_named_number_after_marker(args_raw, "start:", float(spec.get("start", 0.0)))
	var hit_value: float = parse_named_number_after_marker(args_raw, "hit:", float(spec.get("hit_speed", 0.0)))
	var hold_value: float = parse_named_number_after_marker(args_raw, "hold:", float(spec.get("hold", 0.0)))
	var hits_value: float = parse_named_number_after_marker(args_raw, "hits:", float(spec.get("hits", 1)))
	spec["start"] = start_value
	spec["hit_speed"] = hit_value
	spec["hold"] = hold_value
	spec["hits"] = int(hits_value)
	return spec


func parse_named_number_after_marker(text: String, marker: String, fallback: float) -> float:
	var pos: int = text.find(marker)
	if pos < 0:
		return fallback
	var start: int = pos + marker.length()
	var end: int = start
	while end < text.length():
		var ch: String = text.substr(end, 1)
		if not ((ch >= "0" and ch <= "9") or ch == "-" or ch == "."):
			break
		end += 1
	var value_text: String = text.substr(start, end - start).strip_edges()
	if value_text == "":
		return fallback
	return float(value_text)


func start_original_naruto_fire_bullet(fighter: Variant, args: Array, args_raw: String, is_p2_actor: bool, action_name: String, relative_frame: int) -> bool:
	if fighter == null or args.is_empty():
		return false
	if get_fighter_character_id(fighter, "") != "naruto":
		return false
	var mc_name: String = str(args[0])
	var spec: Dictionary = get_original_naruto_fire_spec(mc_name, args_raw)
	if spec.is_empty():
		return false
	var bullet_action: String = str(spec.get("action", action_name))
	var local_rect: Rect2 = get_character_action_instance_local_rect(fighter, bullet_action, mc_name)
	if local_rect.size == Vector2.ZERO:
		return false
	var facing_dir: int = get_node_facing(fighter)
	var origin: Vector2 = get_node_ground_pos(fighter, P1_START_POS if not is_p2_actor else P2_START_POS)
	var bullet: Dictionary = {
		"owner": fighter,
		"action": bullet_action,
		"mc": mc_name,
		"hit": str(spec.get("hit", "")),
		"rect": local_rect,
		"pos": origin,
		"facing": facing_dir,
		"speed_x": float(spec.get("start", 0.0)) * float(facing_dir),
		"hit_speed_x": float(spec.get("hit_speed", 0.0)) * float(facing_dir),
		"hold_left": float(spec.get("hold", 1.0)),
		"hits_left": int(spec.get("hits", 1)),
		"frame_accum": 0.0,
		"last_hit_tick": -99999,
		"debug_label": "Naruto fire " + mc_name
	}
	if is_p2_actor:
		p2_original_bullets.append(bullet)
	else:
		p1_original_bullets.append(bullet)
	print("Naruto 原版 fire Bullet 启动 actor=", "P2" if is_p2_actor else "P1", " action=", action_name, " frame=", relative_frame, " mc=", mc_name, " spec=", spec, " rect=", local_rect)
	return true


func update_original_naruto_bullets(delta: float) -> void:
	update_original_naruto_bullet_list(p1_original_bullets, false, delta)
	update_original_naruto_bullet_list(p2_original_bullets, true, delta)


func update_original_naruto_bullet_list(bullets: Array, is_p2_actor: bool, delta: float) -> void:
	for i: int in range(bullets.size() - 1, -1, -1):
		var bullet: Dictionary = bullets[i] as Dictionary
		var owner: Variant = bullet.get("owner", null)
		if owner == null or not is_instance_valid(owner):
			bullets.remove_at(i)
			continue
		var hold_left: float = float(bullet.get("hold_left", 0.0)) - delta
		bullet["hold_left"] = hold_left
		if hold_left <= 0.0 or int(bullet.get("hits_left", 0)) <= 0:
			bullets.remove_at(i)
			continue
		var frame_step: float = ORIGINAL_GAME_RENDER_FPS * delta
		bullet["frame_accum"] = float(bullet.get("frame_accum", 0.0)) + frame_step
		var pos: Vector2 = bullet.get("pos", Vector2.ZERO) as Vector2
		pos.x += float(bullet.get("speed_x", 0.0)) * ORIGINAL_SPEED_PLUS_DEFAULT * frame_step
		bullet["pos"] = pos
		bullets[i] = bullet
		var local_rect: Rect2 = bullet.get("rect", Rect2()) as Rect2
		var facing_dir: int = int(bullet.get("facing", 1))
		var world_rect: Rect2 = make_directed_rect(pos, local_rect, facing_dir)
		var target: Variant = p1 if is_p2_actor else p2
		var hurt_rect: Rect2 = get_p1_hurt_rect() if is_p2_actor else get_target_hurt_rect()
		if attack_debug_enabled:
			if is_p2_actor:
				draw_p2_attack_box(world_rect, "P2 " + str(bullet.get("debug_label", "bullet")))
			else:
				draw_original_attack_box(world_rect, str(bullet.get("debug_label", "bullet")))
		if target == null or not hurt_rect.has_area() or not world_rect.intersects(hurt_rect):
			continue
		var tick: int = int(floor(float(bullet.get("frame_accum", 0.0)) / ORIGINAL_NARUTO_PROJECTILE_REHIT_FRAMES))
		if tick == int(bullet.get("last_hit_tick", -99999)):
			continue
		var hit_id: String = str(bullet.get("hit", ""))
		var hit_vo: Dictionary = get_hit_vo_for_attacker(owner, hit_id)
		var hit_rect: Rect2 = world_rect.intersection(hurt_rect)
		if hit_rect.size == Vector2.ZERO:
			hit_rect = world_rect
		var hit_result: Dictionary = {}
		if target != null and target.has_method("apply_original_hit"):
			hit_result = target.apply_original_hit(hit_vo, facing_dir, pos.x)
		if str(hit_result.get("result", "")) == "knock_fly" and target != null and target.has_method("force_original_hurttype1_knock_fly_if_needed"):
			target.call("force_original_hurttype1_knock_fly_if_needed", hit_vo, facing_dir)
		if hit_result.get("result", "") not in ["", "dead", "ignored"]:
			bullet["last_hit_tick"] = tick
			bullet["hits_left"] = max(0, int(bullet.get("hits_left", 1)) - 1)
			bullet["speed_x"] = float(bullet.get("hit_speed_x", bullet.get("speed_x", 0.0)))
			if is_p2_actor:
				p2_last_hit_vo_id = hit_id
				p2_last_hit_action = str(owner.get("current_action")) if owner != null else ""
			else:
				p1_last_hit_vo_id = hit_id
				p1_last_hit_action = str(owner.get("current_action")) if owner != null else ""
			bullets[i] = bullet
			settle_combat_hit(owner, target, hit_vo, hit_result, hit_rect, is_p2_actor, "bullet", facing_dir)
			if int(bullet.get("hits_left", 0)) <= 0:
				bullets.remove_at(i)


func settle_combat_hit(owner: Variant, target: Variant, hit_vo: Dictionary, hit_result: Dictionary, hit_rect: Rect2, is_p2_actor: bool, source: String, facing: int) -> void:
	var result: String = str(hit_result.get("result", ""))
	if result in ["", "dead", "ignored"]:
		return
	# FighterMcCtrler.beHit pushes the attacking BaseGameSprite back at a wall.
	# Bullet owners and detached attackers are not the player's main sprite.
	if source == "main_attack" and result != "counter" and get_original_touch_side(target) and absf(owner.position.x-target.position.x) < 100.0:
		var target_on_left: bool = target.position.x < owner.position.x
		var direction := 1 if target_on_left else -1
		if (target_on_left and owner.facing == 1) or (not target_on_left and owner.facing == -1): direction = 0
		owner.original_wall_velocity = clampf(float(hit_vo.get("hitx",0))*direction*1.4,-20.0,20.0)*ORIGINAL_FPS
	play_original_hit_feedback(hit_vo, hit_rect, result, facing, target)
	add_qi_on_hit(owner, target, hit_vo, source)
	if result in ["counter", "defense", "steel", "catch"]:
		return
	if is_p2_actor:
		p2_combo_count += 1
		p2_combo_timer = COMBO_RESET_TIME
		p1_combo_count = 0
		p1_combo_timer = 0.0
		p2_score += add_score_by_hit(hit_vo, p2_combo_count)
	else:
		p1_combo_count += 1
		p1_combo_timer = COMBO_RESET_TIME
		p2_combo_count = 0
		p2_combo_timer = 0.0
		p1_score += add_score_by_hit(hit_vo, p1_combo_count)


func handle_original_set_touch_floor_for_fighter(fighter: Variant, args: Array, action_name: String, relative_frame: int, is_p2_actor: bool) -> void:
	if fighter == null or args.is_empty():
		return
	var label_name: String = str(args[0])
	var break_act: bool = true
	if args.size() > 1:
		break_act = as_bool(args[1])
	var target_action: String = map_original_label_to_action(label_name)
	if target_action == "":
		target_action = label_name
	if fighter.has_method("set_original_touch_floor_action"):
		fighter.set_original_touch_floor_action(target_action, break_act)
	else:
		fighter.set_meta("original_touch_floor_action", target_action)
		fighter.set_meta("original_touch_floor_break_act", break_act)
	print("原版 setTouchFloor 触发 actor=", "P2" if is_p2_actor else "P1", " action=", action_name, " frame=", relative_frame, " -> ", target_action, " breakAct=", break_act)


func handle_original_raw_just_hit_branch(fighter: Variant, is_p2_actor: bool, action_name: String, relative_frame: int, raw_call: Dictionary) -> void:
	var raw_text: String = str(raw_call.get("args_raw", ""))
	if raw_text.find("bs1") < 0 or raw_text.find("必杀_0") < 0:
		return
	var last_id: String = p2_last_hit_vo_id if is_p2_actor else p1_last_hit_vo_id
	var last_action: String = p2_last_hit_action if is_p2_actor else p1_last_hit_action
	var matched: bool = last_id == "bs1" and last_action == action_name
	print("Naruto 原版 justHit(bs1) 分支检查 actor=", "P2" if is_p2_actor else "P1", " matched=", matched, " last=", last_id, "/", last_action)
	if not matched and fighter != null and fighter.has_method("play_action") and fighter_has_action(fighter, "super_0"):
		fighter.play_action("super_0")


func _nullable_number_to_float(value: Variant, fallback: float = 0.0) -> float:
	if value == null:
		return fallback
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	var text: String = str(value).strip_edges()
	if text == "" or text.to_lower() == "null" or text.to_lower() == "nan":
		return fallback
	return float(text)


func parse_add_attacker_follow_offset(args_raw: String, fallback: Vector2) -> Vector2:
	# 原版 addAttacker params 直接来自 mc_023.xml，例如：
	# addAttacker("bsmc",{x:{followTarget:true,offset:0},y:{followTarget:true,offset:-25},applyG:false})
	# 旧解析器会把 object 参数按逗号切碎，所以这里直接从 args_raw 重新读取 x/y offset。
	return Vector2(
		parse_axis_offset_from_add_attacker_args(args_raw, "x", fallback.x),
		parse_axis_offset_from_add_attacker_args(args_raw, "y", fallback.y)
	)


func parse_axis_offset_from_add_attacker_args(args_raw: String, axis: String, fallback: float) -> float:
	var marker_text: String = axis + ":{"
	var start: int = args_raw.find(marker_text)
	if start < 0:
		return fallback

	var end: int = args_raw.find("}", start)
	if end < 0:
		return fallback

	var block: String = args_raw.substr(start, end - start)
	var offset_marker: String = "offset:"
	var offset_pos: int = block.find(offset_marker)
	if offset_pos < 0:
		return fallback

	var number_start: int = offset_pos + offset_marker.length()
	var number_end: int = block.find(",", number_start)
	if number_end < 0:
		number_end = block.length()

	var value_text: String = block.substr(number_start, number_end - number_start).strip_edges()
	if value_text == "":
		return fallback

	return float(value_text)


func handle_aizen_raw_call_event(action_name: String, relative_frame: int, raw_call: Dictionary) -> void:
	if handle_original_transformation_call(p1, raw_call): return
	# 原版 XFL 时间轴里部分 effect_ctrler 事件目前没有 semantic 字段，必须直接处理 raw call。
	# 这里处理：
	# - mc_ctrler.addAttacker("bsmc" / "zh3mc")
	# - effect_ctrler.shadow(r,g,b)
	# - effect_ctrler.endShadow()
	var object_name: String = str(raw_call.get("object", ""))
	var method_name: String = str(raw_call.get("method", ""))
	var args: Array = raw_call.get("args", []) as Array

	if object_name == "effect_ctrler":
		match method_name:
			"shadow":
				var r: int = int(_raw_args_number(args, 0, 0.0))
				var g: int = int(_raw_args_number(args, 1, 0.0))
				var b: int = int(_raw_args_number(args, 2, 0.0))
				start_p1_shadow(r, g, b)
				print("原版 shadow 触发 action=", action_name, " frame=", relative_frame, " color=", Vector3(r, g, b))
			"endShadow":
				end_p1_shadow()
				print("原版 endShadow 触发 action=", action_name, " frame=", relative_frame)
			"shake":
				play_fighter_effect_shake_event(action_name, relative_frame, args)
			"startShake":
				start_fighter_effect_hold_shake_event(action_name, relative_frame, args)
			"endShake":
				end_fighter_effect_hold_shake_event(action_name, relative_frame)
			"playSoundHit1":
				play_original_timeline_asset_sound("se_hit1", action_name, relative_frame)
			"playSoundHit2":
				play_original_timeline_asset_sound("se_hit2", action_name, relative_frame)
			"walk":
				play_original_walk_sound(action_name, relative_frame)
			"slowDown":
				play_original_slow_down_event(action_name, relative_frame, args)
			"slowDownResume":
				play_original_slow_down_resume_event(action_name, relative_frame)
			_:
				pass
		return

	if object_name == "fighter_ctrler":
		match method_name:
			"moveOnce":
				move_p1_once_by_original_args(action_name, relative_frame, args)
			"justHit":
				handle_original_raw_just_hit_branch(p1, false, action_name, relative_frame, raw_call)
			"setDirectToTarget":
				face_p1_current_target(action_name, relative_frame)
			"setCross":
				var cross_enabled: bool = args.size() > 0 and as_bool(args[0])
				set_p1_cross_enabled(cross_enabled, action_name, relative_frame)
			_:
				pass
		return

	if object_name == "mc_ctrler" and method_name == "moveTarget":
		var move_args_raw: String = str(raw_call.get("args_raw", ""))
		handle_original_move_target_event(action_name, relative_frame, {"args_raw": move_args_raw})
		return

	if object_name == "mc_ctrler" and method_name == "fire":
		start_original_naruto_fire_bullet(p1, args, str(raw_call.get("args_raw", "")), false, action_name, relative_frame)
		return

	if object_name == "mc_ctrler" and method_name == "setTouchFloor":
		handle_original_set_touch_floor_for_fighter(p1, args, action_name, relative_frame, false)
		return

	if object_name != "mc_ctrler" or method_name != "addAttacker":
		return

	if args.is_empty():
		return

	var attacker_name: String = str(args[0])

	if start_character_attacker_for_fighter(p1, attacker_name, false):
		return

	if attacker_name == "bsmc":
		var args_raw: String = str(raw_call.get("args_raw", ""))
		var raw_offset: Vector2 = parse_add_attacker_follow_offset(args_raw, BSMC_ORIGINAL_TARGET_OFFSET)
		print("原版 raw addAttacker 触发：bsmc followTarget offset=", raw_offset, " applyG=false action=", action_name, " frame=", relative_frame)
		play_p1_attacker_at_target("bsmc", raw_offset, 1.0)
		active_original_hitbox = "bsmc"
	elif attacker_name == "zh3mc":
		print("原版 raw addAttacker 触发：zh3mc applyG=false matrix=", ZH3MC_MC023_INSTANCE_MATRIX, " action=", action_name, " frame=", relative_frame)
		play_p1_attacker_at_self("zh3mc", Vector2.ZERO, 1.0)
		active_original_hitbox = "zh3mc"


func handle_aizen_semantic_event(action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	var event_type: String = str(semantic.get("type", ""))

	match event_type:
		"timeline_sound":
			play_character_timeline_sound(p1, semantic, action_name, relative_frame)

		"super_effect_start":
			if ko_finished or original_round_end_actions_applied:
				force_clear_bisha_after_round_end()
				print("Bisha start ignored after round end action=", action_name, " frame=", relative_frame)
				return

			var original_face_id: String = str(semantic.get("effect_name", ""))
			var is_super: bool = semantic.get("is_super", false) == true

			print("Bisha start:", original_face_id, " is_super=", is_super, " action=", action_name, " frame=", relative_frame)

			if bisha_effect != null:
				if is_super:
					begin_original_bisha_super_camera_focus(p1)
				var bisha_origin: Vector2 = p1.position + Vector2(0, ORIGINAL_FIGHTER_FOOT_OFFSET_Y)
				begin_original_bisha_stage_mode(is_super, p1)
				bisha_effect.play_bisha(is_super, original_face_id, p1.position.x > p2.position.x, bisha_origin, camera_zoom)

		"super_effect_end":
			print("Bisha end action=", action_name, " frame=", relative_frame)

			if bisha_effect != null:
				bisha_effect.end_bisha()
			end_original_bisha_stage_mode(p1)

		"effect":
			var effect_method: String = str(semantic.get("effect_method", ""))

			if effect_method == "shine":
				play_original_shine_event(action_name, relative_frame, semantic)

			elif effect_method == "dash":
				play_original_dash_effect(action_name, relative_frame)

			elif effect_method == "walk":
				play_original_walk_sound(action_name, relative_frame)

			elif effect_method == "slowDown":
				var slow_args: Array = semantic.get("args", []) as Array
				play_original_slow_down_event(action_name, relative_frame, slow_args)

			elif effect_method == "slowDownResume":
				play_original_slow_down_resume_event(action_name, relative_frame)

			elif effect_method == "shake":
				var shake_args: Array = semantic.get("args", []) as Array
				play_fighter_effect_shake_event(action_name, relative_frame, shake_args)

			elif effect_method == "startShake":
				var hold_args: Array = semantic.get("args", []) as Array
				start_fighter_effect_hold_shake_event(action_name, relative_frame, hold_args)

			elif effect_method == "endShake":
				end_fighter_effect_hold_shake_event(action_name, relative_frame)

			else:
				print("原版 effect 事件暂未接入 action=", action_name, " frame=", relative_frame, " method=", effect_method)

		"end_action":
			p1.original_action_grants.clear()
			# 原版 endAct()：_action.clearAction(); actionState=FREEZE; setSteelBody(false)。
			# FighterMcCtrler.doAction/idle/doHurt 都会调用 effectCtrler.endShadow()。
			print("原版 endAct 触发 action=", action_name, " frame=", relative_frame)
			end_p1_shadow()
			if p1 != null and p1.has_method("set_steel_body"):
				p1.set_steel_body(false, false)
			clear_original_move_target_binding("endAct")
			clear_original_catch_target(p1)
			if action_name == "jump_attack" or action_name.begins_with("air_skill") or action_name == "super_air":
				if p1 != null and p1.has_method("unlock_original_action"):
					p1.unlock_original_action()

		"return_idle":
			print("原版 idle() 触发 action=", action_name, " frame=", relative_frame)
			end_p1_shadow()
			p1_air_skill_ready = false
			p1_air_bisha_ready = false
			attack_skill2_1_ready = false
			attack_skill2_next_attack_ready = false
			clear_p1_original_attack_chain_window()
			clear_original_move_target_binding("idle")
			clear_original_catch_target(p1)
			if p1 != null and p1.has_method("clear_original_timeline_states"):
				p1.clear_original_timeline_states()
			if p1 != null and p1.has_method("return_to_neutral_from_timeline"):
				p1.return_to_neutral_from_timeline()

		"hit_target_check":
			# 原版 FighterMcCtrler.setHitTarget(checker, action)：
			#   _action.hitTargetChecker = checker
			#   _action.hitTarget = action
			# 当前 manifest 里事件字段来自解析器，常见键名是 hit_mc / success_label；
			# 老补丁曾经只读取 checker / target_action，导致必须靠硬编码兜底。
			var checker_name: String = str(semantic.get("checker", semantic.get("hit_mc", "")))
			var target_label: String = str(semantic.get("target_action", semantic.get("success_label", "")))
			var target_action: String = map_original_label_to_action(target_label)
			if target_action == "":
				target_action = target_label

			print("原版 setHitTarget 触发 action=", action_name, " frame=", relative_frame, " checker=", checker_name, " target=", target_label, " -> ", target_action)
			if checker_name != "" and target_action != "":
				pending_hit_target_source_action = action_name
				pending_hit_target_checker = checker_name
				pending_hit_target_action = target_action
				pending_hit_target_enabled = true

		"set_hurt_action":
			# 原版 FighterMcCtrler.setHurtAction(action)：
			# 被打时不扣血，优先 doAction(hurtAction)。蓝染 S+J 砍技1 在这里转入 砍技1_HA。
			var hurt_label: String = str(semantic.get("target_label", ""))
			var hurt_action: String = map_original_label_to_action(hurt_label)
			if hurt_action == "":
				hurt_action = hurt_label
			print("原版 setHurtAction 触发 action=", action_name, " frame=", relative_frame, " target=", hurt_label, " -> ", hurt_action)
			if hurt_action != "" and p1 != null and p1.has_method("set_original_hurt_action"):
				p1.set_original_hurt_action(hurt_action)

		"add_qi":
			# 原版 FighterMcCtrler.addQi(qi) 直接调用 fighter.addQi(qi)。
			var qi_value: float = float(semantic.get("value", 0.0))
			print("原版 addQi 触发 action=", action_name, " frame=", relative_frame, " value=", qi_value)
			if qi_value > 0.0 and p1 != null and p1.has_method("add_qi"):
				p1.add_qi(qi_value)

		"steel_body":
			# 原版 FighterMcCtrler.setSteelBody(v, isSuper=false)：
			# 进入钢体后被普通攻击命中不打断当前动作，按 doSteelHurt 结算减伤和 energy 消耗。
			var steel_enabled: bool = semantic.get("enabled", false) == true
			var steel_super: bool = semantic.get("is_super", false) == true
			print("原版 setSteelBody 触发 action=", action_name, " frame=", relative_frame, " enabled=", steel_enabled, " super=", steel_super)
			if p1 != null and p1.has_method("set_steel_body"):
				p1.set_steel_body(steel_enabled, steel_super)

		"enable_skill":
			var enable_method: String = str(semantic.get("method", ""))

			if enable_method == "setSkillAIR":
				p1_air_skill_ready = true
				print("原版 setSkillAIR 触发：跳砍后允许接空中 U / 跳招")

			elif enable_method == "setSkill2":
				var skill2_label: String = str(semantic.get("target_label", ""))
				var skill2_action: String = map_original_label_to_action(skill2_label)
				print("原版 setSkill2 触发 action=", action_name, " frame=", relative_frame, " target=", skill2_label, " -> ", skill2_action)
				if skill2_action == "attack_skill2_1":
					attack_skill2_1_ready = true
				else:
					p1_chain_skill2_ready = true
					try_execute_p1_original_chain_window_now()

		"enable_next_attack":
			# 原版 setAttack(label)：把下一次普通 J 的动作切到对应 label；
			# 输入缓冲仍在时，应同帧立刻消费，不等动作播到末尾。
			var attack_label: String = str(semantic.get("target_label", ""))
			var attack_action: String = map_original_label_to_action(attack_label)
			print("原版 setAttack 触发 action=", action_name, " frame=", relative_frame, " target=", attack_label, " -> ", attack_action)
			if attack_action != "":
				p1_next_attack_action = attack_action
				p1_next_attack_ready = true
				if attack_action == "atk4_extra":
					attack_skill2_next_attack_ready = true
				try_execute_p1_original_chain_window_now()

		"enable_zhao":
			# 原版 setZhao1()：当前攻击窗口中允许接 U -> 招1。
			p1_zhao1_ready = true
			print("原版 setZhao1 触发 action=", action_name, " frame=", relative_frame)

		"set_cross":
			var cross_enabled_sem: bool = semantic.get("enabled", false) == true
			set_p1_cross_enabled(cross_enabled_sem, action_name, relative_frame)

		"face_target":
			face_p1_current_target(action_name, relative_frame)

		"air_move":
			var air_move_enabled: bool = semantic.get("enabled", false) == true
			if p1 != null and p1.has_method("set_air_move_enabled"):
				p1.set_air_move_enabled(air_move_enabled)
			else:
				p1.set_meta("original_air_move_enabled", air_move_enabled)
			print("原版 setAirMove 触发 action=", action_name, " frame=", relative_frame, " enabled=", air_move_enabled)

		"if_last_hit_play":
			handle_original_just_hit_to_play(action_name, relative_frame, semantic)

		"stop_animation":
			if p1 != null and p1.has_method("stop_original_animation"):
				p1.stop_original_animation()
			print("原版 stop() 触发 action=", action_name, " frame=", relative_frame)

		"move_target":
			handle_original_move_target_event(action_name, relative_frame, semantic)

		"enable_super":
			var enable_method_super: String = str(semantic.get("method", ""))
			if enable_method_super == "setBishaAIR":
				p1_air_bisha_ready = true
				print("原版 setBishaAIR 触发：跳砍后允许接空中 I / 空中必杀")

		"teleport_or_move_to_target":
			var offset_x_value: Variant = semantic.get("x", null)
			var offset_y_value: Variant = semantic.get("y", null)
			var auto_turn: bool = semantic.get("auto_turn", false) == true
			move_p1_to_current_target(offset_x_value, offset_y_value, auto_turn)

		"apply_gravity":
			var apply_g: bool = semantic.get("enabled", true) == true
			if p1 != null and p1.has_method("set_apply_gravity_enabled"):
				p1.set_apply_gravity_enabled(apply_g)
			print("原版 isApplyG 触发 action=", action_name, " frame=", relative_frame, " enabled=", apply_g)

		"movement":
			handle_original_movement_event_for_fighter(p1, action_name, relative_frame, semantic)

		"dash_or_stop":
			handle_original_dash_or_stop_event_for_fighter(p1, action_name, relative_frame, semantic)

		"add_attacker":
			var attacker_name: String = str(semantic.get("attacker", ""))
			if start_character_attacker_for_fighter(p1, attacker_name, false):
				pass
			elif attacker_name == "bsmc":
				play_p1_attacker_at_target("bsmc", BSMC_ORIGINAL_TARGET_OFFSET, 1.0)
				active_original_hitbox = "bsmc"
			elif attacker_name == "zh3mc":
				play_p1_attacker_at_self("zh3mc", Vector2.ZERO, 1.0)
				active_original_hitbox = "zh3mc"

		_:
			pass

	# addAttacker 仍在 handle_aizen_raw_call_event() 按原始 XFL raw call 处理；
	# 这里不再用 action_name + relative_frame 硬编码 setHitTarget / setHurtAction / setSkill2。
	# 这些事件已经由上面的 semantic 分支直接读取 manifest 中的原始 XFL 解析字段。



func start_fighter_shadow(fighter: Variant, r: int = 0, g: int = 0, b: int = 0) -> void:
	# FighterEffectCtrler.shadow(r,g,b) -> EffectCtrler.startShadow(_targetDisplay,r,g,b)。
	if shadow_effects == null or fighter == null:
		return
	shadow_effects.start_shadow(fighter, r, g, b)


func start_p1_shadow(r: int = 0, g: int = 0, b: int = 0) -> void:
	start_fighter_shadow(p1, r, g, b)


func end_p1_shadow() -> void:
	# 原版 endShadow() 只停止继续新增残影；已有残影继续按 alphaLose 衰减。
	if shadow_effects == null:
		return
	shadow_effects.end_shadow()


func end_p2_shadow() -> void:
	# 当前 ShadowEffectLayer 是统一层，P2 与 P1 一样只停止继续新增残影。
	if shadow_effects == null:
		return
	shadow_effects.end_shadow()


func map_original_label_to_action(label_name: String) -> String:
	# 通用原版标签 -> Godot action 映射。Aizen / Naruto 都从各自 XFL 标签读取，
	# 不能把 Naruto 强行映射到 Aizen 专属动作；这里只做标签名到通用 action name 的翻译。
	var label_map: Dictionary = {
		"站立": "idle",
		"走": "walk",
		"瞬步": "dash",
		"End": "dash_end",
		"起跳": "jump_start",
		"跳": "jump",
		"跳中": "jump_mid",
		"落": "fall",
		"落地": "land",
		"跳砍": "jump_attack",
		"跳招": "air_skill",
		"跳招_L": "air_skill_l",
		"跳招-下": "air_skill_down",
		"跳招_TF": "air_skill_tf",
		"砍1": "atk1",
		"砍2": "atk2",
		"砍3": "atk3",
		"砍4": "atk4",
		"砍4_QK": "atk4_extra",
		"砍5": "atk5",
		"砍技1": "attack_skill1",
		"砍技1_CHK": "attack_skill1_check",
		"砍技1_HA": "attack_skill1_extra",
		"砍技1_1": "attack_skill1_1",
		"砍技2": "attack_skill2",
		"砍技2_CHK": "attack_skill2_check",
		"砍技2_1": "attack_skill2_1",
		"砍技2_HIT": "attack_skill2_hit",
		"招1": "skill1",
		"招1_CHK": "skill1_check",
		"招2": "skill2",
		"招2_CHK": "skill2_check",
		"招2_HIT": "skill2_hit",
		"招2_1": "skill2_1",
		"招3": "skill3",
		"招3_QK": "skill3_qk",
		"招3_1": "skill3_1",
		"摔1": "throw1",
		"摔2": "throw2",
		"必杀": "super",
		"必杀_0": "super_0",
		"必杀_CHK": "super_check",
		"上必杀": "super_up",
		"上必杀_HIT": "super_up_hit",
		"空中必杀": "super_air",
		"空中必杀_L": "super_air_l",
		"空中必杀_TF": "super_air_tf",
		"超必杀": "super_special",
		"超必杀_HIT": "super_special_hit",
		"砍1_SP": "atk1_start",
		"超必杀_L": "super_special_l",
		"超必杀_TF": "super_special_tf",
		"防御": "defend",
		"防御恢复": "defend_recover",
		"被打": "hurt",
		"击飞": "knock_fly",
		"击飞_落": "knock_fall",
		"击飞_弹": "knock_bounce",
		"击飞_倒": "knock_down",
		"击飞_起": "knock_getup_part",
		"起身": "getup",
		"开场": "intro",
		"胜利": "win",
		"失败": "lose",
		"万解": "transform"
	}
	return str(label_map.get(label_name, ""))


func create_attack_debug_layer() -> void:
	attack_debug_layer = Control.new()
	attack_debug_layer.name = "OriginalAttackBoxDebug"
	attack_debug_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	attack_debug_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	attack_debug_layer.z_index = 80
	add_child(attack_debug_layer)

	attack_debug_box = ColorRect.new()
	attack_debug_box.name = "AttackBox"
	attack_debug_box.color = Color(1.0, 0.0, 0.0, 0.28)
	attack_debug_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	attack_debug_box.visible = false
	attack_debug_layer.add_child(attack_debug_box)

	attack_debug_label = Label.new()
	attack_debug_label.name = "AttackBoxLabel"
	attack_debug_label.add_theme_font_size_override("font_size", 14)
	attack_debug_label.add_theme_color_override("font_color", Color(1, 0.1, 0.1, 1))
	attack_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	attack_debug_label.visible = false
	attack_debug_layer.add_child(attack_debug_label)

	target_hurt_debug_box = ColorRect.new()
	target_hurt_debug_box.name = "TargetHurtBox"
	target_hurt_debug_box.color = Color(0.0, 1.0, 0.2, 0.22)
	target_hurt_debug_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_hurt_debug_box.visible = false
	attack_debug_layer.add_child(target_hurt_debug_box)

	target_hurt_debug_label = Label.new()
	target_hurt_debug_label.name = "TargetHurtBoxLabel"
	target_hurt_debug_label.add_theme_font_size_override("font_size", 14)
	target_hurt_debug_label.add_theme_color_override("font_color", Color(0.2, 1, 0.2, 1))
	target_hurt_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_hurt_debug_label.visible = false
	attack_debug_layer.add_child(target_hurt_debug_label)

	p2_attack_debug_box = ColorRect.new()
	p2_attack_debug_box.name = "P2AttackBox"
	p2_attack_debug_box.color = Color(1.0, 0.55, 0.0, 0.30)
	p2_attack_debug_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p2_attack_debug_box.visible = false
	attack_debug_layer.add_child(p2_attack_debug_box)

	p2_attack_debug_label = Label.new()
	p2_attack_debug_label.name = "P2AttackBoxLabel"
	p2_attack_debug_label.add_theme_font_size_override("font_size", 14)
	p2_attack_debug_label.add_theme_color_override("font_color", Color(1.0, 0.65, 0.05, 1))
	p2_attack_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p2_attack_debug_label.visible = false
	attack_debug_layer.add_child(p2_attack_debug_label)

	p1_hurt_debug_box = ColorRect.new()
	p1_hurt_debug_box.name = "P1HurtBox"
	p1_hurt_debug_box.color = Color(0.0, 0.7, 1.0, 0.22)
	p1_hurt_debug_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p1_hurt_debug_box.visible = false
	attack_debug_layer.add_child(p1_hurt_debug_box)

	p1_hurt_debug_label = Label.new()
	p1_hurt_debug_label.name = "P1HurtBoxLabel"
	p1_hurt_debug_label.add_theme_font_size_override("font_size", 14)
	p1_hurt_debug_label.add_theme_color_override("font_color", Color(0.25, 0.85, 1, 1))
	p1_hurt_debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p1_hurt_debug_label.visible = false
	attack_debug_layer.add_child(p1_hurt_debug_label)


func clear_original_attack_box() -> void:
	active_original_hitbox = ""
	current_attack_world_rect = Rect2()
	current_attack_label = ""
	current_hit_vo_id = ""
	active_attacker_has_hit = false
	active_attack_key = ""
	if attack_debug_box != null:
		attack_debug_box.visible = false
	if attack_debug_label != null:
		attack_debug_label.visible = false


func make_directed_rect(base_pos: Vector2, local_rect: Rect2, direct: int) -> Rect2:
	# 对应原版 FighterAttacker.getCurrentRect():
	# newRect.x = rect.x * direct + _x; if direct < 0: newRect.x -= rect.width; newRect.y = rect.y + _y
	var result := Rect2()
	if direct >= 0:
		result.position.x = base_pos.x + local_rect.position.x
	else:
		result.position.x = base_pos.x - local_rect.position.x - local_rect.size.x
	result.position.y = base_pos.y + local_rect.position.y
	result.size = local_rect.size
	return result


func draw_original_attack_box(rect: Rect2, label_text: String) -> void:
	if not attack_debug_enabled:
		return
	if attack_debug_box == null:
		return

	attack_debug_box.visible = true
	attack_debug_box.position = rect.position
	attack_debug_box.size = rect.size

	if attack_debug_label != null:
		attack_debug_label.visible = true
		attack_debug_label.text = label_text + "  " + str(rect)
		attack_debug_label.position = rect.position + Vector2(0, -20)


func set_current_attack_box(rect: Rect2, label_text: String, hit_vo_id: String, attack_key: String = "") -> void:
	var key: String = attack_key
	if key == "":
		key = label_text + ":" + hit_vo_id

	# 原版同一个攻击动作中不同显示对象名会映射到不同 HitVO。
	# 这里按 attack_key 重置命中标记，避免 k5 命中后 k52 或 bs1 命中后 bs 永远打不出来。
	if key != active_attack_key:
		active_attack_key = key
		active_attacker_has_hit = false

	current_attack_world_rect = rect
	current_attack_label = label_text
	current_hit_vo_id = hit_vo_id
	draw_original_attack_box(rect, label_text + " -> HitVO:" + hit_vo_id)


func hide_current_attack_box_for_empty_frame() -> void:
	current_attack_world_rect = Rect2()
	current_attack_label = ""
	current_hit_vo_id = ""
	if attack_debug_box != null:
		attack_debug_box.visible = false
	if attack_debug_label != null:
		attack_debug_label.visible = false


func clear_target_hurt_box() -> void:
	if target_hurt_debug_box != null:
		target_hurt_debug_box.visible = false
	if target_hurt_debug_label != null:
		target_hurt_debug_label.visible = false


func clear_p2_attack_box() -> void:
	if p2_attack_debug_box != null:
		p2_attack_debug_box.visible = false
	if p2_attack_debug_label != null:
		p2_attack_debug_label.visible = false
	p2_test_attack_key = ""
	p2_test_attack_has_hit = false


func clear_p1_hurt_box() -> void:
	if p1_hurt_debug_box != null:
		p1_hurt_debug_box.visible = false
	if p1_hurt_debug_label != null:
		p1_hurt_debug_label.visible = false


func update_target_hurt_box() -> void:
	if not attack_debug_enabled:
		clear_target_hurt_box()
		return
	if target_hurt_debug_box == null:
		return
	if p2 == null:
		clear_target_hurt_box()
		return

	var rect := get_target_hurt_rect()
	if not rect.has_area():
		clear_target_hurt_box()
		return
	target_hurt_debug_box.visible = true
	target_hurt_debug_box.position = rect.position
	target_hurt_debug_box.size = rect.size

	if target_hurt_debug_label != null:
		target_hurt_debug_label.visible = true
		target_hurt_debug_label.text = "p2 / bdmn  " + str(rect)
		target_hurt_debug_label.position = rect.position + Vector2(0, -20)


func update_p1_hurt_box() -> void:
	if not attack_debug_enabled:
		clear_p1_hurt_box()
		return
	if p1_hurt_debug_box == null:
		return
	if p1 == null:
		clear_p1_hurt_box()
		return

	var rect: Rect2 = get_p1_hurt_rect()
	if not rect.has_area():
		clear_p1_hurt_box()
		return
	p1_hurt_debug_box.visible = true
	p1_hurt_debug_box.position = rect.position
	p1_hurt_debug_box.size = rect.size

	if p1_hurt_debug_label != null:
		p1_hurt_debug_label.visible = true
		p1_hurt_debug_label.text = "p1 / bdmn  " + str(rect)
		p1_hurt_debug_label.position = rect.position + Vector2(0, -20)



func get_character_attacker_manifest_for_fighter(fighter: Variant) -> Dictionary:
	if fighter == null:
		return {}
	var id: String = get_fighter_character_id(fighter, "aizen")
	if not character_attacker_manifests.has(id):
		load_character_attacker_manifest(id)
	return character_attacker_manifests.get(id, {}) as Dictionary


func get_character_attacker_data(fighter: Variant, attacker_name: String) -> Dictionary:
	var manifest: Dictionary = get_character_attacker_manifest_for_fighter(fighter)
	var attackers: Dictionary = manifest.get("attackers", {}) as Dictionary
	return attackers.get(attacker_name, {}) as Dictionary


func get_character_attacker_hit_window(fighter: Variant, attacker_name: String, frame: int, direction: int = 0) -> Dictionary:
	var data: Dictionary = get_character_attacker_data(fighter, attacker_name)
	if data.is_empty():
		return {}
	if data.has("flash_hits"):
		var measured: Dictionary = data.flash_hits
		if (direction < 0 or (direction == 0 and fighter.facing < 0)) and data.get("flash_hits_left",{}).has(str(frame)):
			measured = data.flash_hits_left
		var h: Array = measured.get(str(frame), [])
		if h.is_empty():
			return {}
		return {"rect":Rect2(h[1],h[2],h[3],h[4]), "hit":h[0],"label":attacker_name+" / "+str(h[0]),"key":attacker_name+":"+str(h[0])}
	var child_hits: Array = data.get("child_hits", []) as Array
	for item_v in child_hits:
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_v as Dictionary
		var frame_start: int = int(item.get("frame_start", -99999))
		var frame_end: int = int(item.get("frame_end", -99999))
		if frame < frame_start or frame > frame_end:
			continue
		var r: Array = item.get("rect", []) as Array
		if r.size() < 4:
			continue
		var rect := Rect2(Vector2(float(r[0]), float(r[1])), Vector2(float(r[2]), float(r[3])))
		var hit_id: String = str(item.get("hit", ""))
		var label_text: String = str(item.get("label", attacker_name + " / " + hit_id))
		var tick: int = int(floor(float(frame - frame_start) / ORIGINAL_REHIT_GAP_FRAMES))
		var key: String = str(item.get("key", attacker_name + ":" + hit_id)) + ":" + str(tick)
		return {"rect": rect, "label": label_text, "hit": hit_id, "key": key}
	return {}


func start_character_attacker_for_fighter(fighter: Variant, attacker_name: String, is_p2_actor: bool) -> bool:
	var data := get_character_attacker_data(fighter, attacker_name)
	if data.is_empty():
		return false
	var matrix: Dictionary = data.instance_matrix
	var facing: int = fighter.facing
	var registration: Array = fighter.manifest.get("clip_offset",[-0.65,-23.7 if fighter.character_id == "aizen" else -23.9])
	var origin: Vector2 = fighter.position + Vector2(float(matrix.tx) * facing + float(registration[0]), float(matrix.ty) + float(registration[1]))
	var target = p1 if is_p2_actor else p2
	if attacker_name == "sbsmc":
		origin.x = target.position.x
	elif attacker_name == "bsmc":
		origin = target.position + Vector2(0,-25)
	var summon := SummonedAttacker.new()
	summon.target = target
	summon.z_index = 20
	game_layer.add_child(summon)
	summon.spawn(p2_effect if is_p2_actor else p1_effect, fighter, attacker_name, origin, facing, GROUND_Y, ORIGINAL_FIGHTER_FOOT_OFFSET_Y)
	summons.append(summon)
	summon.check_contact.connect(check_summon_contact.bind(summon, is_p2_actor))
	summon.swing.connect(func(sound_id: String):
		play_original_timeline_asset_sound(sound_id, attacker_name, summon.frame_index))
	return true


func update_summons(delta: float) -> void:
	var i := 0
	var removed_previous := false
	while i < summons.size():
		var summon := summons[i]
		summon.advance(delta,removed_previous)
		removed_previous = not summon.playing
		if not summon.playing:
			summons.remove_at(i)
			summon.queue_free()
		else:
			i += 1

func resolve_frame_contacts(delta: float) -> void:
	if not contacts_pending or battle_paused or ko_finished:
		return
	if original_bisha_stage_mode_active:
		# Starting a cut-in inside a fighter's animation does not cancel the
		# rest of the original live sprite pass. Existing bullets still step once.
		if cinematic_begin_tick == Engine.get_process_frames():
			update_original_projectiles(delta * get_original_slow_time_scale())
		return
	if fight_input_lock_timer <= 0:
		resolve_original_cross_collision()
		for fighter in [p1,p2]:
			if fighter != null and fighter.has_method("sync_flash_display"):
				fighter.sync_flash_display()
	update_original_attack_box()
	update_target_hurt_box()
	update_p1_hurt_box()
	update_pending_hit_target_check()
	update_p2_pending_hit_target_check()
	check_active_hit_target()
	update_p2_test_attack_box()
	update_summons(delta * get_original_slow_time_scale())
	update_original_projectiles(delta * get_original_slow_time_scale())
	# Original game renders both fighters, then assistants, then checks their hits.
	for i in assists.size():
		assists[i].step(delta * get_original_slow_time_scale(),false,p1 if i==0 else p2,p2 if i==0 else p1,self,i==1)


func check_summon_contact(summon: SummonedAttacker, is_p2_actor: bool) -> void:
	if not summon.original_attacking: return
	# GameMainLogicCtrler.checkHit runs on the 30 Hz animation pass only.
	# Attackers are inserted on that pass, so their even ticks retain its phase.
	if summon.spawn_tick != Engine.get_process_frames() and summon.ticks % 2 != 0:
		return
	var hit := get_character_attacker_hit_window(summon.fighter, summon.current_effect, summon.frame_index,summon.facing)
	if hit.is_empty():
		return
	var rect := make_directed_rect(summon.position, hit.rect, summon.facing)
	var body := get_p1_hurt_rect() if is_p2_actor else get_target_hurt_rect()
	if not body.has_area() or not rect.intersects(body):
		return
	var target = p1 if is_p2_actor else p2
	var hit_vo := get_hit_vo_for_attacker(summon.fighter, hit.hit)
	var result: Dictionary = target.apply_original_hit(hit_vo, summon.facing, summon.position.x)
	if result.get("result", "") in ["", "dead", "ignored"]:
		return
	if result.get("result") == "knock_fly":
		target.force_original_hurttype1_knock_fly_if_needed(hit_vo, summon.facing)
	summon.last_hit_key = hit.key
	if is_p2_actor:
		p2_last_hit_vo_id = hit.hit
		p2_last_hit_action = summon.action
	else:
		p1_last_hit_vo_id = hit.hit
		p1_last_hit_action = summon.action
	settle_combat_hit(summon.fighter, target, hit_vo, result, body.intersection(rect), is_p2_actor, "attacker", summon.facing)


func update_main_attack_box() -> bool:
	if p1 == null:
		return false

	var data: Dictionary = p1.get_main_hit_window(get_node_current_action_safe(p1), get_node_frame_index_safe(p1))
	if data.is_empty():
		return false

	var local_rect: Rect2 = data.get("rect", Rect2())
	var label_text: String = str(data.get("label", ""))
	var hit_vo_id: String = str(data.get("hit", ""))
	var attack_key: String = str(data.get("key", ""))
	var world_rect: Rect2 = make_directed_rect(get_node_ground_pos(p1, P1_START_POS), local_rect, get_node_facing(p1))
	active_original_hitbox = "main_attack"
	set_current_attack_box(world_rect, label_text, hit_vo_id, attack_key)
	return true


func get_character_checker_rect_for_fighter(fighter: Variant, checker: String) -> Rect2:
	var action: Dictionary = fighter.manifest.actions.get(fighter.current_action, {})
	for span: Array in action.get("checker_frames", []):
		if checker == span[2] and fighter.frame_index >= int(span[0]) and fighter.frame_index < int(span[1]):
			return make_directed_rect(fighter.position, fighter.fighter_clip_rect(Rect2(span[3],span[4],span[5],span[6])), fighter.facing)
	return Rect2()


func update_pending_hit_target_check() -> void:
	if not pending_hit_target_enabled:
		return
	if p1 == null or p2 == null:
		return

	# setHitTarget 只在对应原动作持续期间生效。
	if p1.current_action != pending_hit_target_source_action:
		pending_hit_target_enabled = false
		pending_hit_target_checker = ""
		pending_hit_target_action = ""
		return

	var checker_rect: Rect2 = get_character_checker_rect_for_fighter(p1, pending_hit_target_checker)
	if checker_rect.size == Vector2.ZERO:
		return

	if attack_debug_enabled:
		draw_original_attack_box(checker_rect, "CHECK " + pending_hit_target_checker + " -> " + pending_hit_target_action)

	var hurt_rect: Rect2 = get_target_hurt_rect()
	if not hurt_rect.has_area() or not checker_rect.intersects(hurt_rect):
		return

	print("原版 setHitTarget 命中：", pending_hit_target_checker, " -> ", pending_hit_target_action)
	pending_hit_target_enabled = false
	pending_hit_target_checker = ""
	var next_action: String = pending_hit_target_action
	pending_hit_target_action = ""
	# FighterMcCtrler.renderHitTarget calls doAction, which clears velocity.
	p1.velocity_x = 0.0
	p1.velocity_y = 0.0
	node_play_action_safe(p1, next_action)


func update_original_attack_box() -> void:
	if update_main_attack_box():
		return

	if active_original_hitbox == "":
		hide_current_attack_box_for_empty_frame()
		return

	if active_original_hitbox == "main_attack":
		clear_original_attack_box()
		return

	if p1_effect == null or not p1_effect.playing:
		clear_original_attack_box()
		return

	if active_original_hitbox == "bsmc":
		if p1_effect.current_effect != "bsmc":
			clear_original_attack_box()
			return

		# mc_021：第 2-48 帧是 bs1atm，第 49-52 帧是 bsatm；其他帧没有攻击面。
		# Godot frame_index 从 0 开始，这里直接按导出的 MovieClip 帧号范围做调试。
		var local_rect: Rect2
		var label_text := ""
		var hit_vo_id := ""

		var attack_key := ""
		if p1_effect.frame_index >= 2 and p1_effect.frame_index <= 48:
			local_rect = BS1ATM_RECT
			label_text = "bsmc / bs1atm"
			hit_vo_id = "bs1"
			# 原版 FighterAttacker.getCurrentHits 每帧返回 bs1atm；目标被打间隔为 4 帧。
			# 旧版只允许 bsmc:bs1 命中一次，导致 I 必杀总伤害明显偏低。
			var bs1_tick: int = int(floor(float(p1_effect.frame_index - 2) / ORIGINAL_REHIT_GAP_FRAMES))
			attack_key = "bsmc:bs1:" + str(bs1_tick)
		elif p1_effect.frame_index >= 49 and p1_effect.frame_index <= 52:
			local_rect = BSATM_RECT
			label_text = "bsmc / bsatm"
			hit_vo_id = "bs"
			attack_key = "bsmc:bs"
		else:
			hide_current_attack_box_for_empty_frame()
			return

		var attacker_origin: Vector2 = active_attacker_original_origin
		var world_rect := make_directed_rect(attacker_origin, local_rect, active_attacker_facing)
		set_current_attack_box(world_rect, label_text, hit_vo_id, attack_key)
		return

	if active_original_hitbox == "zh3mc":
		if p1_effect.current_effect != "zh3mc":
			clear_original_attack_box()
			return

		# mc_015 内部 zh3atm：根据 main timeline zh3mc Matrix(tx=28.15, ty=-3466.3)
		# 与内部 mc_024 Matrix 推导出的世界局部矩形。它非常高，这是原版 AI/攻击面，不等于视觉贴图大小。
		var world_rect := make_directed_rect(active_attacker_original_origin, ZH3ATM_RECT, active_attacker_facing)
		set_current_attack_box(world_rect, "zh3mc / zh3atm", "zh3", "zh3mc:zh3")
		return


func get_fighter_hp(node) -> float:
	if node != null:
		var v: Variant = node.get("hp")
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			return float(v)
	return 1000.0


func get_fighter_hp_max(node) -> float:
	if node != null:
		var v: Variant = node.get("hp_max")
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			return float(v)
	return 1000.0


func update_hp_ui() -> void:
	var p1_hp: float = get_fighter_hp(p1)
	var p1_max: float = maxf(1.0, get_fighter_hp_max(p1))
	var p2_hp: float = get_fighter_hp(p2)
	var p2_max: float = maxf(1.0, get_fighter_hp_max(p2))

	if p1_hp_bar != null:
		var p1_ratio: float = clampf(p1_hp / p1_max, 0.0, 1.0)
		p1_hp_bar.size.x = 260.0 * p1_ratio
	if p2_hp_bar != null:
		var p2_ratio: float = clampf(p2_hp / p2_max, 0.0, 1.0)
		var w: float = 260.0 * p2_ratio
		p2_hp_bar.size.x = w
		p2_hp_bar.position.x = 780.0 - w

	if p1_hp_label != null:
		p1_hp_label.text = "P1 HP " + str(int(p1_hp)) + " / " + str(int(p1_max))
	if p2_hp_label != null:
		p2_hp_label.text = "P2 HP " + str(int(p2_hp)) + " / " + str(int(p2_max))


func get_node_facing(node) -> int:
	# Step122：基于当前上传项目的完整安全兜底。
	# 如果角色 manifest 缺失，p1/p2 会退回 Label；Label 没有 facing/current_action/frame_index。
	if node != null:
		if node is Node2D:
			var v: Variant = (node as Node2D).get("facing")
			if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
				return 1 if int(v) >= 0 else -1
		if node == p1:
			return 1
		if node == p2:
			return -1

	if p1 != null and p1 is Node2D:
		var p1_v: Variant = (p1 as Node2D).get("facing")
		if typeof(p1_v) == TYPE_INT or typeof(p1_v) == TYPE_FLOAT:
			return -1 if int(p1_v) >= 0 else 1

	return -1


func as_bool(value: Variant) -> bool:
	# Godot 4.6 stable mono 环境不接受 bool(value) 构造写法。
	# 这里统一做安全布尔转换，避免 Nonexistent 'bool' constructor。
	if typeof(value) == TYPE_BOOL:
		return value
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value) != 0.0
	if typeof(value) == TYPE_STRING:
		var s: String = str(value).strip_edges().to_lower()
		return s == "true" or s == "1" or s == "yes" or s == "on"
	return value != null


func get_node_current_action_safe(node, fallback: String = "") -> String:
	if node != null and is_instance_valid(node) and node is Object:
		var v: Variant = (node as Object).get("current_action")
		if typeof(v) == TYPE_STRING:
			return str(v)
	return fallback


func get_node_frame_index_safe(node, fallback: int = 0) -> int:
	if node != null and is_instance_valid(node) and node is Object:
		var v: Variant = (node as Object).get("frame_index")
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			return int(v)
	return fallback


func get_node_in_air_safe(node) -> bool:
	if node != null and is_instance_valid(node) and node is Object:
		var v: Variant = (node as Object).get("in_air")
		return as_bool(v)
	return false


func can_original_defense_action(actor: Variant) -> bool:
	return actor is ManifestFighter and actor.current_action == "defend" and not actor.original_defense_hitting and not actor.in_hitstun


func node_can_ground_action_safe(node) -> bool:
	return node != null and is_instance_valid(node) and node.has_method("can_ground_action") and as_bool(node.call("can_ground_action"))


func node_play_action_safe(node, action_name: String) -> void:
	if node != null and is_instance_valid(node) and node.has_method("play_action"):
		if node.character_id in ["naruto_onetail","naruto_fourtail","sasuke_juin"] and action_name not in ["idle","walk","defend","land"]:
			node.prepare_original_air_action()
		node.call("play_action", action_name)


func node_set_facing_safe(node, new_facing: int) -> void:
	if node != null and is_instance_valid(node) and node.has_method("set_facing"):
		node.call("set_facing", new_facing)


func get_node_ground_pos(node, fallback_pos: Vector2) -> Vector2:
	if node != null:
		if node is Node2D:
			return (node as Node2D).position
		if node is Control and (node as Control).has_meta("ground_pos"):
			return (node as Control).get_meta("ground_pos")
	return fallback_pos


func get_p1_hurt_rect() -> Rect2:
	return get_original_fighter_body_rect(p1)


func get_target_hurt_rect() -> Rect2:
	return get_original_fighter_body_rect(p2)


func draw_p2_attack_box(rect: Rect2, label_text: String) -> void:
	if not attack_debug_enabled:
		return
	if p2_attack_debug_box == null:
		return

	p2_attack_debug_box.visible = true
	p2_attack_debug_box.position = rect.position
	p2_attack_debug_box.size = rect.size

	if p2_attack_debug_label != null:
		p2_attack_debug_label.visible = true
		p2_attack_debug_label.text = label_text + "  " + str(rect)
		p2_attack_debug_label.position = rect.position + Vector2(0, -20)


func update_p2_pending_hit_target_check() -> void:
	if not p2_pending_hit_target_enabled:
		return
	if p1 == null or p2 == null:
		return

	if p2.current_action != p2_pending_hit_target_source_action:
		p2_pending_hit_target_enabled = false
		p2_pending_hit_target_checker = ""
		p2_pending_hit_target_action = ""
		return

	var checker_rect: Rect2 = get_character_checker_rect_for_fighter(p2, p2_pending_hit_target_checker)
	if checker_rect.size == Vector2.ZERO:
		return
	if attack_debug_enabled:
		draw_p2_attack_box(checker_rect, "P2 CHECK " + p2_pending_hit_target_checker + " -> " + p2_pending_hit_target_action)

	var hurt_rect: Rect2 = get_p1_hurt_rect()
	if not hurt_rect.has_area() or not checker_rect.intersects(hurt_rect):
		return

	print("原版 P2 setHitTarget 命中：", p2_pending_hit_target_checker, " -> ", p2_pending_hit_target_action)
	p2_pending_hit_target_enabled = false
	p2_pending_hit_target_checker = ""
	var next_action: String = p2_pending_hit_target_action
	p2_pending_hit_target_action = ""
	# FighterMcCtrler.renderHitTarget calls doAction, which clears velocity.
	p2.velocity_x = 0.0
	p2.velocity_y = 0.0
	node_play_action_safe(p2, next_action)


func set_p2_current_attack_key(key: String) -> void:
	if key != p2_test_attack_key:
		p2_test_attack_key = key
		p2_test_attack_has_hit = false


func update_p2_test_attack_box() -> void:
	# Step60：从原来“P2 debug atk1”升级为正式 P2 攻击检测。
	if p2 == null or p1 == null or not p2.has_method("play_action"):
		clear_p2_attack_box()
		return

	var action_name: String = str(p2.get("current_action"))
	var frame: int = int(p2.get("frame_index"))
	var data: Dictionary = p2.get_main_hit_window(action_name, frame)
	var attack_rect: Rect2 = Rect2()
	var label_text: String = ""
	var hit_vo_id: String = ""
	var attack_key: String = ""

	if not data.is_empty():
		var local_rect: Rect2 = data.get("rect", Rect2())
		label_text = "P2 " + str(data.get("label", ""))
		hit_vo_id = str(data.get("hit", ""))
		attack_key = "p2:" + str(data.get("key", label_text + ":" + hit_vo_id))
		attack_rect = make_directed_rect(get_node_ground_pos(p2, P2_START_POS), local_rect, get_node_facing(p2))
		p2_active_original_hitbox = "main_attack"
	elif p2_active_original_hitbox == "bsmc" and p2_effect != null and p2_effect.playing and p2_effect.current_effect == "bsmc":
		if p2_effect.frame_index >= 2 and p2_effect.frame_index <= 48:
			var bs1_tick: int = int(floor(float(p2_effect.frame_index - 2) / ORIGINAL_REHIT_GAP_FRAMES))
			attack_rect = make_directed_rect(p2_active_attacker_original_origin, BS1ATM_RECT, p2_active_attacker_facing)
			label_text = "P2 bsmc / bs1atm"
			hit_vo_id = "bs1"
			attack_key = "p2:bsmc:bs1:" + str(bs1_tick)
		elif p2_effect.frame_index >= 49 and p2_effect.frame_index <= 52:
			attack_rect = make_directed_rect(p2_active_attacker_original_origin, BSATM_RECT, p2_active_attacker_facing)
			label_text = "P2 bsmc / bsatm"
			hit_vo_id = "bs"
			attack_key = "p2:bsmc:bs"
		else:
			return
	elif p2_active_original_hitbox == "zh3mc" and p2_effect != null and p2_effect.playing and p2_effect.current_effect == "zh3mc":
		attack_rect = make_directed_rect(p2_active_attacker_original_origin, ZH3ATM_RECT, p2_active_attacker_facing)
		label_text = "P2 zh3mc / zh3atm"
		hit_vo_id = "zh3"
		attack_key = "p2:zh3mc:zh3"

	else:
		if p2_active_original_hitbox == "main_attack":
			p2_active_original_hitbox = ""
		clear_p2_attack_box()
		return

	if attack_rect.size == Vector2.ZERO or hit_vo_id == "":
		return

	set_p2_current_attack_key(attack_key)
	draw_p2_attack_box(attack_rect, label_text + " -> HitVO:" + hit_vo_id)
	if not p1.is_allow_be_hit or (p2_active_original_hitbox != "main_attack" and p2_test_attack_has_hit):
		return

	var p1_hurt_rect: Rect2 = get_p1_hurt_rect()
	if not p1_hurt_rect.has_area() or not attack_rect.intersects(p1_hurt_rect):
		return

	var p2_hit_intersection: Rect2 = attack_rect.intersection(p1_hurt_rect)
	if p2_hit_intersection.size == Vector2.ZERO:
		p2_hit_intersection = attack_rect

	var hit_vo: Dictionary = get_hit_vo_for_attacker(p2, hit_vo_id)
	if p1 == null or not p1.has_method("apply_original_hit"):
		return
	var detached: bool = p2_active_original_hitbox in ["bsmc", "zh3mc"]
	var source_x: float = p2_active_attacker_original_origin.x if detached else p2.position.x
	var direction: int = p2_active_attacker_facing if detached else get_node_facing(p2)
	if p2_active_original_hitbox == "main_attack" and not original_contact_tick(p2): return
	var hit_result: Dictionary = p1.apply_original_hit(hit_vo, direction, source_x)
	if hit_result.get("result", "") in ["", "dead", "ignored"]:
		return
	if str(hit_result.get("result", "")) == "knock_fly" and p1 != null and p1.has_method("force_original_hurttype1_knock_fly_if_needed"):
		p1.call("force_original_hurttype1_knock_fly_if_needed", hit_vo, direction)
	p2_last_hit_vo_id = hit_vo_id
	p2_last_hit_action = action_name
	p2_test_attack_has_hit = true
	if str(hit_result.get("result", "")) == "catch":
		caught_targets[p2] = p1
		if p1 != null and p1.has_method("set_original_caught_by_throw"):
			p1.set_original_caught_by_throw(true)
	var source: String = p2_active_original_hitbox if p2_active_original_hitbox != "" else "main_attack"
	settle_combat_hit(p2, p1, hit_vo, hit_result, p2_hit_intersection, true, source, direction)


func check_active_hit_target() -> void:
	if active_original_hitbox == "main_attack" and not original_contact_tick(p1): return
	if active_original_hitbox == "":
		return
	if active_original_hitbox != "main_attack" and active_attacker_has_hit:
		return
	if current_attack_world_rect.size == Vector2.ZERO:
		return
	if p2 == null or not p2.is_allow_be_hit:
		return

	var hurt_rect := get_target_hurt_rect()
	if not hurt_rect.has_area() or not current_attack_world_rect.intersects(hurt_rect):
		return

	# 原版 GameMainLogicCtrler.getHitObj():
	# hitRect = hitArea.intersection(body)，然后 FighterMcCtrler.doHurt(hitVO, hitRect) -> EffectCtrl.doHitEffect(hitVO, hitRect)。
	# Step53 之前传的是完整 current_attack_world_rect；S+I 的 cbs2/cbs 巨大攻击面中心几乎在 P1 原点，
	# 因此命中特效会错误地出现在 P1 位置。这里改为原版交集 hitRect。
	var p1_hit_intersection: Rect2 = current_attack_world_rect.intersection(hurt_rect)
	if p1_hit_intersection.size == Vector2.ZERO:
		p1_hit_intersection = current_attack_world_rect

	var hit_vo: Dictionary = get_hit_vo_for_attacker(p1, current_hit_vo_id)
	print("HIT: ", current_attack_label, " -> p2 bdmn; HitVO=", current_hit_vo_id,
		" data=", hit_vo, " attack=", current_attack_world_rect, " hurt=", hurt_rect, " hitRect=", p1_hit_intersection)

	# 对应原版流程：body 可被打时才返回碰撞；如果 target 仍在 beHitGap 内，本帧应等同 body=null，
	# 不锁死 active_attacker_has_hit，让持续攻击面下一帧继续检测。
	if p2 == null or not p2.has_method("apply_original_hit"):
		return
	var detached: bool = active_original_hitbox in ["bsmc", "zh3mc"]
	var source_x: float = active_attacker_original_origin.x if detached else p1.position.x
	var direction: int = active_attacker_facing if detached else get_node_facing(p1)
	var hit_result: Dictionary = p2.apply_original_hit(hit_vo, direction, source_x)
	if hit_result.get("result", "") in ["", "dead", "ignored"]:
		return
	if str(hit_result.get("result", "")) == "knock_fly" and p2 != null and p2.has_method("force_original_hurttype1_knock_fly_if_needed"):
		p2.call("force_original_hurttype1_knock_fly_if_needed", hit_vo, direction)
	p1_last_hit_vo_id = current_hit_vo_id
	p1_last_hit_action = str(p1.get("current_action")) if p1 != null else ""
	active_attacker_has_hit = true
	if str(hit_result.get("result", "")) == "catch":
		caught_targets[p1] = p2
		if p2 != null and p2.has_method("set_original_caught_by_throw"):
			p2.set_original_caught_by_throw(true)
	var source: String = active_original_hitbox if active_original_hitbox != "" else "main_attack"
	settle_combat_hit(p1, p2, hit_vo, hit_result, p1_hit_intersection, false, source, direction)


func get_node_float_property(node, property_name: String, fallback: float) -> float:
	if node != null:
		var v: Variant = node.get(property_name)
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			return float(v)
	return fallback


func set_node_float_property(node, property_name: String, value: float) -> void:
	if node != null and (node.has_method("add_qi") or node.has_method("use_qi")):
		node.set(property_name, value)


func try_use_p1_qi(cost: float, label_text: String) -> bool:
	if p1 == null:
		return true
	# Step51：原版 qi 是 Number，UI 层会显示整数层数。Godot 侧多段命中/补气是 float，
	# 在 299.999 这类边界值时不应导致 S+I 超必杀看起来“完全没触发”。
	# 这里按原版容错：只要当前 qi 在 cost 的 0.01 范围内，就视为足够。
	var current_qi: float = get_node_float_property(p1, "qi", 0.0)
	if current_qi + 0.01 >= cost:
		set_node_float_property(p1, "qi", maxf(0.0, current_qi - cost))
		print("原版必杀气消耗：", label_text, " cost=", cost, " qi=", get_node_float_property(p1, "qi", 0.0))
		return true
	if p1.has_method("use_qi") and p1.call("use_qi", cost):
		print("原版必杀气消耗：", label_text, " cost=", cost, " qi=", get_node_float_property(p1, "qi", 0.0))
		return true
	print("气不足，不能释放 ", label_text, "；需要 ", cost, "，当前 qi=", get_node_float_property(p1, "qi", 0.0), "。按 P 可临时充满气用于测试。")
	return false


func try_use_p1_energy(cost: float, allow_overflow: bool, label_text: String) -> bool:
	if p1 == null or not p1.has_method("has_energy") or not p1.has_method("use_energy"):
		return true
	if as_bool(p1.call("has_energy", cost, allow_overflow)):
		p1.call("use_energy", cost)
		print("原版体力消耗：", label_text, " cost=", cost, " energy=", get_node_float_property(p1, "energy", 0.0))
		return true
	print("体力不足，不能执行 ", label_text, "；需要 ", cost, "，当前 energy=", get_node_float_property(p1, "energy", 0.0))
	return false


func try_use_p2_qi(cost: float, label_text: String) -> bool:
	if p2 == null:
		return true
	var current_qi: float = get_node_float_property(p2, "qi", 0.0)
	if current_qi + 0.01 >= cost:
		set_node_float_property(p2, "qi", maxf(0.0, current_qi - cost))
		print("原版必杀气消耗：", label_text, " cost=", cost, " qi=", get_node_float_property(p2, "qi", 0.0))
		return true
	if p2.has_method("use_qi") and p2.call("use_qi", cost):
		print("原版必杀气消耗：", label_text, " cost=", cost, " qi=", get_node_float_property(p2, "qi", 0.0))
		return true
	print("P2 气不足，不能释放 ", label_text, "；需要 ", cost, "，当前 qi=", get_node_float_property(p2, "qi", 0.0), "。按 P 可临时充满气用于测试。")
	return false


func try_use_p2_energy(cost: float, allow_overflow: bool, label_text: String) -> bool:
	if p2 == null or not p2.has_method("has_energy") or not p2.has_method("use_energy"):
		return true
	if as_bool(p2.call("has_energy", cost, allow_overflow)):
		p2.call("use_energy", cost)
		print("原版体力消耗：", label_text, " cost=", cost, " energy=", get_node_float_property(p2, "energy", 0.0))
		return true
	print("P2 体力不足，不能执行 ", label_text, "；需要 ", cost, "，当前 energy=", get_node_float_property(p2, "energy", 0.0))
	return false


func debug_fill_qi_energy() -> void:
	if not ORIGINAL_DEV_KEYS_ENABLED:
		return
	if p1 != null:
		set_node_float_property(p1, "qi", 300.0)
		set_node_float_property(p1, "energy", 100.0)
	if p2 != null:
		set_node_float_property(p2, "qi", 300.0)
		set_node_float_property(p2, "energy", 100.0)


func is_bisha_hitvo(hit_vo: Dictionary) -> bool:
	var hit_id: String = str(hit_vo.get("id", ""))
	return hit_id.contains("bs")


func play_original_hit_sound_only(hit_vo: Dictionary) -> void:
	# 对照原版：EffectCtrl.doHitEffect -> EffectModel.getHitEffect(type) -> EffectView.start(playSound=true)。
	# 这里只播放 EffectVO.sound，不创建 Sprite2D，避免当前预渲染 common hit PNG 的 ADD/HARDLIGHT 失真变成“电视雪花”。
	var hit_type: int = int(hit_vo.get("hitType", 0))
	var sound_id: String = str(ORIGINAL_HIT_SOUND_BY_TYPE.get(hit_type, "snd_hit2"))
	if sound_id != "" and AudioManager != null and AudioManager.has_method("play_effect_sfx"):
		AudioManager.call("play_effect_sfx", sound_id)

func set_hit_stop_nodes(frozen: bool) -> void:
	for node in [p1, p2, p1_effect, p2_effect]:
		if node != null:
			node.combat_frozen = frozen


func begin_hit_stop(seconds: float) -> void:
	if ko_finished or original_round_end_actions_applied:
		return
	var ticks := floori(seconds * ORIGINAL_GAME_RENDER_FPS)
	if ticks > 1:
		hit_stop_timer = ticks / ORIGINAL_GAME_RENDER_FPS
		set_hit_stop_nodes(true)


func apply_original_effect_vo_feedback(meta: Dictionary, _hit_vo: Dictionary = {}) -> void:
	# 对照原版 EffectCtrl.doEffectVO：播放 EffectView 后统一处理 freeze / shake / shine。
	# shake.pow 在 doHitEffect / doDefenseEffect 中转换为 y 轴震动；break_def 使用显式 x 轴震动。
	var freeze_time: float = float(meta.get("freeze", 0.0))
	if freeze_time > 0.0:
		begin_hit_stop(freeze_time)

	var shake_time: float = float(meta.get("shake_time", 0.0))
	var shake_x: float = float(meta.get("shake_x", 0.0))
	var shake_y: float = float(meta.get("shake_y", 0.0))
	var shake_pow: float = float(meta.get("shake_pow", 0.0))
	if shake_pow != 0.0:
		shake_x = 0.0
		shake_y = shake_pow
	if shake_time > 0.0 and (shake_x != 0.0 or shake_y != 0.0):
		start_original_shake(shake_x, shake_y, shake_time)

	var effect_shine_alpha: float = float(meta.get("shine_alpha", 0.0))
	if effect_shine_alpha > 0.0:
		var shine_color: Color = meta.get("shine_color", Color(1, 1, 1, 1)) as Color
		flash_shine(Color(shine_color.r, shine_color.g, shine_color.b, effect_shine_alpha), maxf(0.10, freeze_time * 0.35))


func should_skip_common_hit_sprite_for_bisha(_hit_vo: Dictionary) -> bool:
	# Step81：原版 EffectCtrl.doHitEffect 对 bs/bs1/sbs/cbs2/cbs/kbs 也会正常创建 hit_* EffectView。
	# Step55 曾为了避开当前 PNG+ADD 伪影跳过 bisha common sprite；这不是一比一。
	# 现在 CommonEffectLayer 已改为 alpha 预乘 ADD shader + 同帧上限，故恢复原版：不再跳过。
	return false


func get_original_attacker_qi_gain(hit_vo: Dictionary, hit_source: String) -> float:
	var power: float = float(hit_vo.get("power", 0.0))
	if is_bisha_hitvo(hit_vo) and hit_source != "assister":
		return 0.0
	if hit_source in ["attacker", "bsmc", "zh3mc"]:
		# 原版 FighterAttacker.hit：owner.addQi(hitvo.power * QI_ADD_HIT_ATTACKER_RATE)，不走 15 点上限。
		return power * QI_ADD_HIT_ATTACKER_RATE
	if hit_source == "bullet":
		return power * QI_ADD_HIT_BULLET_RATE
	if hit_source == "assister":
		return power * QI_ADD_HIT_ASSISTER_RATE

	# 原版 FighterMain.hit：必杀命中按 QI_ADD_HIT_BISHA_RATE；普通攻击/普通技能按 QI_ADD_HIT_RATE，单次最多 15。
	var rate: float = QI_ADD_HIT_BISHA_RATE if is_bisha_hitvo(hit_vo) else QI_ADD_HIT_RATE
	return minf(QI_ADD_HIT_MAX, power * rate)


func get_original_hurt_qi_gain(hit_vo: Dictionary) -> float:
	# 原版 FighterMain.beHit：target.addQi(min(QI_ADD_HURT_MAX, hitvo.power * QI_ADD_HURT_RATE))。
	var power: float = float(hit_vo.get("power", 0.0))
	return minf(QI_ADD_HURT_MAX, power * QI_ADD_HURT_RATE)


func add_qi_on_hit(attacker, target, hit_vo: Dictionary, hit_source: String = "main_attack") -> void:
	var attacker_gain: float = get_original_attacker_qi_gain(hit_vo, hit_source)
	var target_gain: float = get_original_hurt_qi_gain(hit_vo)
	if attacker != null and attacker.has_method("add_qi") and attacker_gain > 0.0:
		attacker.call("add_qi", attacker_gain)
	if target != null and target.has_method("add_qi") and target_gain > 0.0:
		target.call("add_qi", target_gain)
	print("原版怒气累计：source=", hit_source, " hit=", str(hit_vo.get("id", "")), " attacker+=", attacker_gain, " target+=", target_gain)


func add_score_by_hit(hit_vo: Dictionary, current_hits: int) -> int:
	# 对应 GameLogic.addScoreByHitTarget 的简化复刻：基础分=power，必杀翻倍，破防/击飞加分，连击加成。
	var base_score: int = int(hit_vo.get("power", 0))
	var score: int = base_score
	if is_bisha_hitvo(hit_vo):
		score = base_score * 2
	if hit_vo.get("isBreakDef", false) == true:
		score += 200
	if int(hit_vo.get("hurtType", 0)) == 1:
		score += 200
	if current_hits < 4:
		score += current_hits * 50
	else:
		score += current_hits * 100
	return score


func play_original_hit_feedback(hit_vo: Dictionary, hit_rect: Rect2, result: String, facing: int, target_fighter = null) -> void:
	if hit_rect.size == Vector2.ZERO:
		hit_rect = Rect2(get_p2_original_effect_origin() - Vector2(20, 60), Vector2(40, 80))

	var effect_hit_rect: Rect2 = get_original_swf_effect_hit_rect(hit_rect, hit_vo)
	var hit_type: int = int(hit_vo.get("hitType", 0))

	if result == "ignored":
		return

	if result in ["defense", "break_defense"]:
		if target_fighter != null and int(target_fighter.manifest.get("defense_type", 0)) == 1:
			if hit_type == 1: hit_type = 2
			elif hit_type == 6: hit_type = 3
		# 原版 doDefenseEffect -> EffectModel.getDefenseEffect(hitType, defenseType) -> doEffectVO。
		# 这里按 EffectModel.as 的 defense_* freeze/shine/shake 完整补齐。
		if common_effects != null:
			common_effects.play_defense_effect(hit_type, effect_hit_rect, facing)
		var def_meta: Dictionary = ORIGINAL_DEFENSE_EFFECT_META.get(hit_type, ORIGINAL_DEFENSE_EFFECT_META.get(5, {})) as Dictionary
		apply_original_effect_vo_feedback(def_meta, hit_vo)
		print("原版 doDefenseEffect: hitType=", hit_type, " rect=", hit_rect, " meta=", def_meta)
		if result == "defense":
			return

	if result == "steel":
		# 原版 doSteelHitEffect 使用 steel_hit_kan / steel_hit_qdj / steel_hit_mfdj，freeze=400，shine alpha=0.2，sound=snd_hit11。
		if common_effects != null and common_effects.has_method("play_steel_hit_effect"):
			common_effects.play_steel_hit_effect(hit_vo, effect_hit_rect, facing)
		apply_original_effect_vo_feedback(ORIGINAL_STEEL_HIT_META, hit_vo)
		print("原版 doSteelHitEffect: hitType=", hit_type, " rect=", hit_rect)
		return

	if result == "catch":
		# EffectModel.initHitEffect: HitType.CATCH -> xg_catch_hit, freeze=400, sound=snd_hit_cache。
		if common_effects != null:
			common_effects.play_hit_effect(hit_vo, effect_hit_rect, facing)
		var catch_meta: Dictionary = ORIGINAL_HIT_EFFECT_META.get(11, {}) as Dictionary
		apply_original_effect_vo_feedback(catch_meta, hit_vo)
		print("原版 catch hit: hitType=", hit_type, " rect=", hit_rect)
		return

	if result == "break_defense":
		# EffectModel.break_def: XG_mfdjx + snd_mfdjx + slowDown(1.5,1500) + freeze=500 + shake{x:6,time:400}。
		if common_effects != null:
			common_effects.play_break_defense(effect_hit_rect, facing)
		apply_original_effect_vo_feedback(ORIGINAL_BREAK_DEF_META, hit_vo)
		play_original_slow_down_event("break_defense", -1, [1.5, 1500])
		print("原版 break_def: rect=", hit_rect)
		return

	if result == "counter" or result == "dead":
		return

	var suppress_bisha_common_sprite: bool = should_skip_common_hit_sprite_for_bisha(hit_vo)
	if common_effects != null and not suppress_bisha_common_sprite:
		common_effects.play_hit_effect(hit_vo, effect_hit_rect, facing)
	elif suppress_bisha_common_sprite:
		# 保留原版 EffectVO 的声音/freeze/shine/shake；仅跳过当前预渲染 common hit sprite，避免 bisha 多段叠成电视雪花。
		play_original_hit_sound_only(hit_vo)
		print("Step81 skip bisha common sprite only; keep EffectVO feedback HitVO=", str(hit_vo.get("id", "")), " rect=", hit_rect)

	var hit_meta: Dictionary = ORIGINAL_HIT_EFFECT_META.get(hit_type, {}) as Dictionary
	apply_original_effect_vo_feedback(hit_meta, hit_vo)

	if hit_type == 9:
		# EffectModel.as: ELECTRIC -> specialEffectId shock_ing + targetColorOffset [50,-75,255]。
		if target_fighter != null and target_fighter.has_method("apply_original_special_color_offset"):
			target_fighter.apply_original_special_color_offset(Vector3(50.0, -75.0, 255.0), 0.40)


func flash_shine(color: Color, duration: float) -> void:
	if shine_overlay == null:
		return
	shine_overlay.color = color
	shine_alpha = color.a
	shine_overlay.set_meta("duration", duration)


func start_original_shake(pow_x: float, pow_y: float, duration: float) -> void:
	# EffectCtrler.shake(powX,powY,time:int ms) 的 Godot 秒制入口。
	# powX/powY 为 0 时不影响该轴；已有 pow 时按原版 += abs(pow)/2 叠加。
	var time_sec: float = duration
	if time_sec <= 0.0:
		time_sec = ORIGINAL_SHAKE_DEFAULT_TIME

	if pow_x != 0.0:
		if original_shake_pow.x == 0.0:
			original_shake_direct.x = 1.0 if pow_x > 0.0 else -1.0
			original_shake_pow.x = absf(pow_x)
			original_shake_frame_x = 0
		else:
			original_shake_pow.x += absf(pow_x) / 2.0

	if pow_y != 0.0:
		if original_shake_pow.y == 0.0:
			original_shake_direct.y = 1.0 if pow_y > 0.0 else -1.0
			original_shake_pow.y = absf(pow_y)
			original_shake_frame_y = 0
		else:
			original_shake_pow.y += absf(pow_y) / 2.0

	var frame_count: float = maxf(1.0, time_sec * ORIGINAL_SHAKE_FPS)
	original_shake_lose.x = maxf(1.0, ceil(original_shake_pow.x / frame_count)) if original_shake_pow.x > 0.0 else 0.0
	original_shake_lose.y = maxf(1.0, ceil(original_shake_pow.y / frame_count)) if original_shake_pow.y > 0.0 else 0.0
	print("原版 EffectCtrler.shake: pow=(", pow_x, ",", pow_y, ") duration=", time_sec, " lose=", original_shake_lose)


func start_original_hold_shake(pow_x: float, pow_y: float) -> void:
	# EffectCtrler.startShake(sx,sy)：保持震动，不自动衰减，直到 endShake。
	original_shake_hold = Vector2(pow_x, pow_y)
	if pow_x != 0.0:
		original_shake_direct.x = 1.0 if pow_x > 0.0 else -1.0
	if pow_y != 0.0:
		original_shake_direct.y = 1.0 if pow_y > 0.0 else -1.0
	print("原版 EffectCtrler.startShake: hold=", original_shake_hold)


func end_original_hold_shake() -> void:
	# EffectCtrler.endShake()：清除 hold 并把 stage x/y 归零；临时 shake pow 不被强制清除。
	original_shake_hold = Vector2.ZERO
	original_shake_offset = Vector2.ZERO
	position = Vector2.ZERO
	print("原版 EffectCtrler.endShake")


func play_fighter_effect_shake_event(action_name: String, relative_frame: int, args: Array) -> void:
	# FighterEffectCtrler.shake(powX=0,powY=3,time=0):
	#   var pow = Math.max(powX, powY)
	#   EffectCtrler.I.shake(0, pow * 2, time * 1000)
	var pow_x: float = _raw_args_number(args, 0, 0.0)
	var pow_y: float = _raw_args_number(args, 1, 3.0)
	var time_sec: float = _raw_args_number(args, 2, 0.0)
	var pow_value: float = maxf(pow_x, pow_y)
	start_original_shake(0.0, pow_value * 2.0, time_sec)
	print("原版 fighter shake 触发 action=", action_name, " frame=", relative_frame, " args=", args, " final=(0,", pow_value * 2.0, ") time=", time_sec)


func start_fighter_effect_hold_shake_event(action_name: String, relative_frame: int, args: Array) -> void:
	# FighterEffectCtrler.startShake(powX=0,powY=3) -> EffectCtrler.startShake(powX,powY)
	var pow_x: float = _raw_args_number(args, 0, 0.0)
	var pow_y: float = _raw_args_number(args, 1, 3.0)
	start_original_hold_shake(pow_x, pow_y)
	print("原版 fighter startShake 触发 action=", action_name, " frame=", relative_frame, " args=", args)


func end_fighter_effect_hold_shake_event(action_name: String, relative_frame: int) -> void:
	end_original_hold_shake()
	print("原版 fighter endShake 触发 action=", action_name, " frame=", relative_frame)


func update_original_visual_feedback(delta: float) -> void:
	render_original_shake(delta)

	if shine_overlay != null and shine_overlay.color.a > 0.0:
		var dur: float = float(shine_overlay.get_meta("duration", 0.12))
		var lose: float = delta / maxf(0.01, dur)
		var c: Color = shine_overlay.color
		c.a = maxf(0.0, c.a - lose)
		shine_overlay.color = c


func render_original_shake(delta: float) -> void:
	# 原版 EffectCtrler.renderShakeX/Y 每帧执行；这里按 30fps 步进，避免 60fps 下衰减过快。
	original_shake_accumulator += delta
	var step: float = 1.0 / ORIGINAL_SHAKE_FPS
	var guard: int = 0
	while original_shake_accumulator >= step and guard < 4:
		original_shake_accumulator -= step
		render_original_shake_x_step()
		render_original_shake_y_step()
		guard += 1

	position = original_shake_offset


func render_original_shake_x_step() -> void:
	var shake_x: float = original_shake_hold.x + original_shake_pow.x
	if shake_x > 0.0:
		original_shake_offset.x = shake_x * original_shake_direct.x

		if original_shake_pow.x > 0.0 and original_shake_frame_x % 2 == 0:
			original_shake_pow.x -= original_shake_lose.x
			if original_shake_pow.x < original_shake_lose.x:
				original_shake_pow.x = 0.0
				original_shake_offset.x = 0.0
				original_shake_frame_x = 0
				original_shake_lose.x = 0.0
				return

		original_shake_frame_x += 1
		original_shake_direct.x *= -1.0
	else:
		original_shake_offset.x = 0.0


func render_original_shake_y_step() -> void:
	var shake_y: float = original_shake_hold.y + original_shake_pow.y
	if shake_y > 0.0:
		original_shake_offset.y = shake_y * original_shake_direct.y

		if original_shake_pow.y > 0.0 and original_shake_frame_y % 2 == 0:
			original_shake_pow.y -= original_shake_lose.y
			if original_shake_pow.y < original_shake_lose.y:
				original_shake_pow.y = 0.0
				original_shake_offset.y = 0.0
				original_shake_frame_y = 0
				original_shake_lose.y = 0.0
				return

		original_shake_frame_y += 1
		original_shake_direct.y *= -1.0
	else:
		original_shake_offset.y = 0.0


func update_combo_timers(delta: float) -> void:
	if p1_combo_timer > 0.0:
		p1_combo_timer = maxf(0.0, p1_combo_timer - delta)
		if p1_combo_timer <= 0.0:
			p1_combo_count = 0
	if p2_combo_timer > 0.0:
		p2_combo_timer = maxf(0.0, p2_combo_timer - delta)
		if p2_combo_timer <= 0.0:
			p2_combo_count = 0


func update_bar(bar: ColorRect, right_aligned_x: float, full_width: float, ratio: float, right_aligned: bool) -> void:
	if bar == null:
		return
	var width: float = full_width * clampf(ratio, 0.0, 1.0)
	bar.size.x = width
	if right_aligned:
		bar.position.x = right_aligned_x + full_width - width


func update_resource_ui() -> void:
	if fight_hud != null and fight_hud.has_method("set_camera_state"):
		fight_hud.call("set_camera_state", camera_rect, camera_zoom)
	if fight_hud != null and fight_hud.has_method("update_state"):
		fight_hud.call("update_state", p1, p2, p1_score, p2_score, p1_combo_count, p2_combo_count)
	if fight_hud != null and fight_hud.has_method("set_time_left"):
		fight_hud.call("set_time_left", int(ceil(game_time_left)), not game_time_enabled)
	var p1_qi: float = get_node_float_property(p1, "qi", 0.0)
	var p1_qi_max: float = maxf(1.0, get_node_float_property(p1, "qi_max", 300.0))
	var p2_qi: float = get_node_float_property(p2, "qi", 0.0)
	var p2_qi_max: float = maxf(1.0, get_node_float_property(p2, "qi_max", 300.0))
	var p1_energy: float = get_node_float_property(p1, "energy", 100.0)
	var p1_energy_max: float = maxf(1.0, get_node_float_property(p1, "energy_max", 100.0))
	var p2_energy: float = get_node_float_property(p2, "energy", 100.0)
	var p2_energy_max: float = maxf(1.0, get_node_float_property(p2, "energy_max", 100.0))

	update_bar(p1_qi_bar, 20.0, 260.0, p1_qi / p1_qi_max, false)
	update_bar(p1_energy_bar, 20.0, 260.0, p1_energy / p1_energy_max, false)
	update_bar(p2_qi_bar, 520.0, 260.0, p2_qi / p2_qi_max, true)
	update_bar(p2_energy_bar, 520.0, 260.0, p2_energy / p2_energy_max, true)

	if p1_qi_label != null:
		p1_qi_label.text = "P1 QI " + str(int(p1_qi)) + "/" + str(int(p1_qi_max)) + "  EN " + str(int(p1_energy)) + "/" + str(int(p1_energy_max)) + "  SCORE " + str(p1_score)
	if p2_qi_label != null:
		p2_qi_label.text = "P2 SCORE " + str(p2_score) + "  QI " + str(int(p2_qi)) + "/" + str(int(p2_qi_max)) + "  EN " + str(int(p2_energy)) + "/" + str(int(p2_energy_max))
	if p1_combo_label != null:
		p1_combo_label.visible = p1_combo_count >= 2
		p1_combo_label.text = str(p1_combo_count) + " HIT"
	if p2_combo_label != null:
		p2_combo_label.visible = p2_combo_count >= 2
		p2_combo_label.text = str(p2_combo_count) + " HIT"




func audit_original_core_battle_once() -> void:
	if original_core_battle_audit_printed:
		return
	original_core_battle_audit_printed = true
	print("Step43 core battle audit: original HP/QI/damage rates enabled; Aizen HitVO count=", AIZEN_HIT_VO.size())


func audit_original_final_stage_once() -> void:
	if original_final_stage_audit_printed:
		return
	original_final_stage_audit_printed = true
	print("Step22-24 final audit: input buffer/P-fill/effect-height/sound-state timeline cleanup enabled.")
	print("Step20 attack windows covered: atk1-5, jump_attack, air_skill, skill1/2/3, attack_skill1/2, super/super_up/super_air/super_special, throw1/throw2, bsmc, zh3mc")




func create_world_backfill_background() -> void:
	# Step42：兜底填充世界背景。
	# Step40 曾把 z_index 设为 -10000，低于 Godot 4 的 CANVAS_ITEM_Z_MIN，导致调试器连续报错。
	# 这里只需要放在 map_sprite / player / front 下面，-100 已足够，且不会触发 RenderingServer 报错。
	if game_layer == null:
		return
	var tex: Texture2D = load("res://assets/maps/xianshi_layers/bg_stage.png")
	if tex == null:
		tex = load("res://assets/maps/xianshi.png")
	if tex == null:
		return

	var backfill := Node2D.new()
	backfill.name = "WorldBackfillBgStage"
	backfill.z_index = -100
	backfill.set_meta("keep_background_backfill", true)
	game_layer.add_child(backfill)

	for ix: int in range(-2, 4):
		for iy: int in range(-1, 2):
			var sp := Sprite2D.new()
			sp.name = "WorldBackfillBgTile"
			sp.texture = tex
			sp.centered = false
			sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			sp.position = Vector2(float(ix) * 800.0, float(iy) * 600.0)
			sp.z_index = 0
			backfill.add_child(sp)


func create_round_end_menu() -> void:
	if round_end_menu != null:
		return

	round_end_menu = Control.new()
	round_end_menu.name = "RoundEndMenu"
	round_end_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	round_end_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	round_end_menu.z_index = 1000
	round_end_menu.visible = false
	round_end_menu.set_meta("keep_round_end_ui", true)
	add_child(round_end_menu)

	var panel := Panel.new()
	panel.name = "RoundEndPanel"
	panel.position = Vector2(230, 180)
	panel.size = Vector2(340, 240)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_meta("keep_round_end_ui", true)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.04, 0.06, 0.88)
	style.border_color = Color(0.85, 0.78, 0.38, 1.0)
	style.border_width_left = 3
	style.border_width_right = 3
	style.border_width_top = 3
	style.border_width_bottom = 3
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	panel.add_theme_stylebox_override("panel", style)
	round_end_menu.add_child(panel)

	round_end_menu_title = Label.new()
	round_end_menu_title.name = "RoundEndTitle"
	round_end_menu_title.position = Vector2(20, 18)
	round_end_menu_title.size = Vector2(300, 34)
	round_end_menu_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	round_end_menu_title.add_theme_font_size_override("font_size", 28)
	round_end_menu_title.add_theme_color_override("font_color", Color(1.0, 0.92, 0.36, 1.0))
	round_end_menu_title.text = "战斗结束"
	panel.add_child(round_end_menu_title)

	round_end_menu_subtitle = Label.new()
	round_end_menu_subtitle.name = "RoundEndSubtitle"
	round_end_menu_subtitle.position = Vector2(20, 55)
	round_end_menu_subtitle.size = Vector2(300, 24)
	round_end_menu_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	round_end_menu_subtitle.add_theme_font_size_override("font_size", 16)
	round_end_menu_subtitle.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0, 1.0))
	round_end_menu_subtitle.text = ""
	panel.add_child(round_end_menu_subtitle)

	var btn_retry := create_round_end_button("再来一局", Vector2(70, 94))
	btn_retry.pressed.connect(Callable(self, "_on_round_end_retry_pressed"))
	panel.add_child(btn_retry)

	var btn_select := create_round_end_button("返回选人", Vector2(70, 140))
	btn_select.pressed.connect(Callable(self, "_on_round_end_character_select_pressed"))
	panel.add_child(btn_select)

	var btn_title := create_round_end_button("返回标题", Vector2(70, 186))
	btn_title.pressed.connect(Callable(self, "_on_round_end_main_menu_pressed"))
	panel.add_child(btn_title)


func create_round_end_button(text_value: String, pos: Vector2) -> Button:
	var btn := Button.new()
	btn.text = text_value
	btn.position = pos
	btn.size = Vector2(200, 34)
	btn.focus_mode = Control.FOCUS_ALL
	btn.add_theme_font_size_override("font_size", 18)
	return btn


func get_round_end_result_text() -> String:
	if ko_draw_game or ko_winner_id == 0:
		return "Draw Game"
	if ko_winner_id == 1:
		return "Winner：P1"
	return "Winner：P2"


func play_result_music() -> void:
	AudioManager.play_result_music()
	await get_tree().create_timer(6.5).timeout
	if round_end_menu_shown and AudioManager.current_music == "res://assets/bgm/win.mp3":
		AudioManager.play_music("res://assets/bgm/winloop.mp3")

func show_round_end_menu() -> void:
	if round_end_menu_shown: return
	if round_end_menu == null:
		create_round_end_menu()
	if round_end_menu == null:
		return

	round_end_menu_shown = true
	if ko_winner_id != 0 and not ko_draw_game:
		play_result_music()
	hide_fight_hud_center_message()
	if fight_hud != null:
		fight_hud.visible = false

	round_end_menu.visible = true
	round_end_menu.modulate.a = 1.0
	if round_end_menu_title != null:
		round_end_menu_title.text = "战斗结束"
	if round_end_menu_subtitle != null:
		round_end_menu_subtitle.text = get_round_end_result_text()

	if round_end_menu.get_child_count() > 0:
		var panel_node: Node = round_end_menu.get_child(0)
		if panel_node is Control:
			var panel := panel_node as Control
			for child in panel.get_children():
				if child is Button:
					(child as Button).grab_focus()
					break


func hide_fight_hud_center_message() -> void:
	if fight_hud == null:
		return
	if fight_hud.has_method("stop_all_round_end_animators"):
		fight_hud.call("stop_all_round_end_animators")
	if fight_hud.has_method("hide_center_message"):
		fight_hud.call("hide_center_message")
	if fight_hud.has_method("hide_winner"):
		fight_hud.call("hide_winner")
	if fight_hud.has_method("hide_drawgame"):
		fight_hud.call("hide_drawgame")
	if fight_hud.has_method("hide_ko"):
		fight_hud.call("hide_ko")
	if fight_hud.has_method("hide_timeover"):
		fight_hud.call("hide_timeover")
	if fight_hud.has_method("clear_center_message"):
		fight_hud.call("clear_center_message")
	force_hide_fight_hud_round_end_layers(fight_hud)


func force_hide_fight_hud_round_end_layers(node: Node) -> void:
	if node == null or node.has_meta("keep_round_end_ui"):
		return
	var lower_name: String = node.name.to_lower()
	var is_round_end_layer: bool = lower_name.find("winner") >= 0 or lower_name.find("ko") >= 0 or lower_name.find("draw") >= 0 or lower_name.find("timeover") >= 0 or lower_name.find("startko") >= 0 or lower_name.find("start_ko") >= 0 or lower_name.find("sequence") >= 0
	if is_round_end_layer and node is CanvasItem:
		var item := node as CanvasItem
		item.visible = false
		item.modulate.a = 0.0
	if node is ColorRect:
		var rect := node as ColorRect
		var c: Color = rect.color
		if c.r <= 0.08 and c.g <= 0.08 and c.b <= 0.08 and rect.size.x >= 160.0 and rect.size.y >= 80.0:
			rect.visible = false
			rect.modulate.a = 0.0
			rect.color = Color(c.r, c.g, c.b, 0.0)
	for child in node.get_children():
		force_hide_fight_hud_round_end_layers(child)


func force_hide_legacy_blackout_layers() -> void:
	force_clear_action_effects_after_round_end()
	if round_end_menu_shown and fight_hud != null:
		fight_hud.visible = false
	force_hide_fight_hud_round_end_layers(fight_hud)
	force_hide_legacy_blackout_layers_recursive(self)



func ensure_original_bisha_black_backfill() -> void:
	if original_bisha_black_backfill != null and is_instance_valid(original_bisha_black_backfill):
		return
	original_bisha_black_backfill = ColorRect.new()
	original_bisha_black_backfill.name = "OriginalBishaBlackBackFill"
	original_bisha_black_backfill.set_anchors_preset(Control.PRESET_FULL_RECT)
	original_bisha_black_backfill.color = Color(0, 0, 0, 1.0)
	original_bisha_black_backfill.visible = false
	original_bisha_black_backfill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Godot 4 的 z_index 安全范围内，放在 game_layer(z=1) 下方；地图隐藏后露出黑底。
	original_bisha_black_backfill.z_index = 0
	add_child(original_bisha_black_backfill)
	move_child(original_bisha_black_backfill, 0)



func begin_original_bisha_super_camera_focus(caster: Variant) -> void:
	# The flare lives on the fighter layer and follows the native camera tween.
	if caster == null:
		return
	if not is_instance_valid(caster):
		return
	original_bisha_super_camera_focus_active = true
	original_camera_focus_one(caster)


const OriginalProjectile = preload("res://scripts/character/OriginalProjectile.gd")
var original_projectiles: Array[Node2D] = []

func handle_original_native_actor_call(fighter: Node2D, raw: Dictionary) -> bool:
	if not raw.has("native_params"): return false
	var method: String = raw.get("method", "")
	if method not in ["fire","addAttacker"]: return false
	var key: String = raw.args[0]
	var data := get_character_attacker_data(fighter,key)
	if data.is_empty(): return false
	var template: Node2D = p1_effect if fighter == p1 else p2_effect
	if method == "fire":
		var projectile := OriginalProjectile.new()
		game_layer.add_child(projectile)
		projectile.spawn(self,fighter,template,key,raw.native_params,data)
		original_projectiles.append(projectile)
		return true
	var summon := SummonedAttacker.new()
	var target: Node2D = fighter.opponent
	var params: Dictionary = raw.native_params
	var matrix: Dictionary = data.instance_matrix
	var registration: Array = fighter.manifest.clip_offset
	var origin: Vector2 = fighter.position + Vector2(float(matrix.tx)*fighter.facing+float(registration[0]),float(matrix.ty)+float(registration[1]))
	for axis in ["x","y"]:
		var value: Variant = params.get(axis,{})
		if value is Dictionary:
			var index := 0 if axis == "x" else 1
			if value.get("moveToTarget",false):
				var offset: float = float(value.get("offset",0))*(fighter.facing if index==0 else 1)
				var destination: float = target.position[index]+offset
				var limits: Array = value.get("range",[])
				if limits.size()==2: destination = clampf(destination, fighter.position[index]+float(limits[0]), fighter.position[index]+float(limits[1]))
				origin[index] = destination
	summon.target = target
	summon.native_params = params
	summon.native_scale_y = float(matrix.get("d",1.0))
	summon.z_index = 20
	game_layer.add_child(summon)
	summon.spawn(template,fighter,key,origin,fighter.facing,GROUND_Y,ORIGINAL_FIGHTER_FOOT_OFFSET_Y)
	summons.append(summon)
	summon.check_contact.connect(check_summon_contact.bind(summon,fighter==p2))
	summon.swing.connect(func(sound_id: String): play_original_timeline_asset_sound(sound_id,key,summon.frame_index))
	summon.native_shine.connect(func(color: int): flash_shine(Color.hex(color*256+255),0.2))
	return true

func update_original_projectiles(delta: float) -> void:
	for projectile in original_projectiles.duplicate():
		projectile.advance(delta)
		if not projectile.playing:
			original_projectiles.erase(projectile)
			projectile.queue_free()

func check_original_projectile_contact(projectile: Node2D) -> void:
	if not projectile.hit_enabled or not projectile.playing: return
	var target: Node2D = projectile.target
	var area: Rect2 = projectile.area()
	var body := get_original_fighter_body_rect(target)
	if target.is_allow_be_hit and area.intersects(body):
		var vo := get_hit_vo_for_attacker(projectile.fighter,projectile.hit_id)
		var result: Dictionary = target.apply_original_hit(vo,projectile.facing,projectile.position.x)
		if result.get("result", "") not in ["", "dead", "ignored"]:
			projectile.register_hit(target)
			settle_combat_hit(projectile.fighter,target,vo,result,area.intersection(body),projectile.fighter==p2,"bullet",projectile.facing)
	# A projectile remains a hittable game sprite. Keep clashes symmetric.
	for other in original_projectiles:
		if other == projectile or other.fighter == projectile.fighter or not other.hit_enabled: continue
		if area.intersects(other.area()):
			projectile.hit_points -= other.hit_points_max
			other.hit_points -= projectile.hit_points_max
			if projectile.hit_points <= 0: projectile.finish_hit()
			if other.hit_points <= 0: other.finish_hit()
	var hit: Dictionary = target.get_main_hit_window(target.current_action,target.frame_index)
	if not hit.is_empty() and area.intersects(make_directed_rect(target.position,hit.rect,target.facing)):
		projectile.hit_points -= float(get_hit_vo_for_attacker(target,hit.hit).get("power",0))
		if projectile.hit_points <= 0: projectile.finish_hit()

const ORIGINAL_GRANT_DEFAULTS := {"setSkill1":"砍技1","setDash":"瞬步","setJump":"跳","setZhao2":"招2","setZhao3":"招3","setBisha":"必杀","setBishaUP":"上必杀","setBishaSUPER":"超必杀"}
func record_original_action_grant(fighter: Node2D, raw: Dictionary) -> void:
	var method: String = raw.get("method", "")
	if raw.get("object") != "mc_ctrler" or not ORIGINAL_GRANT_DEFAULTS.has(method): return
	var args: Array = raw.get("args",[])
	# Preserve native checkFrame(null) rejection; null does not clear an existing grant.
	var action := map_original_label_to_action(str(args[0]) if not args.is_empty() else ORIGINAL_GRANT_DEFAULTS[method])
	if not fighter.has_original_action(action): return
	fighter.original_action_grants[method] = {"action":action,"qi":float(args[1]) if args.size()>1 else (300.0 if method=="setBishaSUPER" else 100.0)}

func try_original_granted_action(fighter: Node2D, buffer: String) -> bool:
	if fighter.in_hitstun or fighter.original_transforming: return false
	if fighter.current_action in ["idle","walk","defend","jump","jump_mid","fall"]: return false
	var second: bool = fighter == p2
	var up: bool = p2_key_up_pressed() if second else Input.is_key_pressed(KEY_W)
	var down: bool = p2_key_down_pressed() if second else Input.is_key_pressed(KEY_S)
	var method := ""
	match buffer:
		"bisha": method = "setBishaSUPER" if down else ("setBishaUP" if up else "setBisha")
		"skill": method = "setZhao2" if down else ("setZhao3" if up else "")
		"attack": method = "setSkill1" if down else ""
		"jump": method = "setJump" if not down else ""
		"dash": method = "setDash"
	if not fighter.original_action_grants.has(method): return false
	var grant: Dictionary = fighter.original_action_grants[method]
	if buffer == "bisha":
		if fighter.qi < float(grant.qi): return false
		fighter.qi -= float(grant.qi)
	elif buffer == "dash":
		var cost := 30.0 if fighter.in_air else 20.0
		if not fighter.has_energy(cost,true): return false
		fighter.use_energy(cost)
	elif buffer == "jump":
		fighter.action_locked = false
		return fighter.start_jump()
	if fighter.character_id in ["naruto_onetail","naruto_fourtail","sasuke_juin"]:
		fighter.prepare_original_air_action()
	fighter.velocity_x = 0.0
	fighter.velocity_y = 0.0
	fighter.damping_x = 0.0
	fighter.play_action(grant.action)
	return true

func try_start_original_transformation(fighter: Node2D) -> bool:
	if fighter.original_transforming or not fighter.is_alive or fighter.in_hitstun:
		return false
	if not fighter.has_original_action("transform") or not fighter.manifest.has("transform_target"):
		return false
	# Native setWankai is open in idle/air idle, defence, and the first attack's first two ticks.
	var available: bool = fighter.current_action in ["idle","walk","jump","jump_mid","fall","defend"] or (fighter.current_action == "atk1" and fighter.frame_index < 2)
	if not available or fighter.qi < 300.0: return false
	fighter.qi -= 300.0
	fighter.original_transforming = true
	fighter.clear_original_timeline_states()
	fighter.velocity_x = 0.0
	fighter.velocity_y = 0.0
	fighter.damping_x = 0.0
	fighter.play_action("transform")
	fighter.is_allow_be_hit = false
	clear_p1_input_buffers() if fighter == p1 else clear_p2_input_buffers()
	return true

func handle_original_transformation_call(fighter: Node2D, raw: Dictionary) -> bool:
	var method: String = str(raw.get("method", ""))
	var args: Array = raw.get("args", [])
	match method:
		"startWanKai":
			begin_original_bisha_super_camera_focus(fighter)
			begin_original_bisha_stage_mode(true, fighter)
			var target: Node2D = p2 if fighter == p1 else p1
			bisha_effect.play_bisha(true, str(args[0]) if not args.is_empty() else "", fighter.position.x > target.position.x, fighter.position + Vector2(0, ORIGINAL_FIGHTER_FOOT_OFFSET_Y), camera_zoom)
			return true
		"addHpLosePercent":
			fighter.hp = minf(fighter.hp_max, fighter.hp + (fighter.hp_max-fighter.hp)*float(args[0]))
			return true
		"doWanKai":
			var next: String = fighter.manifest.get("transform_target", "")
			var path := get_character_manifest_path(next)
			if path.is_empty():
				push_error("Missing original transformation: " + next)
				return true
			fighter.manifest_path = path
			fighter.manifest_base_dir = path.get_base_dir()+"/"
			fighter.load_manifest()
			fighter.original_body_cached_frames.clear()
			fighter.original_floor_contact = -1
			var effect = p1_effect if fighter == p1 else p2_effect
			effect.setup(get_character_effect_manifest_path(next))
			fighter.play_action("intro")
			return true
		"endWanKai":
			if fighter.original_transforming:
				fighter.original_transforming = false
				fighter.is_allow_be_hit = true
				bisha_effect.end_bisha()
				end_original_bisha_stage_mode(fighter)
			return true
	return false


func try_start_original_ghost_step(fighter: Node2D, kind: int = 0) -> bool:
	if not fighter.is_alive or fighter.in_hitstun or fighter.current_action.begins_with("super") or fighter.original_transforming:
		return false
	if fighter.qi < 60.0 or not fighter.has_energy(80.0, true):
		return false
	if kind == 0 and float(fighter.get_meta("ghost_step_cooldown", 0.0)) > 0.0:
		return false
	# renderFloorAction performs a normal dash before an upward ghost jump.
	if kind == 1 and not fighter.in_air and fighter.can_ground_action() and fighter.has_energy(20.0, true):
		fighter.use_energy(20.0)
	if fighter.in_air:
		fighter.update_physics(1.0 / ORIGINAL_GAME_RENDER_FPS)
		fighter.update_horizontal_motion(1.0 / ORIGINAL_GAME_RENDER_FPS)
	fighter.qi -= 60.0
	fighter.use_energy(80.0)
	fighter.energy = maxf(0.0, fighter.energy)
	fighter.set_facing(1 if fighter.position.x <= fighter.opponent.position.x else -1)
	fighter.jump_active = false
	fighter.jump_delay_ticks = 0
	fighter.clear_original_timeline_states()
	fighter.play_action(["walk", "jump", "fall"][kind])
	fighter.velocity_x = 0.0
	fighter.velocity_y = [-0.0, -360.0, 450.0][kind]
	fighter.damping_x = 0.0
	fighter.flash_vertical_damping = 180.0 if kind == 1 else 0.0
	fighter.original_animation_stopped = kind != 0
	if kind == 1:
		fighter.original_jump_times_left -= 1
		fighter.in_air = true
	fighter.is_cross = true
	fighter.is_allow_be_hit = false
	original_ghost_clocks[fighter] = {"time":0.0, "kind":kind}
	if not is_instance_valid(original_ghost_caster): original_ghost_caster = fighter
	clear_p1_input_buffers() if fighter == p1 else clear_p2_input_buffers()
	begin_original_bisha_stage_mode(false,fighter)
	AudioManager.play_sfx("res://assets/sfx/snd_ghost_jump.mp3")
	return true

func step_original_ghost_step(delta: float) -> void:
	for fighter in original_ghost_clocks.keys():
		if not is_instance_valid(fighter):
			original_ghost_clocks.erase(fighter)
			continue
		var state: Dictionary = original_ghost_clocks[fighter]
		state.time += delta
		var kind: int = state.kind
		var bottom: bool = kind == 2 and roundi(float(state.time)*60.0) % 2 == 0 and fighter.position.y > fighter.stage_bottom_y - 12.0
		if float(state.time) + 0.000001 >= 0.4 or bottom:
			original_ghost_clocks.erase(fighter)
			var remaining: float = maxf(0.0, 0.4 - state.time)
			fighter.set_meta("ghost_step_cooldown", remaining)
			end_original_bisha_stage_mode(fighter)
			fighter.movieclip_phase = 0.0
			fighter.is_cross = false
			fighter.is_allow_be_hit = true
			fighter.original_animation_stopped = false
			fighter.set_facing(1 if fighter.position.x <= fighter.opponent.position.x else -1)
			fighter.play_action("fall" if kind != 0 else "idle")
			if kind == 1:
				fighter.flash_vertical_damping = absf(fighter.velocity_y) * 6.0
				fighter.original_air_move_enabled = true
			elif kind == 2:
				fighter.update_native_physics(1.0 / ORIGINAL_GAME_RENDER_FPS)
				fighter.original_external_motion_tick = Engine.get_process_frames()
				fighter.velocity_y = 0.0
				fighter.play_action("land" if bottom else "fall")
				if not bottom: fighter.set_original_touch_floor_action("land")
		else:
			if kind == 0:
				fighter.position.x += 8.0 * 30.0 * delta * fighter.facing
			else:
				fighter.position.y += fighter.velocity_y * delta
				fighter.velocity_y = move_toward(fighter.velocity_y, 0.0, fighter.flash_vertical_damping * delta)
			clamp_fighter_to_original_map_bounds(fighter)
	original_ghost_caster = null if original_ghost_clocks.is_empty() else original_ghost_clocks.keys()[0]


func begin_original_bisha_stage_mode(is_super: bool, caster: Node) -> void:
	# 对齐 EffectCtrl.bisha(): _blackBack 放到底层、地图隐藏、超必杀 cameraFocusOne。
	# 当前 Step50 不冻结 p1 时间轴，否则 bisha 自身的 end 事件不会继续触发。
	ensure_original_bisha_black_backfill()
	if original_bisha_black_backfill != null:
		original_bisha_black_backfill.visible = true
		original_bisha_black_backfill.modulate.a = 1.0
		original_bisha_black_backfill.color = Color(0, 0, 0, 1.0)

	if caster not in cinematic_casters:
		cinematic_casters.append(caster)
	caster.set("cinematic_animation_only", true)
	if caster in cinematic_frozen_nodes:
		cinematic_frozen_nodes.erase(caster)
		caster.set_process(true)
	if original_bisha_stage_mode_active:
		return
	cinematic_begin_tick = Engine.get_process_frames()
	original_bisha_stage_mode_active = true
	cinematic_caster = caster
	pending_action_keys.clear()
	for node in [p1, p2, p1_effect, p2_effect, common_effects, shadow_effects]:
		if node != caster and node != null and node.is_processing():
			node.set_process(false)
			cinematic_frozen_nodes.append(node)
	original_bisha_saved_canvas_states.clear()

	for node in collect_original_bisha_map_nodes():
		save_and_hide_original_bisha_canvas_item(node)

	if is_super:
		# cameraFocusOne 已在 handle_aizen*_semantic_event 中按施放者执行；这里不再重复。
		print("Step80 bisha_super cameraFocusOne active=", original_bisha_super_camera_focus_active)


func collect_original_bisha_map_nodes() -> Array:
	var nodes: Array = []
	if map_stage != null: nodes.append_array(map_stage.get_canvas_items())
	var bg_node: Node = get_node_or_null("XianshiOriginalBgStage")
	if bg_node != null:
		nodes.append(bg_node)
	if map_sprite != null:
		nodes.append(map_sprite)
	if map_front_sprite != null:
		nodes.append(map_front_sprite)
	if game_layer != null:
		for child in game_layer.get_children():
			var child_name: String = str(child.name)
			if child_name == "WorldBackfillBgStage" or child_name.begins_with("XianshiOriginal"):
				nodes.append(child)
	return nodes


func save_and_hide_original_bisha_canvas_item(node: Variant) -> void:
	if node == null:
		return
	if not is_instance_valid(node):
		return
	if not (node is CanvasItem):
		return
	for state in original_bisha_saved_canvas_states:
		if state.has("node") and state["node"] == node:
			return
	var item := node as CanvasItem
	original_bisha_saved_canvas_states.append({
		"node": node,
		"visible": item.visible,
		"modulate": item.modulate
	})
	item.visible = false


func end_original_bisha_stage_mode(caster: Node = null) -> void:
	if caster != null and caster in cinematic_casters:
		cinematic_casters.erase(caster)
		cinematic_waiting_casters.append(caster)
		caster.set("cinematic_animation_only", false)
		if not cinematic_casters.is_empty():
			# Other casters are still performing; this one waits in the paused game.
			if caster.is_processing():
				caster.set_process(false)
				cinematic_frozen_nodes.append(caster)
			cinematic_caster = cinematic_casters[0]
			return
	elif caster != null and not cinematic_casters.is_empty():
		return
	else:
		cinematic_waiting_casters.append_array(cinematic_casters)
		cinematic_casters.clear()
	original_ghost_caster = null
	original_ghost_clocks.clear()
	contacts_pending = true
	for finished_caster in cinematic_waiting_casters:
		if is_instance_valid(finished_caster):
			if cinematic_waiting_casters.size() > 1:
				finished_caster.frame_timer = 0.0
			else:
				finished_caster.frame_timer += 1.0 / ORIGINAL_GAME_RENDER_FPS
			finished_caster.set("cinematic_animation_only", false)
	cinematic_waiting_casters.clear()
	for node in cinematic_frozen_nodes:
		if is_instance_valid(node):
			node.set_process(true)
			if caster in assists and node in [p1,p2] and node.original_last_process_tick != Engine.get_process_frames():
				# A frame-2 assist can pause inside input, before the fighter's
				# pending animation pass. Resume motion without duplicating that pass.
				if node.movieclip_phase >= 1.0 / ORIGINAL_GAME_RENDER_FPS - 0.000001:
					var step: float = get_original_slow_time_scale() / ORIGINAL_GAME_RENDER_FPS
					node.update_physics(step)
					node.update_horizontal_motion(step)
					node.original_last_process_tick = Engine.get_process_frames()
					node.published_position = node.position
					node.sync_flash_display()
				else:
					node._process(1.0 / ORIGINAL_GAME_RENDER_FPS)
	cinematic_frozen_nodes.clear()
	cinematic_caster = null
	if original_bisha_black_backfill != null and is_instance_valid(original_bisha_black_backfill):
		original_bisha_black_backfill.visible = false
		original_bisha_black_backfill.modulate.a = 0.0

	for state in original_bisha_saved_canvas_states:
		if not state.has("node"):
			continue
		var node: Variant = state["node"]
		if node == null or not is_instance_valid(node):
			continue
		if not (node is CanvasItem):
			continue
		var item := node as CanvasItem
		item.visible = as_bool(state.get("visible", true))
		var old_modulate: Variant = state.get("modulate", Color(1, 1, 1, 1))
		if typeof(old_modulate) == TYPE_COLOR:
			item.modulate = old_modulate

	original_bisha_saved_canvas_states.clear()
	original_bisha_stage_mode_active = false
	if original_bisha_super_camera_focus_active:
		# 原版 EffectCtrl.endBisha(): GameStage.cameraResume()。
		original_camera_resume()
		update_original_camera(0.0, false)
		original_bisha_super_camera_focus_active = false


func force_hide_legacy_blackout_layers_recursive(node: Node) -> void:
	if node == null:
		return
	if node.has_meta("keep_round_end_ui") and as_bool(node.get_meta("keep_round_end_ui")):
		return
	if node.has_meta("keep_background_backfill") and as_bool(node.get_meta("keep_background_backfill")):
		return

	var lower_name: String = node.name.to_lower()
	if node is ColorRect:
		var rect := node as ColorRect
		var c: Color = rect.color
		var black_like: bool = c.r <= 0.08 and c.g <= 0.08 and c.b <= 0.08
		var big_like: bool = rect.size.x >= 160.0 and rect.size.y >= 80.0
		var named_black: bool = lower_name.find("black") >= 0 or lower_name.find("dark") >= 0 or lower_name.find("bisha") >= 0 or lower_name.find("winner") >= 0 or lower_name.find("ko") >= 0 or lower_name.find("draw") >= 0 or lower_name.find("timeover") >= 0 or lower_name.find("startko") >= 0 or lower_name.find("sequence") >= 0
		if black_like and (big_like or named_black):
			rect.visible = false
			rect.modulate.a = 0.0
			rect.color = Color(c.r, c.g, c.b, 0.0)

	if node is CanvasItem:
		var canvas_item := node as CanvasItem
		var named_black_item: bool = lower_name.find("black") >= 0 or lower_name.find("dark") >= 0 or lower_name.find("bisha") >= 0 or lower_name.find("winner") >= 0 or lower_name.find("ko") >= 0 or lower_name.find("draw") >= 0 or lower_name.find("timeover") >= 0 or lower_name.find("startko") >= 0 or lower_name.find("start_ko") >= 0 or lower_name.find("sequence") >= 0
		if named_black_item and (ko_finished or original_round_end_actions_applied):
			canvas_item.visible = false
			canvas_item.modulate.a = 0.0

	for child in node.get_children():
		force_hide_legacy_blackout_layers_recursive(child)


func _on_round_end_retry_pressed() -> void:
	get_tree().reload_current_scene()


func _on_round_end_character_select_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/CharacterSelect.tscn")


func _on_round_end_main_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func force_clear_action_effects_after_round_end() -> void:
	for projectile in original_projectiles:
		projectile.queue_free()
	original_projectiles.clear()
	for summon in summons:
		summon.queue_free()
	summons.clear()
	# Step42：KO 结算后停止普通 attacker/effect 层。
	# 黑底问题的主因已确认是 win/lose 动作 PNG 中误烘焙的黑色背景层，
	# 但这里仍兜底关闭 bsmc / zh3mc 等未播放完的特效，避免结算菜单后残留旧技能帧。
	if p1_effect != null:
		if p1_effect.has_method("stop_effect"):
			p1_effect.stop_effect()
		if p1_effect is CanvasItem:
			var item := p1_effect as CanvasItem
			item.visible = false
			item.modulate.a = 0.0
	_reset_active_attacker_state()
	active_original_hitbox = ""
	clear_original_attack_box()


func force_clear_bisha_after_round_end() -> void:
	# Step28：KO 后如果 BishaEffectPlayer 的黑底层残留，会表现为角色后方大块全黑矩形。
	# KO / timeover / round end 期间每帧兜底清理，并禁止后续 super_effect_start 再打开它。
	end_original_bisha_stage_mode()
	if bisha_effect == null:
		return
	if bisha_effect.has_method("force_clear_bisha_visuals"):
		bisha_effect.force_clear_bisha_visuals()
	elif bisha_effect.has_method("end_bisha"):
		bisha_effect.end_bisha()
	if bisha_effect is CanvasItem:
		var item := bisha_effect as CanvasItem
		item.visible = false
		item.modulate.a = 0.0


func is_original_loser_dead_ready() -> bool:
	var loser = get_original_round_loser()
	if loser == null:
		return true
	if loser.has_method("is_original_round_end_dead_down"):
		return as_bool(loser.call("is_original_round_end_dead_down"))
	return true


func get_original_round_winner() -> Variant:
	if ko_winner_id == 1:
		return p1
	if ko_winner_id == 2:
		return p2
	return null


func get_original_round_loser() -> Variant:
	if ko_winner_id == 1:
		return p2
	if ko_winner_id == 2:
		return p1
	return null


func apply_original_round_end_actions(reason: String) -> void:
	# 原版 GameEndCtrl/FightUI 流程：KO 后先锁输入与伤害，败者进入击飞/倒地/DEAD；
	# 等 KO UI 与败者倒地结束后，cameraFocusOne(winner)，然后 GameEndCtrler 调 winner.win()。
	# 因此这里不能像旧 Godot 补丁那样立即让胜者 win、败者 lose。
	if original_round_end_actions_applied:
		return
	original_round_end_actions_applied = true
	clear_p1_input_buffers()
	clear_p2_input_buffers()
	clear_original_timeline_sfx_events()
	resume_original_slow_down()
	end_p1_shadow()
	end_p2_shadow()
	clear_original_move_target_binding(reason)
	force_clear_bisha_after_round_end()
	original_round_end_winner_action_started = false
	if ko_draw_game or ko_winner_id == 0:
		return

	var loser = get_original_round_loser()
	var winner = get_original_round_winner()
	if reason == "ko" and loser != null:
		# FighterMain.die()：如果 KO 前已经在受击/击飞，则继续原本击飞流程；
		# renderHurtFly state4 检测到 !isAlive 后进入 DEAD 并停在倒地。
		# Step70：把最后一击 HitVO 也传入 ManifestFighter，避免 Godot 侧 KO 检测晚一帧时丢失原版 hitx/hity/hurtType。
		var ko_attacker_facing: int = get_node_facing(winner) if winner != null else (1 if ko_winner_id == 1 else -1)
		var last_hit_id: String = p1_last_hit_vo_id if ko_winner_id == 1 else p2_last_hit_vo_id
		var last_hit_vo: Dictionary = get_hit_vo_for_attacker(winner, last_hit_id)
		if loser.has_method("play_original_round_end_loser_down"):
			loser.call("play_original_round_end_loser_down", ko_attacker_facing, last_hit_vo)
		elif loser.has_method("play_action"):
			loser.play_action("knock_down")
	print("原版 round end state: reason=", reason, " winner=", ko_winner_id, " loser fly/down->DEAD; winner win action delayed until camera focus.")

func add_original_ko_score() -> void:
	# 对应 GameLogic.addScoreByKO：必杀 KO +2000；满血胜利 +20000，否则 +3000。
	if ko_score_added:
		return
	ko_score_added = true
	if ko_draw_game or ko_winner_id == 0:
		return
	var bonus: int = 0
	var last_hit_id: String = p1_last_hit_vo_id if ko_winner_id == 1 else p2_last_hit_vo_id
	if AIZEN_HIT_VO.has(last_hit_id) and is_bisha_hitvo(AIZEN_HIT_VO[last_hit_id]):
		bonus += 2000
	bonus += 20000 if ko_perfect else 3000
	if ko_winner_id == 1:
		p1_score += bonus
	else:
		p2_score += bonus
	print("原版 KO score bonus winner=", ko_winner_id, " bonus=", bonus)

func check_ko_state() -> void:
	if ko_finished:
		return
	var p1_hp_now: float = get_fighter_hp(p1)
	var p2_hp_now: float = get_fighter_hp(p2)
	if p1_hp_now > 0.0 and p2_hp_now > 0.0:
		return
	ko_finished = true
	for assist in assists: assist.reset()
	original_round_end_actions_applied = false
	fight_input_lock_timer = maxf(fight_input_lock_timer, KO_PRE_DELAY_TIME + KO_ANIM_TIME)
	ko_timeover = false
	ko_draw_game = false
	ko_winner_shown = false
	ko_anim_phase = 1
	ko_sequence_timer = KO_PRE_DELAY_TIME
	ko_winner_id = 0
	ko_perfect = false
	if p1_hp_now <= 0.0 and p2_hp_now <= 0.0:
		ko_winner_id = 0
		ko_draw_game = true
	elif p2_hp_now <= 0.0:
		ko_winner_id = 1
		ko_perfect = p1_hp_now >= get_fighter_hp_max(p1)
	elif p1_hp_now <= 0.0:
		ko_winner_id = 2
		ko_perfect = p2_hp_now >= get_fighter_hp_max(p2)

	# 原版 playKO：先 doEffectById("hit_end")、shine、shake，并播放 snd_over_hit；500ms 后才进入 ko label。
	# Step21：同时结束 slowDown / shadow / moveTarget，避免 KO 后战斗层继续绑定或慢放。
	resume_original_slow_down()
	end_p1_shadow()
	clear_original_move_target_binding("ko")
	force_clear_bisha_after_round_end()
	var ko_loser: Variant = null
	if p1_hp_now <= 0.0 and p1 != null:
		ko_loser = p1
	elif p2_hp_now <= 0.0 and p2 != null:
		ko_loser = p2
	if ko_loser != null and common_effects != null and common_effects.has_method("play_ko_hit_end"):
		var ko_loser_fallback: Vector2 = P1_START_POS if ko_loser == p1 else P2_START_POS
		common_effects.play_ko_hit_end(get_original_swf_effect_origin(ko_loser, ko_loser_fallback), get_node_facing(ko_loser))
	AudioManager.play_sfx("res://assets/sfx/snd_over_hit.mp3", -2.0)
	hit_stop_timer = maxf(hit_stop_timer, 0.06)
	start_original_shake(5.0, 0.0, 1.5)
	flash_shine(Color(1.0, 1.0, 1.0, 0.5), 0.35)
	if fight_hud != null and fight_hud.has_method("hide_center_message"):
		fight_hud.call("hide_center_message")
	apply_original_round_end_actions("ko")
	add_original_ko_score()
	print("KO pre-delay: p1_hp=", p1_hp_now, " p2_hp=", p2_hp_now, " winner=", ko_winner_id, " perfect=", ko_perfect, " score=", p1_score, "/", p2_score)





func handle_original_move_target_event(action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	# P1 兼容包装：原版 FighterMcCtrler.moveTarget(params) 绑定 _fighter.getCurrentTarget()。
	handle_original_move_target_event_for_actor(p1, p2, action_name, relative_frame, semantic, "P1")


func handle_original_move_target_event_for_actor(actor: Variant, target: Variant, action_name: String, relative_frame: int, semantic: Dictionary, actor_label: String = "") -> void:
	# FighterMcCtrler.moveTarget(params): params=null 时关闭；否则创建 MoveTargetParamVO 并绑定施法者当前目标。
	# 原版依据：FighterMcCtrler.moveTarget -> new MoveTargetParamVO(params, target)；target 来自当前 fighter 的 currentTarget。
	var args_raw: String = str(semantic.get("args_raw", "")).strip_edges()
	if args_raw == "" or args_raw.to_lower() == "null":
		clear_original_move_target_binding("moveTarget(null) actor=" + actor_label + " action=" + action_name + " frame=" + str(relative_frame))
		return

	if actor == null or target == null or not is_instance_valid(actor) or not is_instance_valid(target):
		clear_original_move_target_binding("moveTarget actor/target missing actor=" + actor_label + " action=" + action_name)
		return

	var parsed: Dictionary = parse_original_move_target_params(args_raw)
	# 全局一次只允许一个 moveTarget；新事件覆盖旧事件前先释放旧目标，避免 P2 被错误锁定。
	if original_move_target_active or original_move_target_target != null:
		clear_original_move_target_binding("moveTarget replaced by actor=" + actor_label)

	original_move_target_active = true
	original_move_target_actor = actor
	original_move_target_target = target
	original_move_target_follow_mc_name = str(parsed.get("followmc", ""))
	original_move_target_fixed_pos = Vector2(float(parsed.get("x", 0.0)), float(parsed.get("y", 0.0)))
	original_move_target_has_fixed_x = parsed.get("has_x", false) == true
	original_move_target_has_fixed_y = parsed.get("has_y", false) == true
	original_move_target_speed_per_frame = parsed.get("speed", Vector2.ZERO)
	original_move_target_has_speed = original_move_target_speed_per_frame.length_squared() > 0.0001

	if original_move_target_target != null and original_move_target_target.has_method("set_original_move_target_bound"):
		original_move_target_target.set_original_move_target_bound(true)
	elif original_move_target_target != null and original_move_target_target.has_method("set_apply_gravity_enabled"):
		original_move_target_target.set_apply_gravity_enabled(false)

	print("原版 moveTarget 开启 actor=", actor_label, " action=", action_name, " frame=", relative_frame, " followmc=", original_move_target_follow_mc_name, " fixed=", original_move_target_fixed_pos, " hasXY=", Vector2(1 if original_move_target_has_fixed_x else 0, 1 if original_move_target_has_fixed_y else 0), " speed/frame=", original_move_target_speed_per_frame)


func parse_original_move_target_params(args_raw: String) -> Dictionary:
	# MoveTargetParamVO(params):
	#   x = params.x != undefined ? params.x : 0
	#   y = params.y != undefined ? params.y : 0
	#   followMcName = params.followmc != undefined ? params.followmc : null
	#   speed number -> Point(speed*SPEED_PLUS, speed*SPEED_PLUS)
	var out: Dictionary = {
		"followmc": "",
		"x": 0.0,
		"y": 0.0,
		"has_x": false,
		"has_y": false,
		"speed": Vector2.ZERO
	}
	var raw: String = args_raw.strip_edges()
	out["followmc"] = parse_original_object_string(raw, "followmc", "")
	if raw.find("x:") >= 0:
		out["x"] = parse_original_object_number(raw, "x", 0.0)
		out["has_x"] = true
	if raw.find("y:") >= 0:
		out["y"] = parse_original_object_number(raw, "y", 0.0)
		out["has_y"] = true

	if raw.find("speed:") >= 0:
		var speed_marker_pos: int = raw.find("speed:")
		var speed_tail: String = raw.substr(speed_marker_pos + "speed:".length()).strip_edges()
		if speed_tail.begins_with("{"):
			var sx: float = parse_original_object_number(speed_tail, "x", 0.0) * ORIGINAL_SPEED_PLUS_DEFAULT
			var sy: float = parse_original_object_number(speed_tail, "y", 0.0) * ORIGINAL_SPEED_PLUS_DEFAULT
			out["speed"] = Vector2(sx, sy)
		else:
			var spd: float = parse_original_object_number(raw, "speed", 0.0) * ORIGINAL_SPEED_PLUS_DEFAULT
			out["speed"] = Vector2(spd, spd)
	return out


func parse_original_object_string(raw: String, key: String, fallback: String = "") -> String:
	var marker: String = key + ":"
	var start: int = raw.find(marker)
	if start < 0:
		return fallback
	var value_start: int = start + marker.length()
	while value_start < raw.length() and raw.substr(value_start, 1) == " ":
		value_start += 1
	if value_start >= raw.length():
		return fallback
	if raw.substr(value_start, 1) == "\"":
		var value_end: int = raw.find("\"", value_start + 1)
		if value_end < 0:
			return fallback
		return raw.substr(value_start + 1, value_end - value_start - 1)
	var end: int = raw.find(",", value_start)
	if end < 0:
		end = raw.find("}", value_start)
	if end < 0:
		end = raw.length()
	return raw.substr(value_start, end - value_start).strip_edges()


func parse_original_object_number(raw: String, key: String, fallback: float = 0.0) -> float:
	var marker: String = key + ":"
	var start: int = raw.find(marker)
	if start < 0:
		return fallback
	var value_start: int = start + marker.length()
	var end: int = raw.find(",", value_start)
	if end < 0:
		end = raw.find("}", value_start)
	if end < 0:
		end = raw.length()
	var value_text: String = raw.substr(value_start, end - value_start).strip_edges()
	if value_text == "" or value_text.to_lower() == "null" or value_text.begins_with("{"):
		return fallback
	return float(value_text)


func update_original_move_target(delta: float) -> void:
	if not original_move_target_active:
		return
	if original_move_target_actor == null or original_move_target_target == null or not is_instance_valid(original_move_target_actor) or not is_instance_valid(original_move_target_target):
		clear_original_move_target_binding("actor/target missing")
		return
	if not (original_move_target_target is Node2D):
		clear_original_move_target_binding("target not Node2D")
		return

	var target_node := original_move_target_target as Node2D
	var aim: Vector2 = get_original_move_target_aim()
	if original_move_target_has_speed:
		var step_x: float = original_move_target_speed_per_frame.x * ORIGINAL_GAME_RENDER_FPS * delta
		var step_y: float = original_move_target_speed_per_frame.y * ORIGINAL_GAME_RENDER_FPS * delta
		if step_x > 0.0:
			target_node.position.x = move_toward(target_node.position.x, aim.x, step_x)
		elif original_move_target_has_fixed_x or original_move_target_follow_mc_name != "":
			target_node.position.x = aim.x
		if step_y > 0.0:
			target_node.position.y = move_toward(target_node.position.y, aim.y, step_y)
		elif original_move_target_has_fixed_y or original_move_target_follow_mc_name != "":
			target_node.position.y = aim.y
	else:
		if original_move_target_has_fixed_x or original_move_target_follow_mc_name != "":
			target_node.position.x = aim.x
		if original_move_target_has_fixed_y or original_move_target_follow_mc_name != "":
			target_node.position.y = aim.y

	if target_node.has_method("set_air_state_from_position"):
		target_node.set_air_state_from_position()
	clamp_fighter_to_original_map_bounds(target_node)


func get_original_move_target_aim() -> Vector2:
	if original_move_target_actor == null or not is_instance_valid(original_move_target_actor):
		return Vector2.ZERO
	var actor_node := original_move_target_actor as Node2D
	if actor_node == null:
		return Vector2.ZERO
	if original_move_target_follow_mc_name == "move_mc":
		var actor_facing: int = int(actor_node.get("facing"))
		if actor_facing == 0:
			actor_facing = 1
		return actor_node.position + Vector2(ORIGINAL_THROW2_MOVE_MC_LOCAL_POS.x * float(actor_facing), ORIGINAL_THROW2_MOVE_MC_LOCAL_POS.y)
	var aim: Vector2 = Vector2.ZERO
	if original_move_target_has_fixed_x:
		aim.x = original_move_target_fixed_pos.x
	elif original_move_target_target != null and original_move_target_target is Node2D:
		aim.x = (original_move_target_target as Node2D).position.x
	if original_move_target_has_fixed_y:
		aim.y = original_move_target_fixed_pos.y
	elif original_move_target_target != null and original_move_target_target is Node2D:
		aim.y = (original_move_target_target as Node2D).position.y
	return aim


func clear_original_move_target_binding(reason: String = "") -> void:
	if not original_move_target_active and original_move_target_target == null:
		return
	var target_value: Variant = original_move_target_target
	original_move_target_active = false
	original_move_target_actor = null
	original_move_target_follow_mc_name = ""
	original_move_target_fixed_pos = Vector2.ZERO
	original_move_target_has_fixed_x = false
	original_move_target_has_fixed_y = false
	original_move_target_speed_per_frame = Vector2.ZERO
	original_move_target_has_speed = false
	original_move_target_target = null

	if target_value != null and is_instance_valid(target_value):
		if target_value.has_method("set_original_move_target_bound"):
			target_value.set_original_move_target_bound(false)
		elif target_value.has_method("set_apply_gravity_enabled"):
			target_value.set_apply_gravity_enabled(true)
		if target_value.has_method("set_air_state_from_position"):
			target_value.set_air_state_from_position()
		# MoveTargetParamVO.clear(): 如果目标仍在 HURT_FLYING，moveOnce(0,-5)。这里按 Godot 击飞状态近似对齐。
		if target_value.get("hurt_fly_state") != null and int(target_value.get("hurt_fly_state")) == 1 and target_value is Node2D:
			(target_value as Node2D).position.y -= 5.0
	print("原版 moveTarget 关闭 reason=", reason)



func is_original_world_position_locked(node) -> bool:
	# Step29：原版 U/招1 没有后撤位移。
	# Godot 里地面 skill1/skill2/skill3 会用 original_no_world_move_anchor_active 锁定 FighterMain 世界坐标；
	# 身体分离逻辑不能再把这个角色推出去，否则就会出现“先后撤再回位”的假后撤步。
	if node == null:
		return false
	if node.has_method("is_original_world_position_locked"):
		return as_bool(node.is_original_world_position_locked())
	var locked_value: Variant = node.get("original_no_world_move_anchor_active")
	if locked_value != null:
		return as_bool(locked_value)
	return false


func get_original_fighter_body_rect(node: Variant) -> Rect2:
	if not is_instance_valid(node) or not node is Node2D:
		return Rect2()
	var local_rect := BDMN_DEFAULT_HURT_RECT
	if node is ManifestFighter:
		local_rect = node.get_local_body_rect(local_rect)
	if not local_rect.has_area():
		return Rect2()
	var body := make_directed_rect(node.position, local_rect, get_node_facing(node))
	node.set_meta("original_optical_area",body)
	return body


func original_move_fighter_x(node: Variant, dx: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not (node is Node2D):
		return
	(node as Node2D).position.x += dx
	clamp_fighter_to_original_map_bounds(node)


func resolve_original_cross_collision() -> void:
	# 对照原版 GameMainLogicCtrler.checkBodyHit(A,B)：
	# 1) 任一方 isCross=true 时允许穿身；
	# 2) 用双方 getBodyArea() 的交集判断是否重叠；
	# 3) 重叠宽度 > 2 时，以 5 * SPEED_PLUS 做基础分离；
	# 4) 再按双方当前 vecX，把“推人”的位移按 heavy 比例分给双方；
	# 5) 碰到地图/镜头边界的一方 getIsTouchSide=true，则把位移更多分给另一方。
	if p1 == null or p2 == null:
		return
	if not (p1 is Node2D) or not (p2 is Node2D):
		return
	if original_move_target_active:
		return
	var p1_cross: bool = as_bool(p1.get("is_cross")) if p1.get("is_cross") != null else false
	var p2_cross: bool = as_bool(p2.get("is_cross")) if p2.get("is_cross") != null else false
	if p1_cross or p2_cross:
		return

	# 保留早期修复：原版无根移动动作在 Godot 中用世界坐标锁定补偿，不能再被身体分离推开。
	if is_original_world_position_locked(p1) or is_original_world_position_locked(p2):
		return

	var body_a: Rect2 = get_original_fighter_body_rect(p1)
	var body_b: Rect2 = get_original_fighter_body_rect(p2)
	if not body_a.has_area() or not body_b.has_area():
		return
	var body_hit: Rect2 = body_a.intersection(body_b)
	if not body_hit.has_area():
		return

	var n1 := p1 as Node2D
	var n2 := p2 as Node2D
	var vec_a: float = get_original_node_vec_x(p1) / ORIGINAL_GAME_RENDER_FPS * get_original_slow_time_scale()
	var vec_b: float = get_original_node_vec_x(p2) / ORIGINAL_GAME_RENDER_FPS * get_original_slow_time_scale()

	# checkBodyHit passes 5*SPEED_PLUS to BaseGameSprite.move, which applies SPEED_PLUS again.
	var base_speed: float = 5.0 * pow(ORIGINAL_SPEED_PLUS_DEFAULT * get_original_slow_time_scale(),2)
	var over_vec: Dictionary = {}

	if n1.position.x < n2.position.x:
		if (vec_a < 0.0 and vec_a < vec_b) or (vec_b > 0.0 and vec_b > vec_a):
			return
		if body_hit.size.x > 2.0:
			over_vec = get_original_body_push_vec(base_speed)
			original_move_fighter_x(p1, -float(over_vec.get("A", 0.0)))
			original_move_fighter_x(p2, float(over_vec.get("B", 0.0)))
	else:
		if (vec_a > 0.0 and vec_a > vec_b) or (vec_b < 0.0 and vec_b < vec_a):
			return
		if body_hit.size.x > 2.0:
			over_vec = get_original_body_push_vec(base_speed)
			original_move_fighter_x(p1, float(over_vec.get("A", 0.0)))
			original_move_fighter_x(p2, -float(over_vec.get("B", 0.0)))

	if vec_a != 0.0:
		var vo_a: Dictionary = get_original_body_push_vec(vec_a)
		original_move_fighter_x(p2, float(vo_a.get("B", 0.0)))
		original_move_fighter_x(p1, -float(vo_a.get("A", 0.0)))

	if vec_b != 0.0:
		var vo_b: Dictionary = get_original_body_push_vec(vec_b)
		original_move_fighter_x(p1, float(vo_b.get("A", 0.0)))
		original_move_fighter_x(p2, -float(vo_b.get("B", 0.0)))


func get_original_body_push_vec(vec: float) -> Dictionary:
	# 原版 heavy 默认双方均为 2，所以 rate = 0.5；保留 0.1~0.9 clamp。
	var heavy_a: float = 2.0
	var heavy_b: float = 2.0
	if p1 != null and p1.get("heavy") != null:
		var hv_a: Variant = p1.get("heavy")
		if typeof(hv_a) == TYPE_INT or typeof(hv_a) == TYPE_FLOAT:
			heavy_a = maxf(0.001, float(hv_a))
	if p2 != null and p2.get("heavy") != null:
		var hv_b: Variant = p2.get("heavy")
		if typeof(hv_b) == TYPE_INT or typeof(hv_b) == TYPE_FLOAT:
			heavy_b = maxf(0.001, float(hv_b))

	var rate: float = heavy_b / heavy_a / 2.0
	rate = clampf(rate, 0.1, 0.9)
	var vec_a: float = vec * rate
	var vec_b: float = vec * (1.0 - rate)

	var a_touch: bool = get_original_touch_side(p1)
	var b_touch: bool = get_original_touch_side(p2)
	if a_touch and b_touch:
		vec_a = vec
		vec_b = vec
	elif a_touch:
		vec_a = 0.0
		vec_b = vec
	elif b_touch:
		vec_b = 0.0
		vec_a = vec

	return {"A": vec_a, "B": vec_b}


func is_original_target_hurt_ing(target) -> bool:
	if target == null:
		return false
	var action_name: String = str(target.get("current_action")) if target.get("current_action") != null else ""
	if action_name == "hurt" or action_name.begins_with("knock"):
		return true
	if target.get("in_hitstun") != null and as_bool(target.get("in_hitstun")):
		return true
	if target.get("hurt_fly_state") != null and int(target.get("hurt_fly_state")) != 0:
		return true
	return false


func can_start_catch(actor: Variant, target: Variant, left: bool, right: bool) -> bool:
	if left == right:
		return false
	if not node_can_ground_action_safe(actor) or not target is ManifestFighter:
		return false
	if is_original_target_hurt_ing(target):
		return false
	var facing_dir := get_node_facing(actor)
	var to_right: bool = actor.position.x < target.position.x
	if not (right and to_right and facing_dir == 1 or left and not to_right and facing_dir == -1):
		return false
	var source := get_original_fighter_body_rect(actor)
	var dest := get_original_fighter_body_rect(target)
	if not source.has_area() or not dest.has_area():
		return false
	if (source.position.x < dest.position.x) != (facing_dir == 1):
		return false
	var gap := dest.position.x - source.end.x if facing_dir == 1 else source.position.x - dest.end.x
	return gap < ORIGINAL_CATCH_MAX_GAP_X and absf(actor.position.y - target.position.y) < ORIGINAL_CATCH_MAX_GAP_Y


func clear_original_catch_target(actor: Variant) -> void:
	var target: Variant = caught_targets.get(actor)
	if is_instance_valid(target) and target.has_method("set_original_caught_by_throw"):
		target.set_original_caught_by_throw(false)
	caught_targets.erase(actor)


func play_character_timeline_sound(fighter: Variant, semantic: Dictionary, action_name: String, relative_frame: int) -> void:
	var char_id: String = get_fighter_character_id(fighter, "aizen")
	var sound_id: String = str(semantic.get("sound_id", ""))
	if sound_id == "" and str(semantic.get("sound_path", "")) == "":
		return

	# Step118：优先使用 manifest 中从原版 DOMSoundItem 推出的 sound_path。
	var sound_path: String = str(semantic.get("sound_path", ""))
	if sound_path != "" and (ResourceLoader.exists(sound_path) or FileAccess.file_exists(sound_path)):
		AudioManager.play_sfx(sound_path, -2.0)
		print("原版角色时间轴 soundName 触发 path=", sound_path, " char=", char_id, " action=", action_name, " frame=", relative_frame)
		return

	if AudioManager != null and AudioManager.has_method("play_character_sfx"):
		AudioManager.call("play_character_sfx", char_id, sound_id, -2.0)
	else:
		var fallback_path: String = "res://assets/sfx/" + char_id + "/" + sound_id + ".mp3"
		if ResourceLoader.exists(fallback_path) or FileAccess.file_exists(fallback_path):
			AudioManager.play_sfx(fallback_path, -2.0)
	print("原版角色时间轴 soundName 触发 char=", char_id, " action=", action_name, " frame=", relative_frame, " sound=", sound_id)


func play_original_timeline_asset_sound(sound_id: String, action_name: String, relative_frame: int) -> void:
	# FighterEffectCtrler.playSoundHit1/2:
	#   playSoundHit1() -> SoundCtrler.playAssetSound("se_hit1")
	#   playSoundHit2() -> SoundCtrler.playAssetSound("se_hit2")
	var mp3_path: String = "res://assets/sfx/effect/" + sound_id + ".mp3"
	if ResourceLoader.exists(mp3_path) or FileAccess.file_exists(mp3_path):
		AudioManager.play_sfx(mp3_path)
	else:
		# 如果用户没有覆盖 mp3 资源，则回落到当前已导出的 effect hit 声音。
		if sound_id == "se_hit1":
			AudioManager.play_effect_sfx("snd_kan1")
		elif sound_id == "se_hit2":
			AudioManager.play_effect_sfx("snd_kan2")
	print("原版 timeline hit sound 触发 action=", action_name, " frame=", relative_frame, " sound=", sound_id)


func play_original_walk_sound(action_name: String, relative_frame: int) -> void:
	if is_instance_valid(original_ghost_caster): return
	# FighterEffectCtrler.walk():
	#   非 ghostStep 时 playAssetSoundRandom("se_step1","se_step2","se_step3")
	var idx: int = 1 + int(randi() % 3)
	var sound_id: String = "se_step" + str(idx)
	var mp3_path: String = "res://assets/sfx/effect/" + sound_id + ".mp3"
	if ResourceLoader.exists(mp3_path) or FileAccess.file_exists(mp3_path):
		AudioManager.play_sfx(mp3_path, -8.0)
	else:
		print("原版 walk sound 缺资源：", sound_id)
	print("原版 walk sound 触发 action=", action_name, " frame=", relative_frame, " sound=", sound_id)


func play_original_slow_down_event(action_name: String, relative_frame: int, args: Array) -> void:
	# FighterEffectCtrler.slowDown(time) -> EffectCtrler.slowDown(1.5, time * 1000)。
	# EffectCtrler.slowDown(rate,time):
	#   GameCtrler.I.slow(rate)
	#   _renderAnimateGap = ceil(FPS_GAME / (30 / rate)) - 1
	#   _slowDownFrame = time * .001 * FPS_GAME；time==0 时不自动恢复。
	var time_sec: float = _raw_args_number(args, 0, 0.0)
	start_original_slow_down(ORIGINAL_SLOW_DEFAULT_RATE, time_sec)
	print("原版 slowDown 触发 action=", action_name, " frame=", relative_frame, " time=", time_sec, " rate=", ORIGINAL_SLOW_DEFAULT_RATE)


func play_original_slow_down_resume_event(action_name: String, relative_frame: int) -> void:
	resume_original_slow_down()
	print("原版 slowDownResume 触发 action=", action_name, " frame=", relative_frame)


func start_original_slow_down(rate: float, time_sec: float) -> void:
	var safe_rate: float = maxf(0.001, rate)
	original_slow_active = true
	original_slow_rate = safe_rate
	original_slow_has_auto_resume = time_sec > 0.0
	original_slow_time_left = maxf(0.0, time_sec)
	reset_original_animation_phase()
	apply_original_slow_runtime()


func resume_original_slow_down() -> void:
	if not original_slow_active and original_slow_rate == 1.0:
		return
	original_slow_active = false
	original_slow_rate = 1.0
	original_slow_time_left = 0.0
	original_slow_has_auto_resume = false
	reset_original_animation_phase()
	apply_original_slow_runtime()


func reset_original_animation_phase() -> void:
	# GameCtrler.setAnimateFPS resets its integer animation counter on slow/resume.
	for fighter in [p1,p2]:
		if is_instance_valid(fighter):
			fighter.frame_timer = 0.0
			fighter.movieclip_phase = 0.0


func update_original_slow_down(delta: float) -> void:
	# 原版 renderSlowDown() 每真实帧递减 _slowDownFrame，慢放自身不再被慢放。
	if not original_slow_active:
		return
	if not original_slow_has_auto_resume:
		return
	original_slow_time_left -= delta
	if original_slow_time_left <= 0.000001:
		resume_original_slow_down()


func get_original_slow_time_scale() -> float:
	if not original_slow_active:
		return 1.0
	return 1.0 / maxf(0.001, original_slow_rate)


func apply_original_slow_runtime() -> void:
	var slow_scale: float = get_original_slow_time_scale()
	_set_original_time_scale_on_node(p1, slow_scale)
	_set_original_time_scale_on_node(p2, slow_scale)
	_set_original_time_scale_on_node(p1_effect, slow_scale)
	_set_original_time_scale_on_node(p2_effect, slow_scale)
	_set_original_time_scale_on_node(common_effects, slow_scale)
	_set_original_time_scale_on_node(shadow_effects, slow_scale)
	_set_original_time_scale_on_node(bisha_effect, slow_scale)
	print("原版 GameCtrler.slow runtime scale=", slow_scale, " rate=", original_slow_rate, " active=", original_slow_active)


func _set_original_time_scale_on_node(node_value: Variant, slow_scale: float) -> void:
	if node_value == null:
		return
	if not (node_value is Node):
		return
	var n: Node = node_value as Node
	if n.has_method("set_original_time_scale"):
		n.call("set_original_time_scale", slow_scale)


func move_fighter_once_by_original_args(fighter: Variant, action_name: String, relative_frame: int, args: Array) -> void:
	# FighterCtrler.moveOnce(x,y): fighter.x += x * direct; fighter.y += y。
	if fighter == null:
		return
	var dx: float = _raw_args_number(args, 0, 0.0)
	var dy: float = _raw_args_number(args, 1, 0.0)
	var direct: int = get_node_facing(fighter)
	fighter.position.x += dx * float(direct)
	fighter.position.y += dy
	clamp_fighter_to_original_map_bounds(fighter)
	if fighter.has_method("set_air_state_from_position"):
		fighter.set_air_state_from_position()
	var fighter_label: String = str(fighter.name) if fighter is Node else "?"
	print("原版 moveOnce 触发 action=", action_name, " frame=", relative_frame, " fighter=", fighter_label, " delta=", Vector2(dx, dy), " new_pos=", fighter.position)


func move_p1_once_by_original_args(action_name: String, relative_frame: int, args: Array) -> void:
	move_fighter_once_by_original_args(p1, action_name, relative_frame, args)


func face_fighter_to_target(fighter: Variant, target: Variant, action_name: String, relative_frame: int, label_text: String) -> void:
	# FighterCtrler.setDirectToTarget(): fighter.direct = fighter.x > target.x ? -1 : 1。
	if fighter == null or target == null:
		return
	if fighter.has_method("set_facing"):
		var fighter_pos: Vector2 = get_node_ground_pos(fighter, P1_START_POS)
		var target_pos: Vector2 = get_node_ground_pos(target, P2_START_POS)
		fighter.set_facing(-1 if fighter_pos.x > target_pos.x else 1)
	print("原版 setDirectToTarget 触发 ", label_text, " action=", action_name, " frame=", relative_frame, " facing=", get_node_facing(fighter))


func face_p1_current_target(action_name: String, relative_frame: int) -> void:
	face_fighter_to_target(p1, p2, action_name, relative_frame, "P1")


func face_p2_current_target(action_name: String, relative_frame: int) -> void:
	face_fighter_to_target(p2, p1, action_name, relative_frame, "P2")


func set_fighter_cross_enabled(fighter: Variant, enabled: bool, action_name: String, relative_frame: int, label_text: String) -> void:
	# FighterCtrler.setCross(v): _fighter.isCross = v
	if fighter == null:
		return
	if fighter.has_method("set_cross_enabled"):
		fighter.set_cross_enabled(enabled)
	else:
		fighter.set_meta("original_is_cross", enabled)
	print("原版 setCross 触发 ", label_text, " action=", action_name, " frame=", relative_frame, " enabled=", enabled)


func set_p1_cross_enabled(enabled: bool, action_name: String, relative_frame: int) -> void:
	set_fighter_cross_enabled(p1, enabled, action_name, relative_frame, "P1")


func handle_original_just_hit_to_play_for_fighter(fighter: Variant, is_p2_actor: bool, action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	# FighterMcCtrler.justHitToPlay(hitId, label, returnIdleOnFail, continueWhenDefended)。
	var attack_id: String = str(semantic.get("attack_id", ""))
	var target_label: String = str(semantic.get("target_label", ""))
	var return_idle_on_fail: bool = semantic.get("return_idle_on_fail", false) == true
	var target_action: String = map_original_label_to_action(target_label)
	if target_action == "":
		target_action = target_label

	var last_id: String = p2_last_hit_vo_id if is_p2_actor else p1_last_hit_vo_id
	var last_action: String = p2_last_hit_action if is_p2_actor else p1_last_hit_action
	var matched: bool = attack_id != "" and last_id == attack_id and last_action == action_name
	print("原版 justHitToPlay 检查 actor=", "P2" if is_p2_actor else "P1", " action=", action_name, " frame=", relative_frame, " attack_id=", attack_id, " last=", last_id, "/", last_action, " matched=", matched, " target=", target_action)

	if matched and target_action != "" and fighter != null:
		fighter.play_action(target_action)
		if is_p2_actor:
			p2_last_hit_vo_id = ""
			p2_last_hit_action = ""
		else:
			p1_last_hit_vo_id = ""
			p1_last_hit_action = ""
	elif return_idle_on_fail and fighter != null and fighter.has_method("return_to_neutral_from_timeline"):
		fighter.return_to_neutral_from_timeline()


func handle_original_just_hit_to_play(action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	handle_original_just_hit_to_play_for_fighter(p1, false, action_name, relative_frame, semantic)


func move_fighter_to_target(fighter: Variant, target: Variant, offset_x_value: Variant, offset_y_value: Variant, auto_turn: bool) -> void:
	if fighter == null or target == null:
		return
	var target_pos: Vector2 = get_node_ground_pos(target, P2_START_POS)
	var has_x: bool = _original_number_is_present(offset_x_value)
	var has_y: bool = _original_number_is_present(offset_y_value)
	var offset_x: float = _nullable_number_to_float(offset_x_value, 0.0)
	var offset_y: float = _nullable_number_to_float(offset_y_value, 0.0)
	var direct: int = get_node_facing(fighter)

	if has_x:
		var fx: float = target_pos.x + offset_x * float(direct)
		if offset_x > 0.0:
			if target_pos.x < offset_x:
				fx = target_pos.x + offset_x
			elif target_pos.x > ORIGINAL_MAP_RIGHT - offset_x:
				fx = target_pos.x - offset_x
		fighter.position.x = fx

	if has_y:
		fighter.position.y = target_pos.y + offset_y

	clamp_fighter_to_original_map_bounds(fighter)
	if fighter.has_method("set_air_state_from_position"):
		fighter.set_air_state_from_position()
	if auto_turn and fighter.has_method("set_facing"):
		var new_direct: int = 1 if fighter.position.x < target_pos.x else -1
		fighter.set_facing(new_direct)
	var fighter_label: String = str(fighter.name) if fighter is Node else "?"
	print("原版 moveToTarget 触发 fighter=", fighter_label, " x=", offset_x_value, " y=", offset_y_value, " autoTurn=", auto_turn, " new_pos=", fighter.position)


func move_p1_to_current_target(offset_x_value: Variant, offset_y_value: Variant, auto_turn: bool) -> void:
	move_fighter_to_target(p1, p2, offset_x_value, offset_y_value, auto_turn)


func _original_number_is_present(value: Variant) -> bool:
	if value == null:
		return false
	if typeof(value) == TYPE_STRING:
		var s: String = str(value).strip_edges().to_lower()
		return s != "" and s != "null" and s != "nan"
	return true


func _original_args_number(args: Array, index: int, fallback: float = 0.0) -> float:
	if index < 0 or index >= args.size():
		return fallback
	return _nullable_number_to_float(args[index], fallback)


func _raw_args_number(args: Array, index: int, fallback: float = 0.0) -> float:
	# raw call 处理和 semantic 处理共用同一套 null/NaN 数值规则。
	return _original_args_number(args, index, fallback)


func play_original_shine_event(action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	# FighterEffectCtrler.shine(color=0xFFFFFF)：白色 alpha=0.3；非白色 alpha=0.2。
	# Aizen 时间轴中当前解析到的是 shine()，没有显式 color，因此使用白色 0.3。
	var color_value: int = int(semantic.get("color", 0xFFFFFF))
	var alpha: float = ORIGINAL_SHINE_WHITE_ALPHA if color_value == 0xFFFFFF else ORIGINAL_SHINE_COLORED_ALPHA
	# Step53：蓝染 I / W+I / S+I 的 timeline shine 在原版中由 ShineEffectView 以 ADD 混合并逐帧衰减。
	# 当前 Godot 只用全屏 ColorRect 近似，强度过高会把 XG_bs / XG_cbs 的白色边缘叠成块状闪光。
	# 对 super 系动作做限幅，保留闪屏感但不覆盖局部特效。
	if action_name.begins_with("super"):
		alpha = minf(alpha, 0.10)
	var r: float = float((color_value >> 16) & 0xFF) / 255.0
	var g: float = float((color_value >> 8) & 0xFF) / 255.0
	var b: float = float(color_value & 0xFF) / 255.0
	flash_shine(Color(r, g, b, alpha), ORIGINAL_SHINE_DURATION)
	print("原版 shine 触发 action=", action_name, " frame=", relative_frame, " color=", color_value, " alpha=", alpha)


func play_original_dash_effect(action_name: String, relative_frame: int) -> void:
	# FighterEffectCtrler.dash()：地面 doEffectById("dash", fighter.x, fighter.y, direct)，空中用 dash_air。
	# EffectModel.as 中 dash/dash_air 分别对应 XG_rush / XG_rush_air，二者声音均为 snd_dash_air。
	var is_air: bool = p1 != null and as_bool(p1.get("in_air"))
	var effect_id: String = "dash_air" if is_air else "dash"
	var dash_effect_origin: Vector2 = get_p1_original_dash_dust_origin()
	if common_effects != null and common_effects.has_method("play_dash_effect"):
		common_effects.play_dash_effect(dash_effect_origin, get_node_facing(p1), is_air)
		print("原版 dash effect 触发 action=", action_name, " frame=", relative_frame, " effect=", effect_id)
	elif _common_effect_exists(effect_id):
		common_effects.play_effect(effect_id, dash_effect_origin, get_node_facing(p1), 1.0, false)
		AudioManager.play_effect_sfx("snd_dash_air")
		print("原版 dash effect 触发 action=", action_name, " frame=", relative_frame, " effect=", effect_id)
	else:
		print("原版 dash effect 触发但资源未接入：", effect_id, " action=", action_name, " frame=", relative_frame)

func play_original_dash_effect_for_fighter(fighter: Variant, action_name: String, relative_frame: int) -> void:
	if fighter == null:
		return
	var is_air: bool = as_bool(fighter.get("in_air")) if fighter != null else false
	var dash_effect_origin: Vector2 = get_original_dash_dust_origin_for_fighter(fighter, P2_START_POS)
	var fighter_facing: int = get_node_facing(fighter)
	if common_effects != null and common_effects.has_method("play_dash_effect"):
		common_effects.play_dash_effect(dash_effect_origin, fighter_facing, is_air)
		print("原版 P2 dash effect 触发 action=", action_name, " frame=", relative_frame)
	elif _common_effect_exists("dash_air" if is_air else "dash"):
		common_effects.play_effect("dash_air" if is_air else "dash", dash_effect_origin, fighter_facing, 1.0, false)
		AudioManager.play_effect_sfx("snd_dash_air")


func _common_effect_exists(effect_id: String) -> bool:
	if common_effects == null:
		return false
	var manifest_value: Variant = common_effects.get("manifest")
	if typeof(manifest_value) != TYPE_DICTIONARY:
		return false
	var effects: Dictionary = (manifest_value as Dictionary).get("effects", {}) as Dictionary
	return effects.has(effect_id)


func handle_original_movement_event_for_fighter(fighter: Variant, action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	var method_name: String = str(semantic.get("method", ""))
	var args: Array = semantic.get("args", []) as Array
	match method_name:
		"move":
			var vx: float = _original_args_number(args, 0, 0.0) * float(get_node_facing(fighter)) * 30.0
			var vy: float = _original_args_number(args, 1, 0.0) * 30.0
			_apply_original_velocity_for_fighter(fighter, vx, vy)
		"movePercent":
			var vx_percent: float = fighter.move_speed * _original_args_number(args, 0, 0.0) * float(get_node_facing(fighter))
			var vy_percent: float = fighter.move_speed * _original_args_number(args, 1, 0.0)
			_apply_original_velocity_for_fighter(fighter, vx_percent, vy_percent)
		"damping":
			var damping_x: float = absf(_original_args_number(args, 0, 0.0)) * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
			_apply_original_damping_for_fighter(fighter, damping_x)
			fighter.flash_vertical_damping = absf(_original_args_number(args, 1, 0.0)) * ORIGINAL_FPS * ORIGINAL_GAME_RENDER_FPS
		"dampingPercent":
			var damping_percent_x: float = absf(fighter.move_speed * _original_args_number(args, 0, 0.0)) * ORIGINAL_GAME_RENDER_FPS
			_apply_original_damping_for_fighter(fighter, damping_percent_x)
			fighter.flash_vertical_damping = absf(fighter.move_speed * _original_args_number(args, 1, 0.0)) * ORIGINAL_GAME_RENDER_FPS
		_:
			print("原版 movement 事件暂未接入 actor generic action=", action_name, " frame=", relative_frame, " data=", semantic)


func handle_original_dash_or_stop_event_for_fighter(fighter: Variant, action_name: String, relative_frame: int, semantic: Dictionary) -> void:
	var method_name: String = str(semantic.get("method", ""))
	var args: Array = semantic.get("args", []) as Array
	match method_name:
		"dash":
			var speed_plus: float = _original_args_number(args, 0, 3.0)
			if fighter != null and fighter.has_method("apply_original_dash_motion"):
				fighter.apply_original_dash_motion(speed_plus)
		"dashStop":
			var lose_percent: float = _original_args_number(args, 0, 0.5)
			if fighter != null and fighter.has_method("apply_original_dash_stop"):
				fighter.apply_original_dash_stop(lose_percent)
		"stopMove":
			if fighter != null and fighter.has_method("stop_original_motion"):
				fighter.stop_original_motion()
		_:
			print("原版 dash_or_stop 事件暂未接入 actor generic action=", action_name, " frame=", relative_frame, " data=", semantic)


func _apply_original_velocity_for_fighter(fighter: Variant, vx: float, vy: float) -> void:
	if fighter == null:
		return
	if fighter.has_method("set_original_velocity"):
		fighter.set_original_velocity(vx, vy)


func _apply_original_damping_for_fighter(fighter: Variant, damping_x: float) -> void:
	if fighter == null:
		return
	if fighter.has_method("set_original_damping"):
		fighter.set_original_damping(damping_x)


func get_original_swf_effect_origin(node: Variant, fallback_pos: Vector2) -> Vector2:
	# 原版 SWF 的 EffectCtrler / addAttacker 使用 FighterMain.x/y 注册点。
	# 当前 Godot ManifestFighter.position 不是这个注册点，而是 centered PNG 的节点原点。
	# Step26 用 mc_023 idle 的真实人物底部 Matrix 反推注册点，避免 Step25 直接对齐脚底导致特效过低。
	var pos: Vector2 = get_node_ground_pos(node, fallback_pos)
	return Vector2(pos.x, pos.y + ORIGINAL_SWF_EFFECT_Y_FROM_GODOT_ORIGIN)


func get_p1_original_effect_origin() -> Vector2:
	return get_original_swf_effect_origin(p1, P1_START_POS)


func get_original_dash_dust_origin_for_fighter(fighter: Variant, fallback_pos: Vector2) -> Vector2:
	# 原版 FighterEffectCtrler.dash() 在 fighter.x / fighter.y 播放 XG_rush；
	# 当前导出的 XG_rush 是 800x600 画布，烟尘 bbox 底部约为纹理中心 +7px。
	var pos: Vector2 = get_node_ground_pos(fighter, fallback_pos)
	return Vector2(pos.x, pos.y + ORIGINAL_DASH_EFFECT_Y_FROM_GODOT_ORIGIN)


func get_p1_original_dash_dust_origin() -> Vector2:
	return get_original_dash_dust_origin_for_fighter(p1, P1_START_POS)


func get_p2_original_effect_origin() -> Vector2:
	return get_original_swf_effect_origin(p2, P2_START_POS)


func get_p1_target_original_effect_origin() -> Vector2:
	# 当前 Demo 只有 P2 作为 currentTarget。
	return get_p2_original_effect_origin()


func get_p2_target_original_effect_origin() -> Vector2:
	# 2P 接入后，P2 的 currentTarget 固定为 P1。
	return get_p1_original_effect_origin()


func get_original_swf_effect_hit_rect(hit_rect: Rect2, _hit_vo: Dictionary = {}) -> Rect2:
	return Rect2(hit_rect.position + Vector2(0.0, ORIGINAL_FIGHTER_FOOT_OFFSET_Y), hit_rect.size)


func play_p1_effect(effect_name: String, offset: Vector2, effect_scale: float = 1.0) -> void:
	if p1 == null:
		return

	if p1_effect == null:
		return

	var pos: Vector2 = p1.position + offset
	p1_effect.play_effect(effect_name, pos, get_node_facing(p1), effect_scale)


func get_p1_target_ground_pos() -> Vector2:
	# 对应原版 FighterMain.getCurrentTarget()。
	# 当前课程 Demo 只有 P1 蓝染与 P2 蓝染，因此 currentTarget 固定为 P2。
	return get_node_ground_pos(p2, P2_START_POS)


func _reset_active_attacker_state() -> void:
	active_attacker_follow_target = false
	active_attacker_effect_name = ""
	active_attacker_offset = Vector2.ZERO
	active_attacker_original_origin = Vector2.ZERO
	active_attacker_facing = 1
	active_attacker_has_hit = false



func align_original_skill_effect_height(effect_name: String, origin: Vector2, reference_ground: Vector2, target_offset: Vector2 = Vector2.ZERO) -> Vector2:
	# Step22-24：技能特效高度严格按原版 SWF 时间轴的世界 y 语义对齐。
	# bsmc: addAttacker("bsmc", {y:{followTarget:true, offset:-25}}) -> currentTarget.y - 25。
	# zh3mc: addAttacker("zh3mc", {applyG:false}) -> 创建时以施放者 fighter 原点为 y。
	# bisha: 仍由 super_effect_start 中 world_to_screen(p1.position + Vector2(0,-50)) 处理。
	var aligned: Vector2 = origin
	match effect_name:
		"bsmc":
			aligned.y = reference_ground.y + target_offset.y
		"zh3mc":
			aligned.y = reference_ground.y + target_offset.y
		_:
			pass
	return aligned

func _attacker_visual_position_from_origin() -> Vector2:
	# Step10：EffectPlayer 根据 aizen_effect_manifest.json 的 visual_offset 移动 Sprite2D。
	# BattlePlaceholder 中的 EffectPlayer Node2D 位置必须保持为原版 FighterAttacker 世界原点。
	return active_attacker_original_origin


func play_p1_attacker_at_target(effect_name: String, target_offset: Vector2, effect_scale: float = 1.0) -> void:
	if p1 == null:
		return

	if p1_effect == null:
		return

	# 对应原版 addAttacker("bsmc", {x:{followTarget:true,offset:0}, y:{followTarget:true,offset:-25}})。
	# original_origin 是 FighterAttacker 的世界原点；FFDec PNG 视觉注册点由 EffectPlayer / manifest 处理。
	active_attacker_follow_target = true
	active_attacker_effect_name = effect_name
	active_attacker_offset = target_offset
	var target_origin: Vector2 = get_p1_target_original_effect_origin()
	active_attacker_original_origin = align_original_skill_effect_height(effect_name, target_origin + target_offset, target_origin, target_offset)
	active_attacker_facing = get_node_facing(p1)
	active_attacker_has_hit = false

	p1_effect.play_effect(effect_name, _attacker_visual_position_from_origin(), active_attacker_facing, effect_scale)


func play_p1_attacker_at_self(effect_name: String, self_offset: Vector2, effect_scale: float = 1.0) -> void:
	if p1 == null:
		return

	if p1_effect == null:
		return

	# 对应原版 addAttacker("zh3mc", {applyG:false})：创建时以当前 fighter 原点为 attacker 原点，
	# 后续不 follow fighter / currentTarget。视觉偏移由 EffectPlayer / manifest 处理。
	active_attacker_follow_target = false
	active_attacker_effect_name = effect_name
	active_attacker_offset = self_offset
	var caster_origin: Vector2 = get_p1_original_effect_origin()
	active_attacker_original_origin = align_original_skill_effect_height(effect_name, caster_origin + self_offset, caster_origin, self_offset)
	active_attacker_facing = get_node_facing(p1)
	active_attacker_has_hit = false

	p1_effect.play_effect(effect_name, active_attacker_original_origin, active_attacker_facing, effect_scale, true)


func get_p2_target_ground_pos() -> Vector2:
	# P2 currentTarget 固定为 P1。
	return get_node_ground_pos(p1, P1_START_POS)


func _reset_p2_active_attacker_state() -> void:
	p2_active_attacker_follow_target = false
	p2_active_attacker_effect_name = ""
	p2_active_attacker_offset = Vector2.ZERO
	p2_active_attacker_original_origin = Vector2.ZERO
	p2_active_attacker_facing = -1
	p2_test_attack_has_hit = false
	p2_test_attack_key = ""


func _p2_attacker_visual_position_from_origin() -> Vector2:
	return p2_active_attacker_original_origin


func play_p2_attacker_at_target(effect_name: String, target_offset: Vector2, effect_scale: float = 1.0) -> void:
	if p2 == null or p2_effect == null:
		return
	p2_active_attacker_follow_target = true
	p2_active_attacker_effect_name = effect_name
	p2_active_attacker_offset = target_offset
	var target_origin: Vector2 = get_p2_target_original_effect_origin()
	p2_active_attacker_original_origin = align_original_skill_effect_height(effect_name, target_origin + target_offset, target_origin, target_offset)
	p2_active_attacker_facing = get_node_facing(p2)
	p2_test_attack_has_hit = false
	p2_effect.play_effect(effect_name, _p2_attacker_visual_position_from_origin(), p2_active_attacker_facing, effect_scale)


func play_p2_attacker_at_self(effect_name: String, self_offset: Vector2, effect_scale: float = 1.0) -> void:
	if p2 == null or p2_effect == null:
		return
	p2_active_attacker_follow_target = false
	p2_active_attacker_effect_name = effect_name
	p2_active_attacker_offset = self_offset
	var caster_origin: Vector2 = get_p2_original_effect_origin()
	p2_active_attacker_original_origin = align_original_skill_effect_height(effect_name, caster_origin + self_offset, caster_origin, self_offset)
	p2_active_attacker_facing = get_node_facing(p2)
	p2_test_attack_has_hit = false
	p2_effect.play_effect(effect_name, p2_active_attacker_original_origin, p2_active_attacker_facing, effect_scale, true)


func update_p2_attacker_follow_target() -> void:
	if not p2_active_attacker_follow_target:
		return
	if p2_effect == null:
		_reset_p2_active_attacker_state()
		return
	if not p2_effect.playing or p2_effect.current_effect != p2_active_attacker_effect_name:
		_reset_p2_active_attacker_state()
		return
	var target_origin: Vector2 = get_p2_target_original_effect_origin()
	p2_active_attacker_original_origin = align_original_skill_effect_height(p2_active_attacker_effect_name, target_origin + p2_active_attacker_offset, target_origin, p2_active_attacker_offset)
	p2_effect.position = _p2_attacker_visual_position_from_origin()


func update_attacker_follow_target() -> void:
	if not active_attacker_follow_target:
		return

	if p1_effect == null:
		_reset_active_attacker_state()
		return

	if not p1_effect.playing or p1_effect.current_effect != active_attacker_effect_name:
		_reset_active_attacker_state()
		return

	# 对应原版 FighterAttacker.renderFollowTarget():
	# x = target.x + offsetX * direct; y = target.y + offsetY。
	# 这里更新的是 original_origin；视觉修正仍然只作用于 FFDec PNG 画布。
	var target_origin: Vector2 = get_p1_target_original_effect_origin()
	active_attacker_original_origin = align_original_skill_effect_height(active_attacker_effect_name, target_origin + active_attacker_offset, target_origin, active_attacker_offset)
	p1_effect.position = _attacker_visual_position_from_origin()

func original_contact_tick(fighter: Node2D) -> bool:
	# Main sprites move at 60 Hz; GameMainLogic checks attacks at 30 Hz only.
	return fighter.original_root_animation_stepped or (fighter.original_animation_stopped and fighter.movieclip_phase < 0.000001)

extends "res://scripts/character/EffectPlayer.gd"

# FighterAttacker advances its MovieClip at 30 Hz and its velocity at 60 Hz.
signal check_contact
signal swing(sound_id: String)
signal native_shine(color: int)
var native_params: Dictionary = {}
var native_scale_y := 1.0
var original_attacking := true

var fighter: Node2D
var target: Node2D
var spawn_tick: int
var action: String
var last_hit_key := ""
var time_left_over := 0.0
var ticks := 0
var velocity := 0.0
var damping := 0.0
var gravity := 0.0
var floor_y := 0.0
var foot_offset := 0.0
var stage_platforms: Array[Rect2] = []
var platform_contact := -1

func spawn(template, caster: Node2D, effect_name: String, origin: Vector2, direction: int, ground: float, foot_offset_y: float) -> void:
	fighter = caster
	spawn_tick = Engine.get_process_frames()
	action = caster.get("current_action")
	floor_y = ground
	foot_offset = foot_offset_y
	stage_platforms.assign(caster.get_stage_platforms())
	platform_contact = -1
	manifest = template.manifest
	manifest_base_dir = template.manifest_base_dir
	ensure_sprite()
	set_process(false)
	play_effect(effect_name, origin, direction)
	# The parent inserts the child before the same native animation tick.
	frame_index = 1
	apply_gravity_tick()
	update_frame()
	apply_frame_script()

func apply_gravity_tick() -> void:
	# GameLogic.isInAir runs for FighterAttacker before applayG, including
	# attackers with applyG=false. Gravity is separate from setVelocity.y.
	if position.y > floor_y - 12.0:
		position.y = floor_y
		gravity = 4.0
		return
	var contact := find_platform_contact()
	if contact >= 0:
		position.y = stage_platforms[contact].position.y
		gravity = 4.0
		return
	if (not native_params.is_empty() and not native_params.get("applyG",true)) or (native_params.is_empty() and current_effect in ["cbsmc","bsmc","zh3mc"]):
		gravity = 0.0
		return
	gravity = minf(gravity + 0.6, 12.0)
	position.y += gravity * 0.5

func find_platform_contact() -> int:
	# Native _floorContact retains one FloorVO; losing that floor returns
	# airborne for one tick before looking for another segment.
	if platform_contact >= 0 and platform_contact < stage_platforms.size():
		if touches_platform(stage_platforms[platform_contact]): return platform_contact
		platform_contact = -1
		return -1
	for i in stage_platforms.size():
		if touches_platform(stage_platforms[i]):
			platform_contact = i
			return i
	return -1

func touches_platform(platform: Rect2) -> bool:
	return position.x > platform.position.x and position.x < platform.end.x and absf(position.y-platform.position.y) < 5.0

func advance(delta: float, skipped_by_removal: bool = false) -> void:
	if spawn_tick == Engine.get_process_frames():
		check_contact.emit()
		return
	time_left_over += delta
	while playing and time_left_over + 0.00000001 >= 1.0 / 60.0:
		time_left_over -= 1.0 / 60.0
		ticks += 1
		if skipped_by_removal:
			skipped_by_removal = false
			continue
		apply_gravity_tick()
		position.x += velocity * 0.5
		velocity = move_toward(velocity, 0.0, damping)
		if current_effect == "bsmc" and is_instance_valid(target):
			position = target.position + Vector2(0,-25)
		if ticks % 2 == 0:
			frame_index += 1
			var frames: Array = manifest.effects[current_effect].frames
			if frame_index >= frames.size() - 2:
				stop_effect()
				return
			update_frame()
			apply_frame_script()
		check_contact.emit()

func apply_frame_script() -> void:
	if manifest.effects[current_effect].get("native_controller",false):
		for event: Dictionary in manifest.effects[current_effect].get("events",[]):
			if int(event.relative_frame) != frame_index: continue
			for call: Dictionary in event.get("calls",[]):
				var args: Array = call.get("args",[])
				match str(call.get("method","")):
					"soundName": play_native_sound(str(call.sound_path))
					"endAct": original_attacking = false
					"playSoundHit1": swing.emit("se_hit1")
					"playSoundHit2": swing.emit("se_hit2")
					"shine": native_shine.emit(int(str(args[0]).hex_to_int()) if args.size()>0 else 0xffffff)
		return
	# mc_0035 and mc_0034 start independently, five parent frames apart.
	if current_effect != "kj2mc" and current_effect != "kj2mc2":
		return
	if frame_index == 1:
		velocity = 15.0 * facing
	if current_effect == "kj2mc":
		if frame_index == 6:
			damping = 2.0
			swing.emit("se_hit1")
		elif frame_index == 13:
			swing.emit("se_hit2")
	elif frame_index == 14:
		damping = 4.0
		swing.emit("se_hit2")


func _apply_effect_registration(effect: Dictionary) -> void:
	super._apply_effect_registration(effect)
	sprite.position.y *= native_scale_y
	sprite.scale.y *= native_scale_y
	var parts: Array = effect.get("flash_layers",{}).get(str(frame_index),[])
	sprite.visible = parts.is_empty()
	if not parts.is_empty() and flash_layers == null:
		flash_layers = preload("res://scripts/character/FlashPoseLayers.gd").new()
		add_child(flash_layers)
	if flash_layers != null:
		flash_layers.position = Vector2(0,foot_offset)
		flash_layers.scale.y = native_scale_y
		flash_layers.show_layers(parts,manifest_base_dir,facing)
	# Contact uses the battle's logical floor. The flattened character artwork has its
	# feet below that node; child MovieClips use their Flash origin on the visible floor.
	sprite.position.y += foot_offset

var flash_layers: Node2D

func play_native_sound(path: String) -> void:
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.stream = load(path)
	player.bus = "SFX"
	player.finished.connect(player.queue_free)
	player.play()

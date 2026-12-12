extends "res://scripts/character/EffectPlayer.gd"

# Original Bullet.as: 60 Hz movement, 30 Hz labels and fixed construction bounds.
var fighter: Node2D
var target: Node2D
var arena: Node
var hit_id := ""
var attack_action := ""
var velocity := Vector2(5,0)
var acceleration := Vector2.ZERO
var minimum := Vector2(-999,-999)
var maximum := Vector2(999,999)
var hit_velocity := Vector2(NAN,NAN)
var local_area := Rect2()
var hit_points := 100.0
var hit_points_max := 100.0
var hits_left := -1
var hold_ticks := -1
var stopped := false
var hit_enabled := true
var labels: Dictionary = {}
var clock := 0.0
var animation_clock := 0.0
var spawned_tick := -1
var scale_xy := Vector2.ONE
var pose_layers: Node2D

func spawn(battle: Node, owner_fighter: Node2D, template: Node, key: String, config: Dictionary, data: Dictionary) -> void:
	arena = battle
	fighter = owner_fighter
	target = fighter.opponent
	attack_action = fighter.current_action
	hit_id = key.trim_suffix("atm")
	manifest = template.manifest
	manifest_base_dir = template.manifest_base_dir
	labels = manifest.effects[key].get("labels",{})
	facing = fighter.facing
	for axis in ["x","y"]:
		var index := 0 if axis == "x" else 1
		var value: Variant = config.get(axis, 5 if index == 0 else 0)
		if value is Dictionary:
			velocity[index] = float(value.get("start",velocity[index]))
			acceleration[index] = float(value.get("add",0))*2.0
			minimum[index] = float(value.get("min",-999))
			maximum[index] = float(value.get("max",999))
			hit_velocity[index] = float(value.get("hit",NAN))
		else: velocity[index] = float(value)
	velocity.x *= facing
	acceleration.x *= facing
	hit_velocity.x *= facing
	hits_left = int(config.get("hits",-1))
	hold_ticks = roundi(float(config.get("hold",-1))*60.0)
	hit_points = float(config.get("hp",100))
	hit_points_max = hit_points
	var matrix: Dictionary = data.instance_matrix
	var registration: Array = fighter.manifest.clip_offset
	scale_xy = Vector2(float(matrix.get("a",1)),float(matrix.get("d",1)))
	var bounds: Array = manifest.effects[key].native_bounds
	local_area = Rect2(float(bounds[0])*scale_xy.x,float(bounds[1])*scale_xy.y,float(bounds[2])*scale_xy.x,float(bounds[3])*scale_xy.y)
	var origin: Vector2 = fighter.position + Vector2(float(matrix.tx)*facing+float(registration[0]),float(matrix.ty)+float(registration[1]))
	ensure_sprite()
	set_process(false)
	play_effect(key,origin,facing)
	# The original live sprite vector renders an inserted bullet in this same pass.
	animation_clock = 1.0/60.0
	spawned_tick = Engine.get_process_frames()

func area() -> Rect2:
	return arena.make_directed_rect(position,local_area,facing)

func advance(delta: float) -> void:
	clock += delta
	while playing and clock + 0.00000001 >= 1.0/60.0:
		clock -= 1.0/60.0
		if not stopped:
			position += velocity*0.5
			velocity += acceleration*0.5
			velocity.x = clampf(velocity.x*facing,minimum.x,maximum.x)*facing
			velocity.y = clampf(velocity.y,minimum.y,maximum.y)
			if hold_ticks > 0:
				hold_ticks -= 1
				if hold_ticks == 0:
					if labels.has("timeout"): frame_index = int(labels.timeout)
					else: stop_effect(); return
			if position.y > arena.GROUND_Y:
				register_hit(null)
			elif position.x < arena.ORIGINAL_MAP_LEFT-20 or position.x > arena.ORIGINAL_MAP_RIGHT+20:
				stop_effect(); return
		animation_clock += 1.0/60.0
		if animation_clock + 0.00000001 >= 1.0/30.0:
			animation_clock -= 1.0/30.0
			frame_index += 1
			if labels.get("loop",-1) == frame_index: frame_index = int(labels.get("loop_start",0))
			elif labels.get("remove",-1) == frame_index or frame_index >= manifest.effects[current_effect].frames.size()-2:
				stop_effect(); return
			elif labels.get("hit_over",-1) == frame_index: hit_enabled = false
			update_frame()
			arena.check_original_projectile_contact(self)

func register_hit(victim: Node2D) -> void:
	if hits_left != -1:
		hits_left -= 1
		if hits_left <= 0: finish_hit()
	if is_instance_valid(victim):
		if victim.position.x <= arena.ORIGINAL_MAP_LEFT+10.001 or victim.position.x >= arena.ORIGINAL_MAP_RIGHT-10.001:
			for i in 2:
				if is_nan(hit_velocity[i]): hit_velocity[i] = velocity[i]
				hit_velocity[i] = 0.0 if absf(hit_velocity[i]) < 1 else hit_velocity[i]/2.0
		for i in 2:
			if not is_nan(hit_velocity[i]): velocity[i] = hit_velocity[i]

func finish_hit() -> void:
	if not stopped and labels.has("hit"):
		frame_index = int(labels.hit)
		update_frame()
	stopped = true
	hit_enabled = false

func _apply_effect_registration(effect: Dictionary) -> void:
	super._apply_effect_registration(effect)
	sprite.position *= scale_xy
	sprite.scale *= scale_xy
	sprite.position.y += arena.ORIGINAL_FIGHTER_FOOT_OFFSET_Y
	var parts: Array = effect.get("flash_layers",{}).get(str(frame_index),[])
	sprite.visible = parts.is_empty()
	if not parts.is_empty() and pose_layers == null:
		pose_layers = preload("res://scripts/character/FlashPoseLayers.gd").new()
		add_child(pose_layers)
	if pose_layers != null:
		pose_layers.position.y = arena.ORIGINAL_FIGHTER_FOOT_OFFSET_Y
		pose_layers.scale = scale_xy
		pose_layers.show_layers(parts,manifest_base_dir,facing)

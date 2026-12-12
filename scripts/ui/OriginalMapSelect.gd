extends Control

const BASE := "res://assets/ui/map_select/"
const SELECT_BASE := "res://assets/ui/select/"
var maps: Array = []
var cursor_index := 0
var transitioning := false
var ready_for_input := false
var preview: TextureRect
var title: Label
var background: Sprite2D
var panel: Control
var background_data: Dictionary
var background_textures: Array[Texture2D] = []
var animated_parts: Array = []
var elapsed := 0.0
var held_delay := 0.0

func _ready() -> void:
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	maps=JSON.parse_string(FileAccess.get_file_as_string(BASE+"catalog.json"))
	background_data=JSON.parse_string(FileAccess.get_file_as_string(SELECT_BASE+"manifest.json")).effects.background
	for path in background_data.frames: background_textures.append(load(SELECT_BASE+str(path)))
	background=Sprite2D.new()
	add_child(background)
	panel=Control.new()
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	panel.pivot_offset=Vector2(400,300)
	add_child(panel)
	var frame=JSON.parse_string(FileAccess.get_file_as_string(BASE+"map_select_frame/manifest.json"))
	# MapSelectUI uses bg.width, not the bounds including the arrow clips.
	var origin:=Vector2((800.0-float(frame.geometry.bg.width))/2.0,150)
	add_native_panel("map_select_frame",origin)
	preview=TextureRect.new()
	preview.position=origin+Vector2(float(frame.geometry.ct.x)-2.0,float(frame.geometry.ct.y))
	preview.size=Vector2(450,240)
	preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	preview.mouse_filter=Control.MOUSE_FILTER_IGNORE
	panel.add_child(preview)
	add_native_panel("map_select_text",Vector2(308.5,533))
	title=Label.new()
	title.position=Vector2(308.5,533)
	title.size=Vector2(183,32)
	title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size",14)
	title.add_theme_constant_override("outline_size",3)
	panel.add_child(title)
	for name in ["left_arrow","right_arrow","kuang"]:
		var r: Array=frame.geometry[name].bounds
		var region:=Control.new()
		region.name=name+"_hit_region"
		region.position=origin+Vector2(float(r[0]),float(r[1]))
		region.size=Vector2(float(r[2]),float(r[3]))
		region.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
		panel.add_child(region)
		region.mouse_entered.connect(func(): AudioManager.snd_select())
		region.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
				if not ready_for_input or transitioning: return
				if name=="left_arrow": move_selection(-1)
				elif name=="right_arrow": move_selection(1)
				else: confirm_selection())
	var hint:=Label.new()
	hint.position=Vector2(100,575)
	hint.size=Vector2(600,20)
	hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size",12)
	hint.add_theme_constant_override("outline_size",3)
	hint.text="A/D 或 ←/→ 切换　J / 1 / Enter 确认　K / 2 / Esc 返回"
	panel.add_child(hint)
	AudioManager.play_music("res://assets/bgm/select.mp3")
	refresh_ui()
	panel.scale=Vector2.ZERO
	var tween:=create_tween()
	tween.tween_property(panel,"scale",Vector2.ONE,0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.finished.connect(func(): ready_for_input=true)

func add_native_panel(folder: String, origin: Vector2) -> void:
	var layers: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(BASE+folder+"/manifest.json")).layers
	var ordered: Array=layers.keys()
	ordered.sort_custom(func(a,b): return int(layers[a].get("order",0))<int(layers[b].get("order",0)))
	for key in ordered:
		var data: Dictionary=layers[key]
		var sprite:=Sprite2D.new()
		var images: Array[Texture2D]=[]
		for path in data.frames: images.append(load(BASE+folder+"/"+str(path)))
		var pose: Array=data.pixel_offsets["0"]
		sprite.texture=images[0]
		sprite.position=origin+Vector2(float(pose[0]),float(pose[1]))
		sprite.scale=Vector2.ONE*float(pose[2])
		panel.add_child(sprite)
		animated_parts.append({"sprite":sprite,"textures":images,"data":data,"origin":origin})

func refresh_ui() -> void:
	cursor_index=posmod(cursor_index,maps.size())
	preview.texture=load(str(maps[cursor_index].preview))
	title.text=str(maps[cursor_index].name)

func move_selection(direction: int) -> void:
	if transitioning: return
	cursor_index=posmod(cursor_index+direction,maps.size())
	held_delay=0.25
	AudioManager.snd_select()
	refresh_ui()

func confirm_selection() -> void:
	if transitioning: return
	transitioning=true
	var chosen: Dictionary=maps[cursor_index]
	# Uniform choice over the actual stages; the random entry is never a battle map.
	if chosen.id=="random": chosen=maps[randi_range(1,maps.size()-1)]
	GameData.selected_map=str(chosen.id)
	AudioManager.snd_confirm()
	get_tree().change_scene_to_file("res://scenes/ui/LoadingScene.tscn")

func cancel_selection() -> void:
	if transitioning: return
	transitioning=true
	AudioManager.snd_select()
	get_tree().change_scene_to_file("res://scenes/ui/CharacterSelect.tscn")

func _input(event: InputEvent) -> void:
	# Mouse events must reach the arrow/preview GUI controls.
	if not (event is InputEventKey or event is InputEventAction): return
	if not ready_for_input or transitioning: return
	if event is InputEventAction and event.pressed:
		match event.action:
			"ui_left": move_selection(-1)
			"ui_right": move_selection(1)
			"ui_accept": confirm_selection()
			"ui_cancel": cancel_selection()
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: Key=event.physical_keycode if event.physical_keycode else event.keycode
		match code:
			KEY_A,KEY_LEFT: move_selection(-1)
			KEY_D,KEY_RIGHT: move_selection(1)
			KEY_J,KEY_1,KEY_KP_1,KEY_ENTER,KEY_KP_ENTER: confirm_selection()
			KEY_K,KEY_2,KEY_KP_2,KEY_ESCAPE: cancel_selection()
	if is_inside_tree(): get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	elapsed+=delta
	for part in animated_parts:
		var frame: int=int(elapsed*float(part.data.fps))%part.textures.size()
		var placement: Array=part.data.pixel_offsets[str(frame)]
		part.sprite.texture=part.textures[frame]
		part.sprite.position=part.origin+Vector2(float(placement[0]),float(placement[1]))
		part.sprite.scale=Vector2.ONE*float(placement[2])
	var index: int=int(elapsed*30)%background_textures.size()
	var pose: Array=background_data.pixel_offsets[str(index)]
	background.texture=background_textures[index]
	background.position=Vector2(float(pose[0]),float(pose[1]))
	background.scale=Vector2.ONE*float(pose[2])
	held_delay-=delta
	if not ready_for_input or transitioning or held_delay>0: return
	var left:=Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)
	var right:=Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)
	if left!=right:
		move_selection(-1 if left else 1)
		held_delay=0.12

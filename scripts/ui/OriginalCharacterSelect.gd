extends Control

const Assist = preload("res://scripts/character/OriginalAssist.gd")
const BASE := "res://assets/ui/select/"
const FighterIds := ["aizen","naruto","sasuke"]
var characters := [{"id":"aizen","name":"蓝染"},{"id":"naruto","name":"普通鸣人"},{"id":"sasuke","name":"普通佐助"}]
var data: Dictionary
var choosing_assist := false
var selecting_player := 1
var cursors := [0,1]
var confirmed := [false,false]
var p1_selected := -1
var p2_selected := -1
var cursor_index: int:
	get: return cursors[selecting_player-1]
	set(value): cursors[selecting_player-1] = clampi(value,0,option_count()-1)
var info_label: Label
var item_nodes: Array = []
var grid: Control
var cells: Dictionary = {}
var selectors: Array[Sprite2D] = []
var banners: Array[TextureRect] = []
var labels: Array[Label] = []
var player_status: Array[Label] = []
var textures: Dictionary = {}
var background: Sprite2D
var elapsed := 0.0
var confirm_age := [0.0,0.0]
var held_delay := [0.0,0.0]
var transitioning := false

func _ready() -> void:
	cursors=[maxi(0,FighterIds.find(GameData.p1_character)),maxi(0,FighterIds.find(GameData.p2_character))]
	data = JSON.parse_string(FileAccess.get_file_as_string(BASE+"manifest.json"))
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	AudioManager.play_music("res://assets/bgm/select.mp3")
	background = Sprite2D.new()
	add_child(background)
	apply_pose(background,"background",0)
	info_label = make_label(Vector2(100,69),Vector2(600,27),20)
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grid = Control.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grid)
	for p in 2:
		var cursor := Sprite2D.new()
		cursor.z_index = 10+p
		add_child(cursor)
		selectors.append(cursor)
		var panel := Sprite2D.new()
		add_child(panel)
		apply_pose(panel,"selected_p1" if p==0 else "selected_p2",0,Vector2(10 if p==0 else 535,520))
		var banner := TextureRect.new()
		banner.position=Vector2(15 if p==0 else 540,525)
		banner.size=Vector2(245,62)
		banner.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		banner.stretch_mode=TextureRect.STRETCH_SCALE
		banner.flip_h = p==1
		banner.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var mask := ShaderMaterial.new()
		mask.shader=preload("res://scripts/ui/SelectionBanner.gdshader")
		mask.set_shader_parameter("reverse",p==1)
		banner.material=mask
		add_child(banner)
		banners.append(banner)
		var name_label := make_label(Vector2(22 if p==0 else 548,562),Vector2(230,22),15)
		name_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT if p==0 else HORIZONTAL_ALIGNMENT_LEFT
		labels.append(name_label)
		var state := make_label(Vector2(12 if p==0 else 535,496),Vector2(253,22),14)
		state.add_theme_color_override("font_color",Color("69aaff") if p==0 else Color("ffca51"))
		player_status.append(state)
	var hint := make_label(Vector2(270,525),Vector2(260,70),12)
	hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	hint.text="P1：WASD 移动 · J 确认 · K 返回\nP2：方向键 · 1 确认 · 2 返回\nEnter 确认当前玩家 · Esc 返回\n灰色头像暂未接入战斗"
	build_grid()
	refresh_ui()

func make_label(pos: Vector2, dimensions: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position=pos
	label.size=dimensions
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_constant_override("outline_size",4)
	add_child(label)
	return label

func texture(path: String) -> Texture2D:
	if not textures.has(path):
		textures[path] = load(path) if ResourceLoader.exists(path) else null
	return textures[path]

func apply_pose(sprite: Sprite2D, key: String, index: int, origin: Vector2 = Vector2.ZERO) -> void:
	var effect: Dictionary=data.effects[key]
	index=clampi(index,0,effect.frames.size()-1)
	var pose: Array=effect.pixel_offsets[str(index)]
	sprite.texture=texture(BASE+str(effect.frames[index]))
	sprite.position=origin+Vector2(float(pose[0]),float(pose[1]))
	sprite.scale=Vector2.ONE*float(pose[2])

func option_count() -> int:
	return Assist.IDS.size() if choosing_assist else FighterIds.size()

func selected_id(p: int) -> String:
	return str(Assist.IDS[cursors[p]] if choosing_assist else FighterIds[cursors[p]])

func build_grid() -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	cells.clear()
	item_nodes.clear()
	item_nodes.resize(option_count())
	var available: Array = Assist.IDS if choosing_assist else FighterIds
	for item in data.lists["assist_list" if choosing_assist else "char_list"]:
		var id: String=item.id
		var cell := Control.new()
		cell.position=Vector2(float(item.x),float(item.y))
		cell.size=Vector2(52,50)
		cell.mouse_filter=Control.MOUSE_FILTER_STOP
		cell.tooltip_text=str(data.names.get(id,id))+("" if id in available else "（暂未接入）")
		grid.add_child(cell)
		cells[id]=cell
		var back := Sprite2D.new()
		cell.add_child(back)
		apply_pose(back,"tile",0)
		var face := TextureRect.new()
		face.size=Vector2(50,50)
		face.position=Vector2(1,0)
		face.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode=TextureRect.STRETCH_SCALE
		face.mouse_filter=Control.MOUSE_FILTER_IGNORE
		face.texture=texture(BASE+"faces/select_"+id+".png")
		cell.add_child(face)
		var index: int=available.find(id)
		if index>=0:
			item_nodes[index]=cell
			cell.mouse_entered.connect(func():
				var p:=selecting_player-1
				if not confirmed[p] and cursors[p]!=index:
					cursors[p]=index
					AudioManager.snd_select()
					refresh_ui())
			cell.gui_input.connect(func(event: InputEvent):
				if event is InputEventMouseButton and event.pressed:
					var p:=1 if event.button_index==MOUSE_BUTTON_RIGHT else selecting_player-1
					if event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT] or confirmed[p]: return
					cursors[p]=index
					confirm_player(p))
		else:
			cell.modulate=Color(0.30,0.30,0.34,0.65)

func _input(event: InputEvent) -> void:
	if transitioning: return
	# Synthetic action events support keyboard-independent menu navigation.
	if event is InputEventAction and event.pressed:
		if event.action=="ui_accept": confirm_selection()
		elif event.action=="ui_cancel": cancel_player(selecting_player-1)
		elif event.action in ["ui_right","ui_down","ui_left","ui_up"]:
			if confirmed[selecting_player-1]: return
			cursor_index=posmod(cursor_index+(1 if event.action in ["ui_right","ui_down"] else -1),option_count())
			refresh_ui()
		return
	if not event is InputEventKey or not event.pressed or event.echo: return
	var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
	match code:
		KEY_J: confirm_player(0)
		KEY_K: cancel_player(0)
		KEY_1,KEY_KP_1: confirm_player(1)
		KEY_2,KEY_KP_2: cancel_player(1)
		KEY_ENTER,KEY_KP_ENTER: confirm_selection()
		KEY_ESCAPE: cancel_player(selecting_player-1)
		KEY_A: move_cursor(0,Vector2.LEFT)
		KEY_D: move_cursor(0,Vector2.RIGHT)
		KEY_W: move_cursor(0,Vector2.UP)
		KEY_S: move_cursor(0,Vector2.DOWN)
		KEY_LEFT: move_cursor(1,Vector2.LEFT)
		KEY_RIGHT: move_cursor(1,Vector2.RIGHT)
		KEY_UP: move_cursor(1,Vector2.UP)
		KEY_DOWN: move_cursor(1,Vector2.DOWN)
	get_viewport().set_input_as_handled()

func move_cursor(p: int, direction: Vector2) -> void:
	if confirmed[p]: return
	var start: Vector2=cells[selected_id(p)].position
	var ids: Array=Assist.IDS if choosing_assist else FighterIds
	var best: int=-1
	var distance:=INF
	for i in ids.size():
		if i==cursors[p]: continue
		var offset: Vector2=cells[ids[i]].position-start
		var forward:=offset.dot(direction)
		if forward<=0.1: continue
		var score:=forward+absf(offset.cross(direction))*2.0
		if score<distance: distance=score;best=i
	if best<0: best=posmod(cursors[p]+(1 if direction.x>0 or direction.y>0 else -1),ids.size())
	cursors[p]=best
	selecting_player=p+1
	held_delay[p]=0.25
	AudioManager.snd_select()
	refresh_ui()

func confirm_selection() -> void:
	confirm_player(selecting_player-1)

func confirm_player(p: int) -> void:
	if confirmed[p] or transitioning: return
	confirmed[p]=true
	confirm_age[p]=0.0
	AudioManager.snd_confirm()
	if choosing_assist:
		if p==0: GameData.p1_assist=cursors[p]
		else: GameData.p2_assist=cursors[p]
	else:
		if p==0: p1_selected=cursors[p];GameData.p1_character=selected_id(p)
		else: p2_selected=cursors[p];GameData.p2_character=selected_id(p)
	if confirmed[0] and confirmed[1]:
		if choosing_assist:
			transitioning=true
			refresh_ui()
			await get_tree().create_timer(0.35).timeout
			get_tree().change_scene_to_file("res://scenes/ui/MapSelect.tscn")
			return
		choosing_assist=true
		confirmed=[false,false]
		cursors=[clampi(GameData.p1_assist,0,3),clampi(GameData.p2_assist,0,3)]
		selecting_player=1
		build_grid()
	else:
		selecting_player=2 if confirmed[0] else 1
	refresh_ui()

func cancel_player(p: int) -> void:
	AudioManager.snd_select()
	if confirmed[p]:
		confirmed[p]=false
		selecting_player=p+1
	elif choosing_assist:
		choosing_assist=false
		confirmed=[false,false]
		cursors=[maxi(0,p1_selected),maxi(0,p2_selected)]
		selecting_player=p+1
		build_grid()
	else:
		get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")
		return
	refresh_ui()

func refresh_ui() -> void:
	info_label.text="选择助战" if choosing_assist else "选择角色"
	for p in 2:
		var id:=selected_id(p)
		var display_name: String=Assist.NAMES[cursors[p]] if choosing_assist else characters[cursors[p]].name
		labels[p].text=display_name
		banners[p].texture=texture(BASE+"faces/big_"+id+".png")
		var main_id: String=GameData.p1_character if p==0 else GameData.p2_character
		var prefix: String=str(data.names.get(main_id,main_id))+" · " if choosing_assist else ""
		player_status[p].text="P%d  %s%s" % [p+1,prefix,"已确认" if confirmed[p] else "选择中"]
		selectors[p].modulate=Color.WHITE
		apply_pose(selectors[p],"cursor_p1" if p==0 else "cursor_p2",0,cells[id].position)

func _process(delta: float) -> void:
	if data.is_empty(): return
	elapsed+=delta
	var count: int=data.effects.background.frames.size()
	apply_pose(background,"background",int(elapsed*30)%count)
	for p in 2:
		confirm_age[p]+=delta
		apply_pose(selectors[p],"cursor_p1" if p==0 else "cursor_p2",mini(12,int(confirm_age[p]*30)+1) if confirmed[p] else 0,cells[selected_id(p)].position)
		held_delay[p]-=delta
		if held_delay[p]>0 or transitioning: continue
		var keys: Array=[KEY_A,KEY_D,KEY_W,KEY_S] if p==0 else [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]
		for i in 4:
			if Input.is_physical_key_pressed(keys[i]):
				move_cursor(p,[Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN][i])
				held_delay[p]=0.12
				break

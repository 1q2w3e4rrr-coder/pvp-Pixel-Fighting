extends Control

const BASE := "res://assets/ui/loading_native/"
const BATTLE := "res://scenes/battle/BattlePlaceholder.tscn"
const Assist = preload("res://scripts/character/OriginalAssist.gd")
var native: Dictionary
var background: Sprite2D
var progress_fill: TextureRect
var info_label: Label
var textures: Dictionary = {}
var groups: Array[Dictionary] = []
var group_index := -1
var group_paths: Array[String] = []
var path_index := 0
var held_resources: Array[Resource] = []
var load_started := false
var loaded := false
var transitioning := false
var elapsed := 0.0
var finished_at := 0.0
var load_error := ""

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	AudioManager.play_music("res://assets/bgm/loading.mp3")
	native = JSON.parse_string(FileAccess.get_file_as_string(BASE+"manifest.json"))
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(800,600)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(black)
	background = Sprite2D.new()
	add_child(background)
	apply_pose(background,native.frames[0])
	# SelectIndexUI / SelectIndexUIGroup: in 1v1 only one main card per side;
	# assistant cards retain the native lower positions, with the FU ZHU tag.
	for second in [false,true]:
		var side := "p2" if second else "p1"
		var character: String = GameData.p2_character if second else GameData.p1_character
		var support: String = Assist.IDS[clampi(GameData.p2_assist if second else GameData.p1_assist,0,3)]
		add_card(side+"_"+character,Vector2(480 if second else 70,85))
		add_card(side+"_"+support,Vector2(525 if second else 40,410))
	progress_fill = TextureRect.new()
	progress_fill.texture = texture(native.fill.file)
	var pose: Array = native.fill.pose
	progress_fill.size = progress_fill.texture.get_size()
	progress_fill.position = Vector2(float(pose[0]),float(pose[1]))-progress_fill.size*0.5
	progress_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_fill.scale.x = 0.0
	add_child(progress_fill)
	info_label = Label.new()
	var bounds: Array = native.bar.text_bounds
	info_label.position = Vector2(float(bounds[0]),float(bounds[1]))
	info_label.size = Vector2(float(bounds[2]),float(bounds[3]))
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var text_style: Dictionary = native.text_format
	var font := SystemFont.new()
	font.font_names = PackedStringArray([str(text_style.font),"SimHei"])
	info_label.add_theme_font_override("font",font)
	info_label.add_theme_font_size_override("font_size",int(text_style.size))
	info_label.add_theme_color_override("font_color",Color.hex((int(text_style.color)<<8)|255))
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(info_label)
	build_load_queue()

func texture(path: String) -> Texture2D:
	if not textures.has(path): textures[path] = load(BASE+path)
	return textures[path]

func apply_pose(sprite: Sprite2D, data: Dictionary) -> void:
	sprite.texture = texture(str(data.file))
	sprite.position = Vector2(float(data.pose[0]),float(data.pose[1]))
	sprite.scale = Vector2.ONE*float(data.pose[2])

func add_card(key: String, origin: Vector2) -> void:
	var sprite := Sprite2D.new()
	sprite.name = key
	add_child(sprite)
	apply_pose(sprite,native.cards[key])
	sprite.position += origin + Vector2(float(native.sltui[0]),float(native.sltui[1]))

func collect_resources(value: Variant, folder: String, paths: Dictionary) -> void:
	if value is Dictionary:
		for child in value.values(): collect_resources(child,folder,paths)
	elif value is Array:
		for child in value: collect_resources(child,folder,paths)
	elif value is String and value.get_extension().to_lower() in ["png","jpg","mp3","ogg","wav","tres"]:
		var path: String = value if value.begins_with("res://") else folder.path_join(value)
		if ResourceLoader.exists(path): paths[path] = true

func add_group(message: String, manifests: Array, extra: Array = []) -> void:
	var paths := {}
	for path: String in manifests:
		if FileAccess.file_exists(path):
			collect_resources(JSON.parse_string(FileAccess.get_file_as_string(path)),path.get_base_dir(),paths)
	for path: String in extra:
		if ResourceLoader.exists(path): paths[path] = true
	groups.append({"message":message,"paths":paths.keys()})

func build_load_queue() -> void:
	var music: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/bgm/original_catalog.json"))
	for id: String in [GameData.p1_character,GameData.p2_character]:
		var folder := "res://assets/characters/"+id+"/"+id
		var manifests: Array = [folder+"_game_manifest.json",folder+"_effect_manifest.json",folder+"_attacker_manifest.json"]
		var forms: Array = ["naruto_onetail","naruto_fourtail"] if id == "naruto" else (["sasuke_juin"] if id == "sasuke" else [])
		for form: String in forms:
			var prefix := "res://assets/characters/%s/%s" % [form,form]
			manifests.append_array([prefix+"_game_manifest.json",prefix+"_effect_manifest.json",prefix+"_attacker_manifest.json"])
		add_group("正在加载角色："+str(music.fighters[id].name),manifests)
	for index in [GameData.p1_assist,GameData.p2_assist]:
		var id: String = Assist.IDS[clampi(index,0,3)]
		add_group("正在加载辅助角色："+Assist.NAMES[clampi(index,0,3)],["res://assets/assistants/"+id+"/manifest.json"])
	var map_id: String = GameData.selected_map
	if map_id in ["", "default"]: map_id = "GenSe"
	var map_data: Dictionary = preload("res://scripts/battle/OriginalMapStage.gd").get_map_data(map_id)
	add_group("正在加载场景："+str(map_data.get("name",map_id)),["res://assets/maps/native/"+map_id+"/manifest.json"],[BATTLE])
	add_group("正在加载BGM",[],[music.fighters[GameData.p1_character].path,music.fighters[GameData.p2_character].path,music.maps.get(map_id,music.maps.GenSe)])

func next_group() -> void:
	group_index += 1
	if group_index >= groups.size():
		loaded = true
		finished_at = elapsed
		progress_fill.scale.x = 1.0
		return
	group_paths.assign(groups[group_index].paths)
	path_index = 0
	info_label.text = "%s(%d/%d)" % [groups[group_index].message,group_index+1,groups.size()]
	for path in group_paths:
		var err := ResourceLoader.load_threaded_request(path)
		if err not in [OK,ERR_BUSY]:
			fail_loading(path)
			return

func fail_loading(path: String) -> void:
	load_error = path
	info_label.text = "加载失败："+path.get_file()
	push_error("Loading failed: "+path)

func _process(delta: float) -> void:
	elapsed += delta
	var tick := int(elapsed*float(native.fps))
	var index := tick
	if index >= native.frames.size():
		var first: int = native.get("loop_start",0)
		index = first+posmod(tick-first,native.frames.size()-first)
	apply_pose(background,native.frames[index])
	if not load_error.is_empty() or transitioning: return
	# LoadingStage waits one second before loadNext and one after loadFin.
	if not load_started:
		if elapsed >= 1.0:
			load_started = true
			next_group()
		return
	if loaded:
		if elapsed-finished_at >= 1.0:
			transitioning = true
			GameData.pending_battle_resources.assign(held_resources)
			get_tree().change_scene_to_file(BATTLE)
		return
	# Limit per-frame bookkeeping; progress reflects real resource completion.
	for i in 64:
		if path_index >= group_paths.size():
			next_group()
			break
		var path: String = group_paths[path_index]
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: break
		if status != ResourceLoader.THREAD_LOAD_LOADED:
			fail_loading(path)
			return
		held_resources.append(ResourceLoader.load_threaded_get(path))
		path_index += 1
		progress_fill.scale.x = float(path_index)/maxi(1,group_paths.size())

func _exit_tree() -> void:
	if AudioManager.current_music == "res://assets/bgm/loading.mp3": AudioManager.stop_music()

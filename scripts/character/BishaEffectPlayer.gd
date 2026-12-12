extends Control

const EffectPlayer = preload("res://scripts/character/EffectPlayer.gd")
const PORTRAITS := "res://assets/effects/bisha_face/"

var dark_layer := ColorRect.new()
var face_sprite := Sprite2D.new()
var xg_effect := EffectPlayer.new()
var portraits: Dictionary
var active_portrait := ""
var is_active := false
var original_time_scale := 1.0
var elapsed := 0.0
var start_tick := 0
var shown_frame := -1
var face_y := 0.0

func _ready() -> void:
	portraits = JSON.parse_string(FileAccess.get_file_as_string(PORTRAITS+"flash_faces.json"))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	fit_viewport()
	get_viewport().size_changed.connect(fit_viewport)
	dark_layer.color = Color.BLACK
	dark_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dark_layer)
	dark_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	dark_layer.z_as_relative = false
	dark_layer.z_index = -2
	add_child(face_sprite)
	face_sprite.z_as_relative = false
	face_sprite.z_index = 0
	face_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visible = false

func setup_world_effect(world: Node2D) -> void:
	world.add_child(xg_effect)
	xg_effect.z_index = 80
	xg_effect.setup("res://assets/characters/aizen/aizen_effect_manifest.json")

func fit_viewport() -> void:
	custom_minimum_size = get_viewport_rect().size

func set_original_time_scale(value: float) -> void:
	original_time_scale = clampf(value,0.01,4.0)
	xg_effect.set_original_time_scale(original_time_scale)

func play_bisha(is_super: bool, face_id: String, on_right: bool, world_origin: Vector2, camera_zoom: float) -> void:
	active_portrait = face_id + ("_reverse" if on_right else "")
	face_y = 100.0 + 100.0 / maxf(0.01,camera_zoom)
	elapsed = 0.0
	start_tick = Engine.get_process_frames()
	shown_frame = -1
	is_active = true
	visible = true
	show_face_frame(2)
	xg_effect.play_effect("xg_cbs" if is_super else "xg_bs",world_origin+Vector2(0,-50),1,1.0,true)
	AudioManager.play_effect_sfx("snd_cbs" if is_super else "snd_bs")

func _process(delta: float) -> void:
	if is_active and start_tick != Engine.get_process_frames():
		elapsed += delta * original_time_scale
		# gotoAndPlay(2) holds frame 2 for the first stage tick. The face clip
		# then advances at the native 60 Hz stage rate, independently of fighters.
		show_face_frame(clampi(1+floori(elapsed*60.0+0.000001),2,71))

func show_face_frame(frame: int) -> void:
	if shown_frame == frame: return
	shown_frame = frame
	var pose: Array = portraits.get(active_portrait,{}).get(str(frame),[])
	face_sprite.visible = not pose.is_empty()
	if pose.is_empty(): return
	face_sprite.texture = load(PORTRAITS+str(pose[0]))
	face_sprite.position = Vector2(float(pose[1]),face_y+float(pose[2]))
	face_sprite.scale = Vector2.ONE*float(pose[3])

func end_bisha() -> void:
	is_active = false
	visible = false
	face_sprite.texture = null
	xg_effect.stop_effect()

func force_clear_bisha_visuals() -> void:
	end_bisha()

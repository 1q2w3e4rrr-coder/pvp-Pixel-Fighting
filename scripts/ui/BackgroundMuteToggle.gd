extends CheckButton


func _ready() -> void:
	name = "BackgroundMuteToggle"
	text = "后台运行时静音"
	position = Vector2(132, 169)
	size = Vector2(250, 40)
	add_theme_font_size_override("font_size", 18)
	set_pressed_no_signal(AudioManager.mute_in_background)
	toggled.connect(AudioManager.set_mute_in_background)

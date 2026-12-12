extends Node2D

const NAMES := ["铆钉", "潮铃"]
const MOVES := ["穿行光矢", "回声环"]
const COLORS := [Color("#ffb549"), Color("#6ae1e3")]
const MASKS := [
	["...xx.....xx....","..xggx...xggx...","..xggxxxxxggx...","...xgggggggx....","..xggwwwwwggx...","..xgxcccccxgx...","..xgxcxxccxgx...","..xggxxxxxggx...","...xxgggggxx....","....xxxxxxx....."],
	[".......xx.......","......xggx......",".....xgwwgx.....","....xggggggx....","...xgccccccgx...","..xgcccwwcccgx..","..xgcxxxxxxcgx..","..xggggggggggx..",".xxxxxxxxxxxxxx.","......xwwx......"]
]
static var portraits: Dictionary = {}

static func portrait(which: int) -> Texture2D:
	if not portraits.has(which):
		var image := Image.create_empty(16, 10, false, Image.FORMAT_RGBA8)
		var palette := {"x":Color("#172735"), "g":COLORS[which], "w":Color.WHITE, "c":COLORS[which].darkened(0.48)}
		for y in 10:
			for x in 16:
				var symbol: String = MASKS[which][y][x]
				if palette.has(symbol):
					image.set_pixel(x, y, palette[symbol])
		portraits[which] = ImageTexture.create_from_image(image)
	return portraits[which]

var kind: int
var cooldown := 0.0
var age := 0.0
var facing := 1
var spent := false
var status: Label

func setup(id: int, second: bool, hud: Control) -> void:
	kind = clampi(id,0,1)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 12
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(row)
	row.position = Vector2(645 if second else 18,514)
	var face := TextureRect.new()
	face.texture = portrait(kind)
	face.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	face.custom_minimum_size = Vector2(40,25)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(face)
	status = Label.new()
	status.add_theme_font_size_override("font_size",14)
	status.add_theme_constant_override("outline_size",4)
	status.tooltip_text = MOVES[kind]
	row.add_child(status)
	status.set_meta("key", "6" if second else "O")
	reset()

func reset() -> void:
	hide()
	cooldown = 0.0
	if status: update_status()

func update_status() -> void:
	var suffix := str(ceili(cooldown))+"s" if cooldown > 0 else "就绪"
	status.text = "%s [%s] %s" % [NAMES[kind],status.get_meta("key"),suffix]

func step(delta: float, pressed: bool, fighter, opponent, battle, second: bool) -> void:
	var prior := ceili(cooldown)
	cooldown = maxf(0,cooldown-delta)
	if ceili(cooldown) != prior: update_status()
	if not is_instance_valid(fighter) or not fighter.has_method("can_ground_action") or not is_instance_valid(opponent) or not opponent.has_method("apply_original_hit"):
		return
	if pressed and cooldown == 0 and fighter.can_ground_action() and opponent.is_alive:
		position = fighter.position + Vector2(18*fighter.facing,-25)
		facing = fighter.facing
		cooldown = 8.0 if kind == 0 else 6.0
		age = 0
		spent = false
		show()
		update_status()
	if not visible: return
	age += delta
	if kind == 0: position.x += 420 * facing * delta
	var radius := 10.0 if kind == 0 else minf(82, age*240)
	var area := Rect2(position-Vector2.ONE*radius,Vector2.ONE*radius*2)
	var body: Rect2 = battle.get_p1_hurt_rect() if second else battle.get_target_hurt_rect()
	var closest := position.clamp(body.position,body.end)
	if not spent and body.has_area() and area.intersects(body) and (kind == 0 or position.distance_squared_to(closest) <= radius*radius):
		var hit := {"id":"assist","power":65 if kind==0 else 45,"hitType":2,"hurtType":0,"hurtTime":180,"hitx":2,"hity":0}
		var result: Dictionary = opponent.apply_original_hit(hit,facing,position.x)
		if result.get("result","") not in ["","dead","ignored"]:
			spent = true
			battle.settle_combat_hit(fighter,opponent,hit,result,area.intersection(body),second,"attacker",facing)
	if age >= (0.72 if kind==0 else 0.44): hide()
	queue_redraw()

func _draw() -> void:
	var center := Vector2(0,111*1.25)
	var color: Color = COLORS[kind]
	if kind == 0:
		draw_line(center-Vector2(facing*26,0),center,color,4)
	else:
		draw_arc(center,minf(82,age*240),0,TAU,48,color,3)
	draw_texture_rect(portrait(kind),Rect2(center-Vector2(14,10),Vector2(28,20)),false)

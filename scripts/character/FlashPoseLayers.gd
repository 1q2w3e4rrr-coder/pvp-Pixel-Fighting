extends Node2D

# MovieClips using screen/darken must blend against the arena and the fighters
# behind them. Flattening these pieces onto transparency introduces opaque mattes.
const COMPOSITE := preload("res://scripts/character/FlashPoseBlend.gdshader")
const MODES := ["screen","darken","lighten","multiply","hardlight","overlay","difference","subtract","invert"]

var slots: Array[BackBufferCopy] = []
var materials: Dictionary = {}

func show_layers(poses: Array, base_dir: String, facing: int) -> void:
	visible = not poses.is_empty()
	if not visible: return
	while slots.size() < poses.size():
		var copy := BackBufferCopy.new()
		var part := Sprite2D.new()
		part.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		copy.add_child(part)
		add_child(copy)
		slots.append(copy)
	for i in slots.size():
		var copy := slots[i]
		copy.visible = i < poses.size()
		if not copy.visible: continue
		var pose: Array = poses[i]
		var part := copy.get_child(0) as Sprite2D
		var mode := str(pose[0])
		copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT if mode in MODES else BackBufferCopy.COPY_MODE_DISABLED
		part.material = material_for(mode)
		part.texture = load(base_dir+str(pose[1]))
		part.position = Vector2(float(pose[2])*facing,float(pose[3]))
		part.scale = Vector2.ONE*float(pose[4])
		part.flip_h = facing < 0

func material_for(mode: String) -> Material:
	if mode in ["normal","layer"]: return null
	if materials.has(mode): return materials[mode]
	if mode == "add":
		var add := CanvasItemMaterial.new()
		add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		materials[mode] = add
	elif mode in MODES:
		var mat := ShaderMaterial.new()
		mat.shader = COMPOSITE
		mat.set_shader_parameter("mode",MODES.find(mode))
		materials[mode] = mat
	else:
		push_warning("Unsupported Flash blend mode "+mode)
		return null
	return materials[mode]

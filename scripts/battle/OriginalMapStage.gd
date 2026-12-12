class_name OriginalMapStage
extends Node2D

# MapMain.initlize/render and GameStage.initFight. Geometry stays in the
# original Flash world coordinates; fighters convert feet to node coordinates.
const CATALOG := "res://assets/maps/map_catalog.json"
const NATIVE := "res://assets/maps/native/"
const OPTICAL_AREAS := "res://assets/maps/optical_areas.json"
var map_id := ""
var metadata: Dictionary = {}
var layers: Array[Dictionary] = []
var canvas_items: Array[CanvasItem] = []
var elapsed := 0.0
var world: Node2D
var textures: Dictionary = {}
var optical_areas: Dictionary = {}

static func get_map_data(id: String) -> Dictionary:
	if not FileAccess.file_exists(CATALOG): return {}
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
	if not catalog is Dictionary: return {}
	return catalog.get("maps",{}).get(id,{}).duplicate(true)

static func platforms_for(data: Dictionary, foot_offset: float = 138.75) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for row in data.get("platforms",[]):
		result.append(Rect2(float(row[0]),float(row[2])-foot_offset,float(row[1])-float(row[0]),0.0))
	return result

func get_platforms(foot_offset: float = 138.75) -> Array[Rect2]:
	return platforms_for(metadata,foot_offset)

func setup(id: String, world_layer: Node2D) -> void:
	_clear_layers()
	map_id=id
	world=world_layer
	metadata=get_map_data(id)
	if metadata.is_empty():
		push_error("Missing original map geometry: "+id)
		return
	var base: String=NATIVE+id+"/"
	var path: String=base+"manifest.json"
	if not FileAccess.file_exists(path):
		push_error("Missing original map layers: "+id)
		return
	var document: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	elapsed=0.0
	var layer_keys: Array = document.layers.keys()
	layer_keys.sort_custom(func(a,b):
		var ranks := {"bg":0,"map":1,"front_fix":2,"front":3}
		var a_kind: String = document.layers[a].get("kind",a)
		var b_kind: String = document.layers[b].get("kind",b)
		if ranks.get(a_kind,0) != ranks.get(b_kind,0): return ranks.get(a_kind,0) < ranks.get(b_kind,0)
		return int(document.layers[a].get("order",0)) < int(document.layers[b].get("order",0)))
	for key in layer_keys:
		var definition: Dictionary=document.layers[key]
		var kind: String=definition.get("kind",key)
		var sprite:=Sprite2D.new()
		sprite.name="Map_"+id+"_"+str(key)
		sprite.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.z_as_relative=false
		if kind=="bg":
			add_child(sprite)
			sprite.z_index=-100
		else:
			world.add_child(sprite)
			sprite.z_index=-10 if kind=="map" else (90 if kind=="front_fix" else 91)
		canvas_items.append(sprite)
		var row := {"node":sprite,"data":definition,"base":base,"kind":kind,"offset":Vector2.ZERO}
		layers.append(row)
		_apply_pose(row,0)
	if not visibility_changed.is_connected(_sync_visibility): visibility_changed.connect(_sync_visibility)
	_sync_visibility()

func get_canvas_items() -> Array[CanvasItem]:
	return canvas_items.duplicate()

func get_sprite_optical_area(kind: String, id: String, origin: Vector2, owner_id: String = "") -> Rect2:
	if optical_areas.is_empty():
		optical_areas = JSON.parse_string(FileAccess.get_file_as_string(OPTICAL_AREAS))
	var values: Array = optical_areas.get("assistants",{}).get(id,[]) if kind == "assister" else optical_areas.get("attackers",{}).get(owner_id,{}).get(id,[])
	if values.size() != 4: return Rect2()
	# BaseGameSprite.getArea uses construction bounds plus x/y. Facing does
	# not transform this rectangle, even for asymmetric attacker artwork.
	return Rect2(origin+Vector2(float(values[0]),float(values[1])),Vector2(float(values[2]),float(values[3])))

func render_camera(game_offset: Vector2, body_rects: Array[Rect2] = []) -> void:
	# GameStage passes (-cameraRect.x,-cameraRect.y), in unscaled world units.
	for row in layers:
		var sprite: Sprite2D=row.node
		var kind: String=row.kind
		if kind=="front":
			row.offset=Vector2(game_offset.x*0.1,maxf(0.0,(game_offset.y+float(metadata.bottom))*0.1))
			_apply_pose(row,int(elapsed*float(row.data.get("fps",30))))
		if kind not in ["front","front_fix"] or not row.data.get("optical",true): continue
		var bounds: Array=row.data.get("bounds",[])
		if bounds.size()<4: continue
		var rect:=Rect2(float(bounds[0]),float(bounds[1])+float(metadata.offset_y),float(bounds[2]),float(bounds[3]))
		rect.position+=Vector2(row.offset)
		var overlapped:=false
		for body in body_rects:
			if body.has_area() and rect.intersects(body):
				overlapped=true
				break
		sprite.modulate.a=0.5 if overlapped else 1.0

func _apply_pose(row: Dictionary, index: int) -> void:
	var definition: Dictionary=row.data
	var frames: Array=definition.get("frames",[])
	if frames.is_empty(): return
	index=posmod(index,frames.size())
	var path: String=row.base+str(frames[index])
	if not textures.has(path): textures[path]=load(path)
	var sprite: Sprite2D=row.node
	sprite.texture=textures[path]
	var pose: Array=definition.pixel_offsets[str(index)]
	sprite.position=Vector2(float(pose[0]),float(pose[1]))+Vector2(row.offset)
	if row.kind!="bg": sprite.position.y+=float(metadata.offset_y)
	sprite.scale=Vector2.ONE*float(pose[2])

func _process(delta: float) -> void:
	elapsed+=delta
	for row in layers:
		if row.data.frames.size()>1:
			_apply_pose(row,int(elapsed*float(row.data.get("fps",30))))

func _sync_visibility() -> void:
	for item in canvas_items:
		if is_instance_valid(item): item.visible=is_visible_in_tree()

func _clear_layers() -> void:
	for item in canvas_items:
		if is_instance_valid(item):
			item.get_parent().remove_child(item)
			item.queue_free()
	canvas_items.clear()
	layers.clear()
	textures.clear()

func _exit_tree() -> void:
	# External world nodes are owned by their parent during scene teardown.
	for item in canvas_items:
		if is_instance_valid(item) and item.get_parent()!=self and not item.is_queued_for_deletion(): item.queue_free()

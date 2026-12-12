extends Node

var p1_character: String = "aizen"
var p2_character: String = "naruto"
var selected_map: String = "default"

var p1_assist := 0
var p2_assist := 1

# Held only between loading and battle instantiation; the battle owns the cache.
var pending_battle_resources: Array[Resource] = []

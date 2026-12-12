extends RefCounted

const NAMES := {"aizen":"蓝染","naruto":"普通鸣人","sasuke":"普通佐助","naruto_onetail":"一尾鸣人","naruto_fourtail":"四尾鸣人","sasuke_juin":"咒印佐助"}
const NEXT_NAMES := {"naruto":"一尾鸣人","naruto_onetail":"四尾鸣人","sasuke":"咒印佐助"}
const GRANT_KEYS := {"setAttack":"{a}","setSkill1":"{dn}+{a}","setSkill2":"{up}+{a}","setZhao1":"{s}","setZhao2":"{dn}+{s}","setZhao3":"{up}+{s}","setSkillAIR":"空中 {s}","setBisha":"{b}","setBishaUP":"{up}+{b}","setBishaSUPER":"{dn}+{b}","setBishaAIR":"空中 {b}","setJump":"{j}","setDash":"{d}"}

static func for_player(second: bool, character: String, assist_id: int = -1) -> String:
	var keys := {"lr":"←/→","up":"↑","dn":"↓","a":"1","j":"2","d":"3","s":"4","b":"5","h":"6"} if second else {"lr":"A/D","up":"W","dn":"S","a":"J","j":"K","d":"L","s":"U","b":"I","h":"O"}
	var path := "res://assets/characters/%s/%s_game_manifest.json" % [character,character]
	if not FileAccess.file_exists(path): return character + "：暂无技能表"
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var actions: Dictionary = data.actions
	var count := 0
	for i in range(1,7):
		if actions.has("atk"+str(i)): count += 1
	var moves: Array[String] = [
		NAMES.get(character,character),
		"{lr} 移动　{dn} 防御",
		"{j} 跳跃／二段跳　{d} 地面／空中瞬步",
		"平台上 {dn}+{j} 主动下落",
		"地面 {dn}+{d} 幽步；{up}+{d} 向上鬼步",
		"空中 {up}/{dn}+{d} 向上／向下鬼步（60气）",
		"{a} 连按 %d 段普攻；空中 {a} 跳砍" % count,
		"贴身向前 + {a}／{s}：两种投技",
		"{dn}+{a} 砍技1　{up}+{a} 砍技2",
		"{s} 招1　{dn}+{s} 招2　{up}+{s} 招3",
		"空中 {s} 跳招",
		"{b}／{up}+{b} 必杀（100气）",
		"{dn}+{b} 超必杀（300气）"
	]
	if actions.has("super_air"): moves.append("空中 {b} 必杀（100气）")
	if actions.has("air_skill_down"): moves.append("跳跃中 {dn}+{s} 向下跳招")
	if NEXT_NAMES.has(character): moves.append("{a}+{j} 变身→%s（300气）" % NEXT_NAMES[character])
	# Only display windows actually granted by this form's original timeline.
	for action in actions:
		if not (str(action).begins_with("atk") or str(action).begins_with("attack_skill") or str(action).begins_with("skill") or action=="jump_attack"): continue
		var grants: Array[String] = []
		for event in actions[action].get("events",[]):
			for call in event.get("calls",[]):
				var method: String = call.get("method","")
				var args: Array = call.get("args",[])
				if not args.is_empty() and args[0] == null: continue
				if GRANT_KEYS.has(method) and GRANT_KEYS[method] not in grants:
					grants.append(GRANT_KEYS[method])
		if not grants.is_empty(): moves.append("%s 衔接窗 → %s" % [actions[action].label," / ".join(grants)])
	moves.append_array([
		"{h} 召唤%s（辅助气满时）" % (preload("res://scripts/character/OriginalAssist.gd").NAMES[clampi(assist_id,0,3)] if assist_id >= 0 else "所选助战"),
		"P 双方满怒气；不会补满辅助气",
		"数字可用小键盘或主键区" if second else "投技需面向对手并按住前进方向"
	])
	return "\n".join(moves).format(keys)

extends Node
## 统一 Story-Combat 状态中枢（黑板系统 + 跨章存档、多周目 NG+ 继承与图鉴档案库）。
## 2D AVG 与 3D 战斗之间零直接耦合，所有抉择、情报、战前修正、战果、档案、结局徽章与图鉴均通过本单例同步。

const SAVE_PATH := "user://theforce_blackboard.json"
const META_SAVE_PATH := "user://theforce_meta.json"

## 全剧三大哲学终局徽章目录
const ENDING_BADGES: Dictionary = {
	"ending_new_dawn": {
		"title": "结局一 ·《新律黎明》",
		"tag": "粉碎神学谎言 · 物理新纪元",
	},
	"ending_gentle_lie": {
		"title": "结局二 ·《温柔的谎言》",
		"tag": "接替司铎 · 独守百年安宁",
	},
	"ending_everyday": {
		"title": "★ 真・隐藏结局 ·《归于日常》",
		"tag": "五人分担四力 · 重返灰岩镇杂货铺",
	},
}

## 世界与剧情档案目录（随剧情与结局动态解锁，共 14 篇）
const ARCHIVE_CATALOG: Dictionary = {
	"archive_four_forces": {
		"title": "《四柱神律与灰岩镇日常》",
		"chapter": "序章 · 基础见闻",
		"body": "教会与王都学院将世界底层运转的四种力场称为「四柱神律」：重渊(引力 G)、曜弧(电磁 E)、核契(强核 S)、蚀变(弱核 W)。正统教条严禁将多种律令混用，违者一律视作失控异端。",
	},
	"archive_black_stone": {
		"title": "《北坡正十二面体异石》",
		"chapter": "序章 · 异常样本",
		"body": "矿工老托马斯在北坡废弃三号矿坑深层挖出的拳头大暗黑正十二面体。未受光照却自行吞噬微光，能让周围铁钉与碎石沿精密椭圆轨道悬浮公转。触碰兰斯右手后瞬间液化融入，留下四环几何烙印。",
	},
	"archive_armor_scales": {
		"title": "《圣甲下的刻度》★ 真结局档案",
		"chapter": "序章 · 真结局 A 解锁",
		"body": "卡西乌斯胸口「核契圣甲」被『熵寂深渊(G+W)』瓦解后，锻铁夹层下竟露出镜面般平滑的银灰合金与等距微米级几何刻度，并残留蓝白指示光点。艾琳三年前在皇家炼金学院禁书库拓片上见过相同花纹，其下刻着被教会涂黑的古语：「四大神律皆为刻度，尖塔之下并无神明。」",
	},
	"archive_compass_anomaly": {
		"title": "《失准的罗盘与风化铁桥》",
		"chapter": "第一幕 · 异变记录",
		"body": "北坡矿石融入后的第三日清晨，灰岩镇接连爆发局部物理常数畸变：镇口水井的水违背重力向上悬停半寸，百年老铁桥的铸铁护栏一夜之间化作飘浮的红锈与幽绿衰变粉尘——仿佛远方的黑曜石尖塔正在发出某种失衡的校准脉冲。",
	},
	"archive_workshop_rhein": {
		"title": "《炼金工坊与电磁剑士雷恩》",
		"chapter": "第一幕 · 关键人物",
		"body": "王都炼金工坊首席猎手雷恩，崇尚实证与机械效率，以高导铜丝与「曜弧(E)」迅雷剑驰名。他拒绝教会的神学说辞，认为所谓神律不过是尚未写完的力学方程，并察觉到灰岩镇的异常脉动直指百年将启的「大统合尖塔」。",
	},
	"archive_vera_observatory": {
		"title": "《王都占星院与星轨偏移》",
		"chapter": "第一幕终章 · 观测记录",
		"body": "王都占星院观测长薇拉掌控高阶「重渊(G)」引力律令。她的浑天仪早在数月前便测出东境轨道出现千分之三的持续偏移，并判断并非天灾，而是大统合尖塔底层的引力稳态锚点正在提前失效。",
	},
	"archive_spire_awakening": {
		"title": "《黑曜石尖塔的百年钟鸣》★ 第一幕真结局档案",
		"chapter": "第一幕终章 · 破幕共鸣解锁",
		"body": "当兰斯在观测台用异质双力法阵撕开薇拉的「重渊星环护幕」时，远方的黑曜石尖塔骤然向夜空射出一道贯穿云层的紫蓝极光，并敲响了沉寂百年的筛选钟鸣——引擎正式识别出首位四力调律者，第二幕《黑曜石试炼》的封锁大门由此开启。",
	},
	"archive_spire_hearth": {
		"title": "《黑曜石内环与壁炉暂歇》",
		"chapter": "第二幕 · 密闭试炼记录",
		"body": "踏入大统合尖塔外环大门后，高塔立即落下物理力场封锁。内环壁炉大厅看似保留了古老圣殿的青铜火盆与石椅，但黑曜石立柱上密布微米级刻度与四色导能缝，证明这里实为高维校准引擎的候选者隔离舱。",
	},
	"archive_the_archivist": {
		"title": "《沉默司铎与上个纪元的谎言》★ 第二幕核心档案",
		"chapter": "第二幕终章 · 真相揭晓",
		"body": "击败失控的四律仲裁者·零号后，高塔石壁褪去中世纪伪装，上个纪元唯一活下来的试炼胜者「沉默司铎」自光幕现身。他坦言四柱神律不过是为了安抚人类脆弱心智而编织的千年宗教外衣——而这一次，局域物理常数的崩溃已逼近临界，终极抉择将在塔顶展开。",
	},
	"archive_apex_core": {
		"title": "《大统一核心与四色星环》",
		"chapter": "第三幕终章 · 尖塔顶端",
		"body": "尖塔最高层的哥特石壁剥落碎裂后，显露出直面浩瀚星穹的高维物理校准引擎。中央悬浮的「大统一核心」由引力、电磁、强核、弱核四道巨型轨道环维系，掌控着整片旧纪大陆底层物理常数的稳态。",
	},
	"archive_archivist_unmasked": {
		"title": "《面具之下 · 百年守望者》★ 第三幕核心档案",
		"chapter": "第三幕终章 · 终战胜利解锁",
		"body": "银白几何面具碎裂之后，沉默司铎并非冷血的远古神明，而是一名在塔顶独守了一百零三年的沧桑凡人。百年前他的同伴全死于猜忌内斗，他选择用残躯独自撑起校准引擎，只为换取山脚下城镇再多一个世纪的炊烟与安宁。",
	},
	"archive_ending_new_dawn": {
		"title": "《结局一 · 新律黎明》★ 通关终局档案",
		"chapter": "第三幕终章 · 结局一解锁",
		"body": "兰斯以大统一奇点强行重启尖塔校准引擎，粉碎了千年的「四柱神律」宗教外衣。在短暂的震荡之后，旧纪大陆终于摆脱蒙昧，迎来了直面宇宙基本力法则的科学与炼金新纪元。",
	},
	"archive_ending_gentle_lie": {
		"title": "《结局二 · 温柔的谎言》★ 通关终局档案",
		"chapter": "第三幕终章 · 结局二解锁",
		"body": "为了避免信仰崩塌引发战乱波及灰岩镇与无数普通人，兰斯接过了沉默司铎的斗篷，以自身全四力调和之躯稳住核心，独自在星穹下守望下一个百年。",
	},
	"archive_ending_everyday": {
		"title": "《结局三 · 归于日常》★ 真・隐藏结局档案",
		"chapter": "第三幕终章 · 真结局解锁",
		"body": "凭借贯穿全剧的真相探索与同伴间毫无保留的信赖，艾琳(W)、卡西乌斯(S)、雷恩(E)、薇拉(G)与兰斯五人协同分担了大统一核心的四极负载，将崩毁推迟三百年并开启温和过渡。风波落定后，众人重返细雨暮色中的灰岩镇杂货铺，在热麦茶与铜铃声中继续吵吵闹闹的日常。",
	},
}

var story_flags: Dictionary = {}
var codex_intel: Dictionary = {}
var combat_modifiers: Dictionary = {}
var battle_outcomes: Dictionary = {}
var pending_combat_routing: Dictionary = {}
var progress: Dictionary = {}
var unlocked_archives: Array[String] = []
var discovered_formations: Array[String] = []
var character_affinity: Dictionary = {}

# 全流程统计与多周目 NG+ 持久元记录
var total_circles_cast: int = 0
var unlocked_endings: Array[String] = []
var playthrough_count: int = 0


func _ready() -> void:
	reset_prologue(false)
	load_meta_snapshot()


func reset_prologue(preserve_codex: bool = false) -> void:
	var saved_archives: Array[String] = []
	var saved_formations: Array[String] = []
	var saved_endings: Array[String] = []
	if preserve_codex:
		saved_archives = unlocked_archives.duplicate()
		saved_formations = discovered_formations.duplicate()
		saved_endings = unlocked_endings.duplicate()
	var saved_playthroughs: int = playthrough_count if preserve_codex else 0

	story_flags = {
		"ch0_listened_to_erin": false,
		"ch0_prepared_blade": false,
		"ch0_questioned_cassius": false,
		"ch0_challenged_directly": false,
		"ch0_unlocked_truth_archive": false,
		"ch0_ending": "",
		"ch1_inspected_bridge_dust": false,
		"ch1_prepared_vortex_lure": false,
		"ch1_met_rhein": false,
		"ch1_accepted_rhein_pact": false,
		"ch1_met_vera": false,
		"ch1_vera_allied": false,
		"ch1_spire_awakened": false,
		"ch2_shared_truth_pact": false,
		"ch2_sabotaged_relay": false,
		"ch2_lone_wolf": false,
		"ch2_met_archivist": false,
		"ch2_core_stabilized": false,
		"ch3_allies_unified_opening": false,
		"ch3_overclocked_apex": false,
		"ch3_vanguard_oath": false,
		"ch3_archivist_unmasked": false,
		"ch3_perfect_calibration": false,
		"ch3_ending": "",
	}
	codex_intel = {
		"boss_warden_weakness_known": false,
		"boss_warden_weak_combo": ["G", "W"],
		"ch1_bridge_tactic_known": false,
		"ch1_vera_weakness_known": false,
		"ch2_calibrator_protocol_known": false,
		"ch3_archivist_protocol_known": false,
		"unlocked_recipes": [],
	}
	combat_modifiers = {
		"player_start_force": {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0},
		"boss_start_armor_multiplier": 1.0,
		"player_stance_preset": "default",
		"enemy_alert_multiplier": 1.0,
	}
	battle_outcomes = {
		"last_battle_id": "",
		"result": "",
		"broken_by_weakness_circle": false,
		"used_grand_unification": false,
		"player_hp_ratio": 1.0,
		"circles_cast_count": 0,
		"enemies_defeated": 0,
	}
	pending_combat_routing = {}
	progress = {
		"chapter_id": "ch0",
		"story_path": "res://data/stories/ch0_intro.json",
		"node_id": "n1_1",
		"location_label": "序章 · 灰岩镇杂货铺",
	}
	unlocked_archives = ["archive_four_forces"]
	discovered_formations = []
	total_circles_cast = 0
	unlocked_endings = []
	playthrough_count = 0
	character_affinity = {
		"erin": 1,
		"cassius": 0,
		"rhein": 0,
		"vera": 0,
	}

	if preserve_codex:
		for a in saved_archives:
			unlock_archive(a)
		for f in saved_formations:
			record_discovered_formation(f)
		for e in saved_endings:
			if not unlocked_endings.has(e):
				unlocked_endings.append(e)
		playthrough_count = saved_playthroughs


func start_new_game_plus() -> void:
	load_meta_snapshot()
	reset_prologue(true)
	progress["location_label"] = "多周目 (NG+%d) · 序章 灰岩镇杂货铺" % maxi(1, playthrough_count)


func prepare_act1_transition(from_prologue: bool = true) -> void:
	combat_modifiers["player_start_force"] = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
	combat_modifiers["boss_start_armor_multiplier"] = 1.0
	combat_modifiers["enemy_alert_multiplier"] = 1.0

	if not from_prologue:
		reset_prologue(true)
		story_flags["ch0_ending"] = "B"
		unlock_archive("archive_black_stone")
	else:
		var res := String(battle_outcomes.get("result", ""))
		var broken := bool(battle_outcomes.get("broken_by_weakness_circle", false))
		if bool(story_flags.get("ch0_unlocked_truth_archive", false)) or (res == "victory" and broken):
			story_flags["ch0_ending"] = "A"
			unlock_archive("archive_armor_scales")
			combat_modifiers["enemy_alert_multiplier"] = 0.85
		elif res == "victory":
			story_flags["ch0_ending"] = "B"
			combat_modifiers["enemy_alert_multiplier"] = 1.05
		else:
			story_flags["ch0_ending"] = "C"
			combat_modifiers["enemy_alert_multiplier"] = 0.95

	unlock_archive("archive_compass_anomaly")
	progress = {
		"chapter_id": "ch1",
		"story_path": "res://data/stories/ch1_compass_intro.json",
		"node_id": "c1_entry",
		"location_label": "第一幕 · 失准的罗盘",
	}


func prepare_act1_finale_transition(from_part1: bool = true) -> void:
	combat_modifiers["player_start_force"] = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
	combat_modifiers["boss_start_armor_multiplier"] = 1.0
	if not from_part1:
		reset_prologue(true)
		story_flags["ch0_ending"] = "A"
		story_flags["ch0_unlocked_truth_archive"] = true
		story_flags["ch1_met_rhein"] = true
		story_flags["ch1_accepted_rhein_pact"] = true
		character_affinity["erin"] = 2
		character_affinity["cassius"] = 1
		character_affinity["rhein"] = 1
		unlock_archive("archive_black_stone")
		unlock_archive("archive_armor_scales")
		unlock_archive("archive_compass_anomaly")
		unlock_archive("archive_workshop_rhein")
	unlock_archive("archive_vera_observatory")
	progress = {
		"chapter_id": "ch1_finale",
		"story_path": "res://data/stories/ch1_observatory_intro.json",
		"node_id": "c1f_entry",
		"location_label": "第一幕终章 · 王都占星院",
	}


func prepare_act2_transition(from_act1: bool = true) -> void:
	combat_modifiers["player_start_force"] = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
	combat_modifiers["boss_start_armor_multiplier"] = 1.0
	if not from_act1:
		reset_prologue(true)
		story_flags["ch0_ending"] = "A"
		story_flags["ch0_unlocked_truth_archive"] = true
		story_flags["ch1_met_rhein"] = true
		story_flags["ch1_accepted_rhein_pact"] = true
		story_flags["ch1_met_vera"] = true
		story_flags["ch1_vera_allied"] = true
		story_flags["ch1_spire_awakened"] = true
		character_affinity["erin"] = 2
		character_affinity["cassius"] = 2
		character_affinity["rhein"] = 2
		character_affinity["vera"] = 2
		unlock_archive("archive_black_stone")
		unlock_archive("archive_armor_scales")
		unlock_archive("archive_compass_anomaly")
		unlock_archive("archive_workshop_rhein")
		unlock_archive("archive_vera_observatory")
		unlock_archive("archive_spire_awakening")
	unlock_archive("archive_spire_hearth")
	progress = {
		"chapter_id": "ch2",
		"story_path": "res://data/stories/ch2_spire_intro.json",
		"node_id": "c2_entry",
		"location_label": "第二幕 · 黑曜石试炼",
	}


func prepare_act3_transition(from_act2: bool = true) -> void:
	combat_modifiers["player_start_force"] = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
	combat_modifiers["boss_start_armor_multiplier"] = 1.0
	if not from_act2:
		reset_prologue(true)
		story_flags["ch0_ending"] = "A"
		story_flags["ch0_unlocked_truth_archive"] = true
		story_flags["ch1_met_rhein"] = true
		story_flags["ch1_accepted_rhein_pact"] = true
		story_flags["ch1_met_vera"] = true
		story_flags["ch1_vera_allied"] = true
		story_flags["ch1_spire_awakened"] = true
		story_flags["ch2_met_archivist"] = true
		story_flags["ch2_core_stabilized"] = true
		character_affinity["erin"] = 3
		character_affinity["cassius"] = 2
		character_affinity["rhein"] = 2
		character_affinity["vera"] = 2
		unlock_archive("archive_black_stone")
		unlock_archive("archive_armor_scales")
		unlock_archive("archive_compass_anomaly")
		unlock_archive("archive_workshop_rhein")
		unlock_archive("archive_vera_observatory")
		unlock_archive("archive_spire_awakening")
		unlock_archive("archive_spire_hearth")
		unlock_archive("archive_the_archivist")
	unlock_archive("archive_apex_core")
	progress = {
		"chapter_id": "ch3",
		"story_path": "res://data/stories/ch3_apex_intro.json",
		"node_id": "c3_entry",
		"location_label": "第三幕终章 · 大统一之声",
	}


func set_flag(key: String, value: Variant) -> void:
	story_flags[key] = value
	if key == "ch0_unlocked_truth_archive" and bool(value):
		unlock_archive("archive_armor_scales")
		story_flags["ch0_ending"] = "A"


func get_flag(key: String, default_val: Variant = false) -> Variant:
	return story_flags.get(key, default_val)


func set_intel(key: String, value: Variant) -> void:
	codex_intel[key] = value


func get_intel(key: String, default_val: Variant = false) -> Variant:
	return codex_intel.get(key, default_val)


func unlock_archive(archive_id: String) -> void:
	if archive_id.is_empty():
		return
	if not unlocked_archives.has(archive_id):
		unlocked_archives.append(archive_id)


func has_archive(archive_id: String) -> bool:
	return unlocked_archives.has(archive_id)


func record_discovered_formation(recipe_id: String) -> void:
	if recipe_id.is_empty() or recipe_id == "none":
		return
	if not discovered_formations.has(recipe_id):
		discovered_formations.append(recipe_id)
	var recipes: Array = codex_intel.get("unlocked_recipes", [])
	if not recipes.has(recipe_id):
		recipes.append(recipe_id)
		codex_intel["unlocked_recipes"] = recipes


func record_ending(ending_id: String) -> void:
	if ending_id.is_empty():
		return
	if not unlocked_endings.has(ending_id):
		unlocked_endings.append(ending_id)
	playthrough_count += 1
	save_meta_snapshot()


func has_ending(ending_id: String) -> bool:
	return unlocked_endings.has(ending_id)


func add_affinity(char_id: String, delta: int) -> void:
	character_affinity[char_id] = int(character_affinity.get(char_id, 0)) + delta


func get_total_affinity() -> int:
	return (
		int(character_affinity.get("erin", 0))
		+ int(character_affinity.get("cassius", 0))
		+ int(character_affinity.get("rhein", 0))
		+ int(character_affinity.get("vera", 0))
	)


func is_true_ending_eligible() -> bool:
	var has_ch0_truth := bool(get_flag("ch0_unlocked_truth_archive", false)) or String(get_flag("ch0_ending", "")) == "A" or has_archive("archive_armor_scales")
	var has_ch1_truth := bool(get_flag("ch1_spire_awakened", false)) or has_archive("archive_spire_awakening")
	var has_core_sync := bool(get_flag("ch2_core_stabilized", false)) or bool(get_flag("ch3_perfect_calibration", false)) or bool(battle_outcomes.get("broken_by_weakness_circle", false))
	var high_bond := get_total_affinity() >= 6
	return has_ch0_truth and has_ch1_truth and has_core_sync and high_bond


func update_progress(chapter_id: String, story_path: String, node_id: String, location_label: String = "") -> void:
	progress["chapter_id"] = chapter_id
	progress["story_path"] = story_path
	progress["node_id"] = node_id
	if not location_label.is_empty():
		progress["location_label"] = location_label


func apply_modifier(key: String, value: Variant) -> void:
	if key == "player_start_force" and value is Dictionary:
		var merged: Dictionary = combat_modifiers.get("player_start_force", {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}).duplicate()
		for elem in ["G", "E", "S", "W"]:
			if value.has(elem):
				merged[elem] = float(merged.get(elem, 0.0)) + float(value[elem])
		combat_modifiers["player_start_force"] = merged
	else:
		combat_modifiers[key] = value


func get_modifier(key: String, default_val: Variant = null) -> Variant:
	return combat_modifiers.get(key, default_val)


func record_battle_outcome(outcome: Dictionary) -> void:
	for key in outcome.keys():
		battle_outcomes[key] = outcome[key]
	total_circles_cast += int(outcome.get("circles_cast_count", 0))
	# 若在序章或终章战败，艾琳会在战后自动教给主角对应弱点/校准协议，便于重战翻盘
	var bid := String(battle_outcomes.get("last_battle_id", ""))
	var res := String(battle_outcomes.get("result", ""))
	if bid == "ch0_boss_warden" and res == "defeat":
		codex_intel["boss_warden_weakness_known"] = true
	elif bid == "ch3_boss_archivist" and res == "defeat":
		codex_intel["ch3_archivist_protocol_known"] = true
	save_meta_snapshot()


func evaluate_condition(cond: Dictionary) -> bool:
	if cond.is_empty():
		return true
	if cond.has("true_ending_eligible"):
		return is_true_ending_eligible() == bool(cond["true_ending_eligible"])
	if cond.has("min_total_affinity"):
		return get_total_affinity() >= int(cond["min_total_affinity"])
	if cond.has("flag"):
		var expected: Variant = cond.get("equals", true)
		return get_flag(String(cond["flag"]), false) == expected
	if cond.has("intel"):
		var expected_i: Variant = cond.get("equals", true)
		return get_intel(String(cond["intel"]), false) == expected_i
	if cond.has("outcome"):
		var expected_o: Variant = cond.get("equals", "")
		return battle_outcomes.get(String(cond["outcome"]), null) == expected_o
	if cond.has("archive"):
		var expected_a := bool(cond.get("equals", true))
		return has_archive(String(cond["archive"])) == expected_a
	return true


func to_dict() -> Dictionary:
	return {
		"version": 3,
		"story_flags": story_flags.duplicate(true),
		"codex_intel": codex_intel.duplicate(true),
		"combat_modifiers": combat_modifiers.duplicate(true),
		"battle_outcomes": battle_outcomes.duplicate(true),
		"progress": progress.duplicate(true),
		"unlocked_archives": unlocked_archives.duplicate(),
		"discovered_formations": discovered_formations.duplicate(),
		"character_affinity": character_affinity.duplicate(true),
		"total_circles_cast": total_circles_cast,
		"unlocked_endings": unlocked_endings.duplicate(),
		"playthrough_count": playthrough_count,
	}


func from_dict(data: Dictionary) -> void:
	reset_prologue(false)
	if data.has("story_flags") and data["story_flags"] is Dictionary:
		for k in data["story_flags"].keys():
			story_flags[k] = data["story_flags"][k]
	if data.has("codex_intel") and data["codex_intel"] is Dictionary:
		for k in data["codex_intel"].keys():
			codex_intel[k] = data["codex_intel"][k]
	if data.has("combat_modifiers") and data["combat_modifiers"] is Dictionary:
		for k in data["combat_modifiers"].keys():
			combat_modifiers[k] = data["combat_modifiers"][k]
	if data.has("battle_outcomes") and data["battle_outcomes"] is Dictionary:
		for k in data["battle_outcomes"].keys():
			battle_outcomes[k] = data["battle_outcomes"][k]
	if data.has("progress") and data["progress"] is Dictionary:
		for k in data["progress"].keys():
			progress[k] = data["progress"][k]
	if data.has("unlocked_archives") and data["unlocked_archives"] is Array:
		unlocked_archives.clear()
		for item in data["unlocked_archives"]:
			unlock_archive(String(item))
	if data.has("discovered_formations") and data["discovered_formations"] is Array:
		discovered_formations.clear()
		for item in data["discovered_formations"]:
			record_discovered_formation(String(item))
	if data.has("character_affinity") and data["character_affinity"] is Dictionary:
		for k in data["character_affinity"].keys():
			character_affinity[k] = int(data["character_affinity"][k])
	total_circles_cast = int(data.get("total_circles_cast", 0))
	if data.has("unlocked_endings") and data["unlocked_endings"] is Array:
		unlocked_endings.clear()
		for item in data["unlocked_endings"]:
			var eid := String(item)
			if not eid.is_empty() and not unlocked_endings.has(eid):
				unlocked_endings.append(eid)
	playthrough_count = int(data.get("playthrough_count", 0))


func meta_to_dict() -> Dictionary:
	return {
		"version": 1,
		"unlocked_archives": unlocked_archives.duplicate(),
		"discovered_formations": discovered_formations.duplicate(),
		"unlocked_endings": unlocked_endings.duplicate(),
		"playthrough_count": playthrough_count,
	}


func apply_meta_dict(meta: Dictionary) -> void:
	if meta.has("unlocked_archives") and meta["unlocked_archives"] is Array:
		for item in meta["unlocked_archives"]:
			unlock_archive(String(item))
	if meta.has("discovered_formations") and meta["discovered_formations"] is Array:
		for item in meta["discovered_formations"]:
			record_discovered_formation(String(item))
	if meta.has("unlocked_endings") and meta["unlocked_endings"] is Array:
		for item in meta["unlocked_endings"]:
			var eid := String(item)
			if not eid.is_empty() and not unlocked_endings.has(eid):
				unlocked_endings.append(eid)
	playthrough_count = maxi(playthrough_count, int(meta.get("playthrough_count", 0)))


func save_meta_snapshot(path: String = META_SAVE_PATH) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(meta_to_dict(), "\t"))
	return OK


func load_meta_snapshot(path: String = META_SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return false
	apply_meta_dict(parsed as Dictionary)
	return true


func has_save(path: String = SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


func save_snapshot(path: String = SAVE_PATH) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "\t"))
	save_meta_snapshot()
	return OK


func load_snapshot(path: String = SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return false
	from_dict(parsed as Dictionary)
	load_meta_snapshot()
	return true

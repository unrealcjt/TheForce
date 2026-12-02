extends Node
## 四大基本力炼金魔法阵解析引擎。
## 将充能向量 (G, E, S, W) 归一化为占比向量，并按三层规则解析为 11 种阵型 + 连续参数微调。

const ELEMENTS: PackedStringArray = ["G", "E", "S", "W"]
const DEFAULT_THRESHOLD := 100.0

const ELEMENT_META: Dictionary = {
	"G": {
		"name": "重渊",
		"physics": "引力",
		"color": Color(0.56, 0.24, 0.92, 1.0),
		"hint": "重劈 [F] / 引导 [1]",
	},
	"E": {
		"name": "曜弧",
		"physics": "电磁力",
		"color": Color(0.20, 0.78, 1.00, 1.0),
		"hint": "轻斩 [LMB] / 引导 [2]",
	},
	"S": {
		"name": "核契",
		"physics": "强核力",
		"color": Color(1.00, 0.30, 0.16, 1.0),
		"hint": "弹反 [RMB] / 引导 [3]",
	},
	"W": {
		"name": "蚀变",
		"physics": "弱核力",
		"color": Color(0.24, 0.92, 0.48, 1.0),
		"hint": "蚀刺 [E] / 闪避 / 引导 [4]",
	},
}

const FORMATION_CATALOG: Dictionary = {
	"grand_unification": {
		"id": "grand_unification",
		"name": "大统一奇点",
		"subtitle": "四力统合禁阵 (G+E+S+W)",
		"category": "unification",
		"elements": ["G", "E", "S", "W"],
		"base_radius": 6.5,
		"base_duration": 4.5,
		"base_damage": 160.0,
		"base_dot": 22.0,
		"pull_strength": 11.0,
		"slow_factor": 0.45,
		"armor_pierce": 1.0,
		"breaks_strong_armor": true,
		"description": "四力高度均衡引发的局域法则坍缩：聚拢、重压、真伤爆破并瓦解一切核契圣甲。",
	},
	"pure_G": {
		"id": "pure_G",
		"name": "重渊引力井",
		"subtitle": "纯引力阵 (G)",
		"category": "pure",
		"elements": ["G"],
		"base_radius": 5.8,
		"base_duration": 5.5,
		"base_damage": 55.0,
		"base_dot": 14.0,
		"pull_strength": 10.5,
		"slow_factor": 0.45,
		"armor_pierce": 0.2,
		"breaks_strong_armor": false,
		"description": "强力向心引力牵引与大幅减速，持续碾压领域内的目标。",
	},
	"pure_E": {
		"id": "pure_E",
		"name": "曜弧雷网",
		"subtitle": "纯电磁阵 (E)",
		"category": "pure",
		"elements": ["E"],
		"base_radius": 5.5,
		"base_duration": 5.0,
		"base_damage": 65.0,
		"base_dot": 20.0,
		"pull_strength": 0.0,
		"slow_factor": 0.85,
		"armor_pierce": 0.25,
		"player_speed_boost": 1.30,
		"breaks_strong_armor": false,
		"description": "高频落雷与电弧冲击，同时为自身提供电磁疾行加速。",
	},
	"pure_S": {
		"id": "pure_S",
		"name": "核契聚变牢",
		"subtitle": "纯强核阵 (S)",
		"category": "pure",
		"elements": ["S"],
		"base_radius": 3.8,
		"base_duration": 3.2,
		"base_damage": 135.0,
		"base_dot": 8.0,
		"pull_strength": 2.0,
		"slow_factor": 0.35,
		"armor_pierce": 0.15,
		"delayed_burst": true,
		"breaks_strong_armor": false,
		"description": "极近距离晶格拘束，蓄压后触发高额单体聚变爆破。",
	},
	"pure_W": {
		"id": "pure_W",
		"name": "蚀变衰败域",
		"subtitle": "纯弱核阵 (W)",
		"category": "pure",
		"elements": ["W"],
		"base_radius": 5.2,
		"base_duration": 6.0,
		"base_damage": 40.0,
		"base_dot": 24.0,
		"pull_strength": 0.0,
		"slow_factor": 0.78,
		"armor_pierce": 0.90,
		"breaks_strong_armor": false,
		"description": "穿透护甲的持续衰变余烬，无视大部分常规防御。",
	},
	"dual_G_E": {
		"id": "dual_G_E",
		"name": "磁暴漩涡",
		"subtitle": "引力 + 电磁 (G+E)",
		"category": "dual",
		"elements": ["G", "E"],
		"base_radius": 6.2,
		"base_duration": 5.2,
		"base_damage": 75.0,
		"base_dot": 22.0,
		"pull_strength": 9.0,
		"slow_factor": 0.55,
		"armor_pierce": 0.30,
		"breaks_strong_armor": false,
		"description": "引力聚拢配合高频磁暴电弧，兼具控场与持续雷击。",
	},
	"dual_G_S": {
		"id": "dual_G_S",
		"name": "超密塌缩",
		"subtitle": "引力 + 强核 (G+S)",
		"category": "dual",
		"elements": ["G", "S"],
		"base_radius": 4.8,
		"base_duration": 3.4,
		"base_damage": 155.0,
		"base_dot": 10.0,
		"pull_strength": 11.5,
		"slow_factor": 0.30,
		"armor_pierce": 0.35,
		"delayed_burst": true,
		"breaks_strong_armor": false,
		"description": "先以重力死死定身，再向中心引爆高倍率恒星级核爆。",
	},
	"dual_G_W": {
		"id": "dual_G_W",
		"name": "熵寂深渊",
		"subtitle": "引力 + 弱核 (G+W)",
		"category": "dual",
		"elements": ["G", "W"],
		"base_radius": 5.6,
		"base_duration": 5.8,
		"base_damage": 85.0,
		"base_dot": 26.0,
		"pull_strength": 8.5,
		"slow_factor": 0.42,
		"armor_pierce": 0.95,
		"breaks_strong_armor": true,
		"description": "重压与衰变共振：彻底瓦解『核契』重甲结构并造成高额穿透衰伤！",
	},
	"dual_E_S": {
		"id": "dual_E_S",
		"name": "磁约束刃域",
		"subtitle": "电磁 + 强核 (E+S)",
		"category": "dual",
		"elements": ["E", "S"],
		"base_radius": 4.6,
		"base_duration": 5.5,
		"base_damage": 70.0,
		"base_dot": 14.0,
		"pull_strength": 0.0,
		"slow_factor": 0.80,
		"armor_pierce": 0.40,
		"weapon_buff_duration": 10.0,
		"weapon_damage_mult": 1.45,
		"breaks_strong_armor": false,
		"description": "将聚变电弧约束于自身剑刃，10秒内近战武技附带高额爆裂增伤。",
	},
	"dual_E_W": {
		"id": "dual_E_W",
		"name": "裂变弧光",
		"subtitle": "电磁 + 弱核 (E+W)",
		"category": "dual",
		"elements": ["E", "W"],
		"base_radius": 5.6,
		"base_duration": 5.4,
		"base_damage": 80.0,
		"base_dot": 28.0,
		"pull_strength": 0.0,
		"slow_factor": 0.72,
		"armor_pierce": 0.85,
		"breaks_strong_armor": false,
		"description": "穿透护甲的高频衰变电弧，持续叠层并造成高额破防雷伤。",
	},
	"dual_S_W": {
		"id": "dual_S_W",
		"name": "禁忌炼成",
		"subtitle": "强核 + 弱核 (S+W)",
		"category": "dual",
		"elements": ["S", "W"],
		"base_radius": 4.6,
		"base_duration": 4.0,
		"base_damage": 115.0,
		"base_dot": 18.0,
		"pull_strength": 1.5,
		"slow_factor": 0.65,
		"armor_pierce": 1.0,
		"convert_armor_bonus": 65.0,
		"breaks_strong_armor": false,
		"description": "不稳定核素转化：若目标正处于护甲强化态，直接转化其能量造成巨额真伤。",
	},
}


func normalize_forces(forces: Dictionary) -> Dictionary:
	var g := maxf(0.0, float(forces.get("G", 0.0)))
	var e := maxf(0.0, float(forces.get("E", 0.0)))
	var s := maxf(0.0, float(forces.get("S", 0.0)))
	var w := maxf(0.0, float(forces.get("W", 0.0)))
	var total := g + e + s + w
	if total <= 0.0001:
		return {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0, "total": 0.0}
	return {
		"G": g / total,
		"E": e / total,
		"S": s / total,
		"W": w / total,
		"total": total,
	}


func blend_force_color(ratios: Dictionary) -> Color:
	var g := float(ratios.get("G", 0.0))
	var e := float(ratios.get("E", 0.0))
	var s := float(ratios.get("S", 0.0))
	var w := float(ratios.get("W", 0.0))
	var sum := g + e + s + w
	if sum <= 0.0001:
		return Color(0.65, 0.72, 0.85, 1.0)
	var c := Color(0.0, 0.0, 0.0, 1.0)
	for elem in ELEMENTS:
		var weight := float(ratios.get(elem, 0.0)) / sum
		var ec: Color = ELEMENT_META[elem]["color"]
		c.r += ec.r * weight
		c.g += ec.g * weight
		c.b += ec.b * weight
	return c


func resolve(forces: Dictionary, threshold: float = DEFAULT_THRESHOLD) -> Dictionary:
	var norm := normalize_forces(forces)
	var total := float(norm["total"])
	if total <= 0.0001:
		return {
			"ready": false,
			"id": "empty",
			"name": "未充能",
			"subtitle": "挥剑注能或按住 [Q] 引导原质",
			"category": "empty",
			"ratios": {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0},
			"total": 0.0,
			"threshold": threshold,
			"primary_color": Color(0.5, 0.55, 0.65, 1.0),
			"secondary_color": Color(0.3, 0.35, 0.45, 1.0),
		}

	var ratios := {
		"G": float(norm["G"]),
		"E": float(norm["E"]),
		"S": float(norm["S"]),
		"W": float(norm["W"]),
	}

	# 按占比降序排列
	var ranked: Array[Dictionary] = []
	for elem in ELEMENTS:
		ranked.append({"elem": elem, "ratio": float(ratios[elem])})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if is_equal_approx(float(a["ratio"]), float(b["ratio"])):
			return ELEMENTS.find(String(a["elem"])) < ELEMENTS.find(String(b["elem"]))
		return float(a["ratio"]) > float(b["ratio"])
	)

	var top1_elem := String(ranked[0]["elem"])
	var top1_ratio := float(ranked[0]["ratio"])
	var top2_elem := String(ranked[1]["elem"])
	var top2_ratio := float(ranked[1]["ratio"])
	var min_ratio := float(ranked[3]["ratio"])

	var formation_id := ""
	if min_ratio >= 0.20:
		formation_id = "grand_unification"
	elif top1_ratio >= 0.65 or top2_ratio < 0.25:
		formation_id = "pure_" + top1_elem
	else:
		formation_id = _canonical_dual_id(top1_elem, top2_elem)

	var base: Dictionary = FORMATION_CATALOG[formation_id]
	var power_scale := clampf(total / maxf(threshold, 1.0), 1.0, 1.35)

	# 第二层：占比连续微调（G 扩半径与持续，E 提节奏，S 提爆破伤害，W 提穿透与衰伤）
	var radius := float(base["base_radius"]) * (0.85 + float(ratios["G"]) * 0.45 + float(ratios["E"]) * 0.15)
	var duration := float(base["base_duration"]) * (0.85 + float(ratios["G"]) * 0.35 + float(ratios["W"]) * 0.25)
	var burst_damage := float(base["base_damage"]) * (0.85 + float(ratios["S"]) * 0.50 + float(ratios["E"]) * 0.15) * power_scale
	var dot_damage := float(base["base_dot"]) * (0.85 + float(ratios["W"]) * 0.55 + float(ratios["E"]) * 0.20) * power_scale
	var armor_pierce := clampf(float(base["armor_pierce"]) + float(ratios["W"]) * 0.25, 0.0, 1.0)
	var pull_strength := float(base["pull_strength"]) * (0.80 + float(ratios["G"]) * 0.50)

	var primary_color: Color = ELEMENT_META[top1_elem]["color"]
	var secondary_color: Color = ELEMENT_META[top2_elem]["color"] if top2_ratio >= 0.15 else primary_color.lightened(0.25)
	if formation_id == "grand_unification":
		primary_color = Color(0.95, 0.92, 1.0, 1.0)
		secondary_color = Color(0.45, 0.85, 1.0, 1.0)

	return {
		"ready": total >= threshold,
		"id": formation_id,
		"name": String(base["name"]),
		"subtitle": String(base["subtitle"]),
		"description": String(base["description"]),
		"category": String(base["category"]),
		"elements": base["elements"],
		"ratios": ratios,
		"dominant": top1_elem,
		"secondary": top2_elem,
		"total": total,
		"threshold": threshold,
		"radius": radius,
		"duration": duration,
		"burst_damage": burst_damage,
		"dot_damage": dot_damage,
		"pull_strength": pull_strength,
		"slow_factor": float(base["slow_factor"]),
		"armor_pierce": armor_pierce,
		"delayed_burst": bool(base.get("delayed_burst", false)),
		"breaks_strong_armor": bool(base.get("breaks_strong_armor", false)),
		"player_speed_boost": float(base.get("player_speed_boost", 1.0)),
		"weapon_buff_duration": float(base.get("weapon_buff_duration", 0.0)),
		"weapon_damage_mult": float(base.get("weapon_damage_mult", 1.0)),
		"convert_armor_bonus": float(base.get("convert_armor_bonus", 0.0)),
		"primary_color": primary_color,
		"secondary_color": secondary_color,
		"blended_color": blend_force_color(ratios),
	}


func _canonical_dual_id(a: String, b: String) -> String:
	var idx_a := ELEMENTS.find(a)
	var idx_b := ELEMENTS.find(b)
	if idx_a <= idx_b:
		return "dual_%s_%s" % [a, b]
	return "dual_%s_%s" % [b, a]

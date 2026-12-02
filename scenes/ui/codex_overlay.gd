extends Control
## 全局四力法典与档案库弹窗（CodexOverlay）：
## 可在标题界面、2D AVG 顶栏或 3D 战斗暂停菜单随时打开，实时同步 AlchemyResolver 与 GameBlackboard。

@onready var tab_formations_btn: Button = $Center/Panel/VBox/TabRow/FormationsTab
@onready var tab_archives_btn: Button = $Center/Panel/VBox/TabRow/ArchivesTab
@onready var tab_status_btn: Button = $Center/Panel/VBox/TabRow/StatusTab
@onready var close_btn: Button = $Center/Panel/VBox/HeaderRow/CloseButton
@onready var content_label: RichTextLabel = $Center/Panel/VBox/Scroll/ContentLabel

var _current_tab: int = 0

const FORMATION_CODEX_LIST: Array[Dictionary] = [
	{"id": "grand_unification", "rule": "四力均 ≥ 20%", "title": "大统一奇点 (G+E+S+W)", "desc": "禁忌四力调和阵：全屏重压聚怪 + 连雷 + 核爆 + 直接瓦解强核圣甲。"},
	{"id": "dual_G_W", "rule": "G 与 W 均 ≥ 25%（最高两项）", "title": "熵寂深渊 (G+W) ★ 克制核契圣甲", "desc": "引力压垮晶格支撑、弱力从内部蚀穿强核锁链，直接粉碎重甲并引发 5 秒破防硬直。"},
	{"id": "dual_G_E", "rule": "G 与 E 均 ≥ 25%（最高两项）", "title": "磁暴漩涡 (G+E) ★ 多敌群控神技", "desc": "向心引力将多名敌人拽向阵心聚拢，同时降下高频感电落雷，清场效率极高。"},
	{"id": "dual_G_S", "rule": "G 与 S 均 ≥ 25%（最高两项）", "title": "超密塌缩 (G+S)", "desc": "强牵引定身后触发超高倍率聚变核心爆破，适合对精英与 Boss 打出爆发斩杀。"},
	{"id": "dual_E_S", "rule": "E 与 S 均 ≥ 25%（最高两项）", "title": "磁约束刃域 (E+S)", "desc": "展开高能磁约束刃域，持续期间强化主角武器近战伤害（+45%）与移速。"},
	{"id": "dual_E_W", "rule": "E 与 W 均 ≥ 25%（最高两项）", "title": "裂变弧光 (E+W)", "desc": "无视部分护甲的传染性衰变电弧，兼具持续侵蚀与高机动增速。"},
	{"id": "dual_S_W", "rule": "S 与 W 均 ≥ 25%（最高两项）", "title": "禁忌炼成 (S+W)", "desc": "将敌方的护甲与强化状态强行衰变转化为延迟核爆真实伤害。"},
	{"id": "pure_G", "rule": "G ≥ 65%", "title": "重渊引力井 (纯 G)", "desc": "超大范围向心牵引与强力减速场，掌控全场站位节奏。"},
	{"id": "pure_E", "rule": "E ≥ 65%", "title": "曜弧雷网 (纯 E)", "desc": "高频落雷打击范围内所有敌人，并赋予主角高额移速加成。"},
	{"id": "pure_S", "rule": "S ≥ 65%", "title": "核契聚变牢 (纯 S)", "desc": "紧凑晶格牢笼短暂延迟后爆发极高单体聚变伤害。"},
	{"id": "pure_W", "rule": "W ≥ 65%", "title": "蚀变衰败域 (纯 W)", "desc": "穿透护甲的持续衰变领域，稳定削减高防目标生命。"},
]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	tab_formations_btn.pressed.connect(func() -> void: _select_tab(0))
	tab_archives_btn.pressed.connect(func() -> void: _select_tab(1))
	tab_status_btn.pressed.connect(func() -> void: _select_tab(2))
	close_btn.pressed.connect(close_codex)
	EventBus.codex_open_requested.connect(open_codex)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_codex()


func open_codex(default_tab: int = 0) -> void:
	visible = true
	AudioManager.play_sfx("ui_click", -6.0)
	_select_tab(clampi(default_tab, 0, 2))


func close_codex() -> void:
	visible = false
	AudioManager.play_sfx("ui_click", -8.0)


func _select_tab(tab_idx: int) -> void:
	_current_tab = tab_idx
	tab_formations_btn.disabled = (tab_idx == 0)
	tab_archives_btn.disabled = (tab_idx == 1)
	tab_status_btn.disabled = (tab_idx == 2)
	match tab_idx:
		0: _render_formations()
		1: _render_archives()
		2: _render_status()


func _render_formations() -> void:
	var lines: PackedStringArray = []
	var disc_count := GameBlackboard.discovered_formations.size()
	lines.append("[b][color=#f6d78a]四力炼金魔法阵图鉴[/color][/b]  [color=#9cb6d8]（已亲手展开：%d / 11）[/color]" % disc_count)
	lines.append("[color=#b5bfd4]总充能达到 100 后按 [R] 展开，四力占比（G/E/S/W）决定阵型，且具体比例连续微调半径、牵引、破甲与爆发倍率。[/color]")
	lines.append("")
	for item in FORMATION_CODEX_LIST:
		var fid := String(item["id"])
		var discovered := GameBlackboard.discovered_formations.has(fid)
		var badge := "[color=#69f0a4]【已实证】[/color]" if discovered else "[color=#8892a8]【理论配方】[/color]"
		lines.append("%s [b][color=#e8eefc]%s[/color][/b]  [color=#9ec4ff]条件：%s[/color]" % [badge, String(item["title"]), String(item["rule"])])
		lines.append("    [color=#cfd5e4]%s[/color]" % String(item["desc"]))
		lines.append("")
	content_label.text = "\n".join(lines)


func _render_archives() -> void:
	var lines: PackedStringArray = []
	var total := GameBlackboard.ARCHIVE_CATALOG.size()
	var unlocked := GameBlackboard.unlocked_archives.size()
	lines.append("[b][color=#f6d78a]世界观与异变档案库[/color][/b]  [color=#9cb6d8]（已解锁：%d / %d）[/color]" % [unlocked, total])
	lines.append("")
	for aid in GameBlackboard.ARCHIVE_CATALOG.keys():
		var meta: Dictionary = GameBlackboard.ARCHIVE_CATALOG[aid]
		if GameBlackboard.has_archive(String(aid)):
			lines.append("[b][color=#8be9b8]%s[/color][/b]  [color=#9ea8be](%s)[/color]" % [String(meta["title"]), String(meta["chapter"])])
			lines.append("[color=#e2e5ef]%s[/color]" % String(meta["body"]))
		else:
			lines.append("[b][color=#6c7388]■ 未解锁档案[/color][/b]  [color=#5e6578](%s — 通过剧情抉择或特定破甲结局解锁)[/color]" % String(meta["chapter"]))
		lines.append("")
	content_label.text = "\n".join(lines)


func _render_status() -> void:
	var lines: PackedStringArray = []
	lines.append("[b][color=#f6d78a]核心人物与当前联动状态（GameBlackboard）[/color][/b]")
	lines.append("")
	lines.append("[b][color=#76c8ff]● 兰斯 (Lance)[/color][/b] — 边陲佣兵 / 无律・全四力调和者")
	lines.append("[b][color=#6ef0a4]● 艾琳 (Erin)[/color][/b] — 灰岩镇杂货炼金学徒 / 弱核力(W)观察者  [color=#c8d0e0]信赖度：%d[/color]" % int(GameBlackboard.character_affinity.get("erin", 0)))
	lines.append("[b][color=#ff8a73]● 卡西乌斯 (Cassius)[/color][/b] — 教会见习圣骑士 / 强核力(S)圣甲  [color=#c8d0e0]信赖度：%d[/color]" % int(GameBlackboard.character_affinity.get("cassius", 0)))
	if bool(GameBlackboard.get_flag("ch1_met_rhein", false)):
		lines.append("[b][color=#ffd166]● 雷恩 (Rhein)[/color][/b] — 炼金工坊首席猎手 / 电磁力(E)迅雷剑  [color=#c8d0e0]信赖度：%d[/color]" % int(GameBlackboard.character_affinity.get("rhein", 0)))
	else:
		lines.append("[color=#70788c]● ？？？ — 第一幕前半段解锁人物档案[/color]")
	if bool(GameBlackboard.get_flag("ch1_met_vera", false)):
		lines.append("[b][color=#c896ff]● 薇拉 (Vera)[/color][/b] — 王都占星院观测长 / 引力(G)星轨师  [color=#c8d0e0]信赖度：%d[/color]" % int(GameBlackboard.character_affinity.get("vera", 0)))
	else:
		lines.append("[color=#70788c]● ？？？ — 第一幕终章解锁人物档案[/color]")
	if bool(GameBlackboard.get_flag("ch2_met_archivist", false)):
		lines.append("[b][color=#bcecff]● 沉默司铎 (The Archivist)[/color][/b] — 尖塔历代守望者 / 大统一残响（上个纪元胜者）")
	else:
		lines.append("[color=#70788c]● ？？？ — 第二幕终章解锁幕后人物档案[/color]")
	lines.append("")
	lines.append("[b][color=#9cd2ff]— 跨章节关键黑板记录 —[/color][/b]")
	var ch0_end := String(GameBlackboard.get_flag("ch0_ending", ""))
	lines.append("• 序章走向：%s" % ("未完成" if ch0_end.is_empty() else ("结局 %s" % ch0_end)))
	lines.append("• 圣甲物理弱点情报：%s" % ("已掌握 (G+W 熵寂深渊)" if bool(GameBlackboard.get_intel("boss_warden_weakness_known", false)) else "未获知"))
	lines.append("• 铁桥多敌群控战术情报：%s" % ("已掌握 (G+E 磁暴漩涡)" if bool(GameBlackboard.get_intel("ch1_bridge_tactic_known", false)) else "未获知"))
	lines.append("• 最近一场战果：%s（本场法阵 %d 次 / 累计 %d 次）" % [
		String(GameBlackboard.battle_outcomes.get("result", "暂无")),
		int(GameBlackboard.battle_outcomes.get("circles_cast_count", 0)),
		GameBlackboard.total_circles_cast
	])
	lines.append("• 真・隐藏结局条件：%s" % ("★ 已达成（可于塔顶解锁《归于日常》）" if GameBlackboard.is_true_ending_eligible() else "未满足（需真相档案链 + 同伴总信赖度 ≥ 6）"))
	lines.append("")
	lines.append("[b][color=#f6d78a]— 全剧终局徽章与多周目继承（%d / %d · 通关 %d 周目） —[/color][/b]" % [
		GameBlackboard.unlocked_endings.size(),
		GameBlackboard.ENDING_BADGES.size(),
		GameBlackboard.playthrough_count
	])
	for eid in GameBlackboard.ENDING_BADGES.keys():
		var meta: Dictionary = GameBlackboard.ENDING_BADGES[eid]
		if GameBlackboard.has_ending(String(eid)):
			lines.append("[color=#69f0a4]【已达成】%s[/color] — [color=#cfd5e4]%s[/color]" % [String(meta["title"]), String(meta["tag"])])
		else:
			lines.append("[color=#6c7388]【未解锁】%s[/color] — [color=#5e6578]%s[/color]" % [String(meta["title"]), String(meta["tag"])])
	content_label.text = "\n".join(lines)

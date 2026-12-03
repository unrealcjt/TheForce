extends SceneTree
## Headless 自动化测试套件：校验 AlchemyResolver 11 种阵型、序章与第一幕剧本 JSON 连通性、
## Blackboard 跨章存档与图鉴档案、多敌遭遇配置、全部 2D/3D 资产、程序化音效与全部 PackedScene 加载。

var _failures: PackedStringArray = []


func _initialize() -> void:
	print("=== TheForce Headless Verification Suite (Godot 4.7.2) ===")
	_test_alchemy_resolver()
	_test_story_json("res://data/stories/ch0_intro.json", ["n1_1", "n2_4", "n2_combat"])
	_test_story_json("res://data/stories/ch0_aftermath.json", ["n4a_1", "n4a_end", "n4b_1", "n4b_end", "n4c_1", "n4c_end"])
	_test_story_json("res://data/stories/ch1_compass_intro.json", ["c1_entry", "c1_branch_ch0", "c1_choice_1", "c1_start_combat"])
	_test_story_json("res://data/stories/ch1_compass_aftermath.json", ["c1a_win_1", "c1a_retreat_1", "c1a_choice_pact", "c1a_end"])
	_test_story_json("res://data/stories/ch1_observatory_intro.json", ["c1f_entry", "c1f_branch_cassius", "c1f_choice_1", "c1f_start_combat"])
	_test_story_json("res://data/stories/ch1_observatory_aftermath.json", ["c1fa_sync_1", "c1fa_sync_end", "c1fa_win_1", "c1fa_defeat_1"])
	_test_story_json("res://data/stories/ch2_spire_intro.json", ["c2_entry", "c2_branch_cassius", "c2_choice_alliance", "c2_start_combat"])
	_test_story_json("res://data/stories/ch2_spire_aftermath.json", ["c2a_sync_1", "c2a_archivist_1", "c2a_sync_end", "c2a_defeat_1"])
	_test_story_json("res://data/stories/ch3_apex_intro.json", ["c3_entry", "c3_branch_bond", "c3_choice_resonance", "c3_start_combat"])
	_test_story_json("res://data/stories/ch3_apex_aftermath.json", ["c3a_sync_1", "c3a_unmasked_1", "c3a_final_choice", "c3_end1_final", "c3_end2_final", "c3_end3_final", "c3a_defeat_1"])
	_test_encounters_json()
	_test_blackboard()
	_test_vn_assets()
	_test_3d_glb_models()
	_test_vfx_shaders()
	_test_audio_manager()
	_test_scenes()

	if _failures.is_empty():
		print("=== ALL CHECKS PASSED (0 failures) ===")
		quit(0)
	else:
		print("=== VERIFICATION FAILED (%d errors) ===" % _failures.size())
		for err in _failures:
			printerr("  [FAIL] " + err)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
	else:
		print("  [PASS] " + msg)


func _test_alchemy_resolver() -> void:
	print("-- Testing AlchemyResolver (11 formations + ratio modulation) --")
	var resolver_script: GDScript = load("res://autoload/alchemy_resolver.gd")
	var resolver: Node = resolver_script.new()

	var empty_r: Dictionary = resolver.call("resolve", {"G": 0, "E": 0, "S": 0, "W": 0})
	_assert(not bool(empty_r["ready"]) and String(empty_r["id"]) == "empty", "Empty vessel returns not ready")

	var under_r: Dictionary = resolver.call("resolve", {"G": 40, "E": 0, "S": 0, "W": 40})
	_assert(not bool(under_r["ready"]) and String(under_r["id"]) == "dual_G_W", "80/100 vessel previews dual_G_W but ready=false")

	var cases := [
		{"name": "pure_G", "f": {"G": 80, "E": 10, "S": 10, "W": 0}, "expect": "pure_G"},
		{"name": "pure_E", "f": {"G": 0, "E": 100, "S": 0, "W": 0}, "expect": "pure_E"},
		{"name": "pure_S", "f": {"G": 15, "E": 0, "S": 85, "W": 0}, "expect": "pure_S"},
		{"name": "pure_W", "f": {"G": 10, "E": 10, "S": 0, "W": 80}, "expect": "pure_W"},
		{"name": "dual_G_E", "f": {"G": 50, "E": 50, "S": 0, "W": 0}, "expect": "dual_G_E"},
		{"name": "dual_G_S", "f": {"G": 55, "E": 0, "S": 45, "W": 0}, "expect": "dual_G_S"},
		{"name": "dual_G_W", "f": {"G": 50, "E": 0, "S": 0, "W": 50}, "expect": "dual_G_W"},
		{"name": "dual_E_S", "f": {"G": 0, "E": 45, "S": 55, "W": 0}, "expect": "dual_E_S"},
		{"name": "dual_E_W", "f": {"G": 0, "E": 60, "S": 0, "W": 40}, "expect": "dual_E_W"},
		{"name": "dual_S_W", "f": {"G": 0, "E": 0, "S": 50, "W": 50}, "expect": "dual_S_W"},
		{"name": "grand_unification", "f": {"G": 25, "E": 25, "S": 25, "W": 25}, "expect": "grand_unification"},
	]
	for c in cases:
		var res: Dictionary = resolver.call("resolve", c["f"])
		_assert(bool(res["ready"]) and String(res["id"]) == String(c["expect"]), "Formation %s resolved correctly" % String(c["name"]))

	var gw: Dictionary = resolver.call("resolve", {"G": 50, "E": 0, "S": 0, "W": 50})
	_assert(bool(gw["breaks_strong_armor"]), "dual_G_W (熵寂深渊) breaks Strong-Force armor")

	var gu: Dictionary = resolver.call("resolve", {"G": 25, "E": 25, "S": 25, "W": 25})
	_assert(bool(gu["breaks_strong_armor"]), "grand_unification breaks Strong-Force armor")

	var gs_heavy_g: Dictionary = resolver.call("resolve", {"G": 60, "E": 0, "S": 40, "W": 0})
	var gs_heavy_s: Dictionary = resolver.call("resolve", {"G": 40, "E": 0, "S": 60, "W": 0})
	_assert(float(gs_heavy_g["radius"]) > float(gs_heavy_s["radius"]), "Ratio modulation: higher G gives wider radius")
	_assert(float(gs_heavy_s["burst_damage"]) > float(gs_heavy_g["burst_damage"]), "Ratio modulation: higher S gives higher burst damage")
	resolver.free()


func _test_story_json(path: String, required_ids: Array) -> void:
	print("-- Testing Story JSON: %s --" % path)
	_assert(FileAccess.file_exists(path), "Exists: " + path)
	var raw := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(raw)
	_assert(parsed is Dictionary, "Valid JSON dictionary: " + path)
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed
	var id_map: Dictionary = {}
	for n in data.get("nodes", []):
		if n is Dictionary and n.has("id"):
			id_map[String(n["id"])] = n

	for req in required_ids:
		_assert(id_map.has(String(req)), "Required node '%s' exists in %s" % [String(req), path])

	var broken_links := 0
	for nid in id_map.keys():
		var node_d: Dictionary = id_map[nid]
		if node_d.has("next"):
			var target := String(node_d["next"])
			if not target.is_empty() and not id_map.has(target):
				_failures.append("Broken next link '%s' -> '%s' in %s" % [nid, target, path])
				broken_links += 1
		for opt in node_d.get("options", []):
			if opt is Dictionary and opt.has("next"):
				var otarget := String(opt["next"])
				if not otarget.is_empty() and not id_map.has(otarget):
					_failures.append("Broken choice link '%s' -> '%s' in %s" % [nid, otarget, path])
					broken_links += 1
		for br in node_d.get("branches", []):
			if br is Dictionary and br.has("next"):
				var btarget := String(br["next"])
				if not btarget.is_empty() and not id_map.has(btarget):
					_failures.append("Broken branch link '%s' -> '%s' in %s" % [nid, btarget, path])
					broken_links += 1
	_assert(broken_links == 0, "Zero broken links in " + path)


func _test_encounters_json() -> void:
	print("-- Testing Combat Encounters JSON --")
	var path := "res://data/combat/encounters.json"
	_assert(FileAccess.file_exists(path), "Exists: " + path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	_assert(parsed is Dictionary, "Valid encounters JSON dictionary")
	if parsed is Dictionary:
		var encs: Dictionary = (parsed as Dictionary).get("encounters", {})
		_assert(encs.has("ch0_boss_warden"), "Encounter ch0_boss_warden defined")
		_assert(encs.has("ch1_bridge_ambush"), "Encounter ch1_bridge_ambush defined")
		_assert(encs.has("ch1_boss_vera"), "Encounter ch1_boss_vera defined")
		_assert(encs.has("ch2_boss_calibrator"), "Encounter ch2_boss_calibrator defined")
		_assert(encs.has("ch3_boss_archivist"), "Encounter ch3_boss_archivist defined")
		if encs.has("ch1_bridge_ambush"):
			var ch1_enemies: Array = (encs["ch1_bridge_ambush"] as Dictionary).get("enemies", [])
			_assert(ch1_enemies.size() == 3, "Act 1 multi-enemy encounter has 3 enemies")


func _test_blackboard() -> void:
	print("-- Testing GameBlackboard (Cross-Chapter, Archives, Codex, Serialization) --")
	var bb_script: GDScript = load("res://autoload/game_blackboard.gd")
	var bb: Node = bb_script.new()
	bb.call("reset_prologue")
	bb.call("apply_modifier", "player_start_force", {"G": 25, "E": 25})
	var start_f: Dictionary = bb.call("get_modifier", "player_start_force", {})
	_assert(is_equal_approx(float(start_f.get("G", 0.0)), 25.0) and is_equal_approx(float(start_f.get("E", 0.0)), 25.0), "Start force modifier applied")

	bb.call("record_battle_outcome", {"last_battle_id": "ch0_boss_warden", "result": "defeat", "broken_by_weakness_circle": false})
	_assert(bool(bb.call("get_intel", "boss_warden_weakness_known", false)), "Defeat auto-unlocks G+W weakness intel for rematch")

	bb.call("record_battle_outcome", {"last_battle_id": "ch0_boss_warden", "result": "victory", "broken_by_weakness_circle": true})
	bb.call("record_discovered_formation", "dual_G_W")
	bb.call("prepare_act1_transition", true)
	_assert(String(bb.call("get_flag", "ch0_ending", "")) == "A", "Act 1 transition records Prologue Ending A")
	_assert(bool(bb.call("has_archive", "archive_armor_scales")), "Ending A unlocks archive_armor_scales")
	_assert(is_equal_approx(float(bb.call("get_modifier", "enemy_alert_multiplier", 1.0)), 0.85), "Ending A reduces Act 1 enemy alert to 0.85")

	var snapshot: Dictionary = bb.call("to_dict")
	var bb2: Node = bb_script.new()
	bb2.call("from_dict", snapshot)
	_assert(String(bb2.call("get_flag", "ch0_ending", "")) == "A", "Serialization round-trip preserves ch0_ending")
	_assert((bb2.get("discovered_formations") as Array).has("dual_G_W"), "Serialization round-trip preserves discovered formations")

	# Act 3 True Ending eligibility + NG+ preservation tests
	bb.call("prepare_act3_transition", false)
	_assert(bool(bb.call("is_true_ending_eligible")), "Act 3 full-truth baseline satisfies True Ending eligibility")
	_assert(bool(bb.call("evaluate_condition", {"true_ending_eligible": true})), "evaluate_condition supports true_ending_eligible")
	bb.call("record_battle_outcome", {"last_battle_id": "ch3_boss_archivist", "result": "victory", "broken_by_weakness_circle": true, "circles_cast_count": 4})
	_assert(int(bb.get("total_circles_cast")) >= 4, "total_circles_cast accumulates across battles")
	bb.call("record_ending", "ending_everyday")
	_assert(bool(bb.call("has_ending", "ending_everyday")), "record_ending records True Ending badge")
	bb.call("reset_prologue", true)
	_assert((bb.get("discovered_formations") as Array).has("dual_G_W"), "NG+ reset preserves discovered formations")
	_assert(bool(bb.call("has_archive", "archive_apex_core")), "NG+ reset preserves unlocked archives")
	_assert(bool(bb.call("has_ending", "ending_everyday")), "NG+ reset preserves ending badges")
	_assert(String(bb.call("get_flag", "ch0_ending", "")) == "", "NG+ reset clears per-run story_flags")
	bb2.free()
	bb.free()


func _test_vn_assets() -> void:
	print("-- Testing 2D VN Backgrounds & Transparent Portraits --")
	var bgs := [
		"res://assets/vn/backgrounds/bg_alchemy_shop_dusk.png",
		"res://assets/vn/backgrounds/bg_mine_entrance_nightfall.png",
		"res://assets/vn/backgrounds/bg_alchemy_shop_night.png",
		"res://assets/vn/backgrounds/bg_graystone_bridge_mist.png",
		"res://assets/vn/backgrounds/bg_observatory_night.png",
		"res://assets/vn/backgrounds/bg_spire_hearth_hall.png",
		"res://assets/vn/backgrounds/bg_spire_apex_core.png",
	]
	for bg_path in bgs:
		var abs_p := ProjectSettings.globalize_path(bg_path)
		var img := Image.load_from_file(abs_p)
		_assert(img != null and img.get_width() == 1280 and img.get_height() == 720, "BG loaded 1280x720: " + bg_path)

	var portraits := [
		"res://assets/vn/portraits/lance_normal.png",
		"res://assets/vn/portraits/lance_serious.png",
		"res://assets/vn/portraits/erin_normal.png",
		"res://assets/vn/portraits/erin_serious.png",
		"res://assets/vn/portraits/cassius_polite.png",
		"res://assets/vn/portraits/cassius_shaken.png",
		"res://assets/vn/portraits/rhein_normal.png",
		"res://assets/vn/portraits/rhein_serious.png",
		"res://assets/vn/portraits/vera_normal.png",
		"res://assets/vn/portraits/vera_serious.png",
		"res://assets/vn/portraits/archivist_normal.png",
		"res://assets/vn/portraits/archivist_unmasked.png",
	]
	for p_path in portraits:
		var abs_p := ProjectSettings.globalize_path(p_path)
		var img := Image.load_from_file(abs_p)
		var ok := img != null and img.get_width() == 675 and img.get_height() == 900
		if ok:
			var corner_a := img.get_pixel(2, 2).a
			var center_a := img.get_pixel(337, 500).a
			ok = corner_a < 0.05 and center_a > 0.95
		_assert(ok, "Transparent portrait valid RGBA: " + p_path)


func _test_3d_glb_models() -> void:
	print("-- Testing 3D GLB Models & Articulated Hierarchy --")
	var loader_script: GDScript = load("res://scenes/combat/gltf_model_loader.gd")
	_assert(loader_script != null, "Loaded GltfModelLoader script")

	var lance: Node3D = loader_script.call("instantiate_glb", "res://assets/models/lance.glb")
	_assert(lance != null, "Instantiated lance.glb")
	if lance != null:
		for n in ["TorsoPivot", "RightArmPivot", "LeftArmPivot", "WeaponPivot", "CapePivot", "LeftLegPivot", "RightLegPivot", "BladeBase", "BladeTip"]:
			_assert(lance.find_child(n, true, false) != null, "lance.glb has node: " + n)
		var l_skel := HumanoidMotionController._find_node_by_class(lance, "Skeleton3D") as Skeleton3D
		var l_ap := HumanoidMotionController._find_node_by_class(lance, "AnimationPlayer") as AnimationPlayer
		_assert(l_skel != null and l_skel.get_bone_count() >= 26, "lance.glb has 26+ bone Skeleton3D (%d)" % (l_skel.get_bone_count() if l_skel != null else 0))
		_assert(l_ap != null and l_ap.get_animation_list().size() >= 16, "lance.glb has 16+ baked combat animations (%d)" % (l_ap.get_animation_list().size() if l_ap != null else 0))
		var mats: Array = loader_script.call("apply_cel_shading", lance, Color.CYAN, 0.5)
		_assert(mats.size() > 10, "Applied cel-shading to lance.glb (%d meshes)" % mats.size())
		lance.free()

	var cassius: Node3D = loader_script.call("instantiate_glb", "res://assets/models/cassius.glb")
	_assert(cassius != null, "Instantiated cassius.glb")
	if cassius != null:
		for n in ["ArmorShell", "AlloyCore", "TorsoPivot", "RightArmPivot", "LeftArmPivot", "CapePivot"]:
			_assert(cassius.find_child(n, true, false) != null, "cassius.glb has node: " + n)
		var c_skel := HumanoidMotionController._find_node_by_class(cassius, "Skeleton3D") as Skeleton3D
		var c_ap := HumanoidMotionController._find_node_by_class(cassius, "AnimationPlayer") as AnimationPlayer
		_assert(c_skel != null and c_skel.get_bone_count() >= 26, "cassius.glb has 26+ bone Skeleton3D")
		_assert(c_ap != null and c_ap.has_animation("heavy_slam") and c_ap.has_animation("shield_bash"), "cassius.glb has paladin combat clips")
		cassius.free()

	var scout: Node3D = loader_script.call("instantiate_glb", "res://assets/models/patrol_scout.glb")
	_assert(scout != null, "Instantiated patrol_scout.glb")
	if scout != null:
		for n in ["TorsoPivot", "RightArmPivot", "LeftArmPivot", "CapePivot", "LeftLegPivot", "RightLegPivot"]:
			_assert(scout.find_child(n, true, false) != null, "patrol_scout.glb has node: " + n)
		scout.free()

	var arena: Node3D = loader_script.call("instantiate_glb", "res://assets/models/mine_arena.glb")
	_assert(arena != null, "Instantiated mine_arena.glb")
	if arena != null:
		for n in ["ClearingGround", "MineShed", "MineTunnel", "DistantObsidianSpire"]:
			_assert(arena.find_child(n, true, false) != null, "mine_arena.glb has node: " + n)
		arena.free()

	var bridge: Node3D = loader_script.call("instantiate_glb", "res://assets/models/bridge_arena.glb")
	_assert(bridge != null, "Instantiated bridge_arena.glb")
	if bridge != null:
		for n in ["BridgeDeck", "BridgeRoadMain", "DistantObsidianSpire"]:
			_assert(bridge.find_child(n, true, false) != null, "bridge_arena.glb has node: " + n)
		bridge.free()

	var vera: Node3D = loader_script.call("instantiate_glb", "res://assets/models/vera.glb")
	_assert(vera != null, "Instantiated vera.glb")
	if vera != null:
		for n in ["TorsoPivot", "RightArmPivot", "LeftArmPivot", "AstrolabeHaloPivot", "GravityBarrierMesh"]:
			_assert(vera.find_child(n, true, false) != null, "vera.glb has node: " + n)
		vera.free()

	var obs: Node3D = loader_script.call("instantiate_glb", "res://assets/models/observatory_arena.glb")
	_assert(obs != null, "Instantiated observatory_arena.glb")
	if obs != null:
		for n in ["StarTerraceFloor", "GrandArmillaryA", "DistantObsidianSpire"]:
			_assert(obs.find_child(n, true, false) != null, "observatory_arena.glb has node: " + n)
		obs.free()

	var cal: Node3D = loader_script.call("instantiate_glb", "res://assets/models/calibrator_automaton.glb")
	_assert(cal != null, "Instantiated calibrator_automaton.glb")
	if cal != null:
		for n in ["TorsoPivot", "GyroOuterPivot", "ForceNodesPivot", "LeftArmPivot", "RightArmPivot"]:
			_assert(cal.find_child(n, true, false) != null, "calibrator_automaton.glb has node: " + n)
		cal.free()

	var spire: Node3D = loader_script.call("instantiate_glb", "res://assets/models/spire_arena.glb")
	_assert(spire != null, "Instantiated spire_arena.glb")
	if spire != null:
		for n in ["SpireChamberFloor", "SpireCoreGate"]:
			_assert(spire.find_child(n, true, false) != null, "spire_arena.glb has node: " + n)
		spire.free()

	var archivist: Node3D = loader_script.call("instantiate_glb", "res://assets/models/archivist_boss.glb")
	_assert(archivist != null, "Instantiated archivist_boss.glb")
	if archivist != null:
		for n in ["TorsoPivot", "HeadPivot", "MaskShell", "CapePivot", "LeftArmPivot", "RightArmPivot", "UnificationHaloPivot", "FourForceOrbsPivot", "BarrierShell"]:
			_assert(archivist.find_child(n, true, false) != null, "archivist_boss.glb has node: " + n)
		archivist.free()

	var apex: Node3D = loader_script.call("instantiate_glb", "res://assets/models/apex_arena.glb")
	_assert(apex != null, "Instantiated apex_arena.glb")
	if apex != null:
		for n in ["ApexPlatformFloor", "GrandUnificationCore", "OrbitRingG", "OrbitRingE", "OrbitRingS", "OrbitRingW", "StarlightPillars"]:
			_assert(apex.find_child(n, true, false) != null, "apex_arena.glb has node: " + n)
		apex.free()


func _test_vfx_shaders() -> void:
	print("-- Testing Next-Gen 3D PBR & VFX Shaders + 1024px PBR Textures --")
	for sh_path in [
		"res://shaders/cel_toon_3d.gdshader",
		"res://shaders/dark_fantasy_sky.gdshader",
		"res://shaders/pbr_arena_surface.gdshader",
		"res://shaders/pbr_hero_character.gdshader",
		"res://shaders/magic_circle.gdshader",
		"res://shaders/slash_arc.gdshader",
		"res://shaders/enemy_telegraph.gdshader",
		"res://shaders/vfx_particle_glow.gdshader",
		"res://shaders/energy_vortex_pillar.gdshader",
		"res://shaders/vfx_distortion_wave.gdshader",
		"res://shaders/vfx_lightning_arc.gdshader",
		"res://shaders/combat_text_metallic.gdshader",
		"res://shaders/ultimate_screen_fx.gdshader",
	]:
		var sh: Shader = load(sh_path)
		_assert(sh != null, "Loaded shader: " + sh_path)

	var vfx_tex_ok := 0
	for vt in ["vfx_fbm_cloud", "vfx_voronoi_energy", "vfx_slash_brush", "vfx_lightning_sheet"]:
		var abs_vp := ProjectSettings.globalize_path("res://assets/textures/vfx/%s.png" % vt)
		var vimg := Image.load_from_file(abs_vp)
		if vimg != null and vimg.get_width() == 512 and vimg.get_height() == 512:
			vfx_tex_ok += 1
	_assert(vfx_tex_ok == 4, "All 4 multi-channel 512x512 VFX textures valid (%d/4)" % vfx_tex_ok)
	_assert(VfxMeshFactory.get_curved_slash_mesh().get_surface_count() > 0, "VfxMeshFactory curved_slash mesh built")
	_assert(VfxMeshFactory.get_lightning_ribbon_mesh().get_surface_count() > 0, "VfxMeshFactory lightning_ribbon mesh built")
	_assert(VfxMeshFactory.get_accretion_funnel_mesh().get_surface_count() > 0, "VfxMeshFactory accretion_funnel mesh built")
	_assert(VfxMeshFactory.get_filigree_ring_mesh(1.8).get_surface_count() > 0, "VfxMeshFactory filigree_ring mesh built")
	_assert(VfxMeshFactory.get_quasar_jet_mesh().get_surface_count() > 0, "VfxMeshFactory quasar_jet mesh built")
	_assert(VfxMeshFactory.get_tectonic_slab_mesh().get_surface_count() > 0, "VfxMeshFactory tectonic_slab mesh built")
	_assert(VfxMeshFactory.get_orbital_spear_mesh().get_surface_count() > 0, "VfxMeshFactory orbital_spear mesh built")
	_assert(VfxMeshFactory.get_suction_stream_mesh().get_surface_count() > 0, "VfxMeshFactory suction_stream mesh built")

	var pbr_families := [
		"stone_slate", "cobble_wet", "mud_rock", "dark_marble",
		"obsidian_etched", "rusted_iron", "weathered_wood", "forged_metal", "cloth_weave",
	]
	var tex_ok := 0
	for fam in pbr_families:
		for suf in ["_albedo", "_normal", "_orm"]:
			var abs_p := ProjectSettings.globalize_path("res://assets/textures/pbr/%s%s.png" % [fam, suf])
			var img := Image.load_from_file(abs_p)
			if img != null and img.get_width() == 1024 and img.get_height() == 1024:
				tex_ok += 1
	_assert(tex_ok == 27, "All 27 seamless 1024x1024 PBR texture maps valid (%d/27)" % tex_ok)


func _test_audio_manager() -> void:
	print("-- Testing Procedural AudioManager Synthesis (SFX + 7 Chapter/Boss BGMs + 3-Track Mix) --")
	var audio_script: GDScript = load("res://autoload/audio_manager.gd")
	_assert(audio_script != null, "Loaded audio_manager.gd")
	if audio_script != null:
		var am: Node = audio_script.new()
		am.call("_synthesize_all_sounds")
		var bank: Dictionary = am.get("_sfx_bank")
		for key in ["amb_rain", "amb_drone", "channel_hum", "slash_combo_finisher", "jump_whoosh", "plunge_slam", "companion_resonance", "perfect_parry", "spell_gravity", "spell_electric", "spell_strong_burst", "spell_weak", "spell_unification", "armor_shatter", "ult_vacuum_suction", "ult_impact_boom", "ult_implosion_collapse"]:
			var wav: Variant = bank.get(key, null)
			_assert(wav is AudioStreamWAV and (wav as AudioStreamWAV).data.size() > 100, "Synthesized WAV: " + key)
		for bgm_id in ["bgm_title", "bgm_vn_daily", "bgm_vn_mystery", "bgm_boss_warden", "bgm_boss_vera", "bgm_boss_calibrator", "bgm_boss_archivist"]:
			var bgm_wav: Variant = am.call("_ensure_bgm_track", bgm_id)
			_assert(bgm_wav is AudioStreamWAV and (bgm_wav as AudioStreamWAV).data.size() > 10000 and (bgm_wav as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "Synthesized looping BGM: " + bgm_id)
		am.call("set_master_volume_linear", 0.75, false)
		am.call("set_bgm_volume_linear", 0.60, false)
		am.call("set_sfx_volume_linear", 0.90, false)
		_assert(is_equal_approx(float(am.call("get_master_volume_linear")), 0.75), "AudioManager master volume setter/getter")
		_assert(is_equal_approx(float(am.call("get_bgm_volume_linear")), 0.60), "AudioManager BGM volume setter/getter")
		_assert(is_equal_approx(float(am.call("get_sfx_volume_linear")), 0.90), "AudioManager SFX volume setter/getter")
		am.free()


func _test_scenes() -> void:
	print("-- Testing PackedScene Loading & Instantiation --")
	var scene_paths := [
		"res://scenes/main.tscn",
		"res://scenes/ui/title_screen.tscn",
		"res://scenes/ui/codex_overlay.tscn",
		"res://scenes/vn/vn_scene.tscn",
		"res://scenes/combat/combat_arena.tscn",
		"res://scenes/combat/player/player.tscn",
		"res://scenes/combat/boss/boss_warden.tscn",
		"res://scenes/combat/boss/boss_vera.tscn",
		"res://scenes/combat/boss/boss_calibrator.tscn",
		"res://scenes/combat/boss/boss_archivist.tscn",
		"res://scenes/combat/enemies/patrol_scout.tscn",
		"res://scenes/combat/alchemy/magic_circle_3d.tscn",
		"res://scenes/combat/alchemy/force_hud.tscn",
	]
	for sp in scene_paths:
		var packed: PackedScene = load(sp)
		_assert(packed != null, "Loaded PackedScene: " + sp)
		if packed != null:
			var inst := packed.instantiate()
			_assert(inst != null, "Instantiated scene: " + sp)
			if inst != null:
				if sp == "res://scenes/combat/alchemy/force_hud.tscn":
					_assert(inst.find_child("FloatingTextLayer", true, false) != null, "ForceHUD has FloatingTextLayer")
					_assert(inst.find_child("BgmSlider", true, false) != null and inst.find_child("SfxSlider", true, false) != null, "ForceHUD has 3-track audio sliders")
					_assert(inst.find_child("QualityButton", true, false) != null, "ForceHUD has Graphics QualityButton")
				elif sp == "res://scenes/combat/combat_arena.tscn":
					_assert(inst.find_child("ArenaLightingDirector", true, false) != null, "CombatArena has ArenaLightingDirector")
					_assert(inst.find_child("ArenaReflectionProbe", true, false) != null, "CombatArena has ArenaReflectionProbe")
					_assert(inst.find_child("UltimateDirector", true, false) != null, "CombatArena has UltimateDirector")
				elif sp == "res://scenes/vn/vn_scene.tscn":
					_assert(inst.find_child("BacklogOverlay", true, false) != null, "VNScene has BacklogOverlay")
					_assert(inst.find_child("AutoButton", true, false) != null and inst.find_child("SkipButton", true, false) != null, "VNScene has Auto/Skip controls")
				elif sp == "res://scenes/ui/title_screen.tscn":
					_assert(inst.find_child("Act3DirectButton", true, false) != null, "TitleScreen has Act3DirectButton")
					_assert(inst.find_child("BgmSlider", true, false) != null and inst.find_child("SfxSlider", true, false) != null, "TitleScreen has 3-track audio sliders")
				inst.free()

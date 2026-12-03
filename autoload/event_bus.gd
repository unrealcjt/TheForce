extends Node
## 全局解耦信号总线，连接 2D 叙事、3D 魔武战斗、炼金法池、UI 菜单与 HUD。

# 2D 叙事、章节与菜单转场信号
signal vn_intel_unlocked(title: String, detail: String)
signal vn_modifier_applied(title: String, detail: String)
signal combat_requested(encounter_id: String, routing: Dictionary)
signal combat_finished(outcome: Dictionary)
signal restart_prologue_requested()
signal new_game_plus_requested()
signal rematch_combat_requested()
signal title_screen_requested()
signal next_chapter_requested(chapter_id: String)
signal codex_open_requested(default_tab: int)

# 3D 战斗与四力法池信号
signal player_vitals_changed(hp: float, max_hp: float, stamina: float, max_stamina: float)
signal force_vessel_changed(forces: Dictionary, total: float, threshold: float, selected_element: String, preview: Dictionary)
signal magic_circle_deployed(recipe: Dictionary, world_position: Vector3)
signal boss_vitals_changed(boss_name: String, hp: float, max_hp: float, armor_intact: bool, armor_multiplier: float)
signal boss_armor_shattered(by_weakness: bool)
signal enemies_status_changed(alive_count: int, total_count: int, focused_name: String)
signal lock_on_changed(locked: bool, target_name: String)
signal combat_bark_triggered(speaker: String, speaker_id: String, text: String, duration: float)
signal combat_hitstop_requested(duration: float, time_scale: float)
signal camera_shake_requested(trauma: float)
signal combat_vfx_requested(vfx_type: String, world_pos: Vector3, color: Color, scale_val: float)
signal floating_damage_requested(world_pos: Vector3, amount: float, element: String, is_crit: bool, is_player_hurt: bool)
signal floating_callout_requested(world_pos: Vector3, text: String, color: Color, scale_mult: float)
signal graphics_quality_changed(preset: String)
signal ultimate_cinematic_requested(phase: String, recipe: Dictionary, world_pos: Vector3)
signal storm_flash_requested(color: Color, strength: float)

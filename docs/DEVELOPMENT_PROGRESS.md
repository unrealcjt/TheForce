# 《TheForce》开发进度与后续推进计划

> **最后更新时间**：2026-12-03  
> **目标引擎**：Godot 4.7.2-stable（安装于 `D:\Software\Godot_v4.7.2-stable_win64`，`_sc_` 便携模式）  
> **3D 建模管线**：Blender 5.1.2（`D:\Software\blender-5.1.2-windows-x64`）  
> **当前整体阶段**：已完成 **Phase 1 ~ Phase 5** 与 **Phase 6 全量精修（含 2026 次世代 PBR 3D 资产与 Forward+ 电影光影全面重制）**，仅余 Windows 独立 `.exe` 发行版导出

---

## 1. 当前开发总览

| 模块维度 | 当前完成状态 | 关键指标 / 资产清单 |
| :--- | :---: | :--- |
| **核心架构与状态中枢** | ✅ 已完成 | 5 大 Autoload：`EventBus`、`GameBlackboard`（跨章黑板 + JSON 存档/读档 + **多周目 NG+ 持久元档案** + 14 篇档案库 + 3 大终局徽章 + 信赖度）、`AlchemyResolver`（11 种四力阵型 + 连续微调）、`AudioManager`（程序化 16-bit PCM 音效与氛围 + 音量/静音）、`SceneRouter` |
| **游戏壳与 UI 系统** | ✅ 已完成 | 暗黑奇幻主菜单（`title_screen.tscn`，支持续关 / 序章~终章全部入口 / NG+ 状态与终局徽章 / 音量）、全局四力法典与档案库弹窗（`codex_overlay.tscn`，11 阵型图鉴 + 14 篇世界档案 + 6 位角色状态 + 3 终局徽章）、全剧通关统计结算面板、战斗暂停菜单 |
| **2D AVG 叙事系统** | ✅ 已完成 | 自研数据驱动 JSON 剧本引擎（打字机、立绘高亮/缓动、条件分岔 `branch`、条件选项、演出闪光/震动、自动存档、跨章结局继承、终局统计与 NG+ 入口），已实装 **10 份完整剧本 JSON**（序章至第三幕全主线与三大哲学终局闭环） |
| **3D 魔武战斗系统** | ✅ 已完成 | 越肩自由镜头 + `Tab`/`C` 多目标锁定切换、多目标横扫注能、专注引导 (`Q`)、11 种 3D 实景魔法奇观、数据驱动遭遇战配置（`encounters.json`，含 5 场正式遭遇战/Boss 战）、**第三幕同伴四力协战共鸣机制** |
| **2D 正式美术资产** | ✅ 全主线齐备 | **7 张** 1280×720 厚涂暗黑奇幻背景 + **12 张** 675×900 透明 RGBA 人物差分立绘（含 `bg_spire_apex_core.png` 与面具碎裂差分 `archivist_unmasked.png`） |
| **3D 正式模型与场地** | ✅ 次世代 PBR 升级完成 | **11 个** Blender 5.1.2 高精重构并带完整 MikkTSpace 切线与 UV 的 `.glb` 模型（6 个角色/Boss + 5 个建筑级战斗场地）+ **27 张** 1024×1024 无缝 PBR 贴图 + Forward+ 五场地独立光影导演（SSAO/SSIL/SSR/体积雾/定制天穹/`ReflectionProbe`） |
| **自动化验证体系** | ✅ 100% 通过 | `tests/run_headless_tests.gd` 全部断言 0 失败；序章至第三幕终战（含三阶段破防、同伴四力共鸣、银面具碎裂与三大结局结算）全部通过无头实机烟雾测试 |

---

## 2. 已完成里程碑详情

### Phase 1：设计定稿、序章垂直切片与视听升级
- 完成技术架构文档 [DESIGN_AND_ARCHITECTURE.md](DESIGN_AND_ARCHITECTURE.md)、叙事圣经与序章润色剧本 [STORY_BIBLE.md](STORY_BIBLE.md)、战斗手册 [COMBAT_GUIDE.md](COMBAT_GUIDE.md)。
- 实装序章《灰岩镇的异常委托》完整闭环：
  - 剧本：`data/stories/ch0_intro.json`、`data/stories/ch0_aftermath.json`（3 条差异化结局 A/B/C）。
  - 3D Boss 战：`ch0_boss_warden`（见习圣骑士・卡西乌斯，`420 HP`，强核圣甲可被 `G+W`「熵寂深渊」或「大统一奇点」击碎露出冷银几何内甲）。
  - 正式 2D/3D 资产：`bg_alchemy_shop_dusk.png`、`bg_mine_entrance_nightfall.png`、`bg_alchemy_shop_night.png`；兰斯 / 艾琳 / 卡西乌斯各 2 张透明立绘；`lance.glb`、`cassius.glb`、`mine_arena.glb`。
  - 战斗 VFX 与音效升级：刀光弧着色器（`slash_arc.gdshader`）、打击火花/弹反金环/重砸冲击波粒子、四大基本力专属 3D 魔法奇观、`AudioManager` 全套程序化 PCM 音效与细雨/战斗低频氛围。

### Phase 2：完整游戏壳、多敌群战架构与第一幕前半章《失准的罗盘》
- 升级 `GameBlackboard` 支持持久化存档/读档、世界档案库、阵型图鉴记录与角色信赖度；新增主菜单 `scenes/ui/title_screen.tscn` 与全局法典 `scenes/ui/codex_overlay.tscn`。
- 3D 战斗引擎升级为数据驱动多敌架构（`data/combat/encounters.json`），支持 `C` 键多敌锁定切换、目标头顶菱形标、扇形多目标横扫与全魔法阵多目标聚怪牵引。
- 实装第一幕前半章：
  - 剧本：`data/stories/ch1_compass_intro.json`、`data/stories/ch1_compass_aftermath.json`（自动继承序章 A/B/C 结局，`ch1_bridge_ambush` 1v3 多敌遭遇战，新角色「雷恩」登场）。
  - 正式 2D/3D 资产：`bg_graystone_bridge_mist.png`、`rhein_normal.png`、`rhein_serious.png`；`patrol_scout.glb`、`bridge_arena.glb`。

### Phase 3：第一幕终章《王都占星院 · 星轨偏移》
- 新增全新**远程悬浮引力法系 Boss**：王都占星院观测长・薇拉（`scenes/combat/boss/boss_vera.tscn` / `boss_vera_ai.gd`，`460 HP`），具备延迟紫光重力井、引力潮汐斩、斥波闪步，以及 65% HP 二阶段「重渊星环护幕」（惧 `E+W` / `S+W` / `E+S` / 大统一破幕）。
- 实装第一幕终章剧本：`data/stories/ch1_observatory_intro.json`、`data/stories/ch1_observatory_aftermath.json`（含序章真结局 A 卡西乌斯赴约兑现、3 条终章分支与真结局《黑曜石的百年钟鸣》）。
- 正式 2D/3D 资产：`bg_observatory_night.png`、`vera_normal.png`、`vera_serious.png`；`vera.glb`、`observatory_arena.glb`。

### Phase 4：第二幕《黑曜石试炼》
- 新增全新**三阶段动态调谐古代 Boss**：四律仲裁者・零号（`scenes/combat/boss/boss_calibrator.tscn` / `boss_calibrator_ai.gd`，`540 HP`），依次切换「一阶·曜弧超频（含 G 破盾）→ 二阶·核契过载（G+W/S+W 破盾）→ 三阶·四律临界（双力融合/大统一同步破防）」。
- 实装第二幕剧本：`data/stories/ch2_spire_intro.json`、`data/stories/ch2_spire_aftermath.json`（五人壁炉密闭群像博弈、3 选 1 战略同盟抉择、全剧第 6 位幕后核心角色「沉默司铎」正式登场揭晓真相）。
- 正式 2D/3D 资产：`bg_spire_hearth_hall.png`、`archivist_normal.png`；`calibrator_automaton.glb`、`spire_arena.glb`。

### Phase 5：第三幕终章《大统一之声》（主线完结里程碑）✅ 已完成
- **终章 2D/3D 正式美术资产**：
  - 2D 背景：`bg_spire_apex_core.png`（1280×720，尖塔顶端剥落石壁显露的远古大统一物理核心与四色行星轨道环）。
  - 2D 差分立绘：`archivist_unmasked.png`（675×900 透明 RGBA，银面具碎裂后沧桑平和的沉默司铎真容）。
  - 3D Blender 模型：`archivist_boss.glb`（悬浮司铎 + 可碎裂 `MaskShell` + `BarrierShell` + 三环大统一星环 + 四力晶核）与 `apex_arena.glb`（镜面黑曜石塔顶平台 + 动态旋转四色行星轨道核心 `OrbitRingG/E/S/W`）。
- **终极 Boss 战：`ch3_boss_archivist`（沉默司铎・大统一残响，`640 HP`）**：
  - 实装 `scenes/combat/boss/boss_archivist.tscn` / `boss_archivist_ai.gd`，融合引力坍缩井(`G`)、苍穹连雷(`E`)、弱核衰变斩(`W`，可弹反)、核契晶格爆破(`S`)四大基本力全招式与三阶段动态校准机制（二阶双力融合破幕 → 三阶「大统一奇点」或 2 次双力融合共鸣震碎银面具）。
  - 实装「同伴协战共鸣」机制（`player_controller.receive_companion_resonance`）：战中按血量阶段自动触发艾琳(`W`+回血)、卡西乌斯(`S`+耐力回满)、雷恩(`E`+疾行加速)、薇拉(`G`+武器增伤+Boss 减速) 专属援护台词与四力法池注入，信赖度 ≥ 2 时效果与台词进一步升华。
- **第三幕剧本与三大哲学终结局**：
  - 实装 `data/stories/ch3_apex_intro.json` 与 `data/stories/ch3_apex_aftermath.json`，完整实现 **结局一《新律黎明》**、**结局二《温柔的谎言》** 与 **真・隐藏结局《归于日常》**（首尾呼应序章灰岩镇细雨杂货铺与热麦茶日常，并由 `GameBlackboard.is_true_ending_eligible()` 校验全剧真相档案链与同伴高信赖度）。
- **全剧通关结算与多周目 NG+ 继承**：
  - 升级 `GameBlackboard` 支持持久化元档案（`user://theforce_meta.json`）、累计法阵统计、`ENDING_BADGES` 三大终局徽章、14 篇世界档案与 `start_new_game_plus()`（开启新周目完整保留已实证阵型图鉴、世界档案与终局徽章）。
  - 主菜单新增第三幕直达入口与 NG+ 状态提示，`vn_controller.gd` 实装全剧通关统计结算面板，`codex_overlay.gd` 实装终局徽章展示。

---

## 3. 后续推进计划（Roadmap）

### Phase 6：手感调优、视听精修与成品打包（Polish & Release）
> 状态：已完成 **精修打磨（1~3 项）**，仅余第 4 项 Windows 独立发行版导出。

1. **3D 动作手感与次世代特效全面重制** ✅ 已完成
   - **完整立体魔武动作体系**：地面轻斩升级为**三段差异化连招**（右横斩 → 反手上挑 → 回旋终结斩），并全新实装 **跳跃与空中战斗生态**（`空格` 跳跃 + 土狼时间/输入缓冲、`Shift` 地面翻滚/空中瞬步、空中 2 段滞空连斩 `+E`、空中 `F` **「星陨坠击」**高速下劈 `4.8m` 范围重渊震爆 `+32 G`、空中 `E` **「凌空蚀刺」**穿甲俯冲 `+28 W`），同时支持**起跳跨越全部 4 位 Boss 地面震波/重力井触发「凌空跃避」（0 伤 + `+20 G` + 顺势滞空衔接坠击）**，外加 `0.22s` 输入缓冲、命中后闪避/跳跃取消后摇与 `0.42s` 受击无敌帧。
   - **彻底移除全部简陋方块粒子（零 `BoxMesh`）与红色大方块预警，并完成高质感降曝与零卡顿性能优化（VFX v3.0）**：
     - 视觉精修与防光污染：调整 `combat_arena.tscn` ACES 色调映射与克制 HDR 泛光（`glow_hdr_threshold = 1.38`、`glow_bloom = 0.05`）；将 `slash_arc.gdshader` 与 `enemy_telegraph.gdshader` 升级为 `blend_mix` 暗边高对比质感（深色墨缘衬托锐利元素刀锋与 24 刻度星盘预警环），收紧 `magic_circle.gdshader`、`vfx_particle_glow.gdshader`、`energy_vortex_pillar.gdshader` 暗部负空间对比并下调全场景特效点光源/粒子亮度。
     - 零卡顿对象池与 GPU PSO 预热：重制 `combat_vfx_manager.gd` 为 55 节点全预分配对象池（粒子/星芒/冲击环/穹顶/刀气/雷电/点光源全场零运行时分配，并在进场黑幕 3 帧内完成全套 Shader×Mesh Vulkan 管线预热），为 `magic_circle_3d.gd` 与 Boss 延迟预警建立静态共享网格/曲线贴图缓存，并收紧近战与破防顿帧时长使连招更干脆利落。
   - **次世代暗黑奇幻金属铭文飘字系统（FloatingCombatText v2.0）**（[floating_combat_text.gd](file:///d:/Projects/AI/TheForce/scenes/combat/vfx/floating_combat_text.gd) & `shaders/combat_text_metallic.gdshader`）：采用编辑级衬线数字/宽字距古典宋体排版 + 专属三段金属渐变与斜向流光扫过着色器（保留极细暗炭描边），伤害数字带抛物线弹道物理与暴击极细横斩微芒；战术提示升级为羽化暗墨丝绸底带 + 中心展开鎏金铭文双线 + 几何炼金菱徽 + 主副双行排版，全程 24+6 对象池零 GC 复用。
2. **差异化章节 / Boss 战配乐与三轨音量调节** ✅ 已完成
   - 升级 `autoload/audio_manager.gd` 为三轨混音系统（`主音量 / BGM / 音效` + 静音 + `user://theforce_audio.json` 持久化），同步更新主菜单与 3D 战斗暂停菜单 UI。
   - 程序化合成 **7 首差异化无缝循环暗黑古典奇幻 BGM**（主菜单星空 / 杂货铺日常 / 悬疑探索 / 骑士团战鼓 / 薇拉 3/4 拍星轨华尔兹 / 零号机械切分 / 沉默司铎《大统一之声》四声部史诗主题），切场景自动平滑 Crossfade 交叉淡化，并扩充三段终结斩与同伴共鸣和弦音效。
3. **2D AVG 经典便利功能增强** ✅ 已完成
   - 升级 `scenes/vn/vn_scene.tscn` & `vn_controller.gd`，实装 **历史对话回看（Backlog：`L` 键 / 鼠标滚轮上滑，记录彩色对话、旁白与玩家抉择）**、**智能停顿自动播放（Auto：`A` 键，按字数动态计算阅读时长）** 与 **安全快进（Skip：按钮或按住 `Ctrl`，遇到选项/战斗/结局自动急停）**。
4. **2026 次世代 3D 资产、PBR 材质与 Forward+ 电影级光影全面升级** ✅ 已完成
   - **渲染基线与 1024px PBR 纹理库**：升级 `project.godot` 至 4096 级联软阴影 + 16x 各向异性过滤 + MSAA 4x/FXAA + 64³ 体积雾；通过 `tools/blender/generate_pbr_textures.py` 离线合成 9 组共 27 张 1024×1024 无缝 PBR 贴图（Albedo / Normal / ORM）。
   - **次世代 PBR 与动态天穹着色器**：新增 `shaders/dark_fantasy_sky.gdshader`（针尖星海、球面星云、银边风暴云、残月与炼金极光）、`shaders/pbr_arena_surface.gdshader`（世界三平面 PBR + 坡度苔藓 + 有机水洼 SSR + 雨滴涟漪）与 `shaders/pbr_hero_character.gdshader`（锻钢/鎏金/黑曜石/织布微质感 + 暗景微轮廓光 + 受击闪白），重构 `gltf_model_loader.gd` 自动语义装配。
   - **11 项 3D 资产高精重建**：通过 `tools/blender/build_arenas.py` 与 `tools/blender/build_characters.py` 全量重建 5 座哥特奇幻战斗场地（15k~32.8k tris，全 MikkTSpace 切线与批次合并）与 6 个高精主角/Boss 模型，100% 保留程序动画骨骼锚点。
   - **五场地电影光影导演与画质档位**：新增 `scenes/combat/arena_lighting_director.gd`，为 5 关定制独立天穹、阴影主光、实用火盆/路灯/丁达尔光束、`FogVolume` 与单帧烘焙 `ReflectionProbe`，并在 `Esc` 暂停菜单新增「性能平衡 / 高画质 / 极致电影」三档实时切换与持久化（`user://theforce_graphics.json`）。
   - **2026 电影级战斗 VFX v4.0 全面重制**：新增 4 张 512px 多通道 VFX 纹理与 `VfxMeshFactory` 有机 3D 曲面工厂，彻底消灭圆柱拼接闪电、圆锥柱、硬切球壳、霓虹甜甜圈与二维纸片刀光；实装屏幕空间空气折射与黑洞引力透镜（`vfx_distortion_wave.gdshader`）、深度缓冲软混合、3D 顶点噪声翻涌暗烟熔岩/瘴气羽流、24fps 分叉闪电带（`vfx_lightning_arc.gdshader`）、物理弹地黑体冷却火星池（`GPUParticlesCollisionBox3D`）与焦土灼刻地面法阵，全程保持 59 池化节点零卡顿运行。
   - **电影级三幕大招演武导演系统（Ultimate Director v5.0）**：新增全屏径向模糊/色散震波/无白屏对比度冲击帧着色器（`shaders/ultimate_screen_fx.gdshader`）与导演层（`scenes/combat/vfx/ultimate_director.gd`，带羽化丝绸鎏金大招铭文横幅与影院黑边），联动 `CameraRig` 动态广角拉镜/荷倾、`ArenaLightingDirector` 场景压暗与雷暴闪光、`PlayerController` 举剑施法霸体姿势与 3 组程序化亚低音大招音效；全面重构 `MagicCircle3D` 为「聚势抽吸 → 顿帧爆发（26m 类星体双极喷流、10 块 1024px PBR 裂地玄武岩板块、2.2× 天裂雷枪、6 根锻钢熔岩封锁长枪、3 道衰败风刃）→ 坍缩超新星」三幕演武流程，并纳入 Vulkan PSO 预热实现首次施法零卡顿。
   - **2026 次世代 28 骨蒙皮角色重塑与现代动作融合系统**：新增 `tools/blender/rig_and_anim_core.py` 并重构 `build_characters.py`，将全部 6 个角色/Boss 升级为平滑蒙皮 26~28 骨高精模型（7.5 头身雕塑头雕/厚实斜分暗发、兰斯锻钢半胸甲与双肩叠片哥特肩甲、卡西乌斯覆面骑士大头盔与红羽饰、沉默司铎褶皱圣袍、4 骨柔性披风链与 3 片开叉风衣摆），并直接在 `.glb` 内烘焙贝塞尔动力学动作库（主角 19 段含 360° 旋斩/裂地重劈/弓步突刺/星陨坠击，Boss/敌人各 5~9 段）；新增 `HumanoidMotionController` 实现平滑交叉融合、实时 4 骨弹簧阻尼披风物理与跑动侧倾，新增 `SwordRibbonTrail` 追踪真实 `Weapon.R` 剑刃轨迹拉出流光刃带。
5. **Windows 独立发行版导出** ⏳ 待执行
   - 配置 Godot 4.7.2 Windows 导出模板（同样存放于 D 盘），导出可脱离编辑器直接双击运行的 `.exe` 试玩包。

---

## 4. 日常运行与验证速查

- **启动试玩**：用 Godot 4.7.2 打开 `d:\Projects\AI\TheForce\project.godot`，按 `F5` 进入主菜单即可从序章完整游玩至第二幕终章，或点击章节入口直接体验任意阶段。
- **自动化回归测试命令**（每次修改代码/剧本/资产后必跑）：
  ```powershell
  D:\Software\Godot_v4.7.2-stable_win64\Godot_v4.7.2-stable_win64_console.exe --headless --path d:\Projects\AI\TheForce --script res://tests/run_headless_tests.gd
  ```

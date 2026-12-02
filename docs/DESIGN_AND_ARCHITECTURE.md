# 《TheForce》游戏设计与 Godot 4 技术架构文档

> **文档状态**：v1.0（设计对齐基线，待确认后启动序章白盒垂直切片）  
> **目标引擎**：Godot 4（纯静态类型 GDScript）  
> **开发策略**：独立/极小团队，白盒优先（先验证核心玩法与双向联动，再迭代正式 2D/3D 资产）

---

## 1. 项目总览与核心定位

| 维度 | 最终决策 |
| :--- | :--- |
| **核心体验** | 2D AVG 深度分支叙事 × 3D 第三人称即时魔武动作战斗 |
| **世界观题材** | 暗黑/古典奇幻，底层解构**物理学四大基本力**（引力 / 电磁力 / 强核力 / 弱核力）作为炼金术四大原质 |
| **3D 战斗载体** | 单人魔武双线机制；第三人称越肩自由视角 + 目标锁定（键鼠/手柄） |
| **核心战斗机制** | **炼金术式元素阈值与配比魔法阵**：魔法长前摇可通过原地“专注引导”加速，或通过实时“武技”周旋拖延并在招式中叠加对应基本力；蓄满阈值后展开魔法阵，**四力占比直接决定魔法阵形态与效果** |
| **关卡与遭遇** | 精英 / Boss 1v1 宿命对决为主 + 少量多敌遭遇战（兼顾 Boss 博弈与群控法阵爽感） |
| **2D 剧情形式** | 视觉小说 / AVG（2D 立绘差分 + 场景背景 + 关键 CG + 分支选项） |
| **2D↔3D 联动** | **双向深度联动**：2D 抉择与情报直接改变 3D 战局（Boss 弱点/状态/构筑）；3D 胜负与击破条件反哺 2D 剧情分支与隐藏对话 |
| **美术风格** | 暗黑风格化三渲二 / 手绘贴图 3D + 精致厚涂/日系暗黑 2D 立绘 |
| **技术架构** | Godot 4 + 静态类型 GDScript + 自研轻量数据驱动剧情系统 + 统一 `Story-Combat Blackboard` |

---

## 2. 世界观与「四大基本力」炼金解构

在暗黑古典奇幻的表象下，世人（教会、炼金学院、骑士团）并未用现代物理学术语理解世界，而是将宇宙底层的**四大基本力**视作四种古老而危险的「原质 / 律令」。随着 2D 主线推进，主角逐步揭开魔法与武技同源的“大统一”真相。

| 物理原型 | 暂定暗黑奇幻译名 | 核心视觉与色调 | 炼金魔法特征 | 武技附着/注能定位 |
| :--- | :--- | :--- | :--- | :--- |
| **引力 (Gravity, `G`)** | **重渊 / 坠律** | 深紫 / 墨黑 / 扭曲星环 | 质量增幅、牵引聚拢、压迫减速、空间坍缩 | 重斩、下劈、踏地震荡（起手略慢、削韧高） |
| **电磁力 (Electromagnetism, `E`)** | **曜弧 / 极雷** | 苍蓝 / 亮金 / 极性电弧 | 极性牵引/排斥、高速传导连锁、电磁护盾 | 突刺、拔刀快斩、冲刺追击（高机动、高频叠层） |
| **强核力 (Strong Force, `S`)** | **核契 / 缚律** | 炽红 / 熔岩白 / 晶格锁链 | 极近距离绝对束缚、结构硬化、撕裂后聚变爆破 | 架势格挡、完美弹反、贴身重击（高风险高回报） |
| **弱核力 (Weak Force, `W`)** | **蚀变 / 衰律** | 幽绿 / 灰白 / 衰变余烬 | 物质衰变、无视护甲穿透、转化敌方增益与抗性 | 闪避反击、暗刃切入、破防刺击（灵巧游走、持续侵蚀） |

> 译名仅为开发期代号，可在后续剧本定稿时随时通过本地化表统一替换。

---

## 3. 3D 魔武炼金战斗系统设计

### 3.1 核心战斗循环：双轨充能与博弈

主角随身携带一枚**「炼金法池（Force Vessel）」**，内部实时记录四种基本力的充能向量：

$$\vec{F} = (G, E, S, W), \qquad C = G + E + S + W$$

当总充能 $C \ge T$（默认基础阈值 $T = 100$，可通过构筑或特定招式调整）时，法池进入**临界共鸣态**，玩家随时可释放**炼金魔法阵**（清空法池或按比例消耗）。

玩家有两条互补的充能路径，形成紧张的即时决策：
1. **专注引导（长前摇・高风险速成）**
   - 长按引导键进入「咏唱态」，角色移动大幅受限且无法格挡，但以极高速度向法池注入当前选定元素（例如 `35/秒`，约 `2.8s` 即可蓄满纯色阵）。
   - 适合在 Boss 硬直、远距离安全窗或利用武技击退后强行抢出高阶法阵。
2. **武技周旋与注能（即时动作・以战养魔）**
   - 轻击、重击、闪避、弹反完全即时响应，负责近身周旋、拉扯距离与打断 Boss 节奏。
   - **每类武技自带基本力属性**：命中敌人或触发完美闪避/弹反时，不仅造成物理/架势伤害，还会向法池注入对应基本力（例：重斩 `+18 G`，连刺 `+10 E`，完美弹反 `+25 S`，闪避反击 `+15 W`）。
   - 玩家可以在贴身缠斗中自然调配出精确的双力比例，或先用武技攒到 70% 再找瞬间空隙靠专注引导补齐最后 30% 所需元素。

### 3.2 元素占比决定魔法阵效果（炼金结算公式）

释放魔法阵时，系统对 $\vec{F}$ 进行归一化，得到占比向量：

$$\vec{p} = (p_G, p_E, p_S, p_W) = \frac{\vec{F}}{C}$$

通过确定性的 **三层解析器 (`AlchemyResolver`)** 决定最终魔法阵的形态与参数：

#### 第一层：阵型判定（11 种核心阵型）
1. **大统一奇点（Grand Unification）**：当 $\min(p_G, p_E, p_S, p_W) \ge 0.20$ 时触发。四力高度平衡的禁忌阵，爆发全屏空间坍缩与全属性真伤（需精细操作或特定剧情解锁）。
2. **四原质纯色阵（4 种）**：当 $\max(p_i) \ge 0.65$ 时触发对应纯色大阵：
   - **纯引力 (`G`) — 重渊引力井**：强力向心牵引 + 大幅减速 + 持续重力压伤。
   - **纯电磁 (`E`) — 曜弧雷网**：高频落雷 + 多目标电弧弹射 + 加速主角移速/攻速。
   - **纯强力 (`S`) — 核契聚变牢**：超小范围强定身 + 延时剧烈核爆（极高削韧与单体爆发）。
   - **纯弱力 (`W`) — 蚀变衰败域**：穿透护甲持续真伤 + 剥离 Boss 霸体/元素抗性。
3. **双力融合异变阵（6 种）**：不满足上述两者时，取占比最高的两种元素 $(A, B)$（均 $\ge 0.25$）触发融合法阵：
   - **`G + E` 磁暴漩涡**：聚怪牵引 + 高频感电麻痹（多敌遭遇战神技）。
   - **`G + S` 超密塌缩**：先重压定身再触发中心高倍率聚变爆破（Boss 斩杀核心）。
   - **`G + W` 熵寂深渊**：领域内敌人动作变慢且护甲随时间崩解（对抗高防重甲 Boss）。
   - **`E + S` 磁约束刃域**：为自身武器附加高能聚变电弧，持续时间内近战武技附带范围爆裂。
   - **`E + W` 裂变弧光**：穿透护甲的传染性衰变电弧，持续叠层后引爆。
   - **`S + W` 禁忌炼成**：强制将敌人身上的护盾、霸体或强化 Buff“衰变转化”为直接爆发伤害。

#### 第二层：占比连续微调（Ratio Modulation）
即使同为 `G + S`「超密塌缩」，具体比例仍实时影响数值权重：
- `G` 占比越高 $\rightarrow$ 法阵半径更大、牵引与定身持续时间更长；
- `S` 占比越高 $\rightarrow$ 中心核爆伤害倍率与削韧越高，但范围收束更紧凑；
- 剩余微量第三/第四元素（$< 0.25$）以附加词条形式提供小幅增益（如微量 `E` 缩短生效延迟，微量 `W` 附加破甲）。

#### 第三层：空间与视觉反馈
- 玩家脚下/背后随充能实时呈现**动态炼金光环**（四段弧线按当前四力占比动态伸缩与变色），无需紧盯角落数字即可靠余光判断当前配方和是否接近阈值。

---

## 4. 2D AVG 剧情与双向深度联动协议

### 4.1 统一状态中枢：`GameBlackboard`

2D 剧情引擎与 3D 战斗引擎之间**零直接耦合**，所有数据流均通过全局单例 `GameBlackboard`（支持序列化存档）交换：

```json
{
  "story_flags": {
    "ch0_interrogated_scholar": true,
    "ch0_spared_scout": false,
    "alignment_order_vs_entropy": -1
  },
  "codex_intel": {
    "boss_warden_weakness_known": true,
    "boss_warden_weak_combo": ["G", "W"],
    "unlocked_recipes": ["G+W", "G+S"]
  },
  "combat_modifiers": {
    "player_start_force": { "G": 0, "E": 20, "S": 0, "W": 20 },
    "boss_start_armor_multiplier": 0.85,
    "player_stance_preset": "martial_agile"
  },
  "battle_outcomes": {
    "last_battle_id": "ch0_boss_warden",
    "result": "victory",
    "broken_by_weakness_circle": true,
    "used_grand_unification": false,
    "player_hp_ratio": 0.62,
    "boss_mercy_triggered": true
  }
}
```

### 4.2 双向联动示例（序章闭环）
- **2D $\rightarrow$ 3D**：
  - 战前对话若通过正确提问套出线人口风 $\rightarrow$ `boss_warden_weakness_known = true`，3D 战斗中 Boss 血条旁会高亮提示「重甲惧怕：重渊(`G`) + 蚀变(`W`)」，且开局自带部分 `W` 预充能。
  - 若在 2D 剧情中选择先手奇袭而非正面宣战 $\rightarrow$ Boss 开局护甲系数降为 `0.85`。
- **3D $\rightarrow$ 2D**：
  - **常规击杀**：进入「冷酷终结」战后分支，获取常规线索。
  - **用 `G + W` 弱点法阵击破护甲后击败**：Boss 铠甲瓦解露出身世信物，解锁隐藏 2D 对话与关键世界观真相！
  - **战斗失败（非 Game Over 强制读档）**：进入「战败被俘 / 暂退」剧情线，允许玩家体验剧情分岔或重整再战。

### 4.3 自研数据驱动剧本 DSL（JSON 格式）

```json
{
  "scene_id": "ch0_observatory_intro",
  "background": "res://assets/vn/bg_observatory_placeholder.png",
  "nodes": [
    {
      "id": "n1",
      "type": "dialogue",
      "speaker": "流亡炼金术士・艾琳",
      "portrait": "erin_serious",
      "position": "right",
      "text": "塔顶的守望者披着「核契」锻造的圣甲，寻常刀剑连火花都劈不出来。",
      "next": "n2"
    },
    {
      "id": "n2",
      "type": "choice",
      "prompt": "你将如何回应？",
      "options": [
        {
          "text": "追问圣甲的律令破绽（情报判定）",
          "set_flags": { "ch0_interrogated_scholar": true },
          "set_intel": { "boss_warden_weakness_known": true },
          "next": "n3_intel"
        },
        {
          "text": "不必多言，直接拔剑登塔（速战流）",
          "set_modifiers": { "player_start_force": { "S": 30, "E": 20 } },
          "next": "n3_direct"
        }
      ]
    },
    {
      "id": "n4_battle",
      "type": "start_combat",
      "encounter_id": "ch0_boss_warden",
      "on_victory_weakness": "ch0_after_truth",
      "on_victory_normal": "ch0_after_normal",
      "on_defeat": "ch0_after_defeat"
    }
  ]
}
```

---

## 5. Godot 4 工程架构与目录规范

### 5.1 场景流转与模块解耦

```mermaid
flowchart LR
    Main["Main Root (SceneRouter)"] --> VN["2D AVG 剧情层 (VNScene)"]
    Main --> Combat["3D 魔武战斗层 (CombatArena)"]
    VN <-->|"读写剧情/情报/战前修正"| BB["GameBlackboard (Autoload)"]
    Combat <-->|"读取修正 & 写回战果"| BB
    Combat --> Alchemy["AlchemyResolver (四力配比引擎)"]
    VN --> StoryData["JSON 剧本与配置 (res://data/stories)"]
    Combat --> BossData["Boss 与技能数据 (res://data/combat)"]
```

### 5.2 推荐目录结构

```text
TheForce/
├── project.godot
├── docs/
│   └── DESIGN_AND_ARCHITECTURE.md     # 本文档
├── autoload/
│   ├── game_blackboard.gd             # 全局 Story-Combat 状态与存档中枢
│   ├── event_bus.gd                   # 跨模块解耦信号总线
│   ├── scene_router.gd                # 2D AVG <-> 3D Combat 无缝转场调度
│   └── alchemy_resolver.gd            # 四大基本力归一化、阵型判定与参数插值
├── data/
│   ├── stories/
│   │   ├── ch0_intro.json             # 序章战前 2D 剧本
│   │   └── ch0_aftermath.json         # 序章多结局战后 2D 剧本
│   └── combat/
│       ├── martial_skills.tres        # 武技动作帧、伤害与四力注能配置
│       ├── magic_circles.tres         # 11 种魔法阵基础参数与特效配置
│       └── boss_warden.tres           # 序章 Boss 数值、弱点与 AI 阶段
├── scenes/
│   ├── main.tscn                      # 启动根场景 + 转场遮罩层
│   ├── vn/
│   │   ├── vn_scene.tscn              # 2D AVG 演出主场景（背景/立绘/对话框/选项）
│   │   └── vn_controller.gd           # JSON 剧本解析、打字机、条件分支执行器
│   └── combat/
│       ├── combat_arena.tscn          # 3D 竞技场白盒（光照、天空、三渲二环境）
│       ├── player/
│       │   ├── player.tscn            # 3D 主角（白盒胶囊/武器骨架，预留 GLTF 插槽）
│       │   ├── player_controller.gd   # 第三人称移动、锁定相机、闪避/弹反、双轨充能
│       │   └── camera_rig.gd          # 越肩自由镜头 + Target Lock-On 插值
│       ├── boss/
│       │   ├── boss_warden.tscn       # 序章 Boss 白盒 + 状态机
│       │   └── boss_warden_ai.gd      # 攻击前摇预警、护甲机制、弱点受击记录
│       ├── alchemy/
│       │   ├── magic_circle_3d.tscn   # 3D 程序化魔法阵节点（旋转符文环 + 效果区）
│       │   └── force_hud.tscn         # 战斗 HUD（血量/耐力/四力占比环形法池/Boss情报条）
│       └── combat_manager.gd          # 战局初始化（读 Blackboard）与结算（写 Blackboard）
└── shaders/
    ├── cel_toon_3d.gdshader           # 暗黑风格化三渲二基础着色器（色阶阴影 + 菲涅尔边缘光）
    └── magic_circle.gdshader          # 动态四力混色炼金魔法阵程序化着色器
```

### 5.3 白盒到正式资产的无缝替换原则
- **3D 角色插槽化**：`player.tscn` 与 `boss_warden.tscn` 将视觉模型全部挂在 `VisualRoot` 子节点下，碰撞体、伤害判定盒（Hitbox/Hurtbox）与动作事件逻辑独立于模型之外；未来导入 Blender/Mixamo 的 `.glb` 模型时，只需替换 `VisualRoot` 并绑定 `AnimationTree` 即可。
- **2D 立绘占位可配置**：白盒阶段可用程序生成/纯色轮廓卡 + 表情文字标牌，所有资源路径集中在 `portrait_manifest` 映射表，后续换入正式立绘零代码改动。
- **三渲二风格前置**：即便在白盒阶段，也直接使用 `cel_toon_3d.gdshader` 和暗黑高对比光影，从第一天就建立正确的暗黑奇幻色调和法阵发光可读性。

---

## 6. 第一阶段目标：序章白盒垂直切片（MVP）

### 垂直切片验收闭环
1. **战前 2D AVG（~2 分钟）**：
   - 打字机对话、左右立绘切换/高亮、至少 2 处有实际影响的分支选项（情报套话 + 战前备战倾向）。
   - 平滑黑幕/炼金法阵转场切入 3D 竞技场。
2. **3D 魔武炼金 Boss 战（对决「重渊守望者」）**：
   - 第三人称自由镜头 + Tab/中键锁定 Boss；WASD 移动、空格闪避、右键弹反/格挡。
   - **武技注能**：左键轻击连招（叠 `E`/`W`）、重击/技能键（叠 `G`/`S`），完美闪避/弹反额外奖励大量对应力并触发短暂顿帧。
   - **专注引导**：按住 `Q`（切换当前引导元素 `1/2/3/4`）快速蓄能，角色脚下亮起蓄力法阵但移速降低。
   - **魔法阵爆发**：总充能 $\ge 100$ 后按 `R` 释放炼金魔法阵——完整支持 4 纯色阵 + 6 双力融合阵 + 大统一奇点，通过 Shader 动态混色并产生真实差异化机制（牵引、减速、破甲、连雷、核爆、强化附魔）。
   - **情报联动生效**：若战前套出弱点，HUD 显示提示；用 `G + W`（熵寂深渊）击破 Boss 重甲时触发特殊破防硬直并记录 `broken_by_weakness_circle = true`。
3. **战后 2D AVG 多分支结算**：
   - 自动根据 `battle_outcomes` 跳转到 3 条不同结局（弱点破甲真相线 / 常规击杀线 / 战败撤退线），并支持一键重玩体验不同抉择与打法。

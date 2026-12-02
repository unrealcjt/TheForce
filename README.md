# TheForce

> 暗黑古典奇幻 × 物理学四大基本力炼金魔武 × 2D AVG 深度叙事

《TheForce》是一款基于 **Godot 4.7** 开发的单人游戏:2D 视觉小说式分支叙事与 3D 第三人称即时魔武动作战斗深度联动。世界观将物理学的**四大基本力**(引力 / 电磁力 / 强核力 / 弱核力)解构为炼金术的四种原质。

## 核心特色

- **炼金魔法阵战斗**:武技命中、完美闪避/弹反和「专注引导」会向法池注入四种基本力。蓄满阈值后按四力占比展开魔法阵,共有 **11 种阵型**(大统一奇点、4 种纯色阵、6 种双力融合阵)。
- **越肩 3D 动作**:三段连招、跳跃与空中战斗、闪避翻滚、完美弹反、多目标锁定切换。
- **2D AVG 叙事**:数据驱动的 JSON 剧本引擎,支持条件分支、立绘差分和演出效果。含序章至第三幕共 10 份剧本、三个哲学终局和隐藏真结局,支持 NG+。
- **2D ↔ 3D 双向联动**:剧情抉择与情报会改变战局(Boss 弱点、初始状态),战斗结果会反过来影响剧情分支。两侧通过全局 `GameBlackboard` 交换数据,互不直接耦合。
- **Boss 战**:4 位以上机制各异的 Boss(见习圣骑士、占星院观测长、仲裁者零号、沉默司铎等),带多阶段破防机制。

## 四大基本力

| 基本力 | 代号 | 译名 | 色调 |
| :-- | :-: | :-- | :-- |
| 引力 | `G` | 重渊 / 坠律 | 深紫 / 墨黑 |
| 电磁力 | `E` | 曜弧 / 极雷 | 苍蓝 / 亮金 |
| 强核力 | `S` | 核契 / 缚律 | 炽红 / 熔岩白 |
| 弱核力 | `W` | 蚀变 / 衰律 | 幽绿 / 灰白 |

## 快速开始

### 环境要求

- [Godot 4.7.x](https://godotengine.org/download)(项目特性:`4.7`、Forward Plus 渲染器)
- 支持 Vulkan 的显卡
- (可选)Blender 5.1+,仅在修改 3D 模型时需要

### 运行

```bash
git clone https://github.com/unrealcjt/TheForce.git
cd TheForce
```

用 Godot 编辑器打开 `project.godot`,按 `F5` 运行(主场景 `res://scenes/main.tscn`)。

### 运行测试

```bash
godot --headless --path . --script res://tests/run_headless_tests.gd
```

## 操作(键鼠)

| 按键 | 功能 |
| :-- | :-- |
| `W A S D` / 鼠标 | 移动 / 视角 |
| `Tab` / `C` | 锁定 / 切换目标 |
| 左键 | 轻斩(三段连招,注入 `E`) |
| `F` | 重劈(注入 `G`);空中为星陨坠击 |
| `E` | 蚀刺(注入 `W`);空中为凌空蚀刺 |
| `Space` / `Shift` | 跳跃 / 闪避翻滚 |
| 右键 | 格挡 / 完美弹反(注入 `S`) |
| `1` `2` `3` `4` | 选择专注引导元素 G / E / S / W |
| 长按 `Q` | 专注引导(速充) |
| `R` | 展开炼金魔法阵(法池 ≥ 100) |
| `H` / `Esc` | 显示提示 / 暂停菜单(含法典) |

完整数值与阵型配比见 [战斗手册](docs/COMBAT_GUIDE.md)。

## 项目结构

```text
TheForce/
├── project.godot
├── autoload/        # 全局单例:EventBus、GameBlackboard、AlchemyResolver、AudioManager、SceneRouter
├── scenes/
│   ├── combat/      # 战斗:玩家、Boss、敌人、炼金 HUD/魔法阵、VFX
│   ├── vn/          # 视觉小说场景与控制器
│   └── ui/          # 主菜单、法典(Codex)
├── data/
│   ├── stories/     # JSON 剧本
│   └── combat/      # encounters.json 遭遇战配置
├── assets/          # 2D 背景/立绘、3D .glb 模型
├── shaders/         # 三渲二、刀光、魔法阵、预警等着色器
├── tests/           # 无头测试
└── docs/            # 设计、战斗、剧情、进度文档
```

## 文档

- [游戏设计与技术架构](docs/DESIGN_AND_ARCHITECTURE.md)
- [战斗使用手册](docs/COMBAT_GUIDE.md)
- [剧情圣经](docs/STORY_BIBLE.md)
- [开发进度与路线图](docs/DEVELOPMENT_PROGRESS.md)

## 开发状态

序章至第三幕终章的主线已全部完成(剧本、2D/3D 资产、Boss 战、结局与 NG+)。当前处于 Phase 6:手感与视听精修,剩余 Windows 独立发行版导出。详见 [开发进度](docs/DEVELOPMENT_PROGRESS.md)。

## 许可证

本项目采用 [MIT 许可证](LICENSE)。

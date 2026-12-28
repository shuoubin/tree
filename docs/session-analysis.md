# Session 逆向梳理与「树枝」的设计取舍

分析对象：本机 `/Applications/Session.app`（Session 2.13.14，Bundle ID `com.philipyoungg.session`）。
目的：理解其信息架构与交互模型，为原创实现「树枝」提供参考，不复制其代码、资源或品牌。

## 1. 观察到的应用结构

- **原生 macOS 应用**：`Contents/MacOS/Session` 是 x86_64 + arm64 的 Mach-O 通用二进制；`NSPrincipalClass = NSApplication`，主界面来自 `Main.storyboardc`，界面与状态大量使用 SwiftUI/AppKit。
- **系统扩展**：包含 `MacOSWidgetExtension.appex` 与 `MacOSIntent.appex`，说明支持桌面小组件和 App Intents / 快捷指令。
- **本地数据**：`Session.momd` 是 Core Data 模型；`Session/` 本地记录专注结果并同步到云端。
- **网络与账户**：`Info.plist` 中有 `BASE_API_URL = https://api.stayinsession.com`、`SUFeedURL` 和 `CFBundleURLSchemes = session`。资源中带 Firebase 相关 bundle；本地化文案包含账户、登录、订阅 Session Pro、恢复购买、多设备同步等条目。
- **系统集成**：`NSUserActivityTypes` 包含 `StartSessionIntent`、`FinishSessionIntent`、`ToggleSessionPauseIntent` 等；支持 AppleScript 自动化、Apple 日历同步、提醒事项权限、联系人权限。
- **音频资源**：`achievement.wav`、`ending-soon.wav`、`confident.m4r`、`light.m4r` 等提示音；还有海浪/雨声/钟表滴答等白噪音资源。
- **干扰拦截**：`Assets/website-blocker/` 与实际应用拦截逻辑，用于专注期间挡住网站和 App。
- **菜单栏**：本地化中有「菜单栏」「在菜单栏显示目标 / 时长 / 今日专注时长」「在 Dock 上隐藏图标」等选项。其文案也明确提到：当菜单栏图标太多时，菜单栏项目可能消失，建议使用 Bartender / Vanilla 之类的工具，或隐藏分类与目标以缩窄菜单栏。

## 2. 核心交互模型

从本地化、资源和用户可见流程可以还原出 Session 的主循环：

```
选择分类 / 项目 → 写下目标（intention） → 开始 Session
      ↓
专注倒计时（可暂停、可加时、可提前完成）
      ↓
专注结束 → 记录结果 / 可选反思 → 进入短休息或长休息
      ↓
休息结束 → 下一轮，或进入统计 / 日历回看
```

核心概念：

- **Session**：一次有开始和结束的专注时段；成功完成计为一轮，提前结束也会记录实际时长。
- **Intention / Project / Category**：目标、项目、分类，让一次专注"为了什么"变得明确。
- **Focus / Pause / Break**：专注、暂停、短休、长休；支持自动开始休息、自动开始下一轮、长休间隔。
- **Reflection / Analytics**：完成后询问反思，并在周/月视图中展示专注时长、完成数量、连续天数。
- **Calendar**：把 Session 画成时间线上的块，并与 Apple 日历双向同步。
- **Menu bar**：把剩余时间、当前目标、今日累计时长放到菜单栏。

这个模型的价值在于：**任务不是待办清单上的一个静态勾选项，而是倒计时进行中的"当前意图"**。专注结束后立即进入休息，形成节奏，而不是无休止地连续工作。

## 3. 哪些部分被借鉴，哪些没有

### 被借鉴的"工作流"（重新实现）

| Session 的概念 | 树枝 的实现 |
| --- | --- |
| 目标 intention | 今日任务 + 完成/预计"树枝"数量 |
| 专注计时、暂停、提前结束 | 每个任务自带每枝分钟数（1–180）；`TimerState` 状态机：`focus → shortBreak/longBreak`；基于绝对结束时间，睡眠不漂移 |
| 结束记录与回顾 | `FocusRecord`；提前结束只记录实际时间，不算完成一枝 |
| 长休循环 | 每完成 N 枝进入一次长休；长休结束/跳过后计数清零 |
| 菜单栏显示时长 / 任务 / 今日合计 | `NSStatusItem` + 可配置标题；状态栏菜单 |
| Dock 图标可隐藏 | 设置里切换 `NSApplication.ActivationPolicy` |
| 完成提示音与通知 | 本地 `UNUserNotificationCenter` 通知 + 系统提示音兜底 |

### 有意没有做的（v1.0 范围）

- 账户、登录、云同步、订阅/付费墙、Firebase 分析
- Apple 日历 / 提醒事项集成
- 应用拦截、网站拦截、Slack 拦截、勿扰模式联动
- 快捷指令 / App Intents / AppleScript 自动化
- 白噪音与 Apple Music / Spotify 自动化
- 菜单栏显示图标的管理（本机由应用自带、嵌在顶部菜单栏内的备用入口兜底）

原因：用户的需求是**在 MacBook Pro 上自己用、本地运行、做任务规划与学习倒计时**。去掉账户、网络和系统级拦截后，状态机与 UI 可以在一个无依赖的 SwiftPM 工程中完整、可测试地实现。

## 4. 树枝的原创实现

### 4.1 架构

```
ShuzhiCore（纯逻辑，可测试）
  Models.swift      TaskItem / FocusRecord / TimerState / AppSettings / PersistedState
  AppStore.swift    @MainActor ObservableObject，计时状态机、任务、统计、设置
  PostgresStore.swift PostgreSQL 存储（Docker 容器 + psql）与内存测试存储
Shuzhi（AppKit + SwiftUI）
  ShuzhiApp.swift           @main、NSApplicationDelegate、主菜单、主窗口、NSStatusItem、NSPopover
  AppCommands.swift         SwiftUI 与 AppKit 的桥接
  TopTabController         菜单栏满时嵌在顶部菜单栏里的备用入口
  NotificationService      本地通知调度与去重
  MainView / TodayView / StatsView / SettingsView / MenuBarView / TopTabView
  Theme.swift / Components.swift  动态浅/深色配色、品牌标记、进度环、生长树枝插画
```

### 4.2 计时状态机

- `TimerState.phase`: `idle / focus / shortBreak / longBreak`
- 运行时以 `endDate` 为唯一时间基准；`remaining(at:)` 由 `ceil(endDate - date)` 计算，Mac 睡眠或 App 被挂起时计时不会漂移。
- `isPaused` 由 `endDate == nil && !breakReady` 推导；`breakReady` 表示"专注已完成，等待用户开始休息"。
- 专注时长是**按任务**的：`TaskItem.minutesPerBranch` 记录这个任务每一枝多少分钟（新建时可以从预设或 1–180 自定义）；没有值的旧任务回落到设置里的默认时长。
- 专注自然结束：写入 `FocusRecord(completed: true)` → 任务 `completedPomodoros += 1` → `cycleCount += 1` → 按 `longBreakEvery` 选择短/长休息；`autoStartBreak` 决定立即开始还是等待点击。
- 提前结束：记录实际专注秒数，`completed: false`，不增加 `completedPomodoros`，不推进长休循环。
- 顶部菜单栏的快捷动作：`cancelFocus()` 取消本轮且不记录；`advanceToNextPlan()` 记录当前已专注时长（部分完成），然后立即开始下一个未完成计划。
- 已完成树枝统一从任务汇总：`completedBranches = Σ task.completedPomodoros`。`FocusRecord` 只负责分钟/周图和最近记录，不参与「已完成树枝」的显示，这样任务行上的 4/5、3/4…… 相加一定等于统计数字。
- App 关闭后重新打开：若 `endDate` 已过，在加载时补记专注（`endedAt = endDate`），并给出休息建议；如果还在进行中，直接按剩余时间继续。
- 长时间休眠后恢复：不会自动 Cascade 到长时间休息，只显示休息建议，避免"醒来发现已经在休息"的困惑。

### 4.3 菜单栏与内嵌备用入口

实际开发中验证到：在这台 16 英寸 MacBook Pro 上，菜单栏空间已被多个状态栏应用占满时，新创建的 `NSStatusItem` 不会显示（窗口被系统停放在应用菜单一侧，occlusion 为不可见）。参考应用 Session 的本地化也确认了同一系统行为。

解决方式：

1. 保留真正的 `NSStatusItem`：只要菜单栏有空间，它就是正常、原生的状态栏项目，支持左键面板与右键菜单。
2. 每 0.25s（复用 UI 时钟）检查状态栏按钮窗口是否位于屏幕右半区；如果在左侧，说明被 macOS 收起。
3. 此时显示 `TopTabController`：一个非激活的 `NSPanel`，窗口层级为 `.statusBar`，定位在**顶部菜单栏内部**（刘海屏为摄像头左侧的 `auxiliaryTopLeftArea` 空白处；非刘海屏为菜单栏中部空白处）。专注时它显示「计划名称 · 剩余时间」+ 三个圆形图标按钮（暂停/继续 `pause.fill`/`play.fill`、取消 `stop.fill` 方形、下一个计划 `forward.end.fill` 双三角）；休息建议时在同一行内提供 `play.fill`（开始）与 `forward.end.fill`（跳过休息）图标按钮；休息进行中为 `pause.fill` + `forward.end.fill`；休息暂停时为 `play.fill` + `forward.end.fill`；空闲时显示「树枝」/今日分钟数。点击文字区域，弹出的仍是同一个 `MenuBarView` 面板。
4. `MenuBarView` 面板的宽度和高度固定；今日计划全部放在任务区的 `ScrollView` 中，超出可显示数量时显示滚动条，不再提供跳转到主窗口的「查看全部」链接。
4. `MenuBarView` 面板自身带两个独立入口：`计时设置` 在面板内切换到计时/休息参数页；`＋ 新建计划` 展开快速表单，可直接填写名称、预计枝数与每枝分钟数并创建任务，无需先打开主窗口。
4. 空间恢复后，`TopTabController` 自动隐藏。
5. 设置页展示当前状态说明，并允许关闭备用入口（默认开启）。

### 4.3.0 自动避让前台应用菜单（完整入口 / 小图标）

- 备用入口不再无条件占着左侧菜单栏：每次刷新时计算左侧可用区（从当前前台应用的菜单栏右边缘到刘海左缘）。
- 若应用拥有 Accessibility 权限，直接通过 AX 读取前台应用菜单栏各菜单项的 `position + size` 得到精确 `maxX`；未授权时使用本机实测的应用菜单宽度表（仅覆盖已知应用），未知应用保守使用小图标。
- 可用宽度够（完整入口 244 + 8 边距）时显示完整入口（计划名 / 剩余时间 / 控制图标）；不够时切换成 34×30 的小树图标，位置贴近刘海左侧，仍然在菜单栏里，不会变成桌面悬浮窗，也不会压住 Chrome 的「窗口 / 帮助」等菜单。
- 面板（NSPopover）打开期间冻结模式，避免锚点宽度切换造成面板跳动；面板关闭后按当前前台应用重新计算。
- 实测：Chrome 前台时菜单右边缘约 594，完整入口起点 519 会重叠 → 自动缩成小图标；微信前台（菜单约 320）仍然显示完整入口。

### 4.3.1 点击菜单栏入口不拉起主窗口

AppKit 的 `NSApp.activate(ignoringOtherApps:)` 在激活应用时会把应用已有的主窗口带到最前。如果用户只是把「控制台」主窗口留在后面（被其他应用遮挡），点击顶部菜单栏入口就会让它重新跳出。当前 `togglePopover(anchor:)` 在激活前会检查：若应用不处于活跃状态、主窗口可见且未最小化，先 `orderOut` 主窗口，再激活应用显示 NSPopover。结果：

- 点击顶部入口只显示/收起菜单栏面板；
- 被遮挡的主窗口保持隐藏，不会跳到其他应用前面；
- 面板内的窗口按钮、Dock 图标和「打开主窗口」菜单仍可显式打开主窗口。

### 4.4 桌面悬浮窗（已移除）

初版曾提供一个可选的桌面悬浮小卡片（`NSPanel`）。按用户要求，当前版本已经移除桌面悬浮窗及其设置项；应用只保留顶部菜单栏入口、菜单栏面板和主窗口，不再创建任何桌面悬浮窗口。

### 4.4.1 PostgreSQL 存储

- 通过 `docker-compose.yml` 启动 `postgres:16-alpine` 容器 `shuzhi-postgres`；宿主机目录 `/Users/ldh/data/tree` 绑定挂载到 `/var/lib/postgresql/data`。
- `shuzhi` 为用户数据库，`shuzhi_test` 为测试/演示数据库；两个数据库结构相同但完全隔离。
- 状态整体编码为 JSONB，存入 `tree_state` 单行表（`id = 1`）；`tree_tasks` 与 `tree_records` 视图让任务/记录可以直接用 SQL 查看。
- Swift 端没有引入第三方 PostgreSQL 驱动（构建环境无法访问 GitHub）：`PostgresStore` 同步调用本机 `docker exec shuzhi-postgres psql`。容器存在但停着时会先 `docker start`；Docker/容器不可用时不写入并展示错误提示，避免误覆盖数据。

### 4.5 测试与数据隔离

- `ShuzhiCoreTests` 共 23 个测试：21 个基于 `InMemoryStateStore` 的纯逻辑测试，加上 2 个针对独立测试库 `shuzhi_test` 的 PostgreSQL 集成测试。
- 集成测试会把整份状态写入 `shuzhi_test`、用新的 `PostgresStore` 重新读取并校验任务、专注记录、树枝统计；`resetForTesting()` 内置“仅限 `shuzhi_test`”守卫，拒绝对用户库 `shuzhi` 做清理。
- 演示/screenshot 数据通过 `scripts/make_demo.py` 写入 `shuzhi_test`，并以 `--db-name shuzhi_test` 启动 App；正常启动固定使用用户库 `shuzhi`。

## 5. 与 Session 的视觉区别

- 没有复刻 Session 的字体、配色、图标、音频或任何素材。
- 树枝的视觉概念是「一枚种子 → 向上生长的枝条」：应用图标与界面中的生长插画均用 Pillow/Canvas 程序化绘制；配色为暖纸色 + 深林绿 + 少量金色。
- 底部大卡片用「完成进度 = 已生长比例」的进度环，随着专注推进，枝条逐节长出叶片；这与 Session 的分钟刻度盘是两套不同的表达。

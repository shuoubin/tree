# 树枝

> 把今天，长成你想要的样子。

「树枝」是一款为 macOS 设计的本地专注、任务规划与倒计时工具。它借鉴了 Session 的「目标 → 专注 → 休息 → 回顾」工作流，但界面、代码、图标和文案都是原创实现；不包含 Session 的任何代码或资源，也不需要账号、订阅或联网。

![树枝 · 今日](docs/screenshots/today.png)

## 功能

- **顶部入口**：常驻菜单栏小图标；可以显示倒计时、当前任务、今日专注时长。
- **顶部菜单栏直接看进度**：专注时显示**当前计划名称 + 剩余时间**，后面跟三个圆形图标按钮：暂停/继续（`pause.fill` / `play.fill`）、取消（`stop.fill` 方形）、下一个计划（`forward.end.fill` 双三角）。休息建议出现时用 `play.fill` 开始、`forward.end.fill` 跳过休息；休息进行中用 `pause.fill` 暂停、`forward.end.fill` 跳过休息。
- **点击面板**：左键点击顶部菜单栏里的树枝入口，看到当前任务的倒计时、暂停/继续、延长 5 分钟、提前结束、开始/跳过休息，以及**今日全部计划**。
- **不会拉起主窗口**：点击顶部入口只显示/收起菜单栏面板；即使主窗口被其他窗口遮住或已经隐藏，也不会把主窗口带到前面。需要主窗口时，点面板右上角的窗口图标、Dock 图标，或面板 `…` 菜单里的「打开主窗口」。
- **全部计划可滚动**：菜单栏面板的宽度和高度保持固定；今日计划会全部列出，放不下时在任务区域内部滚动，并显示滚动条，不再跳转主窗口。
- **菜单栏面板里直接操作**：
  - **计时设置**：不用打开主窗口，直接在面板里调整默认每枝时长、短/长休息、长休息间隔、自动开始休息与提示音。
  - **新建计划**：在面板里展开快速表单，填写计划名称、预计几枝、每枝多少分钟并直接创建。
- **今日任务**：添加任务、估计需要几枝、**为每个任务单独设置每枝时长**（预设 5–120 分钟，或自定义 1–180 分钟）、选中任务、开始专注、勾选完成；支持菜单里的重命名、改时长、删除、标记完成。
- **专注 / 休息循环**：每一枝按所属任务自己的分钟数倒计时（不同任务可以 15 / 30 / 45 分钟各不一样）；专注 → 短休息 → 长休息；可设置每几枝长休息、自动开始休息、完成提示音。
- **生长记录**：今日/本周/累计专注、已完成树枝数、连续生长天数、最近 7 天柱状图、最近专注记录。已完成树枝数统一等于所有任务各自已完成树枝数之和。
- **本地通知**：计时结束时发送系统通知；没有通知权限时仍会播放提示音。
- **PostgreSQL 数据存储**：数据保存在本机 Docker 容器 `shuzhi-postgres` 的 PostgreSQL 中，数据目录固定挂载到 `/Users/ldh/data/tree`；没有云端、没有账户、没有分析 SDK。
- **菜单栏已满时的备用入口**：当 macOS 因为空间不足而收起状态栏图标时，应用会自动检测，并在**顶部菜单栏内部**的空白处显示一个同样的小枝入口（与系统图标同一行），不会跑到桌面上。它会避让当前前台应用的菜单：空间够时显示完整的计划名 / 剩余时间 / 控制图标；左侧被应用菜单占满时自动缩成一个小树图标，点击仍打开同一个面板，不会盖住 Chrome 等应用的菜单栏选项。详见下文。

### 界面预览

| 菜单栏面板 | 菜单栏内 · 计时设置 |
| --- | --- |
| ![菜单栏面板](docs/screenshots/popover.png) | ![菜单栏内计时设置](docs/screenshots/menubar-settings.png) |

Chrome 菜单栏占满左侧时自动缩成小树图标：

![Chrome 菜单栏避让 / 小图标](docs/screenshots/menubar-compact.png)

| 菜单栏内 · 新建计划 | 生长记录 |
| --- | --- |
| ![菜单栏内新建计划](docs/screenshots/quick-add.png) | ![生长记录](docs/screenshots/stats.png) |

| 设置 | 今日主窗口 |
| --- | --- |
| ![设置](docs/screenshots/settings.png) | ![今日主窗口](docs/screenshots/today.png) |

## PostgreSQL 数据存储（Docker）

数据保存在本机 PostgreSQL 中，由 Docker 容器提供：

- 容器名：`shuzhi-postgres`（镜像 `postgres:16-alpine`）
- 数据目录：`/Users/ldh/data/tree` 挂载到容器内 `/var/lib/postgresql/data`
- 端口：`127.0.0.1:54329`（只监听本机）
- 用户数据库：`shuzhi`（你日常使用的数据）
- 测试/演示数据库：`shuzhi_test`（自动测试与演示数据只用它，不会碰 `shuzhi`）
- 数据表：`tree_state`（一份 JSONB 状态文档）+ 便于查看的 `tree_tasks`、`tree_records` 视图

启动 / 停止：

```bash
bash scripts/db_up.sh      # 启动容器、等待 PostgreSQL、初始化两个数据库与表
bash scripts/db_down.sh    # 停止容器（/Users/ldh/data/tree 中的数据保留）
bash scripts/db_psql.sh    # 进入用户数据库 shuzhi 的 psql
bash scripts/db_psql.sh shuzhi_test   # 进入测试数据库
```

应用启动时如果容器存在但只是停着，会自动执行 `docker start shuzhi-postgres`；如果 Docker 没有运行，应用会显示红色提示并**不会写入数据**，避免覆盖已有状态。

查看当前数据：

```bash
docker exec shuzhi-postgres psql -U shuzhi -d shuzhi -c "SELECT * FROM tree_tasks;"
docker exec shuzhi-postgres psql -U shuzhi -d shuzhi -c "SELECT * FROM tree_records;"
```

## 安装

已构建好的文件在 `dist/`：

- `dist/树枝.app`：可直接运行的应用
- `dist/树枝-1.0.0.dmg`：拖拽安装镜像（应用 + `Applications` 快捷方式）
- `dist/树枝-1.0.0.zip`：应用压缩包

当前这台 Mac 已安装到 `/Applications/树枝.app`。

手动安装：

1. 确认 Docker Desktop 正在运行。
2. 在项目目录执行 `bash scripts/db_up.sh`（首次会创建 `/Users/ldh/data/tree` 并初始化 `shuzhi` / `shuzhi_test`）。
3. 打开 `dist/树枝-1.0.0.dmg`。
4. 把「树枝」拖进「Applications」。
5. 在「应用程序」里打开「树枝」。

> 这是本地自签名（ad-hoc signed）的构建，没有经过 Apple 公证。
> 在本机生成并运行时不会触发 Gatekeeper；如果通过浏览器/聊天工具传输后首次打开被拦截，右键 →「打开」，或执行
> `xattr -dr com.apple.quarantine /Applications/树枝.app`。

系统要求：macOS 13 或更新版本；当前构建为 Apple Silicon（arm64）。

## 使用说明

1. **添加任务**：在「今日」右侧输入框写下一个想完成的事，用叶子按钮选择预计需要几枝，再用时钟按钮选择这一枝多少分钟（预设或「自定义…」），按回车或点击向上箭头添加。也可以直接点顶部菜单栏入口 →「＋ 新建计划」在面板里创建。
2. **每枝时长**：选中一个任务后，左侧大卡片右上角的「每枝 X 分钟」可以直接修改这个任务的时长；任务行 `…` 菜单里的「设置每枝时长…」也可以。设置里的「默认每枝时长」只作为新建任务的默认值。
3. **计时设置**：点顶部菜单栏入口 →「计时设置」，在面板里直接调整默认每枝时长、短休息、长休息、长休息间隔、自动开始休息和提示音，立即生效。
4. **开始专注**：点击任务右侧的播放按钮，或选中任务后点击左侧大卡片里的「开始专注」。修改时长会在下一次开始专注时生效，不影响已经进行中的一轮。
5. **顶部菜单栏显示**：专注时显示「计划名称 · 剩余时间」，右侧是三个圆形图标按钮：
   - `pause.fill`（双竖线）/ `play.fill`（三角）：暂停计时并保留剩余时间 / 继续；
   - `stop.fill`（正方形）：取消本轮，不记录时长，计划保留；
   - `forward.end.fill`（双三角）：下一个计划——把当前已专注时长记入记录，并立即开始下一个未完成计划（没有下一个时回到空闲）。
   鼠标悬停在图标上会显示对应提示。
6. **暂停 / 继续 / 延长 / 提前结束**：在左侧专注卡片或菜单栏面板里都可以操作。
7. **结束一轮**：倒计时归零会自动记入一条专注记录，并长出一枝；提前结束会记录实际已专注时间，但不算完成一枝，也不会推进长休息计数。
8. **休息**：专注结束后会进入休息建议，此时顶部菜单栏用图标操作：`play.fill`（三角）开始休息，`forward.end.fill`（双三角）跳过休息。休息进行中显示 `pause.fill`（暂停）与 `forward.end.fill`（跳过休息）；暂停的休息显示 `play.fill`（继续）与 `forward.end.fill`。长休息结束后循环计数归零。
9. **隐藏窗口**：关闭主窗口后应用仍驻留在菜单栏；点击菜单栏里的树枝入口只打开菜单栏面板，不会自动把主窗口拉回来。需要主窗口时，点面板右上角的窗口图标。
10. **退出**：有 Dock 图标时用 `⌘Q`；或者打开菜单栏面板，在右下角 `…` 菜单里选择「退出树枝」。专注计时进行中退出会先确认。
11. **右键菜单**：当系统菜单栏图标正常显示时，右键点击图标可快速打开主窗口、开始/暂停或退出。

### 菜单栏图标被 macOS 收起了怎么办？

这台 MacBook Pro 的菜单栏已经有较多图标。macOS 在空间不足时会把新的状态栏项目收起——参考应用 Session 的本地化文案也提到过这个系统行为。此时：

- 「树枝」会检测到自己的真实菜单栏图标没有显示在右侧状态区；
- 它会在**顶部菜单栏内部**、摄像头刘海左侧的空白处，绘制一个与系统状态栏项目同高的入口；
- 专注时它直接显示「小树 + 计划名称 + 剩余时间」，后面跟三个圆形图标按钮：暂停/继续（`pause.fill` / `play.fill`）、取消（`stop.fill` 方形）、下一个计划（`forward.end.fill` 双三角）；休息建议时显示「休息 · 05:00」并给出 `play.fill`（开始）与 `forward.end.fill`（跳过休息）；休息进行中为 `pause.fill` + `forward.end.fill`；没有计时时显示「树枝」或今日分钟数。点击文字区域，弹出的仍是同一个专注面板；
- 它不会出现在桌面上，也不会占用屏幕内容区域；
- 一旦你退出几个菜单栏后台应用（或使用 Ice、Bartender 等菜单栏管理工具）腾出空间，系统菜单栏图标会自动恢复，备用入口会自动隐藏。

| 执行计划时 · 顶部菜单栏 | 休息建议 · 顶部菜单栏 |
| --- | --- |
| ![菜单栏内计划与倒计时](docs/screenshots/menubar-entry.png) | ![菜单栏内开始与跳过休息图标](docs/screenshots/menubar-break.png) |

「设置 → 顶部菜单栏」会显示当前状态，并提供「菜单栏满时的备用入口」开关。这个备用入口只在真实图标不可见时出现，不会在正常 Mac 上重复显示。

## “已完成树枝”怎么统计

- 每个计划任务都有两个数字：`已完成 / 预计`（单位：枝）。
- 每完整完成一轮专注，对应任务的 `已完成` 加 1；提前结束或取消不会加。
- 菜单栏面板、今日页和「生长记录」里的 **已完成树枝** = 所有任务的 `已完成` 之和。比如五个任务分别完成 4、3、2、1、0 枝，就显示 10 枝；不会再出现任务行加起来 10 枝而统计里只显示 2 枝的不一致。
- **今日专注分钟** 统计的是实际专注时间（包含提前结束的时间），和「已完成树枝」口径不同：分钟看投入，树枝看完整完成的轮次。

## 数据与隐私

- 数据保存在本机 PostgreSQL 容器 `shuzhi-postgres` 中，宿主机数据目录为 `/Users/ldh/data/tree`。
- 日常使用写入数据库 `shuzhi`；自动测试与演示只使用独立的 `shuzhi_test`，不会读写你的数据。
- 应用只通过本机 `docker exec ... psql` 访问容器，不包含外部网络请求；没有登录、账号、云同步或分析 SDK。
- 设置里可以清空当前数据库中的任务与专注记录（保留偏好设置）；也可以停止容器后备份/删除 `/Users/ldh/data/tree`。

## 从源码构建

要求：macOS 13+、Swift 5.9+（本机使用 Command Line Tools 中的 Swift 6.1.2）、Docker Desktop（本机 PostgreSQL）。Swift 侧无需 CocoaPods、Xcode 工程或第三方包依赖。

```bash
make db-up                # 启动本地 PostgreSQL（容器 + 数据目录初始化）
make test                 # 自动 db-up 后运行 23 个测试（含 PostgreSQL 测试库集成测试）
make app                  # 生成 dist/树枝.app、DMG 与 ZIP
make install              # 复制到 /Applications 并启动（会确保 PostgreSQL 已启动）
make demo                 # 向 shuzhi_test 写入演示数据并用测试库启动应用
```

也可以直接：

```bash
swift build -c release
bash scripts/build_app.sh
```

目录结构：

```text
Sources/
  ShuzhiCore/       纯逻辑：数据模型、计时状态机、统计、PostgreSQL 存储（Docker）/内存测试存储
  Shuzhi/           AppKit + SwiftUI：菜单栏、弹出面板、主窗口、设置
Tests/
  ShuzhiCoreTests/  Swift Testing 单元测试 + shuzhi_test 集成测试（23 个）
Resources/          Info.plist、图标（由脚本生成）
scripts/            图标生成、数据库启停、演示数据、打包与安装脚本
docker-compose.yml  本机 PostgreSQL 容器定义
docker/             初始化测试数据库、schema 与查询视图
docs/               Session 分析与界面截图
```

本地预览（写入独立的测试库，不影响正式数据）：

```bash
python3 scripts/make_demo.py
open -n dist/树枝.app --args --db-name shuzhi_test
```

`--db-name shuzhi_test` 只用于开发预览；正常启动使用默认的用户数据库 `shuzhi`。`scripts/make_demo.py` 也会拒绝写入除 `shuzhi_test` 之外的数据库。

## 与 Session 的对照

对参考应用的逆向梳理见 [docs/session-analysis.md](docs/session-analysis.md)。简述：

| 参考应用 Session 的做法 | 树枝 v1.0 的做法 |
| --- | --- |
| 「目标」+ 专注计时、暂停、提前结束 | 今日任务（每任务可单独设置每枝分钟数）+ 专注/短休/长休状态机、暂停、+5 分钟、提前结束 |
| 反思、日历、连续天数 | 生长记录、7 天柱状图、最近记录、连续天数 |
| 菜单栏显示时长/任务/今日总时长 | 同样的菜单栏显示选项，并可隐藏 Dock 图标 |
| 应用/网站拦截、Slack、Apple 日历、快捷指令、云同步 | 未包含；v1.0 专注做轻量本地工具 |

### 已知取舍

- 没有云同步、账户、Apple 日历、快捷指令、应用/网站拦截和菜单栏自动启动项。
- 菜单栏面板宽高固定（372×620）；今日计划全部在任务区显示，超过可容纳数量时在面板内部滚动，不会跳转主窗口。
- 仅发送本地通知；若通知权限被拒绝，使用系统提示音作为兜底。
- 当前发布包为 Apple Silicon 构建；源码可在其他 Mac 上重新编译。

## 许可

个人本地使用。若需分发，请自行补充签名、公证与许可证。

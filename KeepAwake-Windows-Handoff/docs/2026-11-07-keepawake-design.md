# KeepAwake 设计规格

**日期**：2026-11-07
**状态**：待用户复核
**来源**：对已安装的 Lungo 2.8.3（Setapp 版）的 REA 逆向分析 + 本机实测验证

---

## 1. 目标与非目标

### 1.1 目标

构建一个 macOS 菜单栏常驻应用 `KeepAwake`，用 IOKit 电源断言阻止 Mac 自动睡眠。

核心可用范围（已与用户确认）：

- 菜单栏图标 + 下拉菜单
- 预设时长（10 分钟 / 30 分钟 / 1 小时 / 2 小时 / 4 小时 / 12 小时 / 一直）
- 倒计时显示
- 直接调用 `IOPMAssertionCreateWithName` / `IOPMAssertionRelease` 申请与释放断言

### 1.2 非目标（本期明确不做）

以下能力存在于 Lungo 2.8.3 中，但**不在本期范围**。列出以避免实现期范围蔓延：

- `lungo:` URL scheme 与 `activate`/`deactivate`/`toggle` 命令
- AppIntents / 快捷指令（`GetEnabledStateIntent`、`SetEnabledStateIntent`、`GetRemainingTimeIntent`、`AdjustTimeIntent`）
- CLI 状态通道（`NSDistributedNotificationCenter` + `com.sindresorhus.Lungo.writeStateForCLI`）
- 电池策略（`deactivateWhenOnBattery`）、`SMAppService` 登录项
- 崩溃上报（sentry.io）
- 设置界面 / 深浅色适配 / 进度环图标动画

> 关于双断言类型：`allowDisplayToSleep` 开关**在本期范围内**——它只是让用户在两种 `AssertionKind` 之间选择（`PreventUserIdleSystemSleep` ↔ `PreventUserIdleDisplaySleep`），实现成本极低，且是"保持电脑唤醒但允许屏幕休眠"这一常见诉求的唯一实现方式。菜单中保留该开关项。

### 1.3 与 Lungo 的关系

本项目是**独立实现**，不复制 Lungo 的代码。逆向分析只用于确认公开可查的 macOS API 用法与设计惯例（IOKit 断言机制、单调计时器、睡眠感知、菜单栏应用形态）。Lungo 为闭源付费软件，其代码不可复制；本项目基于 Apple 公开文档与实测行为独立编写。

---

## 2. 关键技术事实（已实测验证，非推测）

设计前在本机（macOS 27.2 / arm64）完成验证，以下均为**观察结果**：

| 事实 | 验证方式 | 结论 |
|---|---|---|
| `IOPMAssertionCreateWithName` 签名为 4 参数 | SDK 头文件 `IOPMLib.h:776` | `(type, level, name, &id)`，**没有** "details" 参数 |
| SwiftPM 可构建 AppKit + IOKit 可执行文件 | `swift build` 成功 | 无需 Xcode 工程 |
| 断言真实生效 | `rc=0`，`pmset -g assertions` 出现 `PreventUserIdleDisplaySleep named: "probe is keeping your Mac awake"` | IOKit 断言在本机可用 |
| 断言可干净释放 | release 后 `pmset` 中该行消失 | 生命周期可控 |
| 非 bundle 的 SwiftPM 二进制可渲染菜单栏项 | 菜单栏截图像素差分 bbox x≈182–318 | 菜单栏图标可行 |
| 非 bundle 进程可隐藏 Dock 图标 | `setActivationPolicy(.accessory)` → `activationPolicy()==1`；Dock 截图无图标 | 纯 accessory 应用可行 |
| `mach_absolute_time` 在系统睡眠时**停止** | 本机实测：absolute=148339s、continuous=319793s，差 **47.63 小时**=该机累计睡眠时长 | 睡眠中"保持唤醒"无意义，倒计时应暂停 |
| `SuspendingClock` 语义 = 睡眠时停止 | Apple 官方文档原文："A clock that measures time that always increments but **stops incrementing while the system is asleep**" | 这正是本项目需要的时钟 |
| `ContinuousClock` 语义 = 睡眠时**继续** | Apple 官方文档原文："always increments and **does not stop** incrementing while the system is asleep" | 语义与本项目相反，**不可用** |
| `swift-testing` 可在 SwiftPM 中使用 | `swift test` 通过 | 采用 swift-testing 而非 XCTest |

> 注意：`IOPMAssertionCreateWithName` 的第 4 个参数是 `UnsafeMutablePointer<IOPMAssertionID>`。首次编码时若按 5 参数（带 details）写会编译失败——这是 SDK 事实，不是设计选择。

> **时钟选型的关键区分**（本项目最容易搞错的一点）：Swift 有两个语义相反的时钟。`ContinuousClock` 虽然名字像"连续"，但它**包含**睡眠时间（等价 `mach_continuous_time`）；`SuspendingClock` 才是**排除**睡眠时间的那个（等价 uptime 基准）。本项目要求"睡眠时暂停"，因此必须用 `SuspendingClock`。名字容易误导，务必以 Apple 文档原文为准。

---

## 3. 架构

### 3.1 模块划分

```
KeepAwake/
├── Package.swift
├── Sources/
│   ├── KeepAwakeKit/          纯逻辑库，不依赖 AppKit
│   │   ├── PowerAssertion.swift     IOKit 断言封装
│   │   ├── MonotonicClock.swift     SuspendingClock 抽象 + 实现
│   │   ├── Countdown.swift          deadline 语义的倒计时器
│   │   ├── KeepAwakeController.swift 状态机
│   │   ├── Settings.swift           UserDefaults 持久化
│   │   ├── MenuItem.swift           菜单项数据模型
│   │   └── MenuBuilder.swift        菜单内容构建（唯一事实来源）
│   └── keepawake/             AppKit 可执行外壳
│       ├── main.swift               启动引导 + 调试模式
│       ├── AppDelegate.swift        退出前显式释放断言
│       └── MenuBarController.swift  状态栏图标与菜单
├── Tests/
│   └── KeepAwakeKitTests/
├── Scripts/
│   ├── make-app.sh             组装 .app bundle
│   └── verify.sh               端到端验证（构建→测试→pmset 断言→打包）
└── docs/superpowers/specs/
```

**依赖方向**：`keepawake` → `KeepAwakeKit`（单向）。`KeepAwakeKit` 不 import AppKit，因此其全部逻辑可在无 GUI 环境下测试。

### 3.2 组件职责

#### `PowerAssertion` — IOKit 封装

```swift
public enum AssertionKind: Sendable {
    case preventSystemSleep   // PreventUserIdleSystemSleep
    case preventDisplaySleep  // PreventUserIdleDisplaySleep
}

public final class PowerAssertion {
    private var id: IOPMAssertionID?
    public static func create(kind: AssertionKind, name: String) throws -> PowerAssertion
    public func release()
}
```

- 包装 `IOPMAssertionCreateWithName`（4 参数）与 `IOPMAssertionRelease`
- 创建失败抛 `PowerAssertionError`（携带 `IOReturn`）
- `release()` 幂等：内部把 `id` 置空，二次调用直接返回，不重复释放
- **释放失败时保留 `id`**，让 `deinit` 还有机会再试一次——若在此处清空 `id`，内核侧的断言就再也无人能释放，那正是最要命的"幽灵断言"

**为什么是 class 而非 struct**：`release()` 需要修改自身状态以保证幂等。struct 的 `mutating` 方法在值拷贝后会产生两个独立的"已释放"标记，反而可能重复调用 `IOPMAssertionRelease`。class 的引用语义让"释放"这一动作全局唯一，符合断言是**全局内核资源**的事实。

#### `Countdown` — 睡眠感知的单调计时器

```swift
public protocol CountdownTimer: AnyObject {
    var remaining: TimeInterval { get }
    func start(duration: TimeInterval)
    func cancel()
    var onTick: ((TimeInterval) -> Void)? { get set }
    var onFinish: (() -> Void)? { get set }
}
```

实现要点：

- **基准时钟**：`SuspendingClock`（Apple 文档明示：系统睡眠期间停止递增）。
  - **不使用** `ContinuousClock`——它包含睡眠时间，语义相反
  - **不使用** `Date`——挂钟会被用户改动
- **暂停语义自动成立，无需补偿运算**：
  - 记录 `deadline = SuspendingClock.now + duration`
  - 每次 tick 计算 `remaining = deadline - SuspendingClock.now`
  - 因为 `SuspendingClock` 在睡眠期间停走，睡眠 1 小时后 `remaining` **自动保持不变**——不需要 `pause()`/`resume()`，也不需要"加上睡眠时长"的补偿公式
  - 这比"监听睡眠通知 + 手工补偿"更简单且不会算错
- **timer 驱动**：`DispatchSourceTimer`（非 `Timer`），间隔 1s
  - 唤醒后首次 tick 会立即反映真实剩余时间（因为剩余时间由时钟差值算出，而非"每 tick 减 1"）
  - 实现上仍监听 `NSWorkspace.didWakeNotification`，**仅用于立即触发一次 UI 刷新**，不参与时间计算
- **挂钟漂移免疫**：全程单调时钟，用户改系统时间不影响倒计时

> **实现期易错点**：不要用"每次 tick 减 1 秒"的累减式倒计时。睡眠期间 timer 不触发，累减式会丢失睡眠时长导致剩余时间偏大。必须始终用"deadline − 当前时钟"计算。

> **实现期易错点（2）**：**不能**用 `SuspendingClock.now.duration(to: .now)` 求"距参考点的秒数"——那量到的是两次求值之间的间隔（纳秒级），不是距参考点的时长。正确做法是持有一个**固定的参考 instant**（进程级共享，保证所有实例同源），用差值计算经过的时间。实现上用 `ProcessInfo.systemUptime` 作为量级锚点（与 `CLOCK_UPTIME_RAW` 同源），使返回值的绝对量级是"开机以来的秒数"。
>
> **实测依据**（本机 macOS 27.2 / Swift 6.4.2）：用反射读出两个时钟的内部值并与 C 时钟对齐——
> `SuspendingClock` ≈ `CLOCK_UPTIME_RAW`（151654.904 vs 151654.907，**不含睡眠**），
> `ContinuousClock` ≈ `CLOCK_MONOTONIC_RAW`（323109.041 vs 323109.043，**含睡眠**），
> 两者相差 171454 s ≈ 47.6 h，正是本机累计睡眠时长。

#### `KeepAwakeController` — 状态机

```swift
public enum KeepAwakeState: Equatable {
    case inactive
    case active(remaining: TimeInterval)   // 剩余秒数；>0 表示有限时长
    case indefinite                        // 一直保持
}

public final class KeepAwakeController {
    public private(set) var state: KeepAwakeState
    public func activate(duration: TimeInterval?)   // nil = 一直保持
    public func deactivate()
    public func updateAssertionKind(_ kind: AssertionKind)  // 保持期间切换断言类型
    public var onStateChange: ((KeepAwakeState) -> Void)?
}
```

> 状态里存**剩余秒数**而非 `Date` 截止时刻：`Date` 是挂钟，会被用户改动，导致状态值与真实剩余时间脱节。剩余秒数由 `CountdownTimer`（单调时钟）提供。

职责：

- 组合 `PowerAssertion` + `CountdownTimer`
- `activate`：若已 active 则先 deactivate（幂等重入）；创建断言 → 启动倒计时
- 倒计时 `onFinish` → 自动 `deactivate()`（释放断言）
- `deactivate`：取消计时器 + 释放断言（两者都要，缺一会留下"幽灵断言"）
- **状态变更一律经由单一入口**，确保 UI 与断言始终一致
- `activate(duration:)` 传入 ≤ 0 时**不进入 active 状态**，直接释放刚创建的断言并保持 `inactive`——否则会出现"状态显示在保持唤醒、实际却没有断言"的矛盾态
- `updateAssertionKind(_:)`：保持期间切换断言类型（"允许显示器睡眠"开关），**先申请新断言、成功后再释放旧断言**，任何时刻都至少持有一个有效断言，且不打断倒计时；申请失败则保留旧断言并上报错误

#### `Settings` — 持久化

```swift
public struct Settings {
    public var lastDuration: TimeInterval   // 上次选择的时长
    public var keepDisplayAwake: Bool        // 是否同时阻止显示器睡眠
}
```

- 存于 `UserDefaults`，domain 用 `com.louisyang.KeepAwake`
- 本期 `keepDisplayAwake` 直接决定 `AssertionKind`

#### `MenuItem` — 菜单项模型

```swift
public struct MenuItem: Equatable {
    public enum Kind: Equatable {
        case action(id: String, title: String)
        case toggle(id: String, title: String, isOn: Bool)
        case info(title: String)        // 只读状态行
        case separator
    }
    public var kind: Kind
    public var isEnabled: Bool
}
```

纯数据模型，让菜单构建逻辑可在 `KeepAwakeKit` 中测试，无需 AppKit。

### 3.3 AppKit 外壳

#### `main.swift`

```swift
let app = NSApplication.shared
app.setActivationPolicy(.accessory)      // 无 Dock 图标
// 构建 controller + MenuBarController
app.run()
```

**注意**：SwiftPM 可执行文件无 `Info.plist`，故 `LSUIElement` 不生效，必须**显式**调用 `setActivationPolicy(.accessory)`。已实测有效。

#### `MenuBarController`

- `NSStatusBar.system.statusItem(withLength: .variableLength)`
- 图标用 SF Symbols：`cup.and.saucer`（空闲）/ `cup.and.saucer.fill`（激活）
- 点击弹出 `NSMenu`，菜单项由 `KeepAwakeKit` 的 `MenuItem` 列表构建
- 菜单结构：

```
Keep this Mac awake          [info]  ← 激活时显示剩余时间
─────────────────────────────
Deactivate                   [action] ← 仅激活时出现
─────────────────────────────
Keep awake for 10 minutes    [action]
Keep awake for 30 minutes    [action]
Keep awake for 1 hour        [action]
Keep awake for 2 hours       [action]
Keep awake for 4 hours       [action]
Keep awake for 12 hours      [action]
Keep awake indefinitely      [action]
─────────────────────────────
Allow display to sleep        [toggle]
─────────────────────────────
Quit KeepAwake               [action]
```

**菜单只构建一次，之后就地更新**：

- 菜单的**结构**只依赖两件事——是否激活、"允许显示器睡眠"开关状态；只有顶部那行标题每秒变化
- 因此每 tick 只**就地更新顶部 `NSMenuItem` 的标题**，结构变化（激活↔取消激活、切换开关）时才重建菜单
- **不能每 tick 整体替换 `statusItem.menu`**：实测中这会让**已经打开的菜单冻结在打开瞬间的倒计时上**（AppKit 不会把新菜单换进正在追踪的菜单）。修复后实测：菜单保持打开 6 秒，标题从 "9m 54s" 走到 "9m 51s"

> **实测依据**：`NSStatusItem` 菜单追踪期间**主队列的 `DispatchSourceTimer` 照常触发**（探针实测：菜单打开期间 8 tick/6s、关闭后 4 tick/3s，速率一致），所以倒计时与断言释放都不受菜单打开影响——冻结的只是显示。

#### `AppDelegate` — 退出前显式释放

- `NSApplication.delegate` 是弱引用，必须显式持有委托对象，否则 `applicationWillTerminate` 不会执行
- `applicationWillTerminate` → `controller.deactivate()`
- 进程退出时内核也会回收本进程的断言（已实测），但**显式释放**让"退出路径不留幽灵断言"成为应用自己的保证，而不是依赖内核兜底

---

## 4. 数据流

```
用户点击菜单项
    ↓
MenuBarController → KeepAwakeController.activate(duration)
    ↓
    ├─→ PowerAssertion.create(kind:name:)   → 持有 IOPMAssertionID
    └─→ CountdownTimer.start(duration:)     → deadline = SuspendingClock.now + duration
    ↓
每秒 tick → remaining = deadline − SuspendingClock.now → onStateChange → 更新菜单与图标
    ↓
remaining ≤ 0 → onFinish → deactivate() → PowerAssertion.release()
```

**睡眠事件**：
```
系统睡眠 → SuspendingClock 停走 → remaining 自动保持不变（无需任何代码干预）
系统唤醒 → 下次 tick 立即反映真实剩余时间
           （另监听 NSWorkspace.didWakeNotification，仅用于立刻刷新一次 UI）
```

---

## 5. 错误处理

| 场景 | 行为 |
|---|---|
| `IOPMAssertionCreateWithName` 返回非 0 | 抛 `PowerAssertionError.failed(IOReturn)`；`activate` 不改变状态；UI 显示"无法阻止睡眠"提示 |
| 释放断言失败 | 记录到 stderr（`os_log`），不崩溃 |
| 应用退出时仍有活跃断言 | `applicationWillTerminate` 中 `deactivate()`，确保断言被释放 |
| 系统睡眠中被 deactivate | 顺序：先取消 timer 再释放断言，避免 tick 回调访问已释放状态 |

**关键不变量**：`PowerAssertion.release()` 与 `CountdownTimer.cancel()` 必须成对发生。任何一条路径退出都不得留下活跃断言——否则用户的 Mac 会被永久保持唤醒。

---

## 6. 测试策略

采用 `swift-testing`（已在 SwiftPM 中验证可用）。

### 6.1 单元测试（`KeepAwakeKitTests`，无 GUI）

- `PowerAssertionTests`：创建断言成功 → `pmset -g assertions` 中出现本进程持有的断言行 → 释放后该行消失
  - 通过 `Process` 调用 `/usr/bin/pmset` 断言，**真实验证**而非 mock
  - 同时验证 `release()` 二次调用安全（幂等）
- `CountdownTests`：注入可控时钟，验证 deadline 语义、归零触发 `onFinish`、重复 `start` 幂等、cancel 后不再回调
  - 时钟以协议注入，使测试不依赖真实等待
- `KeepAwakeControllerTests`：activate → active；deactivate → inactive；倒计时归零自动 deactivate；重复 activate 不产生第二个断言
- `SettingsTests`：读写往返、默认值

### 6.2 手工验收（脚本化）

`Scripts/verify.sh` 依次执行并断言：

1. `swift build` 成功
2. `swift test` 全绿
3. 启动 `keepawake --activate-for 30`（仅调试用 CLI 开关，不进 UI）→ `pmset -g assertions` 中出现本进程 PID 持有的 `KeepAwake is keeping your Mac awake` 断言行
4. 停止应用 → 该断言行消失（验证无幽灵断言）

> 第 3、4 步依赖运行时验证。`--activate-for <秒>` 是仅供自动化使用的调试开关，正常启动时不带参数即进入菜单栏模式。

---

## 7. 打包

`Scripts/make-app.sh`：

1. `swift build -c release`
2. 创建 `KeepAwake.app/Contents/{MacOS,Resources}`
3. 复制二进制 → `Contents/MacOS/KeepAwake`
4. 复制图标 → `Contents/Resources/KeepAwake.icns`
5. 写入 `Contents/Info.plist`：

```xml
CFBundleIdentifier      com.louisyang.KeepAwake
CFBundleName            KeepAwake
CFBundleExecutable      KeepAwake
CFBundleIconFile        KeepAwake       ← 指向 Contents/Resources/KeepAwake.icns
CFBundlePackageType     APPL
LSUIElement             true          ← 关键：无 Dock 图标
LSMinimumSystemVersion  13.0
NSHighResolutionCapable true
```

6. `codesign --force --deep --sign - KeepAwake.app`（ad-hoc 签名）

**为什么仍需 `.app`**：纯 SwiftPM 可执行文件没有 bundle identifier，无法被 `open` 定位、无法加入登录项、在 Finder 中无图标。`.app` 包装不引入 Xcode 工程，只是一个打包脚本。

### 7.1 图标生成

`Scripts/make-iconset.py` 由 `Resources/icon-source.png` 生成图标：

- 源图已是「橙色 `#F39700` + 透明背景」的 RGBA，**无需抠图**
- 先按 alpha 通道裁到内容边界，再居中放进正方形画布，内容占画布 88%（留出 macOS 习惯的呼吸位）
- 产出 macOS iconset 标准十件套（16/32/64/128/256/512/1024），再由系统自带 `iconutil` 打包成 `.icns`
- `.iconset/` 是中间产物，不入库；入库的是 `Resources/icon-source.png`（可再编辑的源图）、`Resources/KeepAwake.icns` 与生成脚本

改 logo 时：替换 `Resources/icon-source.png` → 跑 `python3 Scripts/make-iconset.py` → 跑 `bash Scripts/make-app.sh`。

---

## 8. 平台与兼容性

- 部署目标：**macOS 13.0+**
  - 依据：`NSWorkspace.willSleepNotification` / `didWakeNotification` 自 10.6 即可用；`NSStatusItem` SF Symbols 图标自 11.0 起可用（11.0 之前需自绘资源）
  - `IOKit.pwr_mgt` 断言 API 自 10.6 可用
- 构建环境已验证：Swift 6.4.2 / Xcode 27.2 / macOS SDK 27.2
- 架构：arm64 + x86_64（SwiftPM 默认构建本机架构；发布时用 `-Xswiftc -target` 产出 universal binary，作为可选后续步骤）

---

## 9. 验收标准

实现完成须同时满足：

1. `swift build` 无错误无警告
2. `swift test` 全绿，且 `PowerAssertionTests` 真实验证 `pmset` 中的断言出现与消失
3. `Scripts/verify.sh` 全部通过
4. 手动验证：菜单栏图标显示、点击弹出菜单、选择时长后 `pmset -g assertions` 出现 `KeepAwake is keeping your Mac awake`、退出应用后断言消失
5. 睡眠/唤醒验证：设置长时长 → 让 Mac 睡眠 → 唤醒 → 剩余时间正确（体现暂停语义）

**本轮实测结果（2026-11-07）**：

| # | 验收项 | 结果 | 证据 |
|---|---|---|---|
| 1 | 构建无错误无警告 | ✅ | `swift build` → `Build complete!` |
| 2 | 单元测试全绿 | ✅ | 46 tests / 7 suites passed；含真实 `pmset` 断言出现与消失 |
| 3 | `verify.sh` 全过 | ✅ | 通过 8 / 失败 0 |
| 4 | GUI 实测 | ✅ | 见下 |
| 5 | 睡眠/唤醒实测 | ⚠️ **本轮未执行** | 见下 |
| 6 | 应用图标 | ✅ | Finder 实测显示橙色戴帽豆子；`verify.sh` 校验 icns 存在、`CFBundleIconFile` 指向、尺寸 1024×1024 |

第 4 项的 GUI 实测（全部由自动化驱动，非人工点击）：

- 菜单栏图标渲染：启动前后截图像素差分 → 新增图标位于 x≈2014–2048（2× 像素），即 1007–1024 pt
- 菜单内容与规格一致（截图核对：状态行 + 7 个预设 + 显示开关 + 退出）
- 选择预设 → `pmset -g assertions` 出现 `pid <pid>(KeepAwake): ... PreventUserIdleDisplaySleep named: "KeepAwake is keeping your Mac awake"`
- 倒计时实时刷新：菜单保持打开 6 秒，标题 "9m 54s" → "9m 51s"
- 切换"允许显示器睡眠" → 断言类型**立即**变为 `PreventUserIdleSystemSleep`（断言 ID 同步变化）
- `Deactivate` → 断言消失
- `Quit` → 进程退出且断言消失（**无幽灵断言**）

第 5 项未执行的说明：验证"睡眠时暂停"需要真正让用户机器休眠。此前一次 `pmset sleepnow` 实验曾导致用户机器休眠约 300 秒并使后台任务超时，**本轮不再主动触发**。替代证据：

- **时钟语义实测**：反射读出 `SuspendingClock` 内部值 ≈ `CLOCK_UPTIME_RAW`（不含睡眠）、`ContinuousClock` ≈ `CLOCK_MONOTONIC_RAW`（含睡眠），两者差 171454 s ≈ 47.6 h = 本机累计睡眠时长
- **单元测试**：注入可控时钟验证"时钟停走时剩余时间自动保持不变"
- **实现层面**：剩余时间恒为 `deadline − SuspendingClock.now`，睡眠期间该差值自动不变，无需任何补偿逻辑

---

## 10. 已知风险

| 风险 | 影响 | 缓解 |
|---|---|---|
| **误用 `ContinuousClock`**（名字像"连续"，实则含睡眠时间） | 睡眠 1 小时后倒计时少 1 小时，与设计意图相反 | 已在 §2 记录 Apple 文档原文；代码注释写明；单元测试断言时钟语义 |
| 用"每 tick 减 1 秒"的累减式倒计时 | 睡眠期间 timer 不触发，剩余时间偏大 | 强制用"deadline − 当前时钟"；代码注释警示；睡眠/唤醒手工验收 |
| 断言泄漏导致 Mac 永不睡眠 | 严重（用户机器被"卡住"） | 所有退出路径成对释放；`verify.sh` 断言"退出后断言消失" |
| 非 bundle 运行时 Dock 图标闪现 | 视觉瑕疵 | `setActivationPolicy(.accessory)` 在创建状态栏项**之前**调用 |
| `pmset` 权限或输出格式变化导致测试脆弱 | 测试误报 | 测试断言"包含本进程 PID 的行"而非整行精确匹配 |
| `PowerAssertion` 用 struct 导致值拷贝后重复释放 | 内核断言计数错乱 | 已定为 `final class`，`id` 置空实现幂等 |
| 每 tick 整体替换 `statusItem.menu` | **已打开的菜单冻结在打开瞬间的倒计时上**（实测） | 菜单只构建一次，tick 只就地更新标题；已复测修复 |
| 释放断言失败后丢弃 `id` | 内核侧断言无人能释放 → 幽灵断言 | 失败时保留 `id`，`deinit` 再试一次 |
| `activate(duration: 0)` 先建断言再启动倒计时 | 状态显示 active、实际无断言的矛盾态 | ≤ 0 时直接释放断言并保持 `inactive` |
| "允许显示器睡眠"开关只影响下一次激活 | 菜单勾选状态与实际断言类型不一致 | 保持期间切换即调用 `updateAssertionKind` 换掉当前断言 |

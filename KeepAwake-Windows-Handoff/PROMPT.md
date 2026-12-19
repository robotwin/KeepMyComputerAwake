# PROMPT — 开发 KeepAwake 的 Windows 原生版本

> **这份文档是给 Windows 端 AI 编码代理（MiniMax Code）的执行规格。**
> 它假定代理**没有任何上游上下文**，因此这里写全了所有必要的决策、契约、
> 文案与陷阱。逐条照做，不要自行扩大范围，也不要替换掉已经定好的技术选型。

---

## 0. 执行指令（先读这一段）

你要在一台 **Windows 11** 机器上，从零实现 `KeepAwake` —— 一个托盘常驻的防休眠工具。

这个工具的 macOS 版本已经完整实现并通过验收（74 个单元测试 + 36 项端到端门禁全绿）。
本包提供：

| 目录 | 内容 | 用途 |
|---|---|---|
| `PROMPT.md` | 本文件 | **主规格。逐条实现。** |
| `assets/` | 图标源图与 `.ico` | 直接用到项目里 |
| `assets/help/` | 4 份 Windows 版帮助 HTML | 直接复制进项目 |
| `reference-swift/` | macOS 版 1.1.0 全部 Swift 源码 + 测试 | **行为规格的唯一事实来源**。拿不准某个行为时读它 |
| `windows-core-draft/` | 一份**从未在 Windows 上编译过**的 C# 核心层草稿 | 可读可参考，**但必须以本规格为准**；它缺少本地化/帮助/协议，且未经验证 |
| `docs/` | macOS 版的完整设计规格与实施计划 | 背景资料 |

**执行顺序建议**：

1. 通读本文件 §1–§11；
2. 读 `reference-swift/Sources/KeepAwakeKit/` 四个核心文件（`PowerAssertion` / `MonotonicClock` / `Countdown` / `KeepAwakeController`）与 `MenuBuilder.swift`，把行为对齐；
3. 按 §4 建工程骨架，按 §5 逐个实现文件；
4. 按 §11 跑门禁；
5. 按 §13 的清单如实汇报：**哪些跑了、哪些没跑、哪些没验证**。

**不要做的事**：不要引入第三方 NuGet 包（§2 硬约束）；不要用 WinRT `PowerRequest`（§3 有原因）；不要加本规格没写的功能（URL scheme、开机自启、设置窗口、崩溃上报、电池策略、进度环动画——全部是非目标）。

---

## 1. 目标与非目标

### 1.1 目标

托盘常驻的防休眠应用 `KeepAwake`，与 macOS 版**行为完全一致**：

- 托盘图标 + 右键菜单
- 预设时长：10 分钟 / 30 分钟 / 1 小时 / 2 小时 / 4 小时 / 12 小时 / 一直
- 倒计时显示（**系统睡眠期间暂停**，唤醒后剩余时间依然准确）
- 「允许显示器睡眠」开关：只阻止系统睡眠，屏幕仍可正常关闭
- 四语言界面：English / 日本語 / 简体中文 / 繁體中文，菜单内即时切换
- 应用内帮助窗口（4 份本地化 HTML，随语言变化，离线可用）
- 首次启动需显式同意 MIT 许可协议；协议版本升级后需重新征求同意

### 1.2 非目标（明确不做）

- ❌ WinRT `Windows.System.Power.PowerRequest`
- ❌ URL scheme / 快捷指令 / CLI 通道 / 开机自启 / 电池策略 / 崩溃上报 / 设置窗口 / 进度环动画
- ❌ 第三方 NuGet 依赖（连 WebView2 都不用，理由见 §3.4）
- ❌ 修改系统电源计划（只做"保持唤醒"的电源请求，不动 `powercfg /change` 之类）

---

## 2. 技术栈与硬性约束

### 2.1 硬约束（违反即返工）

| 项 | 值 | 说明 |
|---|---|---|
| 框架 | **.NET Framework 4.8**（`net48`） | Win10 1903+ / Win11 自带运行时，用户无需装任何东西 |
| 架构 | **x64**（`x64`，非 AnyCPU） | 用户明确要求 64 位 |
| UI 框架 | **Windows Forms**（`System.Windows.Forms`） | 托盘用 `NotifyIcon`，不用 WPF（托盘 + WPF 更啰嗦） |
| 依赖 | **零第三方 NuGet** | 只用 .NET Framework 自带程序集 |
| 语言版本 | `LangVersion` 设为 **7.3** | net48 的安全上限。C# 8+ 的 `using` 声明 / 可空引用类型 / 范围索引在 net48 上要么不支持要么需要 polyfill，**不要用** |
| 入口 | `WinExe` | 无控制台窗口 |
| DPI | Per-Monitor V2 | `app.manifest` 声明，见 §4.4 |
| 单实例 | `Mutex` | 见 §10.3 |

### 2.2 工程结构（SDK-style csproj）

用 **SDK-style** `.csproj`（不是传统 .NET Framework csproj），这样命令行 `dotnet build` 就能编，CI 也好跑：

```xml
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>WinExe</OutputType>
    <TargetFramework>net48</TargetFramework>
    <PlatformTarget>x64</PlatformTarget>
    <LangVersion>7.3</LangVersion>
    <RootNamespace>KeepAwake.App</RootNamespace>
    <AssemblyName>KeepAwake</AssemblyName>
    <Nullable>disable</Nullable>
    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
    <ApplicationManifest>app.manifest</ApplicationManifest>
    <ApplicationIcon>Resources\KeepAwake.ico</ApplicationIcon>
    <AutoGenerateBindingRedirects>true</AutoGenerateBindingRedirects>
  </PropertyGroup>
  <ItemGroup>
    <Reference Include="System.Windows.Forms" />
    <Reference Include="System.Drawing" />
    <Reference Include="System.Xml" />
  </ItemGroup>
  <ItemGroup>
    <None Update="Resources\**\*">
      <CopyToOutputDirectory>PreserveNewest</CopyToOutputDirectory>
    </None>
    <EmbeddedResource Update="Resources\Help\**\*.html" />
  </ItemGroup>
</Project>
```

> `TreatWarningsAsErrors=true` 是有意的：macOS 版全程零警告，Windows 版也应如此。

### 2.3 建议的三工程结构

```
KeepAwake/
├── KeepAwake.Core/          纯逻辑，不引用 System.Windows.Forms
│   ├── KeepAwake.Core.csproj      net48;net8.0（多目标，见 §2.4）
│   ├── AssertionKind.cs
│   ├── Win32PowerAssertion.cs
│   ├── MonotonicClock.cs
│   ├── Countdown.cs
│   ├── KeepAwakeController.cs
│   ├── Settings.cs
│   ├── AppLanguage.cs
│   ├── Localization.cs
│   ├── License.cs
│   └── MenuBuilder.cs
├── KeepAwake.App/            WinForms 外壳
│   ├── KeepAwake.App.csproj
│   ├── Program.cs
│   ├── TrayAppContext.cs
│   ├── WinFormsDispatcher.cs
│   ├── LicenseWindow.cs
│   ├── HelpWindow.cs
│   ├── app.manifest
│   └── Resources/
│       ├── KeepAwake.ico
│       ├── tray-idle.ico
│       ├── tray-active.ico
│       └── Help/{en,ja,zh-Hans,zh-Hant}.html
└── KeepAwake.Core.Tests/     xunit，net8.0，只测 Core
```

**依赖方向单向**：`KeepAwake.App` → `KeepAwake.Core`。`KeepAwake.Core` **不得**引用 `System.Windows.Forms`。

### 2.4 Core 多目标 `net48;net8.0`

Core 层同时编 `net48` 和 `net8.0`：

- `net48` → 进 Windows 版 exe；
- `net8.0` → **只用于跑单元测试**。这是关键工程决策：同一份源码，在任何装了 .NET 8 SDK 的机器（包括 CI、包括你的开发机）都能真跑测试验证逻辑，而不是"在 Windows 上编译通过就算数"。

```xml
<TargetFrameworks>net48;net8.0</TargetFrameworks>
<LangVersion>7.3</LangVersion>
```

> ⚠️ `LangVersion 7.3` 对 `net8.0` 目标也生效（即 `net8.0` 也用 C# 7.3 语法）。这是刻意的：**一份源码两处编译，语法必须能在 net48 下站得住**。别在 Core 里用 C# 8+ 语法。

---

## 3. API 映射表（macOS → Windows）

这是整个项目最容易搞错的部分。**逐行对照实现。**

### 3.1 电源断言

| macOS（IOKit） | Windows（Win32） |
|---|---|
| `IOPMAssertionCreateWithName(.preventUserIdleSystemSleep, …)` | `SetThreadExecutionState(ES_CONTINUOUS \| ES_SYSTEM_REQUIRED)` |
| `IOPMAssertionCreateWithName(.preventUserIdleDisplaySleep, …)` | `SetThreadExecutionState(ES_CONTINUOUS \| ES_SYSTEM_REQUIRED \| ES_DISPLAY_REQUIRED)` |
| `IOPMAssertionRelease(id)` | `SetThreadExecutionState(ES_CONTINUOUS)` |

常量：

```csharp
private const uint ES_CONTINUOUS       = 0x80000000;
private const uint ES_SYSTEM_REQUIRED  = 0x00000001;
private const uint ES_DISPLAY_REQUIRED = 0x00000002;
```

**为什么不用 WinRT `PowerRequest`**：

- `Windows.System.Power.PowerRequest` 需要 `Microsoft.Windows.SDK.Contracts` + WinRT 打包（MSIX/打包 MSIX 的 .NET 4.8 app），对"绿色单 exe + 文件夹"的分发形态是重资产；
- 更关键：WinRT 投影在 .NET Framework 4.8 上的部署行为**无法在开发机上充分验证**，一旦有问题用户机器上才炸；
- `SetThreadExecutionState` 是纯 P/Invoke，**零依赖、行为明确、微软文档写得很清楚**。

代价（必须知道，不要试图绕过）：

- `SetThreadExecutionState` 是**线程级** API：设置与清除必须在**同一个线程**上完成，否则原线程的标志会残留；
- 系统统计"调用过 `SetThreadExecutionState` 的线程数"，**线程全部结束且无用户输入**时才允许睡眠 → 因此必须由一个**专用后台线程**持有；
- 它**无法阻止用户主动睡眠**（睡眠、待机、合盖仍然会发生）——这与 macOS 版 `IOPMAssertion` 的语义一致；
- **Modern Standby**（可睡眠的笔记本）在电池供电时，Windows 可能在显示器熄灭约 5 分钟后强制终止 SystemRequired 请求。对应 UI 就是「允许显示器睡眠」开关——把它关掉（保持显示器常亮）即可规避，帮助文档里要写明。

### 3.2 时钟（最关键的一条）

| macOS | Windows |
|---|---|
| `SuspendingClock`（睡眠时停走） | `QueryUnbiasedInterruptTime` |

微软文档原文：

> The unbiased interrupt-time count **does not include** time the system spends in sleep or hibernation.

**反例（绝对不能用）**：`Environment.TickCount64`、`Stopwatch`（QPC）、`DateTime.Now` —— 它们**都包含**睡眠时长。用它们算倒计时，睡眠 8 小时后会少掉 8 小时。

```csharp
[DllImport("kernel32.dll", SetLastError = true)]
[return: MarshalAs(UnmanagedType.Bool)]
private static extern bool QueryUnbiasedInterruptTime(out ulong unbiasedTime);
// 值是 100 纳秒计数：1 秒 = 10,000,000 个单位
```

`QueryUnbiasedInterruptTime` 需要 **Windows 8 / Server 2012 及以上**。目标平台是 Win10/11，没问题；但仍要在构造函数里做一次自检，失败就抛异常（不要静默降级到含睡眠的时钟）。

### 3.3 UI

| macOS | Windows |
|---|---|
| `NSStatusItem` + `NSMenu` | `NotifyIcon` + `ContextMenuStrip` |
| `NSAlert`（模态） | 自建 `Form`（或 `MessageBox` + 文本框） |
| `WKWebView` | `System.Windows.Forms.WebBrowser`（见 §3.4） |
| `UserDefaults`（suite） | `%LocalAppData%\KeepAwake\settings.xml`（XML）或 `Registry.CurrentUser` |
| `NSApplication.willTerminate` | `Application.ApplicationExit` / `AppDomain.ProcessExit` |

### 3.4 帮助窗口：用 `WebBrowser` 控件，不要 WebView2

**零依赖硬约束**下，帮助窗口用 `System.Windows.Forms.WebBrowser`（IE 内核，`net48` 自带）。

两个必须知道的坑：

1. **`WebBrowser` 加载本地文件路径可能失败**（IE 的 `file://` 安全限制会显示空白或"无法显示网页"）。
   ⇒ **不要用 `Navigate(new Uri(path))`**，改用：
   ```csharp
   webBrowser.DocumentText = File.ReadAllText(path);   // 或从嵌入资源读
   ```
   `DocumentText` 没有 `file://` 限制，最稳。
2. **IE 内核不支持现代 CSS**。不要用 CSS 变量、`color-scheme`、`prefers-color-scheme` 媒体查询、`flex`/`grid`。
   本包 `assets/help/` 里的 4 份 HTML **已经按 IE11 兼容写好**，直接用。

`WebBrowser` 控件在 .NET Framework 4.8 里是**过时但仍受支持**的组件，Win10/11 默认启用 IE 模式，因此可用。首次使用可能弹出"是否允许运行 ActiveX 控件"——在 Win11 上 IE 模式已被逐步淘汰，**必须在目标机实测**（见 §13）。

> **备选方案（仅当实测发现 `WebBrowser` 不可用时启用）**：
> 改成纯 WinForms 渲染帮助（`RichTextBox` + `Rtf`），把 4 份 HTML 的内容改写为 RTF 或纯文本常量。
> 这会让"帮助文件"退化，但零依赖与可靠性优先。
> **无论走哪条路，都必须在 §13 如实汇报实测结果。**

### 3.5 验证手段

| macOS | Windows |
|---|---|
| `pmset -g assertions` | `powercfg /requests` |
| `pmset sleepnow`（**不要主动做**，见 §13） | `rundll32.exe powrprof.dll,SetSuspendState 0,1,0`（**同样不要主动做**） |

`powercfg /requests` 是否列出 `SetThreadExecutionState` 的请求，**依 Windows 版本而异**——必须在目标机实测，并在帮助文档里如实写清（`assets/help/` 里的文案已提供行为验证的备选说明）。

---

## 4. 架构与文件清单

### 4.1 `KeepAwake.Core`（不引用 WinForms）

#### `AssertionKind.cs`

```csharp
namespace KeepAwake.Core
{
    public enum AssertionKind
    {
        PreventSystemSleep,   // ES_SYSTEM_REQUIRED
        PreventDisplaySleep   // ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
    }

    public interface IPowerAssertion : IDisposable
    {
        bool IsActive { get; }
        void UpdateKind(AssertionKind kind);
        void Release();
    }

    public sealed class PowerAssertionException : Exception
    {
        public PowerAssertionException(string message) : base(message) { }
    }
}
```

#### `Win32PowerAssertion.cs` —— 全项目最需要小心的文件

契约：

```csharp
public sealed class Win32PowerAssertion : IPowerAssertion
{
    public Win32PowerAssertion(AssertionKind kind);   // 构造即申请；失败抛 PowerAssertionException
    public bool IsActive { get; }
    public void UpdateKind(AssertionKind kind);        // 先设新标志、成功后再清旧标志
    public void Release();                             // 幂等
    public void Dispose();
}
```

**实现要点（照做）**：

1. **专用保活线程**：`new Thread(KeeperLoop) { IsBackground = true, Name = "KeepAwake Power Keeper" }`。
   所有 `SetThreadExecutionState` 调用**只在这一个线程上**发生。
   线程自然结束 → 系统随之回收电源请求 → **进程退出不留幽灵请求**。
2. **版本号配对**：`long _requestedVersion` / `long _appliedVersion`（用 `Interlocked`）。
   保活线程在**同一把锁内**读出「标志 + 版本号」，应用后写入 `_appliedVersion`。
   否则会出现"应用的是旧状态但记的是新版本"的错配。
3. **自检必须在保活线程上跑**：调用方线程（如 UI 线程）上的 `SetThreadExecutionState`
   只影响**那个线程**，在别的线程上自检会误报失败。
   自检做法：设标志 → 再调一次拿到**调用前**的状态 → 检查返回值的位 → 重新设回去。
4. **释放失败时保留状态**，让 `Dispose()` 能再试一次——macOS 版踩过这个坑
   （macOS 上丢 `id` 就再没人能释放内核断言了）。
5. `KeeperLoop` 里**绝不能让异常逃出线程**（未处理异常会终止整个进程）。用 `try/catch` 包住。

#### `MonotonicClock.cs`

```csharp
public interface IMonotonicClock
{
    double SecondsSinceReference();     // 单调递增，不受用户改系统时间影响
}

public interface IDispatcher
{
    void Post(Action action);           // 把回调投递回 UI 线程
}

public sealed class UnbiasedInterruptClock : IMonotonicClock
{
    public UnbiasedInterruptClock();    // 构造时自检 API 可用，失败抛 InvalidOperationException
    public double SecondsSinceReference();
}
```

`UnbiasedInterruptClock` 的读值失败时**保持上次值**（不推进时间），不要抛到定时器线程上。

#### `Countdown.cs` —— 语义要点

```csharp
public interface ICountdownTimer : IDisposable
{
    double Remaining { get; }
    void Start(double durationSeconds);
    void Cancel();
    void Refresh();
    event Action<double> OnTick;     // 每秒一次，参数为剩余秒数
    event Action OnFinish;            // 归零时一次
}
```

**核心不变量：剩余时间恒等于 `deadline − 当前时钟`，绝不是"每次 tick 减 1 秒"。**

原因：系统睡眠期间定时器不触发。累减式会丢失睡眠时长，导致唤醒后剩余时间偏大。
用 deadline 差值计算则天然正确——`QueryUnbiasedInterruptTime` 在睡眠期间本身也停走，两者恰好抵消。

线程模型（照 macOS 版）：
- 定时器回调在**线程池线程**上，只负责 `dispatcher.Post(Tick)`；
- 所有状态变更（读 deadline、算剩余、触发回调）都在 **UI 线程**上完成，因此**不需要锁**；
- 但 `Cancel()` 可能从别的线程来 → 用一把锁保护 deadline，并且**读 deadline 与算剩余必须在同一把锁内**，否则 `Cancel()` 夹在中间会让已取消的倒计时误触发 `OnFinish`。

#### `KeepAwakeController.cs`

```csharp
public enum KeepAwakeState { Inactive, Active, Indefinite }

public interface IPowerAssertionFactory
{
    IPowerAssertion Create(AssertionKind kind);
}

public sealed class KeepAwakeController : IDisposable
{
    public const string AssertionName = "KeepAwake is keeping your PC awake";
    public KeepAwakeState State { get; }
    public double Remaining { get; }      // Inactive=0, Indefinite=-1
    public event Action<KeepAwakeState> OnStateChange;
    public event Action<Exception> OnError;

    public void Activate(double? durationSeconds, AssertionKind kind);  // null = 一直保持
    public void Deactivate();
    public void UpdateAssertionKind(AssertionKind kind);
    public void Dispose();
}
```

行为规则：

- `Activate` 先 `Deactivate()`（**幂等重入**，不能出现两个电源请求或残留计时器）；
- 断言创建失败 → 状态保持 `Inactive`、触发 `OnError`、**不进入 active**；
- `duration <= 0` → 释放刚建的断言、保持 `Inactive`（**不能出现"显示在保持唤醒、实际没有请求"的矛盾态**）；
- `UpdateAssertionKind`：**先申请新断言、成功后再释放旧断言**，任何时刻至少持有一个有效请求，且**不打断倒计时**；失败则保留旧断言并上报错误；
- `Deactivate`：**先取消计时器，再释放断言**（顺序反了会让 tick 回调访问已释放状态）；
- 所有公开方法必须在**同一个线程（UI 线程）**上调用。

#### `Settings.cs`

```csharp
public sealed class Settings
{
    public double? LastDuration { get; set; }      // 秒；null = 上次选的是"一直保持"
    public bool KeepDisplayAwake { get; set; }      // 默认 true
    public AppLanguage? Language { get; set; }      // null = 跟随系统
    public AssertionKind AssertionKind { get; }
}

public sealed class SettingsStore
{
    public string DefaultPath { get; }   // %LocalAppData%\KeepAwake\settings.xml
    public SettingsStore(string path = null);
    public Settings Load();               // 文件不存在或损坏 → 返回默认值，不抛
    public void Save(Settings settings);
}
```

- 用 `XmlSerializer` 存 XML 文件（不要用注册表：便于备份查看，也不给注册表添乱）。
- `Load()` 遇到任何异常都退回默认值——设置损坏不是致命错误。
- `KeepDisplayAwake == false` ⇒ `PreventSystemSleep`（即「允许显示器睡眠」开关的语义）。

#### `AppLanguage.cs` / `Localization.cs` / `License.cs`

见 §6、§7。

#### `MenuBuilder.cs`

见 §5.4。

### 4.2 `KeepAwake.App`（WinForms 外壳）

#### `Program.cs`

```csharp
[STAThread]
static void Main()
{
    // 1. 单实例：Mutex
    // 2. Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false);
    // 3. 读设置 → 解析语言 → 协议检查（见 §10.1）
    // 4. Application.Run(new TrayAppContext(...));
}
```

#### `TrayAppContext.cs`

- 继承 `ApplicationContext`（不是 `Form`）——托盘应用**不需要**任何窗口根。
- `NotifyIcon` + `ContextMenuStrip`。
- 菜单**只构建一次**，之后**就地更新**顶部那行的标题（见 §10.2）。
- 语言切换 → **重建整个菜单**（结构不变，只是文案变），切换瞬间菜单本来就是关着的。

#### `WinFormsDispatcher.cs`

实现 `IDispatcher`：用一个隐藏的 `Control` 作为 UI 线程锚点，`BeginInvoke(action)`。

```csharp
internal sealed class WinFormsDispatcher : IDispatcher
{
    private readonly Control _anchor;   // 隐藏的 Form 或 UserControl
    public void Post(Action action) { _anchor.BeginInvoke(action); }
}
```

> 锚点控件必须在**创建它的那个线程**上 `BeginInvoke` 才安全。锚点用
> `new Control() { Visible = false }` 挂在一个 `Form` 上即可。

#### `LicenseWindow.cs` / `HelpWindow.cs`

见 §5.5、§5.6。

### 4.3 资源

```
Resources/
├── KeepAwake.ico      exe 图标（橙色原色，16/24/32/48/64/128/256）
├── tray-idle.ico      托盘·空闲（系统灰 #8E8E93，16/20/24/32/48/64/128/256）
├── tray-active.ico    托盘·激活（品牌橙，16/20/24/32/48/64/128/256）
└── Help/
    ├── en.html
    ├── ja.html
    ├── zh-Hans.html
    └── zh-Hant.html
```

本包 `assets/` 里已备好这 3 个 ico 与 4 份 HTML，直接复制。

⚠️ **ico 的每个条目都必须是正方形 N×N**（本包已保证），详见 §9.1 / §10.14。

### 4.4 `app.manifest`

```xml
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="1.1.0.0" name="KeepAwake.app" />
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="asInvoker" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <!-- Windows 10 / 11 -->
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" />
      <!-- Windows 8.1 -->
      <supportedOS Id="{1f676c76-80e1-4239-95bb-83d0f6d0da78}" />
    </application>
  </compatibility>
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2</dpiAwareness>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <longPathAware xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">true</longPathAware>
    </windowsSettings>
  </application>
</assembly>
```

`asInvoker` —— **不要申请管理员权限**。电源请求不需要提权。

---

## 5. 行为规格（逐条，与 macOS 版逐字对齐）

### 5.1 菜单结构（**固定 19 项**，非激活态）

```
保持此 Mac 唤醒              ← 英文：Keep this PC awake    [info，只读]
──────────────────────────
停止保持唤醒                  ← 仅激活态出现               [action]
──────────────────────────
保持唤醒 10 分钟                                            [action]
保持唤醒 30 分钟                                            [action]
保持唤醒 1 小时                                             [action]
保持唤醒 2 小时                                             [action]
保持唤醒 4 小时                                             [action]
保持唤醒 12 小时                                            [action]
保持唤醒 一直保持                                           [action]
──────────────────────────
允许显示器睡眠                                             [toggle]
──────────────────────────
语言 ▸                                                      [submenu]
   ✓ English
     日本語
     简体中文
     繁體中文
──────────────────────────
帮助                                                        [action]
──────────────────────────
软件许可协议                                                 [action]
──────────────────────────
退出 KeepAwake                                               [action]
```

> 激活态额外多出「停止保持唤醒」+ 一条分隔线 = **21 项**。
> **注意**：Windows 版文案里是 **"PC"**，不是 "Mac"。英文原文为 `Keep this PC awake`。

### 5.2 倒计时格式（**必须逐字一致**）

| 剩余 | 显示 |
|---|---|
| 45 秒 | `45s` |
| 65 秒 | `1m 05s` |
| 1 小时 | `1h 00m` |
| 1 小时 1 分 | `1h 01m` |
| 2 小时 3 分 | `2h 03m` |
| 0 / 负数 | `0s` |

顶层状态行：
- 未激活：`Keep this PC awake`（本地化）
- 激活中：`Keeping this PC awake — {剩余}`（本地化）
- 一直保持：`Keeping this PC awake`（本地化）

### 5.3 语言切换语义

- 子菜单项**始终显示母语名**（English / 日本語 / 简体中文 / 繁體中文），不随 UI 语言变化；
- 当前语言那一项**打勾**；
- 切换**只改文案**：不触碰电源请求、不重置倒计时、不重新申请断言；
- 切换**立即生效**：菜单在下一次打开时就是新语言；帮助窗口若开着则刷新内容；
- 选择持久化到 `Settings.Language`。

### 5.4 `MenuBuilder` 的职责边界

Core 层提供一个**纯数据**的菜单模型（不引用 WinForms），UI 层据此构建 `ContextMenuStrip`：

```csharp
public enum DurationPreset { Minutes10, Minutes30, Hours1, Hours2, Hours4, Hours12, Indefinitely }

public struct MenuItem
{
    public enum MenuKind { Action, Toggle, Checkable, SubMenu, Info, Separator }
    public MenuKind Kind { get; }
    public string Id { get; }        // 动作标识
    public string Title { get; }
    public bool IsOn { get; }        // Toggle/Checkable 用
    public bool IsEnabled { get; }
    public IReadOnlyList<MenuItem> Children { get; }   // SubMenu 用
}

public static class MenuBuilder
{
    public static IReadOnlyList<MenuItem> Items(KeepAwakeState state, Settings settings, AppLanguage language);
    public static string InfoTitle(KeepAwakeState state, AppLanguage language);
    public static bool ShowsDeactivate(KeepAwakeState state);
    public static bool DisplaySleepToggleIsOn(Settings settings);
    public static string Format(double remaining);
}
```

**动作 ID 必须跨语言稳定**（否则切语言后点击会失效）：

```csharp
public static class MenuActionID
{
    public const string Quit = "quit";
    public const string ToggleDisplaySleep = "toggleDisplaySleep";
    public const string Deactivate = "deactivate";
    public const string Help = "help";
    public const string License = "license";
    public static string Preset(DurationPreset p);      // "preset.10m" / "preset.1h" / "preset.indefinitely"
    public static string Language(AppLanguage l);        // "language.en" / "language.ja-Hans" ...
}
```

> `Preset` 的 ID 用**时长数值**（`stableIdentifier`）构造，**不要用本地化后的文案**。

### 5.5 协议窗口

- 首次启动（`acceptedLicenseVersion` 不存在或 ≠ 当前协议版本）→ 弹模态窗口；
- 窗口内容：标题 + **可滚动**的协议全文 + 按钮；
- 按钮（中文界面）：「同意并继续」/「不同意并退出」；
- 点「同意并继续」→ 写 `acceptedLicenseVersion` + 接受时间戳 → 继续；
- 点「不同意并退出」→ **直接退出进程**（此时还没申请任何电源请求，不会有残留）；
- 已接受后从菜单打开「软件许可协议」→ **只读**模式，只有「关闭」一个按钮。

实现建议（比 `MessageBox` 好）：自建一个 `Form`，`FormBorderStyle.FixedDialog`、
`StartPosition.CenterScreen`、`MaximizeBox=false`、`MinimizeBox=false`、
`ShowInTaskbar=false`，里面放一个 `TextBox`（`Multiline=true`、`ReadOnly=true`、
`ScrollBars=Vertical`、`Font=Consolas`）装协议全文，底部放两个 `Button`。

> **必须真的等用户点击**：不要用任何"默认同意"或"倒计时自动接受"的逻辑。
> macOS 版在实现期就踩过这个坑——`NSAlert.runModal()` 在应用未完成 launch 时
> 会**立刻返回默认按钮响应**，等于自动点了"同意"。Windows 端要验证
> `ShowDialog()` 确实阻塞到用户点击。

### 5.6 帮助窗口

- 菜单「帮助」→ 打开/激活帮助窗口；
- 窗口标题随语言变化（英文 `KeepAwake Help` / 日文 `KeepAwake ヘルプ` / 简中 `KeepAwake 帮助` / 繁中 `KeepAwake 說明`）；
- 内容 = `Resources/Help/<语言>.html`，用 `WebBrowser.DocumentText` 加载；
- 切换语言时若帮助窗口开着 → 刷新内容；
- **找不到帮助文件时回退到内置兜底页**（不要崩溃、不要显示空白）。

---

## 6. 四语言字符串表（**完整，直接抄**）

⚠️ Windows 版措辞用 **"PC"**（macOS 版用 "Mac"）。

### 6.1 文案键（共 26 个）

```csharp
public enum StringKey
{
    StatusIdle, StatusActive, StatusIndefinite,
    Deactivate, KeepAwakeFor,
    Duration10Minutes, Duration30Minutes, Duration1Hour,
    Duration2Hours, Duration4Hours, Duration12Hours, DurationIndefinitely,
    AllowDisplayToSleep,
    Language, Help, LicenseAgreement, Quit,
    ErrorTitle, ErrorOK,
    LicenseWindowTitle, LicenseAgree, LicenseDisagree, LicenseClose,
    HelpWindowTitle,
    HelpMissingTitle, HelpMissingBody
}
```

### 6.2 完整文案表

| Key | English | 日本語 | 简体中文 | 繁體中文 |
|---|---|---|---|---|
| StatusIdle | Keep this PC awake | この PC のスリープを抑止 | 保持此 PC 唤醒 | 保持此 PC 喚醒 |
| StatusActive | Keeping this PC awake — {0} | この PC のスリープを抑止中 — {0} | 正在保持此 PC 唤醒 — {0} | 正在保持此 PC 喚醒 — {0} |
| StatusIndefinite | Keeping this PC awake | この PC のスリープを抑止中 | 正在保持此 PC 唤醒 | 正在保持此 PC 喚醒 |
| Deactivate | Deactivate | 解除 | 停止保持唤醒 | 停止保持喚醒 |
| KeepAwakeFor | Keep awake for {0} | {0}だけスリープを抑止 | 保持唤醒 {0} | 保持喚醒 {0} |
| Duration10Minutes | 10 minutes | 10 分 | 10 分钟 | 10 分鐘 |
| Duration30Minutes | 30 minutes | 30 分 | 30 分钟 | 30 分鐘 |
| Duration1Hour | 1 hour | 1 時間 | 1 小时 | 1 小時 |
| Duration2Hours | 2 hours | 2 時間 | 2 小时 | 2 小時 |
| Duration4Hours | 4 hours | 4 時間 | 4 小时 | 4 小時 |
| Duration12Hours | 12 hours | 12 時間 | 12 小时 | 12 小時 |
| DurationIndefinitely | Indefinitely | 無期限 | 一直保持 | 一直保持 |
| AllowDisplayToSleep | Allow display to sleep | ディスプレイのスリープを許可 | 允许显示器睡眠 | 允許顯示器睡眠 |
| Language | Language | 言語 | 语言 | 語言 |
| Help | Help | ヘルプ | 帮助 | 說明 |
| LicenseAgreement | License Agreement | ライセンス契約 | 软件许可协议 | 軟體授權條款 |
| Quit | Quit KeepAwake | KeepAwake を終了 | 退出 KeepAwake | 結束 KeepAwake |
| ErrorTitle | Unable to keep this PC awake | PC のスリープを抑止できません | 无法保持此 PC 唤醒 | 無法保持此 PC 喚醒 |
| ErrorOK | OK | OK | 好 | 好 |
| LicenseWindowTitle | KeepAwake License Agreement | KeepAwake ライセンス契約 | KeepAwake 软件许可协议 | KeepAwake 軟體授權條款 |
| LicenseAgree | Agree and Continue | 同意して続行 | 同意并继续 | 同意並繼續 |
| LicenseDisagree | Disagree and Quit | 同意せず終了 | 不同意并退出 | 不同意並結束 |
| LicenseClose | Close | 閉じる | 关闭 | 關閉 |
| HelpWindowTitle | KeepAwake Help | KeepAwake ヘルプ | KeepAwake 帮助 | KeepAwake 說明 |
| HelpMissingTitle | Help file not found | ヘルプファイルが見つかりません | 未找到帮助文件 | 找不到說明檔案 |
| HelpMissingBody | The bundled help file could not be loaded. Reinstall KeepAwake to restore it. | 同梱のヘルプファイルを読み込めませんでした。再インストールして復元してください。 | 无法加载随附的帮助文件。请重新安装 KeepAwake 以恢复它。 | 無法載入隨附的說明檔案。請重新安裝 KeepAwake 以還原它。 |

> **占位符**：用 `{0}`、`{1}` 这样的**自定义占位符**，并**自己实现替换**。
> **不要用 `string.Format`**——它受当前 culture 影响（数字格式、千分位），
> 而且参数个数不匹配会抛 `FormatException`。

### 6.3 必须成立的约束（要有单元测试守着）

1. **四种语言都覆盖全部 26 个键**，无缺失；
2. **同一键在各语言中的占位符序号集合一致**（否则切语言会丢参数或多参数）；
3. 当前语言缺某个键时 → **回退英语**；再缺 → 返回键名原文并记日志，**绝不崩溃**；
4. 参数不足时残留的占位符被清空；参数多余时被忽略。

### 6.4 语言解析

```csharp
public static AppLanguage Resolve(IReadOnlyList<string> preferredLanguages, AppLanguage? stored)
```

优先级：**已存设置 > 系统偏好 > 英语兜底**。

系统偏好匹配规则：

| 系统语言标签 | 映射到 |
|---|---|
| `zh-Hans*` / `zh-CN` / `zh-SG` | `SimplifiedChinese` |
| `zh-Hant*` / `zh-TW` / `zh-HK` / `zh-MO` | `TraditionalChinese` |
| `ja*` | `Japanese` |
| `en*` | `English` |
| 其他 / 空 | `English` |

母语名（**恒定，不随 UI 语言变化**）：`English` / `日本語` / `简体中文` / `繁體中文`。

---

## 7. MIT 许可协议四语言全文（**完整，直接抄**）

**协议版本独立于应用版本**：用 `"1"`。协议文本变更时递增，递增后所有用户会被重新征求同意。

**署名**：`Copyright (c) 2026 Louis Yang`。

### 7.1 English（规范原文）

```
MIT License

Copyright (c) 2026 Louis Yang

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### 7.2 日本語

```
MIT ライセンス

Copyright (c) 2026 Louis Yang

本ソフトウェアおよび関連する文書ファイル（以下「ソフトウェア」という）のコピーを
取得した者は、本ソフトウェアを制限なく使用、コピー、変更、統合、公開、配布、
サブレライセンスすること、および本ソフトウェアを頒布する者に上記の版権を許す
ことができます。

上記の著作権表示およびこの許可表示は、本ソフトウェアのすべてのコピーまたは
実質的な部分に含めるものとします。

本ソフトウェアは「現状のまま」で提供されます。明示的または黙示的な保証
（商品性、特定目的への適合性その他の保証を含む）は、作者および著作権保持者
によって一切提供されません。作者および著作権保持者は、本ソフトウェアの使用
またはそれ以外の使用に起因して生じた損害について、一切責任を負わないもの
とします。

（本翻訳は公式ではなく、英語版が正となります。）
```

### 7.3 简体中文

```
MIT 许可证

Copyright (c) 2026 Louis Yang

本软件特此免费授予许可获得本软件及其相关文档副本（“本软件”）的任何个人，
允许其不受限制地处理本软件，包括但不限于使用、复制、修改、合并、发布、
分发、再许可和/或销售本软件的副本，并允许其向分发本软件的人提供上述权利，
但须遵守以下条件：

上述版权声明和本许可声明应包含在本软件的所有副本或实质性部分中。

本软件按“现状”提供，不带任何类型的明示或暗示保证，包括但不限于对适销性、
特定用途适用性和不侵权的保证。在任何情况下，作者或版权所有者均不对任何
索赔、损害赔偿或其他责任承担任何责任，无论该责任因本软件或其他原因引起，
也无论基于合同、侵权或其他行为。

（本译文非官方，以英文原文为准。）
```

### 7.4 繁體中文

```
MIT 授權條款

Copyright (c) 2026 Louis Yang

本軟體特此免費授權取得本軟體及其相關文件副本（「本軟體」）的任何個人，
允許其不受限制地處理本軟體，包括但不限於使用、複製、修改、合併、發佈、
分發、再授權及銷售本軟體的副本，並允許其向分發本軟體的人提供上述權利，
但須遵守以下條件：

上述版權宣告及本授權宣告應包含在本軟體的所有副本或實質性部分中。

本軟體按「現狀」提供，不帶任何形式的明示或默示保證，包括但不限於對適銷性、
特定用途適用性及不侵權的保證。在任何情況下，作者或版權所有者均不對任何
索償、損害賠償或其他責任承擔任何責任，無論該等責任因本軟體或其他原因引起，
亦無論基於合約、侵權或其他行為。

（本譯文非官方，以英文原文為準。）
```

### 7.5 接受状态存储

```csharp
public sealed class LicenseAcceptanceStore
{
    public static string LicenseVersion { get; }   // "1"
    public LicenseAcceptanceStore(string path = null);   // 默认 %LocalAppData%\KeepAwake\license.xml
    public bool NeedsAcceptance();      // 已接受版本 != LicenseVersion
    public string AcceptedVersion();
    public DateTime? AcceptedAt();
    public void RecordAcceptance(DateTime? at = null);
}
```

---

## 8. 帮助文件（**本包已备好，直接复制**）

`assets/help/{en,ja,zh-Hans,zh-Hant}.html` —— 4 份，章节结构完全一致（7 个 `<h2>`）：
功能介绍 / 快速上手 / 预设时长 / 允许显示器睡眠 / 如何验证是否生效 / 常见问题 / 语言 / 许可协议。

已按 Windows 端做过两处改写：
- 「Mac」→「PC」，`pmset -g assertions` → `powercfg /requests`；
- CSS 改成 **IE11 兼容**（不用 `color-scheme`、不用 `prefers-color-scheme`、不用 flex/grid），
  因为 `WebBrowser` 控件是 IE 内核。

> **落地前请复核一处**：`powercfg /requests` 是否会列出 `SetThreadExecutionState` 的请求，
> **依 Windows 版本而异**。必须实测；若不列出，按帮助文档里已有的"行为验证"段落调整措辞，
> 并在最终报告里说明。

---

## 9. 托盘图标

本包 `assets/` 里已备好三个 `.ico`（从与 macOS 版**同一份源图** `assets/icon-source.png` 生成）：

| 文件 | 用途 | 颜色 |
|---|---|---|
| `KeepAwake.ico` | exe / 窗口图标 | 品牌橙（原色） |
| `tray-idle.ico` | 托盘·空闲 | 系统灰 `#8E8E93` |
| `tray-active.ico` | 托盘·激活 | 品牌橙 |

**为什么用两色而不是两态形状**：macOS 菜单栏用 SF Symbol 的空心/实心两态（`cup.and.saucer` / `.fill`），
Windows 没有 template 机制，所以用**颜色**区分空闲/激活，形状与配色保持一致。

> ⚠️ **托盘图标建议同时准备 16×16 与 32×32 两个尺寸**。Windows 在 100% 缩放下用 16×16，
> 150% 用 24×24，200% 用 32×32。本包的 ico 已含 16/20/24/32/48/64/128/256 多尺寸，
> 但**必须在 100% / 150% / 200% 三档缩放下目视确认清晰**。

### 9.1 ★ ico 的每一个条目都必须是正方形

这是本包在 macOS 上**实测发现并修掉的真缺陷**，务必不要退化回去。

- 源图 `icon-source.png` 是「戴帽子的豆子」，**高 > 宽**：画布 1647×1647，
  alpha 包围盒只有 **1308×1554**（宽高比 0.8417）。
- 如果把裁好的内容**直接**交给 Pillow 的 ICO writer（`img.save(..., format="ICO", sizes=...)`），
  Pillow 内部用 `thumbnail()` 等比缩放，会产出 **13×16 / 20×24 / 27×32 / 215×256**
  这种**非方形条目**——目录项里的宽高和真实像素都是非方形的。
- 后果：Windows 把图标画进方形槽位时**横向压扁**、比同尺寸图标小一圈，
  Explorer「大图标」视图尤其明显。
- **正确做法**：先裁到内容，再**按每个目标尺寸单独渲染一张正方形画布**
  （内容等比缩放后居中，四周留 12% 透明边 = `CONTENT_RATIO = 0.88`），
  这与 macOS 侧 `Scripts/make-iconset.py` 的做法**完全一致**——
  本包的 ico 与 macOS 的 iconset 逐像素同源、视觉一致。
- **逐尺寸单独渲染，不要从 256 一路降采样**：16×16 是标题栏/标签页用的尺寸，
  从大图降采样会糊成一团。每个尺寸都从源图重新渲染，边缘才干净。

本包 `scripts/make-ico.py` 已经按正确做法实现，并内置**自检**（写完后重新解析 ico，
断言每个条目正好是 N×N）。你可以直接用，也可以按上面原理自己写。

### 9.2 ico 用 PNG 帧是安全的（不要改成 DIB）

本包的 ico 每个条目都是 **PNG 压缩帧**。这是**有意的**，不要"顺手改成 BMP/DIB"：

- .NET Framework 里 `System.Drawing.Icon` 对 PNG 帧的支持由
  `AppContextSwitchOverrides` 开关 `Switch.System.Drawing.DontSupportPngFramesInIcons` 控制，
  **默认值跟随 app 的目标框架**：
  - 目标框架 **≤ 4.5.2** → `Icon.ToBitmap()` 遇 PNG 帧会抛 `ArgumentOutOfRangeException`；
  - 目标框架 **≥ 4.6** → 正常支持。
- 本项目 app 目标框架是 **net48**（≥ 4.6），因此 `new Icon(path)` 与 `Icon.ToBitmap()`
  都能正常处理 PNG 帧，**不需要**改 app.config，也不需要换 DIB。
- 只有当你的工程目标框架意外降到 4.5.2 及以下时，才需要在 `app.config` 里加：
  `<AppContextSwitchOverrides value="Switch.System.Drawing.DontSupportPngFramesInIcons=true" />`
  （此时改为不支持 PNG 帧），或干脆把 ico 换成 DIB 帧。

### 9.3 重新生成图标

```bash
python scripts/make-ico.py
```

脚本**会自动定位**源图与输出目录，交接包里是 `assets/icon-source.png` → `assets/`；
放进 KeepAwake 工程后是 `Resources/icon-source.png` → `KeepAwake.App/Resources/`。
**不需要改脚本里的路径。**

---

## 10. 已知陷阱清单 ★（**最重要的一节**）

以下每一条都是 macOS 版**实测踩出来**的。Windows 端有对应物，逐条规避。

### 10.1 协议弹窗必须真的阻塞到用户点击

macOS 版实测到两种坏结果：

1. `NSAlert.runModal()` 在应用**完成 launch 之前**调用 → **立刻返回默认按钮响应**，
   等于把「同意」自动按下去，协议从未被用户看到；
2. 或者弹出一个**永不显示**的窗口，`runModal()` 一直挂起，应用卡死。

Windows 端对应风险：`Form.ShowDialog()` 在某些情况下（如 `Application.Run` 尚未进入消息循环、
或窗体 owner 为空）可能**立即返回**。必须实测：启动后协议窗体是否**可见且必须点击才能继续**。

**验收方式**：首次启动 → 断言「协议窗体存在」→ 点「不同意并退出」→ 断言「进程已退出且未记录接受状态」
→ 重新启动 → 点「同意并继续」→ 断言「进程存活且已记录接受状态」。

### 10.2 托盘菜单只能构建一次，每秒只更新标题

macOS 版踩过：每 tick 整体替换 `statusItem.menu`，**已经打开的菜单会冻结在打开瞬间的倒计时上**。
（实测：菜单保持打开 6 秒，标题一直停在 "9m 54s"。）

Windows 端对应：`ContextMenuStrip` 每秒重建也会让已打开的菜单冻结/闪烁。

**正确做法**：菜单结构只依赖「是否激活」+「显示开关状态」+「当前语言」，只有顶部那行的标题每秒变。
⇒ **菜单构建一次**，每秒只 `menuItem.Text = ...` 更新那一行。
结构变化（激活↔取消激活、切换开关、切换语言）时才重建整个菜单——
这三种变化都由用户点击触发（菜单本来就关着），不会影响体验。

### 10.3 单实例必须用 Mutex

```csharp
using (var mutex = new Mutex(true, @"Local\KeepAwake", out bool createdNew))
{
    if (!createdNew) { return; }   // 已有实例，直接退出
    Application.Run(new TrayAppContext(...));
}
```

- 用 `Local\` 前缀（每用户会话），不要用 `Global\`（需要权限）。
- `Mutex` 的所有权随进程结束自动释放；**不要**自己 `ReleaseMutex` 后忘 `Dispose`。
- 第二个实例启动时应**静默退出**，不要弹错误框。

### 10.4 电源请求必须由专用线程持有

见 §3.1。要点重申：
- `SetThreadExecutionState` 是**线程级** API，set 与 clear 必须**同线程**；
- 用一个 `IsBackground = true` 的专用线程持有；
- **进程退出时线程自然结束，系统随之回收** → 不留幽灵请求；
- 自检必须在**保活线程**上跑，否则误报失败。

### 10.5 倒计时必须是 deadline 差值，不是累减

见 §3.2 / `Countdown` 说明。系统睡眠期间定时器不触发，累减式会丢掉睡眠时长。

### 10.6 断言与倒计时必须成对释放

**任何**退出路径都不得留下活跃电源请求，否则用户的机器会被永久保持唤醒。

退出路径清单（逐条检查）：
- 用户点「停止保持唤醒」
- 倒计时归零
- 用户点「退出」
- 进程被外部终止（结束任务 / 注销）→ 靠保活线程自然结束兜底
- 协议弹窗点「不同意并退出」→ 此时**还没申请请求**，天然安全

`Dispose()` 里要保证：先取消计时器，再释放断言。

### 10.7 释放失败要保留状态

macOS 版：`IOPMAssertionRelease` 失败时若把 `id` 清空，内核侧断言就再没人能释放 → 幽灵断言。
Windows 端对应：`SetThreadExecutionState(ES_CONTINUOUS)` 理论上不会失败，但**保持同样的设计**
——释放失败时不要把状态标记为"已释放"，让 `Dispose()` 还有机会再试一次。

### 10.8 `DateTime` / `Stopwatch` / `TickCount64` 一律不用

见 §3.2。

### 10.9 `WebBrowser` 加载本地文件

见 §3.4。用 `DocumentText`，别用 `Navigate(file://)`。

### 10.10 `WebBrowser` 是同步 COM，需要 STA 线程

`[STAThread]` 必须在 `Main` 上；`WebBrowser` 控件要求 STA。漏了会抛异常。

### 10.11 托盘图标在「显示隐藏图标」箭头里

Windows 默认会把不活跃的托盘图标折叠进溢出区。**必须在 100% / 150% / 200% 缩放下确认**
用户能看到图标。必要时在首次启动时给一个气泡提示（`ShowBalloonTip`）告诉用户图标在哪。

### 10.12 Modern Standby 会切断电池供电下的系统请求

见 §3.1。这是 Windows 平台固有行为，**无法绕过**。帮助文档已写明。

### 10.13 卸载/退出时的资源释放

`ApplicationContext` 退出时（`ExitThread`）要 `Dispose` 掉 `NotifyIcon`、`ContextMenuStrip`、
`Controller`、`Timer`。否则托盘图标可能残留到资源管理器刷新。

### 10.14 ★ ico 条目必须自己合成为正方形（不能直接喂非方形内容给 Pillow）

macOS 版**实测踩出来**的真缺陷，已在本包修掉，Windows 端不要退化回去。

源图「戴帽子的豆子」**高 > 宽**（alpha 包围盒 1308×1554）。把裁好的内容直接交给
Pillow 的 ICO writer，它内部 `thumbnail()` 等比缩放，产出的是 **13×16 / 215×256**
这种**非方形条目**——目录项宽高和真实像素都非方形。Windows 画进方形槽位时
**横向压扁**、比同尺寸图标小一圈。

**正确做法**：裁到内容 → **按每个目标尺寸单独渲染一张正方形画布**
（内容等比缩放后居中，四周留 12% 透明边）→ 再交给 Pillow 写 ico。
本包 `scripts/make-ico.py` 已实现并内置自检。

**验收方式**（别只信脚本的自检，自己再解析一遍）：

```python
import struct, io
from PIL import Image
data = open("Resources/KeepAwake.ico", "rb").read()
n = struct.unpack("<H", data[4:6])[0]
for i in range(n):
    e = 6 + 16 * i
    w, h = data[e], data[e + 1]
    size, off = struct.unpack("<II", data[e + 8 : e + 16])
    real = Image.open(io.BytesIO(data[off : off + size])).size
    print(w or 256, h or 256, real)      # 每一行都必须 w == h == real[0] == real[1]
```

### 10.15 PNG 帧的 ico 在 net48 上没问题（不要改成 DIB）

`System.Drawing.Icon` 对 PNG 帧的支持由 `Switch.System.Drawing.DontSupportPngFramesInIcons`
控制，**默认值跟随 app 的目标框架**：目标框架 ≤ 4.5.2 时 `Icon.ToBitmap()` 会抛
`ArgumentOutOfRangeException`；**≥ 4.6 正常支持**。本项目目标 **net48**，
所以 PNG 帧 ico 可以直接用，`new Icon(path)` 与 `Icon.ToBitmap()` 都不会出问题，
**不需要改 app.config，也不需要把 ico 换成 DIB**。

如果你把工程目标框架降到了 4.5.2 以下，才需要在 `app.config` 的 `<runtime>` 里加
`<AppContextSwitchOverrides value="Switch.System.Drawing.DontSupportPngFramesInIcons=true" />`
（改成不支持 PNG 帧），或把 ico 换成 DIB 帧。

**验收方式**：在 Windows 上跑一次 `new Icon("Resources/KeepAwake.ico").ToBitmap()`，
断言不抛异常、返回位图尺寸非零；再目视确认任务栏与 Explorer 里的图标不变形。

---

## 11. 验收门禁

### 11.1 单元测试（Core 层，net8.0 + xunit）

**必须**覆盖以下（macOS 版对应 74 个测试 / 11 个 suite，这里给的是必测清单）：

| 组 | 必测项 |
|---|---|
| 语言 | 母语名固定；已存语言优先于系统；各系统标签的映射；无匹配回退英语；`rawValue` 可往返 |
| 本地化 | 四语言 × 全部键无缺失；跨语言占位符序号一致；占位符替换正确；参数不足时清空残留；参数多余时忽略；缺键回退英语 |
| 菜单 | 固定 19 项（21 项激活态）；语言子菜单 4 项且当前语言打勾；含帮助/协议项；**动作 ID 跨语言稳定**；四语言下菜单项数一致 |
| 倒计时 | deadline 差值语义；时钟停走时剩余时间不变；归零触发 OnFinish；Cancel 后不再回调；重复 Start 幂等 |
| 控制器 | activate→Active；deactivate→Inactive；时长 0 不进入 Active 且不留请求；重复 activate 不产生第二个请求；倒计时归零自动 deactivate；切换断言类型先申请后释放；切换失败保留旧断言 |
| 设置 | 读写往返；`LastDuration` 为 null 时写入被移除；`KeepDisplayAwake` 决定断言类型；`Language` 往返、null = 跟随系统 |
| 协议 | 四语言文本非空且含版权行；英文是 MIT 规范原文；接受状态往返；**版本变化后需重新征求同意** |

### 11.2 运行时门禁（脚本化，必须真跑）

写一个 `Scripts/verify.ps1`（或 `.sh` + `pwsh`）依次断言：

1. `dotnet build`（Core + App）**成功且零警告**；
2. `dotnet test` **全绿**；
3. 运行时：进程持有电源请求 ⇒ `powercfg /requests` 中可见（若该版本不显示，改用其他可观测证据并说明）；
4. 退出后：电源请求**消失**（无幽灵请求）——这是最关键的不变量；
5. 托盘图标出现（截屏或 AX/UIA 自动化）；
6. 菜单结构与规格一致（19 项）；
7. 切换语言后菜单文案改变且持久化；
8. 帮助窗口能打开且内容随语言变化；
9. 协议窗口：首次出现、不同意会退出、同意后记录接受状态；
10. 打包产物存在且可启动。

**门禁脚本里的三个易错点**（macOS 版踩过，直接规避）：

- ⚠️ **不要用 `cmd | findstr` 这种"命中即退出"的组合做存在性判断**——
  上游进程会收到管道关闭信号而返回非零码，在 `ErrorActionPreference=Stop` 或
  `set -o pipefail` 下会被误判为失败。**改用计数比较**（`grep -c` / `Select-String` 计数）。
- ⚠️ **不要用固定 `sleep` 等窗口出现**——应用冷启动（还要过签名校验）耗时可达数秒，
  固定等待会偶发抖动。**改成轮询等待**（超时上限 20 秒）。
- ⚠️ **不要用 `rm -rf` 删临时目录**（Windows 上 `Remove-Item -Recurse -Force` 遇到
  被占用的文件会失败）——用 `try/catch` + 重试，或改用带时间戳的唯一目录名。

### 11.3 手工/自动化 GUI 验收

见 §13 的清单。

---

## 12. 与 macOS 版的差异清单（**唯一允许的差异**）

| 项 | macOS | Windows |
|---|---|---|
| 文案里的设备名 | Mac | **PC** |
| 电源断言 API | `IOPMAssertionCreateWithName` | `SetThreadExecutionState` |
| 时钟 | `SuspendingClock` | `QueryUnbiasedInterruptTime` |
| 断言验证 | `pmset -g assertions` | `powercfg /requests` |
| 托盘图标 | SF Symbol 空心/实心 | 同一源图，系统灰/品牌橙两色 |
| 帮助渲染 | WKWebView | `WebBrowser`（IE 内核） |
| 设置存储 | UserDefaults | `%LocalAppData%\KeepAwake\*.xml` |
| 退出清理 | `applicationWillTerminate` | `Application.ApplicationExit` |

**其余一切必须一致**：菜单结构、菜单项数、倒计时格式、预设时长集合、
语言集合、协议文本、行为语义、错误处理策略。

---

## 13. 未验证事项（**必须在最终报告里如实写明**）

以下几项在 macOS 上无法验证，**必须在 Windows 真机上实测**：

| # | 待验证项 | 怎么验 | 失败时的退路 |
|---|---|---|---|
| 1 | `powercfg /requests` 是否列出 `SetThreadExecutionState` 的请求 | 激活后运行 `powercfg /requests` | 改用行为验证（空闲不睡眠）并调整帮助文案 |
| 2 | `WebBrowser` 控件在 Win11 上能否正常渲染帮助 HTML | 打开帮助窗口目视 | 改用 `RichTextBox` 渲染（§3.4 备选方案） |
| 3 | `WebBrowser` 是否弹 ActiveX 提示 | 首次打开帮助窗口观察 | 加注册表项允许，或改用备选方案 |
| 4 | 托盘图标在 100% / 150% / 200% 缩放下是否清晰 | 改缩放后目视 | 补更小尺寸的 ico |
| 5 | 托盘图标是否被折叠进溢出区 | 观察任务栏右下角 | 首次启动 `ShowBalloonTip` 提示 |
| 6 | Modern Standby 笔记本上的实际表现 | 电池供电 + 空闲观察 | 已在帮助文档写明，属平台固有行为 |
| 7 | 睡眠/唤醒后倒计时是否真的暂停 | 设长时长 → 睡眠 → 唤醒 → 看剩余时间 | 核心逻辑有单测守着（注入时钟），运行时不变量由 `QueryUnbiasedInterruptTime` 保证 |
| 8 | 退出后电源请求是否彻底消失 | 退出后 `powercfg /requests` | 保活线程 `IsBackground=true`，进程结束即回收 |
| 9 | **PNG 帧 ico 能否被 `System.Drawing.Icon` 正常加载**（net48 预期没问题，但必须实测） | `new Icon("Resources/KeepAwake.ico").ToBitmap()` 不抛异常 | 目标框架降到 4.5.2 以下时加 `Switch.System.Drawing.DontSupportPngFramesInIcons=true`，或换 DIB 帧（§9.2 / §10.15） |
| 10 | **16×16 托盘图标在 100% 缩放下是否还认得出**（源图细节多，16px 偏糊） | 托盘区目视，必要时截图放大对比 | 换/补一个专为 16px 简化的轮廓版托盘图标（形状须仍与 macOS 一致） |
| 11 | **ico 条目在 Windows 上是否真的按正方形渲染**（本包已保证 N×N，但渲染行为只能在 Windows 看） | Explorer 大图标视图 + 任务栏目视 | 若仍见压扁，说明选错了尺寸档位，改用 `Icon` 指定尺寸加载 |

> **关于主动睡眠**：macOS 版此前一次 `pmset sleepnow` 实验导致用户机器休眠约 300 秒，
> 教训是**不要在未经用户同意的情况下主动让机器休眠**。
> Windows 端同样：验证第 7 项前**先问用户**。

---

## 14. 交付时必须给用户的东西

1. **可运行的发布产物**：绿色目录（含 `KeepAwake.exe` + `Resources/`），无需安装 .NET（Win10 1903+/Win11 自带 4.8）；
2. **源码**（三工程）；
3. **门禁输出原文**（`dotnet build` / `dotnet test` / `verify.ps1` 的**完整原始输出**，
   不要只写"已通过"）；
4. **如实报告**：
   - 改了什么；
   - 验证了什么（贴原始输出）；
   - **什么没跑**（例如没做真机睡眠测试）；
   - **剩余风险**（尤其是 §13 表格里逐项的结论）。

# Windows 版验收清单

> 要求 Windows 端的实现代理**逐项打勾**，并在最终报告里说明每项的**证据**。
> 任何一项没做或没验，**如实写"未执行 / 未验证"**，不要用"应该没问题"代替。

---

## A. 构建与静态质量

- [ ] `dotnet build`（Core `net48;net8.0` + App `net48`）**成功且零警告**
      （`TreatWarningsAsErrors=true`）
- [ ] `dotnet build` 产物的 PE 头确认为 **x64**（`dumpbin /headers` 或 Visual Studio 属性页，
      `Machine` 应为 `x64 (IMAGE_FILE_MACHINE_AMD64)`）
- [ ] `KeepAwake.Core` **不引用** `System.Windows.Forms`（检查 csproj 的 `<Reference>`）
- [ ] `LangVersion` 为 `7.3`，且源码里**没有** C# 8+ 语法（`using` 声明、可空引用类型等）
- [ ] `app.manifest` 含 `asInvoker`、Windows 10/11 的 `supportedOS` GUID
      `{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}`、Per-Monitor V2

## B. 单元测试（Core，net8.0）

- [ ] `dotnet test` 全绿
- [ ] 四语言 × 全部文案键**无缺失**
- [ ] 跨语言**占位符序号集合一致**
- [ ] 缺键**回退英语**，不崩溃
- [ ] 菜单**固定 19 项**（激活态 21 项）
- [ ] 语言子菜单 4 项，**当前语言打勾**
- [ ] 菜单**动作 ID 跨语言稳定**
- [ ] 倒计时为 **deadline 差值**语义（注入时钟验证"时钟停走时剩余时间不变"）
- [ ] `duration <= 0` **不进入 Active** 且不留下电源请求
- [ ] 切换断言类型**先申请后释放**
- [ ] 协议**版本变化后需重新征求同意**

## C. 运行时行为（真机实测）

- [ ] 首次启动**弹出协议窗口**，可见、可交互、**必须点击才能继续**
- [ ] 点「不同意并退出」→ **进程退出**，且**未记录**接受状态
- [ ] 重新启动 → 点「同意并继续」→ **进程存活**，且记录
      `acceptedLicenseVersion=1` + 接受时间
- [ ] 协议窗口文本是 **MIT 原文**，含 `Copyright (c) 2026 Louis Yang`
- [ ] 托盘图标**出现**，且在 100% / 150% / 200% 缩放下**清晰可辨**
- [ ] 右键菜单**结构与规格一致**（19 项 / 激活态 21 项）
- [ ] 顶部状态行倒计时**每秒刷新**，格式为 `1h 01m` / `1m 05s` / `45s`
- [ ] **菜单保持打开 6 秒，倒计时仍在走**（不要冻结）
- [ ] 切换「允许显示器睡眠」→ 电源请求**立即**改变类型，**倒计时不中断**
- [ ] 切换语言 → 菜单文案**立即**改变，且**倒计时与电源请求不受影响**
- [ ] 语言**持久化**，重启后保持
- [ ] 帮助窗口能打开，标题随语言变化，内容为对应语言
- [ ] 选中预设后，`powercfg /requests` 中可见 KeepAwake 的电源请求
      （若该 Windows 版本不显示，**改用行为验证并如实说明**）
- [ ] 停止保持唤醒 / 退出应用后，电源请求**消失**（无幽灵请求）

## C2. 图标（Windows 才能验的部分）

- [ ] `new Icon("Resources/KeepAwake.ico").ToBitmap()` **不抛异常**，返回位图尺寸非零
      （net48 支持 PNG 帧；若目标框架被降到 4.5.2 以下则需加
      `Switch.System.Drawing.DontSupportPngFramesInIcons=true` 或换 DIB 帧）
- [ ] **ico 每个条目都是正方形**：解析 `Resources/KeepAwake.ico`，
      断言目录项宽 == 高 == 内嵌 PNG 的真实宽 == 真实高（`PROMPT.md` §10.14 有解析代码）
- [ ] Explorer **大图标视图**下的 exe 图标**没有被横向压扁**
- [ ] 托盘图标在 100% 缩放下**仍认得出**（源图细节多，16×16 偏糊；
      若确实认不出，需补一个专为 16px 简化的轮廓版，形状仍须与 macOS 一致）
- [ ] 托盘**空闲态是系统灰**、**激活态是品牌橙**，颜色切换正确

## D. 分发

- [ ] 产物为**绿色目录**（`KeepAwake.exe` + `Resources/`），无需安装 .NET
- [ ] 目标机为 Windows 11 x64、**未装 .NET Framework 4.8 之外的运行时**也能跑
- [ ] 图标文件随包分发，exe 图标在资源管理器中正确显示
- [ ] 帮助 HTML 随包分发，缺失时**回退兜底页**而非崩溃

## E. 必须在报告里写清的事项

- [ ] `powercfg /requests` 是否列出 `SetThreadExecutionState` 的请求
- [ ] `WebBrowser` 控件在 Win11 上能否正常渲染帮助（是否弹 ActiveX 提示）
- [ ] 托盘图标是否被折叠进「隐藏图标」溢出区
- [ ] Modern Standby 笔记本上的实际表现
- [ ] **睡眠/唤醒后倒计时是否真的暂停**（如未做，写"未执行"）
- [ ] 门禁脚本的**原始完整输出**（不要只写"已通过"）

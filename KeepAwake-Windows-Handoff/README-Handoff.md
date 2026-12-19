# KeepAwake → Windows 交接包

这个包把 macOS 版 `KeepAwake` 1.1.0 的**全部开发上下文**打包，交给另一台 **Windows 11** 机器上的
**MiniMax Code** 独立开发功能一致的原生 Windows 版本。

---

## ZIP 解压后的结构

```
KeepAwake-Windows-1.1.0-Handoff.zip
└── KeepAwake-Windows-Handoff/     ← 解压后得到的唯一顶层目录
    ├── PROMPT.md
    ├── README-Handoff.md
    ├── checklist.md
    ├── assets/
    ├── docs/
    ├── reference-swift/
    ├── scripts/
    └── windows-core-draft/
```

**顶层目录名就是 `KeepAwake-Windows-Handoff`，只有这一层**，不要假设解压出来是一堆散文件。
包内**所有文件名均为 ASCII**（无中文），跨平台解压不会乱码。

---

## 怎么用

1. 在 Windows 11 机器上解压本包（建议解压到不含中文与空格的路径，例如 `D:\dev\KeepAwake-Handoff`）。
2. 打开 MiniMax Code，新建会话，**把 `PROMPT.md` 全文作为第一条消息发进去**。
   `PROMPT.md` 是自包含的执行规格——它假定 AI 没有任何上游上下文。
3. 把 `assets/` 里的图标与帮助文件放到它指定的位置（规格里已写明路径）。
4. 让它按 `PROMPT.md` §11 的门禁清单逐项验证。
5. 收工前对照 `checklist.md` 逐项打勾，要求它**如实汇报哪些没跑**。

> `PROMPT.md` 约 51 KB，可以一次性整篇粘贴。若上下文不够，
> 分段粘贴时**必须保持 §0 → §14 的顺序**，并明确告知它"这是完整规格，分段发送，请先读完再动手"。

---

## 目录结构

```
KeepAwake-Windows-Handoff/
├── PROMPT.md              ★ 主规格。完整执行指令 + API 映射 + 文案 + 陷阱清单 + 门禁
├── README-Handoff.md       ★ 本文件。入口
├── checklist.md           验收清单（要求 Windows 端逐项打勾并汇报）
│
├── assets/                直接使用的资源
│   ├── icon-source.png    橙色戴帽豆子源图（1024×1024，所有图标的唯一来源）
│   ├── KeepAwake.icns     macOS 图标（仅供对照，Windows 不用）
│   ├── KeepAwake.ico      Windows exe 图标（橙色原色，含 16/24/32/48/128/256）
│   ├── tray-idle.ico      托盘·空闲（系统灰 #8E8E93）
│   ├── tray-active.ico    托盘·激活（品牌橙）
│   └── help/              4 份 Windows 版帮助 HTML（IE11 兼容 + PC 措辞 + powercfg）
│       ├── en.html
│       ├── ja.html
│       ├── zh-Hans.html
│       └── zh-Hant.html
│
├── scripts/
│   └── make-ico.py        由 icon-source.png 重新生成三个 ico（需 Python + Pillow）
│
├── reference-swift/       macOS 版 1.1.0 完整源码 —— 行为规格的唯一事实来源
│   ├── Package.swift
│   ├── Sources/
│   │   ├── KeepAwakeKit/  纯逻辑层（AppLanguage / Localization / License /
│   │   │                  MenuBuilder / MonotonicClock / Countdown / KeepAwakeController / PowerAssertion）
│   │   └── keepawake/     AppKit 外壳（main / AppDelegate / MenuBarController / 两个窗口控制器）
│   ├── Tests/             swift-testing 用例（74 个测试的写法参考）
│   └── Scripts/           macOS 版打包 + 门禁脚本
│                           （make-app / make-dmg / make-iconset / verify / verify-gui /
│                            make-handoff-zip）
│
│   ★ 不变式：本目录的 Package.swift / Sources/ / Tests/ / Scripts/ 与 macOS 仓库
│     **逐字节一致**（已用 diff -r 校验）。拿不准某个行为时，直接读这里的代码。
│     其中 verify.sh / verify-gui.sh 是**门禁断言的原型**——Windows 端设计
│     Scripts/verify.ps1 时照着它们的断言项与易错点写。
│
├── windows-core-draft/    ⚠️ 一份**从未在 Windows 上编译过**的 C# 核心层草稿
│   └── KeepAwake.Core/    断言 / 时钟 / 倒计时 / 状态机 / 设置 / 菜单
│                           缺本地化、帮助、协议；未经验证；以 PROMPT.md 为准
│
└── docs/                  macOS 版完整设计规格与实施计划（背景资料）
    ├── 2026-11-07-keepawake-design.md
    └── 2026-11-08-keepawake-1.1-design.md
```

---

## 一句话说明这个产品

托盘常驻的防休眠工具：阻止电脑因空闲自动睡眠，支持 7 档预设时长与倒计时显示，
可在「阻止系统睡眠」与「连显示器一起阻止」之间切换，四语言界面，
首次启动需同意 MIT 协议，附应用内帮助。

---

## 四条最该知道的坑（`PROMPT.md` §10 有完整版）

1. **`SetThreadExecutionState` 是线程级 API**——设置与清除必须在**同一个线程**，
   必须由一个专用后台线程持有；进程退出时线程自然结束，系统随之回收（不留幽灵电源请求）。

2. **电源请求的时钟必须排除睡眠时长**——用 `QueryUnbiasedInterruptTime`，
   **不要**用 `Stopwatch` / `Environment.TickCount64` / `DateTime`（它们都含睡眠时长）。

3. **协议弹窗必须真的阻塞到用户点击**——macOS 版实测到过"自动同意"的严重缺陷
   （`runModal()` 立刻返回默认按钮响应）。Windows 端必须实测验证，
   不能只写"看起来弹了"。

4. **ico 的每个条目都必须是正方形**——源图"戴帽子的豆子"高>宽，
   直接丢给 Pillow 的 ICO writer 会产出 13×16 这类**非方形条目**，
   Windows 上图标会被横向压扁。本包的 ico 已修好（每个条目正好 N×N），
   详见 `PROMPT.md` §9.1 / §10.14。

---

## 版本对应

| | macOS 版（本包来源） | Windows 版（待开发） |
|---|---|---|
| 版本号 | 1.1.0 | 1.1.0（对齐） |
| 协议版本 | `"1"` | `"1"`（对齐） |
| 协议署名 | `Copyright (c) 2026 Louis Yang` | 同 |
| 运行时 | macOS 13+ / arm64 | Windows 10 1903+ / 11 / x64 |
| 框架 | Swift 6 / SwiftPM | .NET Framework 4.8 / WinForms |

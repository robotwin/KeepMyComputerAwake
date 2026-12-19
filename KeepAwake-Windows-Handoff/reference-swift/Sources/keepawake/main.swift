import AppKit
import KeepAwakeKit

// KeepAwake —— macOS 菜单栏防休眠应用。
//
// 两种启动模式：
//   - 无参数：菜单栏常驻模式
//   - `--activate-for <秒>`：仅供自动化验证使用的调试模式，激活后倒计时结束即退出
//
// 启动流程：
//   1. 解析 UserDefaults suite（可用 KEEPAWAKE_DEFAULTS_SUITE 隔离）
//   2. 解析界面语言（用户选择 > 系统偏好 > 英语兜底）
//   3. 交给 AppDelegate：在 applicationDidFinishLaunching 里做协议检查与 UI 装配
//
// **协议检查为什么不在这里做**：见 AppDelegate 的注释——
// `NSAlert.runModal()` 在应用完成 launch 之前调用会有两种坏结果
// （自动"同意" / 弹窗永不显示）。

/// 解析命令行参数。
struct LaunchOptions {
	/// 调试模式下保持唤醒的秒数；`nil` 表示进入菜单栏常驻模式。
	var activateFor: TimeInterval?

	static func parse(_ arguments: [String]) -> LaunchOptions {
		guard
			let index = arguments.firstIndex(of: "--activate-for"),
			index + 1 < arguments.count,
			let seconds = TimeInterval(arguments[index + 1]),
			seconds > 0
		else {
			return LaunchOptions(activateFor: nil)
		}

		return LaunchOptions(activateFor: seconds)
	}
}

/// 持有对象直到进程结束。
///
/// `NSStatusItem` 由 `MenuBarController` 持有，而 `MenuBarController` 由
/// `NSApplication` 的事件循环间接使用；若它被释放，菜单栏图标会立刻消失。
/// 这里用一个静态容器保证生命周期覆盖整个运行期。
///
/// 之所以不能写成顶层全局变量：Swift 6 语言模式下，顶层代码（`main.swift`）
/// 的全局变量不允许标注 global actor，且必须是 `Sendable` 才能跨隔离域访问。
/// 放进 `@MainActor` 隔离的类里即可同时满足这两条。
@MainActor
private final class KeepAlive {
	static let shared = KeepAlive()

	private var objects: [AnyObject] = []

	private init() {}

	func retain(_ object: AnyObject) {
		objects.append(object)
	}
}

let options = LaunchOptions.parse(CommandLine.arguments)

let app = NSApplication.shared

// SwiftPM 裸可执行文件没有 Info.plist，LSUIElement 不生效，
// 必须显式设为 accessory 才有"无 Dock 图标"的菜单栏应用形态。
app.setActivationPolicy(.accessory)

// `KEEPAWAKE_DEFAULTS_SUITE` 用于隔离 UserDefaults suite：
// 只为自动化验证提供（首次启动的协议流程需要可重复复现），
// 缺省仍是正式 suite，生产行为不受影响。
let suiteName = ProcessInfo.processInfo.environment["KEEPAWAKE_DEFAULTS_SUITE"]
	?? SettingsStore.suiteName
let defaults = UserDefaults(suiteName: suiteName) ?? .standard

let settingsStore = SettingsStore(defaults: defaults)
let licenseStore = LicenseAcceptanceStore(defaults: defaults)
let settings = settingsStore.load()

// 语言优先级：用户显式选择 > 系统偏好 > 英语兜底。
let language = AppLanguage.resolve(
	preferredLanguages: Locale.preferredLanguages,
	stored: settings.language
)

let countdown = Countdown()
let controller = KeepAwakeController(countdown: countdown)

// `NSApplication.delegate` 是弱引用，必须显式持有委托对象，
// 否则它会被立刻释放，`applicationWillTerminate` 就不会执行。
let delegate = AppDelegate(
	controller: controller,
	settingsStore: settingsStore,
	licenseStore: licenseStore,
	language: language,
	activateFor: options.activateFor
)
app.delegate = delegate
KeepAlive.shared.retain(delegate)

app.run()

if let failure = delegate.failure {
	FileHandle.standardError.write(Data("KeepAwake: \(failure.localizedDescription)\n".utf8))
	exit(1)
}

exit(0)

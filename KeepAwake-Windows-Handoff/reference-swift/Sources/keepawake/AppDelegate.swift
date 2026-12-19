import AppKit
import KeepAwakeKit

/// 应用委托：负责启动装配（协议检查 → UI 创建）与退出前的断言释放。
///
/// **为什么协议检查放在 `applicationDidFinishLaunching`**：
/// `NSAlert.runModal()` 若在应用**完成 launch 之前**调用，accessory 应用会
/// 出问题——实测两种都发生过：
/// 1. `runModal()` 立刻返回默认按钮响应，等于把"同意"自动按下去；
/// 2. 或者弹出一个**永远不显示**的窗口（AX 查不到、截图看不见），
///    `runModal()` 一直等下去，应用就此卡死。
///
/// `applicationDidFinishLaunching` 是在应用完成 launch 之后触发的，
/// 此时弹窗能正常显示与交互。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
	private let controller: KeepAwakeController
	private let settingsStore: SettingsStore
	private let licenseStore: LicenseAcceptanceStore
	private let language: AppLanguage
	private let activateFor: TimeInterval?

	/// 菜单栏控制器。持有它，NSStatusItem 才会一直存在。
	private var menuBarController: MenuBarController?

	/// 调试模式下的错误。退出后由 `main.swift` 读取并转成退出码。
	private(set) var failure: Error?

	/// - Parameters:
	///   - controller: 状态机。
	///   - settingsStore: 设置存储。
	///   - licenseStore: 协议接受状态存储。
	///   - language: 当前界面语言。
	///   - activateFor: 调试模式下保持唤醒的秒数；`nil` 为菜单栏常驻模式。
	init(
		controller: KeepAwakeController,
		settingsStore: SettingsStore,
		licenseStore: LicenseAcceptanceStore,
		language: AppLanguage,
		activateFor: TimeInterval?
	) {
		self.controller = controller
		self.settingsStore = settingsStore
		self.licenseStore = licenseStore
		self.language = language
		self.activateFor = activateFor
	}

	// MARK: - 启动

	func applicationDidFinishLaunching(_ notification: Notification) {
		// 软件许可协议：首次启动或协议版本升级后必须显式同意。
		//
		// 协议检查发生在**任何电源断言申请之前**，因此"不同意 → 退出"
		// 不会留下幽灵断言。
		guard presentLicenseIfNeeded() else {
			NSApp.terminate(nil)
			return
		}

		if let seconds = activateFor {
			startDebugMode(seconds: seconds)
			return
		}

		startMenuBarMode()
	}

	/// 展示协议窗口；已接受则直接返回 `true`。
	private func presentLicenseIfNeeded() -> Bool {
		guard licenseStore.needsAcceptance() else {
			return true
		}

		let window = LicenseWindowController(
			localization: Localization(language: language),
			alreadyAccepted: false
		)

		guard window.present() else {
			return false
		}

		licenseStore.recordAcceptance()
		return true
	}

	/// 调试模式：激活断言，等待倒计时自然结束，然后退出。
	///
	/// 用于自动化验证"断言出现 → 消失"这一关键不变量。
	///
	/// 等待条件挂在**控制器状态**上，而不是挂钟时间上：
	/// 倒计时基于 SuspendingClock 的 deadline 差值，睡眠期间暂停，
	/// 这里若用 Date 计时就会在系统睡眠后提前退出，导致误判为"断言残留"。
	private func startDebugMode(seconds: TimeInterval) {
		controller.onStateChange = { [weak self] state in
			guard state == .inactive else { return }
			DispatchQueue.main.async {
				NSApp.terminate(nil)
			}
			_ = self
		}

		controller.onError = { [weak self] error in
			self?.failure = error
			DispatchQueue.main.async {
				NSApp.terminate(nil)
			}
		}

		controller.activate(duration: seconds, kind: settingsStore.load().assertionKind)
	}

	/// 菜单栏常驻模式。
	private func startMenuBarMode() {
		let menuBarController = MenuBarController(
			controller: controller,
			settingsStore: settingsStore,
			licenseStore: licenseStore,
			language: language
		)
		self.menuBarController = menuBarController
	}

	// MARK: - 退出

	func applicationWillTerminate(_ notification: Notification) {
		// 进程退出时内核也会回收该进程持有的电源断言（已实测：退出后
		// `pmset -g assertions` 中不再出现本进程的断言）。但那属于内核兜底；
		// 这里**显式释放**，让"任何退出路径都不留幽灵断言"成为应用自己的保证，
		// 而不是依赖内核行为。
		controller.deactivate()
	}
}

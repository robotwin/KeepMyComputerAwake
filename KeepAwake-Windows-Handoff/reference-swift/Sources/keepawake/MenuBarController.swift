import AppKit
import KeepAwakeKit

/// 菜单栏控制器：负责渲染 `NSStatusItem` 并把用户操作转交给 `KeepAwakeController`。
///
/// 所有 UI 更新都在主线程进行；`KeepAwakeController` 的回调也在主队列触发
/// （`Countdown` 默认使用 `.main` 队列），因此无需额外派发。
@MainActor
final class MenuBarController {
	private let statusItem: NSStatusItem
	private let controller: KeepAwakeController
	private let settingsStore: SettingsStore
	private let licenseStore: LicenseAcceptanceStore

	private var settings: Settings
	private var language: AppLanguage
	private var wakeObserver: (any NSObjectProtocol)?

	/// 当前菜单顶部的状态行。每 tick 就地更新它的标题。
	private var infoItem: NSMenuItem?

	/// 帮助窗口。首次用到时才创建。
	private var helpWindowController: HelpWindowController?

	/// 上次构建菜单时的**结构性**状态。
	///
	/// 菜单结构只依赖"是否激活"、"显示开关状态"和"当前语言"；
	/// 其余变化（倒计时数字）通过就地更新标题完成。
	private struct Structure: Equatable {
		let isActive: Bool
		let displaySleepToggleOn: Bool
		let language: AppLanguage
	}

	private var builtStructure: Structure?

	/// - Parameters:
	///   - controller: 状态机。
	///   - settingsStore: 设置存储。
	///   - licenseStore: 协议接受状态存储。
	///   - language: 当前界面语言。
	init(
		controller: KeepAwakeController,
		settingsStore: SettingsStore,
		licenseStore: LicenseAcceptanceStore,
		language: AppLanguage
	) {
		self.controller = controller
		self.settingsStore = settingsStore
		self.licenseStore = licenseStore
		self.settings = settingsStore.load()
		self.language = language

		statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
		statusItem.button?.image = Self.icon(isActive: false)
		statusItem.button?.toolTip = "KeepAwake — 保持 Mac 唤醒"

		controller.onStateChange = { [weak self] state in
			self?.render(state: state)
		}

		controller.onError = { [weak self] error in
			self?.presentError(error)
		}

		// 唤醒通知只用于立刻刷新 UI，不参与任何时间计算——
		// 剩余时间由 SuspendingClock 的 deadline 差值得出，睡眠中自动暂停。
		wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
			forName: NSWorkspace.didWakeNotification,
			object: nil,
			queue: .main
		) { [weak self] _ in
			MainActor.assumeIsolated {
				self?.controller.refresh()
			}
		}

		render(state: controller.state)
	}

	// Swift 6 的 `deinit` 默认是非隔离的，读不到 `@MainActor` 隔离的属性。
	// `isolated deinit` 让析构在主 actor 上执行，才能安全移除通知观察者。
	isolated deinit {
		if let wakeObserver {
			NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
		}
	}

	// MARK: - 渲染

	private func render(state: KeepAwakeState) {
		statusItem.button?.image = Self.icon(isActive: state.isActive)

		let structure = Structure(
			isActive: state.isActive,
			displaySleepToggleOn: MenuBuilder.displaySleepToggleIsOn(for: settings),
			language: language
		)

		if builtStructure != structure {
			rebuildMenu(state: state)
		} else {
			// 每秒只改顶部那一行的标题：**就地更新**。
			//
			// 整体替换 `statusItem.menu` 不会刷新**已经打开**的菜单——
			// 实测中打开的菜单会冻结在打开瞬间的倒计时上。
			infoItem?.title = MenuBuilder.infoTitle(for: state, language: language)
		}
	}

	/// 结构发生变化时重建整个菜单。
	///
	/// 结构变化只发生在"激活 ↔ 取消激活"、"切换显示开关"和"切换语言"时，
	/// 都由用户的菜单点击触发（此时菜单本来就会关闭），不会影响使用体验。
	private func rebuildMenu(state: KeepAwakeState) {
		let menu = NSMenu()
		infoItem = nil

		for item in MenuBuilder.items(state: state, settings: settings, language: language) {
			switch item.kind {
			case let .info(title):
				let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
				menuItem.isEnabled = false
				menu.addItem(menuItem)
				infoItem = menuItem

			case let .action(id, title):
				let menuItem = NSMenuItem(title: title, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
				menuItem.target = self
				menuItem.representedObject = id
				menuItem.isEnabled = item.isEnabled
				menu.addItem(menuItem)

			case let .toggle(id, title, isOn):
				let menuItem = NSMenuItem(title: title, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
				menuItem.target = self
				menuItem.representedObject = id
				menuItem.state = isOn ? .on : .off
				menuItem.isEnabled = item.isEnabled
				menu.addItem(menuItem)

			case let .checkable(id, title, isOn):
				let menuItem = NSMenuItem(title: title, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
				menuItem.target = self
				menuItem.representedObject = id
				menuItem.state = isOn ? .on : .off
				menuItem.isEnabled = item.isEnabled
				menu.addItem(menuItem)

			case let .submenu(_, title, children):
				let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
				menuItem.isEnabled = item.isEnabled
				menuItem.submenu = makeSubmenu(children)
				menu.addItem(menuItem)

			case .separator:
				menu.addItem(.separator())
			}
		}

		builtStructure = Structure(
			isActive: state.isActive,
			displaySleepToggleOn: MenuBuilder.displaySleepToggleIsOn(for: settings),
			language: language
		)

		statusItem.menu = menu
	}

	/// 构建子菜单。目前只支持 action 与 checkable 两类子项。
	private func makeSubmenu(_ children: [MenuItem]) -> NSMenu {
		let menu = NSMenu()

		for child in children {
			switch child.kind {
			case let .action(id, title):
				let menuItem = NSMenuItem(title: title, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
				menuItem.target = self
				menuItem.representedObject = id
				menuItem.isEnabled = child.isEnabled
				menu.addItem(menuItem)

			case let .checkable(id, title, isOn):
				let menuItem = NSMenuItem(title: title, action: #selector(handleMenuAction(_:)), keyEquivalent: "")
				menuItem.target = self
				menuItem.representedObject = id
				menuItem.state = isOn ? .on : .off
				menuItem.isEnabled = child.isEnabled
				menu.addItem(menuItem)

			default:
				continue
			}
		}

		return menu
	}

	private static func icon(isActive: Bool) -> NSImage? {
		let symbolName = isActive ? "cup.and.saucer.fill" : "cup.and.saucer"
		let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "KeepAwake")

		// 模板图标才能在深色/浅色菜单栏下正确着色。
		image?.isTemplate = true
		return image
	}

	// MARK: - 事件处理

	@objc
	private func handleMenuAction(_ sender: NSMenuItem) {
		guard let id = sender.representedObject as? String else {
			return
		}

		if id == MenuActionID.quit {
			NSApp.terminate(nil)
			return
		}

		if id == MenuActionID.deactivate {
			controller.deactivate()
			return
		}

		if id == MenuActionID.help {
			showHelp()
			return
		}

		if id == MenuActionID.license {
			showLicense()
			return
		}

		if id == MenuActionID.toggleDisplaySleep {
			settings.keepDisplayAwake.toggle()
			settingsStore.save(settings)

			// 正在保持唤醒时，切换必须立刻作用到当前断言上，
			// 否则菜单勾选状态会与实际生效的断言类型不一致。
			controller.updateAssertionKind(settings.assertionKind)

			render(state: controller.state)
			return
		}

		// 语言切换。
		if let selected = AppLanguage.allCases.first(where: { MenuActionID.language($0) == id }) {
			changeLanguage(to: selected)
			return
		}

		// 预设时长。
		guard let preset = DurationPreset.presets.first(where: { MenuActionID.preset($0) == id }) else {
			return
		}

		settings.lastDuration = preset.duration
		settingsStore.save(settings)

		controller.activate(duration: preset.duration, kind: settings.assertionKind)
	}

	/// 切换界面语言。
	///
	/// 只改文案，不触碰 `KeepAwakeController` 的状态与电源断言——
	/// 倒计时与断言在切换过程中完全不受影响。
	private func changeLanguage(to language: AppLanguage) {
		settings.language = language
		settingsStore.save(settings)
		self.language = language

		// 语言变了 → 菜单结构变了 → 重建（此时菜单刚关闭，无冻结问题）。
		render(state: controller.state)

		// 帮助窗口开着就同步刷新内容。
		helpWindowController?.updateLanguage(language)
	}

	private func showHelp() {
		if helpWindowController == nil {
			helpWindowController = HelpWindowController(language: language)
		}

		helpWindowController?.show()
	}

	private func showLicense() {
		let window = LicenseWindowController(
			localization: Localization(language: language),
			alreadyAccepted: !licenseStore.needsAcceptance()
		)
		_ = window.present()
	}

	private func presentError(_ error: Error) {
		let localization = Localization(language: language)
		let alert = NSAlert()
		alert.messageText = localization.text(.errorTitle)
		alert.informativeText = error.localizedDescription
		alert.alertStyle = .warning
		alert.addButton(withTitle: localization.text(.errorOK))
		NSApp.activate(ignoringOtherApps: true)
		alert.runModal()
	}
}

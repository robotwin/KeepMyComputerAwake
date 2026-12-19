import AppKit
import KeepAwakeKit

/// 软件许可协议窗口。
///
/// 用 `NSAlert` + `NSScrollView` accessory 承载协议全文：
/// MIT 协议本身不长，但加上三种语言的译文与免责声明后仍需滚动。
@MainActor
final class LicenseWindowController {
	private let localization: Localization
	private let alreadyAccepted: Bool

	/// - Parameters:
	///   - localization: 当前语言。
	///   - alreadyAccepted: 用户是否已经接受过协议。
	///     `true` 时只显示「关闭」按钮（只读查看），`false` 时显示「同意 / 不同意」。
	init(localization: Localization, alreadyAccepted: Bool) {
		self.localization = localization
		self.alreadyAccepted = alreadyAccepted
	}

	/// 展示协议窗口。
	/// - Returns: `true` 表示用户同意（或此前已接受），`false` 表示用户拒绝。
	func present() -> Bool {
		let alert = NSAlert()
		alert.messageText = localization.text(.licenseWindowTitle)
		alert.alertStyle = .informational
		alert.accessoryView = makeTextView()

		if alreadyAccepted {
			alert.addButton(withTitle: localization.text(.licenseClose))
			_ = runModal(alert)
			return true
		}

		alert.addButton(withTitle: localization.text(.licenseAgree))
		alert.addButton(withTitle: localization.text(.licenseDisagree))

		let response = runModal(alert)
		return response == .alertFirstButtonReturn
	}

	/// 协议正文（可滚动、不可编辑）。
	private func makeTextView() -> NSScrollView {
		let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 460, height: 260))
		textView.isEditable = false
		textView.isSelectable = true
		textView.isVerticallyResizable = true
		textView.isHorizontallyResizable = false
		textView.autoresizingMask = [.width]
		textView.minSize = NSSize(width: 0, height: 0)
		textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		textView.textContainer?.widthTracksTextView = true
		textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
		textView.string = License.text(for: localization.language)

		let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 460, height: 260))
		scrollView.documentView = textView
		scrollView.hasVerticalScroller = true
		scrollView.borderType = .bezelBorder

		return scrollView
	}

	/// 运行模态对话框。
	///
	/// **前置条件一**：必须在 `applicationDidFinishLaunching` 之后调用。
	/// 应用尚未完成 launch 时，`NSAlert.runModal()` 要么立刻返回默认按钮响应
	/// （等于自动"同意"），要么弹出一个永不显示的窗口让应用卡死——
	/// 两种情况都实测到过。详见 AppDelegate 的注释。
	///
	/// **前置条件二**：展示期间必须临时把激活策略切成 `.regular`。
	/// 本应用是 `LSUIElement` accessory 应用，**无法自行激活到前台**，
	/// 于是 `runModal()` 直接返回默认按钮响应——实测表现为协议被"自动同意"，
	/// 用户根本没看到弹窗。切成 `.regular` 后应用能真正激活，弹窗才可见可点。
	/// 展示结束后立即切回原策略（`.regular` 期间会短暂出现 Dock 图标）。
	private func runModal(_ alert: NSAlert) -> NSApplication.ModalResponse {
		let previousPolicy = NSApp.activationPolicy()
		NSApp.setActivationPolicy(.regular)
		NSApp.activate(ignoringOtherApps: true)

		let response = alert.runModal()

		NSApp.setActivationPolicy(previousPolicy)
		return response
	}
}

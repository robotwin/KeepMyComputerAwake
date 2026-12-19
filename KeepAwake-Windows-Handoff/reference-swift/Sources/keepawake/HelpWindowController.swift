import AppKit
import WebKit
import KeepAwakeKit

/// 应用内帮助窗口。
///
/// 用 WKWebView 渲染 `Contents/Resources/Help/<语言>.html`。
/// 找不到文件时回退到**内置兜底页**（而不是崩溃或显示空白）。
@MainActor
final class HelpWindowController {
	private var window: NSWindow?
	private var webView: WKWebView?
	private var language: AppLanguage

	init(language: AppLanguage) {
		self.language = language
	}

	/// 打开（必要时创建）帮助窗口。
	func show() {
		if window == nil {
			createWindow()
		}

		// accessory 应用必须显式激活，否则窗口在后台看不见。
		NSApp.activate(ignoringOtherApps: true)
		window?.makeKeyAndOrderFront(nil)
		loadContent()
	}

	/// 切换语言。窗口已打开时立即刷新内容。
	func updateLanguage(_ language: AppLanguage) {
		self.language = language

		if window != nil {
			window?.title = Localization(language: language).text(.helpWindowTitle)
			loadContent()
		}
	}

	private func createWindow() {
		let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 460))
		webView.autoresizingMask = [.width, .height]

		let window = NSWindow(
			contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
			styleMask: [.titled, .closable, .resizable],
			backing: .buffered,
			defer: false
		)
		window.title = Localization(language: language).text(.helpWindowTitle)
		window.contentView = webView
		window.isReleasedWhenClosed = false
		window.center()

		self.webView = webView
		self.window = window
	}

	private func loadContent() {
		guard let webView else {
			return
		}

		if let url = Self.helpFileURL(for: language) {
			webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
		} else {
			webView.loadHTMLString(Self.fallbackHTML(for: language), baseURL: nil)
		}
	}

	/// 帮助文件位置：`Contents/Resources/Help/<语言>.html`。
	private static func helpFileURL(for language: AppLanguage) -> URL? {
		guard let resources = Bundle.main.resourceURL else {
			return nil
		}

		let url = resources
			.appendingPathComponent("Help", isDirectory: true)
			.appendingPathComponent("\(language.rawValue).html")

		return FileManager.default.fileExists(atPath: url.path) ? url : nil
	}

	/// 兜底页：帮助文件缺失时的提示。
	private static func fallbackHTML(for language: AppLanguage) -> String {
		let localization = Localization(language: language)

		return """
		<!DOCTYPE html>
		<html lang="\(language.rawValue)">
		<head>
		<meta charset="utf-8">
		<style>
		  :root { color-scheme: light dark; }
		  body { font: 14px/1.6 -apple-system, sans-serif; margin: 32px; max-width: 640px; }
		  @media (prefers-color-scheme: dark) { body { background: #1e1e1e; color: #f5f5f7; } }
		</style>
		</head>
		<body>
		<h1>\(localization.text(.helpMissingTitle))</h1>
		<p>\(localization.text(.helpMissingBody))</p>
		</body>
		</html>
		"""
	}
}

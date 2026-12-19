import Foundation
import os

/// 可本地化的文案键。
public enum StringKey: String, CaseIterable, Sendable {
	/// 顶部状态行：未激活。
	case statusIdle
	/// 顶部状态行：激活中，携带剩余时间。
	case statusActive
	/// 顶部状态行：一直保持。
	case statusIndefinite
	/// 「停止保持唤醒」动作。
	case deactivate
	/// 「保持唤醒 {0}」前缀，{0} 为时长文案。
	case keepAwakeFor
	/// 预设时长：10 分钟。
	case duration10Minutes
	/// 预设时长：30 分钟。
	case duration30Minutes
	/// 预设时长：1 小时。
	case duration1Hour
	/// 预设时长：2 小时。
	case duration2Hours
	/// 预设时长：4 小时。
	case duration4Hours
	/// 预设时长：12 小时。
	case duration12Hours
	/// 预设时长：一直。
	case durationIndefinitely
	/// 「允许显示器睡眠」开关。
	case allowDisplayToSleep
	/// 语言子菜单标题。
	case language
	/// 「帮助」动作。
	case help
	/// 「软件许可协议」动作。
	case licenseAgreement
	/// 「退出」动作。
	case quit
	/// 错误提示标题。
	case errorTitle
	/// 错误提示确认按钮。
	case errorOK
	/// 协议窗口标题。
	case licenseWindowTitle
	/// 协议窗口：同意按钮。
	case licenseAgree
	/// 协议窗口：不同意按钮。
	case licenseDisagree
	/// 协议窗口：关闭按钮（已接受状态下）。
	case licenseClose
	/// 帮助窗口标题。
	case helpWindowTitle
	/// 帮助文件缺失时的提示标题。
	case helpMissingTitle
	/// 帮助文件缺失时的提示正文。
	case helpMissingBody
}

/// 四语言文案表。
///
/// **为什么用代码内字符串表而不是 `.lproj`**：运行时切换语言必须瞬时生效，
/// 而 `.lproj` 方案需要重建或重载资源包。详见规格 §3.3。
public struct Localization: Sendable {
	private static let logger = Logger(subsystem: "com.louisyang.KeepAwake", category: "Localization")

	/// 当前语言。
	public let language: AppLanguage

	public init(language: AppLanguage) {
		self.language = language
	}

	/// 文案表。英语为**兜底语言**：任何语言缺键时回退到英语。
	private static let table: [AppLanguage: [StringKey: String]] = [
		.english: [
			.statusIdle: "Keep this Mac awake",
			.statusActive: "Keeping this Mac awake — {0}",
			.statusIndefinite: "Keeping this Mac awake",
			.deactivate: "Deactivate",
			.keepAwakeFor: "Keep awake for {0}",
			.duration10Minutes: "10 minutes",
			.duration30Minutes: "30 minutes",
			.duration1Hour: "1 hour",
			.duration2Hours: "2 hours",
			.duration4Hours: "4 hours",
			.duration12Hours: "12 hours",
			.durationIndefinitely: "Indefinitely",
			.allowDisplayToSleep: "Allow display to sleep",
			.language: "Language",
			.help: "Help",
			.licenseAgreement: "License Agreement",
			.quit: "Quit KeepAwake",
			.errorTitle: "Unable to keep this Mac awake",
			.errorOK: "OK",
			.licenseWindowTitle: "KeepAwake License Agreement",
			.licenseAgree: "Agree and Continue",
			.licenseDisagree: "Disagree and Quit",
			.licenseClose: "Close",
			.helpWindowTitle: "KeepAwake Help",
			.helpMissingTitle: "Help file not found",
			.helpMissingBody: "The bundled help file could not be loaded. Reinstall KeepAwake to restore it.",
		],
		.japanese: [
			.statusIdle: "この Mac のスリープを抑止",
			.statusActive: "この Mac のスリープを抑止中 — {0}",
			.statusIndefinite: "この Mac のスリープを抑止中",
			.deactivate: "解除",
			.keepAwakeFor: "{0}だけスリープを抑止",
			.duration10Minutes: "10 分",
			.duration30Minutes: "30 分",
			.duration1Hour: "1 時間",
			.duration2Hours: "2 時間",
			.duration4Hours: "4 時間",
			.duration12Hours: "12 時間",
			.durationIndefinitely: "無期限",
			.allowDisplayToSleep: "ディスプレイのスリープを許可",
			.language: "言語",
			.help: "ヘルプ",
			.licenseAgreement: "ライセンス契約",
			.quit: "KeepAwake を終了",
			.errorTitle: "Mac のスリープを抑止できません",
			.errorOK: "OK",
			.licenseWindowTitle: "KeepAwake ライセンス契約",
			.licenseAgree: "同意して続行",
			.licenseDisagree: "同意せず終了",
			.licenseClose: "閉じる",
			.helpWindowTitle: "KeepAwake ヘルプ",
			.helpMissingTitle: "ヘルプファイルが見つかりません",
			.helpMissingBody: "同梱のヘルプファイルを読み込めませんでした。再インストールして復元してください。",
		],
		.simplifiedChinese: [
			.statusIdle: "保持此 Mac 唤醒",
			.statusActive: "正在保持此 Mac 唤醒 — {0}",
			.statusIndefinite: "正在保持此 Mac 唤醒",
			.deactivate: "停止保持唤醒",
			.keepAwakeFor: "保持唤醒 {0}",
			.duration10Minutes: "10 分钟",
			.duration30Minutes: "30 分钟",
			.duration1Hour: "1 小时",
			.duration2Hours: "2 小时",
			.duration4Hours: "4 小时",
			.duration12Hours: "12 小时",
			.durationIndefinitely: "一直保持",
			.allowDisplayToSleep: "允许显示器睡眠",
			.language: "语言",
			.help: "帮助",
			.licenseAgreement: "软件许可协议",
			.quit: "退出 KeepAwake",
			.errorTitle: "无法保持此 Mac 唤醒",
			.errorOK: "好",
			.licenseWindowTitle: "KeepAwake 软件许可协议",
			.licenseAgree: "同意并继续",
			.licenseDisagree: "不同意并退出",
			.licenseClose: "关闭",
			.helpWindowTitle: "KeepAwake 帮助",
			.helpMissingTitle: "未找到帮助文件",
			.helpMissingBody: "无法加载随附的帮助文件。请重新安装 KeepAwake 以恢复它。",
		],
		.traditionalChinese: [
			.statusIdle: "保持此 Mac 喚醒",
			.statusActive: "正在保持此 Mac 喚醒 — {0}",
			.statusIndefinite: "正在保持此 Mac 喚醒",
			.deactivate: "停止保持喚醒",
			.keepAwakeFor: "保持喚醒 {0}",
			.duration10Minutes: "10 分鐘",
			.duration30Minutes: "30 分鐘",
			.duration1Hour: "1 小時",
			.duration2Hours: "2 小時",
			.duration4Hours: "4 小時",
			.duration12Hours: "12 小時",
			.durationIndefinitely: "一直保持",
			.allowDisplayToSleep: "允許顯示器睡眠",
			.language: "語言",
			.help: "說明",
			.licenseAgreement: "軟體授權條款",
			.quit: "結束 KeepAwake",
			.errorTitle: "無法保持此 Mac 喚醒",
			.errorOK: "好",
			.licenseWindowTitle: "KeepAwake 軟體授權條款",
			.licenseAgree: "同意並繼續",
			.licenseDisagree: "不同意並結束",
			.licenseClose: "關閉",
			.helpWindowTitle: "KeepAwake 說明",
			.helpMissingTitle: "找不到說明檔案",
			.helpMissingBody: "無法載入隨附的說明檔案。請重新安裝 KeepAwake 以還原它。",
		],
	]

	/// 取文案。缺失时回退英语，再缺失则返回 key 原文（绝不崩溃）。
	public func text(_ key: StringKey) -> String {
		Self.text(
			key,
			in: Self.table[language] ?? [:],
			fallback: Self.table[.english] ?? [:]
		)
	}

	/// 从指定表中取文案；缺失时回退到 `fallback` 表；再缺失则返回 key 原文。
	///
	/// 抽成静态方法是为了让"缺失键回退"这条路径可以被直接测试，
	/// 而不必人为构造一个残缺的主表。
	public static func text(
		_ key: StringKey,
		in table: [StringKey: String],
		fallback: [StringKey: String]
	) -> String {
		if let value = table[key] {
			return value
		}

		if let value = fallback[key] {
			return value
		}

		logger.error("缺少文案：\(key.rawValue, privacy: .public)")
		return key.rawValue
	}

	/// 取文案并替换 `{0}`、`{1}` 占位符。
	///
	/// 不用 `String(format:)`：它受 locale 影响，且参数个数不匹配会抛异常。
	/// 参数不足时残留的占位符会被清空，参数多余时被忽略。
	public func format(_ key: StringKey, _ arguments: [String]) -> String {
		var result = text(key)

		for (index, argument) in arguments.enumerated() {
			result = result.replacingOccurrences(of: "{\(index)}", with: argument)
		}

		// 清掉没有对应参数的占位符，避免界面上出现裸露的 "{1}"。
		for index in 0..<16 {
			result = result.replacingOccurrences(of: "{\(index)}", with: "")
		}

		return result
	}
}

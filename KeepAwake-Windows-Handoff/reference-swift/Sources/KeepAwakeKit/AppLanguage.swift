import Foundation

/// 应用界面语言。
///
/// 与 macOS 系统级本地化（`.lproj`）**无关**：本项目用自建字符串表，
/// 因此运行时切换语言只是"换一个枚举值"，瞬时生效、无需重载资源。
public enum AppLanguage: String, CaseIterable, Sendable {
	/// 英语
	case english = "en"
	/// 日本語
	case japanese = "ja"
	/// 简体中文
	case simplifiedChinese = "zh-Hans"
	/// 繁体中文
	case traditionalChinese = "zh-Hant"

	/// 母语名称。
	///
	/// 语言选择列表**始终显示母语名**，不随 UI 语言变化——
	/// 用户在自己的母语里认字，而不是在当前语言里认字。
	public var nativeName: String {
		switch self {
		case .english: return "English"
		case .japanese: return "日本語"
		case .simplifiedChinese: return "简体中文"
		case .traditionalChinese: return "繁體中文"
		}
	}

	/// 解析实际使用的语言。
	///
	/// 优先级：已保存的设置 > 系统偏好列表 > 英语兜底。
	///
	/// - Parameters:
	///   - preferredLanguages: 系统偏好语言列表（通常是 `Locale.preferredLanguages`）。
	///   - stored: 用户显式选择过的语言；`nil` 表示跟随系统。
	/// - Returns: 实际使用的语言。
	public static func resolve(
		preferredLanguages: [String],
		stored: AppLanguage?
	) -> AppLanguage {
		if let stored {
			return stored
		}

		for tag in preferredLanguages {
			let lowercased = tag.lowercased()

			if lowercased.hasPrefix("zh") {
				// 繁体标记：zh-Hant / zh-TW / zh-HK / zh-MO。
				// 其余 zh-*（zh-Hans / zh-CN / zh-SG）走简体。
				let traditionalMarkers = ["hant", "tw", "hk", "mo"]
				if traditionalMarkers.contains(where: { lowercased.contains($0) }) {
					return .traditionalChinese
				}
				return .simplifiedChinese
			}

			if lowercased.hasPrefix("ja") {
				return .japanese
			}

			if lowercased.hasPrefix("en") {
				return .english
			}
		}

		return .english
	}
}

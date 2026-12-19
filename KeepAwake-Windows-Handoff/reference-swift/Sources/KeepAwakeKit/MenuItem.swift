import Foundation

/// 预设的保持时长。
///
/// **为什么是扁平枚举而不是带关联值的枚举**：本地化后每个预设都必须有确定的
/// 文案键。关联值枚举（`.minutes(Int)`）无法穷举映射到文案表，遇到表外的
/// 数字就只能回退硬编码英文。扁平枚举把"预设集合"封闭起来，杜绝这种情况。
public enum DurationPreset: Equatable, Sendable {
	case minutes10
	case minutes30
	case hours1
	case hours2
	case hours4
	case hours12
	/// 一直保持，无倒计时。
	case indefinitely

	/// 对应的秒数。`.indefinitely` 为 `nil`。
	public var duration: TimeInterval? {
		switch self {
		case .minutes10: return 600
		case .minutes30: return 1800
		case .hours1: return 3600
		case .hours2: return 7200
		case .hours4: return 14400
		case .hours12: return 43200
		case .indefinitely: return nil
		}
	}

	/// 与语言无关的稳定标识符。
	///
	/// 菜单动作 ID 必须跨语言稳定——否则切换语言后 ID 变了，
	/// 点击处理就找不到对应的预设。用时长数值而非文案构造 ID。
	public var stableIdentifier: String {
		switch self {
		case .minutes10: return "10m"
		case .minutes30: return "30m"
		case .hours1: return "1h"
		case .hours2: return "2h"
		case .hours4: return "4h"
		case .hours12: return "12h"
		case .indefinitely: return "indefinitely"
		}
	}

	/// 本地化后的时长文案。
	public func title(language: AppLanguage) -> String {
		let localization = Localization(language: language)

		switch self {
		case .minutes10: return localization.text(.duration10Minutes)
		case .minutes30: return localization.text(.duration30Minutes)
		case .hours1: return localization.text(.duration1Hour)
		case .hours2: return localization.text(.duration2Hours)
		case .hours4: return localization.text(.duration4Hours)
		case .hours12: return localization.text(.duration12Hours)
		case .indefinitely: return localization.text(.durationIndefinitely)
		}
	}

	/// 本应用提供的预设，顺序固定。
	public static let presets: [DurationPreset] = [
		.minutes10,
		.minutes30,
		.hours1,
		.hours2,
		.hours4,
		.hours12,
		.indefinitely
	]
}

/// 菜单项的纯数据模型。
///
/// 抽成纯数据是为了让菜单构建逻辑可以在 `KeepAwakeKit` 中测试，无需 AppKit。
public struct MenuItem: Equatable, Sendable {
	public indirect enum Kind: Equatable, Sendable {
		/// 可点击项。
		case action(id: String, title: String)

		/// 开关项。
		case toggle(id: String, title: String, isOn: Bool)

		/// 单选勾选项（语言选择）。
		case checkable(id: String, title: String, isOn: Bool)

		/// 子菜单。
		case submenu(id: String, title: String, items: [MenuItem])

		/// 只读状态行。
		case info(title: String)

		/// 分隔线。
		case separator
	}

	public var kind: Kind

	/// 该项是否可交互。
	public var isEnabled: Bool

	public init(kind: Kind, isEnabled: Bool = true) {
		self.kind = kind
		self.isEnabled = isEnabled
	}
}

/// 菜单项的标识符，供点击处理使用。
public enum MenuActionID {
	public static let quit = "quit"
	public static let toggleDisplaySleep = "toggleDisplaySleep"
	public static let deactivate = "deactivate"
	public static let help = "help"
	public static let license = "license"

	/// 预设时长项的标识符。与语言无关。
	public static func preset(_ preset: DurationPreset) -> String {
		"preset.\(preset.stableIdentifier)"
	}

	/// 语言项的标识符。与语言无关。
	public static func language(_ language: AppLanguage) -> String {
		"language.\(language.rawValue)"
	}
}

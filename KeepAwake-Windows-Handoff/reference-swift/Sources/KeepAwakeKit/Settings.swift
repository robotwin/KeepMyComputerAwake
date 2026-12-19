import Foundation

/// 用户设置。
public struct Settings: Equatable, Sendable {
	/// 上次选择的时长（秒）。`nil` 表示上次选的是"一直保持"。
	public var lastDuration: TimeInterval?

	/// 是否同时阻止显示器睡眠。
	///
	/// `true` → `AssertionKind.preventDisplaySleep`（屏幕也常亮）
	/// `false` → `AssertionKind.preventSystemSleep`（允许屏幕正常休眠）
	public var keepDisplayAwake: Bool

	/// 界面语言。
	///
	/// `nil` 表示"跟随系统"——首次启动时按 `Locale.preferredLanguages` 推导。
	/// 用户一旦在菜单里手动选择，就写入具体语言，此后固定。
	public var language: AppLanguage?

	/// 默认值。
	public static let `default` = Settings(lastDuration: nil, keepDisplayAwake: true, language: nil)

	/// 该设置对应的断言类型。
	public var assertionKind: AssertionKind {
		keepDisplayAwake ? .preventDisplaySleep : .preventSystemSleep
	}
}

/// 设置的持久化。
public struct SettingsStore {
	/// `UserDefaults` 的 suite 名。
	///
	/// 用 suite 名而非 `.standard`：SwiftPM 裸可执行文件没有 bundle identifier，
	/// `.standard` 会退化到进程名，导致开发态与打包成 `.app` 后的行为不一致。
	public static let suiteName = "com.louisyang.KeepAwake"

	private enum Key {
		static let lastDuration = "lastDuration"
		static let keepDisplayAwake = "keepDisplayAwake"
		static let language = "language"
	}

	// UserDefaults 本身是线程安全的（内部加锁），但它不是 Sendable 类型。
	// 本类型只在主线程使用，因此标注 @MainActor 让编译器替我们保证这一点，
	// 而不是用 @unchecked Sendable 绕过检查。
	@MainActor
	private let defaults: UserDefaults

	/// 初始化。
	///
	/// - Parameter defaults: 存储后端。测试可注入隔离的实例。
	@MainActor
	public init(defaults: UserDefaults? = nil) {
		self.defaults = defaults ?? UserDefaults(suiteName: Self.suiteName) ?? .standard
	}

	/// 读取当前设置。
	@MainActor
	public func load() -> Settings {
		// lastDuration 存的是秒数；用 object(forKey:) 区分"未设置"与"设为 0"。
		let lastDuration: TimeInterval? = defaults.object(forKey: Key.lastDuration) == nil
			? nil
			: defaults.double(forKey: Key.lastDuration)

		let keepDisplayAwake: Bool
		if defaults.object(forKey: Key.keepDisplayAwake) == nil {
			keepDisplayAwake = Settings.default.keepDisplayAwake
		} else {
			keepDisplayAwake = defaults.bool(forKey: Key.keepDisplayAwake)
		}

		// language 存的是语言代码；缺失表示"跟随系统"。
		let language = defaults.string(forKey: Key.language).flatMap(AppLanguage.init(rawValue:))

		return Settings(
			lastDuration: lastDuration,
			keepDisplayAwake: keepDisplayAwake,
			language: language
		)
	}

	/// 保存设置。
	@MainActor
	public func save(_ settings: Settings) {
		if let lastDuration = settings.lastDuration {
			defaults.set(lastDuration, forKey: Key.lastDuration)
		} else {
			defaults.removeObject(forKey: Key.lastDuration)
		}

		defaults.set(settings.keepDisplayAwake, forKey: Key.keepDisplayAwake)

		if let language = settings.language {
			defaults.set(language.rawValue, forKey: Key.language)
		} else {
			defaults.removeObject(forKey: Key.language)
		}
	}
}

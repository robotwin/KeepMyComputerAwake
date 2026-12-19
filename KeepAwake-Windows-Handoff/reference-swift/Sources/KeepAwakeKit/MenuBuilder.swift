import Foundation

/// 根据当前状态构建菜单内容。
///
/// 设计要点：菜单**结构**只依赖三件事——是否处于激活状态、"允许显示器睡眠"
/// 开关的状态、以及当前界面语言；只有顶部那行标题会每秒变化。
///
/// 因此 UI 层可以只构建一次 `NSMenu`，之后每 tick 就地更新标题，
/// 而不必每秒重建整个菜单（重建会导致**已经打开的菜单不刷新**——实测现象）。
public enum MenuBuilder {
	/// 顶部状态行的标题。
	///
	/// - Parameters:
	///   - state: 当前状态。
	///   - language: 当前界面语言。
	/// - Returns: 菜单顶部那一行的文字。
	public static func infoTitle(for state: KeepAwakeState, language: AppLanguage) -> String {
		let localization = Localization(language: language)

		switch state {
		case .inactive:
			return localization.text(.statusIdle)
		case .indefinite:
			return localization.text(.statusIndefinite)
		case let .active(remaining):
			return localization.format(.statusActive, [format(remaining)])
		}
	}

	/// 激活状态下是否显示 "Deactivate"（停止保持唤醒）项。
	///
	/// - Parameter state: 当前状态。
	/// - Returns: 为 `true` 时菜单中出现 "Deactivate"。
	public static func showsDeactivate(for state: KeepAwakeState) -> Bool {
		state.isActive
	}

	/// "Allow display to sleep" 开关的勾选状态。
	///
	/// 开关的语义是"允许显示器睡眠"，因此它与 `keepDisplayAwake` 相反。
	///
	/// - Parameter settings: 当前设置。
	/// - Returns: 开关是否处于勾选状态。
	public static func displaySleepToggleIsOn(for settings: Settings) -> Bool {
		!settings.keepDisplayAwake
	}

	/// 预设时长项，顺序固定。
	public static func presetItems(language: AppLanguage) -> [MenuItem] {
		let localization = Localization(language: language)

		return DurationPreset.presets.map { preset in
			MenuItem(
				kind: .action(
					id: MenuActionID.preset(preset),
					title: localization.format(.keepAwakeFor, [preset.title(language: language)])
				)
			)
		}
	}

	/// 语言子菜单项。
	///
	/// 始终显示**母语名**（English / 日本語 / 简体中文 / 繁體中文），
	/// 当前语言打勾——用户在自己的母语里认字，而不是在当前语言里认字。
	public static func languageItems(current: AppLanguage) -> [MenuItem] {
		AppLanguage.allCases.map { language in
			MenuItem(
				kind: .checkable(
					id: MenuActionID.language(language),
					title: language.nativeName,
					isOn: language == current
				)
			)
		}
	}

	/// 根据当前状态构建完整的菜单项列表。
	///
	/// 这是菜单内容的**唯一事实来源**：UI 层据此构建 `NSMenu`，
	/// 测试也据此断言菜单的完整构成。
	///
	/// - Parameters:
	///   - state: 当前状态。
	///   - settings: 当前设置。
	///   - language: 当前界面语言。
	/// - Returns: 菜单项列表。
	public static func items(
		state: KeepAwakeState,
		settings: Settings,
		language: AppLanguage
	) -> [MenuItem] {
		let localization = Localization(language: language)
		var items: [MenuItem] = []

		// 顶部状态行：激活时显示剩余时间。
		items.append(MenuItem(kind: .info(title: infoTitle(for: state, language: language))))

		items.append(MenuItem(kind: .separator))

		// 激活状态下，顶部提供"停止"入口。
		if showsDeactivate(for: state) {
			items.append(
				MenuItem(kind: .action(id: MenuActionID.deactivate, title: localization.text(.deactivate)))
			)
			items.append(MenuItem(kind: .separator))
		}

		items.append(contentsOf: presetItems(language: language))

		items.append(MenuItem(kind: .separator))
		items.append(
			MenuItem(
				kind: .toggle(
					id: MenuActionID.toggleDisplaySleep,
					title: localization.text(.allowDisplayToSleep),
					isOn: displaySleepToggleIsOn(for: settings)
				)
			)
		)

		items.append(MenuItem(kind: .separator))
		items.append(
			MenuItem(
				kind: .submenu(
					id: MenuActionID.language(.english),
					title: localization.text(.language),
					items: languageItems(current: language)
				)
			)
		)

		items.append(MenuItem(kind: .separator))
		items.append(
			MenuItem(kind: .action(id: MenuActionID.help, title: localization.text(.help)))
		)

		items.append(MenuItem(kind: .separator))
		items.append(
			MenuItem(kind: .action(id: MenuActionID.license, title: localization.text(.licenseAgreement)))
		)

		items.append(MenuItem(kind: .separator))
		items.append(MenuItem(kind: .action(id: MenuActionID.quit, title: localization.text(.quit))))

		return items
	}

	/// 把剩余秒数格式化为 "1h 23m" / "23m 05s" 形式。
	public static func format(_ remaining: TimeInterval) -> String {
		let total = max(0, Int(remaining.rounded(.down)))
		let hours = total / 3600
		let minutes = (total % 3600) / 60
		let seconds = total % 60

		if hours > 0 {
			return "\(hours)h \(String(format: "%02d", minutes))m"
		}

		if minutes > 0 {
			return "\(minutes)m \(String(format: "%02d", seconds))s"
		}

		return "\(seconds)s"
	}
}

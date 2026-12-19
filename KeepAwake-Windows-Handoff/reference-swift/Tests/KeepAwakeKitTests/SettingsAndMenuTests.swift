import Foundation
import Testing
@testable import KeepAwakeKit

@Suite("Settings — 持久化")
@MainActor
struct SettingsTests {
	/// 建立一个隔离的 UserDefaults 实例，避免污染真实偏好。
	private func makeDefaults() -> UserDefaults {
		let suiteName = "com.louisyang.KeepAwakeTests.\(UUID().uuidString)"
		return UserDefaults(suiteName: suiteName)!
	}

	@Test("默认设置")
	func defaults() {
		let store = SettingsStore(defaults: makeDefaults())
		let settings = store.load()

		#expect(settings.lastDuration == nil)
		#expect(settings.keepDisplayAwake == true)
		#expect(settings.language == nil)
	}

	@Test("保存后可读回")
	func roundTrip() {
		let defaults = makeDefaults()
		let store = SettingsStore(defaults: defaults)

		store.save(Settings(lastDuration: 1800, keepDisplayAwake: false))

		let loaded = store.load()
		#expect(loaded.lastDuration == 1800)
		#expect(loaded.keepDisplayAwake == false)
	}

	@Test("lastDuration 为 nil 时写入会被移除")
	func nilDurationIsRemoved() {
		let defaults = makeDefaults()
		let store = SettingsStore(defaults: defaults)

		store.save(Settings(lastDuration: 600, keepDisplayAwake: true))
		store.save(Settings(lastDuration: nil, keepDisplayAwake: true))

		#expect(store.load().lastDuration == nil)
	}

	@Test("keepDisplayAwake 决定断言类型")
	func assertionKindMapping() {
		#expect(Settings(lastDuration: nil, keepDisplayAwake: true).assertionKind == .preventDisplaySleep)
		#expect(Settings(lastDuration: nil, keepDisplayAwake: false).assertionKind == .preventSystemSleep)
	}

	@Test("语言持久化往返，nil 表示跟随系统")
	func languageRoundTrip() {
		let defaults = makeDefaults()
		let store = SettingsStore(defaults: defaults)

		#expect(store.load().language == nil)

		store.save(Settings(lastDuration: nil, keepDisplayAwake: true, language: .traditionalChinese))
		#expect(store.load().language == .traditionalChinese)

		store.save(Settings(lastDuration: nil, keepDisplayAwake: true, language: nil))
		#expect(store.load().language == nil)
	}
}

@Suite("DurationPreset — 预设时长")
struct DurationPresetTests {
	@Test("时长换算正确")
	func durationConversion() {
		#expect(DurationPreset.minutes10.duration == 600)
		#expect(DurationPreset.minutes30.duration == 1800)
		#expect(DurationPreset.hours1.duration == 3600)
		#expect(DurationPreset.hours12.duration == 43200)
		#expect(DurationPreset.indefinitely.duration == nil)
	}

	@Test("英文标题单复数正确")
	func titles() {
		#expect(DurationPreset.minutes30.title(language: .english) == "30 minutes")
		#expect(DurationPreset.hours1.title(language: .english) == "1 hour")
		#expect(DurationPreset.hours2.title(language: .english) == "2 hours")
		#expect(DurationPreset.indefinitely.title(language: .english) == "Indefinitely")
	}

	@Test("各语言标题都被本地化")
	func titlesAreLocalized() {
		#expect(DurationPreset.minutes30.title(language: .japanese) == "30 分")
		#expect(DurationPreset.hours1.title(language: .japanese) == "1 時間")
		#expect(DurationPreset.minutes30.title(language: .simplifiedChinese) == "30 分钟")
		#expect(DurationPreset.hours1.title(language: .simplifiedChinese) == "1 小时")
		#expect(DurationPreset.minutes30.title(language: .traditionalChinese) == "30 分鐘")
		#expect(DurationPreset.hours1.title(language: .traditionalChinese) == "1 小時")
	}

	@Test("稳定标识符与语言无关")
	func stableIdentifiers() {
		#expect(DurationPreset.minutes10.stableIdentifier == "10m")
		#expect(DurationPreset.indefinitely.stableIdentifier == "indefinitely")

		// 同一预设在不同语言下 ID 相同——否则切换语言后点击会失效。
		let identifiers = AppLanguage.allCases.map { _ in
			DurationPreset.presets.map(\.stableIdentifier)
		}
		#expect(identifiers.allSatisfy { $0 == identifiers[0] })
	}

	@Test("预设列表包含规格要求的全部时长")
	func presetsCoverSpec() {
		#expect(DurationPreset.presets.count == 7)

		let durations = DurationPreset.presets.compactMap(\.duration)
		#expect(durations == [600, 1800, 3600, 7200, 14400, 43200])
		#expect(DurationPreset.presets.last == .indefinitely)
	}
}

@Suite("MenuBuilder — 菜单构建")
struct MenuBuilderTests {
	@Test("未激活时顶部显示静态文案")
	func idleMenu() {
		let items = MenuBuilder.items(state: .inactive, settings: .default, language: .english)

		#expect(items.first?.kind == .info(title: "Keep this Mac awake"))
	}

	@Test("激活时顶部显示剩余时间")
	func activeMenuShowsRemaining() {
		let items = MenuBuilder.items(state: .active(remaining: 3661), settings: .default, language: .english)

		#expect(items.first?.kind == .info(title: "Keeping this Mac awake — 1h 01m"))
	}

	@Test("无限时长显示固定文案")
	func indefiniteMenu() {
		let items = MenuBuilder.items(state: .indefinite, settings: .default, language: .english)

		#expect(items.first?.kind == .info(title: "Keeping this Mac awake"))
	}

	@Test("激活时提供 Deactivate 入口")
	func deactivateAppearsWhenActive() {
		let items = MenuBuilder.items(state: .active(remaining: 60), settings: .default, language: .english)

		let hasDeactivate = items.contains { item in
			if case let .action(id, _) = item.kind {
				return id == MenuActionID.deactivate
			}
			return false
		}

		#expect(hasDeactivate)
	}

	@Test("显示开关的 on 状态与 keepDisplayAwake 相反")
	func displaySleepToggleState() {
		let items = MenuBuilder.items(
			state: .inactive,
			settings: Settings(lastDuration: nil, keepDisplayAwake: false),
			language: .english
		)

		let toggle = items.first { item in
			if case .toggle = item.kind {
				return true
			}
			return false
		}

		#expect(toggle?.kind == .toggle(
			id: MenuActionID.toggleDisplaySleep,
			title: "Allow display to sleep",
			isOn: true
		))
	}

	@Test("菜单包含全部预设与退出项")
	func menuContainsAllEntries() {
		let items = MenuBuilder.items(state: .inactive, settings: .default, language: .english)

		for preset in DurationPreset.presets {
			let id = MenuActionID.preset(preset)
			let found = items.contains { item in
				if case let .action(actionID, _) = item.kind {
					return actionID == id
				}
				return false
			}
			#expect(found, "菜单应包含 \(preset.stableIdentifier)")
		}

		let hasQuit = items.contains { item in
			if case let .action(id, _) = item.kind {
				return id == MenuActionID.quit
			}
			return false
		}
		#expect(hasQuit)
	}

	@Test("时间格式化")
	func formatting() {
		#expect(MenuBuilder.format(0) == "0s")
		#expect(MenuBuilder.format(45) == "45s")
		#expect(MenuBuilder.format(65) == "1m 05s")
		#expect(MenuBuilder.format(3600) == "1h 00m")
		#expect(MenuBuilder.format(3661) == "1h 01m")
		#expect(MenuBuilder.format(7380) == "2h 03m")
		#expect(MenuBuilder.format(-5) == "0s")
	}

	@Test("infoTitle 与 items() 的首项保持一致")
	func infoTitleMatchesItems() {
		// UI 层每 tick 只更新顶部标题，菜单其余内容由 items() 构建；
		// 两者必须来自同一来源，否则会出现两套不一致的文案。
		for language in AppLanguage.allCases {
			for state in [KeepAwakeState.inactive, .indefinite, .active(remaining: 125)] {
				let items = MenuBuilder.items(state: state, settings: .default, language: language)
				#expect(
					items.first?.kind == .info(title: MenuBuilder.infoTitle(for: state, language: language))
				)
			}
		}
	}

	@Test("showsDeactivate 只在激活状态下为 true")
	func deactivateVisibility() {
		#expect(MenuBuilder.showsDeactivate(for: .inactive) == false)
		#expect(MenuBuilder.showsDeactivate(for: .indefinite) == true)
		#expect(MenuBuilder.showsDeactivate(for: .active(remaining: 60)) == true)
	}

	@Test("displaySleepToggleIsOn 与 keepDisplayAwake 相反")
	func displaySleepToggleStateAccessor() {
		#expect(MenuBuilder.displaySleepToggleIsOn(for: Settings.default) == false)
		#expect(
			MenuBuilder.displaySleepToggleIsOn(
				for: Settings(lastDuration: nil, keepDisplayAwake: false)
			) == true
		)
	}

	@Test("presetItems 覆盖全部预设且顺序固定")
	func presetItemsCoverAllPresets() {
		let items = MenuBuilder.presetItems(language: .english)
		#expect(items.count == DurationPreset.presets.count)

		for (item, preset) in zip(items, DurationPreset.presets) {
			#expect(item.kind == .action(
				id: MenuActionID.preset(preset),
				title: "Keep awake for " + preset.title(language: .english)
			))
		}
	}
}

@Suite("菜单本地化 — 语言子菜单")
struct LocalizedMenuTests {
	@Test("语言子菜单含四种语言，当前语言打勾")
	func languageSubmenu() {
		let items = MenuBuilder.languageItems(current: .japanese)
		#expect(items.count == 4)

		let onStates = items.compactMap { item -> Bool? in
			guard case .checkable(_, _, let isOn) = item.kind else { return nil }
			return isOn
		}
		#expect(onStates == [false, true, false, false])

		#expect(items[0].kind == .checkable(id: MenuActionID.language(.english), title: "English", isOn: false))
		#expect(items[1].kind == .checkable(id: MenuActionID.language(.japanese), title: "日本語", isOn: true))
		#expect(items[2].kind == .checkable(id: MenuActionID.language(.simplifiedChinese), title: "简体中文", isOn: false))
		#expect(items[3].kind == .checkable(id: MenuActionID.language(.traditionalChinese), title: "繁體中文", isOn: false))
	}

	@Test("菜单结构不随语言改变，仅文案变化")
	func structureIsLanguageIndependent() {
		var referenceCount: Int?

		for language in AppLanguage.allCases {
			let items = MenuBuilder.items(state: .inactive, settings: .default, language: language)
			if let referenceCount {
				#expect(items.count == referenceCount, "\(language.rawValue) 的菜单项数与英语不一致")
			} else {
				referenceCount = items.count
			}
		}

		#expect(referenceCount == 19)
	}

	@Test("菜单包含帮助与协议项")
	func containsHelpAndLicense() {
		let items = MenuBuilder.items(state: .inactive, settings: .default, language: .english)
		let ids = items.compactMap { item -> String? in
			switch item.kind {
			case .action(let id, _): return id
			default: return nil
			}
		}
		#expect(ids.contains(MenuActionID.help))
		#expect(ids.contains(MenuActionID.license))
		#expect(ids.contains(MenuActionID.quit))
	}

	@Test("菜单动作 ID 跨语言稳定")
	func actionIDsAreStableAcrossLanguages() {
		func ids(_ items: [MenuItem]) -> [String] {
			items.compactMap { item in
				switch item.kind {
				case .action(let id, _): return id
				case .toggle(let id, _, _): return id
				case .checkable(let id, _, _): return id
				case .submenu(let id, _, _): return id
				default: return nil
				}
			}
		}

		let english = MenuBuilder.items(state: .inactive, settings: .default, language: .english)
		let japanese = MenuBuilder.items(state: .inactive, settings: .default, language: .japanese)

		#expect(ids(english) == ids(japanese))
	}

	@Test("切换语言后菜单文案整体改变")
	func titlesChangeWithLanguage() {
		func titles(_ language: AppLanguage) -> [String] {
			MenuBuilder.items(state: .inactive, settings: .default, language: language)
				.compactMap { item in
					switch item.kind {
					case .info(let title): return title
					case .action(_, let title): return title
					case .toggle(_, let title, _): return title
					case .submenu(_, let title, _): return title
					default: return nil
					}
				}
		}

		let english = titles(.english)
		let japanese = titles(.japanese)
		let simplified = titles(.simplifiedChinese)

		#expect(english.contains("Keep awake for 10 minutes"))
		#expect(japanese.contains("10 分だけスリープを抑止"))
		#expect(simplified.contains("保持唤醒 10 分钟"))

		// 三种语言的菜单文案两两不相交——确认文案真的换了，而不是只换了一部分。
		#expect(Set(english).isDisjoint(with: Set(japanese)))
		#expect(Set(english).isDisjoint(with: Set(simplified)))
		#expect(Set(japanese).isDisjoint(with: Set(simplified)))

		// 每种语言的菜单文案数量一致（结构没变）。
		#expect(english.count == japanese.count)
		#expect(english.count == simplified.count)
	}

	@Test("语言子菜单在菜单中存在且标题正确")
	func languageSubmenuInMenu() {
		let items = MenuBuilder.items(state: .inactive, settings: .default, language: .simplifiedChinese)

		let submenu = items.first { item in
			if case .submenu = item.kind { return true }
			return false
		}

		guard case let .submenu(_, title, children) = submenu?.kind else {
			#expect(Bool(false), "菜单应包含语言子菜单")
			return
		}

		#expect(title == "语言")
		#expect(children.count == 4)
	}
}

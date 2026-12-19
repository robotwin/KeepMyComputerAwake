import Foundation
import Testing

@testable import KeepAwakeKit

@Suite("License — 协议文本与接受状态")
@MainActor
struct LicenseTests {
	@Test("四种语言的协议文本都非空且含版权行")
	func textsArePresent() {
		for language in AppLanguage.allCases {
			let text = License.text(for: language)
			#expect(!text.isEmpty, "\(language.rawValue) 协议文本为空")
			#expect(text.contains(License.copyrightHolder), "\(language.rawValue) 协议缺版权行")
		}
	}

	@Test("英文文本是 MIT 许可的规范原文")
	func englishIsCanonicalMIT() {
		let text = License.text(for: .english)
		#expect(text.contains("MIT License"))
		#expect(text.contains("Permission is hereby granted, free of charge"))
		#expect(text.contains("THE SOFTWARE IS PROVIDED \"AS IS\""))
	}

	@Test("译文保留授权段与免责段的完整语义")
	func translationsKeepBothClauses() {
		for language in [AppLanguage.japanese, .simplifiedChinese, .traditionalChinese] {
			let text = License.text(for: language)
			#expect(text.contains(License.copyrightHolder), "\(language.rawValue) 缺版权行")
			#expect(text.contains("現状のまま") || text.contains("现状") || text.contains("現狀"),
					"\(language.rawValue) 缺免责段")
		}
	}

	@Test("未接受时需要征求同意")
	func needsAcceptanceWhenEmpty() {
		let defaults = UserDefaults(suiteName: "keepawake-test-license-\(UUID().uuidString)")!
		let store = LicenseAcceptanceStore(defaults: defaults)
		#expect(store.needsAcceptance())
		#expect(store.acceptedVersion() == nil)
	}

	@Test("接受后状态持久化，版本一致则不再征求")
	func acceptanceRoundTrip() {
		let suite = "keepawake-test-license-\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		let store = LicenseAcceptanceStore(defaults: defaults)

		let moment = Date(timeIntervalSince1970: 1_700_000_000)
		store.recordAcceptance(at: moment)

		#expect(store.acceptedVersion() == License.version)
		#expect(store.acceptedAt() == moment)
		#expect(!store.needsAcceptance())

		// 换一个实例读同一个 suite，状态仍在。
		let reopened = LicenseAcceptanceStore(defaults: UserDefaults(suiteName: suite)!)
		#expect(!reopened.needsAcceptance())
	}

	@Test("协议版本变化后需要重新征求同意")
	func versionChangeTriggersReacceptance() {
		let defaults = UserDefaults(suiteName: "keepawake-test-license-\(UUID().uuidString)")!
		defaults.set("0", forKey: "acceptedLicenseVersion")
		let store = LicenseAcceptanceStore(defaults: defaults)
		#expect(store.needsAcceptance())
	}
}

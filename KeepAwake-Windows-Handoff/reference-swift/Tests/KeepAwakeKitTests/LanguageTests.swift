import Foundation
import Testing

@testable import KeepAwakeKit

@Suite("AppLanguage — 语言模型")
struct LanguageTests {
	@Test("母语名固定，不随 UI 语言变化")
	func nativeNames() {
		#expect(AppLanguage.english.nativeName == "English")
		#expect(AppLanguage.japanese.nativeName == "日本語")
		#expect(AppLanguage.simplifiedChinese.nativeName == "简体中文")
		#expect(AppLanguage.traditionalChinese.nativeName == "繁體中文")
	}

	@Test("已保存的语言优先于系统偏好")
	func storedWins() {
		let resolved = AppLanguage.resolve(
			preferredLanguages: ["ja-JP"],
			stored: .traditionalChinese
		)
		#expect(resolved == .traditionalChinese)
	}

	@Test("未保存时按系统偏好推导")
	func resolvesFromSystem() {
		#expect(AppLanguage.resolve(preferredLanguages: ["zh-Hans-CN"], stored: nil) == .simplifiedChinese)
		#expect(AppLanguage.resolve(preferredLanguages: ["zh-CN"], stored: nil) == .simplifiedChinese)
		#expect(AppLanguage.resolve(preferredLanguages: ["zh-Hant-TW"], stored: nil) == .traditionalChinese)
		#expect(AppLanguage.resolve(preferredLanguages: ["zh-TW"], stored: nil) == .traditionalChinese)
		#expect(AppLanguage.resolve(preferredLanguages: ["zh-HK"], stored: nil) == .traditionalChinese)
		#expect(AppLanguage.resolve(preferredLanguages: ["ja-JP"], stored: nil) == .japanese)
		#expect(AppLanguage.resolve(preferredLanguages: ["en-US"], stored: nil) == .english)
	}

	@Test("按偏好列表顺序取第一个匹配项")
	func respectsPreferenceOrder() {
		#expect(AppLanguage.resolve(preferredLanguages: ["ja-JP", "en-US"], stored: nil) == .japanese)
		#expect(AppLanguage.resolve(preferredLanguages: ["en-US", "ja-JP"], stored: nil) == .english)
	}

	@Test("无匹配时回退英语")
	func fallsBackToEnglish() {
		#expect(AppLanguage.resolve(preferredLanguages: ["fr-FR", "de-DE"], stored: nil) == .english)
		#expect(AppLanguage.resolve(preferredLanguages: [], stored: nil) == .english)
	}

	@Test("四种语言的 rawValue 互不相同且可往返")
	func rawValues() {
		#expect(Set(AppLanguage.allCases.map(\.rawValue)).count == 4)
		for language in AppLanguage.allCases {
			#expect(AppLanguage(rawValue: language.rawValue) == language)
		}
	}
}

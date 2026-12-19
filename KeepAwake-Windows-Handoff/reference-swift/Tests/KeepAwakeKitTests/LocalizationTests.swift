import Foundation
import Testing

@testable import KeepAwakeKit

@Suite("Localization — 四语言字符串表")
struct LocalizationTests {
	/// 提取文本中的 `{0}`、`{1}` 形式的占位符序号。
	private func placeholders(_ text: String) -> Set<String> {
		var result: Set<String> = []
		var current = ""
		var inside = false

		for character in text {
			if character == "{" {
				inside = true
				current = ""
			} else if character == "}" {
				if inside, !current.isEmpty, current.allSatisfy(\.isNumber) {
					result.insert(current)
				}
				inside = false
				current = ""
			} else if inside {
				current.append(character)
			}
		}

		return result
	}

	@Test("四种语言都覆盖全部文案键")
	func allKeysCovered() {
		for language in AppLanguage.allCases {
			let localization = Localization(language: language)
			for key in StringKey.allCases {
				let value = localization.text(key)
				#expect(!value.isEmpty, "\(language.rawValue) 缺少 \(key.rawValue)")
				#expect(value != key.rawValue, "\(language.rawValue) 的 \(key.rawValue) 回退成了 key 本身")
			}
		}
	}

	@Test("同一文案键在各语言中的占位符序号集合一致")
	func placeholderArityMatches() {
		for key in StringKey.allCases {
			var reference: Set<String>?

			for language in AppLanguage.allCases {
				let value = Localization(language: language).text(key)
				let found = placeholders(value)

				if let reference {
					#expect(
						found == reference,
						"\(key.rawValue) 在 \(language.rawValue) 的占位符与英语不一致"
					)
				} else {
					reference = found
				}
			}
		}
	}

	@Test("format 正确替换占位符")
	func formatSubstitutes() {
		let localization = Localization(language: .english)
		let title = localization.format(.statusActive, ["23m 05s"])
		#expect(title.contains("23m 05s"))
		#expect(!title.contains("{0}"))
	}

	@Test("参数不足时残留占位符被清除")
	func formatClearsLeftovers() {
		let localization = Localization(language: .english)
		let title = localization.format(.statusActive, [])
		#expect(!title.contains("{"))
		#expect(!title.contains("}"))
	}

	@Test("参数多余时被忽略")
	func formatIgnoresExtraArguments() {
		let localization = Localization(language: .english)
		let title = localization.format(.statusIdle, ["a", "b", "c"])
		#expect(title == Localization(language: .english).text(.statusIdle))
	}

	@Test("各语言的时长文案互不相同（确认真的做了本地化）")
	func durationsAreLocalized() {
		#expect(Localization(language: .english).text(.duration10Minutes) == "10 minutes")
		#expect(Localization(language: .japanese).text(.duration10Minutes) == "10 分")
		#expect(Localization(language: .simplifiedChinese).text(.duration10Minutes) == "10 分钟")
		#expect(Localization(language: .traditionalChinese).text(.duration10Minutes) == "10 分鐘")
	}

	@Test("英文为兜底语言：缺失键回退英语")
	func fallsBackToEnglish() {
		let fallback = Localization.text(.statusIdle, in: [:], fallback: [.statusIdle: "Only English"])
		#expect(fallback == "Only English")

		// 连兜底都没有时返回 key 原文，不崩溃。
		let missing = Localization.text(.statusIdle, in: [:], fallback: [:])
		#expect(missing == StringKey.statusIdle.rawValue)
	}
}

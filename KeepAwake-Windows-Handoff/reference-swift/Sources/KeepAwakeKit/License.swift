import Foundation

/// 软件许可协议。
///
/// 协议采用 MIT License：短、宽泛、允许自由使用与再分发。
/// 协议版本**独立于应用版本**——只有协议文本本身变更时才递增。
public enum License {
	/// 协议版本。协议文本变更时递增，会触发重新征求同意。
	public static let version = "1"

	/// 版权署名。
	public static let copyrightHolder = "Louis Yang"

	/// 版权年份。
	public static let copyrightYear = "2026"

	/// 协议全文。
	public static func text(for language: AppLanguage) -> String {
		switch language {
		case .english: return english
		case .japanese: return japanese
		case .simplifiedChinese: return simplifiedChinese
		case .traditionalChinese: return traditionalChinese
		}
	}

	private static var header: String {
		"Copyright (c) \(copyrightYear) \(copyrightHolder)"
	}

	private static var english: String {
		"""
		MIT License

		\(header)

		Permission is hereby granted, free of charge, to any person obtaining a copy
		of this software and associated documentation files (the "Software"), to deal
		in the Software without restriction, including without limitation the rights
		to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
		copies of the Software, and to permit persons to whom the Software is
		furnished to do so, subject to the following conditions:

		The above copyright notice and this permission notice shall be included in all
		copies or substantial portions of the Software.

		THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
		IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
		FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
		AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
		LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
		OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
		SOFTWARE.
		"""
	}

	private static var japanese: String {
		"""
		MIT ライセンス

		\(header)

		本ソフトウェアおよび関連する文書ファイル（以下「ソフトウェア」という）のコピーを
		取得した者は、本ソフトウェアを制限なく使用、コピー、変更、統合、公開、配布、
		サブレライセンスすること、および本ソフトウェアを頒布する者に上記の版権を許す
		ことができます。

		上記の著作権表示およびこの許可表示は、本ソフトウェアのすべてのコピーまたは
		実質的な部分に含めるものとします。

		本ソフトウェアは「現状のまま」で提供されます。明示的または黙示的な保証
		（商品性、特定目的への適合性その他の保証を含む）は、作者および著作権保持者
		によって一切提供されません。作者および著作権保持者は、本ソフトウェアの使用
		またはそれ以外の使用に起因して生じた損害について、一切責任を負わないもの
		とします。

		（本翻訳は公式ではなく、英語版が正となります。）
		"""
	}

	private static var simplifiedChinese: String {
		"""
		MIT 许可证

		\(header)

		本软件特此免费授予许可获得本软件及其相关文档副本（“本软件”）的任何个人，
		允许其不受限制地处理本软件，包括但不限于使用、复制、修改、合并、发布、
		分发、再许可和/或销售本软件的副本，并允许其向分发本软件的人提供上述权利，
		但须遵守以下条件：

		上述版权声明和本许可声明应包含在本软件的所有副本或实质性部分中。

		本软件按“现状”提供，不带任何类型的明示或暗示保证，包括但不限于对适销性、
		特定用途适用性和不侵权的保证。在任何情况下，作者或版权所有者均不对任何
		索赔、损害赔偿或其他责任承担任何责任，无论该责任因本软件或其他原因引起，
		也无论基于合同、侵权或其他行为。

		（本译文非官方，以英文原文为准。）
		"""
	}

	private static var traditionalChinese: String {
		"""
		MIT 授權條款

		\(header)

		本軟體特此免費授權取得本軟體及其相關文件副本（「本軟體」）的任何個人，
		允許其不受限制地處理本軟體，包括但不限於使用、複製、修改、合併、發佈、
		分發、再授權及銷售本軟體的副本，並允許其向分發本軟體的人提供上述權利，
		但須遵守以下條件：

		上述版權宣告及本授權宣告應包含在本軟體的所有副本或實質性部分中。

		本軟體按「現狀」提供，不帶任何形式的明示或默示保證，包括但不限於對適銷性、
		特定用途適用性及不侵權的保證。在任何情況下，作者或版權所有者均不對任何
		索償、損害賠償或其他責任承擔任何責任，無論該等責任因本軟體或其他原因引起，
		亦無論基於合約、侵權或其他行為。

		（本譯文非官方，以英文原文為準。）
		"""
	}
}

/// 软件许可协议的接受状态存储。
///
/// 与 `SettingsStore` 共用同一个 UserDefaults suite，但**语义独立**：
/// 设置是用户偏好，协议接受状态是合规记录。
@MainActor
public final class LicenseAcceptanceStore {
	private enum Key {
		static let acceptedVersion = "acceptedLicenseVersion"
		static let acceptedAt = "acceptedLicenseAt"
	}

	// UserDefaults 本身是线程安全的（内部加锁），但它不是 Sendable 类型。
	// 本类型只在主线程使用，因此标注 @MainActor 让编译器替我们保证这一点。
	private let defaults: UserDefaults

	/// 初始化。
	///
	/// - Parameter defaults: 存储后端。测试可注入隔离的实例。
	public init(defaults: UserDefaults? = nil) {
		self.defaults = defaults ?? UserDefaults(suiteName: SettingsStore.suiteName) ?? .standard
	}

	/// 是否还需要征求用户同意。
	///
	/// 协议版本与已接受版本不一致时返回 `true`——协议文本变更后需要重新确认。
	public func needsAcceptance() -> Bool {
		acceptedVersion() != License.version
	}

	/// 已接受的协议版本；从未接受过则返回 `nil`。
	public func acceptedVersion() -> String? {
		defaults.string(forKey: Key.acceptedVersion)
	}

	/// 接受时间；从未接受过则返回 `nil`。
	public func acceptedAt() -> Date? {
		defaults.object(forKey: Key.acceptedAt) as? Date
	}

	/// 记录一次接受。
	public func recordAcceptance(at date: Date = Date()) {
		defaults.set(License.version, forKey: Key.acceptedVersion)
		defaults.set(date, forKey: Key.acceptedAt)
	}
}

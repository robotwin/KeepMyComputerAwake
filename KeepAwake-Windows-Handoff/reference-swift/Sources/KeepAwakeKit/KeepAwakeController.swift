import Foundation

/// 应用状态。
public enum KeepAwakeState: Equatable, Sendable {
	/// 未保持唤醒。
	case inactive

	/// 正在保持唤醒，剩余 `remaining` 秒。
	case active(remaining: TimeInterval)

	/// 一直保持唤醒，无倒计时。
	case indefinite

	/// 是否处于激活状态。
	public var isActive: Bool {
		self != .inactive
	}

	/// 剩余秒数。`.inactive` 为 0，`.indefinite` 为 `nil`（无倒计时）。
	public var remaining: TimeInterval? {
		switch self {
		case .inactive:
			0
		case let .active(remaining):
			remaining
		case .indefinite:
			nil
		}
	}
}

/// 电源断言的创建抽象，便于测试注入。
public protocol PowerAssertionFactory: Sendable {
	func makeAssertion(kind: AssertionKind, name: String) throws -> any PowerAssertionHandle
}

/// 默认工厂：直接调用 IOKit。
public struct SystemPowerAssertionFactory: PowerAssertionFactory {
	public init() {}

	public func makeAssertion(kind: AssertionKind, name: String) throws -> any PowerAssertionHandle {
		try PowerAssertion.create(kind: kind, name: name)
	}
}

/// 保持唤醒的控制器。
///
/// **核心不变量**：电源断言与倒计时器**必须成对**创建与释放。任何一条退出路径
/// 都不得留下活跃断言——否则用户的 Mac 会被永久保持唤醒且无法自动睡眠。
public final class KeepAwakeController {
	/// 断言名称，显示在 `pmset -g assertions` 中。
	public static let assertionName = "KeepAwake is keeping your Mac awake"

	private let assertionFactory: any PowerAssertionFactory
	private let countdown: any CountdownTimer

	private var assertion: (any PowerAssertionHandle)?

	/// 当前状态。
	public private(set) var state: KeepAwakeState = .inactive

	/// 状态变化回调。
	public var onStateChange: ((KeepAwakeState) -> Void)?

	/// 发生错误时的回调（例如内核拒绝断言）。
	public var onError: ((Error) -> Void)?

	/// 初始化。
	///
	/// - Parameters:
	///   - assertionFactory: 断言创建工厂，测试可注入。
	///   - countdown: 倒计时器，测试可注入。
	public init(
		assertionFactory: any PowerAssertionFactory = SystemPowerAssertionFactory(),
		countdown: any CountdownTimer
	) {
		self.assertionFactory = assertionFactory
		self.countdown = countdown

		countdown.onTick = { [weak self] remaining in
			self?.handleTick(remaining)
		}

		countdown.onFinish = { [weak self] in
			self?.handleFinish()
		}
	}

	/// 开始保持唤醒。
	///
	/// - Parameter duration: 保持时长（秒）。传 `nil` 表示一直保持。
	public func activate(duration: TimeInterval?, kind: AssertionKind = .preventDisplaySleep) {
		// 重入保护：先完整清理上一轮状态，避免出现两个断言或残留计时器。
		deactivate()

		do {
			assertion = try assertionFactory.makeAssertion(kind: kind, name: Self.assertionName)
		} catch {
			assertion = nil
			state = .inactive
			onStateChange?(.inactive)
			onError?(error)
			return
		}

		guard let duration else {
			state = .indefinite
			onStateChange?(.indefinite)
			return
		}

		guard duration > 0 else {
			// 时长为 0 没有"保持"的意义：不能进入 active 状态，
			// 否则会出现"状态显示在保持唤醒、实际却没有断言"的矛盾态
			//（countdown.start(0) 会同步回调 onFinish，把刚建的断言释放掉）。
			assertion?.release()
			assertion = nil
			state = .inactive
			onStateChange?(.inactive)
			return
		}

		countdown.start(duration: duration)
		state = .active(remaining: duration)
		onStateChange?(.active(remaining: duration))
	}

	/// 停止保持唤醒，释放断言与计时器。
	public func deactivate() {
		// 顺序很重要：先取消计时器，避免 tick 回调在断言释放后仍访问状态。
		countdown.cancel()
		assertion?.release()
		assertion = nil

		guard state.isActive else {
			return
		}

		state = .inactive
		onStateChange?(.inactive)
	}

	/// 唤醒系统后调用，立即刷新剩余时间。
	public func refresh() {
		countdown.refresh()
	}

	/// 更换当前生效的断言类型，**不打断倒计时**。
	///
	/// 用于菜单里的"允许显示器睡眠"开关：用户在保持唤醒期间切换时，
	/// 正在生效的断言类型必须立即跟着变——否则菜单上的勾选状态
	/// 会与实际生效的断言不一致（菜单说"允许屏幕休眠"，实际却在阻止屏幕休眠）。
	///
	/// 实现上**先申请新断言、成功后再释放旧断言**：任何时刻都至少持有一个
	/// 有效断言，既不会出现空窗期，也不会因申请失败而丢失原有的保护。
	///
	/// - Parameter kind: 新的断言类型。
	public func updateAssertionKind(_ kind: AssertionKind) {
		// 未激活时没有断言可换；下一次 activate 自然会使用新的类型。
		guard state.isActive, let existing = assertion else {
			return
		}

		do {
			let replacement = try assertionFactory.makeAssertion(kind: kind, name: Self.assertionName)
			existing.release()
			assertion = replacement
		} catch {
			// 保留旧断言继续生效，同时上报错误。
			onError?(error)
		}
	}

	private func handleTick(_ remaining: TimeInterval) {
		guard case .active = state else {
			return
		}

		state = .active(remaining: remaining)
		onStateChange?(state)
	}

	private func handleFinish() {
		// 倒计时归零：释放断言，状态回到 inactive。
		assertion?.release()
		assertion = nil
		state = .inactive
		onStateChange?(.inactive)
	}
}

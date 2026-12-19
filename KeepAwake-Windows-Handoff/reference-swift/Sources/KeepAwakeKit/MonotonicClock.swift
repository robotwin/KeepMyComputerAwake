import Foundation

/// 单调时钟抽象。
///
/// 抽成协议有两个原因：
///
/// 1. **可测试**：测试可以注入可控时钟，无需真实等待。
/// 2. **语义明确**：Swift 有两个名字容易误导的时钟，语义恰好相反：
///    - `ContinuousClock` —— Apple 文档："always increments and does **not stop**
///      incrementing while the system is asleep"，即**包含**睡眠时间。
///    - `SuspendingClock` —— Apple 文档："always increments but **stops**
///      incrementing while the system is asleep"，即**排除**睡眠时间。
///
///    本应用要求"系统睡眠期间倒计时暂停"（睡眠时"保持唤醒"本无意义），
///    因此必须使用 `SuspendingClock` 语义。
public protocol MonotonicClock: Sendable {
	/// 距某个任意固定参考点的秒数。
	///
	/// 该值必须**单调递增**，且不受用户修改系统时间影响。
	func secondsSinceReference() -> Double
}

/// 基于 `SuspendingClock` 的真实时钟。
///
/// 系统睡眠期间 `SuspendingClock` 停止递增，因此用它计算的剩余时间在睡眠中
/// 自动保持不变——这正是"睡眠即暂停"的物理基础，无需任何补偿算术。
///
/// **实现要点**：不能用 `SuspendingClock.now.duration(to: .now)` 求"距参考点的秒数"——
/// 那量到的是两次求值之间的间隔（纳秒级），不是距参考点的时长。
/// 正确做法是持有一个**固定的参考 instant**，用差值计算经过的时间。
public struct SuspendingMonotonicClock: MonotonicClock {
	/// 进程级共享的参考原点。
	///
	/// 用 `static let` 而非每次 `init` 捕获，是为了让**所有实例共享同一原点**，
	/// 否则不同 `Countdown` 算出的 deadline 分属不同原点、彼此不可比。
	private static let origin = Origin()

	/// 参考原点：`SuspendingClock` instant + 一个量级锚点。
	private struct Origin: Sendable {
		/// 首次使用时捕获的 `SuspendingClock` instant。
		let instant: SuspendingClock.Instant

		/// 量级锚点：与 `CLOCK_UPTIME_RAW` 同源的"开机以来未睡眠秒数"。
		///
		/// 它**只决定数值的绝对量级**（让 `secondsSinceReference()` 返回
		/// 开机以来的秒数，而非"进程启动以来的秒数"），
		/// 真正的时间推进全部来自 `SuspendingClock` 的差值，
		/// 因此即使锚点与 `SuspendingClock` 存在常数偏差，也不影响任何计算。
		let uptimeAnchor: Double

		init() {
			instant = .now
			uptimeAnchor = ProcessInfo.processInfo.systemUptime
		}
	}

	public init() {}

	public func secondsSinceReference() -> Double {
		let elapsed = Self.origin.instant.duration(to: .now)
		return Self.origin.uptimeAnchor + elapsed.secondsAndAttosecondsToDouble
	}
}

extension Duration {
	/// 转换为 `Double` 秒，保留亚秒精度。
	var secondsAndAttosecondsToDouble: Double {
		let components = self.components
		return Double(components.seconds) + Double(components.attoseconds) / 1e18
	}
}

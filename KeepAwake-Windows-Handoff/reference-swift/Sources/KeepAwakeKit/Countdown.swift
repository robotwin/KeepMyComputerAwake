import Foundation

/// 倒计时器。
public protocol CountdownTimer: AnyObject {
	/// 剩余秒数。倒计时未启动时为 0。
	var remaining: TimeInterval { get }

	/// 开始倒计时。重复调用会以新时长重新开始。
	func start(duration: TimeInterval)

	/// 取消倒计时。
	func cancel()

	/// 立即按当前时钟重算一次并回调。
	///
	/// 系统唤醒后调用，可让 UI 立刻显示正确的剩余时间。
	func refresh()

	/// 每秒回调一次，参数为剩余秒数。
	var onTick: ((TimeInterval) -> Void)? { get set }

	/// 倒计时归零时回调一次。
	var onFinish: (() -> Void)? { get set }
}

/// 基于单调时钟的倒计时器。
///
/// **关键实现约束**：剩余时间始终由 `deadline − 当前时钟` 计算，
/// 而**不是**"每次 tick 减 1 秒"的累减式。
///
/// 原因：系统睡眠期间 `DispatchSourceTimer` 不会触发。累减式会因此丢失睡眠
/// 时长，导致唤醒后剩余时间偏大。用 deadline 差值计算则天然正确——因为
/// `SuspendingClock` 在睡眠期间本身也停走，两者恰好抵消。
public final class Countdown: CountdownTimer {
	private let clock: any MonotonicClock
	private let queue: DispatchQueue

	/// 归零时刻（相对同一参考点）。
	private var deadline: Double?

	private var timer: DispatchSourceTimer?

	public var onTick: ((TimeInterval) -> Void)?
	public var onFinish: (() -> Void)?

	/// - Parameters:
	///   - clock: 时钟来源。测试可注入可控时钟。
	///   - queue: tick 回调所在队列。默认在主队列，保证 UI 更新线程安全。
	public init(clock: any MonotonicClock = SuspendingMonotonicClock(), queue: DispatchQueue = .main) {
		self.clock = clock
		self.queue = queue
	}

	deinit {
		timer?.cancel()
	}

	public var remaining: TimeInterval {
		guard let deadline else {
			return 0
		}

		return max(0, deadline - clock.secondsSinceReference())
	}

	public func start(duration: TimeInterval) {
		cancel()

		let duration = max(0, duration)
		guard duration > 0 else {
			onTick?(0)
			onFinish?()
			return
		}

		deadline = clock.secondsSinceReference() + duration

		let timer = DispatchSource.makeTimerSource(queue: queue)
		timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(100))
		timer.setEventHandler { [weak self] in
			self?.tick()
		}
		timer.resume()
		self.timer = timer

		onTick?(remaining)
	}

	public func cancel() {
		timer?.cancel()
		timer = nil
		deadline = nil
	}

	/// 立即按当前时钟重算一次并回调。
	///
	/// 系统唤醒后调用，可让 UI 立刻显示正确的剩余时间。
	public func refresh() {
		guard deadline != nil else {
			return
		}

		tick()
	}

	private func tick() {
		guard deadline != nil else {
			return
		}

		let remaining = self.remaining

		if remaining <= 0 {
			cancel()
			onTick?(0)
			onFinish?()
			return
		}

		onTick?(remaining)
	}
}

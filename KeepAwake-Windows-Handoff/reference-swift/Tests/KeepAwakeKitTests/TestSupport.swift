import Foundation
import Testing
@testable import KeepAwakeKit

/// 可控的测试时钟。
final class ManualClock: MonotonicClock, @unchecked Sendable {
	private let lock = NSLock()
	private var now: Double

	init(now: Double = 0) {
		self.now = now
	}

	func secondsSinceReference() -> Double {
		lock.lock()
		defer { lock.unlock() }
		return now
	}

	/// 推进时钟。
	func advance(_ seconds: Double) {
		lock.lock()
		defer { lock.unlock() }
		now += seconds
	}
}

/// 可控的测试倒计时器：不会真的等待，由测试显式驱动 tick。
final class ManualCountdown: CountdownTimer, @unchecked Sendable {
	private let lock = NSLock()
	private var deadline: Double?
	private let clock: ManualClock

	var onTick: ((TimeInterval) -> Void)?
	var onFinish: (() -> Void)?

	init(clock: ManualClock) {
		self.clock = clock
	}

	/// 未加锁的剩余时间计算。调用方必须已持有 `lock`。
	private var remainingLocked: TimeInterval {
		guard let deadline else { return 0 }
		return max(0, deadline - clock.secondsSinceReference())
	}

	var remaining: TimeInterval {
		lock.lock()
		defer { lock.unlock() }
		return remainingLocked
	}

	func start(duration: TimeInterval) {
		guard duration > 0 else {
			lock.lock()
			deadline = nil
			lock.unlock()
			onTick?(0)
			onFinish?()
			return
		}

		lock.lock()
		deadline = clock.secondsSinceReference() + duration
		let current = remainingLocked
		lock.unlock()

		onTick?(current)
	}

	func cancel() {
		lock.lock()
		deadline = nil
		lock.unlock()
	}

	func refresh() {
		tick()
	}

	/// 模拟一次 tick：按当前时钟重算剩余时间。
	func tick() {
		lock.lock()
		guard deadline != nil else {
			lock.unlock()
			return
		}

		let current = remainingLocked

		if current <= 0 {
			deadline = nil
			lock.unlock()
			onTick?(0)
			onFinish?()
			return
		}

		lock.unlock()
		onTick?(current)
	}
}

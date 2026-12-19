import Foundation
import Testing
@testable import KeepAwakeKit

@Suite("Countdown — deadline 语义")
struct CountdownTests {
	@Test("剩余时间由 deadline 减去当前时钟得出，而非累减")
	func remainingUsesDeadlineNotAccumulation() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		countdown.start(duration: 60)

		#expect(countdown.remaining == 60)

		// 推进 10 秒后，剩余应为 50 —— 无论中间 tick 了多少次。
		clock.advance(10)
		#expect(countdown.remaining == 50)

		// 关键：再推进 10 秒但**不经过任何 tick**，剩余仍应是 40。
		// 累减式实现会错误地保持 50。
		clock.advance(10)
		#expect(countdown.remaining == 40)
	}

	@Test("睡眠期间时钟停走时，剩余时间自动保持不变")
	func remainingUnchangedWhenClockStallsDuringSleep() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		countdown.start(duration: 3600)

		let before = countdown.remaining

		// 模拟系统睡眠：SuspendingClock 停走，即 clock 不前进。
		// 无需任何 pause/resume 逻辑，剩余时间自动保持。
		#expect(countdown.remaining == before)

		// 唤醒后时钟继续前进，剩余时间继续减少。
		clock.advance(60)
		#expect(countdown.remaining == 3540)
	}

	@Test("归零时触发 onFinish 并停止计时")
	func finishesAtZero() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		var finished = false
		countdown.onFinish = { finished = true }

		countdown.start(duration: 10)
		clock.advance(10)

		countdown.refresh()

		#expect(finished)
		#expect(countdown.remaining == 0)
	}

	@Test("cancel 后剩余时间为 0 且不再回调")
	func cancelStopsTimer() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		var tickCount = 0
		countdown.onTick = { _ in tickCount += 1 }

		countdown.start(duration: 60)
		let countAfterStart = tickCount

		countdown.cancel()
		clock.advance(30)

		#expect(countdown.remaining == 0)
		#expect(tickCount == countAfterStart, "cancel 后不应再有 tick")
	}

	@Test("重复 start 以新时长重新开始")
	func restartResetsDeadline() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		countdown.start(duration: 60)
		clock.advance(30)

		countdown.start(duration: 120)

		#expect(countdown.remaining == 120)
	}

	@Test("时长为 0 立即结束")
	func zeroDurationFinishesImmediately() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		var finished = false
		countdown.onFinish = { finished = true }

		countdown.start(duration: 0)

		#expect(finished)
		#expect(countdown.remaining == 0)
	}

	@Test("未启动时剩余时间为 0")
	func remainingIsZeroWhenIdle() {
		let clock = ManualClock()
		let countdown = Countdown(clock: clock, queue: .main)

		#expect(countdown.remaining == 0)
	}
}

@Suite("SuspendingMonotonicClock — 真实时钟语义")
struct SuspendingClockTests {
	@Test("秒数随时间推进且单调不减")
	func advancesMonotonically() {
		let clock = SuspendingMonotonicClock()

		let first = clock.secondsSinceReference()
		Thread.sleep(forTimeInterval: 0.2)
		let second = clock.secondsSinceReference()

		#expect(second >= first)
		#expect(second - first >= 0.15, "0.2 秒后应至少推进 0.15 秒")
	}

	@Test("秒数量级合理（不是纳秒也不是毫秒）")
	func scaleIsSeconds() {
		let clock = SuspendingMonotonicClock()
		let value = clock.secondsSinceReference()

		// uptime 基准在本机是开机以来的秒数，量级应为 1e5 ~ 1e7 秒。
		// 若实现误用纳秒或毫秒，这里会立刻暴露。
		#expect(value > 1e3, "应为秒级量级，实际 \(value)")
		#expect(value < 1e9, "应为秒级量级，实际 \(value)")
	}
}

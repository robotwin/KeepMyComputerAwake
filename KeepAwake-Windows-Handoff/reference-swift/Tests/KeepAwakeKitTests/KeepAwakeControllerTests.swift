import Foundation
import Testing
@testable import KeepAwakeKit

/// 不触碰内核的假断言。
final class SpyAssertion: PowerAssertionHandle {
	private(set) var didRelease = false

	var isActive: Bool {
		!didRelease
	}

	func release() {
		didRelease = true
	}
}

/// 记录创建/释放次数的假断言工厂。
///
/// 注意：真实断言由 `PowerAssertionTests` 覆盖；这里只验证**控制器与断言的
/// 生命周期配对关系**，用假实现可以精确断言调用次数。
final class SpyAssertionFactory: PowerAssertionFactory, @unchecked Sendable {
	private let lock = NSLock()
	private var createdCount = 0
	private var releasedCount = 0
	private(set) var liveAssertions: [SpyAssertion] = []

	/// 每次创建断言时使用的类型，按时间顺序记录。
	private(set) var kinds: [AssertionKind] = []

	func makeAssertion(kind: AssertionKind, name: String) throws -> any PowerAssertionHandle {
		lock.lock()
		createdCount += 1
		kinds.append(kind)
		let assertion = SpyAssertion()
		liveAssertions.append(assertion)
		lock.unlock()
		return assertion
	}

	var created: Int {
		lock.lock()
		defer { lock.unlock() }
		return createdCount
	}

	/// 当前仍未释放的断言数量。正常情况下应恒为 0 或 1。
	var liveCount: Int {
		lock.lock()
		defer { lock.unlock() }
		return liveAssertions.filter(\.isActive).count
	}
}

@Suite("KeepAwakeController — 状态机")
struct KeepAwakeControllerTests {
	@Test("activate 进入 active 状态")
	func activateEntersActiveState() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let factory = SpyAssertionFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.activate(duration: 60)

		#expect(controller.state == .active(remaining: 60))
		#expect(factory.created == 1)
	}

	@Test("activate(nil) 进入 indefinite 状态")
	func activateIndefinitely() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let controller = KeepAwakeController(assertionFactory: SpyAssertionFactory(), countdown: countdown)

		controller.activate(duration: nil)

		#expect(controller.state == .indefinite)
	}

	@Test("deactivate 回到 inactive")
	func deactivateReturnsToInactive() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let controller = KeepAwakeController(assertionFactory: SpyAssertionFactory(), countdown: countdown)

		controller.activate(duration: 60)
		controller.deactivate()

		#expect(controller.state == .inactive)
		#expect(!controller.state.isActive)
	}

	@Test("重复 activate 不会留下多个断言")
	func repeatedActivateDoesNotLeakAssertions() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let factory = SpyAssertionFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.activate(duration: 60)
		controller.activate(duration: 60)
		controller.activate(duration: 120)

		// 每次 activate 都应先释放上一轮再创建新的，因此创建次数为 3，
		// 但同时存活的断言始终只有 1 个——这是防"幽灵断言"的关键不变量。
		#expect(factory.created == 3)
		#expect(factory.liveCount == 1, "同时存活的断言应为 1 个，实际 \(factory.liveCount)")
		#expect(controller.state == .active(remaining: 120))
	}

	@Test("deactivate 释放断言，不留幽灵断言")
	func deactivateReleasesAssertion() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let factory = SpyAssertionFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.activate(duration: 60)
		#expect(factory.liveCount == 1)

		controller.deactivate()

		#expect(factory.liveCount == 0, "deactivate 后不应残留任何活跃断言")
	}

	@Test("倒计时归零自动 deactivate")
	func autoDeactivatesWhenCountdownFinishes() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let controller = KeepAwakeController(assertionFactory: SpyAssertionFactory(), countdown: countdown)

		controller.activate(duration: 10)
		clock.advance(10)
		countdown.tick()

		#expect(controller.state == .inactive)
	}

	@Test("tick 更新剩余时间并通知")
	func tickUpdatesRemaining() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let controller = KeepAwakeController(assertionFactory: SpyAssertionFactory(), countdown: countdown)

		var observed: KeepAwakeState?
		controller.onStateChange = { observed = $0 }

		controller.activate(duration: 60)
		clock.advance(15)
		countdown.tick()

		#expect(controller.state == .active(remaining: 45))
		#expect(observed == .active(remaining: 45))
	}

	@Test("断言创建失败时状态保持 inactive 并回调 onError")
	func failedAssertionKeepsInactive() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)

		struct FailingFactory: PowerAssertionFactory {
			func makeAssertion(kind: AssertionKind, name: String) throws -> any PowerAssertionHandle {
				throw PowerAssertionError.failed(returnCode: -1)
			}
		}

		var reportedError: Error?
		let controller = KeepAwakeController(assertionFactory: FailingFactory(), countdown: countdown)
		controller.onError = { reportedError = $0 }

		controller.activate(duration: 60)

		#expect(controller.state == .inactive)
		#expect(reportedError != nil)
	}

	@Test("状态变化回调被触发")
	func stateChangeCallbackFires() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let controller = KeepAwakeController(assertionFactory: SpyAssertionFactory(), countdown: countdown)

		var states: [KeepAwakeState] = []
		controller.onStateChange = { states.append($0) }

		controller.activate(duration: 60)
		controller.deactivate()

		#expect(states == [.active(remaining: 60), .inactive])
	}

	@Test("切换断言类型会立即换掉当前生效的断言")
	func updateAssertionKindSwapsLiveAssertion() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let factory = SpyAssertionFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.activate(duration: 60)
		clock.advance(20)
		countdown.tick()

		controller.updateAssertionKind(.preventSystemSleep)

		#expect(factory.kinds == [.preventDisplaySleep, .preventSystemSleep])
		#expect(factory.liveCount == 1, "换类型后应恰好持有 1 个断言，实际 \(factory.liveCount)")
		#expect(controller.state == .active(remaining: 40), "换类型不应打断倒计时")
	}

	@Test("切换断言类型时先申请后释放，不留空窗")
	func updateAssertionKindHasNoGap() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)

		/// 释放时会把存活计数减一的假断言。
		final class CountingAssertion: PowerAssertionHandle, @unchecked Sendable {
			private let onRelease: () -> Void
			private let lock = NSLock()
			private var released = false

			init(onRelease: @escaping () -> Void) {
				self.onRelease = onRelease
			}

			var isActive: Bool {
				lock.lock()
				defer { lock.unlock() }
				return !released
			}

			func release() {
				lock.lock()
				let alreadyReleased = released
				released = true
				lock.unlock()

				guard !alreadyReleased else { return }
				onRelease()
			}
		}

		/// 记录存活断言数量的最小值——若中途出现过 0，就说明换类型时留了空窗。
		final class GapCheckFactory: PowerAssertionFactory, @unchecked Sendable {
			private let lock = NSLock()
			private var liveCount = 0
			private var minimumLiveCount = Int.max

			func makeAssertion(kind: AssertionKind, name: String) throws -> any PowerAssertionHandle {
				lock.lock()
				liveCount += 1
				minimumLiveCount = min(minimumLiveCount, liveCount)
				lock.unlock()

				return CountingAssertion { [self] in
					lock.lock()
					liveCount -= 1
					// 释放之后立刻采样：若此处为 0，说明释放旧断言时新断言还没申请。
					minimumLiveCount = min(minimumLiveCount, liveCount)
					lock.unlock()
				}
			}

			var minimumLive: Int {
				lock.lock()
				defer { lock.unlock() }
				return minimumLiveCount
			}
		}

		let factory = GapCheckFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.activate(duration: 60)
		controller.updateAssertionKind(.preventSystemSleep)

		// 关键不变量：换类型期间任何时刻都不能出现"一个断言都没有"的空窗。
		// 旧断言必须等新断言申请成功之后才释放。
		#expect(factory.minimumLive >= 1, "换类型过程中出现了断言空窗")
	}

	@Test("切换断言类型失败时保留旧断言")
	func updateAssertionKindFailureKeepsOldAssertion() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)

		/// 第一次创建成功，之后失败。
		final class FailAfterFirstFactory: PowerAssertionFactory, @unchecked Sendable {
			private let lock = NSLock()
			private var callCount = 0

			func makeAssertion(kind: AssertionKind, name: String) throws -> any PowerAssertionHandle {
				lock.lock()
				callCount += 1
				let shouldFail = callCount > 1
				lock.unlock()

				if shouldFail {
					throw PowerAssertionError.failed(returnCode: -1)
				}
				return SpyAssertion()
			}
		}

		var reportedError: Error?
		let controller = KeepAwakeController(
			assertionFactory: FailAfterFirstFactory(),
			countdown: countdown
		)
		controller.onError = { reportedError = $0 }

		controller.activate(duration: 60)
		controller.updateAssertionKind(.preventSystemSleep)

		#expect(reportedError != nil, "申请失败应上报错误")
		#expect(controller.state == .active(remaining: 60), "失败不应改变状态")
	}

	@Test("未激活时切换断言类型不会创建断言")
	func updateAssertionKindIsNoopWhenInactive() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let factory = SpyAssertionFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.updateAssertionKind(.preventSystemSleep)

		#expect(factory.created == 0)
		#expect(controller.state == .inactive)
	}

	@Test("时长为 0 不会进入 active 状态，也不留下活跃断言")
	func zeroDurationDoesNotEnterActiveState() {
		let clock = ManualClock()
		let countdown = ManualCountdown(clock: clock)
		let factory = SpyAssertionFactory()
		let controller = KeepAwakeController(assertionFactory: factory, countdown: countdown)

		controller.activate(duration: 0)

		// 关键：不能出现"状态是 active、实际却没有断言"的矛盾态。
		#expect(controller.state == .inactive)
		#expect(factory.liveCount == 0, "时长为 0 不应留下活跃断言")
	}
}

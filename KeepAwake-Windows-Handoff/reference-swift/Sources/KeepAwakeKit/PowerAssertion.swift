import Foundation
import IOKit.pwr_mgt
import os

/// 电源断言的类型。
public enum AssertionKind: Sendable, Equatable {
	/// 只阻止系统因空闲而自动睡眠，允许显示器正常休眠。
	case preventSystemSleep

	/// 同时阻止系统与显示器因空闲而睡眠。
	case preventDisplaySleep

	var assertionType: CFString {
		// CFSTR(...) 宏在 Swift 中导入为 String，需显式桥接到 CFString。
		switch self {
		case .preventSystemSleep:
			kIOPMAssertionTypePreventUserIdleSystemSleep as CFString
		case .preventDisplaySleep:
			kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
		}
	}
}

/// 申请电源断言时发生的错误。
public enum PowerAssertionError: Error, Equatable, CustomStringConvertible {
	/// `IOPMAssertionCreateWithName` 返回了非成功码。
	case failed(returnCode: Int32)

	public var description: String {
		switch self {
		case let .failed(returnCode):
			"无法申请电源断言（IOReturn \(returnCode)）"
		}
	}
}

/// 电源断言句柄。
///
/// 抽成协议是为了让 `KeepAwakeController` 能在测试中观察"断言是否被释放"，
/// 而不必真的占用内核断言资源。真实断言由 `PowerAssertion` 实现。
public protocol PowerAssertionHandle: AnyObject {
	/// 断言是否仍然持有。
	var isActive: Bool { get }

	/// 释放断言。可重复调用。
	func release()
}

/// 对 IOKit 电源断言的封装。
///
/// 这是一个 `final class` 而非 struct：`release()` 需要修改自身状态以保证幂等。
/// struct 的值拷贝会产生多个互不感知的"已释放"标记，反而可能重复调用
/// `IOPMAssertionRelease`；class 的引用语义让释放动作全局唯一，符合断言是
/// **全局内核资源** 的事实。
public final class PowerAssertion: PowerAssertionHandle {
	private var id: IOPMAssertionID?

	/// 断言是否仍然持有。
	public var isActive: Bool {
		id != nil
	}

	/// 申请一个电源断言。
	///
	/// - Parameters:
	///   - kind: 断言类型。
	///   - name: 断言名称，会显示在 `pmset -g assertions` 中。
	/// - Throws: `PowerAssertionError.failed` 当内核拒绝该断言。
	public static func create(kind: AssertionKind, name: String) throws -> PowerAssertion {
		var id: IOPMAssertionID = 0

		// IOPMAssertionCreateWithName 的签名是 4 参数，没有 "details" 参数。
		// 参见 SDK: IOKit.framework/Headers/pwr_mgt/IOPMLib.h
		let result = IOPMAssertionCreateWithName(
			kind.assertionType,
			IOPMAssertionLevel(kIOPMAssertionLevelOn),
			name as CFString,
			&id
		)

		guard result == kIOReturnSuccess else {
			throw PowerAssertionError.failed(returnCode: result)
		}

		return PowerAssertion(id: id)
	}

	private init(id: IOPMAssertionID) {
		self.id = id
	}

	/// 释放断言。可重复调用，第二次起为无操作。
	public func release() {
		guard let id else {
			return
		}

		let result = IOPMAssertionRelease(id)

		guard result == kIOReturnSuccess else {
			// 释放失败时**保留** id，让 deinit 还有机会再试一次。
			//
			// 若在这里把 id 清掉，内核侧的断言就再也无人能释放了——
			// 那正是最要命的"幽灵断言"（用户的 Mac 被永久保持唤醒）。
			// 释放失败不应崩溃，但要留下痕迹。
			Logger.powerAssertion.warning("释放电源断言失败，IOReturn \(result)")
			return
		}

		self.id = nil
	}

	deinit {
		release()
	}
}

extension Logger {
	static let powerAssertion = Logger(subsystem: "com.louisyang.KeepAwake", category: "PowerAssertion")
}

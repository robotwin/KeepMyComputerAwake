import Foundation
import Testing
@testable import KeepAwakeKit

/// `pmset -g assertions` 的读取与匹配。
///
/// 这些测试**不 mock 内核**：真的申请断言，真的读 `pmset` 输出。
enum PMSet {
	/// 执行 `pmset -g assertions` 并返回输出。
	static func assertions() -> String {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
		process.arguments = ["-g", "assertions"]

		let pipe = Pipe()
		process.standardOutput = pipe
		process.standardError = FileHandle.nullDevice

		do {
			try process.run()
		} catch {
			return ""
		}

		let data = pipe.fileHandleForReading.readDataToEndOfFile()
		process.waitUntilExit()

		return String(data: data, encoding: .utf8) ?? ""
	}

	/// 查找当前进程持有、且名称匹配的断言行。
	///
	/// 只匹配"含本进程 PID 且含断言名"的部分，不断言整行精确相等——
	/// `pmset` 的输出格式会随 macOS 版本变化，整行匹配会让测试变脆。
	static func assertionLine(pid: Int32, named name: String) -> String? {
		assertions()
			.components(separatedBy: .newlines)
			.first { line in
				line.contains("pid \(pid)") && line.contains(name)
			}
	}

	/// 当前进程是否持有指定名称的断言。
	static func holdsAssertion(pid: Int32, named name: String) -> Bool {
		assertionLine(pid: pid, named: name) != nil
	}
}

@Suite("PowerAssertion — 真实 IOKit 断言")
struct PowerAssertionTests {
	@Test("申请后 pmset 中出现本进程持有的断言")
	func createsRealAssertion() throws {
		let name = "KeepAwakeTest is keeping your Mac awake"
		let assertion = try PowerAssertion.create(kind: .preventDisplaySleep, name: name)

		let pid = ProcessInfo.processInfo.processIdentifier
		let line = PMSet.assertionLine(pid: pid, named: name)

		#expect(line != nil, "pmset 输出中应出现本进程（pid \(pid)）的断言行")

		// 断言类型正确。
		#expect(line?.contains("PreventUserIdleDisplaySleep") == true)

		assertion.release()
	}

	@Test("释放后断言从 pmset 中消失")
	func releasesAssertion() throws {
		let name = "KeepAwakeTest release is keeping your Mac awake"
		let assertion = try PowerAssertion.create(kind: .preventSystemSleep, name: name)
		let pid = ProcessInfo.processInfo.processIdentifier

		#expect(PMSet.holdsAssertion(pid: pid, named: name))

		assertion.release()

		// 释放是同步的：内核立即注销该断言。
		#expect(!PMSet.holdsAssertion(pid: pid, named: name), "释放后不应再持有断言")
	}

	@Test("release() 可重复调用而不会重复释放内核断言")
	func releaseIsIdempotent() throws {
		let name = "KeepAwakeTest idempotent is keeping your Mac awake"
		let assertion = try PowerAssertion.create(kind: .preventDisplaySleep, name: name)
		let pid = ProcessInfo.processInfo.processIdentifier

		assertion.release()
		assertion.release()
		assertion.release()

		#expect(!PMSet.holdsAssertion(pid: pid, named: name))
		#expect(!assertion.isActive)
	}

	@Test("isActive 在创建后为 true，释放后为 false")
	func isActiveReflectsLifecycle() throws {
		let assertion = try PowerAssertion.create(
			kind: .preventSystemSleep,
			name: "KeepAwakeTest lifecycle is keeping your Mac awake"
		)

		#expect(assertion.isActive)

		assertion.release()

		#expect(!assertion.isActive)
	}

	@Test("两种断言类型映射到不同的 IOKit 类型串")
	func assertionKindsMapToDistinctTypes() throws {
		let systemName = "KeepAwakeTest system kind"
		let displayName = "KeepAwakeTest display kind"

		let system = try PowerAssertion.create(kind: .preventSystemSleep, name: systemName)
		let display = try PowerAssertion.create(kind: .preventDisplaySleep, name: displayName)

		let pid = ProcessInfo.processInfo.processIdentifier

		#expect(PMSet.assertionLine(pid: pid, named: systemName)?.contains("PreventUserIdleSystemSleep") == true)
		#expect(PMSet.assertionLine(pid: pid, named: displayName)?.contains("PreventUserIdleDisplaySleep") == true)

		system.release()
		display.release()
	}
}

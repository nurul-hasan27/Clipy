// Minimal XCTest-compatible test harness.
//
// Apple's XCTest framework is not shipped with the Command Line Tools
// (only with full Xcode). This module provides the small subset of the
// XCTest API that Clipy's test suite uses, so `swift run ClipyTests`
// works in a CLT-only environment. If you open this package in full
// Xcode you can keep using it, or swap the test target to a real
// XCTest bundle.

import Foundation
import ObjectiveC.runtime
import Darwin

// Re-export the foundations real XCTest exposes transitively.
@_exported import Foundation
@_exported import CoreGraphics
@_exported import AppKit

// MARK: - Failure recording

public struct TestFailure {
    public let suite: String
    public let test: String
    public let file: String
    public let line: UInt
    public let reason: String
}

public final class TestContext {
    public static var currentSuite = ""
    public static var currentTest = ""
    public static var current = TestContext()
    public private(set) var failures: [TestFailure] = []

    public func record(_ reason: String, file: String, line: UInt) {
        failures.append(TestFailure(suite: Self.currentSuite, test: Self.currentTest, file: file, line: line, reason: reason))
        print("    ✗ \(file.split(separator: "/").last ?? ""):\(line) — \(reason)")
    }
}

// MARK: - Assertions

public func _recordFailure(_ reason: String, file: StaticString, line: UInt) {
    TestContext.current.record(reason, file: "\(file)", line: line)
}

public func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if a != b {
        _recordFailure("XCTAssertEqual failed: \"\(a)\" is not equal to \"\(b)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertNotEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if a == b {
        _recordFailure("XCTAssertNotEqual failed: \"\(a)\" is equal to \"\(b)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertTrue(_ expr: Bool, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if !expr {
        _recordFailure("XCTAssertTrue failed\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertFalse(_ expr: Bool, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if expr {
        _recordFailure("XCTAssertFalse failed\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertNil<T>(_ value: T?, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if value != nil {
        _recordFailure("XCTAssertNil failed: \"\(value!)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertNotNil<T>(_ value: T?, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if value == nil {
        _recordFailure("XCTAssertNotNil failed\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertLessThan<T: Comparable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if !(a < b) {
        _recordFailure("XCTAssertLessThan failed: \"\(a)\" is not less than \"\(b)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertLessThanOrEqual<T: Comparable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if !(a <= b) {
        _recordFailure("XCTAssertLessThanOrEqual failed: \"\(a)\" is not less than or equal to \"\(b)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if !(a > b) {
        _recordFailure("XCTAssertGreaterThan failed: \"\(a)\" is not greater than \"\(b)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

/// Unqualified helper so suite arrays can be written as `test("...") { ... }`.
public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    if !(a >= b) {
        _recordFailure("XCTAssertGreaterThanOrEqual failed: \"\(a)\" is not greater than or equal to \"\(b)\"\(message.isEmpty ? "" : " — \(message)")", file: file, line: line)
    }
}

public func XCTFail(_ message: String = "", file: StaticString = #file, line: UInt = #line) {
    _recordFailure("XCTFail: \(message)", file: file, line: line)
}

// MARK: - Test case base class

@MainActor
open class XCTestCase: NSObject {
    public var context = TestContext()

    public required override init() {
        super.init()
    }

    open func setUp() {}
    open func tearDown() {}

    /// Simple performance measurement (XCTest-style output, no strict baselines).
    public func measure(_ block: () -> Void) {
        var samples: [Double] = []
        // warmup
        block()
        for _ in 0..<5 {
            let start = DispatchTime.now()
            block()
            let end = DispatchTime.now()
            samples.append(Double(end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        }
        let avg = samples.reduce(0, +) / Double(samples.count)
        print("    measured [average: \(String(format: "%.3f", avg)) ms, values: \(samples.map { String(format: "%.3f", $0) }.joined(separator: ", "))]")
    }
}

// MARK: - Suites

public struct TestSuite {
    public let name: String
    private let makeInstanceImpl: () -> XCTestCase
    // Type-erased bridge: the typed `tests` closure is applied to the SAME
    // instance the runner will call setUp()/tearDown() on (real-XCTest
    // semantics — previously a second instance was created here, which made
    // setUp state invisible to test bodies).
    private let buildTestsImpl: (XCTestCase) -> [(String, @MainActor () async throws -> Void)]

    @MainActor
    public func makeInstance() -> XCTestCase { makeInstanceImpl() }

    @MainActor
    public func buildTests(instance: XCTestCase) -> [(String, @MainActor () async throws -> Void)] {
        buildTestsImpl(instance)
    }

    @MainActor
    public init<T: XCTestCase>(_ name: String,
                               instance: T.Type,
                               tests: @escaping (T) -> [(String, @MainActor () async throws -> Void)]) {
        self.name = name
        self.makeInstanceImpl = { T.init() }
        self.buildTestsImpl = { base in tests(base as! T) }
    }
}

// MARK: - Runner

public enum TestRunner {
    @MainActor
    public static func run(suites: [TestSuite], filter: String? = nil) async -> Int32 {
        var totalPassed = 0
        var totalFailed = 0
        var totalFailures: [TestFailure] = []
        let start = DispatchTime.now()

        for suite in suites {
            print("Suite \(suite.name) started")
            // ONE instance per suite; setUp()/tearDown() and every test body
            // run against it (real-XCTest semantics).
            let suiteInstance = await suite.makeInstance()
            for (testName, run) in await suite.buildTests(instance: suiteInstance) {
                if let filter, !testName.localizedCaseInsensitiveContains(filter) { continue }
                TestContext.currentSuite = suite.name
                TestContext.currentTest = testName
                let context = TestContext()
                suiteInstance.context = context

                let testStart = DispatchTime.now()
                do {
                    TestContext.current = context
                    suiteInstance.setUp()
                    try await run()
                    suiteInstance.tearDown()
                } catch {
                    context.record("threw: \(error)", file: "<unknown>", line: 0)
                }

                let ms = Double(DispatchTime.now().uptimeNanoseconds - testStart.uptimeNanoseconds) / 1_000_000
                if context.failures.isEmpty {
                    totalPassed += 1
                    print("    ✓ \(testName) (\(String(format: "%.1f", ms))ms)")
                } else {
                    totalFailed += 1
                    totalFailures.append(contentsOf: context.failures)
                }
            }
        }

        let totalSeconds = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000
        print("")
        print("Executed \(totalPassed + totalFailed) tests, with \(totalFailed) failure(s) (\(totalFailures.count) assertion failure\(totalFailures.count == 1 ? "" : "s")) in \(String(format: "%.2f", totalSeconds))s")
        if totalFailed == 0 {
            print("✔ All tests passed")
        }
        return totalFailed == 0 ? 0 : 1
    }
}

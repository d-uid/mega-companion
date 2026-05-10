// Minimal test framework — XCTest isn't shipped with the bare Command
// Line Tools install, so we keep our own tiny runner. The shape mirrors
// XCTest just closely enough that the test files read familiarly.

import Foundation

struct TestFailure: Error, CustomStringConvertible {
    let message: String
    let file: StaticString
    let line: UInt
    var description: String { "\(file):\(line) — \(message)" }
}

@inline(__always)
func miniAssert(_ cond: @autoclosure () -> Bool,
                _ message: @autoclosure () -> String = "assertion failed",
                file: StaticString = #file,
                line: UInt = #line) throws {
    if !cond() {
        throw TestFailure(message: message(), file: file, line: line)
    }
}

@inline(__always)
func miniAssertEqual<T: Equatable>(_ a: @autoclosure () -> T,
                                   _ b: @autoclosure () -> T,
                                   _ msg: String = "",
                                   file: StaticString = #file,
                                   line: UInt = #line) throws {
    let av = a(), bv = b()
    if av != bv {
        let prefix = msg.isEmpty ? "" : "\(msg) — "
        throw TestFailure(message: "\(prefix)\(av) != \(bv)", file: file, line: line)
    }
}

@inline(__always)
func miniAssertEqual(_ a: @autoclosure () -> Double,
                     _ b: @autoclosure () -> Double,
                     accuracy: Double,
                     _ msg: String = "",
                     file: StaticString = #file,
                     line: UInt = #line) throws {
    let av = a(), bv = b()
    if abs(av - bv) > accuracy {
        let prefix = msg.isEmpty ? "" : "\(msg) — "
        throw TestFailure(message: "\(prefix)\(av) not within \(accuracy) of \(bv)", file: file, line: line)
    }
}

@inline(__always)
func miniAssertEqual(_ a: @autoclosure () -> CGFloat,
                     _ b: @autoclosure () -> CGFloat,
                     accuracy: CGFloat,
                     _ msg: String = "",
                     file: StaticString = #file,
                     line: UInt = #line) throws {
    try miniAssertEqual(Double(a()), Double(b()), accuracy: Double(accuracy), msg, file: file, line: line)
}

@inline(__always)
func miniAssertNil<T>(_ value: @autoclosure () -> T?,
                      _ msg: String = "",
                      file: StaticString = #file,
                      line: UInt = #line) throws {
    if let v = value() {
        let prefix = msg.isEmpty ? "" : "\(msg) — "
        throw TestFailure(message: "\(prefix)expected nil, got \(v)", file: file, line: line)
    }
}

@inline(__always)
func miniAssertNotNil<T>(_ value: @autoclosure () -> T?,
                         _ msg: String = "",
                         file: StaticString = #file,
                         line: UInt = #line) throws {
    if value() == nil {
        let prefix = msg.isEmpty ? "" : "\(msg) — "
        throw TestFailure(message: "\(prefix)expected non-nil", file: file, line: line)
    }
}

@inline(__always)
func miniAssertGreater<T: Comparable>(_ a: @autoclosure () -> T,
                                      _ b: @autoclosure () -> T,
                                      _ msg: String = "",
                                      file: StaticString = #file,
                                      line: UInt = #line) throws {
    let av = a(), bv = b()
    if !(av > bv) {
        let prefix = msg.isEmpty ? "" : "\(msg) — "
        throw TestFailure(message: "\(prefix)expected \(av) > \(bv)", file: file, line: line)
    }
}

@inline(__always)
func miniAssertTrue(_ a: @autoclosure () -> Bool,
                    _ msg: String = "",
                    file: StaticString = #file,
                    line: UInt = #line) throws {
    try miniAssert(a(), msg, file: file, line: line)
}

@inline(__always)
func miniAssertFalse(_ a: @autoclosure () -> Bool,
                     _ msg: String = "",
                     file: StaticString = #file,
                     line: UInt = #line) throws {
    try miniAssert(!a(), msg, file: file, line: line)
}

// MARK: - Runner

typealias MiniTest = (name: String, run: () throws -> Void)

struct MiniTestRunner {
    static func run(_ tests: [MiniTest]) -> Int32 {
        var passed = 0, failed = 0
        var failures: [(String, TestFailure)] = []
        let start = Date()
        for t in tests {
            do {
                try t.run()
                passed += 1
                FileHandle.standardOutput.write(Data("\u{2713} \(t.name)\n".utf8))
            } catch let f as TestFailure {
                failed += 1
                failures.append((t.name, f))
                FileHandle.standardOutput.write(Data("\u{2717} \(t.name)\n   \(f)\n".utf8))
            } catch {
                failed += 1
                FileHandle.standardOutput.write(Data("\u{2717} \(t.name)\n   \(error)\n".utf8))
            }
        }
        let dt = Date().timeIntervalSince(start)
        let summary = String(format: "\n%d passed, %d failed in %.2fs\n", passed, failed, dt)
        FileHandle.standardOutput.write(Data(summary.utf8))
        return failed > 0 ? 1 : 0
    }
}

// Compiled together with KeyQueue.swift in the UndertaleTests target; no app host needed.
import XCTest

final class KeyQueueTests: XCTestCase {
    private func drain(_ queue: inout KeyQueue) -> [String] {
        var out: [String] = []
        queue.flush { vk, down in out.append("\(vk)\(down ? "+" : "-")") }
        return out
    }

    func testShortTapSpansTwoSteps() {
        var q = KeyQueue()
        q.press(.confirm, source: "a")
        q.release(.confirm, source: "a")
        XCTAssertEqual(drain(&q), ["90+"])
        XCTAssertEqual(drain(&q), ["90-"])
        XCTAssertEqual(drain(&q), [])
    }

    func testTwoSourcesReleaseOnlyWhenBothLetGo() {
        var q = KeyQueue()
        q.press(.up, source: "a")
        q.press(.up, source: "b")
        q.press(.up, source: "b")
        XCTAssertEqual(drain(&q), ["38+"])
        q.release(.up, source: "a")
        q.release(.up, source: "nobody")
        XCTAssertEqual(drain(&q), [])
        q.release(.up, source: "b")
        XCTAssertEqual(drain(&q), ["38-"])
    }

    func testMashingIsCappedAndKeepsFinalState() {
        var q = KeyQueue()
        for _ in 0..<10 { q.press(.cancel, source: "a"); q.release(.cancel, source: "a") }
        q.press(.cancel, source: "a")
        var last = ""
        var count = 0
        while let edge = drain(&q).first { last = edge; count += 1 }
        XCTAssertEqual(last, "88+")
        XCTAssertLessThanOrEqual(count, 4)
    }

    func testClearDropsQueueAndSources() {
        var q = KeyQueue()
        q.press(.menu, source: "a")
        q.clear()
        XCTAssertEqual(drain(&q), [])
        q.press(.menu, source: "a")
        XCTAssertEqual(drain(&q), ["67+"])
    }

    func testHoldReplacesKeys() {
        var q = KeyQueue()
        q.hold([.left], source: "pad")
        XCTAssertEqual(drain(&q), ["37+"])
        q.hold([.right], source: "pad")
        XCTAssertEqual(Set(drain(&q)), ["37-", "39+"])
    }

    func testSectors() {
        func d(_ x: Double, _ y: Double) -> Set<GameKey> { DPadSectors.directions(dx: x, dy: y, deadZone: 0.2) }
        XCTAssertEqual(d(0.1, 0.1), [])
        XCTAssertEqual(d(1, 0), [.right])
        XCTAssertEqual(d(-1, 0), [.left])
        XCTAssertEqual(d(0, -1), [.up])
        XCTAssertEqual(d(0, 1), [.down])
        XCTAssertEqual(d(0.7, -0.7), [.up, .right])
        XCTAssertEqual(d(-0.7, 0.7), [.down, .left])
        XCTAssertEqual(d(1, 0.4), [.right])
        XCTAssertEqual(DPadSectors.directions(dx: 1, dy: 0.4, deadZone: 0.2, previous: [.right, .down]), [.right, .down])
    }
}

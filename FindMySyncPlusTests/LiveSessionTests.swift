import XCTest
@testable import FindMySyncPlus

final class LiveSessionTests: XCTestCase {

    // MARK: - Topic

    func testLiveTopic_appendsLiveToPrefix() {
        XCTAssertEqual(LiveSession.liveTopic(prefix: "findmysyncplus/"),
                       "findmysyncplus/live")
    }

    func testLiveTopic_addsSlashWhenMissing() {
        XCTAssertEqual(LiveSession.liveTopic(prefix: "findmysyncplus"),
                       "findmysyncplus/live")
    }

    // MARK: - Parse

    func testParseRequest_jsonSecondsAndWho() {
        let req = LiveSession.parseRequest(payload: #"{"seconds":120,"who":"hallway"}"#)
        XCTAssertEqual(req.seconds, 120)
        XCTAssertEqual(req.who, "hallway")
    }

    func testParseRequest_jsonIntSeconds() {
        let req = LiveSession.parseRequest(payload: #"{"seconds":90}"#)
        XCTAssertEqual(req.seconds, 90)
        XCTAssertNil(req.who)
    }

    func testParseRequest_emptyUsesDefault() {
        let req = LiveSession.parseRequest(payload: "")
        XCTAssertEqual(req.seconds, LiveSession.defaultSeconds)
        XCTAssertNil(req.who)
    }

    func testParseRequest_bareNumber() {
        let req = LiveSession.parseRequest(payload: "45")
        XCTAssertEqual(req.seconds, 45)
    }

    func testParseRequest_clampsTooSmall() {
        let req = LiveSession.parseRequest(payload: #"{"seconds":1}"#)
        XCTAssertEqual(req.seconds, LiveSession.minSeconds)
    }

    func testParseRequest_clampsTooLarge() {
        let req = LiveSession.parseRequest(payload: #"{"seconds":99999}"#)
        XCTAssertEqual(req.seconds, LiveSession.maxSeconds)
    }

    // MARK: - Deadline extension

    func testExtendedUntil_setsFromNowWhenIdle() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let until = LiveSession.extendedUntil(current: nil, requestedSeconds: 120, now: now)
        XCTAssertEqual(until, now.addingTimeInterval(120))
    }

    func testExtendedUntil_extendsWhenRequestGoesFurther() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let current = now.addingTimeInterval(30)
        let until = LiveSession.extendedUntil(current: current, requestedSeconds: 120, now: now)
        XCTAssertEqual(until, now.addingTimeInterval(120))
    }

    func testExtendedUntil_doesNotShortenActiveDeadline() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let current = now.addingTimeInterval(300)
        let until = LiveSession.extendedUntil(current: current, requestedSeconds: 60, now: now)
        XCTAssertEqual(until, current)
    }

    // MARK: - Find My cycle threshold

    func testNeedsFindMyCycle_falseWhenNeverOpened() {
        XCTAssertFalse(LiveSession.needsFindMyCycle(openedAt: nil, now: Date()))
    }

    func testNeedsFindMyCycle_falseBeforeThreshold() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let opened = now.addingTimeInterval(-100)
        XCTAssertFalse(LiveSession.needsFindMyCycle(openedAt: opened, now: now, maxContinuous: 240))
    }

    func testNeedsFindMyCycle_trueAtThreshold() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let opened = now.addingTimeInterval(-240)
        XCTAssertTrue(LiveSession.needsFindMyCycle(openedAt: opened, now: now, maxContinuous: 240))
    }

    func testNeedsFindMyCycle_truePastThreshold() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let opened = now.addingTimeInterval(-400)
        XCTAssertTrue(LiveSession.needsFindMyCycle(openedAt: opened, now: now, maxContinuous: 240))
    }

    /// Continuous live requests that only extend the deadline must still trip a cycle
    /// once Find My has been open for `maxContinuousFindMySeconds`.
    func testContinuousLiveExtensions_stillRequireCycle() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        var liveUntil: Date? = nil
        let openedAt = t0

        // External callers send {"seconds":120} every minute for 5 minutes.
        for minute in 0..<5 {
            let now = t0.addingTimeInterval(TimeInterval(minute * 60))
            liveUntil = LiveSession.extendedUntil(current: liveUntil, requestedSeconds: 120, now: now)
            XCTAssertGreaterThan(liveUntil!, now)
        }

        let atFiveMinutes = t0.addingTimeInterval(300)
        XCTAssertNotNil(liveUntil)
        XCTAssertGreaterThan(liveUntil!, atFiveMinutes)
        XCTAssertTrue(LiveSession.needsFindMyCycle(openedAt: openedAt, now: atFiveMinutes))
    }
}

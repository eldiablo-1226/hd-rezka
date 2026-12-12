import XCTest
@testable import HDrezka

final class UpdateCheckTests: XCTestCase {
    func testCIBuildFromTag() {
        XCTAssertEqual(UpdateCheck.ciBuild(fromTag: "v1.6.0-ci.9"), 9)
        XCTAssertEqual(UpdateCheck.ciBuild(fromTag: "v1.6.0-ci.120"), 120)
        XCTAssertNil(UpdateCheck.ciBuild(fromTag: "v1.6.0"))
        XCTAssertNil(UpdateCheck.ciBuild(fromTag: "garbage"))
        XCTAssertNil(UpdateCheck.ciBuild(fromTag: "v1.6.0-ci."))
    }

    func testReleaseFromLatest() throws {
        let json = #"{"tag_name":"v1.6.0-ci.9","html_url":"https://github.com/o/r/releases/tag/v1.6.0-ci.9","id":1}"#
        let release = try UpdateCheck.release(fromLatest: json)
        XCTAssertEqual(release.tag, "v1.6.0-ci.9")
        XCTAssertEqual(release.url.absoluteString, "https://github.com/o/r/releases/tag/v1.6.0-ci.9")
    }

    func testReleaseFromLatestThrowsOnOtherShapes() {
        for bad in ["", "[]", #"{"message":"Not Found"}"#, #"{"tag_name":9,"html_url":"x"}"#, #"{"tag_name":"v1.6.0-ci.9"}"#] {
            XCTAssertThrowsError(try UpdateCheck.release(fromLatest: bad), bad) { error in
                XCTAssertEqual((error as? URLError)?.code, .cannotParseResponse, bad)
            }
        }
    }

    func testIsNewer() {
        XCTAssertTrue(UpdateCheck.isNewer(latest: 10, installed: 9))
        XCTAssertFalse(UpdateCheck.isNewer(latest: 9, installed: 9))
        XCTAssertFalse(UpdateCheck.isNewer(latest: 8, installed: 9))
        XCTAssertFalse(UpdateCheck.isNewer(latest: 10, installed: 0), "a local build never nags")
    }

    func testIsDue() {
        let now = Date()
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-23 * 3600), now: now))
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-25 * 3600), now: now))
    }
}

import XCTest
@testable import HDrezka

/// The bundled libraries' MIT licenses ship inside the app (plans/012). Rerun app/acknowledgements.sh after a package changes.
final class LicensesTests: XCTestCase {
    func testAcknowledgementsShipWithEveryPackage() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt"))
        let text = try String(contentsOf: url, encoding: .utf8)
        for name in ["Alamofire", "AlertKit", "Libraries.dev", "Nuke", "SwiftSoup", "SwiftUI-Flow", "YouTubePlayerKit"] {
            XCTAssertTrue(text.contains(name + "\n"), name)
        }
        XCTAssertGreaterThanOrEqual(text.components(separatedBy: "Permission is hereby granted").count - 1, 7)
    }
}

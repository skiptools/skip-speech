// Licensed under the GNU General Public License v3.0 with Linking Exception
// SPDX-License-Identifier: LGPL-3.0-only WITH LGPL-3.0-linking-exception

import XCTest
import OSLog
import Foundation
@testable import SkipSpeech

let logger: Logger = Logger(subsystem: "SkipSpeech", category: "Tests")

@available(macOS 13, *)
final class SkipSpeechTests: XCTestCase {

    func testSkipSpeech() throws {
        logger.log("running testSkipSpeech")
        XCTAssertEqual(1 + 2, 3, "basic test")
    }

    func testDecodeType() throws {
        // load the TestData.json file from the Resources folder and decode it into a struct
        let resourceURL: URL = try XCTUnwrap(Bundle.module.url(forResource: "TestData", withExtension: "json"))
        let testData = try JSONDecoder().decode(TestData.self, from: Data(contentsOf: resourceURL))
        XCTAssertEqual("SkipSpeech", testData.testModuleName)
    }

}

struct TestData : Codable, Hashable {
    var testModuleName: String
}

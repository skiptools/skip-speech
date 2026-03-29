// Copyright 2023–2026 Skip
// SPDX-License-Identifier: MPL-2.0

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

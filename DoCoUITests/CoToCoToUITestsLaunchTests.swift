//
//  DoCoUITestsLaunchTests.swift
//  DoCoUITests
//
//  Created by N on 2025/08/16.
//

import XCTest

final class DoCoUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunch() throws {
        let app = XCUIApplication()
        // 本番に接続させない（TestEnvironment が --uitesting を見てテスト用クライアントにする）
        app.launchArguments = ["--uitesting"]
        app.launch()

        // Insert steps here to perform after app launch but before taking a screenshot,
        // such as logging into a test account or navigating somewhere in the app

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Launch Screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

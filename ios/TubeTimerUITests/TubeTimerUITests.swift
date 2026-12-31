import XCTest

/// End-to-end checks in the simulator. Screenshots are attached to the test results.
final class TubeTimerUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-mute", "-noBedtime"] + args
        app.launch()
        return app
    }

    func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testFirstRunSetsPINAndShowsYouTubeWithTimer() {
        let app = launch([])
        let newPIN = app.secureTextFields["newPIN"]
        XCTAssertTrue(newPIN.waitForExistence(timeout: 20))
        shot(app, "01-setup-pin")
        newPIN.tap(); newPIN.typeText("1234")
        let confirm = app.secureTextFields["confirmPIN"]
        confirm.tap(); confirm.typeText("1234")
        app.buttons["savePIN"].tap()
        XCTAssertTrue(app.buttons["startButton"].waitForExistence(timeout: 20))
        shot(app, "02-setup-guide")
        app.buttons["startButton"].tap()
        XCTAssertTrue(app.staticTexts["timeLeft"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["timeLeft"].label.contains("60:00") || app.staticTexts["timeLeft"].label.contains("left"))
        sleep(6)
        shot(app, "03-youtube-home")
    }

    func testParentControlsNeedPIN() {
        let app = launch(["-pin", "4321", "-noYouTube"])
        app.buttons["parentButton"].tap()
        let entry = app.secureTextFields["pinEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        entry.tap(); entry.typeText("0000")
        XCTAssertTrue(app.staticTexts["Wrong PIN"].waitForExistence(timeout: 20))
        entry.typeText("4321")
        XCTAssertTrue(app.navigationBars["Parent controls"].waitForExistence(timeout: 20))
        shot(app, "04-parent-controls")
        app.buttons["parentDone"].tap()
        XCTAssertTrue(app.staticTexts["timeLeft"].waitForExistence(timeout: 20))
    }

    func testKidScreensRender() {
        for (arg, text) in [("party", "TIME'S UP"), ("nope", "AH AH AH"), ("ask", "HOLD UP"), ("earn", "EARN")] {
            let app = launch(["-pin", "1111", "-noYouTube", "-closePreview", "-preview", arg])
            // A plain screen grab doesn't query the busy animated page.
            // Two grabs: the first launch starts WebKit cold, so 6 s can still be blank.
            for (i, wait) in [6, 4].enumerated() {
                sleep(UInt32(wait))
                let grab = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                grab.name = "05-screen-\(arg)-\(i + 1)"; grab.lifetime = .keepAlways; add(grab)
            }
            // The app closes the preview 10 s after the page says it loaded; then check what it reported.
            let ready = app.staticTexts["screenReady"]
            XCTAssertTrue(ready.waitForExistence(timeout: 90), "\(arg) screen never loaded")
            XCTAssertTrue(ready.label.localizedCaseInsensitiveContains(text), "\(arg) screen showed \(ready.label)")
            app.terminate()
        }
    }

    func testLockedScreenAfterBreak() {
        let app = launch(["-pin", "1111", "-noYouTube", "-preview", "locked"])
        XCTAssertTrue(app.staticTexts["lockReason"].waitForExistence(timeout: 20))
        shot(app, "06-locked")
        app.buttons["lockedParent"].tap()
        let entry = app.secureTextFields["pinEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 20))
        entry.tap(); entry.typeText("1111")
        XCTAssertTrue(app.buttons["addExtra"].waitForExistence(timeout: 20))
        app.buttons["addExtra"].tap()
        app.buttons["parentDone"].tap()
        XCTAssertTrue(app.staticTexts["timeLeft"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["lockReason"].exists)
    }

    /// Real YouTube: a video from a blocked channel is stopped with the "Ah ah ah" screen.
    // "Z": runs last, because live YouTube can leave the simulator slow.
    func testZRealYouTubeVideoFromBlockedChannelIsStopped() {
        let app = launch(["-pin", "1111", "-blockChannels", "mrbeast", "-open", "https://m.youtube.com/watch?v=0e3GPea1Tyg"])
        let web = app.webViews["screen-nope"]
        XCTAssertTrue(web.waitForExistence(timeout: 90), "entertainment video wasn't stopped")
        sleep(2)
        shot(app, "07-real-video-stopped")
    }
}

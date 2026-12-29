import XCTest

final class FlowTests: XCTestCase {
    private let app = XCUIApplication()

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testWriteRecordPlayAndRecover() throws {
        continueAfterFailure = false
        app.launch()
        shot("1-empty")

        app.buttons["write"].tap()
        let title = app.textFields["title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText("テストの曲")
        let lyrics = app.textViews["lyrics"]
        lyrics.tap()
        lyrics.typeText("一行目のことば\n二行目のことば\n三行目のことば")
        shot("2-writing")
        app.buttons["完了"].tap()

        app.buttons["record"].tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 20))
        sleep(4)
        shot("3-recording")
        app.buttons["record"].tap()
        let take = app.buttons["take"].firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 10))
        take.tap()
        sleep(1)
        shot("4-playing")

        // 録音の途中でアプリが落ちても、録れたところまで残る
        app.buttons["record"].tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 20))
        sleep(4)
        app.terminate()
        app.launch()
        app.staticTexts["テストの曲"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["復元した録音"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["lyrics"].value as? String, "一行目のことば\n二行目のことば\n三行目のことば")
        shot("5-recovered")

        app.navigationBars.buttons.firstMatch.tap()
        shot("6-list")
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["全部バックアップする"].waitForExistence(timeout: 5))
        shot("7-settings")
    }
}

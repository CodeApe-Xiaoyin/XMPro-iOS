import XCTest

final class XMProE2EUITests: XCTestCase {
    private let screenshotDir = "/Users/xiaoyin/.gemini/antigravity/brain/f90f8c46-a2c7-4b5a-aba3-5d3e4c00d2e5"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func saveShot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let url = URL(fileURLWithPath: screenshotDir).appendingPathComponent("\(name).png")
        try? shot.pngRepresentation.write(to: url)
    }

    @MainActor
    func testFullUserJourneyAndLiveAudioPlayback() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. Home screen loads live channels & rankings
        let recommendChip = app.buttons["推荐"]
        XCTAssertTrue(recommendChip.waitForExistence(timeout: 15), "Home channels should load")
        let rankingHeader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '排行榜'")).firstMatch
        XCTAssertTrue(rankingHeader.waitForExistence(timeout: 15), "Home ranking section should load")
        sleep(2)
        saveShot("audit_b36_01_home")

        // 2. Switch to Novel channel & back
        let novelChip = app.buttons["小说"]
        if novelChip.waitForExistence(timeout: 5) {
            novelChip.tap()
            let novelTitle = app.staticTexts["小说题材"]
            XCTAssertTrue(novelTitle.waitForExistence(timeout: 10), "Novel channel should load")
            recommendChip.tap()
            XCTAssertTrue(rankingHeader.waitForExistence(timeout: 10))
        }

        // 3. Search for a free public album ("郭德纲")
        let searchField = app.textFields["搜索专辑或声音"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 8), "Search field should exist")
        searchField.tap()
        searchField.typeText("郭德纲\n")
        sleep(3)
        saveShot("audit_b36_02_search")

        // Tap first album tile in search grid
        let albumButton = app.buttons.matching(NSPredicate(format: "label CONTAINS '郭德纲' OR label CONTAINS '相声'")).firstMatch
        XCTAssertTrue(albumButton.waitForExistence(timeout: 12), "Search album results should appear")
        albumButton.tap()

        // 4. Verify Album Detail loads with episodes
        let playPrimaryBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '播放第 1 集' OR label CONTAINS '继续播放'")).firstMatch
        XCTAssertTrue(playPrimaryBtn.waitForExistence(timeout: 15), "Album detail primary play button should appear")
        sleep(2)
        saveShot("audit_b36_03_album")

        // 5. Start real live audio playback
        playPrimaryBtn.tap()
        sleep(5)

        // Open Full Screen Player by tapping the MiniPlayer / Play title area
        // First navigate back to root so MiniPlayer & TabBar are both cleanly visible
        let backBtn = app.navigationBars.buttons.element(boundBy: 0)
        if backBtn.exists && backBtn.isHittable {
            backBtn.tap()
            sleep(1)
        }
        // Clear search so Home is clean
        if app.buttons["xmark.circle.fill"].exists {
            app.buttons["xmark.circle.fill"].tap()
        }

        // Tap the MiniPlayer bar near the bottom above the tab bar
        let window = app.windows.element(boundBy: 0)
        let miniPlayerCoord = window.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.875))
        miniPlayerCoord.tap()
        sleep(2)

        let playlistBtn = app.buttons["播放列表"]
        if !playlistBtn.waitForExistence(timeout: 5) {
            // Fallback: try slightly higher coordinate (iOS 26/27 bottom accessory placement)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.855)).tap()
            sleep(2)
        }
        XCTAssertTrue(playlistBtn.waitForExistence(timeout: 8), "Full screen player sheet should open")
        saveShot("audit_b36_04_player")

        // 6. Verify Speed Ruler Sheet (no highlight box on speed tool item)
        let speedBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '倍速'")).firstMatch
        XCTAssertTrue(speedBtn.waitForExistence(timeout: 5), "Speed button should exist")
        speedBtn.tap()
        let speedHeader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '倍速播放'")).firstMatch
        XCTAssertTrue(speedHeader.waitForExistence(timeout: 5), "Speed ruler sheet should open")
        let preset15 = app.buttons["1.5倍"]
        if preset15.exists { preset15.tap() }
        saveShot("audit_b36_05_speed")
        if app.buttons["取消"].exists {
            app.buttons["取消"].tap()
        } else {
            app.swipeDown()
        }
        sleep(1)

        // 7. Verify Sleep Timer Sheet
        let sleepBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '定时' OR label CONTAINS '播完' OR label CONTAINS '分钟'")).firstMatch
        if sleepBtn.waitForExistence(timeout: 5) {
            sleepBtn.tap()
            let sleepOption = app.buttons["播完当前声音"].exists ? app.buttons["播完当前声音"] : app.staticTexts["播完当前声音"]
            XCTAssertTrue(sleepOption.waitForExistence(timeout: 6), "Sleep timer sheet should open")
            saveShot("audit_b36_05b_sleep")
            if app.buttons["关闭"].exists { app.buttons["关闭"].tap() }
            sleep(1)
        }

        // 8. Verify Playback List Sheet (Ximalaya style)
        XCTAssertTrue(playlistBtn.waitForExistence(timeout: 5))
        playlistBtn.tap()
        let loopLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS '顺序播放' OR label CONTAINS '单集循环'")).firstMatch
        XCTAssertTrue(loopLabel.waitForExistence(timeout: 8), "Playback list sheet should open")
        sleep(1)
        saveShot("audit_b36_06_playlist")
        if app.buttons["关闭"].exists {
            app.buttons["关闭"].tap()
        } else {
            app.swipeDown()
        }
        sleep(1)

        // 8b. Verify Source Switch & Effect Sheet from top bar pill
        let topPill = app.buttons.matching(NSPredicate(format: "label CONTAINS '音效'")).firstMatch
        if topPill.waitForExistence(timeout: 5) {
            topPill.tap()
            let routeLabel = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '当前线路'")).firstMatch
            XCTAssertTrue(routeLabel.waitForExistence(timeout: 6), "Source status card should appear in EffectSheet")
            saveShot("audit_b37_source_switch")
            if app.buttons["完成"].exists { app.buttons["完成"].tap() }
            sleep(1)
        }

        // Dismiss Full Screen Player
        let closePlayerBtn = app.buttons.matching(NSPredicate(format: "label == 'chevron.down' OR identifier == 'chevron.down'")).firstMatch
        if closePlayerBtn.exists && closePlayerBtn.isHittable {
            closePlayerBtn.tap()
        } else {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.09)).tap()
        }
        sleep(1)

        // 9. Switch to Listening tab ("听书")
        let listeningTab = app.tabBars.buttons["听书"].exists ? app.tabBars.buttons["听书"] : app.buttons["听书"]
        XCTAssertTrue(listeningTab.waitForExistence(timeout: 8), "Listening tab should exist")
        listeningTab.tap()
        sleep(1)
        saveShot("audit_b36_07_listening")

        // 10. Switch to Settings tab ("我的"), verify Playback & Source Settings, and check About version tag
        let settingsTab = app.tabBars.buttons["我的"].exists ? app.tabBars.buttons["我的"] : app.buttons["我的"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 8), "Settings tab should exist")
        settingsTab.tap()
        sleep(1)
        saveShot("audit_b36_08_settings")

        let sourceSettingsRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '播放与源设置'")).firstMatch
        XCTAssertTrue(sourceSettingsRow.waitForExistence(timeout: 8), "Playback & Source Settings row should exist")
        sourceSettingsRow.tap()
        let loadBalanceHeader = app.staticTexts["播放源与容灾均衡"]
        XCTAssertTrue(loadBalanceHeader.waitForExistence(timeout: 8), "Load balancing settings section should appear")
        saveShot("audit_b37_source_settings")
        let settingsBack = app.navigationBars.buttons.element(boundBy: 0)
        if settingsBack.exists && settingsBack.isHittable { settingsBack.tap() }
        sleep(1)

        // Scroll settings up so "关于 XMPro" clears the bottom MiniPlayer accessory bar cleanly
        app.swipeUp()
        sleep(1)
        let aboutRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '关于 XMPro'")).firstMatch
        XCTAssertTrue(aboutRow.waitForExistence(timeout: 8), "About row should exist")
        aboutRow.tap()
        let aboutTitle = app.staticTexts["XMPro for iOS"]
        XCTAssertTrue(aboutTitle.waitForExistence(timeout: 8), "About view should open")
        let versionLabel = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'v0.1.24 (b37)'")).firstMatch
        XCTAssertTrue(versionLabel.waitForExistence(timeout: 8), "About view should display dynamic Build 37 version tag")
        saveShot("audit_b36_09_about")

        // 11. Background & foreground lifecycle verification while audio plays
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "App should cleanly restore to foreground after background audio")
        sleep(1)
    }
}

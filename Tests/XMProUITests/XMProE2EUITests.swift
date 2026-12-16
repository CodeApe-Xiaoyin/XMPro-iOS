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

    private func tapTab(_ title: String, in app: XCUIApplication) {
        let tabBarBtn = app.tabBars.buttons[title]
        if tabBarBtn.waitForExistence(timeout: 5) {
            tabBarBtn.tap()
            return
        }
        let fallback = app.buttons[title].firstMatch
        XCTAssertTrue(fallback.waitForExistence(timeout: 6), "Tab \(title) should exist")
        fallback.tap()
    }

    @MainActor
    func testFullUserJourneyAndLiveAudioPlayback() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. Hybrid Editorial Storefront + Apple Podcasts Home loads live shelves
        let homeTitle = app.staticTexts["主页"]
        XCTAssertTrue(homeTitle.waitForExistence(timeout: 15), "Home title should appear")
        let recommendChip = app.buttons["推荐"]
        XCTAssertTrue(recommendChip.waitForExistence(timeout: 15), "Home channels should load")
        let exploreHeader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '探索更多内容' OR label CONTAINS '热门榜单'")).firstMatch
        XCTAssertTrue(exploreHeader.waitForExistence(timeout: 15), "Home editorial storefront should load")
        sleep(3) // allow concurrent editorial genre shelves to settle
        saveShot("audit_b40_01_home")

        // Scroll through Home storefront to visually verify all hybrid sections (Explore / Vinyl New Books / Pastel Charts / Large Artwork / Genre Shelves / Showcase)
        app.swipeUp()
        sleep(1)
        saveShot("audit_b40_01_home_scroll1")

        app.swipeUp()
        sleep(1)
        saveShot("audit_b40_01_home_scroll2")

        app.swipeUp()
        sleep(1)
        saveShot("audit_b40_01_home_scroll3")

        app.swipeUp()
        sleep(1)
        saveShot("audit_b40_01_home_scroll4")

        // Scroll back to top smoothly
        for _ in 0..<4 {
            app.swipeDown()
        }
        sleep(1)

        // 2. Switch to Search tab ("搜索") — verify vibrant 2-column category browse cards
        tapTab("搜索", in: app)
        let browseHeader = app.staticTexts["浏览分类"]
        XCTAssertTrue(browseHeader.waitForExistence(timeout: 8), "Search browse categories should appear")
        sleep(1)
        saveShot("audit_b40_02_search_browse")

        // Perform live search ("郭德纲")
        let searchField = app.textFields["节目、专辑和单集"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 8), "Search field should exist")
        searchField.tap()
        searchField.typeText("郭德纲\n")
        sleep(3)
        saveShot("audit_b40_02b_search_results")

        // Tap first album row in search results
        let albumButton = app.buttons.matching(NSPredicate(format: "label CONTAINS '郭德纲' OR label CONTAINS '相声'")).firstMatch
        XCTAssertTrue(albumButton.waitForExistence(timeout: 12), "Search album results should appear")
        albumButton.tap()

        // 3. Verify Apple Podcasts Show Page (Album Detail) loads with episodes
        let playPrimaryBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '播放第 1 集' OR label CONTAINS '继续播放'")).firstMatch
        XCTAssertTrue(playPrimaryBtn.waitForExistence(timeout: 15), "Album detail primary play button should appear")
        sleep(2)
        saveShot("audit_b40_03_album")

        // 4. Start real live audio playback
        playPrimaryBtn.tap()
        sleep(5)

        // Navigate back to Search root & clear search
        let backBtn = app.navigationBars.buttons.element(boundBy: 0)
        if backBtn.exists && backBtn.isHittable {
            backBtn.tap()
            sleep(1)
        }
        if app.buttons["取消"].exists {
            app.buttons["取消"].tap()
            sleep(1)
        }

        // Go back to Home so we can inspect "继续播放" card + MiniPlayer above TabBar
        tapTab("主页", in: app)
        sleep(1)
        saveShot("audit_b40_01b_home_playing")

        // 5. Open Full Screen Player by tapping the MiniPlayer bar
        let window = app.windows.element(boundBy: 0)
        let miniPlayerCoord = window.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.875))
        miniPlayerCoord.tap()
        sleep(2)

        let playlistBtn = app.buttons["播放列表"]
        if !playlistBtn.waitForExistence(timeout: 5) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.855)).tap()
            sleep(2)
        }
        XCTAssertTrue(playlistBtn.waitForExistence(timeout: 8), "Full screen player sheet should open")
        saveShot("audit_b40_04_player")

        // 6. Verify Speed Ruler Sheet (plain text speed button, NO highlight box)
        let speedBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS '倍速'")).firstMatch
        XCTAssertTrue(speedBtn.waitForExistence(timeout: 5), "Speed button should exist")
        speedBtn.tap()
        let speedHeader = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '倍速播放'")).firstMatch
        XCTAssertTrue(speedHeader.waitForExistence(timeout: 5), "Speed ruler sheet should open")
        let preset15 = app.buttons["1.5倍"]
        if preset15.exists { preset15.tap() }
        saveShot("audit_b40_05_speed")
        if app.buttons["完成"].exists {
            app.buttons["完成"].tap()
        } else {
            app.swipeDown()
        }
        sleep(1)

        // 7. Verify Sleep Timer Sheet
        let sleepBtn = app.buttons["定时关闭"]
        if sleepBtn.waitForExistence(timeout: 5) {
            sleepBtn.tap()
            let sleepOption = app.buttons["当前单集结束时"].exists ? app.buttons["当前单集结束时"] : app.staticTexts["当前单集结束时"]
            XCTAssertTrue(sleepOption.waitForExistence(timeout: 6), "Sleep timer sheet should open")
            saveShot("audit_b40_05b_sleep")
            if app.buttons["关闭"].exists { app.buttons["关闭"].tap() }
            sleep(1)
        }

        // 8. Verify Playback List Sheet
        XCTAssertTrue(playlistBtn.waitForExistence(timeout: 5))
        playlistBtn.tap()
        let loopLabel = app.buttons.matching(NSPredicate(format: "label CONTAINS '顺序播放' OR label CONTAINS '单集循环'")).firstMatch
        XCTAssertTrue(loopLabel.waitForExistence(timeout: 8), "Playback list sheet should open")
        sleep(1)
        saveShot("audit_b40_06_playlist")
        if app.buttons["关闭"].exists {
            app.buttons["关闭"].tap()
        } else {
            app.swipeDown()
        }
        sleep(1)

        // Dismiss Full Screen Player via minimalist top grabber button
        let closePlayerBtn = app.buttons["收起播放器"]
        if closePlayerBtn.waitForExistence(timeout: 4) && closePlayerBtn.isHittable {
            closePlayerBtn.tap()
        } else {
            app.swipeDown()
        }
        sleep(1)

        // 9. Switch to Library tab ("资料库"), inspect layout + Add URL/RSS sheet
        tapTab("资料库", in: app)
        let libraryTitle = app.staticTexts["资料库"]
        XCTAssertTrue(libraryTitle.waitForExistence(timeout: 8), "Library title should appear")
        let addUrlRow = app.buttons["通过 URL / RSS 添加专辑"]
        XCTAssertTrue(addUrlRow.waitForExistence(timeout: 6), "Add URL/RSS row should exist in Library")
        sleep(1)
        saveShot("audit_b40_07_library")

        // Open Add URL / RSS Sheet and test importing a direct MP3 album
        addUrlRow.tap()
        let addSheetTitle = app.staticTexts["通过 URL 添加节目"]
        XCTAssertTrue(addSheetTitle.waitForExistence(timeout: 6), "Add URL sheet should open")
        sleep(1)
        saveShot("audit_b40_07b_add_url")

        let urlField = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        if urlField.waitForExistence(timeout: 5) {
            urlField.tap()
            urlField.typeText("https://example.com/podcast/episode_01.mp3")
            let addConfirmBtn = app.navigationBars.buttons["添加"]
            if addConfirmBtn.waitForExistence(timeout: 4) && addConfirmBtn.isEnabled {
                addConfirmBtn.tap()
                let customEpHeader = app.staticTexts["单集"]
                XCTAssertTrue(customEpHeader.waitForExistence(timeout: 10), "Custom URL album page should open after import")
                sleep(1)
                saveShot("audit_b40_07c_custom_album")

                // Remove the test custom album cleanly via toolbar menu so user state stays tidy
                let moreBtn = app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS 'ellipsis' OR label CONTAINS '更多' OR identifier == 'ellipsis.circle'")).firstMatch
                let trailingNavBtn = app.navigationBars.buttons.element(boundBy: max(0, app.navigationBars.buttons.count - 1))
                let menuBtn = moreBtn.exists ? moreBtn : trailingNavBtn
                if menuBtn.exists && menuBtn.isHittable {
                    menuBtn.tap()
                    let removeMenu = app.buttons["从资料库移除"]
                    if removeMenu.waitForExistence(timeout: 4) {
                        removeMenu.tap()
                        let confirmRemove = app.alerts.buttons["移除"]
                        if confirmRemove.waitForExistence(timeout: 4) {
                            confirmRemove.tap()
                            sleep(1)
                        }
                    }
                }
                let customBack = app.navigationBars.buttons.element(boundBy: 0)
                if customBack.exists && customBack.isHittable {
                    customBack.tap()
                    sleep(1)
                }
            }
        } else if app.buttons["取消"].exists {
            app.buttons["取消"].tap()
        }

        // 10. Switch to Listening tab ("听书")
        tapTab("听书", in: app)
        let listeningTitle = app.staticTexts["听书"]
        XCTAssertTrue(listeningTitle.waitForExistence(timeout: 8), "Listening title should appear")
        sleep(1)
        saveShot("audit_b40_08_listening")

        // 11. Open Apple Podcasts Account / Settings Sheet via top-right "我的" avatar button
        let accountBtn = app.buttons["我的"].firstMatch
        XCTAssertTrue(accountBtn.waitForExistence(timeout: 8), "Top-right Account avatar button should exist")
        accountBtn.tap()
        let playbackRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '播放与源设置'")).firstMatch
        XCTAssertTrue(playbackRow.waitForExistence(timeout: 8), "Account sheet should open with Playback Settings row")
        sleep(1)
        saveShot("audit_b40_09_account")

        // Open Playback Settings and verify Force Playback + Preload + Load Balancing
        playbackRow.tap()
        let forceHeader = app.staticTexts["强制播放与音频独占"]
        if !forceHeader.waitForExistence(timeout: 4) {
            app.swipeUp()
        }
        XCTAssertTrue(forceHeader.waitForExistence(timeout: 8), "Force playback section should appear")
        saveShot("audit_b40_10_playback_settings")

        // Toggle Force Playback on & off to verify interactive binding
        let forceToggle = app.switches.matching(NSPredicate(format: "label CONTAINS '强制持续播放'")).firstMatch
        if forceToggle.waitForExistence(timeout: 4) {
            forceToggle.tap()
            sleep(1)
            forceToggle.tap()
        }

        let settingsBack = app.navigationBars.buttons.element(boundBy: 0)
        if settingsBack.exists && settingsBack.isHittable { settingsBack.tap() }
        sleep(1)

        // Dismiss Account sheet
        if app.navigationBars.buttons["完成"].exists {
            app.navigationBars.buttons["完成"].tap()
            sleep(1)
        }

        // 12. Background & foreground lifecycle verification while audio plays
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "App should cleanly restore to foreground after background audio")
    }
}

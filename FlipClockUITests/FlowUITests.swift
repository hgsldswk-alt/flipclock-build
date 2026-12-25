import XCTest
import UIKit

final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!
    private var lastUIAction = "set up"
    private var recordingDiagnostics = false

    override func setUp() {
        continueAfterFailure = false; app = XCUIApplication(); XCUIDevice.shared.orientation = .portrait
        executionTimeAllowance = 600
    }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait; app.terminate() }

    func testAAAWarmUpSimulator() {
        XCTExpectFailure("云端模拟器首次启动可能超时", strict: false)
        app.launchArguments = ["-ui-testing", "-reset", "-skip-first-paywall"]
        app.launch()
        app.terminate()
    }

    override func record(_ issue: XCTIssue) {
        if issue.compactDescription.contains("Failed to terminate") {
            print("Ignored simulator terminate failure: \(issue.compactDescription)")
            return
        }
        if !recordingDiagnostics, let app {
            recordingDiagnostics = true
            defer { recordingDiagnostics = false }
            let state = app.state
            print("UI failure at \(lastUIAction) [\(state)]: \(issue.compactDescription)")
            if state == .runningForeground {
                let tree = app.debugDescription
                let identifiers = ["clockSurface", "clockMenuActions", "orientationMenu", "openPicker",
                                   "startPomodoro", "openTimers", "openShare", "openSettings", "backToClock",
                                   "focusTitle", "toggleTimer", "lapStopwatch", "closeFacePicker", "facePreview",
                                   "sharePreview", "closeShare", "closeSettings", "timeFormat", "openPaywall",
                                   "closePaywall", "continueFreeOnFirstLaunch", "openMoreClockActions", "premiumPreviewTitle",
                                   "confirmPremiumPreview", "cancelPremiumPreview", "timerCompleted",
                                   "focusRemaining", "countdownSeconds", "applyTimerDuration", "closeTimerDuration",
                                   "keepCurrentTimer", "confirmTimerReplacement", "exportFocusHistory",
                                   "focusExportError", "retryFocusExport"]
                let keyElements = tree.split(separator: "\n").filter { line in
                    identifiers.contains { line.contains("identifier: '\($0)'") }
                        || line.contains("NavigationBar,") || line.contains("Alert,")
                        || line.contains("Sheet,") || line.contains("Popover,")
                }
                print("UI key elements:")
                print(keyElements.isEmpty ? "(none found in accessibility hierarchy)" : keyElements.joined(separator: "\n"))

                let hierarchy = XCTAttachment(string: tree)
                hierarchy.name = "ui-failure-accessibility"
                hierarchy.lifetime = .keepAlways
                add(hierarchy)
                let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                screenshot.name = "ui-failure-screen"
                screenshot.lifetime = .keepAlways
                add(screenshot)
            }
        }
        super.record(issue)
    }

    private func launch(_ extra: [String] = [], reset: Bool = true, language: String = "zh-Hans", locale: String = "zh_CN",
                        ready identifier: String = "clockSurface") {
        lastUIAction = "launch, expecting \(identifier)"
        let welcomeFlags = extra.contains("-first-paywall") ? [] : ["-skip-first-paywall"]
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            + (reset ? ["-reset"] : []) + welcomeFlags + extra
        app.launch()
        XCTAssertTrue(app.buttons[identifier].waitForExistence(timeout: 8), identifier)
    }
    private func tap(_ identifier: String, scrollingIn scrollView: XCUIElement? = nil) {
        tap(app.buttons[identifier], named: identifier, scrollingIn: scrollView)
    }
    private func tap(_ button: XCUIElement, named identifier: String, scrollingIn scrollView: XCUIElement? = nil) {
        lastUIAction = "find tappable \(identifier) after \(lastUIAction)"
        if let scrollView {
            if !button.waitForExistence(timeout: 2) || !wait(timeout: 2, { button.isHittable }) {
                for _ in 0..<3 {
                    if button.exists && button.isHittable { break }
                    scrollView.swipeUp()
                }
            }
        } else {
            XCTAssertTrue(button.waitForExistence(timeout: 7), identifier)
        }
        if scrollView == nil, identifier != "clockSurface", !wait(timeout: 4, { button.isHittable }) {
            for _ in 0..<3 where !button.isHittable { app.swipeUp() }
        }
        if !wait(timeout: 3, { button.exists && button.isHittable && button.isEnabled }) {
            let tree = XCTAttachment(string: app.debugDescription); tree.name = "tree-" + identifier; tree.lifetime = .keepAlways; add(tree)
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let state = button.exists ? "hittable=\(button.isHittable) enabled=\(button.isEnabled) frame=\(button.frame)" : "missing"
            let alerts = (app.alerts.allElementsBoundByIndex + springboard.alerts.allElementsBoundByIndex).map { $0.label }
            let bars = app.navigationBars.allElementsBoundByIndex.map { $0.identifier }
            XCTFail("\(identifier) must be visible and enabled | \(state) alerts=\(alerts) bars=\(bars) window=\(app.frame) after=\(lastUIAction.suffix(160))")
        }
        lastUIAction = "tap \(identifier)"
        button.tap()
    }
    private func scrollContainer(containing type: XCUIElement.ElementType, identifier: String) -> XCUIElement {
        let containers = [app.collectionViews, app.tables, app.scrollViews].map {
            $0.containing(type, identifier: identifier).firstMatch
        }
        return containers.first(where: { $0.exists }) ?? containers[2]
    }
    private func tapPresentedButton(_ label: String, identifier: String? = nil) {
        lastUIAction = "find presented button \(identifier ?? label)"
        var button: XCUIElement?
        let labeled = app.buttons.matching(NSPredicate(format: "label == %@", label))
        let queries = identifier.map { [app.buttons.matching(identifier: $0), labeled] } ?? [labeled]
        XCTAssertTrue(wait(timeout: 7) {
            for query in queries {
                if let match = query.allElementsBoundByIndex.first(where: { $0.isHittable && $0.isEnabled }) {
                    button = match
                    return true
                }
            }
            return false
        }, "\(label) must be tappable in the presented menu or dialog")
        guard let button else { return }
        lastUIAction = "tap presented button \(identifier ?? label)"
        button.tap()
    }
    private func tapClockMenuAction(_ identifier: String) {
        if identifier == "openShare" { tap("openMoreClockActions") }
        tap(identifier)
    }
    private func menu() {
        if app.buttons["openMoreClockActions"].isHittable { return }
        tap("clockSurface")
        XCTAssertTrue(wait(timeout: 6) { self.app.buttons["openMoreClockActions"].isHittable })
    }
    private func wait(timeout: TimeInterval = 8, _ condition: @escaping () -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed || condition()
    }
    private func shot(_ name: String) throws {
        lastUIAction = "capture \(name)"
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_SHOTS_DIR"], !folder.isEmpty {
            do {
                let url = URL(fileURLWithPath: folder, isDirectory: true)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try png.write(to: url.appendingPathComponent(name + ".png"))
            } catch {
                let note = XCTAttachment(string: "Use xcresult attachment when host SHOTS_DIR is outside the simulator sandbox: \(error)")
                note.lifetime = .keepAlways; add(note)
            }
        }
    }
    func testUntranslatedLanguageShowsEnglish() throws {
        launch(["-demo", "-settings"], language: "tr", locale: "tr_TR", ready: "closeSettings")
        try shot("flow-fallback-tr-settings")
        XCTAssertTrue(app.staticTexts["Settings"].firstMatch.exists, app.debugDescription)
        let labels = [app.staticTexts, app.switches, app.buttons].flatMap { $0.allElementsBoundByIndex.map { $0.label } }
        XCTAssertEqual(labels.filter { $0.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }, [])
    }
    func testClockFaceFocusPauseShareAndSettings() throws {
        launch(["-premium"])
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "ink")
        try shot("flow-01-first-clock")
        menu(); tap("quickFace-paper")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].value as? String == "paper" })
        try shot("flow-02-paper-menu")
        menu()
        tapClockMenuAction("startPomodoro")
        XCTAssertTrue(app.buttons["toggleTimer"].waitForExistence(timeout: 5)); XCTAssertTrue(app.staticTexts["focusTitle"].label.contains("专注"))
        try shot("flow-03-focus-started")
        tap("toggleTimer"); XCTAssertEqual(app.buttons["toggleTimer"].label, "继续")
        try shot("flow-04-paused")
        tap("backToClock"); menu(); tapClockMenuAction("openPicker"); tap("face-olive")
        try shot("flow-05-olive-picker"); tap("closeFacePicker")
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "olive")
        menu(); tapClockMenuAction("openShare")
        XCTAssertTrue(app.images["sharePreview"].waitForExistence(timeout: 10)); XCTAssertTrue(app.buttons["shareImage"].exists)
        try shot("flow-06-share"); tap("closeShare")
        menu(); tapClockMenuAction("openSettings"); tap("timeFormat")
        tapPresentedButton("12 小时制")
        try shot("flow-07-settings-twelve"); tap("closeSettings")
        XCTAssertTrue(wait {
            let label = self.app.buttons["clockSurface"].label
            return label.hasSuffix("上午") || label.hasSuffix("下午")
        })
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(wait { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height })
        try shot("flow-08-landscape")
        app.terminate(); launch(reset: false, ready: "toggleTimer")
        XCTAssertTrue(app.buttons["toggleTimer"].waitForExistence(timeout: 8)); XCTAssertEqual(app.buttons["toggleTimer"].label, "继续")
        tap("backToClock"); XCTAssertEqual(app.buttons["clockSurface"].value as? String, "olive")
    }
    func testCountdownStopwatchAndLaps() throws {
        launch(["-premium"]); menu(); tapClockMenuAction("openTimers"); tap("duration-60s")
        XCTAssertTrue(app.buttons["toggleTimer"].waitForExistence(timeout: 5)); tap("toggleTimer")
        XCTAssertEqual(app.buttons["toggleTimer"].label, "继续"); tap("toggleTimer")
        XCTAssertEqual(app.buttons["toggleTimer"].label, "暂停")
        tap("timerMore"); tapPresentedButton("结束计时")
        menu(); tapClockMenuAction("openTimers"); tap("openStopwatch")
        XCTAssertTrue(app.buttons["lapStopwatch"].waitForExistence(timeout: 5)); tap("lapStopwatch")
        XCTAssertTrue(app.staticTexts["第 1 次"].exists)
        try shot("flow-09-stopwatch-lap")
        tap("toggleStopwatch"); tap("resetStopwatch"); XCTAssertFalse(app.staticTexts["第 1 次"].exists)
    }
    @MainActor func testScreenshotScreens() throws {
        try captureStoreScreens(language: "zh-Hans", locale: "zh_CN", pickerTitle: "表盘")
    }
    @MainActor func testScreenshotScreensEnglish() throws {
        try captureStoreScreens(language: "en", locale: "en_US", pickerTitle: "Clock faces")
    }
    @MainActor func testScreenshotScreensTraditionalChinese() throws {
        try captureStoreScreens(language: "zh-Hant", locale: "zh_TW", pickerTitle: "錶面")
    }
    @MainActor func testScreenshotScreensJapanese() throws {
        try captureStoreScreens(language: "ja", locale: "ja_JP", pickerTitle: "文字盤")
    }
    @MainActor private func captureStoreScreens(language: String, locale: String, pickerTitle: String) throws {
        func launchDemo(_ arguments: [String], ready: String = "clockSurface") {
            launch(["-demo"] + arguments, language: language, locale: locale, ready: ready)
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            let prefix = "store-\(language)-ipad-"
            func capture(_ name: String, orientation: UIDeviceOrientation) throws {
                lastUIAction = "rotate to \(orientation) for \(prefix + name)"
                XCUIDevice.shared.orientation = orientation
                XCTAssertTrue(wait {
                    let frame = self.app.windows.firstMatch.frame
                    return orientation.isLandscape ? frame.width > frame.height : frame.height > frame.width
                }, "\(prefix + name) must match its capture orientation")
                try shot(prefix + name)
            }
            launchDemo(["-face", "ink"])
            try capture("01-ink-landscape", orientation: .landscapeLeft)
            try capture("03-ink-portrait", orientation: .portrait)
            app.terminate(); launchDemo(["-settings"], ready: "closeSettings")
            let dim = app.sliders["clockDim"]
            XCTAssertTrue(dim.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(dim.frame.width, 0)
            XCTAssertLessThanOrEqual(dim.frame.width, 600)
            try capture("07-settings", orientation: .portrait)
            app.terminate(); launchDemo(["-face", "nixie"])
            XCTAssertEqual(app.buttons["clockSurface"].value as? String, "nixie")
            try capture("09-nixie-portrait", orientation: .portrait)
            try capture("10-nixie-landscape", orientation: .landscapeRight)
            app.terminate(); launchDemo(["-paywall"], ready: "closePaywall")
            let paywall = app.navigationBars.firstMatch
            XCTAssertTrue(paywall.waitForExistence(timeout: 5))
            XCTAssertLessThanOrEqual(paywall.frame.width, 600)
            try capture("11-paywall", orientation: .landscapeRight)
            return
        }
        let prefix = "store-\(language)-"
        launchDemo(["-face", "ink", "-landscape-hint"])
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(wait { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height })
        try shot(prefix + "01-ink-landscape")
        menu(); tap("quickFace-paper")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].value as? String == "paper" })
        try shot(prefix + "02-paper-menu")
        app.terminate(); XCUIDevice.shared.orientation = .portrait
        launchDemo(["-face", "oat"])
        XCTAssertTrue(wait { self.app.windows.firstMatch.frame.height > self.app.windows.firstMatch.frame.width })
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "oat")
        try shot(prefix + "03-oat-portrait")
        app.terminate(); launchDemo(["-focus"], ready: "toggleTimer"); try shot(prefix + "04-focus")
        app.terminate(); launchDemo(["-picker", "-face", "olive"], ready: "closeFacePicker")
        XCTAssertTrue(app.navigationBars[pickerTitle].waitForExistence(timeout: 5))
        try shot(prefix + "05-picker")
        app.terminate(); launchDemo(["-share", "-face", "paper"], ready: "closeShare")
        XCTAssertTrue(app.images["sharePreview"].waitForExistence(timeout: 10)); try shot(prefix + "06-share")
        app.terminate(); launchDemo(["-settings"], ready: "closeSettings"); try shot(prefix + "07-settings")
        app.terminate(); launchDemo(["-milestone"], ready: "backToClock")
        XCTAssertTrue(app.images["milestoneCard-hours-100"].waitForExistence(timeout: 10)); try shot(prefix + "08-milestone")
        app.terminate(); launchDemo(["-face", "nixie"])
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "nixie")
        try shot(prefix + "09-nixie-portrait")
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(wait { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height })
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "nixie")
    }
    @MainActor func testPhysicalClockFaces() throws {
        for face in ["board", "rain", "flight"] {
            launch(["-demo", "-countdown", "-face", face], language: "en", locale: "en_US")
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(wait { self.app.windows.firstMatch.frame.width > self.app.windows.firstMatch.frame.height })
            XCTAssertEqual(app.buttons["clockSurface"].value as? String, face)
            sleep(1)
            try shot("physical-" + face + "-landscape")
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(wait { self.app.windows.firstMatch.frame.height > self.app.windows.firstMatch.frame.width })
            try shot("physical-" + face + "-portrait")
            app.terminate()
        }
    }

    func testDuoInnerDisplayClock() throws {
        let device = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? ""
        try XCTSkipUnless(device.contains("Duo"), "not an iPhone Duo simulator")
        launch(["-demo"])
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].isHittable })
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "duo-inner-clock"; shot.lifetime = .keepAlways; add(shot)
    }
    func testFoldPreviewKeepsClockAboveFold() {
        launch(["-demo", "-fold-preview"])
        let window = app.windows.firstMatch.frame
        let surface = app.buttons["clockSurface"].frame
        let safeTop = app.otherElements["safeAreaProbe"].frame.minY  // 换无灵动岛机型（顶部 20/47pt）也准
        XCTAssertLessThanOrEqual(surface.minY, safeTop + 1, "clock starts at the top of the safe area")
        XCTAssertLessThanOrEqual(surface.maxY, window.midY + 2, "clock must stay above the fold")
        XCTAssertGreaterThan(surface.height, window.height * 0.3)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "duo-fold"; shot.lifetime = .keepAlways; add(shot)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        XCTAssertTrue(wait { self.app.buttons["startPomodoro"].exists })
    }
    func testRegularClockStillFillsScreen() {
        launch(["-demo"])
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(app.buttons["clockSurface"].waitForExistence(timeout: 10))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
        XCTAssertTrue(wait(timeout: 6) { self.app.buttons["openMoreClockActions"].isHittable }, "tap at the very top edge opens the menu")
        let safe = app.otherElements["safeAreaProbe"].frame, digits = app.otherElements["clockDigits"].frame
        XCTAssertFalse(safe.isEmpty || digits.isEmpty, "probes missing")
        XCTAssertTrue(safe.insetBy(dx: -1, dy: -1).contains(digits), "digits stay inside the safe area: \(digits) in \(safe)")
    }
    func testFreshOfflineClockStartsPomodoroInTwoTaps() {
        launch(["-fresh-offline"])
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].isHittable })
        tap("clockSurface")
        XCTAssertTrue(wait { self.app.buttons["startPomodoro"].isHittable })
        tap("startPomodoro")
        XCTAssertTrue(app.buttons["toggleTimer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["focusTitle"].label.contains("专注"))
    }

    func testFirstOpenShowsClosablePaywallOnce() {
        let flags = ["-paid-mode", "-first-paywall"]
        launch(flags, ready: "closePaywall")
        let paywall = app.navigationBars["解锁高级版"]
        XCTAssertTrue(paywall.waitForExistence(timeout: 5))
        XCTAssertTrue(wait { self.app.buttons["continueFreeOnFirstLaunch"].isHittable })
        tap("closePaywall")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].isHittable })
        menu()
        XCTAssertTrue(wait { self.app.buttons["startPomodoro"].isHittable })
        app.terminate()

        launch(flags, reset: false)
        XCTAssertFalse(paywall.waitForExistence(timeout: 3))
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].isHittable })
    }

    func testPendingWidgetDeepLinkIsReplayedAfterInitialEntitlementCheck() {
        launch(["-widget-link"])
        XCTAssertTrue(app.buttons["confirmPremiumPreview"].waitForExistence(timeout: 5))
        tap("cancelPremiumPreview")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].isHittable })
    }

    func testPaywallShowsPurchaseAndRestoreFeedbackInline() {
        let cases = [
            ("pending", "buyPro", "购买正在等待批准。"),
            ("unverified", "buyPro", "无法验证购买，请尝试恢复购买。"),
            ("purchaseFailed", "buyPro", "购买未完成，请稍后重试。"),
            ("restored", "paywallRestore", "已恢复购买权益。"),
            ("nothingToRestore", "paywallRestore", "未找到可恢复的购买权益。"),
            ("restoreFailed", "paywallRestore", "恢复购买失败，请稍后重试。")
        ]
        for (fixture, button, message) in cases {
            launch(["-paywall", "-commerce-result", fixture], ready: "closePaywall")
            tap(button)
            let status = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", message)).firstMatch
            XCTAssertTrue(status.waitForExistence(timeout: 5), fixture)
            XCTAssertTrue(wait { self.app.buttons["closePaywall"].isHittable })
            XCTAssertFalse(app.alerts.firstMatch.exists)
            app.terminate()
        }
    }

    func testShortCountdownAndEditPreserveSeconds() {
        launch(); menu(); tap("openTimers")
        XCTAssertEqual(app.buttons["duration-90s"].label, "01:30")
        tap("duration-30s")
        tap("toggleTimer")
        XCTAssertEqual(app.buttons["toggleTimer"].label, "继续")
        tap("timerMore"); tapPresentedButton("改时长", identifier: "editTimerDuration")
        let seconds = app.textFields["countdownSeconds"]
        XCTAssertTrue(wait(timeout: 5) { seconds.exists && seconds.isHittable })
        let before = seconds.value as? String ?? ""
        XCTAssertTrue((1...30).contains(Int(before) ?? 0))
        seconds.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        seconds.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: before.count) + "45")
        XCTAssertTrue(wait(timeout: 5) { seconds.value as? String == "45" }, "seconds field must contain 45")
        let hideKeyboard = app.keyboards.buttons.matching(NSPredicate(
            format: "label ==[c] %@ OR label == %@", "Hide keyboard", "隐藏键盘"
        )).firstMatch
        if hideKeyboard.exists && hideKeyboard.isHittable {
            hideKeyboard.tap()
        }
        let form = scrollContainer(containing: .textField, identifier: "countdownSeconds")
        let closeEditor = app.buttons["closeTimerDuration"]
        tap("applyTimerDuration", scrollingIn: form)
        XCTAssertTrue(wait { !closeEditor.exists }, "Apply must dismiss the duration editor")
        let remaining = app.descendants(matching: .any)["focusRemaining"].firstMatch
        XCTAssertTrue(wait { remaining.exists && remaining.label == "00:45" }, "paused countdown must show 00:45")
        XCTAssertEqual(app.buttons["toggleTimer"].label, "继续")
    }

    func testCustomLongCountdownDisplaysHours() {
        launch(); menu(); tap("openTimers")
        for (field, original, digit) in [("countdownMinutes", "20", "0"), ("countdownHours", "0", "3")] {
            let input = app.textFields[field]
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            if !input.isHittable { app.swipeUp() }
            XCTAssertTrue(input.isHittable)
            input.tap()
            input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count) + digit)
        }
        tap("startCustomCountdown")
        let remaining = app.descendants(matching: .any)["focusRemaining"].firstMatch
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        XCTAssertEqual(remaining.label.split(separator: ":").count, 3)
    }

    func testRunningTimerCanBeKeptOrReplaced() {
        launch(); menu(); tap("startPomodoro")
        tap("backToClock"); menu(); tap("openTimers"); tap("duration-90s")
        tapPresentedButton("继续原计时", identifier: "keepCurrentTimer")
        let title = app.staticTexts["focusTitle"]
        XCTAssertTrue(wait { title.exists && title.label.contains("专注") })

        tap("backToClock"); menu(); tap("openTimers"); tap("duration-90s")
        tapPresentedButton("替换计时", identifier: "confirmTimerReplacement")
        XCTAssertTrue(wait { title.exists && title.label == "倒计时" })
    }

    func testCompletedCountdownDoesNotOfferReturnToRunningTimer() {
        launch(["-short-timer"], ready: "backToClock")
        XCTAssertTrue(app.staticTexts["timerCompleted"].waitForExistence(timeout: 7))
        let completion = app.scrollViews.containing(.staticText, identifier: "timerCompleted").firstMatch
        tap(completion.buttons["返回时钟"].firstMatch, named: "完成页返回时钟", scrollingIn: completion)
        XCTAssertTrue(app.buttons["clockSurface"].waitForExistence(timeout: 5), "return from completion to clock")
        menu(); tap("openTimers")
        XCTAssertTrue(app.buttons["duration-30s"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["returnToTimer"].exists)
    }

    func testTimerNotificationFailureCanBeRetriedOnTimerPage() {
        launch(["-schedule-failure"]); menu(); tap("startPomodoro")
        let error = app.staticTexts["timerScheduleError"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        tap("retryTimerNotification")
        XCTAssertTrue(wait { !error.exists })
        XCTAssertEqual(app.buttons["toggleTimer"].label, "暂停")
    }

    func testNarrowLargeTextMenuShowsCommonActionsAnd44PointSwatches() {
        launch(["-narrow-clock-menu", "-clipboard-code", "fixture", "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL"],
               language: "en", locale: "en_US")
        menu()
        for action in ["startPomodoro", "openTimers", "openSettings"] {
            XCTAssertTrue(app.buttons[action].isHittable, action)
        }
        let swatch = app.buttons["quickFace-paper"]
        XCTAssertTrue(swatch.isHittable)
        XCTAssertGreaterThanOrEqual(swatch.frame.width, 44 - 0.01)
        XCTAssertGreaterThanOrEqual(swatch.frame.height, 44 - 0.01)
        XCTAssertFalse(app.buttons["openShare"].exists)
        tap("openMoreClockActions")
        XCTAssertTrue(app.buttons["openShare"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["pasteCode"].firstMatch.exists)
    }

    func testShareRenderFailureKeepsPreviewAndCanRetry() {
        launch(["-share", "-share-render-failure"], ready: "closeShare")
        let preview = app.images["sharePreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        tap("1:1")
        let error = app.staticTexts["shareRenderError"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.exists)
        tap("retryShareRender")
        XCTAssertTrue(wait { !error.exists })
        XCTAssertTrue(preview.exists)
    }

    func testOpeningSharePreservesClipboardAndTopicCopyIsExplicit() {
        let faceCode = "#FlipClock#eJyrVipTsjLUUUpLTE5VsqoG054uSlZKBYkFqUVKtbUApF8KRQ#"
        launch(["-share", "-clipboard-code", faceCode], ready: "closeShare")
        XCTAssertTrue(app.images["sharePreview"].waitForExistence(timeout: 10))
        tap("closeShare")
        menu(); tap("openMoreClockActions"); tap("pasteCode")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].value as? String == "paper" })

        menu(); tapClockMenuAction("openShare")
        tap("copyShareTopic")
        XCTAssertTrue(app.staticTexts["shareCopyFeedback"].waitForExistence(timeout: 5))
    }

    func testCSVExportFailureAppearsInlineAndCanRetry() {
        launch(["-premium", "-focus", "-csv-failure"], ready: "toggleTimer")
        tap("openStatistics"); tap("exportFocusHistory")
        let error = app.staticTexts["focusExportError"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let history = scrollContainer(containing: .staticText, identifier: "focusExportError")
        tap("retryFocusExport", scrollingIn: history)
        XCTAssertTrue(wait { !error.exists })
    }

    func testFreshInstallCanFocusAndShowsPaywallAfterOneThemePreview() throws {
        launch(["-paid-mode", "-first-paywall"], ready: "continueFreeOnFirstLaunch")
        XCTAssertTrue(app.navigationBars["解锁高级版"].waitForExistence(timeout: 5))
        tap("continueFreeOnFirstLaunch")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].isHittable })
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "ink")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["premiumPreviewTitle"].exists)
        menu(); tapClockMenuAction("startPomodoro")
        XCTAssertTrue(app.buttons["toggleTimer"].waitForExistence(timeout: 5))
        tap("backToClock")
        menu(); tapClockMenuAction("openPicker"); tap("face-olive")
        let preview = app.staticTexts["premiumPreviewTitle"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.label, "高级功能可免费体验 1 次")
        XCTAssertFalse(app.alerts["高级功能可免费体验 1 次"].exists)
        tap("cancelPremiumPreview")
        XCTAssertTrue(wait { !preview.exists }, "preview closes when cancelled")
        tap("face-olive")
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        tap("confirmPremiumPreview")
        tap("closeFacePicker")
        XCTAssertTrue(wait { self.app.buttons["clockSurface"].value as? String == "olive" })
        app.terminate()
        launch(["-paid-mode"], reset: false, ready: "backToClock")
        tap("backToClock")
        XCTAssertEqual(app.buttons["clockSurface"].value as? String, "ink")
        menu(); tapClockMenuAction("openPicker"); tap("face-olive")
        XCTAssertTrue(app.navigationBars["解锁高级版"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["buyPro"].exists)
        XCTAssertTrue(app.buttons["paywallRestore"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "高级功能还剩")).firstMatch.exists)
        try shot("paid-01-paywall")
    }
    func testSettingsUpgradeCardIsImmediatelyAvailable() {
        launch(["-settings"], ready: "closeSettings")
        XCTAssertTrue(wait { self.app.buttons["openPaywall"].isHittable })
        tap("openPaywall")
        XCTAssertTrue(app.navigationBars["解锁高级版"].waitForExistence(timeout: 5))
    }
    func testSixthPresetOpensPaywallWithoutUsingAPreview() {
        launch(["-saved-presets"])
        menu(); tapClockMenuAction("openTimers"); tap("saveTimerPreset")
        XCTAssertTrue(app.navigationBars["解锁高级版"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["premiumPreviewTitle"].exists)
    }
    func testPaywallShowsRemainingDaysOnlyForEligibleLegacyUser() {
        launch(["-paywall", "-legacy-trial"], ready: "closePaywall")
        XCTAssertTrue(app.navigationBars["解锁高级版"].exists)
        XCTAssertTrue(app.staticTexts["高级功能还剩 30 天"].exists)
    }
}

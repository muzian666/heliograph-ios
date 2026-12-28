import XCTest

/// Walks the interface as a person would and keeps a picture of every page.
///
/// The pictures are written to the folder named by the HELIO_SHOTS environment
/// variable when the test runs (`TEST_RUNNER_HELIO_SHOTS=/some/folder`), so that
/// they can be looked at afterwards. The text typed is ASCII on purpose: the
/// synthesised keyboard of a test cannot type Chinese through an input method.
@MainActor
final class HeliographUITests: XCTestCase {
    private var app: XCUIApplication!
    private var shotsFolder: URL? {
        ProcessInfo.processInfo.environment["HELIO_SHOTS"].map { URL(fileURLWithPath: $0) }
    }

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        if let shotsFolder {
            try? screenshot.pngRepresentation.write(to: shotsFolder.appendingPathComponent("\(name).png"))
        }
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Waits, and when the wait fails says what the screen does show, so that a log explains a failure by itself.
    @discardableResult
    private func appears(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 8) -> Bool {
        let found = element.waitForExistence(timeout: timeout)
        if !found {
            print("!! \(what) did not appear. The screen shows:\n\(app.debugDescription)")
        }
        return found
    }

    private func waitForGone(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 8) {
        if !element.waitForNonExistence(timeout: timeout) {
            print("!! \(what) did not go away. The screen shows:\n\(app.debugDescription)")
            XCTFail("\(what) did not go away")
        }
    }

    /// Puts the keyboard away, so that what it covers can be tapped: the page's own Done key on the keyboard.
    private func dismissKeyboard() {
        let done = app.buttons["完成"].firstMatch.exists ? app.buttons["完成"].firstMatch : app.buttons["Done"].firstMatch
        XCTAssertTrue(appears(done, "the Done key on the keyboard"))
        done.tap()
    }

    /// A remark the app shows at the foot of the screen, found by how it begins: the icon beside the
    /// words can share their element, so an exact match on the words alone is not to be relied on.
    private func remark(_ beginning: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", beginning)).firstMatch
    }

    /// The start screen's choice card, found by a phrase of its description.
    private func choice(_ phrase: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", phrase)).firstMatch
    }

    func testWalkEveryPageInChinese() {
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        let send = choice("循环显示")
        XCTAssertTrue(appears(send, "the Send choice"), "the start screen")
        shot("01-home")

        // --- the settings sheet ---
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["无操作时自动清空"], "the settings"))
        shot("02-settings")
        app.buttons["完成"].firstMatch.tap()
        waitForGone(app.staticTexts["无操作时自动清空"], "the settings sheet")

        // --- the staging area, empty ---
        app.buttons["暂留区：已接收、可继续转发的内容"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["暂留区是空的"], "the empty staging area"))
        shot("03-staging-empty")
        app.buttons["关闭"].firstMatch.tap()
        waitForGone(app.staticTexts["暂留区是空的"], "the staging sheet")

        // --- compose: text, then a passphrase ---
        XCTAssertTrue(appears(send, "the Send choice, back on the start screen"))
        send.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(appears(editor, "the text editor"))
        shot("04-send")
        editor.tap()
        editor.typeText(String(repeating: "wallet bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq ", count: 14))
        shot("05-send-text")
        dismissKeyboard()
        let passphrase = app.buttons["口令加密"].firstMatch
        XCTAssertTrue(appears(passphrase, "the passphrase choice"))
        passphrase.tap()
        let hint = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "接收端输入相同的口令即可")).firstMatch
        XCTAssertTrue(appears(hint, "the passphrase field"))
        shot("06-send-passphrase")

        // --- the stage ---
        let start = app.buttons["开始传输"].firstMatch
        XCTAssertTrue(appears(start, "the start button"))
        XCTAssertTrue(start.isEnabled, "the transfer can start")
        start.tap()
        // The stage is up once it offers to end the transfer; the key derivation takes a moment.
        let end = app.buttons["结束传输"].firstMatch
        XCTAssertTrue(appears(end, "the stage", timeout: 90))
        // Let the push animation finish before the picture.
        sleep(1)
        shot("07-stage")
        // The check code as the sending screen shows it, and the counter cycling.
        let code = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9A-F]{8} ···· [0-9A-F]{8}")).firstMatch
        XCTAssertTrue(appears(code, "the check code"))
        XCTAssertTrue(appears(app.staticTexts["文本消息"], "what is being sent"))
        // The full check code on request, and the passphrase.
        app.buttons["完整 SHA-256"].firstMatch.tap()
        let groupedHash = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "([0-9A-F]{8} ){7}[0-9A-F]{8}")).firstMatch
        XCTAssertTrue(appears(groupedHash, "the full check code"))
        shot("08-stage-hash")
        app.buttons["显示"].firstMatch.tap()
        shot("09-stage-passphrase")
        app.swipeUp()
        shot("10-stage-foot")
        app.buttons["结束传输"].firstMatch.tap()
        XCTAssertTrue(appears(send, "the start screen after the transfer"))

        // --- receive, on a simulator without a camera ---
        let receive = choice("扫描二维码")
        XCTAssertTrue(appears(receive, "the Receive choice"))
        receive.tap()
        XCTAssertTrue(appears(app.staticTexts["接收"], "the receive page"))
        shot("12-receive")
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(appears(send, "the start screen after receive"))
        // Let the pop animation finish before tapping the toolbar.
        sleep(1)

        // --- the wipe says there is nothing to wipe: a transfer that has ended left no draft behind ---
        app.buttons["立即销毁页面内的全部内容"].firstMatch.tap()
        XCTAssertTrue(appears(remark("当前没有需要清空的内容"), "the nothing-to-wipe remark"))
        shot("13-nothing-to-wipe")
    }

    func testDraftIsWorkSoWipeAsksInEnglish() {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        let send = choice("cycle until")
        XCTAssertTrue(appears(send, "the Send choice"))
        shot("20-home-en")
        send.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(appears(editor, "the text editor"))
        editor.tap()
        editor.typeText("hello from the test")
        shot("21-send-text-en")
        dismissKeyboard()
        // A draft counts as work, so the wipe on this page asks first.
        app.buttons["Destroy everything on this page right now"].firstMatch.tap()
        let confirm = app.buttons["Wipe everything"].firstMatch
        XCTAssertTrue(appears(confirm, "the wipe confirmation"))
        shot("22-wipe-confirm-en")
        confirm.tap()
        XCTAssertTrue(appears(remark("Everything has been wiped."), "the wiped remark"))
        // Everything is gone and the app is back on the start screen, with nothing left to wipe.
        XCTAssertTrue(appears(send, "the start screen after the wipe"))
        app.buttons["Destroy everything on this page right now"].firstMatch.tap()
        XCTAssertTrue(appears(remark("There is nothing to wipe."), "the nothing-to-wipe remark"))
        shot("23-wiped-en")
    }

    /// What the walk does not reach: the three assurances at the foot of the start screen, and the file
    /// picker on the send page — both dressed in the page's own illustrations.
    func testAssurancesAndFilePickerInChinese() {
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        XCTAssertTrue(appears(choice("循环显示"), "the start screen"))
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(appears(app.staticTexts["人工核对"], "the third assurance"))
        shot("01-home-assurances")

        app.swipeDown()
        app.swipeDown()
        XCTAssertTrue(appears(choice("循环显示"), "the start screen again"))
        choice("循环显示").tap()
        let segment = app.segmentedControls.firstMatch.buttons["文件"]
        XCTAssertTrue(appears(segment, "the file segment"))
        segment.tap()
        XCTAssertTrue(appears(app.staticTexts["选择要发送的文件"], "the file picker"))
        shot("04-send-file")
    }

    /// The camera itself. Starting it must not take the app down, the page must then offer to stop
    /// it, and stopping must give the start button back. A simulator has no camera, so there the
    /// page shows none of these buttons and the test is skipped.
    func testScanningStartsAndStops() throws {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        let receive = choice("Scan the codes")
        XCTAssertTrue(appears(receive, "the Receive choice"))
        receive.tap()
        let start = app.buttons["Start scanning"].firstMatch
        guard appears(start, "the start button, which only a device with a camera shows") else {
            throw XCTSkip("no camera here: the page offers no scanning")
        }
        shot("50-receive-device")
        // Should the device still be asking for the camera, the question is answered in its own language.
        let question = addUIInterruptionMonitor(withDescription: "camera permission") { alert in
            for title in ["Allow", "允许"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
        defer { removeUIInterruptionMonitor(question) }
        start.tap()
        // A tap of our own is what makes the monitor look at the screen.
        app.navigationBars.firstMatch.tap()

        // Starting the camera is where the app used to stop with an exception.
        let stop = app.buttons["Stop scanning"].firstMatch
        XCTAssertTrue(appears(stop, "the stop button, so the camera is running", timeout: 20))
        XCTAssertFalse(app.buttons["Start scanning"].exists, "one camera, one button")
        // Let the first frames arrive before the picture.
        sleep(2)
        XCTAssertTrue(stop.exists, "still scanning a moment later")
        shot("51-receive-scanning-device")

        stop.tap()
        XCTAssertTrue(appears(start, "the start button again"))
        XCTAssertFalse(stop.exists, "the camera is off")
        shot("52-receive-stopped-device")

        // And once more, straight away: a second camera start must work as well as the first.
        start.tap()
        XCTAssertTrue(appears(stop, "the stop button, on scanning a second time", timeout: 20))
        sleep(1)
        shot("53-receive-scanning-again-device")
        stop.tap()
        XCTAssertTrue(appears(start, "the start button after the second scan"))
    }

    /// Weak passphrases ask before a transfer starts.
    func testWeakPassphraseAsksFirst() {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        choice("cycle until").tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(appears(editor, "the text editor"))
        editor.tap()
        editor.typeText("a secret message")
        dismissKeyboard()
        app.buttons["Passphrase"].firstMatch.tap()
        // Replace the generated code with a weak one: everything generated is deleted a key at a time, and the weak passphrase is typed.
        let field = app.secureTextFields.firstMatch
        XCTAssertTrue(appears(field, "the passphrase field"))
        // The cursor goes to the end of the field: for a secure field that is where it always is.
        // Should a tap land before the page has settled and give the field nothing, it is tapped again
        // until the keyboard is up.
        for _ in 0..<4 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 2) { break }
        }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the passphrase field has the keyboard")
        for _ in 0..<24 { field.typeText(XCUIKeyboardKey.delete.rawValue) }
        field.typeText("password")
        shot("29-weak-typed-en")
        // The Done key puts the keyboard away; the start button is under it until then.
        field.typeText("\n")
        XCTAssertTrue(appears(app.buttons["Start the transfer"], "the start button"))
        app.buttons["Start the transfer"].firstMatch.tap()
        XCTAssertTrue(appears(app.buttons["Send anyway"], "the weak passphrase confirmation"))
        shot("30-weak-confirm-en")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(appears(app.buttons["Start the transfer"], "the start button again"))
    }
    /// A received file stays out of sight until its check code has been compared with the sending screen. A text can be
    /// shown at once, and is marked and offered the comparison all the same. The two items come from the app's debug seed;
    /// their check codes are the web page's function of their content.
    func testStagedItemsVerifyShowForwardDelete() {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-seed", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        let textCode = "B65CF5BB863B4B9235D3D4452B5BC85F180CDE690099198C0717C6ED6BAD03C6"
        let fileCode = "B2AD313036585E035948120EC8A1F536311DACCD9ADFB376F4BFE724B285F3A1"
        XCTAssertTrue(appears(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "The staging area holds 2")).firstMatch, "the staging hint on the start screen"))
        shot("40-home-seeded")

        app.buttons["Staging area: what has been received and can be forwarded"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["2 items · 134 B"], "the staging area with two items"))
        // Nothing of the text is on the screen before the comparison.
        XCTAssertFalse(app.staticTexts["seeded text for the interface test"].exists)
        shot("41-staging")

        // The file, first (newest first): a wrong code is refused, the right one opens it.
        app.buttons["Compare check code"].firstMatch.tap()
        let first = app.textFields["First 8"]
        let last = app.textFields["Last 8"]
        XCTAssertTrue(appears(first, "the comparison form"))
        first.tap()
        first.typeText("00000000")
        last.tap()
        last.typeText("11111111")
        app.buttons["Confirm"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "They do not match")).firstMatch, "the refusal"))
        shot("42-verify-mismatch")
        XCTAssertFalse(app.buttons["Save file"].exists, "a wrong code opens nothing")
        first.tap()
        first.typeText(String(textCode.prefix(8)))
        last.tap()
        last.typeText("11111111")
        app.buttons["Confirm"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "They do not match")).firstMatch, "the refusal for the file"))
        first.tap()
        first.typeText(String(fileCode.prefix(8)))
        last.tap()
        last.typeText(String(fileCode.suffix(8)))
        app.buttons["Confirm"].firstMatch.tap()
        XCTAssertTrue(appears(app.buttons["Save file"], "the file's save button, once verified"))
        XCTAssertTrue(appears(app.buttons["Share"], "the file's share button"))
        shot("43-file-verified")

        // A text can be shown at once, as on the page since its check became optional: it is marked as
        // not compared yet, the comparison is offered all the same, and its check code stays off the
        // card until it has been compared.
        let shownCode = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "\(textCode.prefix(8)) ···· \(textCode.suffix(8))")).firstMatch
        XCTAssertTrue(appears(app.staticTexts["To verify"], "the text marked as not compared yet"))
        XCTAssertTrue(appears(remark("Not checked yet"), "the remark that says so"))
        XCTAssertFalse(shownCode.exists, "the check code stays off the card until it is compared")
        shot("44-text-card")
        app.buttons["Show"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["seeded text for the interface test"], "the text itself, with no code typed"))
        shot("44-text-shown")
        app.swipeUp()
        app.buttons["Hide"].firstMatch.tap()
        waitForGone(app.staticTexts["seeded text for the interface test"], "the text once hidden again")
        // The comparison is offered all the same, and its words do not claim the text is held back.
        app.buttons["Compare check code"].firstMatch.tap()
        XCTAssertTrue(appears(app.textFields["First 8"], "the text's comparison form"))
        XCTAssertTrue(appears(remark("to be sure this is the transfer it shows"), "the form says so"))
        app.textFields["First 8"].tap()
        app.textFields["First 8"].typeText(String(textCode.prefix(8)))
        app.textFields["Last 8"].tap()
        app.textFields["Last 8"].typeText(String(textCode.suffix(8)))
        app.buttons["Confirm"].firstMatch.tap()
        XCTAssertTrue(appears(shownCode, "the text's check code, once compared"))
        XCTAssertTrue(appears(app.staticTexts["Verified"], "marked as compared"))
        XCTAssertFalse(app.buttons["Compare check code"].exists, "nothing left to compare")
        shot("44-text-compared")

        // Forwarding opens the send page with the item; coming back leaves it in the staging area.
        app.buttons["Forward"].firstMatch.tap()
        XCTAssertTrue(appears(app.navigationBars["Forward from the staging area"], "the forwarding page"))
        shot("45-forward")
        app.buttons["BackButton"].firstMatch.tap()

        // Deleting needs a second tap, and takes the card with it.
        app.buttons["Staging area: what has been received and can be forwarded"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["2 items · 134 B"], "the staging area again"))
        app.buttons["Delete"].firstMatch.tap()
        app.buttons["Confirm delete"].firstMatch.tap()
        // The first card is the file (newest first), so the text is what is left.
        XCTAssertTrue(appears(app.staticTexts["1 item · 34 B"], "one item left"))
        shot("46-after-delete")

        // Clearing everything asks, then closes the area.
        app.buttons["Clear all"].firstMatch.tap()
        let clear = app.buttons["Clear"].firstMatch
        XCTAssertTrue(appears(clear, "the clear confirmation"))
        clear.tap()
        waitForGone(app.staticTexts["1 item · 34 B"], "the staging area")
        // Back on the start screen, nothing is left to forward.
        waitForGone(remark("The staging area holds"), "the staging hint on the start screen")
        shot("47-after-clear")
    }

    /// Whether a text waits for its check code is a setting, off by default. With it on, a text is held like a file
    /// until its code has been compared with the sending screen.
    func testSettingMakesTextsWaitForTheirCheckCode() {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-seed", "--uitest-skip-splash", "--uitest-skip-onboarding"]
        app.launch()
        let open = app.buttons["Staging area: what has been received and can be forwarded"].firstMatch
        XCTAssertTrue(appears(open, "the start screen"))

        // Off: the text can be shown at once.
        open.tap()
        XCTAssertTrue(appears(app.buttons["Show"], "the text's show button"))
        XCTAssertFalse(remark("The text stays hidden").exists, "nothing says the text is held back")
        shot("60-text-shown-at-once")
        app.buttons["Close"].firstMatch.tap()
        waitForGone(app.buttons["Show"], "the staging area")

        // On. The switch sits at the trailing end of its row; the tap goes there, and the value is read back.
        app.buttons["Settings"].firstMatch.tap()
        let toggle = app.switches["Check code required for texts too"]
        XCTAssertTrue(appears(toggle, "the setting"))
        shot("61-setting-check-texts")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        if toggle.value as? String != "1" {
            print("!! the setting did not turn on. The screen shows:\n\(app.debugDescription)")
        }
        XCTAssertEqual(toggle.value as? String, "1", "the setting is on")
        app.buttons["Done"].firstMatch.tap()
        waitForGone(toggle, "the settings")

        // The same text now waits, as a file does.
        open.tap()
        XCTAssertTrue(appears(app.buttons["Compare check code"], "the comparison offered first"))
        if app.buttons["Show"].exists {
            print("!! the text can still be shown with the setting on. The screen shows:\n\(app.debugDescription)")
        }
        XCTAssertFalse(app.buttons["Show"].exists, "the text is not shown before the comparison")
        XCTAssertTrue(appears(remark("The text stays hidden until the check code is compared"), "the text held back"))
        shot("62-text-waits")
    }

    /// Walks the splash screen and all four animated onboarding slides in Chinese, switching to English on the last slide.
    func testSplashAndOnboardingWalkInChinese() {
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "--uitest-reset-onboarding", "--uitest-hold-splash"]
        app.launch()

        let splash = app.buttons["隔空传码开屏画面，轻点可跳过"].firstMatch
        XCTAssertTrue(appears(splash, "the splash screen"))
        shot("70-splash")
        splash.tap()

        XCTAssertTrue(appears(app.staticTexts["只靠屏幕与摄像头传数据"], "onboarding slide 1", timeout: 8))
        sleep(1)
        shot("71-onboarding-1")

        app.buttons["下一步"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["多帧循环播放，任意顺序识别"], "onboarding slide 2"))
        sleep(1)
        shot("72-onboarding-2")

        app.buttons["下一步"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["口令保护机密，校验码确认来源"], "onboarding slide 3"))
        sleep(1)
        shot("73-onboarding-3")

        app.buttons["下一步"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["两跳中转接力，关闭即彻底销毁"], "onboarding slide 4"))
        sleep(1)
        shot("74-onboarding-4")

        app.buttons["Switch to English"].firstMatch.tap()
        XCTAssertTrue(appears(app.staticTexts["Relay Between Hops, Destroyed on Close"], "English slide 4"))
        shot("75-onboarding-4-en")

        app.buttons["切换到中文"].firstMatch.tap()
        XCTAssertTrue(appears(app.buttons["开始使用"], "start button in Chinese"))
        app.buttons["开始使用"].firstMatch.tap()
        XCTAssertTrue(appears(choice("循环显示"), "the start screen after onboarding"))
    }

    /// Verifies the one-bit onboarding flag persists across relaunches and can be reopened from Settings.
    func testOnboardingPersistsAndReopensInEnglish() {
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-reset-onboarding", "--uitest-skip-splash"]
        app.launch()

        XCTAssertTrue(appears(app.staticTexts["Transfer Across the Air Gap"], "onboarding slide 1 in English"))
        sleep(1)
        shot("76-onboarding-1-en")
        app.buttons["Skip"].firstMatch.tap()
        XCTAssertTrue(appears(choice("cycle until"), "the start screen after skipping"))

        // Second launch without reset or skip flags must go straight to the start screen.
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--uitest-skip-splash"]
        app.launch()
        XCTAssertTrue(appears(choice("cycle until"), "the start screen on second launch"))
        XCTAssertFalse(app.staticTexts["Transfer Across the Air Gap"].exists, "onboarding should not reappear automatically")

        // Reopen from Settings -> About -> View introduction.
        app.buttons["Settings"].firstMatch.tap()
        let reopen = app.buttons["View introduction"].firstMatch
        for _ in 0..<4 {
            if reopen.exists { break }
            app.swipeUp()
        }
        XCTAssertTrue(appears(reopen, "the View introduction button in Settings"))
        reopen.tap()
        XCTAssertTrue(appears(app.staticTexts["Transfer Across the Air Gap"], "onboarding reopened from Settings"))
        app.buttons["Skip"].firstMatch.tap()
        XCTAssertTrue(appears(choice("cycle until"), "the start screen after closing reopened guide"))
    }

    private func captureAppStoreGallery(
        localeArgs: [String],
        prefix: String,
        sendPhrase: String,
        settingsLabel: String,
        doneLabel: String,
        skipLabel: String,
        startTransferLabel: String,
        stagingLabel: String
    ) {
        // Launch 1: onboarding bridge, home, settings/privacy, encrypted compose, cycling QR stage.
        app.launchArguments = localeArgs + ["--uitest-reset-onboarding", "--uitest-skip-splash", "--uitest-compose-demo"]
        app.launch()

        let skipButton = app.buttons[skipLabel].firstMatch
        XCTAssertTrue(appears(skipButton, "onboarding skip button"))
        sleep(1)
        shot("\(prefix)-02-bridge")

        skipButton.tap()
        let sendChoice = choice(sendPhrase)
        XCTAssertTrue(appears(sendChoice, "home send choice"))
        sleep(1)
        shot("\(prefix)-01-home")

        app.buttons[settingsLabel].firstMatch.tap()
        let doneButton = app.buttons[doneLabel].firstMatch
        XCTAssertTrue(appears(doneButton, "settings done button"))
        sleep(1)
        shot("\(prefix)-06-privacy")
        doneButton.tap()
        waitForGone(doneButton, "settings sheet")

        XCTAssertTrue(appears(sendChoice, "home send choice again"))
        sendChoice.tap()
        let startButton = app.buttons[startTransferLabel].firstMatch
        XCTAssertTrue(appears(startButton, "start transfer button"))
        sleep(1)
        shot("\(prefix)-03-encrypt")

        startButton.tap()
        let endButton = app.buttons["结束传输"].firstMatch.exists ? app.buttons["结束传输"].firstMatch : app.buttons["End the transfer"].firstMatch
        let endPredicate = NSPredicate { _, _ in
            self.app.buttons["结束传输"].firstMatch.exists || self.app.buttons["End the transfer"].firstMatch.exists
        }
        let endExp = XCTNSPredicateExpectation(predicate: endPredicate, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [endExp], timeout: 90), .completed, "sending stage should appear")
        _ = endButton
        sleep(1)
        shot("\(prefix)-04-stage")

        // Launch 2: seeded staging area with verified file & encrypted text ready to relay.
        app.terminate()
        app.launchArguments = localeArgs + ["--uitest-skip-splash", "--uitest-skip-onboarding", "--uitest-seed-appstore"]
        app.launch()
        let stagingButton = app.buttons[stagingLabel].firstMatch
        XCTAssertTrue(appears(stagingButton, "staging button"))
        stagingButton.tap()
        sleep(1)
        shot("\(prefix)-05-staging")
    }

    func testAppStoreGalleryZh() throws {
        guard ProcessInfo.processInfo.environment["HELIO_APPSTORE"] == "1" else {
            throw XCTSkip("Run with TEST_RUNNER_HELIO_APPSTORE=1 to capture App Store screenshots")
        }
        captureAppStoreGallery(
            localeArgs: ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"],
            prefix: "90-zh",
            sendPhrase: "循环显示",
            settingsLabel: "设置",
            doneLabel: "完成",
            skipLabel: "跳过",
            startTransferLabel: "开始传输",
            stagingLabel: "暂留区：已接收、可继续转发的内容"
        )
    }

    func testAppStoreGalleryEn() throws {
        guard ProcessInfo.processInfo.environment["HELIO_APPSTORE"] == "1" else {
            throw XCTSkip("Run with TEST_RUNNER_HELIO_APPSTORE=1 to capture App Store screenshots")
        }
        captureAppStoreGallery(
            localeArgs: ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"],
            prefix: "91-en",
            sendPhrase: "cycle until",
            settingsLabel: "Settings",
            doneLabel: "Done",
            skipLabel: "Skip",
            startTransferLabel: "Start the transfer",
            stagingLabel: "Staging area: what has been received and can be forwarded"
        )
    }
}

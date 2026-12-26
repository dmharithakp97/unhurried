import XCTest

/// Uses the app and its keyboard the way a person does, in the iOS Simulator, and leaves notes and a picture of every step.
/// It has no voice, so it dictates the recordings that recordings.mjs made.
final class WalkThroughTests: XCTestCase {
    private static let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["REPORT"] ?? NSTemporaryDirectory())
    private static var isKeyboardOn = false
    private let app = XCUIApplication(bundleIdentifier: "com.unhurried.phone")
    private let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
    private let phoneSettings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = true }

    func test1DictationInTheApp() throws {
        launch(sound: "mixed.pcm")
        let download = app.buttons["Download the speech models"]
        if download.waitForExistence(timeout: 15) {
            picture("01-welcome")
            download.tap()
            sleep(5)
            picture("02-downloading")
            let from = Date()
            XCTAssertTrue(app.buttons["app-talk"].waitForExistence(timeout: 900), "the models didn't arrive")
            note("the models arrived \(since(from)) after the fifth second")
        }
        picture("03-talk")
        app.buttons["app-talk"].tap()
        XCTAssertTrue(app.staticTexts["Listening"].waitForExistence(timeout: 10), "it isn't listening")
        sleep(3)
        picture("04-listening")
        sleep(UInt32(seconds("mixed.pcm")) - 1)
        picture("05-waiting")
        let done = Date()
        app.buttons["app-done"].tap()
        for moment in 1...3 { picture("05-writing-\(moment)") }
        XCTAssertTrue(app.staticTexts["latest"].waitForExistence(timeout: 120), "no text came")
        note("in the app, \(since(done)) after Done: \(app.staticTexts["latest"].firstMatch.label)")
        picture("06-text")
        sleep(6)
        picture("07-marks")
        for (name, tab) in [("08-dictations", "Dictations"), ("09-speech", "Your speech"), ("10-settings", "Settings")] {
            app.tabBars.buttons[tab].tap()
            sleep(2)
            picture(name)
        }
        XCUIDevice.shared.appearance = .dark
        app.tabBars.buttons["Talk"].tap()
        sleep(2)
        picture("10-talk-dark")
        XCUIDevice.shared.appearance = .light
    }

    func test2TurningTheKeyboardOn() throws {
        launch()
        openKeyboardHelp()
        picture("11-help")
        app.buttons["Open Settings"].tap()
        sleep(4)
        picture("12-phone-settings")
        XCTAssertTrue(tap(["Keyboards"], in: phoneSettings), "the app's own Settings page has no Keyboards")
        sleep(2)
        picture("13-keyboards")
        XCTAssertTrue(turnOn("Unhurried"), "there is no switch for the keyboard")
        sleep(2)
        XCTAssertTrue(turnOn("Allow Full Access"), "there is no switch for Full Access")
        sleep(2)
        picture("14-asked")
        for place in [phoneSettings, springboard] where place.alerts.firstMatch.exists {
            note("asked: \(place.alerts.firstMatch.label)")
            tap(["Allow"], in: place)
        }
        sleep(2)
        picture("15-on")
        Self.isKeyboardOn = phoneSettings.switches["Allow Full Access"].firstMatch.value as? String == "1"
        XCTAssertTrue(Self.isKeyboardOn, "Full Access isn't on")
    }

    func test3KeyboardInTheApp() throws {
        try XCTSkipUnless(Self.isKeyboardOn)
        launch(keyboardSound: "english.pcm")
        openKeyboardHelp()
        let field = app.textFields["Try it here"].exists ? app.textFields["Try it here"] : app.textViews.firstMatch
        field.tap()
        XCTAssertTrue(bringUpKeyboard(in: app), "the keyboard didn't come up")
        picture("16-keyboard")
        XCUIDevice.shared.appearance = .dark
        sleep(1)
        picture("16-keyboard-dark")
        XCUIDevice.shared.appearance = .light
        sleep(1)
        dictate(into: field, in: app, picture: "17-keyboard")
    }

    func test4KeyboardInAnotherApp() throws {
        try XCTSkipUnless(Self.isKeyboardOn)
        launch(keyboardSound: "mixed.pcm")
        sleep(5)
        let field = openSafari()
        XCTAssertTrue(bringUpKeyboard(in: safari), "the keyboard didn't come up")
        note("behind Safari, the app is \(state(app))")
        dictate(into: field, in: safari, picture: "18-safari")
        note("afterwards, the app is \(state(app))")
    }

    func test5KeyboardWhenTheAppIsClosed() throws {
        try XCTSkipUnless(Self.isKeyboardOn)
        launch(keyboardSound: "english.pcm")
        sleep(1)
        app.terminate()
        let field = openSafari()
        XCTAssertTrue(bringUpKeyboard(in: safari), "the keyboard didn't come up")
        part("keyboard-talk", in: safari)?.tap()
        sleep(UInt32(seconds("english.pcm")) + 1)
        part("keyboard-done", in: safari)?.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "the keyboard didn't open the app")
        note("the keyboard opened the app")
        XCTAssertTrue(app.staticTexts["latest"].waitForExistence(timeout: 60), "the app didn't write down the recording")
        picture("19-app-opened")
        safari.activate()
        sleep(4)
        picture("20-back")
        note("back in Safari: \(field.value as? String ?? "nothing")")
    }

    func test6TheKeyboardsOwnMicrophone() throws {
        try XCTSkipUnless(Self.isKeyboardOn)
        launch()
        openKeyboardHelp()
        let field = app.textFields["Try it here"].exists ? app.textFields["Try it here"] : app.textViews.firstMatch
        field.tap()
        XCTAssertTrue(bringUpKeyboard(in: app), "the keyboard didn't come up")
        sleep(2)
        part("keyboard-talk", in: app)?.tap()
        for second in 1...6 {
            sleep(1)
            let shown = ["One moment", "Listening", "Take your time", "Writing it down", "Take as long as you need."].filter { part($0, in: app) != nil }
            note("own microphone, second \(second): \(shown)")
        }
        picture("21-own-microphone")
        part("keyboard-done", in: app)?.tap()
        sleep(4)
        picture("22-own-microphone-done")
    }

    // MARK: Steps

    private func launch(sound: String? = nil, keyboardSound: String? = nil) {
        if let sound { app.launchEnvironment["SOUND"] = Self.folder.appending(path: sound).path }
        if let keyboardSound { app.launchEnvironment["KEYBOARD_SOUND"] = Self.folder.appending(path: keyboardSound).path }
        app.launch()
    }

    private func openKeyboardHelp() {
        app.tabBars.buttons["Settings"].tap()
        tap(["Set up the keyboard"], in: app)
        sleep(1)
    }

    private func openSafari() -> XCUIElement {
        safari.launch()
        sleep(3)
        for name in ["Continue", "Not Now", "Done"] where safari.buttons[name].exists { safari.buttons[name].tap() }
        for address in [safari.textFields["Address"], safari.textFields["TabBarItemTitle"], safari.buttons["Address"], safari.textFields.firstMatch] where address.exists {
            address.tap()
            break
        }
        sleep(2)
        return safari.textFields.firstMatch
    }

    /// Holds the globe key and chooses ours, or else goes round the keyboards until it is there.
    private func bringUpKeyboard(in host: XCUIApplication) -> Bool {
        for round in 0..<8 {
            if part("keyboard-talk", in: host) != nil { return true }
            if let globe = part("Next keyboard", in: host), globe.isHittable {
                if round == 0 {
                    globe.press(forDuration: 1.2)
                    picture("keyboard-choice")
                    for place in [host, springboard] {
                        let ours = place.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Unhurried'")).firstMatch
                        if ours.exists { ours.tap(); break }
                    }
                } else {
                    globe.tap()
                }
            } else if let onward = part("Continue", in: host) {
                onward.tap()
            }
            sleep(1)
        }
        picture("keyboard-missing-\(Int(Date().timeIntervalSince1970))")
        list(host)
        return false
    }

    private func dictate(into field: XCUIElement, in host: XCUIApplication, picture name: String) {
        part("keyboard-talk", in: host)?.tap()
        sleep(3)
        picture(name + "-listening")
        sleep(UInt32(seconds(host == app ? "english.pcm" : "mixed.pcm")) - 1)
        let done = Date()
        guard let button = part("keyboard-done", in: host) else {
            picture(name + "-lost")
            return XCTFail("the keyboard isn't listening")
        }
        button.tap()
        let before = field.value as? String
        while field.value as? String == before, Date().timeIntervalSince(done) < 60 { usleep(100_000) }
        note("keyboard in \(host == app ? "the app" : "Safari"), \(since(done)) after Done: \(field.value as? String ?? "nothing")")
        picture(name + "-typed")
        XCTAssertNotEqual(field.value as? String, before, "nothing was typed")
    }

    // MARK: Finding things

    /// Parts of another maker's keyboard can belong to the app it types in or to the home screen.
    private func part(_ name: String, in host: XCUIApplication) -> XCUIElement? {
        for place in [host, springboard] {
            let found = place.descendants(matching: .any).matching(identifier: name).firstMatch
            if found.exists { return found }
        }
        return nil
    }

    @discardableResult
    private func tap(_ names: [String], in place: XCUIApplication) -> Bool {
        for name in names {
            for kind in [place.buttons[name], place.cells[name], place.staticTexts[name]] where kind.firstMatch.waitForExistence(timeout: 2) {
                kind.firstMatch.tap()
                return true
            }
        }
        list(place)
        return false
    }

    private func turnOn(_ name: String) -> Bool {
        let toggle = phoneSettings.switches[name].firstMatch
        guard toggle.waitForExistence(timeout: 5) else {
            list(phoneSettings)
            return false
        }
        // The middle of the row is only its name.
        if toggle.value as? String == "0" { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() }
        return true
    }

    /// What is on the screen, for finding out why something isn't.
    private func list(_ place: XCUIApplication) {
        let named = place.debugDescription.split(separator: "\n").filter { $0.contains("label: '") || $0.contains("identifier: '") }
        note("on the screen:\n" + named.map { "   " + $0.trimmingCharacters(in: .whitespaces).replacing(#/0x[0-9a-f]+, /#, with: "").prefix(150) }.prefix(70).joined(separator: "\n"))
    }

    private func state(_ app: XCUIApplication) -> String {
        switch app.state {
        case .notRunning: "closed"
        case .runningBackgroundSuspended: "stopped"
        case .runningBackground: "running behind"
        case .runningForeground: "in front"
        default: "unknown"
        }
    }

    // MARK: The report

    private func seconds(_ name: String) -> Double {
        let size = try? FileManager.default.attributesOfItem(atPath: Self.folder.appending(path: name).path)[.size] as? Int
        return Double(size ?? 0) / 32000
    }

    private func since(_ date: Date) -> String { String(format: "%.1f s", Date().timeIntervalSince(date)) }

    private func picture(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: Self.folder.appending(path: name + ".png"))
    }

    private func note(_ text: String) {
        let file = Self.folder.appending(path: "notes.txt")
        let before = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (before + text + "\n").write(to: file, atomically: true, encoding: .utf8)
    }
}

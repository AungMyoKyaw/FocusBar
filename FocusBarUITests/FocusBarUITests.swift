import XCTest

final class FocusBarUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchApp(extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-state"] + extraArgs
        app.launch()
        return app
    }

    @MainActor
    func testOnboardingFlowCompletesToReadyAndCloses() throws {
        let app = launchApp()
        let window = app.windows["Welcome to FocusBar"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        let continueToPermissions = window.buttons["Continue to permissions"]
        XCTAssertTrue(continueToPermissions.waitForExistence(timeout: 3))
        continueToPermissions.click()

        let skipReminders = window.buttons["Skip"]
        if skipReminders.waitForExistence(timeout: 3) {
            skipReminders.click()
        }

        let continueToSummary = window.buttons["Continue to summary"]
        XCTAssertTrue(continueToSummary.waitForExistence(timeout: 3))
        continueToSummary.click()

        let getStarted = window.buttons["Get started with FocusBar"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 3))
        getStarted.click()

        XCTAssertFalse(window.waitForExistence(timeout: 2))
    }

    @MainActor
    func testMenuBarPopoverStartPauseResumeStopFlow() throws {
        let app = launchApp(extraArgs: ["--skip-onboarding", "--open-window=popover"])
        let window = app.windows["FocusBar"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        let startButton = window.buttons["Start Focus"]
        XCTAssertTrue(startButton.waitForExistence(timeout: 3))
        XCTAssertTrue(window.staticTexts["READY"].exists)

        startButton.click()

        let pauseButton = window.buttons["Pause timer"]
        XCTAssertTrue(pauseButton.waitForExistence(timeout: 3))
        pauseButton.click()

        let resumeButton = window.buttons["Resume timer"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 3))
        XCTAssertTrue(window.staticTexts["PAUSED"].exists)
        resumeButton.click()

        let stopButton = window.buttons["Stop"]
        XCTAssertTrue(stopButton.waitForExistence(timeout: 3))
        stopButton.click()

        XCTAssertTrue(window.buttons["Start Focus"].waitForExistence(timeout: 3))
        XCTAssertTrue(window.staticTexts["READY"].exists)
    }

    @MainActor
    func testSettingsWindowTabsAreAccessible() throws {
        let app = launchApp(extraArgs: ["--skip-onboarding", "--open-window=settings"])
        let window = app.windows["Settings"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        for tabName in ["Timer", "Audio", "Integrations", "Display", "Goals", "Data", "About"] {
            let tab = window.tabs[tabName].firstMatch
            let radio = window.radioButtons[tabName].firstMatch
            let btn = window.buttons[tabName].firstMatch
            if tab.exists {
                tab.click()
            } else if radio.exists {
                radio.click()
            } else if btn.exists {
                btn.click()
            } else {
                XCTFail("Expected Settings tab '\(tabName)' to exist")
            }
        }
    }

    @MainActor
    func testStatsWindowManualSessionEntry() throws {
        let app = launchApp(extraArgs: ["--skip-onboarding", "--open-window=stats"])
        let window = app.windows["Statistics"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        XCTAssertTrue(window.staticTexts["No Completed Sessions"].waitForExistence(timeout: 3))

        let logButton = window.buttons["Log Session"]
        XCTAssertTrue(logButton.waitForExistence(timeout: 3))
        logButton.click()

        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 3))

        let taskField = sheet.textFields["manualSessionTaskField"].firstMatch
        XCTAssertTrue(taskField.waitForExistence(timeout: 2))
        taskField.click()
        taskField.typeText("XCUITest Deep Work")

        sheet.buttons["Save Session"].click()

        XCTAssertTrue(window.staticTexts["XCUITest Deep Work"].waitForExistence(timeout: 3))

        for rangeTitle in ["Today", "All Time", "This Week"] {
            let segment = window.radioButtons[rangeTitle].firstMatch
            if segment.exists {
                segment.click()
            }
        }
        XCTAssertTrue(window.staticTexts["XCUITest Deep Work"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testAchievementsWindowFilters() throws {
        let app = launchApp(extraArgs: ["--skip-onboarding", "--open-window=achievements"])
        let window = app.windows["Achievements"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        XCTAssertTrue(window.staticTexts["Achievements"].waitForExistence(timeout: 3))
        XCTAssertTrue(window.staticTexts["Getting Started"].waitForExistence(timeout: 3))

        let unlockedSegment = window.radioButtons["Unlocked"]
        XCTAssertTrue(unlockedSegment.waitForExistence(timeout: 3))
        unlockedSegment.click()
        XCTAssertTrue(window.staticTexts["No Achievements Unlocked Yet"].waitForExistence(timeout: 3))
    }
}

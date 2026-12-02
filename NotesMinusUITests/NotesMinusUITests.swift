import XCTest

final class NotesMinusUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launch()
    }

    override func tearDownWithError() throws {
        captureScreenshot(named: "99_teardown_\(name)")
        XCUIDevice.shared.orientation = .portrait
    }

    private func captureScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func navigateBackToLibrary() {
        let backLabels = ["All Notes", "Notes-", "Back"]
        for label in backLabels {
            let btn = app.navigationBars.buttons[label]
            if btn.exists && btn.isHittable {
                btn.tap()
                if app.buttons["library.quick.Mind Map"].waitForExistence(timeout: 3) {
                    return
                }
            }
        }
        if app.navigationBars.buttons.count > 1 {
            app.navigationBars.buttons.element(boundBy: 1).tap()
        } else {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
    }

    private func openNewNotebook() {
        let newNoteBtn = app.buttons["library.quick.New Notebook"]
        XCTAssertTrue(newNoteBtn.waitForExistence(timeout: 8), "Expected Quick Action New Notebook button")
        newNoteBtn.tap()

        let createBtn = app.buttons["newNote.createButton"]
        XCTAssertTrue(createBtn.waitForExistence(timeout: 5))
        createBtn.tap()

        let scroll = app.scrollViews["canvas.scrollView"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 8), "Expected NoteEditor canvas.scrollView")
        tapDockTool("pen")
    }

    private func canvasMetrics() -> [String: Int] {
        let metrics = app.descendants(matching: .any)["canvas.metrics"]
        guard metrics.waitForExistence(timeout: 4),
              let raw = metrics.value as? String else {
            return [:]
        }
        var parsed: [String: Int] = [:]
        for part in raw.split(separator: ",") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2, let val = Int(kv[1]) {
                parsed[String(kv[0])] = val
            }
        }
        return parsed
    }

    private func dragStroke(in canvas: XCUIElement, from: CGVector, to: CGVector) {
        let start = canvas.coordinate(withNormalizedOffset: from)
        let end = canvas.coordinate(withNormalizedOffset: to)
        start.press(forDuration: 0.04, thenDragTo: end)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }

    private func tapDockTool(_ rawKind: String) {
        let btn = app.buttons["dock.tool.\(rawKind)"]
        if btn.exists && btn.isHittable {
            if !btn.isSelected { btn.tap() }
            return
        }
        let scroll = app.scrollViews["dock.toolsScroll"]
        let likelyLeftSide = ["pen", "monoline", "fountainPen", "pencil", "highlighter", "watercolor", "crayon"].contains(rawKind)
        for _ in 0..<5 {
            if btn.exists && btn.isHittable {
                if !btn.isSelected { btn.tap() }
                return
            }
            if scroll.exists {
                if likelyLeftSide { scroll.swipeRight() } else { scroll.swipeLeft() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
        }
        for _ in 0..<7 {
            if btn.exists && btn.isHittable {
                if !btn.isSelected { btn.tap() }
                return
            }
            if scroll.exists {
                if likelyLeftSide { scroll.swipeLeft() } else { scroll.swipeRight() }
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
        }
        XCTAssertTrue(btn.waitForExistence(timeout: 3), "Tool \(rawKind) not found in dock")
        if !btn.isSelected { btn.tap() }
    }

    func testFullCanvasHandwritingQuadrantsUndoCustomPensEraserLasso() {
        openNewNotebook()
        let canvas = app.scrollViews["canvas.scrollView"]
        XCTAssertEqual(canvasMetrics()["pk"], 0)

        // Draw across top-left, top-right, center, bottom-left, bottom-right zones
        let strokes: [(CGVector, CGVector)] = [
            (CGVector(dx: 0.22, dy: 0.24), CGVector(dx: 0.36, dy: 0.26)),
            (CGVector(dx: 0.62, dy: 0.24), CGVector(dx: 0.78, dy: 0.26)),
            (CGVector(dx: 0.42, dy: 0.46), CGVector(dx: 0.56, dy: 0.48)),
            (CGVector(dx: 0.22, dy: 0.66), CGVector(dx: 0.36, dy: 0.68)),
            (CGVector(dx: 0.62, dy: 0.66), CGVector(dx: 0.78, dy: 0.68))
        ]
        for (idx, pair) in strokes.enumerated() {
            dragStroke(in: canvas, from: pair.0, to: pair.1)
            let expected = idx + 1
            XCTAssertEqual(canvasMetrics()["pk"], expected, "Dead zone or dropped stroke at region \(idx)")
        }

        // Undo last stroke, draw a new stroke, and verify undone stroke stays gone
        let undoBtn = app.buttons["editor.undoButton"]
        XCTAssertTrue(undoBtn.waitForExistence(timeout: 3) && undoBtn.isEnabled)
        undoBtn.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(canvasMetrics()["pk"], 4, "Undo must decrement stroke count to 4")

        dragStroke(in: canvas, from: CGVector(dx: 0.42, dy: 0.56), to: CGVector(dx: 0.58, dy: 0.58))
        XCTAssertEqual(canvasMetrics()["pk"], 5, "Undone stroke must NOT resurrect when drawing next stroke")
        captureScreenshot(named: "01_all_quadrants_and_undo")

        // Custom Pens: Wavy Line & Double Wavy
        tapDockTool("wavyLine")
        dragStroke(in: canvas, from: CGVector(dx: 0.25, dy: 0.34), to: CGVector(dx: 0.65, dy: 0.34))
        XCTAssertEqual(canvasMetrics()["custom"], 1, "Wavy Line pen must create custom stroke")

        tapDockTool("doubleWavyLine")
        dragStroke(in: canvas, from: CGVector(dx: 0.25, dy: 0.39), to: CGVector(dx: 0.65, dy: 0.39))
        XCTAssertEqual(canvasMetrics()["custom"], 2, "Double Wavy pen must create custom stroke")
        captureScreenshot(named: "02_custom_pens")

        // Pixel Eraser must remain selected across swipes and erase custom strokes
        tapDockTool("pixelEraser")
        dragStroke(in: canvas, from: CGVector(dx: 0.40, dy: 0.34), to: CGVector(dx: 0.50, dy: 0.34))
        XCTAssertEqual(canvasMetrics()["custom"], 1, "Eraser must erase Wavy Line stroke")
        dragStroke(in: canvas, from: CGVector(dx: 0.40, dy: 0.39), to: CGVector(dx: 0.50, dy: 0.39))
        XCTAssertEqual(canvasMetrics()["custom"], 0, "Eraser must stay active across swipes and erase Double Wavy")
        captureScreenshot(named: "03_after_eraser")

        // Lasso Rectangle Marquee + Duplicate
        tapDockTool("lasso")
        let rectBtn = app.buttons["Rectangle"]
        if rectBtn.waitForExistence(timeout: 3) {
            rectBtn.tap()
        }
        dragStroke(in: canvas, from: CGVector(dx: 0.34, dy: 0.40), to: CGVector(dx: 0.66, dy: 0.64))
        XCTAssertEqual(canvasMetrics()["lasso"], 1, "Lasso Rectangle marquee must select strokes cleanly")
        captureScreenshot(named: "04_lasso_selected")

        let dupBtn = app.buttons["lassoBar.duplicate"]
        if dupBtn.waitForExistence(timeout: 2) {
            let beforePK = canvasMetrics()["pk"] ?? 0
            dupBtn.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            XCTAssertGreaterThan(canvasMetrics()["pk"] ?? 0, beforePK, "Lasso Dup must duplicate selected PKStrokes")
        }
        if app.buttons["lassoBar.done"].exists {
            app.buttons["lassoBar.done"].tap()
        }
    }

    private func tapElement(_ element: XCUIElement) {
        if element.isHittable {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    func testStudyToolsAndMindMapAndFlashcards() {
        openNewNotebook()
        XCTAssertFalse(app.buttons["Rectangle"].exists, "Cold launch must reset transient Lasso tool to active Pen")

        let moreMenu = app.buttons["editor.moreMenu"].firstMatch
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 5))
        moreMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let calcMenuItem = app.buttons["Calculator"].firstMatch
        XCTAssertTrue(calcMenuItem.waitForExistence(timeout: 4), "Calculator menu item must appear")
        tapElement(calcMenuItem)

        let display = app.staticTexts["calc.display"].firstMatch
        XCTAssertTrue(display.waitForExistence(timeout: 4))
        for key in ["5", "+", "3", "+", "2", "="] {
            let keyBtn = app.buttons["calc.key.\(key)"].firstMatch
            XCTAssertTrue(keyBtn.waitForExistence(timeout: 2), "Calculator key \(key) missing")
            tapElement(keyBtn)
        }
        XCTAssertEqual(display.label, "10", "Chained calculation 5 + 3 + 2 must equal 10")

        moreMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let scratchMenuItem = app.buttons["Floating Scratchpad"].firstMatch
        XCTAssertTrue(scratchMenuItem.waitForExistence(timeout: 4), "Floating Scratchpad menu item must appear")
        tapElement(scratchMenuItem)
        XCTAssertTrue(app.buttons["scratchpad.undo"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["scratchpad.eraser"].exists)
        XCTAssertTrue(app.buttons["scratchpad.clear"].exists)

        let dragHandle = app.descendants(matching: .any)["studyWidget.dragHandle"].firstMatch
        if dragHandle.exists {
            let beforeFrame = dragHandle.frame
            let startCoord = dragHandle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let endCoord = startCoord.withOffset(CGVector(dx: -80, dy: 80))
            startCoord.press(forDuration: 0.05, thenDragTo: endCoord)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            XCTAssertNotEqual(dragHandle.frame.origin.y, beforeFrame.origin.y, accuracy: 2.0)
        }
        captureScreenshot(named: "05_study_tools")

        // Back to Library -> Mind Map & Flashcards
        navigateBackToLibrary()
        let mindMapTile = app.buttons["library.quick.Mind Map"]
        XCTAssertTrue(mindMapTile.waitForExistence(timeout: 5), "Mind Map tile must exist in Library")
        tapElement(mindMapTile)
        let createAlertBtn = app.alerts.buttons["Create"]
        if createAlertBtn.waitForExistence(timeout: 3) {
            createAlertBtn.tap()
        }
        let addBranch = app.buttons["Add Branch"]
        XCTAssertTrue(addBranch.waitForExistence(timeout: 5))
        addBranch.tap()
        captureScreenshot(named: "06_mindmap")
        navigateBackToLibrary()

        let flashTile = app.buttons["library.quick.Flashcards"]
        XCTAssertTrue(flashTile.waitForExistence(timeout: 5), "Flashcards tile must exist in Library")
        tapElement(flashTile)
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        captureScreenshot(named: "07_flashcards")
    }

    func testLandscapeZoomedRightEdgeWritingAfterCustomToolsAndLasso() {
        XCUIDevice.shared.orientation = .landscapeLeft
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        openNewNotebook()
        let canvas = app.scrollViews["canvas.scrollView"]
        XCTAssertEqual(canvasMetrics()["pk"], 0)

        // Draw an initial Pen stroke on the left side
        dragStroke(in: canvas, from: CGVector(dx: 0.16, dy: 0.25), to: CGVector(dx: 0.42, dy: 0.26))
        XCTAssertEqual(canvasMetrics()["pk"], 1)

        // Use other tools (Wavy Line custom stroke -> updates `pages` while zoomed > 1.0x in Landscape, then Laser & Lasso)
        tapDockTool("wavyLine")
        dragStroke(in: canvas, from: CGVector(dx: 0.20, dy: 0.36), to: CGVector(dx: 0.50, dy: 0.36))
        XCTAssertEqual(canvasMetrics()["custom"], 1)

        tapDockTool("vanishLaser")
        dragStroke(in: canvas, from: CGVector(dx: 0.74, dy: 0.36), to: CGVector(dx: 0.90, dy: 0.36))

        // Switch back to Pen and draw across the far-right region (dx 0.78 -> 0.92) at top, middle, and lower zones
        tapDockTool("pen")
        dragStroke(in: canvas, from: CGVector(dx: 0.74, dy: 0.24), to: CGVector(dx: 0.90, dy: 0.26))
        XCTAssertEqual(canvasMetrics()["pk"], 2, "Top-right strip in Landscape after custom tools must accept Pen ink")

        dragStroke(in: canvas, from: CGVector(dx: 0.74, dy: 0.46), to: CGVector(dx: 0.90, dy: 0.48))
        XCTAssertEqual(canvasMetrics()["pk"], 3, "Mid-right strip in Landscape after custom tools must accept Pen ink")

        dragStroke(in: canvas, from: CGVector(dx: 0.74, dy: 0.64), to: CGVector(dx: 0.90, dy: 0.66))
        XCTAssertEqual(canvasMetrics()["pk"], 4, "Lower-right strip in Landscape after custom tools must accept Pen ink")

        // Also draw a Wavy Line in the far-right strip
        tapDockTool("wavyLine")
        dragStroke(in: canvas, from: CGVector(dx: 0.74, dy: 0.55), to: CGVector(dx: 0.90, dy: 0.55))
        XCTAssertEqual(canvasMetrics()["custom"], 2, "Far-right strip in Landscape must accept Custom Pens too")

        captureScreenshot(named: "08_landscape_right_edge_after_tools")
    }

    func testDrawOverStickyNoteAndLeftRailAutoScroll() {
        openNewNotebook()

        // Insert a Sticky Note via More menu
        let moreMenu = app.buttons["editor.moreMenu"].firstMatch
        XCTAssertTrue(moreMenu.waitForExistence(timeout: 5))
        moreMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let stickyItem = app.buttons["Add Sticky Note"].firstMatch
        XCTAssertTrue(stickyItem.waitForExistence(timeout: 4), "Add Sticky Note menu item must appear")
        tapElement(stickyItem)
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        XCTAssertEqual(canvasMetrics()["text"], 1, "Sticky Note must be inserted")

        // Tap Done (closes keyboard / clears selection) and switch back to Draw mode via segmented control
        let doneBtn = app.buttons["Done"].firstMatch
        if doneBtn.waitForExistence(timeout: 2) {
            tapElement(doneBtn)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let drawModeBtn = app.segmentedControls["editor.modePicker"].buttons["pencil.tip"].firstMatch
        XCTAssertTrue(drawModeBtn.waitForExistence(timeout: 4))
        tapElement(drawModeBtn)

        // Switch Toolbar Position to Left Rail
        let posMenu = app.buttons["dock.positionMenu"].firstMatch
        XCTAssertTrue(posMenu.waitForExistence(timeout: 3))
        posMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let leftRailItem = app.buttons["Left Rail"].firstMatch
        XCTAssertTrue(leftRailItem.waitForExistence(timeout: 3))
        tapElement(leftRailItem)
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))

        // Select Pen & Wavy Line in vertical rail and draw across the Sticky Note in the upper-center page
        let penBtn = app.buttons["dock.tool.pen"].firstMatch
        if penBtn.waitForExistence(timeout: 3) {
            tapElement(penBtn)
        }
        let canvas = app.scrollViews["canvas.scrollView"]
        dragStroke(in: canvas, from: CGVector(dx: 0.35, dy: 0.32), to: CGVector(dx: 0.65, dy: 0.32))
        XCTAssertEqual(canvasMetrics()["pk"], 1, "Pen must write visibly over Sticky Note")

        let scroll = app.scrollViews["dock.toolsScroll"].firstMatch
        let wavyBtn = app.buttons["dock.tool.wavyLine"].firstMatch
        for _ in 0..<5 where !(wavyBtn.exists && wavyBtn.isHittable) {
            if scroll.exists { scroll.swipeUp() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        XCTAssertTrue(wavyBtn.waitForExistence(timeout: 3))
        tapElement(wavyBtn)
        dragStroke(in: canvas, from: CGVector(dx: 0.35, dy: 0.37), to: CGVector(dx: 0.65, dy: 0.37))
        XCTAssertEqual(canvasMetrics()["custom"], 1, "Custom pen must draw visibly over Sticky Note")
        captureScreenshot(named: "09_draw_over_annotations_and_left_rail")

        // Reset Toolbar Position back to Bottom cleanly
        let posMenuRail = app.buttons["dock.positionMenu"].firstMatch
        if posMenuRail.waitForExistence(timeout: 3) {
            posMenuRail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            let bottomItem = app.buttons["Bottom"].firstMatch
            if bottomItem.waitForExistence(timeout: 3) {
                tapElement(bottomItem)
            }
        }
    }
}

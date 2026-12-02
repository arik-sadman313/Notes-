import XCTest
import UIKit
import PencilKit
import PDFKit
@testable import NotesMinus

@MainActor
final class NotesMinusTests: XCTestCase {

    private func makeSamplePKStroke(startX: CGFloat = 100, y: CGFloat = 140) -> PKStroke {
        let ink = PKInk(.pen, color: .black)
        let points = (0..<12).map { idx in
            PKStrokePoint(
                location: CGPoint(x: startX + CGFloat(idx) * 14, y: y + sin(CGFloat(idx) * 0.5) * 6),
                timeOffset: TimeInterval(idx) * 0.01,
                size: CGSize(width: 4, height: 4),
                opacity: 1.0,
                force: 1.0,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }

    func testUndoReplacesCanvasAndDoesNotResurrectPKStrokesOnNextCommit() {
        let store = LibraryStore()
        let note = store.createNote(title: "UnitTest_Undo", template: .lined, theme: .white)
        defer { store.permanentlyDeleteNote(id: note.id) }

        let pages = store.loadPages(for: note.id)
        XCTAssertEqual(pages.count, 1)

        let container = PageContainerView(page: pages[0], noteID: note.id, store: store, dockState: ToolDockState())
        container.layoutIfNeeded()
        let initialCanvas = container.canvasView

        // Stroke 1
        container.canvasView.drawing = PKDrawing(strokes: [makeSamplePKStroke(startX: 90, y: 120)])
        container.canvasViewDrawingDidChange(container.canvasView)
        XCTAssertTrue(container.canUndoPage)
        XCTAssertEqual(container.canvasView.drawing.strokes.count, 1)

        // Undo must revert drawing AND install a fresh IsolatedPKCanvasView instance
        XCTAssertTrue(container.undoPage())
        XCTAssertEqual(container.canvasView.drawing.strokes.count, 0)
        XCTAssertFalse(container.canvasView === initialCanvas, "Undo with drawing diff must swap in a fresh IsolatedPKCanvasView")

        // Next stroke must NOT resurrect the undone stroke
        container.canvasView.drawing = PKDrawing(strokes: [makeSamplePKStroke(startX: 110, y: 260)])
        container.canvasViewDrawingDidChange(container.canvasView)
        XCTAssertEqual(container.canvasView.drawing.strokes.count, 1, "Undone strokes must stay gone when committing subsequent strokes")
    }

    func testAllPageAreasAndSelectedAnnotationBodiesAllowInkPassThrough() {
        let store = LibraryStore()
        let note = store.createNote(title: "UnitTest_HitTest", template: .blank, theme: .white)
        defer { store.permanentlyDeleteNote(id: note.id) }

        let page = store.loadPages(for: note.id)[0]
        let container = PageContainerView(page: page, noteID: note.id, store: store, dockState: ToolDockState())
        container.frame = CGRect(origin: .zero, size: page.size)
        container.layoutIfNeeded()

        // Even with a selected Stamp in Draw mode, body touches must pass through to PKCanvasView
        container.addStampAnnotation(kind: .table3x3, colorHex: "#007AFF")
        container.layoutIfNeeded()
        XCTAssertEqual(container.page.stamps.count, 1)

        let stampFrame = container.page.stamps[0].frame
        let stampCenter = CGPoint(x: stampFrame.midX, y: stampFrame.midY)
        let bodyHit = container.hitTest(stampCenter, with: nil)
        XCTAssertNotNil(bodyHit)
        XCTAssertTrue(bodyHit === container.canvasView || bodyHit?.isDescendant(of: container.canvasView) == true,
                      "Body of selected Stamp in Draw mode must pass through to PKCanvasView")

        // Corner/edge regions across the page must all hit PKCanvasView
        let probes: [CGPoint] = [
            CGPoint(x: 12, y: 12),
            CGPoint(x: page.width - 12, y: 12),
            CGPoint(x: page.width * 0.5, y: page.height * 0.5),
            CGPoint(x: 12, y: page.height - 12),
            CGPoint(x: page.width - 12, y: page.height - 12)
        ]
        for pt in probes {
            let hit = container.hitTest(pt, with: nil)
            XCTAssertTrue(hit === container.canvasView || hit?.isDescendant(of: container.canvasView) == true,
                          "Point \(pt) must reach canvasView in Draw mode")
        }

        // Expanding Right Note Margin dynamically must also accept handwriting immediately
        var expanded = container.page
        expanded.rightNoteMargin = 280
        container.syncPageMetadata(expanded)
        container.layoutIfNeeded()

        let marginPoint = CGPoint(x: page.width + 180, y: 300)
        let marginHit = container.hitTest(marginPoint, with: nil)
        XCTAssertTrue(marginHit === container.canvasView || marginHit?.isDescendant(of: container.canvasView) == true,
                      "Expanded right note margin must accept handwriting")
    }

    func testCustomInkAndEraserPreservesStudyTape() {
        var dock = ToolDockState()
        let waveSlot = dock.slots.first(where: { $0.kind == .wavyLine })!
        let doubleWaveSlot = dock.slots.first(where: { $0.kind == .doubleWavyLine })!

        let overlay = CustomInkOverlayView(frame: CGRect(x: 0, y: 0, width: 768, height: 994))
        overlay.isDrawModeActive = true
        overlay.activeSlot = waveSlot
        XCTAssertTrue(overlay.point(inside: CGPoint(x: 120, y: 120), with: nil))

        overlay.activeSlot = dock.slots.first(where: { $0.kind == .pen })!
        XCTAssertFalse(overlay.point(inside: CGPoint(x: 120, y: 120), with: nil))

        overlay.activeSlot = doubleWaveSlot
        overlay.customStrokes = [
            CustomStrokeAnnotation(
                style: .doubleWavyLine,
                shapeKind: .polyline,
                points: [CodablePoint(x: 50, y: 100), CodablePoint(x: 250, y: 100)],
                colorHex: "#007AFF",
                lineWidth: 3.0
            )
        ]
        overlay.revealers = [
            RevealerAnnotation(x: 40, y: 80, width: 220, height: 40, colorHex: "#FFCC00", isRevealed: false)
        ]

        let erased = overlay.eraseCustomStroke(near: CGPoint(x: 140, y: 105), tolerance: 20)
        XCTAssertTrue(erased)
        XCTAssertTrue(overlay.customStrokes.isEmpty)
        XCTAssertEqual(overlay.revealers.count, 1, "Pen erasing must preserve Study Tape revealers")
    }

    func testPDFImportAndExportPipeline() throws {
        let store = LibraryStore()
        let tmpPDF = FileManager.default.temporaryDirectory.appendingPathComponent("TestSample_\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: tmpPDF) }

        let pdfBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pdfBounds)
        try renderer.writePDF(to: tmpPDF) { ctx in
            ctx.beginPage()
            ("Page One Test" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
            ctx.beginPage()
            ("Page Two Test" as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
        }

        let imported = store.importPDF(from: tmpPDF)
        XCTAssertNotNil(imported)
        guard let imported else { return }
        defer { store.permanentlyDeleteNote(id: imported.id) }

        let pages = store.loadPages(for: imported.id)
        XCTAssertEqual(pages.count, 2)

        store.saveDrawing(PKDrawing(strokes: [makeSamplePKStroke()]), for: pages[0], in: imported.id, broadcast: false)
        let exportedURL = PDFExporter.exportPDF(note: imported, pages: pages, store: store)
        XCTAssertNotNil(exportedURL)
        if let exportedURL {
            defer { try? FileManager.default.removeItem(at: exportedURL) }
            let doc = PDFDocument(url: exportedURL)
            XCTAssertEqual(doc?.pageCount, 2)
        }
    }

    func testShapeSnapperRecognizesLineAndCircle() {
        let linePts = (0..<20).map { CGPoint(x: 40 + CGFloat($0) * 12, y: 100 + CGFloat($0) * 3) }
        if case .line? = ShapeSnapper.recognize(points: linePts) {
            // ok
        } else {
            XCTFail("Expected straight line recognition")
        }

        var circlePts: [CGPoint] = []
        for i in 0...36 {
            let a = (CGFloat(i) / 36.0) * 2.0 * .pi
            circlePts.append(CGPoint(x: 300 + cos(a) * 80, y: 300 + sin(a) * 80))
        }
        if case .oval? = ShapeSnapper.recognize(points: circlePts) {
            // ok
        } else {
            XCTFail("Expected oval/circle recognition")
        }
    }

    func testZoomedLayoutAndToolSwitchesPreserveRightEdgeAndBottomInkHitTesting() {
        let store = LibraryStore()
        let note = store.createNote(title: "UnitTest_ZoomedRightEdge", template: .lined, theme: .white)
        defer { store.permanentlyDeleteNote(id: note.id) }

        var pages = store.loadPages(for: note.id)
        XCTAssertEqual(pages.count, 1)

        var dock = ToolDockState()
        let vc = NotebookCanvasViewController(
            noteID: note.id,
            pages: pages,
            store: store,
            dockState: dock,
            scrollDirection: .vertical,
            dockPosition: .bottom,
            isZoomLocked: false,
            isBottomDockVisible: true
        )
        vc.loadViewIfNeeded()
        vc.view.frame = CGRect(x: 0, y: 0, width: 1080, height: 810)
        vc.view.layoutIfNeeded()
        vc.zoomToFitWidth(animated: false)

        let zoom = vc.scrollView.zoomScale
        XCTAssertGreaterThan(zoom, 1.30, "Landscape 1080pt fit-to-width on 768pt page must zoom > 1.30x")

        // Simulate using another tool that mutates pages while zoomed (e.g. Custom Pen / Lasso / Stamp)
        pages[0].customStrokes.append(
            CustomStrokeAnnotation(
                style: .wavyLine,
                shapeKind: .polyline,
                points: [CodablePoint(x: 80, y: 120), CodablePoint(x: 240, y: 120)],
                colorHex: "#FF9500",
                lineWidth: 3
            )
        )
        vc.update(
            pages: pages,
            toolMode: .draw,
            allowsFingerDrawing: true,
            dockState: dock,
            isToolPickerVisible: true,
            isRulerActive: false,
            scrollDirection: .vertical,
            dockPosition: .bottom,
            isZoomLocked: false,
            isBottomDockVisible: true
        )

        // Core regression assertion: contentView.bounds must remain full unscaled (808 x 1042), NOT shrunk by 1 / zoomScale
        XCTAssertEqual(vc.contentView.bounds.width, 808, accuracy: 0.5)
        XCTAssertEqual(vc.contentView.bounds.height, 1042, accuracy: 0.5)

        guard let container = vc.contentView.subviews.first(where: { $0 is PageContainerView }) as? PageContainerView else {
            XCTFail("Expected mounted PageContainerView")
            return
        }

        // Far-right edge (previously clipped when contentView.bounds shrank) & bottom-right edge must hit canvasView in Pen mode
        let probes: [CGPoint] = [
            CGPoint(x: pages[0].width - 14, y: 120),
            CGPoint(x: pages[0].width - 14, y: 420),
            CGPoint(x: pages[0].width - 14, y: pages[0].height - 14)
        ]
        for pt in probes {
            let ptInContent = container.convert(pt, to: vc.contentView)
            let hit = vc.contentView.hitTest(ptInContent, with: nil)
            XCTAssertTrue(hit === container.canvasView || hit?.isDescendant(of: container.canvasView) == true,
                          "Zoomed Pen hitTest at \(pt) failed (returned \(String(describing: hit)))")
        }

        // Switching to Laser / Wavy Line must also accept touches across the far-right strip
        dock.selectedSlotID = dock.slots.first(where: { $0.kind == .vanishLaser })!.id
        vc.update(
            pages: pages,
            toolMode: .draw,
            allowsFingerDrawing: true,
            dockState: dock,
            isToolPickerVisible: true,
            isRulerActive: false,
            scrollDirection: .vertical,
            dockPosition: .bottom,
            isZoomLocked: false,
            isBottomDockVisible: true
        )
        for pt in probes {
            let ptInContent = container.convert(pt, to: vc.contentView)
            let hit = vc.contentView.hitTest(ptInContent, with: nil)
            XCTAssertTrue(hit === container.customInkOverlay,
                          "Zoomed Laser hitTest at \(pt) failed (returned \(String(describing: hit)))")
        }
    }

    func testAnnotationLayerSitsBelowInkLayersAndTextBoxesAvoidDarkOnDarkInDarkMode() {
        let store = LibraryStore()
        let note = store.createNote(title: "UnitTest_ZOrderAndText", template: .lined, theme: .white)
        defer { store.permanentlyDeleteNote(id: note.id) }

        let page = store.loadPages(for: note.id)[0]
        let container = PageContainerView(page: page, noteID: note.id, store: store, dockState: ToolDockState())
        container.overrideUserInterfaceStyle = .dark // Simulate system Dark Mode on White paper
        container.frame = CGRect(origin: .zero, size: page.size)
        container.layoutIfNeeded()

        func verifyLayerOrder() {
            let subs = container.subviews
            guard let annIdx = subs.firstIndex(of: container.annotationLayer),
                  let pkIdx = subs.firstIndex(of: container.canvasView),
                  let customIdx = subs.firstIndex(of: container.customInkOverlay),
                  let lassoIdx = subs.firstIndex(of: container.lassoOverlay) else {
                XCTFail("Missing expected PageContainerView subviews")
                return
            }
            XCTAssertLessThan(annIdx, pkIdx, "annotationLayer must sit BELOW PKCanvasView so ink draws visibly on images/sticky notes")
            XCTAssertLessThan(pkIdx, customIdx, "PKCanvasView must sit below customInkOverlay")
            XCTAssertLessThan(customIdx, lassoIdx, "lassoOverlay must sit on top of all layers")
        }

        verifyLayerOrder()

        // Verify undo rebuild preserves ink-above-annotations z-order
        container.canvasView.drawing = PKDrawing(strokes: [makeSamplePKStroke(startX: 120, y: 200)])
        container.canvasViewDrawingDidChange(container.canvasView)
        XCTAssertTrue(container.undoPage())
        verifyLayerOrder()

        // Add plain text box in Dark Mode on White paper: must stay light-surfaced & readable (no black-on-black)
        container.addTextBoxAtCenter(stickyFillHex: nil)
        container.layoutIfNeeded()
        guard let txtView = container.annotationLayer.subviews.compactMap({ $0 as? AnnotationTextBoxView }).first else {
            XCTFail("Expected AnnotationTextBoxView")
            return
        }
        XCTAssertEqual(txtView.overrideUserInterfaceStyle, .light, "Plain text box on white paper must keep light appearance in Dark Mode")
        if let bg = txtView.backgroundColor {
            var white: CGFloat = 0, alpha: CGFloat = 0
            bg.getWhite(&white, alpha: &alpha)
            XCTAssertGreaterThan(white, 0.85, "Selected light-paper text box surface must remain bright")
        }

        // Switching to Draw mode clears selection and allows ink directly over annotation center; Pan mode hits annotation
        container.isDrawModeActive = true
        let center = CGPoint(x: txtView.frame.midX, y: txtView.frame.midY)
        let drawHit = container.hitTest(center, with: nil)
        XCTAssertTrue(drawHit === container.canvasView || drawHit?.isDescendant(of: container.canvasView) == true,
                      "Draw mode must route touches over annotations to canvasView above them")

        container.isDrawModeActive = false
        let panHit = container.hitTest(center, with: nil)
        XCTAssertTrue(panHit === txtView || panHit?.isDescendant(of: txtView) == true,
                      "Pan mode must pass through inactive ink overlays to select annotations underneath")
    }
}

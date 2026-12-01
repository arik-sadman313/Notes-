import SwiftUI
import UIKit
import PDFKit
import PencilKit

// MARK: - SwiftUI Bridge

struct NotebookCanvasView: UIViewControllerRepresentable {
    let noteID: UUID
    @Binding var pages: [NotePage]
    @Binding var activePageIndex: Int
    @Binding var toolMode: EditorToolMode
    @Binding var allowsFingerDrawing: Bool
    @Binding var isToolPickerVisible: Bool
    @Binding var dockState: ToolDockState
    @Binding var isRulerActive: Bool
    @Binding var canUndo: Bool
    @Binding var canRedo: Bool
    @Binding var scrollToPageIndex: Int?

    let store: LibraryStore
    let commandProxy: CanvasCommandProxy
    let onRequestReturnToPen: () -> Void

    func makeUIViewController(context: Context) -> NotebookCanvasViewController {
        let controller = NotebookCanvasViewController(noteID: noteID, store: store)
        controller.delegate = context.coordinator
        commandProxy.controller = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: NotebookCanvasViewController, context: Context) {
        commandProxy.controller = uiViewController
        uiViewController.sync(
            pages: pages,
            toolMode: toolMode,
            allowsFingerDrawing: allowsFingerDrawing,
            isToolPickerVisible: isToolPickerVisible,
            dockState: dockState,
            isRulerActive: isRulerActive
        )
        if let target = scrollToPageIndex {
            uiViewController.scrollToPage(at: target)
            DispatchQueue.main.async {
                scrollToPageIndex = nil
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    @MainActor
    final class Coordinator: NotebookCanvasViewControllerDelegate {
        var parent: NotebookCanvasView

        nonisolated init(parent: NotebookCanvasView) {
            self.parent = parent
        }

        func canvasController(_ controller: NotebookCanvasViewController, didUpdateActivePageIndex index: Int) {
            if parent.activePageIndex != index {
                parent.activePageIndex = index
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didUpdatePageAnnotations page: NotePage) {
            if let idx = parent.pages.firstIndex(where: { $0.id == page.id }) {
                parent.pages[idx] = page
                parent.store.savePages(parent.pages, for: parent.noteID)
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didUpdateUndoState canUndo: Bool, canRedo: Bool) {
            if parent.canUndo != canUndo { parent.canUndo = canUndo }
            if parent.canRedo != canRedo { parent.canRedo = canRedo }
        }

        func canvasControllerDidRequestReturnToPen(_ controller: NotebookCanvasViewController) {
            parent.onRequestReturnToPen()
        }
    }
}

@MainActor
final class CanvasCommandProxy {
    weak var controller: NotebookCanvasViewController?

    func undo() { controller?.undoActivePage() }
    func redo() { controller?.redoActivePage() }
    func insertImage(filename: String, imageSize: CGSize) {
        controller?.insertImageOnActivePage(filename: filename, imageSize: imageSize)
    }
}

// MARK: - Delegate

@MainActor
protocol NotebookCanvasViewControllerDelegate: AnyObject {
    func canvasController(_ controller: NotebookCanvasViewController, didUpdateActivePageIndex index: Int)
    func canvasController(_ controller: NotebookCanvasViewController, didUpdatePageAnnotations page: NotePage)
    func canvasController(_ controller: NotebookCanvasViewController, didUpdateUndoState canUndo: Bool, canRedo: Bool)
    func canvasControllerDidRequestReturnToPen(_ controller: NotebookCanvasViewController)
}

// MARK: - UIKit Multi-Page Zoomable ScrollView Controller

@MainActor
final class NotebookCanvasViewController: UIViewController, UIScrollViewDelegate {
    let noteID: UUID
    let store: LibraryStore
    weak var delegate: NotebookCanvasViewControllerDelegate?

    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let toolPicker = PKToolPicker()

    private var pages: [NotePage] = []
    private var pageViews: [UUID: PageContainerView] = [:]
    private var orderedPageIDs: [UUID] = []
    private var pdfCache: [String: PDFDocument] = [:]

    private var activePageID: UUID?
    private var toolMode: EditorToolMode = .draw
    private var allowsFingerDrawing: Bool = false
    private var isToolPickerVisible: Bool = true
    private var dockState: ToolDockState = ToolDockState()
    private var isRulerActive: Bool = false
    private var didSetInitialZoom = false
    private var lastLayoutWidth: CGFloat = 0

    private let pageGap: CGFloat = 24
    private let edgePadding: CGFloat = 24

    init(noteID: UUID, store: LibraryStore) {
        self.noteID = noteID
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground

        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.minimumZoomScale = 0.35
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)

        contentView.backgroundColor = .clear
        scrollView.addSubview(contentView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        if width > 0, (!didSetInitialZoom || abs(width - lastLayoutWidth) > 20) {
            lastLayoutWidth = width
            fitPagesToWidth()
            didSetInitialZoom = true
        }
        centerContentIfNeeded()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        saveAllDrawings()
    }

    // MARK: - Sync & Layout

    func sync(
        pages: [NotePage],
        toolMode: EditorToolMode,
        allowsFingerDrawing: Bool,
        isToolPickerVisible: Bool,
        dockState: ToolDockState,
        isRulerActive: Bool
    ) {
        let structureChanged = (pages.map(\.id) != self.pages.map(\.id)) ||
            (pages.map(\.size) != self.pages.map(\.size))

        self.pages = pages
        self.toolMode = toolMode
        self.allowsFingerDrawing = allowsFingerDrawing
        self.isToolPickerVisible = isToolPickerVisible
        self.dockState = dockState
        self.isRulerActive = isRulerActive

        if structureChanged {
            rebuildPages()
        } else {
            for page in pages {
                if let pageView = pageViews[page.id] {
                    pageView.update(
                        page: page,
                        pdfDocument: resolvePDF(for: page),
                        toolMode: toolMode,
                        allowsFingerDrawing: allowsFingerDrawing,
                        dockState: dockState,
                        isRulerActive: isRulerActive
                    )
                }
            }
        }

        if activePageID == nil || !pages.contains(where: { $0.id == activePageID }) {
            activePageID = pages.first?.id
        }
        updateToolPickerVisibility()
        reportUndoState()
    }

    private func resolvePDF(for page: NotePage) -> PDFDocument? {
        guard case .pdf(let filename, _) = page.kind else { return nil }
        if let cached = pdfCache[filename] {
            return cached
        }
        let doc = store.pdfDocument(for: filename, in: noteID)
        if let doc { pdfCache[filename] = doc }
        return doc
    }

    private func rebuildPages() {
        pageViews.values.forEach {
            toolPicker.removeObserver($0.canvasView)
            $0.removeFromSuperview()
        }
        pageViews.removeAll()
        orderedPageIDs.removeAll()

        guard !pages.isEmpty else {
            contentView.frame = .zero
            scrollView.contentSize = .zero
            return
        }

        let maxPageWidth = pages.map(\.width).max() ?? 768
        let canvasWidth = maxPageWidth + edgePadding * 2
        var currentY: CGFloat = edgePadding

        for page in pages {
            let drawing = store.loadDrawing(for: page, in: noteID)
            let pageView = PageContainerView(
                page: page,
                drawing: drawing,
                pdfDocument: resolvePDF(for: page),
                imageLoader: { [weak self] filename in
                    guard let self else { return nil }
                    let url = self.store.imageURL(filename: filename, in: self.noteID)
                    return UIImage(contentsOfFile: url.path)
                }
            )

            let originX = (canvasWidth - page.width) / 2.0
            pageView.frame = CGRect(x: originX, y: currentY, width: page.width, height: page.height)
            pageView.applyToolState(
                toolMode: toolMode,
                allowsFingerDrawing: allowsFingerDrawing,
                dockState: dockState,
                isRulerActive: isRulerActive
            )

            pageView.onDrawingChanged = { [weak self] changedPage, newDrawing in
                guard let self else { return }
                self.store.saveDrawing(newDrawing, for: changedPage, in: self.noteID)
                if changedPage.id == self.pages.first?.id {
                    self.store.refreshThumbnail(for: self.noteID, firstPage: changedPage)
                }
                self.reportUndoState()
            }

            pageView.onPageActivated = { [weak self] activatedPage in
                self?.activatePage(id: activatedPage.id)
            }

            pageView.onAnnotationsChanged = { [weak self] updatedPage in
                guard let self else { return }
                self.delegate?.canvasController(self, didUpdatePageAnnotations: updatedPage)
            }

            pageView.onEraserFinished = { [weak self] in
                guard let self else { return }
                self.delegate?.canvasControllerDidRequestReturnToPen(self)
            }

            toolPicker.addObserver(pageView.canvasView)
            contentView.addSubview(pageView)
            pageViews[page.id] = pageView
            orderedPageIDs.append(page.id)

            currentY += page.height + pageGap
        }

        let totalHeight = currentY - pageGap + edgePadding
        contentView.frame = CGRect(x: 0, y: 0, width: canvasWidth, height: totalHeight)
        scrollView.contentSize = contentView.frame.size
        fitPagesToWidth()
    }

    private func fitPagesToWidth() {
        let availableWidth = view.bounds.width
        let targetWidth = contentView.bounds.width
        guard availableWidth > 0, targetWidth > 0 else { return }
        let fitScale = min(1.2, max(scrollView.minimumZoomScale, availableWidth / targetWidth))
        scrollView.setZoomScale(fitScale, animated: false)
        centerContentIfNeeded()
    }

    private func centerContentIfNeeded() {
        let boundsSize = scrollView.bounds.size
        var frameToCenter = contentView.frame
        if frameToCenter.size.width < boundsSize.width {
            frameToCenter.origin.x = (boundsSize.width - frameToCenter.size.width) / 2.0
        } else {
            frameToCenter.origin.x = 0
        }
        if frameToCenter.size.height < boundsSize.height {
            frameToCenter.origin.y = (boundsSize.height - frameToCenter.size.height) / 2.0
        } else {
            frameToCenter.origin.y = 0
        }
        contentView.frame = frameToCenter
    }

    private func activatePage(id: UUID) {
        activePageID = id
        if let idx = pages.firstIndex(where: { $0.id == id }) {
            delegate?.canvasController(self, didUpdateActivePageIndex: idx)
        }
        updateToolPickerVisibility()
        reportUndoState()
    }

    private func updateToolPickerVisibility() {
        guard let activeID = activePageID, let activeCanvas = pageViews[activeID]?.canvasView else { return }
        let shouldShowSystemPicker = (toolMode == .draw) && isToolPickerVisible && dockState.useSystemToolPicker
        toolPicker.setVisible(shouldShowSystemPicker, forFirstResponder: activeCanvas)
        if shouldShowSystemPicker && !activeCanvas.isFirstResponder {
            activeCanvas.becomeFirstResponder()
        }
    }

    private func reportUndoState() {
        guard let activeID = activePageID, let um = pageViews[activeID]?.canvasView.undoManager else {
            delegate?.canvasController(self, didUpdateUndoState: false, canRedo: false)
            return
        }
        delegate?.canvasController(self, didUpdateUndoState: um.canUndo, canRedo: um.canRedo)
    }

    // MARK: - External Commands

    func undoActivePage() {
        guard let activeID = activePageID, let canvas = pageViews[activeID]?.canvasView else { return }
        canvas.undoManager?.undo()
        reportUndoState()
    }

    func redoActivePage() {
        guard let activeID = activePageID, let canvas = pageViews[activeID]?.canvasView else { return }
        canvas.undoManager?.redo()
        reportUndoState()
    }

    func scrollToPage(at index: Int) {
        guard index >= 0, index < orderedPageIDs.count else { return }
        let pageID = orderedPageIDs[index]
        guard let pageView = pageViews[pageID] else { return }
        let scale = scrollView.zoomScale
        let targetY = max(0, pageView.frame.minY * scale - 16)
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: targetY), animated: true)
        activatePage(id: pageID)
    }

    func insertImageOnActivePage(filename: String, imageSize: CGSize) {
        guard let activeID = activePageID,
              let idx = pages.firstIndex(where: { $0.id == activeID }) else { return }
        var page = pages[idx]
        let maxW = min(320, page.width * 0.6)
        let aspect = max(0.2, imageSize.height / max(1, imageSize.width))
        let w = maxW
        let h = min(page.height * 0.6, w * aspect)
        let x = (page.width - w) / 2
        let y = (page.height - h) / 2

        let annotation = ImageAnnotation(filename: filename, x: x, y: y, width: w, height: h)
        page.images.append(annotation)
        pages[idx] = page
        delegate?.canvasController(self, didUpdatePageAnnotations: page)
    }

    private func saveAllDrawings() {
        for page in pages {
            if let canvas = pageViews[page.id]?.canvasView {
                store.saveDrawing(canvas.drawing, for: page, in: noteID)
            }
        }
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        contentView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContentIfNeeded()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        updateVisibleActivePage()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            updateVisibleActivePage()
        }
    }

    private func updateVisibleActivePage() {
        let visibleCenterY = (scrollView.contentOffset.y + scrollView.bounds.height / 2.0) / scrollView.zoomScale
        var closestIndex = 0
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (idx, id) in orderedPageIDs.enumerated() {
            guard let pv = pageViews[id] else { continue }
            let dist = abs(pv.frame.midY - visibleCenterY)
            if dist < bestDistance {
                bestDistance = dist
                closestIndex = idx
            }
        }
        if closestIndex < orderedPageIDs.count {
            activatePage(id: orderedPageIDs[closestIndex])
        }
    }
}
